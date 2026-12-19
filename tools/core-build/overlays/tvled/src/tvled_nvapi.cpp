/*
 * NVIDIA HDMI TV-led Dolby Vision 信令后端。
 *
 * 信令路径和 HDMI_VIC 0 标签逻辑参考 Kodi DolbyVisionOutput.cpp，
 * Copyright (C) 2026 Team Kodi，GPL-2.0-or-later。
 * NVAPI 类型和接口编号来自 NVIDIA nvapi-main，MIT 许可。
 *
 * 本实现刻意不包含以下行为：
 *   - 不写 NVIDIA DRS 配置，不修改任何应用配置档；
 *   - 不调用 ChangeDisplaySettingsExW 写注册表显示模式；
 *   - 不关闭/重启显示器，不发送输入事件；
 *   - 不切换 Windows 全局刷新率；
 *   - 不加载 inpout 等驱动访问库。
 */

#ifndef TVLED_BUILD_DLL
#define TVLED_BUILD_DLL
#endif
#include "tvled_bridge.h"

#include "DvRpuTransport.h"
#include "tvled_internal.h"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <d3d11.h>
#include <dxgi1_2.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <cwchar>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>
#include <type_traits>
#include <vector>

// 让 NVAPI 的 SAL 兼容宏在整份 nvapi.h 中保持定义，适配 MinGW/clang。
// 标准库头必须放在 nvapi.h 之前，避免 SAL 的 __in/__out 宏污染 libstdc++。
#define __NVAPI_EMPTY_SAL
#include "nvapi.h"

namespace
{

// 驱动对 TV-led 输出模式的固定 timing 表。
struct HdmiVicFormat
{
  NvU16 width;
  NvU16 height;
  NvU16 hFrontPorch;
  NvU16 hSyncWidth;
  NvU16 hTotal;
  NvU16 vFrontPorch;
  NvU16 vSyncWidth;
  NvU16 vTotal;
  NvU32 pclk;
  NvU32 rrx1k;
  unsigned numerator;
  unsigned denominator;
};

constexpr HdmiVicFormat kHdmiVicFormats[] = {
    {3840, 2160, 1276, 88, 5500, 8, 10, 2250, 29670, 23976, 24000, 1001},
    {3840, 2160, 1276, 88, 5500, 8, 10, 2250, 29700, 23976, 24, 1},
    {3840, 2160, 1056, 88, 5280, 8, 10, 2250, 29700, 25000, 25, 1},
    {3840, 2160, 176, 88, 4400, 8, 10, 2250, 29670, 29970, 30000, 1001},
    {3840, 2160, 1056, 88, 5280, 8, 10, 2250, 59400, 50000, 50, 1},
    {3840, 2160, 176, 88, 4400, 8, 10, 2250, 59341, 60000, 60000, 1001},
    {3840, 2160, 176, 88, 4400, 8, 10, 2250, 59400, 60000, 60, 1},
    {1920, 1080, 638, 44, 2750, 4, 5, 1125, 7418, 23976, 24000, 1001},
    {1920, 1080, 638, 44, 2750, 4, 5, 1125, 7425, 23976, 24, 1},
    {1920, 1080, 528, 44, 2640, 4, 5, 1125, 7425, 25000, 25, 1},
    {1920, 1080, 88, 44, 2200, 4, 5, 1125, 7418, 29970, 30000, 1001},
    {1920, 1080, 528, 44, 2640, 4, 5, 1125, 14850, 50000, 50, 1},
    {1920, 1080, 88, 44, 2200, 4, 5, 1125, 14835, 60000, 60000, 1001},
    {1920, 1080, 88, 44, 2200, 4, 5, 1125, 14850, 60000, 60, 1},
};

constexpr NvU32 kDolbyVisionTimingStatus = 0x1b00;

const HdmiVicFormat* FormatFor(unsigned width, unsigned height, double refresh)
{
  for (const HdmiVicFormat& format : kHdmiVicFormats)
  {
    if (format.width == width && format.height == height &&
        std::abs(refresh - static_cast<double>(format.numerator) / format.denominator) < 0.01)
      return &format;
  }
  return nullptr;
}

std::string NvStatusText(NvAPI_Status status)
{
  return "NVAPI 状态 " + std::to_string(static_cast<int>(status));
}

using PFN_QueryInterface = void*(__cdecl*)(unsigned int);
using PFN_Initialize = NvAPI_Status(__cdecl*)();
using PFN_Unload = NvAPI_Status(__cdecl*)();
using PFN_GetDisplayIdByDisplayName = NvAPI_Status(__cdecl*)(const char*, NvU32*);
using PFN_GetHdrCapabilities = NvAPI_Status(__cdecl*)(NvU32, NV_HDR_CAPABILITIES*);
using PFN_HdrColorControl = NvAPI_Status(__cdecl*)(NvU32, NV_HDR_COLOR_DATA*);
using PFN_ColorControl = NvAPI_Status(__cdecl*)(NvU32, NV_COLOR_DATA*);
using PFN_GetOutputMode = NvAPI_Status(__cdecl*)(NvU32, NV_DISPLAY_OUTPUT_MODE*);
using PFN_GetTiming = NvAPI_Status(__cdecl*)(NvU32, NV_TIMING_INPUT*, NV_TIMING*);
using PFN_TryCustomDisplay = NvAPI_Status(__cdecl*)(NvU32*, NvU32, NV_CUSTOM_DISPLAY*);
using PFN_RevertCustomDisplayTrial = NvAPI_Status(__cdecl*)(NvU32*, NvU32);
using PFN_GetVrrInfo = NvAPI_Status(__cdecl*)(NvU32, NV_GET_VRR_INFO*);

// 只查询进程内信令需要的接口，不解析任何 DRS 入口。
struct NvApi
{
  std::mutex mutex;
  HMODULE module = nullptr;
  PFN_QueryInterface query = nullptr;
  PFN_Initialize initialize = nullptr;
  PFN_Unload unload = nullptr;
  PFN_GetDisplayIdByDisplayName getDisplayId = nullptr;
  PFN_GetHdrCapabilities getHdrCapabilities = nullptr;
  PFN_HdrColorControl hdrColorControl = nullptr;
  PFN_ColorControl colorControl = nullptr;
  PFN_GetOutputMode getOutputMode = nullptr;
  PFN_GetTiming getTiming = nullptr;
  PFN_TryCustomDisplay tryCustomDisplay = nullptr;
  PFN_RevertCustomDisplayTrial revertCustomDisplayTrial = nullptr;
  PFN_GetVrrInfo getVrrInfo = nullptr;
  int leases = 0;
  bool initialized = false;

  bool Resolve(std::string& error)
  {
    if (module)
      return true;
    module = LoadLibraryExW(L"nvapi64.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!module)
    {
      error = "nvapi64.dll 不可用，当前显卡不是 NVIDIA 或未安装 NVAPI";
      return false;
    }
    const auto symbol = GetProcAddress(module, "nvapi_QueryInterface");
    static_assert(sizeof(query) == sizeof(symbol));
    memcpy(&query, &symbol, sizeof(query));
    if (!query)
    {
      error = "nvapi64.dll 缺少 nvapi_QueryInterface";
      return false;
    }
    auto resolve = [this, &error](unsigned int id, auto& fn, const char* name) -> bool
    {
      fn = reinterpret_cast<std::decay_t<decltype(fn)>>(query(id));
      if (!fn)
      {
        error = std::string("NVAPI 缺少接口 ") + name;
        return false;
      }
      return true;
    };
    if (!resolve(0x0150e828u, initialize, "NvAPI_Initialize") ||
        !resolve(0xd22bdd7eu, unload, "NvAPI_Unload") ||
        !resolve(0xae457190u, getDisplayId, "NvAPI_DISP_GetDisplayIdByDisplayName") ||
        !resolve(0x84f2a8dfu, getHdrCapabilities, "NvAPI_Disp_GetHdrCapabilities") ||
        !resolve(0x351da224u, hdrColorControl, "NvAPI_Disp_HdrColorControl") ||
        !resolve(0x92f9d80du, colorControl, "NvAPI_Disp_ColorControl") ||
        !resolve(0x81fed88du, getOutputMode, "NvAPI_Disp_GetOutputMode") ||
        !resolve(0x175167e9u, getTiming, "NvAPI_DISP_GetTiming") ||
        !resolve(0x1f7db630u, tryCustomDisplay, "NvAPI_DISP_TryCustomDisplay") ||
        !resolve(0xcbbd40f0u, revertCustomDisplayTrial, "NvAPI_DISP_RevertCustomDisplayTrial") ||
        !resolve(0xdf8fda57u, getVrrInfo, "NvAPI_Disp_GetVRRInfo"))
      return false;
    return true;
  }

  bool Acquire(std::string& error)
  {
    std::lock_guard lock(mutex);
    if (!Resolve(error))
      return false;
    if (!initialized)
    {
      const NvAPI_Status status = initialize();
      if (status != NVAPI_OK)
      {
        error = "NvAPI_Initialize 失败 (" + NvStatusText(status) + ")";
        return false;
      }
      initialized = true;
    }
    ++leases;
    return true;
  }

  void Release()
  {
    std::lock_guard lock(mutex);
    if (leases <= 0)
      return;
    if (--leases == 0 && initialized)
    {
      unload();
      initialized = false;
    }
  }
};

NvApi& Api()
{
  static NvApi api;
  return api;
}

class NvApiLease
{
public:
  ~NvApiLease() { Release(); }
  bool Acquire(std::string& error)
  {
    if (!Api().Acquire(error))
      return false;
    m_held = true;
    return true;
  }
  void Release()
  {
    if (!m_held)
      return;
    Api().Release();
    m_held = false;
  }

private:
  bool m_held = false;
};

struct DisplayTarget
{
  LUID adapterId{};
  UINT32 id{};
};

struct ActiveDisplay
{
  const HdmiVicFormat* format = nullptr;
  DISPLAYCONFIG_RATIONAL refreshRate{};
  double refresh = 0.0;
  bool hdmi = false;
  unsigned width = 0;
  unsigned height = 0;
};

bool QueryActivePaths(std::vector<DISPLAYCONFIG_PATH_INFO>& paths,
                      std::vector<DISPLAYCONFIG_MODE_INFO>& modes)
{
  UINT32 pathCount = 0;
  UINT32 modeCount = 0;
  if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &pathCount, &modeCount) != ERROR_SUCCESS ||
      pathCount == 0)
    return false;
  paths.resize(pathCount);
  modes.resize(modeCount);
  if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &pathCount, paths.data(), &modeCount, modes.data(),
                         nullptr) != ERROR_SUCCESS)
    return false;
  paths.resize(pathCount);
  modes.resize(modeCount);
  return true;
}

std::optional<DisplayTarget> FindTarget(const std::wstring& gdiName)
{
  std::vector<DISPLAYCONFIG_PATH_INFO> paths;
  std::vector<DISPLAYCONFIG_MODE_INFO> modes;
  if (!QueryActivePaths(paths, modes))
    return {};
  for (const DISPLAYCONFIG_PATH_INFO& path : paths)
  {
    DISPLAYCONFIG_SOURCE_DEVICE_NAME source{};
    source.header = {DISPLAYCONFIG_DEVICE_INFO_GET_SOURCE_NAME, sizeof(source),
                     path.sourceInfo.adapterId, path.sourceInfo.id};
    if (DisplayConfigGetDeviceInfo(&source.header) == ERROR_SUCCESS &&
        _wcsicmp(source.viewGdiDeviceName, gdiName.c_str()) == 0)
      return DisplayTarget{path.targetInfo.adapterId, path.targetInfo.id};
  }
  return {};
}

ActiveDisplay GetActiveDisplay(const DisplayTarget& target)
{
  ActiveDisplay display;
  std::vector<DISPLAYCONFIG_PATH_INFO> paths;
  std::vector<DISPLAYCONFIG_MODE_INFO> modes;
  if (!QueryActivePaths(paths, modes))
    return display;
  for (const DISPLAYCONFIG_PATH_INFO& path : paths)
  {
    if (path.targetInfo.id != target.id ||
        path.targetInfo.adapterId.LowPart != target.adapterId.LowPart ||
        path.targetInfo.adapterId.HighPart != target.adapterId.HighPart)
      continue;
    display.hdmi = path.targetInfo.outputTechnology == DISPLAYCONFIG_OUTPUT_TECHNOLOGY_HDMI;
    const UINT32 modeIndex = path.targetInfo.modeInfoIdx;
    if (modeIndex >= modes.size() ||
        modes[modeIndex].infoType != DISPLAYCONFIG_MODE_INFO_TYPE_TARGET)
      return display;
    const DISPLAYCONFIG_VIDEO_SIGNAL_INFO& signal =
        modes[modeIndex].targetMode.targetVideoSignalInfo;
    display.width = signal.activeSize.cx;
    display.height = signal.activeSize.cy;
    display.refreshRate = path.targetInfo.refreshRate;
    display.refresh = path.targetInfo.refreshRate.Denominator == 0
                          ? 0.0
                          : static_cast<double>(path.targetInfo.refreshRate.Numerator) /
                                path.targetInfo.refreshRate.Denominator;
    display.format = FormatFor(display.width, display.height, display.refresh);
    return display;
  }
  return display;
}

std::wstring MonitorDeviceName(HWND hwnd)
{
  MONITORINFOEXW monitor{};
  monitor.cbSize = sizeof(monitor);
  if (!hwnd || !GetMonitorInfoW(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &monitor))
    return {};
  return monitor.szDevice;
}

std::string Utf8FromWide(const wchar_t* text)
{
  if (!text || !*text)
    return {};
  const int bytes = WideCharToMultiByte(CP_UTF8, 0, text, -1, nullptr, 0, nullptr, nullptr);
  if (bytes <= 1)
    return {};
  std::string out(static_cast<std::size_t>(bytes - 1), '\0');
  WideCharToMultiByte(CP_UTF8, 0, text, -1, out.data(), bytes, nullptr, nullptr);
  return out;
}

void CopyText(char* destination, std::size_t size, const std::string& text)
{
  if (!destination || !size)
    return;
  const std::size_t count = std::min(size - 1, text.size());
  std::memcpy(destination, text.data(), count);
  destination[count] = '\0';
}

bool GetDeviceAdapter(ID3D11Device* device, LUID& luid, std::string& name, std::string& error)
{
  if (!device)
  {
    error = "ID3D11Device 为空";
    return false;
  }
  IDXGIDevice* dxgiDevice = nullptr;
  HRESULT hr = device->QueryInterface(IID_IDXGIDevice, reinterpret_cast<void**>(&dxgiDevice));
  if (FAILED(hr) || !dxgiDevice)
  {
    error = "D3D11 设备无法取得 IDXGIDevice";
    return false;
  }
  IDXGIAdapter* adapter = nullptr;
  hr = dxgiDevice->GetAdapter(&adapter);
  dxgiDevice->Release();
  if (FAILED(hr) || !adapter)
  {
    error = "IDXGIDevice 无法取得适配器";
    return false;
  }
  DXGI_ADAPTER_DESC desc{};
  hr = adapter->GetDesc(&desc);
  adapter->Release();
  if (FAILED(hr))
  {
    error = "无法读取 DXGI 适配器描述";
    return false;
  }
  luid = desc.AdapterLuid;
  name = Utf8FromWide(desc.Description);
  return true;
}

std::string DisplayNameForNvApi(const std::wstring& gdiName)
{
  std::string name;
  name.reserve(gdiName.size());
  for (wchar_t ch : gdiName)
    name.push_back(static_cast<char>(ch));
  return name;
}

bool FindStandardDolbyVisionDisplay(const std::wstring& gdiName,
                                    NvApi& api,
                                    NvU32& displayId,
                                    NV_HDR_CAPABILITIES& capabilities,
                                    tvled_status& status,
                                    std::string& error)
{
  status = TVLED_OK;
  const std::string name = DisplayNameForNvApi(gdiName);
  const NvAPI_Status idStatus = api.getDisplayId(name.c_str(), &displayId);
  if (idStatus != NVAPI_OK)
  {
    status = TVLED_ERR_NOT_NVIDIA;
    error = "显示器不是 NVIDIA 输出 (" + NvStatusText(idStatus) + ")";
    return false;
  }
  capabilities = {};
  capabilities.version = NV_HDR_CAPABILITIES_VER;
  const NvAPI_Status hdrStatus = api.getHdrCapabilities(displayId, &capabilities);
  if (hdrStatus != NVAPI_OK)
  {
    status = TVLED_ERR_NOT_TV_LED;
    error = "无法读取 NVIDIA HDR 能力 (" + NvStatusText(hdrStatus) + ")";
    return false;
  }
  if (!capabilities.isDolbyVisionSupported)
  {
    status = TVLED_ERR_NOT_TV_LED;
    error = "显示器不报告 Dolby Vision 支持";
    return false;
  }
  const auto& dv = capabilities.dv_static_metadata;
  if (!(dv.VSVDB_version < 2 || dv.interface_supported_by_sink >= 2))
  {
    status = TVLED_ERR_NOT_TV_LED;
    error = "显示器只声明低延迟（player-led）Dolby Vision，不能启用 TV-led 隧道";
    return false;
  }
  return true;
}

std::optional<NV_HDR_COLOR_DATA> GetHdr(NvApi& api, NvU32 displayId)
{
  NV_HDR_COLOR_DATA hdr{};
  hdr.version = NV_HDR_COLOR_DATA_VER;
  hdr.cmd = NV_HDR_CMD_GET;
  if (api.hdrColorControl(displayId, &hdr) != NVAPI_OK)
    return {};
  return hdr;
}

NvAPI_Status SetHdr(NvApi& api, NvU32 displayId, NV_HDR_COLOR_DATA hdr)
{
  hdr.version = NV_HDR_COLOR_DATA_VER;
  hdr.cmd = NV_HDR_CMD_SET;
  return api.hdrColorControl(displayId, &hdr);
}

bool ReportedSdr(NvApi& api, NvU32 displayId)
{
  NV_DISPLAY_OUTPUT_MODE mode{};
  return api.getOutputMode(displayId, &mode) == NVAPI_OK && mode == NV_DISPLAY_OUTPUT_MODE_SDR;
}

std::optional<NV_TIMING> GetTiming(NvApi& api,
                                   NvU32 displayId,
                                   NV_TIMING_OVERRIDE type)
{
  NV_TIMING_INPUT input{};
  input.version = NV_TIMING_INPUT_VER;
  input.type = type;
  NV_TIMING timing{};
  if (api.getTiming(displayId, &input, &timing) != NVAPI_OK)
    return {};
  return timing;
}

bool IsMovieTiming(const NV_TIMING& timing, const HdmiVicFormat& format)
{
  const NvU32 exactRrx1k =
      (format.numerator * 1000u + format.denominator / 2u) / format.denominator;
  const auto withinOne = [](NvU32 value, NvU32 expected)
  { return value + 1 >= expected && value <= expected + 1; };
  return timing.HVisible == format.width && timing.VVisible == format.height &&
         timing.HBorder == 0 && timing.VBorder == 0 && timing.HTotal == format.hTotal &&
         timing.VTotal == format.vTotal && withinOne(timing.pclk, format.pclk) &&
         timing.HFrontPorch == format.hFrontPorch && timing.HSyncWidth == format.hSyncWidth &&
         timing.VFrontPorch == format.vFrontPorch && timing.VSyncWidth == format.vSyncWidth &&
         timing.HSyncPol == 0 && timing.VSyncPol == 0 && timing.interlaced == 0 &&
         (withinOne(timing.etc.rrx1k, format.rrx1k) ||
          withinOne(timing.etc.rrx1k, exactRrx1k));
}

bool CheckFullscreen(HWND hwnd,
                     IDXGISwapChain* swapchain,
                     bool allowBorderless,
                     tvled_fullscreen_info* out,
                     tvled_status& status,
                     std::string& error)
{
  status = TVLED_OK;
  tvled_fullscreen_info info{};
  info.struct_size = sizeof(info);
  if (!hwnd || !IsWindow(hwnd))
  {
    status = TVLED_ERR_INVALID_ARGUMENT;
    error = "窗口句柄无效";
    return false;
  }
  if (IsIconic(hwnd))
  {
    status = TVLED_ERR_NOT_FULLSCREEN;
    error = "窗口已最小化";
    return false;
  }

  MONITORINFO monitor{};
  monitor.cbSize = sizeof(monitor);
  if (!GetMonitorInfoW(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &monitor))
  {
    status = TVLED_ERR_NOT_FULLSCREEN;
    error = "无法读取窗口所在显示器";
    return false;
  }
  RECT window{};
  if (!GetWindowRect(hwnd, &window))
  {
    status = TVLED_ERR_NOT_FULLSCREEN;
    error = "无法读取窗口矩形";
    return false;
  }
  info.window_left = window.left;
  info.window_top = window.top;
  info.window_right = window.right;
  info.window_bottom = window.bottom;
  info.monitor_left = monitor.rcMonitor.left;
  info.monitor_top = monitor.rcMonitor.top;
  info.monitor_right = monitor.rcMonitor.right;
  info.monitor_bottom = monitor.rcMonitor.bottom;

  const bool covers =
      window.left <= monitor.rcMonitor.left && window.top <= monitor.rcMonitor.top &&
      window.right >= monitor.rcMonitor.right && window.bottom >= monitor.rcMonitor.bottom;
  if (covers)
    info.flags |= TVLED_FULLSCREEN_COVERS_MONITOR;

  bool exclusive = false;
  if (swapchain)
  {
    BOOL fullscreen = FALSE;
    if (SUCCEEDED(swapchain->GetFullscreenState(&fullscreen, nullptr)) && fullscreen)
    {
      exclusive = true;
      info.flags |= TVLED_FULLSCREEN_EXCLUSIVE;
    }

    DXGI_SWAP_CHAIN_DESC1 desc1{};
    IDXGISwapChain1* chain1 = nullptr;
    if (SUCCEEDED(swapchain->QueryInterface(IID_IDXGISwapChain1,
                                            reinterpret_cast<void**>(&chain1))) &&
        chain1)
    {
      if (SUCCEEDED(chain1->GetDesc1(&desc1)))
      {
        info.swapchain_width = desc1.Width;
        info.swapchain_height = desc1.Height;
        info.swapchain_format = static_cast<uint32_t>(desc1.Format);
      }
      chain1->Release();
    }
    if (!info.swapchain_width)
    {
      DXGI_SWAP_CHAIN_DESC desc{};
      if (SUCCEEDED(swapchain->GetDesc(&desc)))
      {
        info.swapchain_width = desc.BufferDesc.Width;
        info.swapchain_height = desc.BufferDesc.Height;
        info.swapchain_format = static_cast<uint32_t>(desc.BufferDesc.Format);
      }
    }
    const bool formatOk = info.swapchain_format == DXGI_FORMAT_B8G8R8A8_UNORM ||
                          info.swapchain_format == DXGI_FORMAT_R8G8B8A8_UNORM;
    const bool sizeOk =
        info.swapchain_width == static_cast<uint32_t>(monitor.rcMonitor.right - monitor.rcMonitor.left) &&
        info.swapchain_height == static_cast<uint32_t>(monitor.rcMonitor.bottom - monitor.rcMonitor.top);
    if (formatOk && sizeOk)
      info.flags |= TVLED_FULLSCREEN_SWAPCHAIN_MATCHES;
    if (!formatOk)
    {
      if (out)
        *out = info;
      status = TVLED_ERR_UNSUPPORTED;
      error = "交换链不是 8 位 BGRA8/RGBA8，无法承载 TV-led 隧道";
      return false;
    }
    if (!sizeOk)
    {
      if (out)
        *out = info;
      status = TVLED_ERR_MODE_MISMATCH;
      error = "交换链尺寸与当前全屏分辨率不一致";
      return false;
    }
  }

  const HWND foreground = GetForegroundWindow();
  bool foregroundOk = foreground == hwnd;
  if (!foregroundOk && foreground && !exclusive)
  {
    wchar_t className[32]{};
    GetClassNameW(foreground, className, 32);
    if (std::wcscmp(className, L"Progman") == 0 || std::wcscmp(className, L"WorkerW") == 0)
      foregroundOk = true;
  }
  if (foregroundOk)
    info.flags |= TVLED_FULLSCREEN_FOREGROUND;

  if (!exclusive && covers && allowBorderless)
    info.flags |= TVLED_FULLSCREEN_BORDERLESS;

  if (out)
    *out = info;
  if (!covers || !foregroundOk)
  {
    status = TVLED_ERR_NOT_FULLSCREEN;
    error = "播放器不是无遮挡的前台全屏窗口";
    return false;
  }
  if (!exclusive && !allowBorderless)
  {
    status = TVLED_ERR_NOT_FULLSCREEN;
    error = "需要独占全屏，或显式允许覆盖监视器的无边框全屏";
    return false;
  }
  return true;
}

bool ProbeInternal(ID3D11Device* device,
                   HWND hwnd,
                   tvled_display_caps& caps,
                   tvled_status& status,
                   std::string& error)
{
  status = TVLED_OK;
  caps = {};
  caps.struct_size = sizeof(caps);
  const std::wstring gdiName = MonitorDeviceName(hwnd);
  if (gdiName.empty())
  {
    status = TVLED_ERR_INVALID_ARGUMENT;
    error = "无法确定窗口所在显示器";
    return false;
  }
  CopyText(caps.display_name, sizeof(caps.display_name), Utf8FromWide(gdiName.c_str()));

  const std::optional<DisplayTarget> target = FindTarget(gdiName);
  if (!target)
  {
    status = TVLED_ERR_NOT_HDMI;
    error = "当前显示器没有活动的 Windows 显示路径";
    return false;
  }
  const ActiveDisplay active = GetActiveDisplay(*target);
  if (!active.hdmi)
  {
    status = TVLED_ERR_NOT_HDMI;
    error = "当前输出不是 HDMI";
    return false;
  }
  caps.flags |= TVLED_CAP_HDMI;

  LUID deviceLuid{};
  std::string adapterName;
  if (!GetDeviceAdapter(device, deviceLuid, adapterName, error))
  {
    status = TVLED_ERR_UNSUPPORTED;
    return false;
  }
  CopyText(caps.adapter_name, sizeof(caps.adapter_name), adapterName);
  if (deviceLuid.LowPart != target->adapterId.LowPart ||
      deviceLuid.HighPart != target->adapterId.HighPart)
  {
    status = TVLED_ERR_UNSUPPORTED;
    error = "D3D11 设备与显示器不在同一适配器";
    return false;
  }
  caps.flags |= TVLED_CAP_MATCHING_ADAPTER;

  NvApiLease lease;
  if (!lease.Acquire(error))
  {
    status = TVLED_ERR_NOT_NVIDIA;
    return false;
  }
  NvU32 displayId = 0;
  NV_HDR_CAPABILITIES capabilities{};
  if (!FindStandardDolbyVisionDisplay(gdiName, Api(), displayId, capabilities, status, error))
    return false;
  caps.flags |= TVLED_CAP_NVIDIA | TVLED_CAP_DOLBY_VISION | TVLED_CAP_TV_LED;
  caps.vsvdb_version = capabilities.dv_static_metadata.VSVDB_version;
  caps.interface_supported_by_sink =
      capabilities.dv_static_metadata.interface_supported_by_sink;
  caps.current_width = active.width;
  caps.current_height = active.height;
  if (active.refreshRate.Numerator && active.refreshRate.Denominator)
  {
    caps.refresh_num = active.refreshRate.Numerator;
    caps.refresh_den = active.refreshRate.Denominator;
  }
  else
  {
    caps.refresh_num = static_cast<uint32_t>(std::lround(active.refresh * 1000.0));
    caps.refresh_den = 1000;
  }

  const NvU32 code = capabilities.dv_static_metadata.target_max_luminance;
  std::optional<unsigned> peakPq;
  if (capabilities.dv_static_metadata.VSVDB_version == 0 && code <= 4095)
    peakPq = code;
  else if (capabilities.dv_static_metadata.VSVDB_version == 1 && code <= 127)
    peakPq = DVTUNNEL::NitsToPq(100.0 + 50.0 * code);
  else if (capabilities.dv_static_metadata.VSVDB_version == 2 && code <= 31)
    peakPq = 2055 + 65 * code;
  caps.display_peak_pq = peakPq.value_or(0);

  const std::optional<NV_HDR_COLOR_DATA> hdr = GetHdr(Api(), displayId);
  if (hdr && (hdr->hdrMode == NV_HDR_MODE_OFF || hdr->hdrMode == NV_HDR_MODE_SDR) &&
      ReportedSdr(Api(), displayId))
    caps.flags |= TVLED_CAP_SDR_DESKTOP;

  CopyText(caps.status, sizeof(caps.status), "TV-led Dolby Vision 硬件能力可用");
  return true;
}

} // namespace

struct tvled_display
{
  HWND hwnd = nullptr;
  ID3D11Device* device = nullptr;
  ID3D11DeviceContext* context = nullptr;
  LUID adapterId{};
  UINT32 targetId = 0;
  std::wstring gdiName;
  NvU32 displayId = 0;
  NV_HDR_COLOR_DATA originalHdr{};
  NV_TIMING originalTiming{};
  const HdmiVicFormat* format = nullptr;
  uint32_t refreshNum = 0;
  uint32_t refreshDen = 1;
  uint32_t signalFlags = 0;
  IDXGISwapChain* swapchain = nullptr;
  std::unique_ptr<NvApiLease> lease;
  bool active = false;
  bool hdrApplied = false;
  bool timingApplied = false;
  bool timingRevertIssued = false;
};

namespace
{

void SetStoredSwapchain(tvled_display& display, IDXGISwapChain* swapchain)
{
  if (display.swapchain == swapchain)
    return;
  if (display.swapchain)
    display.swapchain->Release();
  display.swapchain = swapchain;
  if (display.swapchain)
    display.swapchain->AddRef();
}

bool VerifyHdrState(NvApi& api, const tvled_display& display, NV_HDR_COLOR_DATA& observed)
{
  const std::optional<NV_HDR_COLOR_DATA> hdr = GetHdr(api, display.displayId);
  if (!hdr)
    return false;
  observed = *hdr;
  return observed.hdrMode == NV_HDR_MODE_DOLBY_VISION &&
         observed.hdrColorFormat == NV_COLOR_FORMAT_RGB &&
         observed.hdrDynamicRange == NV_DYNAMIC_RANGE_VESA && observed.hdrBpc == NV_BPC_8;
}

bool VerifyTimingState(NvApi& api, const tvled_display& display, NV_TIMING& observed)
{
  const std::optional<NV_TIMING> timing = GetTiming(api, display.displayId, NV_TIMING_OVERRIDE_CURRENT);
  if (!timing || !display.format)
    return false;
  observed = *timing;
  return (observed.etc.status & 0xffffu) == kDolbyVisionTimingStatus &&
         IsMovieTiming(observed, *display.format);
}

void FillSignalState(const tvled_display& display,
                     const NV_HDR_COLOR_DATA& hdr,
                     const NV_TIMING& timing,
                     tvled_signal_state& state)
{
  state = {};
  state.struct_size = sizeof(state);
  state.flags = TVLED_SIGNAL_ACTIVE | TVLED_SIGNAL_MODE7_VERIFIED |
                TVLED_SIGNAL_TIMING_VERIFIED | TVLED_SIGNAL_RGB8_VERIFIED;
  state.width = display.format ? display.format->width : 0;
  state.height = display.format ? display.format->height : 0;
  state.refresh_num = display.refreshNum;
  state.refresh_den = display.refreshDen;
  state.hdr_mode = static_cast<int32_t>(hdr.hdrMode);
  state.color_format = static_cast<int32_t>(hdr.hdrColorFormat);
  state.dynamic_range = static_cast<int32_t>(hdr.hdrDynamicRange);
  state.bpc = static_cast<int32_t>(hdr.hdrBpc);
  state.timing_status = timing.etc.status;
}

bool RestoreHdr(NvApi& api, const tvled_display& display, std::string& error)
{
  auto waitForMode = [&](NV_HDR_MODE mode) -> bool
  {
    for (int attempt = 0; attempt < 10; ++attempt)
    {
      const std::optional<NV_HDR_COLOR_DATA> observed = GetHdr(api, display.displayId);
      if (observed && observed->hdrMode == mode)
        return true;
      std::this_thread::sleep_for(std::chrono::milliseconds(50));
    }
    return false;
  };
  auto tryMode = [&](NV_HDR_MODE mode) -> bool
  {
    NV_HDR_COLOR_DATA target = display.originalHdr;
    target.hdrMode = mode;
    if (SetHdr(api, display.displayId, target) != NVAPI_OK)
      return false;
    return waitForMode(mode);
  };

  if (tryMode(display.originalHdr.hdrMode))
    return true;

  // 先退出 Dolby Vision，避免桌面停留在错误信令；但原始模式未恢复时保留
  // 租约和状态，调用方仍可通过 tvled_display_disable 重试。
  bool fellBack = false;
  if (display.originalHdr.hdrMode != NV_HDR_MODE_SDR)
    fellBack = tryMode(NV_HDR_MODE_SDR);
  if (!fellBack && display.originalHdr.hdrMode != NV_HDR_MODE_OFF)
    fellBack = tryMode(NV_HDR_MODE_OFF);
  error = fellBack ? "未能恢复启用前的 HDR 模式，已先退出 Dolby Vision，可重试恢复"
                   : "NVAPI 无法退出 Dolby Vision 模式";
  return false;
}

bool RestoreTiming(NvApi& api, tvled_display& display, std::string& error)
{
  if (!display.timingApplied)
    return true;
  if (!display.timingRevertIssued)
  {
    NvU32 id = display.displayId;
    const NvAPI_Status status = api.revertCustomDisplayTrial(&id, 1);
    if (status != NVAPI_OK)
    {
      error = "恢复 HDMI_VIC timing 失败 (" + NvStatusText(status) + ")";
      return false;
    }
    display.timingRevertIssued = true;
  }
  for (int attempt = 0; attempt < 10; ++attempt)
  {
    const std::optional<NV_TIMING> timing =
        GetTiming(api, display.displayId, NV_TIMING_OVERRIDE_CURRENT);
    if (timing && (timing->etc.status & 0xffffu) != kDolbyVisionTimingStatus)
      return true;
    std::this_thread::sleep_for(std::chrono::milliseconds(50));
  }
  error = "HDMI_VIC 0 标签在恢复后仍然存在";
  return false;
}

bool DisableInternal(tvled_display& display, std::string& error)
{
  if (!display.lease)
  {
    display.active = false;
    display.hdrApplied = false;
    display.timingApplied = false;
    display.timingRevertIssued = false;
    display.signalFlags = 0;
    display.format = nullptr;
    SetStoredSwapchain(display, nullptr);
    return true;
  }

  display.active = false;
  bool hdrOk = true;
  bool timingOk = true;
  if (display.hdrApplied)
    hdrOk = RestoreHdr(Api(), display, error);
  if (display.timingApplied)
    timingOk = RestoreTiming(Api(), display, error);

  if (hdrOk)
    display.hdrApplied = false;
  if (timingOk)
  {
    display.timingApplied = false;
    display.timingRevertIssued = false;
  }
  if (!hdrOk || !timingOk)
    return false;

  display.signalFlags = 0;
  display.format = nullptr;
  SetStoredSwapchain(display, nullptr);
  display.lease->Release();
  display.lease.reset();
  return true;
}

bool EnableInternal(tvled_display& display,
                    IDXGISwapChain* swapchain,
                    const tvled_signal_desc& signal,
                    tvled_signal_state* outState,
                    tvled_status& status,
                    std::string& error)
{
  status = TVLED_OK;
  if (display.lease && !display.active)
  {
    status = TVLED_ERR_SIGNAL;
    error = "上次 TV-led 信令尚未完全恢复，请先重试 tvled_display_disable";
    return false;
  }
  if (display.active)
  {
    const double requestedFps =
        static_cast<double>(signal.fps_num) / static_cast<double>(signal.fps_den);
    const double activeFps =
        display.refreshDen ? static_cast<double>(display.refreshNum) /
                                 static_cast<double>(display.refreshDen)
                           : 0.0;
    if (!display.format || display.format->width != signal.width ||
        display.format->height != signal.height ||
        std::abs(requestedFps - activeFps) >= 0.01)
    {
      status = TVLED_ERR_MODE_MISMATCH;
      error = "已启用的 TV-led 信令模式与本次请求不一致";
      return false;
    }

    IDXGISwapChain* checkedSwapchain = swapchain ? swapchain : display.swapchain;
    tvled_fullscreen_info fullscreen{};
    const bool allowBorderless = (signal.flags & TVLED_SIGNAL_ALLOW_BORDERLESS) != 0;
    if (!CheckFullscreen(display.hwnd, checkedSwapchain, allowBorderless, &fullscreen, status,
                         error))
      return false;
    if (!(fullscreen.flags & TVLED_FULLSCREEN_SWAPCHAIN_MATCHES))
    {
      status = TVLED_ERR_UNSUPPORTED;
      error = "全屏交换链不是匹配的 8 位 BGRA8/RGBA8 纹理";
      return false;
    }

    NV_HDR_COLOR_DATA hdr{};
    NV_TIMING timing{};
    if (!VerifyHdrState(Api(), display, hdr) || !VerifyTimingState(Api(), display, timing))
    {
      status = TVLED_ERR_VERIFY;
      error = "已启用的 TV-led 信令校验失败";
      return false;
    }
    SetStoredSwapchain(display, checkedSwapchain);
    display.signalFlags = signal.flags;
    if (outState)
      FillSignalState(display, hdr, timing, *outState);
    return true;
  }

  auto lease = std::make_unique<NvApiLease>();
  if (!lease->Acquire(error))
  {
    status = TVLED_ERR_NOT_NVIDIA;
    return false;
  }

  const std::wstring gdiName = MonitorDeviceName(display.hwnd);
  const std::optional<DisplayTarget> target = FindTarget(gdiName);
  if (!target)
  {
    status = TVLED_ERR_NOT_HDMI;
    error = "当前显示器没有活动显示路径";
    return false;
  }
  const ActiveDisplay active = GetActiveDisplay(*target);
  if (!active.hdmi)
  {
    status = TVLED_ERR_NOT_HDMI;
    error = "当前输出不是 HDMI";
    return false;
  }
  const HdmiVicFormat* format =
      FormatFor(signal.width, signal.height,
                static_cast<double>(signal.fps_num) / static_cast<double>(signal.fps_den));
  if (!format)
  {
    status = TVLED_ERR_UNSUPPORTED;
    error = "目标分辨率或帧率不在 TV-led HDMI_VIC 支持表内";
    return false;
  }
  if (!active.format || active.format != format ||
      std::abs(active.refresh -
               static_cast<double>(signal.fps_num) / static_cast<double>(signal.fps_den)) >= 0.01)
  {
    status = TVLED_ERR_MODE_MISMATCH;
    error = "当前显示器模式与请求的 TV-led 模式不一致，本后端不会切换全局显示模式";
    return false;
  }

  tvled_fullscreen_info fullscreen{};
  const bool allowBorderless = (signal.flags & TVLED_SIGNAL_ALLOW_BORDERLESS) != 0;
  if (!CheckFullscreen(display.hwnd, swapchain, allowBorderless, &fullscreen, status, error))
    return false;
  if (!(fullscreen.flags & TVLED_FULLSCREEN_SWAPCHAIN_MATCHES))
  {
    status = TVLED_ERR_UNSUPPORTED;
    error = "全屏交换链不是匹配的 8 位 BGRA8/RGBA8 纹理";
    return false;
  }

  NvU32 displayId = 0;
  NV_HDR_CAPABILITIES capabilities{};
  if (!FindStandardDolbyVisionDisplay(gdiName, Api(), displayId, capabilities, status, error))
    return false;
  const std::optional<NV_HDR_COLOR_DATA> hdr = GetHdr(Api(), displayId);
  if (!hdr)
  {
    status = TVLED_ERR_SIGNAL;
    error = "无法读取当前 HDR 模式";
    return false;
  }
  if (hdr->hdrMode != NV_HDR_MODE_OFF && hdr->hdrMode != NV_HDR_MODE_SDR)
  {
    status = TVLED_ERR_SIGNAL;
    error = "TV-led 输出要求 SDR 桌面，当前 HDR 模式不是 OFF/SDR";
    return false;
  }
  if (!ReportedSdr(Api(), displayId))
  {
    status = TVLED_ERR_SIGNAL;
    error = "NVIDIA 驱动未报告 SDR 输出模式";
    return false;
  }

  NV_GET_VRR_INFO vrr{};
  vrr.version = NV_GET_VRR_INFO_VER;
  const NvAPI_Status vrrStatus = Api().getVrrInfo(displayId, &vrr);
  if (vrrStatus == NVAPI_OK && vrr.bIsDisplayInVRRMode)
  {
    status = TVLED_ERR_SIGNAL;
    error = "显示器当前处于 VRR/G-SYNC 模式，TV-led 信令不可靠";
    return false;
  }

  const std::optional<NV_TIMING> timing = GetTiming(Api(), displayId, NV_TIMING_OVERRIDE_CURRENT);
  if (!timing)
  {
    status = TVLED_ERR_SIGNAL;
    error = "无法读取当前 NVAPI timing";
    return false;
  }
  if ((timing->etc.status & 0xffffu) == kDolbyVisionTimingStatus)
  {
    status = TVLED_ERR_SIGNAL;
    error = "当前 HDMI_VIC timing 已经被标记，拒绝覆盖其他进程的信令";
    return false;
  }
  if (!IsMovieTiming(*timing, *format))
  {
    status = TVLED_ERR_MODE_MISMATCH;
    error = "当前 NVAPI timing 与 HDMI_VIC 支持表不匹配";
    return false;
  }

  display.adapterId = target->adapterId;
  display.targetId = target->id;
  display.gdiName = gdiName;
  display.displayId = displayId;
  display.originalHdr = *hdr;
  display.originalTiming = *timing;
  display.format = format;
  display.refreshNum = signal.fps_num;
  display.refreshDen = signal.fps_den;
  display.signalFlags = signal.flags;
  display.lease = std::move(lease);
  SetStoredSwapchain(display, swapchain);

  NV_TIMING tagged = *timing;
  tagged.etc.status = (tagged.etc.status & 0xffff0000u) | kDolbyVisionTimingStatus;
  NV_CUSTOM_DISPLAY custom{};
  custom.version = NV_CUSTOM_DISPLAY_VER;
  custom.width = format->width;
  custom.height = format->height;
  custom.depth = 32;
  custom.colorFormat = NV_FORMAT_A8R8G8B8;
  custom.srcPartition = {0.0f, 0.0f, 1.0f, 1.0f};
  custom.xRatio = 1.0f;
  custom.yRatio = 1.0f;
  custom.timing = tagged;
  NvU32 id = displayId;
  const NvAPI_Status timingStatus = Api().tryCustomDisplay(&id, 1, &custom);
  if (timingStatus != NVAPI_OK)
  {
    status = TVLED_ERR_SIGNAL;
    error = "NVIDIA 拒绝 HDMI_VIC 0 临时 timing (" + NvStatusText(timingStatus) + ")";
    DisableInternal(display, error);
    return false;
  }
  display.timingApplied = true;
  display.timingRevertIssued = false;

  NV_TIMING observedTiming{};
  bool timingReady = false;
  for (int attempt = 0; attempt < 20; ++attempt)
  {
    if (VerifyTimingState(Api(), display, observedTiming))
    {
      timingReady = true;
      break;
    }
    std::this_thread::sleep_for(std::chrono::milliseconds(50));
  }
  if (!timingReady)
  {
    status = TVLED_ERR_VERIFY;
    error = "HDMI_VIC 0 timing 未生效";
    DisableInternal(display, error);
    return false;
  }

  NV_HDR_COLOR_DATA dv = display.originalHdr;
  dv.version = NV_HDR_COLOR_DATA_VER;
  dv.cmd = NV_HDR_CMD_SET;
  dv.hdrMode = NV_HDR_MODE_DOLBY_VISION;
  dv.hdrColorFormat = NV_COLOR_FORMAT_RGB;
  dv.hdrDynamicRange = NV_DYNAMIC_RANGE_VESA;
  dv.hdrBpc = NV_BPC_8;
  display.hdrApplied = true;
  const NvAPI_Status setStatus = SetHdr(Api(), displayId, dv);
  NV_HDR_COLOR_DATA observedHdr{};
  const bool hdrVerified = VerifyHdrState(Api(), display, observedHdr);
  if (setStatus != NVAPI_OK || !hdrVerified)
  {
    status = setStatus != NVAPI_OK ? TVLED_ERR_SIGNAL : TVLED_ERR_VERIFY;
    error = "NVAPI 拒绝或未回读验证 Dolby Vision 模式 7 (" + NvStatusText(setStatus) + ")";
    DisableInternal(display, error);
    return false;
  }

  display.active = true;
  if (outState)
    FillSignalState(display, observedHdr, observedTiming, *outState);
  return true;
}

} // namespace

extern "C" TVLED_API tvled_status TVLED_CALL tvled_display_probe(void* device,
                                                                  void* hwnd,
                                                                  tvled_display_caps* out_caps)
{
  if (!out_caps || out_caps->struct_size < sizeof(tvled_display_caps))
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "display_caps 结构不完整");
  tvled_display_caps caps{};
  caps.struct_size = sizeof(caps);
  std::string error;
  tvled_status status = TVLED_OK;
  const bool ok = ProbeInternal(static_cast<ID3D11Device*>(device),
                                static_cast<HWND>(hwnd), caps, status, error);
  caps.status[sizeof(caps.status) - 1] = '\0';
  if (!ok)
  {
    CopyText(caps.status, sizeof(caps.status), error);
    *out_caps = caps;
    return tvled_fail(status, error);
  }
  *out_caps = caps;
  tvled_set_error("");
  return TVLED_OK;
}

extern "C" TVLED_API tvled_status TVLED_CALL tvled_display_create(void* device,
                                                                  void* context,
                                                                  void* hwnd,
                                                                  tvled_display** out_display)
{
  if (!out_display)
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "out_display 为空");
  *out_display = nullptr;
  if (!device || !hwnd)
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "device 或 hwnd 为空");

  tvled_display_caps caps{};
  caps.struct_size = sizeof(caps);
  std::string error;
  tvled_status status = TVLED_OK;
  if (!ProbeInternal(static_cast<ID3D11Device*>(device), static_cast<HWND>(hwnd), caps, status,
                     error))
    return tvled_fail(status, error);

  auto* display = new tvled_display();
  display->hwnd = static_cast<HWND>(hwnd);
  display->device = static_cast<ID3D11Device*>(device);
  display->context = static_cast<ID3D11DeviceContext*>(context);
  display->gdiName = MonitorDeviceName(display->hwnd);
  *out_display = display;
  tvled_set_error("");
  return TVLED_OK;
}

extern "C" TVLED_API void TVLED_CALL tvled_display_destroy(tvled_display* display)
{
  if (!display)
    return;
  std::string ignored;
  // destroy 没有返回值，尽量多给驱动几次回读恢复的机会；若仍失败，至少
  // DisableInternal 已先尝试退出 Dolby Vision 模式。
  for (int attempt = 0; attempt < 3; ++attempt)
  {
    if (DisableInternal(*display, ignored))
      break;
    std::this_thread::sleep_for(std::chrono::milliseconds(100));
  }
  delete display;
}

extern "C" TVLED_API tvled_status TVLED_CALL tvled_display_check_fullscreen(
    tvled_display* display,
    void* swapchain,
    tvled_fullscreen_info* out_info)
{
  if (!display)
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "display 为空");
  if (display->lease && !display->active &&
      (display->hdrApplied || display->timingApplied))
  {
    return tvled_fail(TVLED_ERR_SIGNAL,
                      "TV-led 信令恢复尚未完成，不能继续按已启用状态输出");
  }
  if (!out_info || out_info->struct_size < sizeof(tvled_fullscreen_info))
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "fullscreen_info 结构不完整");
  std::string error;
  tvled_status status = TVLED_OK;
  tvled_fullscreen_info info{};
  info.struct_size = sizeof(info);
  if (!CheckFullscreen(display->hwnd, static_cast<IDXGISwapChain*>(swapchain), true, &info, status,
                       error))
  {
    *out_info = info;
    return tvled_fail(status, error);
  }
  *out_info = info;
  tvled_set_error("");
  return TVLED_OK;
}

extern "C" TVLED_API tvled_status TVLED_CALL tvled_display_enable(
    tvled_display* display,
    void* swapchain,
    const tvled_signal_desc* signal,
    tvled_signal_state* out_state)
{
  if (!display)
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "display 为空");
  if (!swapchain)
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "swapchain 为空");
  if (!signal || signal->struct_size < sizeof(tvled_signal_desc))
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "signal_desc 结构不完整");
  if (!signal->fps_num || !signal->fps_den || !signal->width || !signal->height)
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "signal_desc 缺少有效模式或帧率");
  if (out_state && out_state->struct_size < sizeof(tvled_signal_state))
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "signal_state 结构不完整");
  std::string error;
  tvled_status status = TVLED_OK;
  tvled_signal_state state{};
  state.struct_size = sizeof(state);
  if (!EnableInternal(*display, static_cast<IDXGISwapChain*>(swapchain), *signal,
                      out_state ? &state : nullptr, status, error))
    return tvled_fail(status, error);
  if (out_state)
    *out_state = state;
  tvled_set_error("");
  return TVLED_OK;
}

extern "C" TVLED_API tvled_status TVLED_CALL tvled_display_verify(tvled_display* display,
                                                                   tvled_signal_state* out_state)
{
  if (!display)
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "display 为空");
  if (!out_state || out_state->struct_size < sizeof(tvled_signal_state))
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "signal_state 结构不完整");
  if (!display->active || !display->lease)
    return tvled_fail(TVLED_ERR_SIGNAL, "TV-led 信令未启用");

  std::string error;
  tvled_status status = TVLED_OK;
  tvled_fullscreen_info fullscreen{};
  const bool allowBorderless = (display->signalFlags & TVLED_SIGNAL_ALLOW_BORDERLESS) != 0;
  if (!CheckFullscreen(display->hwnd, display->swapchain, allowBorderless, &fullscreen, status,
                       error))
    return tvled_fail(status, error);
  if (!(fullscreen.flags & TVLED_FULLSCREEN_SWAPCHAIN_MATCHES))
    return tvled_fail(TVLED_ERR_VERIFY, "回读的全屏交换链不再是匹配的 8 位纹理");
  NV_HDR_COLOR_DATA hdr{};
  NV_TIMING timing{};
  if (!VerifyHdrState(Api(), *display, hdr))
    return tvled_fail(TVLED_ERR_VERIFY, "回读的 HDR 模式不是 RGB/VESA/8bpc 的 Dolby Vision 模式 7");
  if (!VerifyTimingState(Api(), *display, timing))
    return tvled_fail(TVLED_ERR_VERIFY, "回读的 HDMI_VIC 0 timing 标签缺失或不匹配");
  tvled_signal_state state{};
  FillSignalState(*display, hdr, timing, state);
  *out_state = state;
  tvled_set_error("");
  return TVLED_OK;
}

extern "C" TVLED_API tvled_status TVLED_CALL tvled_display_disable(tvled_display* display)
{
  if (!display)
    return tvled_fail(TVLED_ERR_INVALID_ARGUMENT, "display 为空");
  std::string error;
  const bool ok = DisableInternal(*display, error);
  if (!ok)
    return tvled_fail(TVLED_ERR_SIGNAL, error);
  tvled_set_error("");
  return TVLED_OK;
}
