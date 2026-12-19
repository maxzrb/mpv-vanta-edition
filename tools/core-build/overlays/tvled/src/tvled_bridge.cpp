/*
 * TV-led Dolby Vision 打包器公开 C ABI 实现。
 *
 * 核心逻辑派生自 Kodi 的 DoviTunnel 和 DvGpuCarrier，保留
 * Copyright (C) 2026 Team Kodi 与 GPL-2.0-or-later 许可。
 */

#ifndef TVLED_BUILD_DLL
#define TVLED_BUILD_DLL
#endif
#include "tvled_bridge.h"

#include "DvBlob.h"
#include "DvGpuCarrier.h"
#include "DvMappingTables.h"
#include "DvRpuTransport.h"
#include "tvled_internal.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <memory>
#include <optional>
#include <string>
#include <utility>
#include <vector>

#include <d3d11.h>
#include <wrl/client.h>

using Microsoft::WRL::ComPtr;
using namespace DVTUNNEL;

namespace
{

bool ResolveProfile(const void* blobData,
                    std::size_t blobSize,
                    int32_t requestedProfile,
                    int32_t requestedCompat,
                    int32_t& profile,
                    int32_t& compat)
{
  profile = requestedProfile;
  compat = requestedCompat;
  if (profile > 0)
  {
    if (compat < 0)
    {
      if (profile == 5)
        compat = 0;
      else if (profile == 7)
        compat = 6;
      else if (profile == 8)
        compat = 1;
    }
    return compat >= 0;
  }

  const CDvBlob blob(blobData, blobSize);
  const std::optional<AVDOVIRpuDataHeader> header = blob.Header();
  if (!header)
    return false;
  if (header->vdr_rpu_profile == 0 && header->bl_video_full_range_flag)
  {
    profile = 5;
    compat = 0;
    return true;
  }
  if (header->vdr_rpu_profile == 1)
  {
    if (header->el_spatial_resampling_filter_flag && !header->disable_residual_flag &&
        header->vdr_bit_depth == 12)
    {
      profile = 7;
      compat = 6;
    }
    else
    {
      profile = 8;
      compat = 1;
    }
    return true;
  }
  return false;
}

void FillMetadataInfo(const void* blobData,
                      std::size_t blobSize,
                      int32_t profile,
                      int32_t compat,
                      tvled_metadata_info& out)
{
  out.struct_size = sizeof(out);
  out.verdict = TVLED_METADATA_UNREADABLE;
  out.mapping_mode = TVLED_MAPPING_RESHAPE;
  out.flags = 0;
  out.profile = profile;
  out.compatibility_id = compat;

  const DvVerdict verdict = ClassifyMetadata(blobData, blobSize, profile, compat);
  switch (verdict)
  {
    case DvVerdict::ACCEPTED:
      out.verdict = TVLED_METADATA_ACCEPTED;
      break;
    case DvVerdict::UNSUPPORTED_PROFILE:
      out.verdict = TVLED_METADATA_UNSUPPORTED_PROFILE;
      return;
    case DvVerdict::RESIDUAL_OUTSIDE_PROFILE7:
      out.verdict = TVLED_METADATA_RESIDUAL_OUTSIDE_PROFILE7;
      return;
    case DvVerdict::OUT_OF_RANGE:
      out.verdict = TVLED_METADATA_OUT_OF_RANGE;
      return;
    case DvVerdict::UNREADABLE:
    default:
      out.verdict = TVLED_METADATA_UNREADABLE;
      return;
  }

  const std::optional<DvMapping> single = ReadSingleLayerMapping(blobData, blobSize);
  if (single)
  {
    out.mapping_mode = TVLED_MAPPING_RESHAPE;
    return;
  }

  const std::optional<DvMapping> mapping = ReadComposerMapping(blobData, blobSize);
  if (!mapping)
  {
    out.verdict = TVLED_METADATA_UNREADABLE;
    return;
  }
  out.mapping_mode = TVLED_MAPPING_COMPOSE;
  if (mapping->residual)
    out.flags |= TVLED_PACKED_RESIDUAL;
  if (mapping->curves[1].mmr || mapping->curves[2].mmr)
    out.flags |= TVLED_PACKED_MMR_CHROMA;
}

DvRect FitPicture(unsigned width,
                  unsigned height,
                  unsigned canvasWidth,
                  unsigned canvasHeight)
{
  unsigned w = canvasWidth;
  unsigned h = canvasHeight;
  if (std::uint64_t{width} * canvasHeight >= std::uint64_t{height} * canvasWidth)
    h = std::min(canvasHeight,
                 static_cast<unsigned>(std::lround(static_cast<double>(height) * canvasWidth /
                                                   width / 2)) *
                     2);
  else
    w = std::min(canvasWidth,
                 static_cast<unsigned>(std::lround(static_cast<double>(width) * canvasHeight /
                                                   height / 2)) *
                     2);
  const unsigned left = ((canvasWidth - w) / 2) & ~1u;
  const unsigned top = ((canvasHeight - h) / 2) & ~1u;
  return {left, top, left + w, top + h};
}

// 线性 BT.709 到线性 BT.2020 的行主序矩阵，由标准原色和白点推导。
constexpr double kM709[3][3] = {
    {0.6274038959346987, 0.3292830383778837, 0.043313065687417163},
    {0.069097289358232103, 0.91954039507545871, 0.011362315566309183},
    {0.016391438875150231, 0.088013307877225805, 0.89559525324762401},
};

bool ValidatePictureTexture(ID3D11Texture2D* texture,
                            unsigned slice,
                            unsigned width,
                            unsigned height,
                            std::string& reason)
{
  if (!texture)
  {
    reason = "解码纹理为空";
    return false;
  }
  D3D11_TEXTURE2D_DESC desc{};
  texture->GetDesc(&desc);
  if (desc.Format != DXGI_FORMAT_P010)
  {
    reason = "解码纹理不是 DXGI_FORMAT_P010";
    return false;
  }
  if (slice >= desc.ArraySize)
  {
    reason = "P010 切片下标越界";
    return false;
  }
  if (desc.Width < width || desc.Height < height)
  {
    reason = "P010 纹理尺寸小于源画面";
    return false;
  }
  return true;
}

bool ValidateTargetTexture(ID3D11Texture2D* target,
                           unsigned& width,
                           unsigned& height,
                           std::string& reason)
{
  if (!target)
  {
    reason = "目标纹理为空";
    return false;
  }
  D3D11_TEXTURE2D_DESC desc{};
  target->GetDesc(&desc);
  if (desc.Format != DXGI_FORMAT_B8G8R8A8_UNORM && desc.Format != DXGI_FORMAT_R8G8B8A8_UNORM)
  {
    reason = "目标纹理必须是 BGRA8 或 RGBA8";
    return false;
  }
  if (desc.ArraySize != 1 || desc.SampleDesc.Count != 1)
  {
    reason = "目标纹理必须是单切片单采样";
    return false;
  }
  if (desc.Width < 2 || desc.Height < 2 || (desc.Width & 1) || (desc.Height & 1))
  {
    reason = "目标纹理宽高必须是偶数";
    return false;
  }
  width = desc.Width;
  height = desc.Height;
  return true;
}

struct PackerImpl
{
  ComPtr<ID3D11Device> device;
  ComPtr<ID3D11DeviceContext> context;
  CDvGpuCarrier carrier;
  DvCmv40Policy cmv40;
  unsigned scaleMode = TVLED_SCALE_CATMULL_ROM;
  DvMapping mapping;
  DvTables tables;
  DvReshapeLut lut;
  std::vector<DvPacket> packets;
  std::vector<std::uint8_t> previousMetadata;
  unsigned metadataId = 0;
  CDvSceneTracker scene;
  std::optional<DvGuiTransform> guiTransform;
  std::size_t packetCount = 0;
};

} // namespace

namespace
{
thread_local std::string g_lastError;
}

void tvled_set_error(const char* message)
{
  g_lastError = message ? message : "";
}

void tvled_set_error(const std::string& message)
{
  g_lastError = message;
}

tvled_status tvled_fail(tvled_status status, const std::string& message)
{
  tvled_set_error(message);
  return status;
}

namespace
{
void SetError(const char* message)
{
  tvled_set_error(message);
}

tvled_status Fail(tvled_status status, const std::string& message)
{
  return tvled_fail(status, message);
}
}

struct tvled_packer
{
  std::unique_ptr<PackerImpl> impl;
};

extern "C" TVLED_API uint32_t TVLED_CALL tvled_abi_version(void)
{
  return TVLED_ABI_VERSION;
}

extern "C" TVLED_API tvled_status TVLED_CALL tvled_metadata_classify(
    const void* dovi_metadata,
    size_t dovi_metadata_size,
    int32_t profile,
    int32_t compatibility_id,
    tvled_metadata_info* out_info)
{
  if (!out_info || out_info->struct_size < sizeof(tvled_metadata_info))
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "metadata_info 结构不完整");
  *out_info = {};
  out_info->struct_size = sizeof(*out_info);
  if (!dovi_metadata || dovi_metadata_size < sizeof(AVDOVIMetadata))
  {
    out_info->verdict = TVLED_METADATA_UNREADABLE;
    return Fail(TVLED_ERR_METADATA, "AVDOVIMetadata 为空或长度不足");
  }

  int32_t resolvedProfile = profile;
  int32_t resolvedCompat = compatibility_id;
  if (!ResolveProfile(dovi_metadata, dovi_metadata_size, profile, compatibility_id,
                      resolvedProfile, resolvedCompat))
  {
    out_info->verdict = TVLED_METADATA_UNSUPPORTED_PROFILE;
    out_info->profile = profile;
    out_info->compatibility_id = compatibility_id;
    return Fail(TVLED_ERR_UNSUPPORTED, "无法确定 Dolby Vision Profile");
  }

  FillMetadataInfo(dovi_metadata, dovi_metadata_size, resolvedProfile, resolvedCompat, *out_info);
  switch (out_info->verdict)
  {
    case TVLED_METADATA_ACCEPTED:
      SetError("");
      return TVLED_OK;
    case TVLED_METADATA_UNSUPPORTED_PROFILE:
      return Fail(TVLED_ERR_UNSUPPORTED, "不支持的 Dolby Vision Profile 或兼容 ID");
    case TVLED_METADATA_RESIDUAL_OUTSIDE_PROFILE7:
      return Fail(TVLED_ERR_METADATA, "仅 Profile 7 允许 FEL 残差");
    case TVLED_METADATA_OUT_OF_RANGE:
      return Fail(TVLED_ERR_COEFFICIENTS, "映射系数超出 GPU 可精确计算范围");
    case TVLED_METADATA_UNREADABLE:
    default:
      return Fail(TVLED_ERR_METADATA, "AVDOVIMetadata 无法读取");
  }
}

extern "C" TVLED_API tvled_status TVLED_CALL tvled_packer_create(
    void* device,
    void* context,
    const tvled_packer_options* options,
    tvled_packer** out_packer)
{
  if (!out_packer)
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "out_packer 为空");
  *out_packer = nullptr;
  if (!device)
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "ID3D11Device 为空");

  tvled_packer_options opts{};
  opts.struct_size = sizeof(opts);
  opts.scale_mode = TVLED_SCALE_CATMULL_ROM;
  if (options)
  {
    if (options->struct_size < sizeof(tvled_packer_options))
      return Fail(TVLED_ERR_INVALID_ARGUMENT, "packer_options 结构不完整");
    opts = *options;
  }
  if (opts.scale_mode > TVLED_SCALE_NEAREST)
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "未知缩放核");

  auto impl = std::make_unique<PackerImpl>();
  impl->device = static_cast<ID3D11Device*>(device);
  if (context)
    impl->context = static_cast<ID3D11DeviceContext*>(context);
  else
    impl->device->GetImmediateContext(&impl->context);
  impl->scaleMode = opts.scale_mode;
  impl->cmv40.append = static_cast<DvCmv40Append>(std::min(opts.cmv40_policy, 3u));
  impl->cmv40.maxSourcePq = opts.cmv40_max_source_pq;

  HRESULT hr = S_OK;
  std::string message;
  if (!impl->carrier.Initialize(impl->device.Get(), impl->context.Get(), hr, message))
  {
    const std::string detail = message.empty() ? "D3D11 打包器初始化失败" : message;
    return Fail(TVLED_ERR_GPU, detail);
  }

  DvScaleKernel kernel;
  switch (opts.scale_mode)
  {
    case TVLED_SCALE_LINEAR:
      kernel = LinearKernel();
      break;
    case TVLED_SCALE_NEAREST:
      kernel = NearestKernel();
      break;
    default:
      kernel = CatmullRomKernel();
      break;
  }
  if (!impl->carrier.SetScaleKernel(kernel))
    return Fail(TVLED_ERR_GPU, "无法上传缩放核");

  auto* packer = new tvled_packer();
  packer->impl = std::move(impl);
  *out_packer = packer;
  SetError("");
  return TVLED_OK;
}

extern "C" TVLED_API void TVLED_CALL tvled_packer_destroy(tvled_packer* packer)
{
  delete packer;
}

extern "C" TVLED_API tvled_status TVLED_CALL tvled_packer_pack(
    tvled_packer* packer,
    const tvled_pack_frame* frame,
    tvled_pack_info* out_info)
{
  if (!packer || !packer->impl)
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "打包器句柄为空");
  if (!frame || frame->struct_size < sizeof(tvled_pack_frame))
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "pack_frame 结构不完整");
  if (out_info && out_info->struct_size < sizeof(tvled_pack_info))
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "pack_info 结构不完整");
  if (!frame->dovi_metadata || frame->dovi_metadata_size < sizeof(AVDOVIMetadata))
    return Fail(TVLED_ERR_METADATA, "缺少 AVDOVIMetadata 侧数据");
  if (frame->source_width < 2 || frame->source_height < 2 ||
      (frame->source_width & 1) || (frame->source_height & 1))
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "源画面宽高必须是偶数");

  PackerImpl& d = *packer->impl;
  d.guiTransform.reset();
  d.packetCount = 0;
  ID3D11Texture2D* decoded = static_cast<ID3D11Texture2D*>(frame->decoded_texture);
  ID3D11Texture2D* target = static_cast<ID3D11Texture2D*>(frame->target_texture);
  std::string reason;
  if (!ValidatePictureTexture(decoded, frame->slice_index, frame->source_width,
                              frame->source_height, reason))
    return Fail(TVLED_ERR_GPU, reason);

  unsigned canvasWidth = 0;
  unsigned canvasHeight = 0;
  if (!ValidateTargetTexture(target, canvasWidth, canvasHeight, reason))
    return Fail(TVLED_ERR_GPU, reason);

  int32_t profile = frame->profile;
  int32_t compat = frame->compatibility_id;
  if (!ResolveProfile(frame->dovi_metadata, frame->dovi_metadata_size, frame->profile,
                      frame->compatibility_id, profile, compat))
    return Fail(TVLED_ERR_UNSUPPORTED, "无法确定 Dolby Vision Profile");

  tvled_metadata_info metadataInfo{};
  metadataInfo.struct_size = sizeof(metadataInfo);
  const tvled_status classifyStatus =
      tvled_metadata_classify(frame->dovi_metadata, frame->dovi_metadata_size, profile, compat,
                              &metadataInfo);
  if (classifyStatus != TVLED_OK)
    return classifyStatus;

  const unsigned width = frame->source_width;
  const unsigned height = frame->source_height;
  const DvRect picture = FitPicture(width, height, canvasWidth, canvasHeight);
  const unsigned pictureWidth = picture.right - picture.left;
  const unsigned pictureHeight = picture.bottom - picture.top;

  const void* blob = frame->dovi_metadata;
  const std::size_t blobSize = frame->dovi_metadata_size;
  const DvPicture bl{decoded, frame->slice_index, width, height};
  std::optional<DvPicture> elView;
  const DvPicture* el = nullptr;

  std::optional<DvMapping> mapping = ReadSingleLayerMapping(blob, blobSize);
  const bool reshape = mapping.has_value();
  bool residual = false;
  bool elMissing = false;
  const bool scaled = pictureWidth != width || pictureHeight != height ||
                      (!reshape && (width != canvasWidth || height != canvasHeight));

  if (reshape)
  {
    d.mapping = *mapping;
    if (!BuildTables(d.mapping, d.tables) || !BuildReshapeLut(d.tables, d.lut))
      return Fail(TVLED_ERR_COEFFICIENTS, "无法生成重塑查找表");
  }
  else
  {
    mapping = ReadComposerMapping(blob, blobSize);
    if (!mapping)
      return Fail(TVLED_ERR_METADATA, "无法读取合成映射");
    d.mapping = *mapping;
    residual = d.mapping.residual;
    if (residual && profile != 7)
      return Fail(TVLED_ERR_METADATA, "FEL 残差只能用于 Profile 7");

    if (residual && !(frame->flags & TVLED_PACK_DISABLE_EL) && frame->el_texture)
    {
      ID3D11Texture2D* elTexture = static_cast<ID3D11Texture2D*>(frame->el_texture);
      const unsigned elWidth = width / 2;
      const unsigned elHeight = height / 2;
      std::string elReason;
      if (ValidatePictureTexture(elTexture, frame->el_slice_index, elWidth, elHeight, elReason))
      {
        elView = DvPicture{elTexture, frame->el_slice_index, elWidth, elHeight};
        el = &*elView;
      }
    }
    if (residual && !el)
    {
      elMissing = true;
      d.mapping.residual = false;
    }
    if (!BuildTables(d.mapping, d.tables))
      return Fail(TVLED_ERR_COEFFICIENTS, "映射系数超出 GPU 可计算范围");
  }

  std::optional<DvDisplayMetadata> metadata =
      SerializeDisplayMetadata(blob, blobSize, d.cmv40);
  const DvPlacement placement{width, height, canvasWidth, canvasHeight, picture};
  const bool guiVisible = (frame->flags & TVLED_PACK_GUI_VISIBLE) != 0;
  if (!metadata || !SetLevel5ActiveArea(metadata->bytes, guiVisible ? nullptr : &placement))
    return Fail(TVLED_ERR_METADATA, "显示管理元数据无法序列化或写入 Level 5");
  const std::optional<DvGuiTransform> guiTransform =
      BuildGuiTransform(metadata->colour, kM709);

  const double pts = std::isfinite(frame->pts_seconds) ? frame->pts_seconds : 0.0;
  if (d.scene.Update(pts) || (frame->flags & TVLED_PACK_FORCE_SCENE_REFRESH))
    SetSceneRefresh(metadata->bytes);

  const bool metadataChanged = metadata->bytes != d.previousMetadata;
  const bool elUsed = el != nullptr;
  if (!d.previousMetadata.empty() && metadataChanged)
    d.metadataId = (d.metadataId + 1) & 15;
  d.previousMetadata = metadata->bytes;

  std::optional<std::vector<DvPacket>> packets = Packetize(metadata->bytes, d.metadataId);
  if (!packets)
    return Fail(TVLED_ERR_METADATA, "元数据无法拆分为传输包");
  d.packets = std::move(*packets);

  const DvCarrierParams params{picture, &d.packets, scaled ? picture : DvRect{},
                               !scaled && frame->chroma_location == TVLED_CHROMA_TOP_LEFT};
  const unsigned padLeft = scaled ? 0 : picture.left;
  const unsigned padTop = scaled ? 0 : picture.top;
  const bool packed =
      reshape ? d.carrier.PackReshape(bl, padLeft, padTop, d.lut, params, target)
              : d.carrier.PackCompose(bl, el, d.tables, params, target);
  if (!packed)
  {
    if (d.device->GetDeviceRemovedReason() != S_OK)
      return Fail(TVLED_ERR_DEVICE_LOST, "D3D11 设备已移除");
    return Fail(TVLED_ERR_GPU, reshape ? "重塑打包失败" : "合成打包失败");
  }
  d.guiTransform = guiTransform;
  d.packetCount = d.packets.size();

  if (out_info)
  {
    *out_info = {};
    out_info->struct_size = sizeof(*out_info);
    if (reshape)
      out_info->flags |= TVLED_PACKED_RESHAPE;
    if (residual)
      out_info->flags |= TVLED_PACKED_RESIDUAL;
    if (!reshape && (d.tables.mmr[1] || d.tables.mmr[2]))
      out_info->flags |= TVLED_PACKED_MMR_CHROMA;
    if (elUsed)
      out_info->flags |= TVLED_PACKED_EL_USED;
    if (elMissing)
      out_info->flags |= TVLED_PACKED_EL_MISSING;
    if (scaled)
      out_info->flags |= TVLED_PACKED_SCALED;
    if (metadata->cmv40)
      out_info->flags |= TVLED_PACKED_CMV40;
    if (metadata->cmv40Appended)
      out_info->flags |= TVLED_PACKED_CMV40_APPENDED;
    out_info->packet_count = static_cast<uint32_t>(d.packets.size());
    out_info->metadata_id = d.metadataId;
    out_info->content_mapping = metadata->cmv40 ? 1u : metadata->cmv40Appended ? 2u : 0u;
    out_info->master_peak_nits =
        static_cast<uint32_t>(std::lround(std::max(0.0, PqToNits(metadata->sourceMaxPq))));
    out_info->width = canvasWidth;
    out_info->height = canvasHeight;
    out_info->profile = static_cast<uint32_t>(profile);
    out_info->compatibility_id = compat;
    const auto offsets =
        Level5Offsets(metadata->bytes).value_or(std::array<uint16_t, 4>{0, 0, 0, 0});
    out_info->active_left = offsets[0];
    out_info->active_right = offsets[1];
    out_info->active_top = offsets[2];
    out_info->active_bottom = offsets[3];
  }
  SetError("");
  return TVLED_OK;
}

extern "C" TVLED_API tvled_status TVLED_CALL tvled_packer_composite_gui(
    tvled_packer* packer,
    const tvled_gui_frame* frame)
{
  if (!packer || !packer->impl)
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "打包器句柄为空");
  if (!frame || frame->struct_size < sizeof(tvled_gui_frame))
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "gui_frame 结构不完整");
  if (frame->flags != 0 || frame->reserved != 0)
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "gui_frame 保留字段必须为零");
  if (!std::isfinite(frame->peak_nits) || frame->peak_nits < 0.0f ||
      frame->peak_nits > 10000.0f)
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "GUI 白色亮度必须在 0..10000 nit");

  PackerImpl& d = *packer->impl;
  if (!d.guiTransform || d.packetCount == 0)
    return Fail(TVLED_ERR_UNSUPPORTED, "最近一次打包没有可用的 GUI 色彩变换");
  if (frame->packet_count != d.packetCount)
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "packet_count 与最近一次打包不一致");

  ID3D11Texture2D* carrier = static_cast<ID3D11Texture2D*>(frame->frame_texture);
  ID3D11Texture2D* gui = static_cast<ID3D11Texture2D*>(frame->gui_texture);
  ID3D11Texture2D* target = static_cast<ID3D11Texture2D*>(frame->target_texture);
  if (!carrier || !gui || !target)
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "载体帧、GUI 或目标纹理为空");
  if (carrier == target || gui == target)
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "目标纹理不能与输入纹理相同");

  unsigned carrierWidth = 0, carrierHeight = 0;
  unsigned guiWidth = 0, guiHeight = 0;
  unsigned targetWidth = 0, targetHeight = 0;
  std::string reason;
  if (!ValidateTargetTexture(carrier, carrierWidth, carrierHeight, reason))
    return Fail(TVLED_ERR_GPU, "载体帧无效：" + reason);
  if (!ValidateTargetTexture(gui, guiWidth, guiHeight, reason))
    return Fail(TVLED_ERR_GPU, "GUI 纹理无效：" + reason);
  if (!ValidateTargetTexture(target, targetWidth, targetHeight, reason))
    return Fail(TVLED_ERR_GPU, "目标纹理无效：" + reason);
  if (carrierWidth != guiWidth || carrierHeight != guiHeight ||
      carrierWidth != targetWidth || carrierHeight != targetHeight)
    return Fail(TVLED_ERR_INVALID_ARGUMENT, "载体帧、GUI 与目标纹理尺寸必须一致");

  if (!d.carrier.CompositeGui(carrier, d.packetCount, gui, target, *d.guiTransform,
                              frame->peak_nits))
  {
    if (d.device->GetDeviceRemovedReason() != S_OK)
      return Fail(TVLED_ERR_DEVICE_LOST, "D3D11 设备已移除");
    return Fail(TVLED_ERR_GPU, "原位 GUI 合成失败");
  }

  SetError("");
  return TVLED_OK;
}

extern "C" TVLED_API const char* TVLED_CALL tvled_last_error(const void*)
{
  return g_lastError.c_str();
}
