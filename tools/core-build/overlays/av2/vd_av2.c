#include <windows.h>
#include <libavutil/buffer.h>
#include <libavcodec/avcodec.h>
#include <libplacebo/utils/libav.h>

#include "mpv_talloc.h"
#include "common/codecs.h"
#include "common/msg.h"
#include "demux/packet.h"
#include "demux/stheader.h"
#include "filters/f_decoder_wrapper.h"
#include "filters/filter_internal.h"
#include "video/fmt-conversion.h"
#include "video/mp_image.h"
#include "demux/av2_obu.h"
#include "av2_runtime.h"

struct priv {
    struct mp_decoder decoder;
    struct lavc_state state;
    HMODULE module;
    const Av2Api *api;
    Av2Runtime *runtime;
    struct mp_codec_params *codec;
    double previous_pts;
    bool need_header;
};

static bool library_path(wchar_t *path, size_t capacity)
{
    static const wchar_t suffix[] = L"\\runtimes\\av2\\av2_decoder.dll";
    DWORD len = GetModuleFileNameW(NULL, path, capacity);
    if (!len || len >= capacity)
        return false;
    wchar_t *tail = wcsrchr(path, L'\\');
    if (!tail || tail - path + MP_ARRAY_SIZE(suffix) > capacity)
        return false;
    wcscpy(tail, suffix);
    return true;
}

static void add_decoders(struct mp_decoder_list *list)
{
    wchar_t path[32768];
    if (library_path(path, MP_ARRAY_SIZE(path)) && GetFileAttributesW(path) != INVALID_FILE_ATTRIBUTES)
        mp_add_decoder(list, "av2", "av2-runtime", "AV2 (dav2d)");
}

static void destroy(struct mp_filter *vd)
{
    struct priv *p = vd->priv;
    if (p->runtime)
        p->api->destroy(p->runtime);
    if (p->module)
        FreeLibrary(p->module);
}

static void reset(struct mp_filter *vd)
{
    struct priv *p = vd->priv;
    p->state = (struct lavc_state){0};
    p->previous_pts = MP_NOPTS_VALUE;
    p->need_header = true;
    if (p->runtime)
        p->api->reset(p->runtime);
}

// VfW 的 CodecPrivate 可单独保存序列头。随机访问点已有序列头时以包内数据为准。
static int header_position(const uint8_t *data, int size, const uint8_t *extra, int n)
{
    int type;
    if (!extra || n <= 0 || av2_obu_size(extra, n, &type) != n || type != 1)
        return -1;
    int offset = 0;
    while (offset < size) {
        int len = av2_obu_size(data + offset, size - offset, &type);
        if (len < 0 || len > size - offset || type == 1)
            return -1;
        if (type != 2)
            return offset;
        offset += len;
    }
    return offset;
}

static int send_packet(struct mp_filter *vd, struct demux_packet *pkt)
{
    struct priv *p = vd->priv;
    const uint8_t *data = pkt ? pkt->buffer : NULL;
    int size = pkt ? pkt->len : 0;
    if (pkt && size <= 0)
        return 0;
    uint8_t *joined = NULL;
    if (pkt && p->need_header) {
        const uint8_t *extra = p->codec->extradata;
        int n = p->codec->extradata_size;
        int offset = header_position(data, size, extra, n);
        if (offset >= 0 && size <= INT_MAX - n) {
            joined = talloc_size(vd, size + n);
            memcpy(joined, data, offset);
            memcpy(joined + offset, extra, n);
            memcpy(joined + offset + n, data + offset, size - offset);
            data = joined;
            size += n;
        }
    }
    int rc = p->api->send(p->runtime, data, size, pkt ? pkt->pts : MP_NOPTS_VALUE,
                          pkt ? pkt->duration : 0);
    talloc_free(joined);
    if (rc == AV2_AGAIN)
        return AVERROR(EAGAIN);
    if (rc != AV2_OK) {
        MP_ERR(vd, "AV2 送包失败 (%d)\n", rc);
        mp_filter_internal_mark_failed(vd);
        return AVERROR_INVALIDDATA;
    }
    p->need_header = false;
    return 0;
}

struct picture_ref {
    HMODULE module;
    void (*release)(void *);
    void *picture;
};

static void release_picture(void *opaque, uint8_t *data)
{
    struct picture_ref *ref = opaque;
    ref->release(ref->picture);
    FreeLibrary(ref->module);
    av_free(ref);
}

static struct mp_image *wrap_image(struct priv *p, const Av2Frame *f)
{
    static const enum AVPixelFormat formats[][2] = {
        [AV2_GRAY] = {AV_PIX_FMT_GRAY8, AV_PIX_FMT_GRAY10},
        [AV2_I420] = {AV_PIX_FMT_YUV420P, AV_PIX_FMT_YUV420P10},
        [AV2_I422] = {AV_PIX_FMT_YUV422P, AV_PIX_FMT_YUV422P10},
        [AV2_I444] = {AV_PIX_FMT_YUV444P, AV_PIX_FMT_YUV444P10},
    };
    if ((unsigned)f->layout >= MP_ARRAY_SIZE(formats) || (f->depth != 8 && f->depth != 10) ||
        f->width <= 0 || f->height <= 0 || (int64_t)f->width * f->height > 8192 * 4320)
        return NULL;
    int fmt = pixfmt2imgfmt(formats[f->layout][f->depth == 10]);
    struct mp_image *img = mp_image_new_dummy_ref(NULL);
    mp_image_setfmt(img, fmt);
    mp_image_set_size(img, f->width, f->height);
    for (int i = 0; i < img->num_planes; i++) {
        int bytes = mp_image_plane_w(img, i) * (f->depth == 8 ? 1 : 2);
        if (!f->planes[i] || f->stride[i] < bytes || f->stride[i] > INT_MAX) {
            talloc_free(img);
            return NULL;
        }
        img->planes[i] = f->planes[i];
        img->stride[i] = f->stride[i];
    }
    // 默认分配器将各平面放在同一块内存。滤镜和 VO 可在解码器关闭后继续持帧。
    int last = img->num_planes - 1;
    size_t extent = (img->planes[last] - img->planes[0]) +
                    f->stride[last] * mp_image_plane_h(img, last);
    struct picture_ref *ref = av_malloc(sizeof(*ref));
    if (!ref || !GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS,
                                    (LPCWSTR)p->api, &ref->module)) {
        av_free(ref);
        talloc_free(img);
        return NULL;
    }
    ref->release = p->api->release;
    ref->picture = f->picture;
    img->bufs[0] = av_buffer_create(img->planes[0], extent, release_picture, ref,
                                    AV_BUFFER_FLAG_READONLY);
    if (!img->bufs[0]) {
        FreeLibrary(ref->module);
        av_free(ref);
        talloc_free(img);
        return NULL;
    }
    struct mp_image_params *params = &img->params;
    params->repr.sys = pl_system_from_av(f->matrix);
    params->repr.levels = pl_levels_from_av(f->range);
    params->color.primaries = pl_primaries_from_av(f->primaries);
    params->color.transfer = pl_transfer_from_av(f->transfer);
    params->chroma_location = pl_chroma_from_av(f->chroma);
    if (f->sar_w && f->sar_h && f->sar_w <= INT_MAX && f->sar_h <= INT_MAX) {
        params->p_w = f->sar_w;
        params->p_h = f->sar_h;
    }
    struct pl_hdr_metadata *hdr = &params->color.hdr;
    hdr->max_cll = f->max_cll;
    hdr->max_fall = f->max_fall;
    hdr->max_luma = f->max_luma;
    hdr->min_luma = f->min_luma;
    struct pl_cie_xy *xy[] = {&hdr->prim.red, &hdr->prim.green, &hdr->prim.blue, &hdr->prim.white};
    for (int i = 0; i < 4; i++)
        *xy[i] = (struct pl_cie_xy){f->mastering_xy[i][0], f->mastering_xy[i][1]};
    return img;
}

static int receive_frame(struct mp_filter *vd, struct mp_frame *out)
{
    struct priv *p = vd->priv;
    Av2Frame f;
    int rc = p->api->receive(p->runtime, &f);
    if (rc == AV2_AGAIN)
        return AVERROR(EAGAIN);
    if (rc == AV2_END) {
        reset(vd);
        return AVERROR_EOF;
    }
    struct mp_image *img = rc == AV2_OK ? wrap_image(p, &f) : NULL;
    if (!img) {
        if (rc == AV2_OK)
            p->api->release(f.picture);
        MP_ERR(vd, "AV2 解码或输出帧无效 (%d)\n", rc);
        mp_filter_internal_mark_failed(vd);
        return AVERROR_EOF;
    }
    // 隐式显示帧会复用更早压缩包的时间戳，按显示顺序补齐，保留容器的跳变。
    double step = p->codec->fps > 0 ? 1.0 / p->codec->fps : f.duration;
    if (!(step > 0))
        step = 1.0 / 25;
    img->pts = f.pts;
    if (p->previous_pts != MP_NOPTS_VALUE && img->pts <= p->previous_pts)
        img->pts = p->previous_pts + step;
    p->previous_pts = img->pts;
    img->dts = MP_NOPTS_VALUE;
    img->pkt_duration = step;
    *out = MAKE_FRAME(MP_FRAME_VIDEO, img);
    return 0;
}

static void process(struct mp_filter *vd)
{
    struct priv *p = vd->priv;
    lavc_process(vd, &p->state, send_packet, receive_frame);
}

static const struct mp_filter_info filter = {
    .name = "vd_av2", .priv_size = sizeof(struct priv),
    .process = process, .reset = reset, .destroy = destroy,
};

static struct mp_decoder *create(struct mp_filter *parent, struct mp_codec_params *codec,
                                 const char *decoder)
{
    wchar_t path[32768];
    if (!codec->codec || strcmp(codec->codec, "av2") || !library_path(path, MP_ARRAY_SIZE(path)))
        return NULL;
    struct mp_filter *vd = mp_filter_create(parent, &filter);
    if (!vd)
        return NULL;
    vd->log = mp_log_new(vd, parent->log, NULL);
    struct priv *p = vd->priv;
    p->module = LoadLibraryExW(path, NULL, LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR |
                                          LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!p->module) {
        MP_ERR(vd, "AV2 运行库加载失败 (Win32 %lu)\n", GetLastError());
        goto fail;
    }
    Av2GetApi get_api = (Av2GetApi)GetProcAddress(p->module, "av2_get_api");
    p->api = get_api ? get_api() : NULL;
    if (!p->api || p->api->abi != AV2_RUNTIME_ABI || !p->api->create || !p->api->destroy ||
        !p->api->send || !p->api->receive || !p->api->release || !p->api->reset) {
        MP_ERR(vd, "AV2 ABI 不匹配或接口不完整\n");
        goto fail;
    }
    p->runtime = p->api->create();
    if (!p->runtime) {
        MP_ERR(vd, "AV2 运行库初始化失败\n");
        goto fail;
    }
    mp_filter_add_pin(vd, MP_PIN_IN, "in");
    mp_filter_add_pin(vd, MP_PIN_OUT, "out");
    p->decoder.f = vd;
    p->codec = codec;
    p->previous_pts = MP_NOPTS_VALUE;
    p->need_header = true;
    return &p->decoder;
fail:
    talloc_free(vd);
    return NULL;
}

const struct mp_decoder_fns vd_av2 = {
    .create = create,
    .add_decoders = add_decoders,
};
