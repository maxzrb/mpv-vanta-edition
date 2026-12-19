// mpv 原生 H.264 MVC 解码驱动，封装随包构建的 edge264-mvc。

#include <errno.h>
#include <inttypes.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#include <libavcodec/codec_par.h>

#include "config.h"
#include "common/common.h"
#include "common/codecs.h"
#include "common/msg.h"
#include "demux/packet.h"
#include "demux/packet_pool.h"
#include "demux/stheader.h"
#include "filters/f_decoder_wrapper.h"
#include "filters/filter_internal.h"
#include "misc/bstr.h"
#include "mpv_talloc.h"
#include "options/m_config.h"
#include "options/options.h"
#include "video/csputils.h"
#include "video/img_format.h"
#include "video/mp_image.h"

#include "../../third_party/edge264mvc/edge264mvc.h"

#define OPT_BASE_STRUCT struct vd_edge264mvc_params
struct vd_edge264mvc_params {
    int layout;
    int threads;
};

const struct m_sub_options vd_edge264mvc_conf = {
    .opts = (const m_option_t[]){
        {"mvc-3d", OPT_CHOICE(layout, {"auto", 0}, {"sbs", 0},
                              {"tab", 1}, {"2d", 2}, {"off", 2})},
        {"mvc-3d-threads", OPT_INT(threads), M_RANGE(0, 128)},
        {0}
    },
    .size = sizeof(struct vd_edge264mvc_params),
    .defaults = &(const struct vd_edge264mvc_params){
        .layout = 0,
        .threads = 0,
    },
};
#undef OPT_BASE_STRUCT

struct nal_ref {
    const uint8_t *data;
    size_t size;
};

struct priv {
    struct mp_decoder public;
    struct vd_edge264mvc_params *opts;
    Edge264MvcDecoder *dec;
    const struct mp_codec_params *codec;
    struct nal_ref *extra_nals;
    int num_extra_nals;
    int next_extra_nal;
    bool extra_ready;
    bool extra_sent;
    int avcc_size;
    struct demux_packet *pkt;
    size_t pkt_pos;
    bool pkt_is_avcc;
    bool pkt_mode_known;
    uint8_t *nal_buf;
    size_t nal_cap;
    size_t nal_size;
    int64_t nal_pts;
    int64_t nal_user;
    bool nal_pending;
    bool eof_received;
    bool draining;
    bool eof_output;
    int unsupported_logged;
};

static size_t find_start_code(const uint8_t *buf, size_t size, size_t pos)
{
    for (size_t i = pos; i + 3 <= size; i++) {
        if (buf[i] == 0 && buf[i + 1] == 0 && buf[i + 2] == 1)
            return i > 0 && buf[i - 1] == 0 ? i - 1 : i;
    }
    return size;
}

static bool next_annexb_nal(const uint8_t *buf, size_t size, size_t *pos,
                            const uint8_t **nal, size_t *nal_size)
{
    while (*pos < size) {
        size_t start = find_start_code(buf, size, *pos);
        if (start >= size)
            return false;
        size_t payload = start + 3 + (buf[start + 2] == 0);
        size_t next = find_start_code(buf, size, payload);
        size_t end = next;
        while (end > payload && buf[end - 1] == 0)
            end--;
        *pos = next;
        if (end > payload) {
            *nal = buf + payload;
            *nal_size = end - payload;
            return true;
        }
    }
    return false;
}

static bool next_avcc_nal(const uint8_t *buf, size_t size, size_t *pos,
                          int length_size, const uint8_t **nal, size_t *nal_size)
{
    if (length_size < 1 || length_size > 4)
        return false;
    while (*pos + length_size <= size) {
        size_t length = 0;
        for (int i = 0; i < length_size; i++)
            length = (length << 8) | buf[*pos + i];
        *pos += length_size;
        if (!length) {
            if (*pos >= size)
                return false;
            continue;
        }
        if (length > size - *pos)
            return false;
        *nal = buf + *pos;
        *nal_size = length;
        *pos += length;
        return true;
    }
    return false;
}

static void append_extra_nal(struct priv *p, const uint8_t *data, size_t size)
{
    if (!size)
        return;
    MP_TARRAY_GROW(p->public.f, p->extra_nals, p->num_extra_nals);
    p->extra_nals[p->num_extra_nals++] = (struct nal_ref){
        .data = data,
        .size = size,
    };
}

static void parse_avcc_extradata(struct priv *p, const uint8_t *data, int size)
{
    if (size < 7 || data[0] != 1)
        return;
    p->avcc_size = (data[4] & 3) + 1;
    int pos = 5;
    int num_sps = data[pos++] & 0x1f;
    for (int n = 0; n < num_sps; n++) {
        if (pos + 2 > size)
            return;
        int len = (data[pos] << 8) | data[pos + 1];
        pos += 2;
        if (len > size - pos)
            return;
        append_extra_nal(p, data + pos, len);
        pos += len;
    }
    if (pos >= size)
        return;
    int num_pps = data[pos++];
    for (int n = 0; n < num_pps; n++) {
        if (pos + 2 > size)
            return;
        int len = (data[pos] << 8) | data[pos + 1];
        pos += 2;
        if (len > size - pos)
            return;
        append_extra_nal(p, data + pos, len);
        pos += len;
    }

    // mvcC 等扩展示例可能把 subset SPS 放在标准 SPS/PPS 之后。
    // 搜索 Annex-B 起始码并保留其中的 7、8、15 号参数集，避免猜测私有布局。
    size_t scan = pos;
    while (scan < (size_t)size) {
        const uint8_t *nal = NULL;
        size_t nal_size = 0;
        if (!next_annexb_nal(data, size, &scan, &nal, &nal_size))
            break;
        unsigned type = nal[0] & 0x1f;
        if (type == 7 || type == 8 || type == 15)
            append_extra_nal(p, nal, nal_size);
    }
}

static void prepare_extradata(struct priv *p)
{
    if (p->extra_ready || !p->codec)
        return;
    p->extra_ready = true;

    const struct mp_codec_params *codec = p->codec;
    const uint8_t *data = codec->extradata;
    int size = codec->extradata_size;
    if ((!data || size <= 0) && codec->lav_codecpar) {
        data = codec->lav_codecpar->extradata;
        size = codec->lav_codecpar->extradata_size;
    }
    if (!data || size <= 0) {
        p->extra_sent = true;
        return;
    }

    if (size >= 7 && data[0] == 1) {
        parse_avcc_extradata(p, data, size);
        return;
    }

    size_t pos = 0;
    while (pos < (size_t)size) {
        const uint8_t *nal = NULL;
        size_t nal_size = 0;
        if (!next_annexb_nal(data, size, &pos, &nal, &nal_size))
            break;
        append_extra_nal(p, nal, nal_size);
    }
}

static void return_packet(struct mp_filter *f, struct priv *p)
{
    if (!p->pkt)
        return;
    demux_packet_pool_push(f->packet_pool, p->pkt);
    p->pkt = NULL;
    p->pkt_pos = 0;
    p->pkt_mode_known = false;
}

static bool packet_next_nal(struct priv *p, const uint8_t **nal, size_t *nal_size)
{
    if (!p->pkt || p->pkt_pos >= p->pkt->len)
        return false;

    if (!p->pkt_mode_known) {
        p->pkt_mode_known = true;
        const uint8_t *buf = p->pkt->buffer;
        size_t len = p->pkt->len;
        bool annexb = (len >= 3 && buf[0] == 0 && buf[1] == 0 &&
                       (buf[2] == 1 || (len >= 4 && buf[2] == 0 && buf[3] == 1)));
        p->pkt_is_avcc = !annexb && p->avcc_size > 0;
    }

    if (p->pkt_is_avcc)
        return next_avcc_nal(p->pkt->buffer, p->pkt->len, &p->pkt_pos,
                             p->avcc_size, nal, nal_size);
    return next_annexb_nal(p->pkt->buffer, p->pkt->len, &p->pkt_pos,
                           nal, nal_size);
}

static bool queue_nal(struct priv *p, const uint8_t *nal, size_t nal_size,
                      int64_t pts, int64_t user_data)
{
    if (p->nal_cap < nal_size) {
        p->nal_buf = talloc_realloc(p->public.f, p->nal_buf, uint8_t,
                                    nal_size);
        p->nal_cap = nal_size;
    }
    memcpy(p->nal_buf, nal, nal_size);
    p->nal_size = nal_size;
    p->nal_pts = pts;
    p->nal_user = user_data;
    p->nal_pending = true;
    return true;
}

static const char *format_name(bool mono, bool chroma_422, int depth)
{
    if (mono) {
        if (depth == 8)
            return "gray";
        return depth == 9 ? "gray9le" : "gray10le";
    }
    if (chroma_422) {
        if (depth == 8)
            return "yuv422p";
        return depth == 9 ? "yuv422p9le" : "yuv422p10le";
    }
    if (depth == 8)
        return "yuv420p";
    return depth == 9 ? "yuv420p9le" : "yuv420p10le";
}

static struct mp_image *make_image(struct priv *p, const Edge264MvcFrame *frame)
{
    const Edge264MvcView *base = &frame->views[0];
    const Edge264MvcView *dep = &frame->views[1];
    int w = frame->width_Y;
    int h = frame->height_Y;
    int depth = frame->bit_depth_Y;
    if (w <= 0 || h <= 0 || depth < 8 || depth > 10 ||
        depth != frame->bit_depth_C ||
        !base->planes[0]) {
        MP_ERR(p->public.f, "Unsupported MVC frame geometry/depth.\n");
        return NULL;
    }

    bool mono = !base->planes[1];
    bool chroma_422 = !mono && frame->height_C == h;
    bool chroma_420 = !mono && !chroma_422 &&
                      (h + 1) / 2 == frame->height_C;
    if (!mono && !chroma_420 && !chroma_422) {
        MP_ERR(p->public.f, "Unsupported MVC chroma geometry %dx%d.\n",
               frame->width_C, frame->height_C);
        return NULL;
    }
    if (!mono && (w & 1)) {
        MP_ERR(p->public.f, "Odd MVC luma width is unsupported.\n");
        return NULL;
    }

    bool has_dep = dep->planes[0] != NULL;
    bool stereo = has_dep && p->opts->layout != 2;
    if (stereo && (w & 1)) {
        MP_ERR(p->public.f, "Odd packed MVC width is unsupported.\n");
        return NULL;
    }
    if (stereo && p->opts->layout == 1 && (h & 1)) {
        MP_ERR(p->public.f, "Odd packed MVC height is unsupported.\n");
        return NULL;
    }
    if (stereo && (dep->planes[1] != NULL) != !mono) {
        MP_ERR(p->public.f, "MVC views use different chroma layouts.\n");
        return NULL;
    }

    bool tab = stereo && p->opts->layout == 1;
    int out_w = stereo && !tab ? w * 2 : w;
    int out_h = stereo && tab ? h * 2 : h;
    const char *name = format_name(mono, chroma_422, depth);
    int fmt = mp_imgfmt_from_name(bstr0(name));
    if (fmt <= 0) {
        MP_ERR(p->public.f, "Unsupported MVC pixel format %s.\n", name);
        return NULL;
    }

    struct mp_image *img = mp_image_alloc(fmt, out_w, out_h);
    if (!img)
        return NULL;
    img->params.p_w = 1;
    img->params.p_h = 1;
    img->params.stereo3d = stereo
        ? (tab ? MP_STEREO3D_AB2L : MP_STEREO3D_SBS2L)
        : MP_STEREO3D_MONO;

    size_t bpp = depth > 8 ? 2 : 1;
    size_t y_bytes = (size_t)w * bpp;
    int right = stereo && !tab ? w * (int)bpp : 0;
    for (int y = 0; y < h; y++) {
        uint8_t *dst = img->planes[0] + (size_t)y * img->stride[0];
        memcpy(dst,
               base->planes[0] + (size_t)y * frame->stride_Y, y_bytes);
        if (stereo) {
            // TAB 的右眼位于下半平面，不能与左眼一起整体下移。
            uint8_t *dep_dst = tab
                ? img->planes[0] + (size_t)(y + h) * img->stride[0]
                : dst + right;
            memcpy(dep_dst, dep->planes[0] + (size_t)y * frame->stride_Y,
                   y_bytes);
        }
    }

    if (!mono) {
        int cw = frame->width_C;
        int ch = frame->height_C;
        size_t c_bytes = (size_t)cw * bpp;
        for (int plane = 1; plane <= 2; plane++) {
            int right_c = stereo && !tab ? cw * (int)bpp : 0;
            for (int y = 0; y < ch; y++) {
                uint8_t *dst = img->planes[plane] +
                               (size_t)y * img->stride[plane];
                memcpy(dst, base->planes[plane] +
                       (size_t)y * frame->stride_C, c_bytes);
                if (stereo) {
                    uint8_t *dep_dst = tab
                        ? img->planes[plane] + (size_t)(y + ch) * img->stride[plane]
                        : dst + right_c;
                    memcpy(dep_dst, dep->planes[plane] +
                           (size_t)y * frame->stride_C, c_bytes);
                }
            }
        }
    }

    int64_t stamp = base->pts;
    img->pts = stamp == INT64_MIN ? MP_NOPTS_VALUE : stamp / 1e6;
    img->dts = img->pts;
    if (base->user_data > 0)
        img->pkt_duration = base->user_data / 1e6;
    return img;
}

static void reset_state(struct mp_filter *f, struct priv *p)
{
    return_packet(f, p);
    p->nal_pending = false;
    p->next_extra_nal = 0;
    p->extra_sent = false;
    p->eof_received = false;
    p->draining = false;
    p->eof_output = false;
    p->unsupported_logged = 0;
    if (p->dec)
        edge264mvc_flush(p->dec);
}

static void reset(struct mp_filter *f)
{
    struct priv *p = f->priv;
    reset_state(f, p);
}

static void destroy(struct mp_filter *f)
{
    struct priv *p = f->priv;
    return_packet(f, p);
    if (p->dec)
        edge264mvc_close(&p->dec);
}

static void fail_filter(struct mp_filter *f, const char *reason, int rc)
{
    MP_ERR(f, "edge264mvc: %s (%d).\n", reason, rc);
    mp_filter_internal_mark_failed(f);
}

static void process(struct mp_filter *f)
{
    struct priv *p = f->priv;
    if (!mp_pin_in_needs_data(f->ppins[1]))
        return;

    while (mp_pin_in_needs_data(f->ppins[1])) {
        if (p->nal_pending) {
            int rc = edge264mvc_send_nal(p->dec, p->nal_buf, p->nal_size,
                                         p->nal_pts, p->nal_user);
            if (rc == EDGE264MVC_AGAIN)
                return;
            p->nal_pending = false;
            if (rc == EDGE264MVC_NOMEM || rc == EDGE264MVC_INVALID) {
                fail_filter(f, "send_nal failed", rc);
                return;
            }
            if (rc == EDGE264MVC_CORRUPT || rc == EDGE264MVC_UNSUPPORTED) {
                if (p->unsupported_logged++ < 4)
                    MP_VERBOSE(f, "edge264mvc skipped NAL (%d).\n", rc);
            }
            mp_filter_internal_mark_progress(f);
            continue;
        }

        Edge264MvcFrame decoded;
        int rc = edge264mvc_receive_frame(p->dec, &decoded);
        if (rc == EDGE264MVC_OK) {
            struct mp_image *img = make_image(p, &decoded);
            edge264mvc_release_frame(p->dec, &decoded);
            if (!img) {
                mp_filter_internal_mark_failed(f);
                return;
            }
            mp_pin_in_write(f->ppins[1], MAKE_FRAME(MP_FRAME_VIDEO, img));
            return;
        }
        if (rc == EDGE264MVC_END) {
            if (!p->eof_output) {
                mp_pin_in_write(f->ppins[1], MP_EOF_FRAME);
                p->eof_output = true;
            }
            return;
        }
        if (rc == EDGE264MVC_INVALID) {
            fail_filter(f, "receive_frame failed", rc);
            return;
        }
        if (p->draining)
            return;

        if (p->eof_received) {
            int end_rc = edge264mvc_send_end(p->dec);
            if (end_rc != EDGE264MVC_OK) {
                fail_filter(f, "send_end failed", end_rc);
                return;
            }
            p->draining = true;
            mp_filter_internal_mark_progress(f);
            continue;
        }

        if (!p->pkt) {
            struct mp_frame in_frame = mp_pin_out_read(f->ppins[0]);
            if (!in_frame.type)
                return;
            if (in_frame.type == MP_FRAME_EOF) {
                p->eof_received = true;
                mp_filter_internal_mark_progress(f);
                continue;
            }
            if (in_frame.type != MP_FRAME_PACKET) {
                mp_frame_unref(&in_frame);
                mp_filter_internal_mark_failed(f);
                return;
            }
            p->pkt = in_frame.data;
            p->pkt_pos = 0;
            p->pkt_mode_known = false;
        }

        if (!p->extra_sent) {
            if (p->next_extra_nal < p->num_extra_nals) {
                struct nal_ref *ref = &p->extra_nals[p->next_extra_nal++];
                queue_nal(p, ref->data, ref->size, INT64_MIN, 0);
                continue;
            }
            p->extra_sent = true;
        }

        const uint8_t *nal = NULL;
        size_t nal_size = 0;
        if (!packet_next_nal(p, &nal, &nal_size)) {
            return_packet(f, p);
            mp_filter_internal_mark_progress(f);
            continue;
        }
        int64_t stamp = p->pkt->pts == MP_NOPTS_VALUE
            ? INT64_MIN : (int64_t)(p->pkt->pts * 1e6);
        int64_t user = p->pkt->duration > 0
            ? (int64_t)(p->pkt->duration * 1e6) : 0;
        unsigned type = nal[0] & 0x1f;
        if (!type || (type >= 24 && type <= 31)) {
            if (p->unsupported_logged++ < 4)
                MP_VERBOSE(f, "edge264mvc skipped NAL type %u.\n", type);
            mp_filter_internal_mark_progress(f);
            continue;
        }
        queue_nal(p, nal, nal_size, stamp, user);
    }
}

static const struct mp_filter_info vd_edge264mvc_filter = {
    .name = "vd_edge264mvc",
    .priv_size = sizeof(struct priv),
    .process = process,
    .reset = reset,
    .destroy = destroy,
};

static struct mp_decoder *create(struct mp_filter *parent,
                                 struct mp_codec_params *codec,
                                 const char *decoder)
{
    if (!codec->codec || strcmp(codec->codec, "h264") != 0)
        return NULL;

    struct mp_filter *f = mp_filter_create(parent, &vd_edge264mvc_filter);
    if (!f)
        return NULL;
    mp_filter_add_pin(f, MP_PIN_IN, "in");
    mp_filter_add_pin(f, MP_PIN_OUT, "out");
    f->log = mp_log_new(f, parent->log, NULL);

    struct priv *p = f->priv;
    p->public.f = f;
    p->codec = codec;
    p->opts = mp_get_config_group(p, f->global, &vd_edge264mvc_conf);

    Edge264MvcSettings settings;
    edge264mvc_default_settings(&settings);
    settings.n_threads = p->opts->threads;
    int rc = edge264mvc_open(&p->dec, &settings);
    if (rc != EDGE264MVC_OK) {
        MP_WARN(f, "edge264mvc_open() failed (%d).\n", rc);
        talloc_free(f);
        return NULL;
    }

    p->extra_ready = false;
    p->extra_sent = false;
    prepare_extradata(p);
    MP_INFO(f, "Opened edge264-mvc %s (mvc-3d=%d, threads=%d).\n",
            edge264mvc_version(), p->opts->layout, p->opts->threads);
    return &p->public;
}

static void add_decoders(struct mp_decoder_list *list)
{
    mp_add_decoder(list, "h264", "edge264mvc",
                   "edge264-mvc H.264 / MVC 3D software decoder");
}

const struct mp_decoder_fns vd_edge264mvc = {
    .create = create,
    .add_decoders = add_decoders,
};
