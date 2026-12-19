/*
 * 本文件派生自 Kodi 的 DvGpuCarrier.h。
 *
 * Copyright (C) 2026 Team Kodi
 * SPDX-License-Identifier: GPL-2.0-or-later
 */

#pragma once

#include "DvMappingTables.h"
#include "DvRpuTransport.h"

#include <array>
#include <cstddef>
#include <cstdint>
#include <optional>
#include <string>
#include <vector>

#include <d3d11.h>
#include <wrl/client.h>

namespace DVTUNNEL
{

/*
 * 把预乘 sRGB GUI 混合进载体帧时使用的行主序矩阵。
 *
 * toSource 把线性 BT.709 转到源线性 RGB，toCodes 把源 PQ RGB 转到
 * 归一化 YCbCr，offset 保存三个码值分量的偏移。
 */
struct DvGuiTransform
{
  float toSource[3][3] = {};
  float toCodes[3][3] = {};
  float offset[3] = {};
};

/*
 * 根据传输色彩参数和线性 BT.709 到 BT.2020 矩阵生成 GUI 变换。
 * 返回空值表示矩阵不可逆或色彩空间不受支持。
 */
std::optional<DvGuiTransform> BuildGuiTransform(const DvColourParams& colour,
                                                const double (&m709)[3][3]);

/* 解码后的 4:2:0 P010 纹理数组切片。 */
struct DvPicture
{
  ID3D11Texture2D* texture = nullptr;
  unsigned slice = 0;
  unsigned width = 0;
  unsigned height = 0;
};

constexpr unsigned SCALE_PHASES = 128;

/* 六抽头缩放核，每行对应一个相位。 */
using DvScaleKernel = std::vector<std::array<float, 6>>;

DvScaleKernel CatmullRomKernel();
DvScaleKernel LinearKernel();
DvScaleKernel NearestKernel();

/* 目标画布中的放置区域与元数据。 */
struct DvCarrierParams
{
  DvRect mask;
  const std::vector<DvPacket>* packets = nullptr;
  DvRect scaled;
  bool chromaTopLeft = false;
};

/*
 * 在 D3D11 设备上把基础层或合成结果打包成 8 位 TV-led 隧道帧。
 *
 * GPU 工作录制在延迟上下文中并提交到立即上下文，提交时恢复调用方状态。
 */
class CDvGpuCarrier
{
public:
  CDvGpuCarrier() = default;
  ~CDvGpuCarrier() = default;
  CDvGpuCarrier(const CDvGpuCarrier&) = delete;
  CDvGpuCarrier& operator=(const CDvGpuCarrier&) = delete;

  bool Initialize(ID3D11Device* device,
                  ID3D11DeviceContext* immediate,
                  HRESULT& hr,
                  std::string& message);
  void Release();

  bool ComposerAvailable() const { return m_composerAvailable; }
  const std::string& ComposerStatus() const { return m_composerStatus; }
  bool SetScaleKernel(const DvScaleKernel& kernel);

  bool PackReshape(const DvPicture& bl,
                   unsigned padLeft,
                   unsigned padTop,
                   const DvReshapeLut& lut,
                   const DvCarrierParams& params,
                   ID3D11Texture2D* target);

  bool PackCompose(const DvPicture& bl,
                   const DvPicture* el,
                   const DvTables& tables,
                   const DvCarrierParams& params,
                   ID3D11Texture2D* target);

  /*
   * 把预乘 sRGB GUI 混合到已打包载体帧的源色彩空间中。
   *
   * frame 与 target 必须尺寸和格式一致且不能是同一纹理；GUI 也必须与
   * 载体帧同尺寸，只支持单切片、单采样的 RGBA8 或 BGRA8。
   */
  bool CompositeGui(ID3D11Texture2D* frame,
                    std::size_t packetCount,
                    ID3D11Texture2D* gui,
                    ID3D11Texture2D* target,
                    const DvGuiTransform& transform,
                    float peakNits);

private:
  template<typename T>
  using ComPtr = Microsoft::WRL::ComPtr<T>;

  struct Texture
  {
    ComPtr<ID3D11Texture2D> texture;
    ComPtr<ID3D11ShaderResourceView> srv;
    ComPtr<ID3D11UnorderedAccessView> uav;
    unsigned width = 0;
    unsigned height = 0;
  };

  bool Compose(const DvPicture& bl, const DvPicture* el, const DvTables& tables);
  bool CreatePackingShaders(HRESULT& hr, std::string& message);
  void CreateComposerShaders();
  bool EnsureTexture(Texture& t, unsigned width, unsigned height, DXGI_FORMAT format, bool uav);
  bool EnsureCanvas(unsigned width, unsigned height);
  bool RecordUnpack(const DvPicture& picture, Texture* textures, unsigned shift);
  bool UploadTables(const DvTables* tables, const DvReshapeLut* lut);
  template<typename T>
  bool UpdateConstants(ID3D11Buffer* buffer, const T& data);
  bool RecordCompose(const DvTables& tables, bool useEl);
  bool RecordPack(const DvCarrierParams& params,
                  ID3D11Texture2D* target,
                  unsigned width,
                  unsigned height);
  bool Submit();
  void Dispatch(unsigned width, unsigned height, unsigned group);
  void UnbindCompute();
  void Abandon();
  void DrawFullscreen(ID3D11PixelShader* ps,
                      ID3D11RenderTargetView* rtv,
                      unsigned width,
                      unsigned height);

  ComPtr<ID3D11Device> m_device;
  ComPtr<ID3D11DeviceContext> m_immediate;
  ComPtr<ID3D11DeviceContext> m_deferred;

  ComPtr<ID3D11ComputeShader> m_unpackCs;
  ComPtr<ID3D11ComputeShader> m_scaleCs;
  ComPtr<ID3D11ComputeShader> m_reshapeCs;
  ComPtr<ID3D11ComputeShader> m_packCs;
  ComPtr<ID3D11VertexShader> m_fullscreenVs;
  ComPtr<ID3D11PixelShader> m_copyPs;
  ComPtr<ID3D11PixelShader> m_guiPs;
  ComPtr<ID3D11ComputeShader> m_elVerticalCs;
  ComPtr<ID3D11ComputeShader> m_composeLumaCs;
  ComPtr<ID3D11ComputeShader> m_composeChromaCs;
  ComPtr<ID3D11RasterizerState> m_rasterizer;

  ComPtr<ID3D11Buffer> m_tables;
  ComPtr<ID3D11ShaderResourceView> m_tablesSrv;
  ComPtr<ID3D11ShaderResourceView> m_scaleKernel;
  ComPtr<ID3D11Buffer> m_elParams[3];
  ComPtr<ID3D11Buffer> m_lumaParams;
  ComPtr<ID3D11Buffer> m_chromaParams;
  ComPtr<ID3D11Buffer> m_unpackParams;
  ComPtr<ID3D11Buffer> m_scaleParams;
  ComPtr<ID3D11Buffer> m_reshapeParams;
  ComPtr<ID3D11Buffer> m_packParams;
  ComPtr<ID3D11Buffer> m_guiParams;

  Texture m_src[3];
  Texture m_el[3];
  Texture m_elVertical[3];
  Texture m_out[3];
  Texture m_scaled[3];
  Texture m_packed;
  unsigned m_canvasWidth = 0;
  unsigned m_canvasHeight = 0;
  bool m_composerAvailable = false;
  std::string m_composerStatus;
};

} // namespace DVTUNNEL
