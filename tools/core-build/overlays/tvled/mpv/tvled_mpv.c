/*
 * mpv gpu_next 的 TV-led Dolby Vision 动态桥。
 *
 * 本文件只调用 tvled_bridge.dll 的公开 C ABI，不静态链接该 DLL，也不
 * 修改系统显示模式、注册表或 NVIDIA DRS 配置。DLL 仅从 mpv 可执行文件
 * 所在目录下的 runtimes\tvled\tvled_bridge.dll 加载，不使用系统 PATH 搜索。
 */

#include "config.h"
#include "tvled_mpv.h"

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#if HAVE_D3D11 && defined(_WIN32)

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif

#include <windows.h>
#include <d3d11.h>
#include <dxgi1_2.h>
#include <wchar.h>

#include <libavutil/buffer.h>
#include <libavutil/dovi_meta.h>
#include <libavutil/frame.h>

#include "common/msg.h"
#include "video/img_format.h"
#include "video/mp_image.h"
#include "video/out/d3d11/context.h"
#include "video/out/d3d11/ra_d3d11.h"
#include "video/out/gpu/context.h"
#include "video/out/w32_common.h"
#include "tvled_bridge.h"

#ifndef LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR
#define LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR 0x00000100
#endif
#ifndef LOAD_LIBRARY_SEARCH_SYSTEM32
#define LOAD_LIBRARY_SEARCH_SYSTEM32 0x00000800
#endif

typedef uint32_t(TVLED_CALL* tvled_abi_version_fn)(void);
typedef tvled_status(TVLED_CALL* tvled_metadata_classify_fn)(
    const void*, size_t, int32_t, int32_t, tvled_metadata_info*);
typedef tvled_status(TVLED_CALL* tvled_packer_create_fn)(
    void*, void*, const tvled_packer_options*, tvled_packer**);
typedef void(TVLED_CALL* tvled_packer_destroy_fn)(tvled_packer*);
typedef tvled_status(TVLED_CALL* tvled_packer_pack_fn)(
    tvled_packer*, const tvled_pack_frame*, tvled_pack_info*);
typedef tvled_status(TVLED_CALL* tvled_packer_composite_gui_fn)(
    tvled_packer*, const tvled_gui_frame*);
typedef tvled_status(TVLED_CALL* tvled_display_probe_fn)(
    void*, void*, tvled_display_caps*);
typedef tvled_status(TVLED_CALL* tvled_display_create_fn)(
    void*, void*, void*, tvled_display**);
typedef void(TVLED_CALL* tvled_display_destroy_fn)(tvled_display*);
typedef tvled_status(TVLED_CALL* tvled_display_check_fullscreen_fn)(
    tvled_display*, void*, tvled_fullscreen_info*);
typedef tvled_status(TVLED_CALL* tvled_display_enable_fn)(
    tvled_display*, void*, const tvled_signal_desc*, tvled_signal_state*);
typedef tvled_status(TVLED_CALL* tvled_display_verify_fn)(
    tvled_display*, tvled_signal_state*);
typedef tvled_status(TVLED_CALL* tvled_display_disable_fn)(tvled_display*);
typedef const char*(TVLED_CALL* tvled_last_error_fn)(const void*);

struct tvled_api
{
    HMODULE module;
    tvled_abi_version_fn abi_version;
    tvled_metadata_classify_fn metadata_classify;
    tvled_packer_create_fn packer_create;
    tvled_packer_destroy_fn packer_destroy;
    tvled_packer_pack_fn packer_pack;
    tvled_packer_composite_gui_fn packer_composite_gui;
    tvled_display_probe_fn display_probe;
    tvled_display_create_fn display_create;
    tvled_display_destroy_fn display_destroy;
    tvled_display_check_fullscreen_fn display_check_fullscreen;
    tvled_display_enable_fn display_enable;
    tvled_display_verify_fn display_verify;
    tvled_display_disable_fn display_disable;
    tvled_last_error_fn last_error;
};

struct tvled_mpv
{
    struct ra_ctx *ra_ctx;
    struct mp_log *log;
    struct tvled_api api;

    ID3D11Device *device;
    ID3D11DeviceContext *context;
    tvled_packer *packer;
    tvled_display *display;
    ID3D11Texture2D *gui_texture;
    ID3D11RenderTargetView *gui_view;
    uint32_t gui_width;
    uint32_t gui_height;
    ID3D11Texture2D *carrier_texture;
    uint32_t carrier_width;
    uint32_t carrier_height;
    DXGI_FORMAT carrier_format;

    bool runtime_failed;
    bool signal_active;
    bool logged_display_failure;
    bool logged_signal_failure;
    bool logged_pack_failure;
    uint64_t next_attempt_ms;
    uint64_t next_verify_frame;
    uint64_t packed_frames;
    tvled_display_caps caps;
    char last_error[512];
};

static bool load_symbol(HMODULE module, const char *name, void *out, size_t out_size)
{
    FARPROC proc = GetProcAddress(module, name);
    if (!proc || out_size != sizeof(proc))
        return false;
    memcpy(out, &proc, sizeof(proc));
    return true;
}

static bool resolve_api(struct tvled_api *api)
{
    HMODULE module = api->module;
    return load_symbol(module, "tvled_abi_version",
                       &api->abi_version, sizeof(api->abi_version)) &&
           load_symbol(module, "tvled_metadata_classify",
                       &api->metadata_classify, sizeof(api->metadata_classify)) &&
           load_symbol(module, "tvled_packer_create",
                       &api->packer_create, sizeof(api->packer_create)) &&
           load_symbol(module, "tvled_packer_destroy",
                       &api->packer_destroy, sizeof(api->packer_destroy)) &&
           load_symbol(module, "tvled_packer_pack",
                       &api->packer_pack, sizeof(api->packer_pack)) &&
           load_symbol(module, "tvled_display_probe",
                       &api->display_probe, sizeof(api->display_probe)) &&
           load_symbol(module, "tvled_display_create",
                       &api->display_create, sizeof(api->display_create)) &&
           load_symbol(module, "tvled_display_destroy",
                       &api->display_destroy, sizeof(api->display_destroy)) &&
           load_symbol(module, "tvled_display_check_fullscreen",
                       &api->display_check_fullscreen,
                       sizeof(api->display_check_fullscreen)) &&
           load_symbol(module, "tvled_display_enable",
                       &api->display_enable, sizeof(api->display_enable)) &&
           load_symbol(module, "tvled_display_verify",
                       &api->display_verify, sizeof(api->display_verify)) &&
           load_symbol(module, "tvled_display_disable",
                       &api->display_disable, sizeof(api->display_disable)) &&
           load_symbol(module, "tvled_last_error",
                       &api->last_error, sizeof(api->last_error));
}

static bool join_path(wchar_t *out, size_t cap,
                      const wchar_t *dir, const wchar_t *name)
{
    const size_t a = wcslen(dir);
    const size_t b = wcslen(name);
    if (a + b + 1 > cap)
        return false;
    memcpy(out, dir, a * sizeof(wchar_t));
    memcpy(out + a, name, (b + 1) * sizeof(wchar_t));
    return true;
}

static bool load_bridge(struct tvled_mpv *ctx)
{
    wchar_t exe_path[1024];
    const DWORD len = GetModuleFileNameW(NULL, exe_path, (DWORD)(sizeof(exe_path) / sizeof(exe_path[0])));
    if (!len || len >= sizeof(exe_path) / sizeof(exe_path[0]))
        return false;

    wchar_t *slash = wcsrchr(exe_path, L'\\');
    wchar_t *slash2 = wcsrchr(exe_path, L'/');
    if (slash2 && (!slash || slash2 > slash))
        slash = slash2;
    if (!slash)
        return false;
    slash[1] = L'\0';

    static const wchar_t *const candidates[] = {
        L"runtimes\\tvled\\tvled_bridge.dll",
    };

    for (size_t i = 0; i < sizeof(candidates) / sizeof(candidates[0]); i++)
    {
        wchar_t path[1024];
        if (!join_path(path, sizeof(path) / sizeof(path[0]), exe_path, candidates[i]))
            continue;
        if (GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES)
            continue;

        HMODULE module = LoadLibraryExW(
            path, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
        if (!module)
            continue;

        memset(&ctx->api, 0, sizeof(ctx->api));
        ctx->api.module = module;
        if (resolve_api(&ctx->api) && ctx->api.abi_version() == TVLED_ABI_VERSION)
        {
            // 新接口保持 ABI 1 的向后兼容，旧 DLL 没有该导出时仅禁用原位 GUI。
            load_symbol(module, "tvled_packer_composite_gui",
                        &ctx->api.packer_composite_gui,
                        sizeof(ctx->api.packer_composite_gui));
            return true;
        }

        ctx->api.module = NULL;
        FreeLibrary(module);
    }
    return false;
}

static void note_api_error(struct tvled_mpv *ctx, const char *where, tvled_status status)
{
    const char *message = ctx->api.last_error ? ctx->api.last_error(NULL) : "";
    if (!message)
        message = "";
    char line[512];
    snprintf(line, sizeof(line), "%s 失败（状态 %d）：%s", where, (int)status, message);
    if (strcmp(ctx->last_error, line) != 0)
    {
        memcpy(ctx->last_error, line, sizeof(ctx->last_error));
        ctx->last_error[sizeof(ctx->last_error) - 1] = '\0';
        if (ctx->log)
            mp_verbose(ctx->log, "TV-led: %s\n", ctx->last_error);
    }
}

static void clear_error(struct tvled_mpv *ctx)
{
    ctx->last_error[0] = '\0';
}

static bool ensure_runtime(struct tvled_mpv *ctx)
{
    if (ctx->packer)
        return true;
    if (ctx->runtime_failed)
        return false;
    if (!ctx->ra_ctx || !ctx->ra_ctx->ra || !ra_is_d3d11(ctx->ra_ctx->ra))
    {
        ctx->runtime_failed = true;
        return false;
    }

    ctx->device = ra_d3d11_get_device(ctx->ra_ctx->ra);
    if (!ctx->device)
    {
        ctx->runtime_failed = true;
        return false;
    }
    ID3D11Device_GetImmediateContext(ctx->device, &ctx->context);
    if (!ctx->context)
    {
        ctx->runtime_failed = true;
        return false;
    }

    if (!load_bridge(ctx))
    {
        ctx->runtime_failed = true;
        if (ctx->log)
            mp_verbose(ctx->log,
                       "TV-led: 未在 mpv 目录的 runtimes\\tvled 找到可用的 "
                       "tvled_bridge.dll\n");
        return false;
    }

    tvled_packer_options options = {
        .struct_size = sizeof(options),
        .cmv40_policy = TVLED_CMV40_OFF,
        .scale_mode = TVLED_SCALE_CATMULL_ROM,
    };
    const tvled_status status =
        ctx->api.packer_create(ctx->device, ctx->context, &options, &ctx->packer);
    if (status != TVLED_OK || !ctx->packer)
    {
        note_api_error(ctx, "创建 TV-led 打包器", status);
        ctx->runtime_failed = true;
        return false;
    }
    return true;
}

static bool ensure_gui_texture(struct tvled_mpv *ctx, uint32_t width, uint32_t height)
{
    if (ctx->gui_texture && ctx->gui_width == width && ctx->gui_height == height)
        return true;
    if (ctx->gui_view) {
        ID3D11RenderTargetView_Release(ctx->gui_view);
        ctx->gui_view = NULL;
    }
    if (ctx->gui_texture)
    {
        ID3D11Texture2D_Release(ctx->gui_texture);
        ctx->gui_texture = NULL;
    }
    D3D11_TEXTURE2D_DESC desc = {
        .Width = width,
        .Height = height,
        .MipLevels = 1,
        .ArraySize = 1,
        .Format = DXGI_FORMAT_R8G8B8A8_UNORM,
        .SampleDesc = {1, 0},
        .Usage = D3D11_USAGE_DEFAULT,
        .BindFlags = D3D11_BIND_SHADER_RESOURCE | D3D11_BIND_RENDER_TARGET,
    };
    if (FAILED(ID3D11Device_CreateTexture2D(ctx->device, &desc, NULL, &ctx->gui_texture)) ||
        !ctx->gui_texture)
        return false;
    if (FAILED(ID3D11Device_CreateRenderTargetView(ctx->device,
            (ID3D11Resource *)ctx->gui_texture, NULL, &ctx->gui_view))) {
        ID3D11Texture2D_Release(ctx->gui_texture);
        ctx->gui_texture = NULL;
        return false;
    }
    ctx->gui_width = width;
    ctx->gui_height = height;
    return true;
}

static bool ensure_carrier_texture(struct tvled_mpv *ctx,
                                   const D3D11_TEXTURE2D_DESC *target_desc)
{
    if (ctx->carrier_texture && ctx->carrier_width == target_desc->Width &&
        ctx->carrier_height == target_desc->Height &&
        ctx->carrier_format == target_desc->Format)
        return true;
    if (ctx->carrier_texture)
    {
        ID3D11Texture2D_Release(ctx->carrier_texture);
        ctx->carrier_texture = NULL;
    }
    D3D11_TEXTURE2D_DESC desc = {
        .Width = target_desc->Width,
        .Height = target_desc->Height,
        .MipLevels = 1,
        .ArraySize = 1,
        .Format = target_desc->Format,
        .SampleDesc = {1, 0},
        .Usage = D3D11_USAGE_DEFAULT,
        .BindFlags = D3D11_BIND_SHADER_RESOURCE | D3D11_BIND_RENDER_TARGET,
    };
    if (FAILED(ID3D11Device_CreateTexture2D(ctx->device, &desc, NULL, &ctx->carrier_texture)) ||
        !ctx->carrier_texture)
        return false;
    ctx->carrier_width = desc.Width;
    ctx->carrier_height = desc.Height;
    ctx->carrier_format = desc.Format;
    return true;
}

static const AVBufferRef *find_side_data(const struct mp_image *mpi, int type)
{
    for (int i = 0; i < mpi->num_ff_side_data; i++)
    {
        if (mpi->ff_side_data[i].type == type && mpi->ff_side_data[i].buf)
            return mpi->ff_side_data[i].buf;
    }
    return NULL;
}

static bool full_crop_or_empty(const struct mp_image *mpi)
{
    const struct mp_rect crop = mpi->params.crop;
    if (!crop.x0 && !crop.y0 && !crop.x1 && !crop.y1)
        return true;
    return !crop.x0 && !crop.y0 && crop.x1 == mpi->w && crop.y1 == mpi->h;
}

static bool validate_source_image(const struct mp_image *mpi)
{
    if (!mpi || mpi->imgfmt != IMGFMT_D3D11 || mpi->params.hw_subfmt != IMGFMT_P010)
        return false;
    if (!mpi->planes[0] || mpi->w < 2 || mpi->h < 2 || (mpi->w & 1) || (mpi->h & 1))
        return false;
    if (mpi->params.rotate % 360 || mpi->params.vflip || mpi->params.stereo3d != 0)
        return false;
    return full_crop_or_empty(mpi);
}

static bool validate_el_image(const struct mp_image *el, int width, int height)
{
    if (!el || el->imgfmt != IMGFMT_D3D11 || el->params.hw_subfmt != IMGFMT_P010 ||
        !el->planes[0])
        return false;
    if (el->w != width / 2 || el->h != height / 2)
        return false;
    if (el->params.rotate % 360 || el->params.vflip || el->params.stereo3d != 0)
        return false;
    return full_crop_or_empty(el);
}

static bool infer_profile(const struct mp_image *mpi, int32_t *profile, int32_t *compat)
{
    *profile = 0;
    *compat = -1;
    switch (mpi->params.color.transfer)
    {
    case PL_COLOR_TRC_HLG:
        *profile = 8;
        *compat = 4;
        return true;
    case PL_COLOR_TRC_PQ:
    case PL_COLOR_TRC_UNKNOWN:
        return true;
    default:
        // SDR 基础层对应不受支持的 Profile 8.2 等，交回普通渲染。
        return false;
    }
}

static void release_signal_internal(struct tvled_mpv *ctx)
{
    if (!ctx->display || !ctx->signal_active)
        return;
    const tvled_status status = ctx->api.display_disable(ctx->display);
    if (status == TVLED_OK)
    {
        ctx->signal_active = false;
        return;
    }
    note_api_error(ctx, "恢复 HDMI 信令", status);
}

void tvled_mpv_release_signal(struct tvled_mpv *ctx)
{
    if (ctx)
        release_signal_internal(ctx);
}

static bool ensure_signal(struct tvled_mpv *ctx, IDXGISwapChain *swapchain)
{
    const uint64_t now = GetTickCount64();

    if (ctx->signal_active)
    {
        tvled_fullscreen_info fullscreen = {.struct_size = sizeof(fullscreen)};
        const tvled_status fs = ctx->api.display_check_fullscreen(
            ctx->display, swapchain, &fullscreen);
        if (fs != TVLED_OK ||
            !(fullscreen.flags & TVLED_FULLSCREEN_SWAPCHAIN_MATCHES))
        {
            release_signal_internal(ctx);
            return false;
        }

        if (ctx->packed_frames >= ctx->next_verify_frame)
        {
            tvled_signal_state state = {.struct_size = sizeof(state)};
            if (ctx->api.display_verify(ctx->display, &state) != TVLED_OK)
            {
                release_signal_internal(ctx);
                return false;
            }
            ctx->next_verify_frame = ctx->packed_frames + 60;
        }
        return true;
    }

    if (now < ctx->next_attempt_ms)
        return false;

    HWND hwnd = vo_w32_hwnd(ctx->ra_ctx->vo);
    if (!hwnd)
    {
        ctx->next_attempt_ms = now + 1000;
        return false;
    }

    tvled_display_caps caps = {.struct_size = sizeof(caps)};
    tvled_status status = ctx->api.display_probe(ctx->device, hwnd, &caps);
    if (status != TVLED_OK)
    {
        ctx->next_attempt_ms = now + 5000;
        if (!ctx->logged_display_failure)
        {
            ctx->logged_display_failure = true;
            if (ctx->log)
            {
                const char *message = ctx->api.last_error ? ctx->api.last_error(NULL) : "";
                mp_verbose(ctx->log, "TV-led: 当前显示器不启用 TV-led：%s\n",
                           message ? message : "");
            }
        }
        return false;
    }
    ctx->logged_display_failure = false;

    if (!ctx->display)
    {
        status = ctx->api.display_create(ctx->device, ctx->context, hwnd, &ctx->display);
        if (status != TVLED_OK || !ctx->display)
        {
            ctx->next_attempt_ms = now + 5000;
            note_api_error(ctx, "创建显示信令句柄", status);
            return false;
        }
    }

    if (!caps.current_width || !caps.current_height ||
        !caps.refresh_num || !caps.refresh_den)
    {
        ctx->next_attempt_ms = now + 1000;
        return false;
    }
    ctx->caps = caps;

    tvled_signal_desc signal = {
        .struct_size = sizeof(signal),
        .width = caps.current_width,
        .height = caps.current_height,
        .fps_num = caps.refresh_num,
        .fps_den = caps.refresh_den,
        .flags = TVLED_SIGNAL_REQUIRE_FULLSCREEN |
                 TVLED_SIGNAL_ALLOW_BORDERLESS |
                 TVLED_SIGNAL_VERIFY,
    };
    tvled_signal_state state = {.struct_size = sizeof(state)};
    status = ctx->api.display_enable(ctx->display, swapchain, &signal, &state);
    if (status != TVLED_OK)
    {
        ctx->next_attempt_ms = now + 1000;
        // 启用中途也可能已经改变 timing，保留恢复失败状态供后续帧重试。
        ctx->signal_active = ctx->api.display_disable(ctx->display) != TVLED_OK;
        if (!ctx->logged_signal_failure)
        {
            ctx->logged_signal_failure = true;
            note_api_error(ctx, "启用 HDMI TV-led 信令", status);
        }
        return false;
    }

    ctx->signal_active = true;
    ctx->logged_signal_failure = false;
    ctx->next_verify_frame = ctx->packed_frames + 60;
    ctx->next_attempt_ms = 0;
    if (ctx->log)
        mp_info(ctx->log, "TV-led: 已启用 %ux%u @ %u/%u HDMI 信令\n",
                state.width, state.height, state.refresh_num, state.refresh_den);
    return true;
}

struct tvled_mpv *tvled_mpv_create(struct ra_ctx *ra_ctx, struct mp_log *log)
{
    if (!ra_ctx || !ra_ctx->ra || !ra_is_d3d11(ra_ctx->ra))
        return NULL;
    struct tvled_mpv *ctx = calloc(1, sizeof(*ctx));
    if (!ctx)
        return NULL;
    ctx->ra_ctx = ra_ctx;
    ctx->log = log;
    return ctx;
}

void tvled_mpv_destroy(struct tvled_mpv **ctxp)
{
    if (!ctxp || !*ctxp)
        return;
    struct tvled_mpv *ctx = *ctxp;
    release_signal_internal(ctx);
    if (ctx->display && ctx->api.display_destroy)
    {
        ctx->api.display_destroy(ctx->display);
        ctx->display = NULL;
    }
    if (ctx->packer && ctx->api.packer_destroy)
    {
        ctx->api.packer_destroy(ctx->packer);
        ctx->packer = NULL;
    }
    if (ctx->gui_view) {
        ID3D11RenderTargetView_Release(ctx->gui_view);
        ctx->gui_view = NULL;
    }
    if (ctx->gui_texture)
    {
        ID3D11Texture2D_Release(ctx->gui_texture);
        ctx->gui_texture = NULL;
    }
    if (ctx->carrier_texture)
    {
        ID3D11Texture2D_Release(ctx->carrier_texture);
        ctx->carrier_texture = NULL;
    }
    if (ctx->context)
        ID3D11DeviceContext_Release(ctx->context);
    if (ctx->device)
        ID3D11Device_Release(ctx->device);
    if (ctx->api.module)
        FreeLibrary(ctx->api.module);
    free(ctx);
    *ctxp = NULL;
}

bool tvled_mpv_gui_available(struct tvled_mpv *ctx)
{
    return ctx && ensure_runtime(ctx) && ctx->api.packer_composite_gui;
}

void *tvled_mpv_gui_texture(struct tvled_mpv *ctx, uint32_t width, uint32_t height)
{
    if (!ctx || width < 2 || height < 2 || (width & 1) || (height & 1))
        return NULL;
    if (!ensure_runtime(ctx) || !ctx->api.packer_composite_gui)
        return NULL;
    if (!ensure_gui_texture(ctx, width, height))
        return NULL;
    // 外部纹理不保证有 blit_dst 能力，直接在同一立即上下文清除上一帧。
    const float transparent[4] = {0};
    ID3D11DeviceContext_ClearRenderTargetView(ctx->context, ctx->gui_view, transparent);
    return ctx->gui_texture;
}

bool tvled_mpv_pack(struct tvled_mpv *ctx, const struct mp_image *mpi,
                    void *gui_texture, float peak_nits)
{
    if (!ctx)
        return false;
    if (!ensure_runtime(ctx))
        return false;
    if (!validate_source_image(mpi))
    {
        release_signal_internal(ctx);
        return false;
    }

    const AVBufferRef *metadata = find_side_data(mpi, AV_FRAME_DATA_DOVI_METADATA);
    if (!metadata && mpi->enhancement_layer)
    {
        metadata = find_side_data(mpi->enhancement_layer,
                                  AV_FRAME_DATA_DOVI_METADATA);
    }
    if (!metadata || !metadata->data || metadata->size < sizeof(AVDOVIMetadata))
    {
        release_signal_internal(ctx);
        return false;
    }

    int32_t profile = 0;
    int32_t compat = -1;
    if (!infer_profile(mpi, &profile, &compat))
    {
        release_signal_internal(ctx);
        return false;
    }

    tvled_metadata_info metadata_info = {.struct_size = sizeof(metadata_info)};
    tvled_status status = ctx->api.metadata_classify(
        metadata->data, metadata->size, profile, compat, &metadata_info);
    if (status != TVLED_OK || metadata_info.verdict != TVLED_METADATA_ACCEPTED)
    {
        release_signal_internal(ctx);
        if (!ctx->logged_pack_failure)
        {
            ctx->logged_pack_failure = true;
            note_api_error(ctx, "判定 Dolby Vision 元数据", status);
        }
        return false;
    }
    ctx->logged_pack_failure = false;

    IDXGISwapChain *swapchain = ra_d3d11_ctx_get_swapchain(ctx->ra_ctx);
    if (!swapchain)
        return false;

    ID3D11Texture2D *target = NULL;
    HRESULT hr = IDXGISwapChain_GetBuffer(
        swapchain, 0, &IID_ID3D11Texture2D, (void **)&target);
    if (FAILED(hr) || !target)
    {
        IDXGISwapChain_Release(swapchain);
        return false;
    }

    // 确认能够直接写入八位载体后再申请信令，避免不兼容的交换链反复触发握手。
    D3D11_TEXTURE2D_DESC desc;
    ID3D11Texture2D_GetDesc(target, &desc);
    if (desc.Format != DXGI_FORMAT_R8G8B8A8_UNORM &&
        desc.Format != DXGI_FORMAT_B8G8R8A8_UNORM)
    {
        ID3D11Texture2D_Release(target);
        IDXGISwapChain_Release(swapchain);
        return false;
    }
    ID3D11Texture2D *carrier = NULL;
    if (gui_texture)
    {
        if (!ctx->api.packer_composite_gui || !ensure_carrier_texture(ctx, &desc))
        {
            release_signal_internal(ctx);
            ID3D11Texture2D_Release(target);
            IDXGISwapChain_Release(swapchain);
            return false;
        }
        carrier = ctx->carrier_texture;
    }
    if (!ensure_signal(ctx, swapchain))
    {
        ID3D11Texture2D_Release(target);
        IDXGISwapChain_Release(swapchain);
        return false;
    }

    const struct mp_image *el = mpi->enhancement_layer;
    const bool use_el = validate_el_image(el, mpi->w, mpi->h);
    double pts = mpi->pts;
    if (pts != pts || pts > 1e12 || pts < -1e12)
        pts = 0.0;

    tvled_pack_frame frame = {
        .struct_size = sizeof(frame),
        .source_width = (uint32_t)mpi->w,
        .source_height = (uint32_t)mpi->h,
        .slice_index = (uint32_t)(uintptr_t)mpi->planes[1],
        .chroma_location = (int32_t)mpi->params.chroma_location,
        .profile = metadata_info.profile,
        .compatibility_id = metadata_info.compatibility_id,
        .flags = gui_texture ? TVLED_PACK_GUI_VISIBLE : 0,
        .pts_seconds = pts,
        .dovi_metadata = metadata->data,
        .dovi_metadata_size = metadata->size,
        .decoded_texture = (void *)mpi->planes[0],
        .el_texture = use_el ? (void *)el->planes[0] : NULL,
        .el_slice_index = use_el ? (uint32_t)(uintptr_t)el->planes[1] : 0,
        .target_texture = carrier ? carrier : target,
    };

    tvled_pack_info info = {.struct_size = sizeof(info)};
    status = ctx->api.packer_pack(ctx->packer, &frame, &info);
    if (status != TVLED_OK)
    {
        note_api_error(ctx, "打包 TV-led 载体帧", status);
        release_signal_internal(ctx);
        ID3D11Texture2D_Release(target);
        IDXGISwapChain_Release(swapchain);
        return false;
    }

    if (carrier)
    {
        tvled_gui_frame gui_frame = {
            .struct_size = sizeof(gui_frame),
            .packet_count = info.packet_count,
            .peak_nits = peak_nits,
            .frame_texture = carrier,
            .gui_texture = gui_texture,
            .target_texture = target,
        };
        status = ctx->api.packer_composite_gui(ctx->packer, &gui_frame);
        if (status != TVLED_OK)
        {
            note_api_error(ctx, "合成 TV-led 字幕或 OSD", status);
            release_signal_internal(ctx);
            ID3D11Texture2D_Release(target);
            IDXGISwapChain_Release(swapchain);
            return false;
        }
    }

    clear_error(ctx);
    ctx->packed_frames++;
    ID3D11Texture2D_Release(target);
    IDXGISwapChain_Release(swapchain);
    return true;
}

#else

struct tvled_mpv *tvled_mpv_create(struct ra_ctx *ra_ctx, struct mp_log *log)
{
    (void)ra_ctx;
    (void)log;
    return NULL;
}

void tvled_mpv_destroy(struct tvled_mpv **ctxp)
{
    if (ctxp)
        *ctxp = NULL;
}

bool tvled_mpv_gui_available(struct tvled_mpv *ctx)
{
    (void)ctx;
    return false;
}

void *tvled_mpv_gui_texture(struct tvled_mpv *ctx, uint32_t width, uint32_t height)
{
    (void)ctx;
    (void)width;
    (void)height;
    return NULL;
}

bool tvled_mpv_pack(struct tvled_mpv *ctx, const struct mp_image *mpi,
                    void *gui_texture, float peak_nits)
{
    (void)ctx;
    (void)mpi;
    (void)gui_texture;
    (void)peak_nits;
    return false;
}

void tvled_mpv_release_signal(struct tvled_mpv *ctx)
{
    (void)ctx;
}

#endif
