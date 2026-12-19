/*
 * TV-led 覆盖层标准 FATE 运行器。
 *
 * 读取 fate/samples 下的样例输入，把被测 DLL 或内部元数据函数的输出写入
 * 工作目录，并与 fate/ref 下的独立参考输出逐字节比较。
 */

#include "tvled_bridge.h"
#include "DvMappingTables.h"
#include "DvRpuTransport.h"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#include <bcrypt.h>
#include <d3d11.h>
#include <wrl/client.h>

#include <algorithm>
#include <array>
#include <cctype>
#include <cstdint>
#include <cstring>
#include <filesystem>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <iterator>
#include <optional>
#include <sstream>
#include <string>
#include <vector>

using Microsoft::WRL::ComPtr;
using namespace DVTUNNEL;

namespace
{

namespace fs = std::filesystem;

std::string ReadText(const fs::path& path)
{
  std::ifstream input(path, std::ios::binary);
  if (!input)
    return {};
  std::ostringstream stream;
  stream << input.rdbuf();
  return stream.str();
}

std::vector<std::uint8_t> ReadHex(const fs::path& path)
{
  std::string text = ReadText(path);
  text.erase(std::remove_if(text.begin(), text.end(),
                            [](unsigned char c) { return std::isspace(c) != 0; }),
             text.end());
  std::vector<std::uint8_t> bytes;
  if (text.size() % 2)
    return bytes;
  bytes.reserve(text.size() / 2);
  for (std::size_t i = 0; i < text.size(); i += 2)
  {
    auto digit = [](char c) -> int
    {
      if (c >= '0' && c <= '9')
        return c - '0';
      if (c >= 'a' && c <= 'f')
        return c - 'a' + 10;
      if (c >= 'A' && c <= 'F')
        return c - 'A' + 10;
      return -1;
    };
    const int hi = digit(text[i]);
    const int lo = digit(text[i + 1]);
    if (hi < 0 || lo < 0)
      return {};
    bytes.push_back(static_cast<std::uint8_t>((hi << 4) | lo));
  }
  return bytes;
}

std::string ToHex(const std::uint8_t* data, std::size_t size)
{
  static constexpr char kHex[] = "0123456789abcdef";
  std::string out;
  out.resize(size * 2);
  for (std::size_t i = 0; i < size; ++i)
  {
    out[i * 2] = kHex[data[i] >> 4];
    out[i * 2 + 1] = kHex[data[i] & 15];
  }
  return out;
}

std::string ToHex(const std::vector<std::uint8_t>& bytes)
{
  return ToHex(bytes.data(), bytes.size());
}

void WriteText(const fs::path& path, const std::string& text)
{
  fs::create_directories(path.parent_path());
  std::ofstream output(path, std::ios::binary);
  output << text;
}

std::string Sha256Hex(const std::vector<std::uint8_t>& data)
{
  BCRYPT_ALG_HANDLE algorithm = nullptr;
  if (BCryptOpenAlgorithmProvider(&algorithm, BCRYPT_SHA256_ALGORITHM, nullptr, 0) < 0)
    return {};
  std::array<std::uint8_t, 32> digest{};
  const NTSTATUS status =
      BCryptHash(algorithm, nullptr, 0, const_cast<PUCHAR>(data.data()),
                 static_cast<ULONG>(data.size()), digest.data(), static_cast<ULONG>(digest.size()));
  BCryptCloseAlgorithmProvider(algorithm, 0);
  if (status < 0)
    return {};
  return ToHex(digest.data(), digest.size());
}

std::string DescribeMetadata(const tvled_metadata_info& info)
{
  std::ostringstream out;
  out << "verdict=" << info.verdict << " mapping=" << info.mapping_mode
      << " residual=" << ((info.flags & TVLED_PACKED_RESIDUAL) ? 1 : 0)
      << " mmr=" << ((info.flags & TVLED_PACKED_MMR_CHROMA) ? 1 : 0)
      << " profile=" << info.profile << " compat=" << info.compatibility_id;
  return out.str();
}

struct Dll
{
  HMODULE module = nullptr;
  decltype(&tvled_abi_version) abiVersion = nullptr;
  decltype(&tvled_metadata_classify) classify = nullptr;
  decltype(&tvled_packer_create) packerCreate = nullptr;
  decltype(&tvled_packer_destroy) packerDestroy = nullptr;
  decltype(&tvled_packer_pack) pack = nullptr;
  decltype(&tvled_packer_composite_gui) compositeGui = nullptr;
  decltype(&tvled_last_error) lastError = nullptr;
  decltype(&tvled_display_probe) displayProbe = nullptr;

  bool Load(const fs::path& path)
  {
    const fs::path absolute = fs::absolute(path);
    module = LoadLibraryExW(absolute.c_str(), nullptr,
                            LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!module)
      return false;
    auto get = [this](const char* name) { return reinterpret_cast<void*>(GetProcAddress(module, name)); };
    abiVersion = reinterpret_cast<decltype(abiVersion)>(get("tvled_abi_version"));
    classify = reinterpret_cast<decltype(classify)>(get("tvled_metadata_classify"));
    packerCreate = reinterpret_cast<decltype(packerCreate)>(get("tvled_packer_create"));
    packerDestroy = reinterpret_cast<decltype(packerDestroy)>(get("tvled_packer_destroy"));
    pack = reinterpret_cast<decltype(pack)>(get("tvled_packer_pack"));
    compositeGui = reinterpret_cast<decltype(compositeGui)>(get("tvled_packer_composite_gui"));
    lastError = reinterpret_cast<decltype(lastError)>(get("tvled_last_error"));
    displayProbe = reinterpret_cast<decltype(displayProbe)>(get("tvled_display_probe"));
    return abiVersion && classify && packerCreate && packerDestroy && pack && compositeGui &&
           lastError && displayProbe;
  }

  ~Dll()
  {
    if (module)
      FreeLibrary(module);
  }
};

bool CreateDevice(ComPtr<ID3D11Device>& device, ComPtr<ID3D11DeviceContext>& context)
{
  const D3D_FEATURE_LEVEL levels[] = {D3D_FEATURE_LEVEL_11_1, D3D_FEATURE_LEVEL_11_0};
  D3D_FEATURE_LEVEL selected{};
  HRESULT hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, 0, levels,
                                 static_cast<UINT>(std::size(levels)), D3D11_SDK_VERSION, &device,
                                 &selected, &context);
  if (FAILED(hr))
    hr = D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_WARP, nullptr, 0, levels,
                           static_cast<UINT>(std::size(levels)), D3D11_SDK_VERSION, &device,
                           &selected, &context);
  return SUCCEEDED(hr);
}

bool CreateP010(ComPtr<ID3D11Device>& device,
                const std::vector<std::uint8_t>& bytes,
                unsigned width,
                unsigned height,
                ComPtr<ID3D11Texture2D>& texture)
{
  const std::size_t expected = std::size_t{width} * height * 3;
  if (bytes.size() != expected)
    return false;
  D3D11_TEXTURE2D_DESC desc{};
  desc.Width = width;
  desc.Height = height;
  desc.MipLevels = 1;
  desc.ArraySize = 1;
  desc.Format = DXGI_FORMAT_P010;
  desc.SampleDesc.Count = 1;
  desc.Usage = D3D11_USAGE_DEFAULT;
  desc.BindFlags = D3D11_BIND_SHADER_RESOURCE;
  D3D11_SUBRESOURCE_DATA init{};
  init.pSysMem = bytes.data();
  init.SysMemPitch = width * 2;
  init.SysMemSlicePitch = width * 2;
  return SUCCEEDED(device->CreateTexture2D(&desc, &init, &texture));
}

bool CreateTarget(ComPtr<ID3D11Device>& device,
                  unsigned width,
                  unsigned height,
                  DXGI_FORMAT format,
                  ComPtr<ID3D11Texture2D>& texture)
{
  D3D11_TEXTURE2D_DESC desc{};
  desc.Width = width;
  desc.Height = height;
  desc.MipLevels = 1;
  desc.ArraySize = 1;
  desc.Format = format;
  desc.SampleDesc.Count = 1;
  desc.Usage = D3D11_USAGE_DEFAULT;
  desc.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
  return SUCCEEDED(device->CreateTexture2D(&desc, nullptr, &texture));
}

bool CreateGuiTexture(ComPtr<ID3D11Device>& device,
                      const std::vector<std::uint8_t>& rgba,
                      unsigned width,
                      unsigned height,
                      DXGI_FORMAT format,
                      ComPtr<ID3D11Texture2D>& texture)
{
  if (rgba.size() != std::size_t{width} * height * 4)
    return false;
  std::vector<std::uint8_t> upload = rgba;
  if (format == DXGI_FORMAT_B8G8R8A8_UNORM)
  {
    for (std::size_t i = 0; i < upload.size(); i += 4)
      std::swap(upload[i], upload[i + 2]);
  }
  D3D11_TEXTURE2D_DESC desc{};
  desc.Width = width;
  desc.Height = height;
  desc.MipLevels = 1;
  desc.ArraySize = 1;
  desc.Format = format;
  desc.SampleDesc.Count = 1;
  desc.Usage = D3D11_USAGE_DEFAULT;
  desc.BindFlags = D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE;
  D3D11_SUBRESOURCE_DATA init{};
  init.pSysMem = upload.data();
  init.SysMemPitch = width * 4;
  return SUCCEEDED(device->CreateTexture2D(&desc, &init, &texture));
}

std::vector<std::uint8_t> ReadLogicalRgba(ComPtr<ID3D11Device>& device,
                                         ComPtr<ID3D11DeviceContext>& context,
                                         ID3D11Texture2D* source,
                                         unsigned width,
                                         unsigned height,
                                         DXGI_FORMAT format)
{
  D3D11_TEXTURE2D_DESC desc{};
  source->GetDesc(&desc);
  desc.Usage = D3D11_USAGE_STAGING;
  desc.BindFlags = 0;
  desc.CPUAccessFlags = D3D11_CPU_ACCESS_READ;
  desc.MiscFlags = 0;
  ComPtr<ID3D11Texture2D> staging;
  if (FAILED(device->CreateTexture2D(&desc, nullptr, &staging)))
    return {};
  context->CopyResource(staging.Get(), source);
  D3D11_MAPPED_SUBRESOURCE mapped{};
  if (FAILED(context->Map(staging.Get(), 0, D3D11_MAP_READ, 0, &mapped)))
    return {};
  std::vector<std::uint8_t> rgba(std::size_t{width} * height * 4);
  for (unsigned y = 0; y < height; ++y)
  {
    const auto* row = static_cast<const std::uint8_t*>(mapped.pData) + y * mapped.RowPitch;
    for (unsigned x = 0; x < width; ++x)
    {
      const auto* pixel = row + x * 4;
      auto* out = rgba.data() + (std::size_t{y} * width + x) * 4;
      if (format == DXGI_FORMAT_B8G8R8A8_UNORM)
      {
        out[0] = pixel[2];
        out[1] = pixel[1];
        out[2] = pixel[0];
        out[3] = pixel[3];
      }
      else
      {
        std::memcpy(out, pixel, 4);
      }
    }
  }
  context->Unmap(staging.Get(), 0);
  return rgba;
}

std::string RunMetadataTest(const fs::path& sample,
                            Dll& dll,
                            const std::string& variant)
{
  const std::vector<std::uint8_t> blob = ReadHex(sample);
  tvled_metadata_info info{};
  info.struct_size = sizeof(info);
  const tvled_status status =
      dll.classify(blob.data(), blob.size(), 8, 1, &info);
  if (status != TVLED_OK)
    return "status=" + std::to_string(status) + "\n";

  DvCmv40Policy policy{};
  policy.append = variant == "cmv40" ? DvCmv40Append::ALWAYS : DvCmv40Append::OFF;
  const std::optional<DvDisplayMetadata> metadata =
      SerializeDisplayMetadata(blob.data(), blob.size(), policy);
  if (!metadata)
    return "serialize=null\n";
  const std::optional<std::vector<DvPacket>> packets = Packetize(metadata->bytes, 0);
  if (!packets)
    return "packets=null\n";
  std::vector<std::uint8_t> flat;
  for (const DvPacket& packet : *packets)
    flat.insert(flat.end(), packet.begin(), packet.end());
  return DescribeMetadata(info) + "\nserialized=" + ToHex(metadata->bytes) +
         "\npackets=" + ToHex(flat) + "\n";
}

std::string RunL5Test(const fs::path& sample)
{
  const std::vector<std::uint8_t> blob = ReadHex(sample);
  const std::optional<DvDisplayMetadata> metadata =
      SerializeDisplayMetadata(blob.data(), blob.size());
  if (!metadata)
    return "serialize=null\n";
  const auto before = Level5Offsets(metadata->bytes);
  std::vector<std::uint8_t> bytes = metadata->bytes;
  const DvPlacement placement{1920, 1080, 3840, 2160, {0, 0, 3840, 2160}};
  if (!before || !SetLevel5ActiveArea(bytes, &placement))
    return "active=null\n";
  const auto after = Level5Offsets(bytes);
  if (!after)
    return "active=null\n";
  std::ostringstream out;
  out << "offsets=" << (*before)[0] << "," << (*before)[1] << "," << (*before)[2] << ","
      << (*before)[3] << "\nscaled=" << (*after)[0] << "," << (*after)[1] << ","
      << (*after)[2] << "," << (*after)[3] << "\n";
  return out.str();
}

std::string RunSceneTest()
{
  CDvSceneTracker scene;
  const double times[] = {1.0, 1.0417, 1.0417, 60.0, 60.0, 60.0417, 30.0, 30.2, 31.2, 32.5};
  std::ostringstream out;
  out << "refresh=";
  for (std::size_t i = 0; i < std::size(times); ++i)
  {
    if (i)
      out << ",";
    out << (scene.Update(times[i]) ? 1 : 0);
  }
  out << "\n";
  return out.str();
}

std::string RunPackTest(Dll& dll,
                        const fs::path& sampleDir,
                        const std::string& metadataName,
                        int profile,
                        int compat,
                        bool withEl,
                        DXGI_FORMAT targetFormat,
                        int chromaLocation = 0)
{
  ComPtr<ID3D11Device> device;
  ComPtr<ID3D11DeviceContext> context;
  if (!CreateDevice(device, context))
    return "status=device_failed\n";

  const std::vector<std::uint8_t> metadata = ReadHex(sampleDir / metadataName);
  const std::vector<std::uint8_t> p010 = ReadHex(sampleDir / "p010_8x8.hex");
  ComPtr<ID3D11Texture2D> decoded;
  if (!CreateP010(device, p010, 8, 8, decoded))
    return "status=p010_failed\n";

  ComPtr<ID3D11Texture2D> enhancement;
  if (withEl)
  {
    const std::vector<std::uint8_t> el = ReadHex(sampleDir / "p010_el_4x4.hex");
    if (!CreateP010(device, el, 4, 4, enhancement))
      return "status=el_failed\n";
  }

  ComPtr<ID3D11Texture2D> target;
  if (!CreateTarget(device, 8, 8, targetFormat, target))
    return "status=target_failed\n";

  tvled_packer_options options{};
  options.struct_size = sizeof(options);
  options.scale_mode = TVLED_SCALE_CATMULL_ROM;
  tvled_packer* packer = nullptr;
  const tvled_status createStatus =
      dll.packerCreate(device.Get(), context.Get(), &options, &packer);
  if (createStatus != TVLED_OK)
    return "status=" + std::to_string(createStatus) + "\n";

  tvled_pack_frame frame{};
  frame.struct_size = sizeof(frame);
  frame.source_width = 8;
  frame.source_height = 8;
  frame.chroma_location = chromaLocation;
  frame.profile = profile;
  frame.compatibility_id = compat;
  frame.pts_seconds = 1.0;
  frame.dovi_metadata = metadata.data();
  frame.dovi_metadata_size = metadata.size();
  frame.decoded_texture = decoded.Get();
  frame.el_texture = enhancement.Get();
  frame.target_texture = target.Get();

  tvled_pack_info info{};
  info.struct_size = sizeof(info);
  const tvled_status status = dll.pack(packer, &frame, &info);
  std::ostringstream out;
  out << "status=" << status << "\n";
  if (status == TVLED_OK)
  {
    const std::vector<std::uint8_t> rgba =
        ReadLogicalRgba(device, context, target.Get(), 8, 8, targetFormat);
    out << "info=flags:" << info.flags << ",packets:" << info.packet_count
        << ",id:" << info.metadata_id << ",mapping:" << (info.flags & TVLED_PACKED_RESHAPE ? 0 : 1)
        << ",master:" << info.master_peak_nits << ",w:" << info.width << ",h:" << info.height
        << ",profile:" << info.profile << ",compat:" << info.compatibility_id << ",active:"
        << info.active_left << "," << info.active_right << "," << info.active_top << ","
        << info.active_bottom << "\nsha256=" << Sha256Hex(rgba) << "\npixels=" << ToHex(rgba)
        << "\n";
  }
  dll.packerDestroy(packer);
  return out.str();
}

std::string RunGuiTest(Dll& dll,
                       const fs::path& sampleDir,
                       const std::string& metadataName,
                       int profile,
                       int compat,
                       bool withEl,
                       DXGI_FORMAT carrierFormat,
                       DXGI_FORMAT guiFormat,
                       DXGI_FORMAT targetFormat,
                       float peakNits,
                       int rejectMode = 0)
{
  ComPtr<ID3D11Device> device;
  ComPtr<ID3D11DeviceContext> context;
  if (!CreateDevice(device, context))
    return "status=device_failed\n";

  const std::vector<std::uint8_t> metadata = ReadHex(sampleDir / metadataName);
  const std::vector<std::uint8_t> p010 = ReadHex(sampleDir / "p010_8x8.hex");
  const std::vector<std::uint8_t> guiBytes = ReadHex(sampleDir / "gui_8x8.hex");
  ComPtr<ID3D11Texture2D> decoded;
  if (!CreateP010(device, p010, 8, 8, decoded))
    return "status=p010_failed\n";

  ComPtr<ID3D11Texture2D> enhancement;
  if (withEl)
  {
    const std::vector<std::uint8_t> el = ReadHex(sampleDir / "p010_el_4x4.hex");
    if (!CreateP010(device, el, 4, 4, enhancement))
      return "status=el_failed\n";
  }

  ComPtr<ID3D11Texture2D> carrier;
  ComPtr<ID3D11Texture2D> target;
  ComPtr<ID3D11Texture2D> gui;
  if (!CreateTarget(device, 8, 8, carrierFormat, carrier) ||
      !CreateTarget(device, 8, 8, targetFormat, target) ||
      !CreateGuiTexture(device, guiBytes, 8, 8, guiFormat, gui))
    return "status=texture_failed\n";

  tvled_packer_options options{};
  options.struct_size = sizeof(options);
  options.scale_mode = TVLED_SCALE_CATMULL_ROM;
  tvled_packer* packer = nullptr;
  const tvled_status createStatus =
      dll.packerCreate(device.Get(), context.Get(), &options, &packer);
  if (createStatus != TVLED_OK)
    return "status=" + std::to_string(createStatus) + "\n";

  tvled_pack_frame frame{};
  frame.struct_size = sizeof(frame);
  frame.source_width = 8;
  frame.source_height = 8;
  frame.flags = TVLED_PACK_GUI_VISIBLE;
  frame.profile = profile;
  frame.compatibility_id = compat;
  frame.pts_seconds = 1.0;
  frame.dovi_metadata = metadata.data();
  frame.dovi_metadata_size = metadata.size();
  frame.decoded_texture = decoded.Get();
  frame.el_texture = enhancement.Get();
  frame.target_texture = carrier.Get();

  tvled_pack_info info{};
  info.struct_size = sizeof(info);
  const tvled_status packStatus = dll.pack(packer, &frame, &info);
  if (packStatus != TVLED_OK)
  {
    dll.packerDestroy(packer);
    return "status=" + std::to_string(packStatus) + "\n";
  }

  tvled_gui_frame guiFrame{};
  guiFrame.struct_size = sizeof(guiFrame);
  guiFrame.packet_count = info.packet_count + (rejectMode == 2 ? 1u : 0u);
  guiFrame.peak_nits = peakNits;
  guiFrame.frame_texture = carrier.Get();
  guiFrame.gui_texture = gui.Get();
  guiFrame.target_texture = rejectMode == 1 ? carrier.Get() : target.Get();
  const tvled_status guiStatus = dll.compositeGui(packer, &guiFrame);

  std::ostringstream out;
  if (rejectMode != 0)
  {
    out << "status=" << guiStatus << "\n";
    dll.packerDestroy(packer);
    return out.str();
  }

  out << "status=" << guiStatus << "\n";
  if (guiStatus == TVLED_OK)
  {
    const std::vector<std::uint8_t> rgba =
        ReadLogicalRgba(device, context, target.Get(), 8, 8, targetFormat);
    out << "pack=flags:" << info.flags << ",packets:" << info.packet_count
        << ",id:" << info.metadata_id << ",mapping:"
        << (info.flags & TVLED_PACKED_RESHAPE ? 0 : 1) << ",active:" << info.active_left
        << "," << info.active_right << "," << info.active_top << "," << info.active_bottom
        << "\ngui_status=" << guiStatus << "\nsha256=" << Sha256Hex(rgba)
        << "\npixels=" << ToHex(rgba) << "\n";
  }
  dll.packerDestroy(packer);
  return out.str();
}

int ProbeDisplay(Dll& dll)
{
  ComPtr<ID3D11Device> device;
  ComPtr<ID3D11DeviceContext> context;
  if (!CreateDevice(device, context))
  {
    std::cout << "probe_status=device_failed\n";
    return 2;
  }
  WNDCLASSW wc{};
  wc.lpfnWndProc = DefWindowProcW;
  wc.hInstance = GetModuleHandleW(nullptr);
  wc.lpszClassName = L"TvledFateProbe";
  RegisterClassW(&wc);
  HWND hwnd = CreateWindowExW(0, wc.lpszClassName, L"tvled-probe", WS_OVERLAPPEDWINDOW, 0, 0, 64,
                              64, nullptr, nullptr, wc.hInstance, nullptr);
  if (!hwnd)
  {
    std::cout << "probe_status=window_failed\n";
    return 2;
  }
  tvled_display_caps caps{};
  caps.struct_size = sizeof(caps);
  const tvled_status status = dll.displayProbe(device.Get(), hwnd, &caps);
  std::cout << "probe_status=" << status << "\n";
  std::cout << "probe_error=" << dll.lastError(nullptr) << "\n";
  std::cout << "caps_flags=" << caps.flags << " vsvdb=" << caps.vsvdb_version
            << " interface=" << caps.interface_supported_by_sink << "\n";
  DestroyWindow(hwnd);
  return status == TVLED_OK ? 0 : 1;
}

} // namespace

int main(int argc, char** argv)
{
  if (argc == 3 && std::string(argv[1]) == "--probe-display")
  {
    Dll dll;
    if (!dll.Load(fs::path(argv[2]) / "tvled_bridge.dll"))
    {
      std::cout << "probe_status=dll_failed\n";
      return 2;
    }
    return ProbeDisplay(dll);
  }
  if (argc != 4)
  {
    std::cerr << "用法: tvled_fate <overlay_dir> <build_dir> <work_dir>\n";
    return 2;
  }

  const fs::path overlay = argv[1];
  const fs::path build = argv[2];
  const fs::path work = argv[3];
  Dll dll;
  if (!dll.Load(build / "tvled_bridge.dll"))
  {
    std::cerr << "无法加载 tvled_bridge.dll\n";
    return 2;
  }
  if (dll.abiVersion() != TVLED_ABI_VERSION)
  {
    std::cerr << "ABI 版本不匹配\n";
    return 2;
  }

  const fs::path samples = overlay / "fate" / "samples";
  const fs::path refs = overlay / "fate" / "ref";
  const fs::path actualDir = work / "fate-actual";
  fs::create_directories(actualDir);

  struct Case
  {
    std::string name;
    std::string actual;
  };
  std::vector<Case> cases;
  cases.push_back({"metadata_profile81",
                   RunMetadataTest(samples / "profile81.hex", dll, "off")});
  cases.push_back({"metadata_cmv40",
                   RunMetadataTest(samples / "profile81.hex", dll, "cmv40")});
  cases.push_back({"metadata_l5", RunL5Test(samples / "profile81_l5.hex")});
  cases.push_back({"metadata_scene", RunSceneTest()});
  cases.push_back({"gpu_reshape_rgba8",
                   RunPackTest(dll, samples, "profile81.hex", 8, 1, false,
                               DXGI_FORMAT_R8G8B8A8_UNORM)});
  cases.push_back({"gpu_reshape_bgra8",
                   RunPackTest(dll, samples, "profile81.hex", 8, 1, false,
                               DXGI_FORMAT_B8G8R8A8_UNORM)});
  cases.push_back({"gpu_reshape_topleft",
                   RunPackTest(dll, samples, "profile81.hex", 8, 1, false,
                               DXGI_FORMAT_R8G8B8A8_UNORM, 3)});
  cases.push_back({"gpu_compose_fel",
                   RunPackTest(dll, samples, "profile7_fel.hex", 7, 6, true,
                               DXGI_FORMAT_R8G8B8A8_UNORM)});
  cases.push_back({"gpu_reject_profile",
                   RunPackTest(dll, samples, "profile81.hex", 10, 1, false,
                               DXGI_FORMAT_R8G8B8A8_UNORM)});
  cases.push_back({"gpu_gui_profile81_rgba",
                   RunGuiTest(dll, samples, "profile81.hex", 8, 1, false,
                              DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM,
                              DXGI_FORMAT_R8G8B8A8_UNORM, 200.0f)});
  cases.push_back({"gpu_gui_profile81_bgra",
                   RunGuiTest(dll, samples, "profile81.hex", 8, 1, false,
                              DXGI_FORMAT_B8G8R8A8_UNORM, DXGI_FORMAT_B8G8R8A8_UNORM,
                              DXGI_FORMAT_B8G8R8A8_UNORM, 200.0f)});
  cases.push_back({"gpu_gui_profile7_fel_peak300",
                   RunGuiTest(dll, samples, "profile7_fel.hex", 7, 6, true,
                              DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM,
                              DXGI_FORMAT_R8G8B8A8_UNORM, 300.0f)});
  cases.push_back({"gpu_gui_profile5",
                   RunGuiTest(dll, samples, "profile5.hex", 5, 0, false,
                              DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM,
                              DXGI_FORMAT_R8G8B8A8_UNORM, 200.0f)});
  cases.push_back({"gpu_gui_reject_inplace",
                   RunGuiTest(dll, samples, "profile81.hex", 8, 1, false,
                              DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM,
                              DXGI_FORMAT_R8G8B8A8_UNORM, 200.0f, 1)});
  cases.push_back({"gpu_gui_reject_packet_count",
                   RunGuiTest(dll, samples, "profile81.hex", 8, 1, false,
                              DXGI_FORMAT_R8G8B8A8_UNORM, DXGI_FORMAT_R8G8B8A8_UNORM,
                              DXGI_FORMAT_R8G8B8A8_UNORM, 200.0f, 2)});

  int failures = 0;
  for (const Case& item : cases)
  {
    WriteText(actualDir / (item.name + ".txt"), item.actual);
    const std::string expected = ReadText(refs / (item.name + ".txt"));
    if (expected == item.actual)
    {
      std::cout << "PASS " << item.name << "\n";
    }
    else
    {
      std::cout << "FAIL " << item.name << "\n";
      std::cout << "--- actual ---\n" << item.actual << "\n--- reference ---\n" << expected
                << "\n";
      ++failures;
    }
  }
  return failures ? 1 : 0;
}
