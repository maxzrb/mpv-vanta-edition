#include "av2_runtime.h"

#include <windows.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>
#include <dav2d/dav2d.h>

struct Av2Runtime {
    Dav2dContext *decoder;
};

// 读取与本 DLL 同目录的 av2.conf，缺省值与 dav2d 自动策略保持一致。
static void load_settings(Dav2dSettings *settings)
{
    wchar_t path[32768];
    HMODULE self = NULL;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                            GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            (LPCWSTR)&load_settings, &self) ||
        !GetModuleFileNameW(self, path, sizeof(path) / sizeof(path[0])))
        return;
    wchar_t *tail = wcsrchr(path, L'\\');
    if (!tail || tail - path + 16 > (ptrdiff_t)(sizeof(path) / sizeof(path[0])))
        return;
    wcscpy(tail, L"\\av2.conf");
    if (GetFileAttributesW(path) == INVALID_FILE_ATTRIBUTES)
        return;
    int threads = (int)GetPrivateProfileIntW(L"decode", L"threads", 0, path);
    int delay = (int)GetPrivateProfileIntW(L"decode", L"frame_delay", 8, path);
    int grain = (int)GetPrivateProfileIntW(L"decode", L"apply_grain", 1, path);
    if (threads > 0 && threads <= 256)
        settings->n_threads = threads;
    if (delay > 0 && delay <= 256)
        settings->max_frame_delay = delay;
    settings->apply_grain = grain != 0;
}

static Av2Runtime *create(void)
{
    Av2Runtime *r = calloc(1, sizeof(*r));
    if (!r)
        return NULL;
    Dav2dSettings settings;
    dav2d_default_settings(&settings);
    settings.n_threads = 0;
    settings.max_frame_delay = 8;
    settings.all_layers = 0;
    settings.frame_size_limit = 8192 * 4320;
    load_settings(&settings);
    if (dav2d_open(&r->decoder, &settings) < 0) {
        free(r);
        return NULL;
    }
    return r;
}

static void destroy(Av2Runtime *r)
{
    dav2d_close(&r->decoder);
    free(r);
}

static void reset(Av2Runtime *r)
{
    dav2d_flush(r->decoder);
}

static int status(int result)
{
    if (result == DAV2D_ERR(EAGAIN))
        return AV2_AGAIN;
    if (result == DAV2D_EOF)
        return AV2_END;
    return result < 0 ? AV2_ERROR : AV2_OK;
}

static int send_packet(Av2Runtime *r, const uint8_t *data, size_t size,
                       double pts, double duration)
{
    if (!data)
        return status(dav2d_send_data(r->decoder, NULL));
    if (!size)
        return AV2_ERROR;
    Dav2dData packet = {0};
    uint8_t *dst = dav2d_data_create(&packet, size);
    if (!dst)
        return AV2_ERROR;
    memcpy(dst, data, size);
    // dav2d 原样传递这两个 64 位字段，保留 mpv 秒数及缺失时间戳的精度。
    _Static_assert(sizeof(double) == sizeof(packet.m.timestamp), "时间戳宽度不匹配");
    memcpy(&packet.m.timestamp, &pts, sizeof(pts));
    memcpy(&packet.m.duration, &duration, sizeof(duration));
    int result = dav2d_send_data(r->decoder, &packet);
    if (result < 0)
        dav2d_data_unref(&packet);
    return status(result);
}

static void release(void *picture)
{
    dav2d_picture_unref(picture);
    free(picture);
}

static int receive(Av2Runtime *r, Av2Frame *frame)
{
    Dav2dPicture *p = calloc(1, sizeof(*p));
    if (!p)
        return AV2_ERROR;
    int result = dav2d_get_picture(r->decoder, p);
    if (result < 0) {
        free(p);
        return status(result);
    }
    static const int layouts[] = {
        [DAV2D_PIXEL_LAYOUT_I400] = AV2_GRAY,
        [DAV2D_PIXEL_LAYOUT_I420] = AV2_I420,
        [DAV2D_PIXEL_LAYOUT_I422] = AV2_I422,
        [DAV2D_PIXEL_LAYOUT_I444] = AV2_I444,
    };
    if ((unsigned)p->p.layout >= sizeof(layouts) / sizeof(layouts[0])) {
        release(p);
        return AV2_ERROR;
    }
    *frame = (Av2Frame){
        .picture = p,
        .width = p->p.w, .height = p->p.h, .depth = p->p.bpc,
        .layout = layouts[p->p.layout],
        .planes = {p->data[0], p->data[1], p->data[2]},
        .stride = {p->stride[0], p->stride[1], p->stride[1]},
        .primaries = 2, .transfer = 2, .matrix = 2,
    };
    memcpy(&frame->pts, &p->m.timestamp, sizeof(frame->pts));
    memcpy(&frame->duration, &p->m.duration, sizeof(frame->duration));
    const Dav2dContentInterpretation *ci = p->ci;
    if (ci) {
        if (ci->color_description_present) {
            frame->primaries = ci->color.pri;
            frame->transfer = ci->color.trc;
            frame->matrix = ci->color.mtrx;
            frame->range = ci->color.range + 1;
        }
        if (ci->chroma_sample_position_present && ci->chr[0] < DAV2D_CHR_UNKNOWN)
            frame->chroma = ci->chr[0] + 1;
        if (ci->aspect_ratio_info_present) {
            frame->sar_w = ci->sar.w;
            frame->sar_h = ci->sar.h;
        }
        if (ci->timing_info_present && ci->timing.equal_elemental_interval &&
            ci->timing.time_scale && ci->timing.num_ticks_per_elemental_duration)
            frame->duration = (double)ci->timing.num_units_in_display_tick *
                ci->timing.num_ticks_per_elemental_duration / ci->timing.time_scale;
    }
    if (p->content_light) {
        frame->max_cll = p->content_light->max_content_light_level;
        frame->max_fall = p->content_light->max_frame_average_light_level;
    }
    const Dav2dMasteringDisplay *md = p->mastering_display;
    if (md) {
        for (int i = 0; i < 4; i++) {
            const uint16_t *xy = i == 3 ? md->white_point : md->primaries[i];
            frame->mastering_xy[i][0] = xy[0] / 65536.0f;
            frame->mastering_xy[i][1] = xy[1] / 65536.0f;
        }
        frame->max_luma = md->max_luminance / 256.0f;
        frame->min_luma = md->min_luminance / 16384.0f;
    }
    return AV2_OK;
}

__declspec(dllexport) const Av2Api *av2_get_api(void)
{
    static const Av2Api api = {
        .abi = AV2_RUNTIME_ABI,
        .create = create, .destroy = destroy, .reset = reset,
        .send = send_packet, .receive = receive, .release = release,
    };
    return &api;
}
