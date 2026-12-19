// 基于 mgth/mpv a136dd48248b 的声道映射与解码接口，适配便携运行库。
#include <windows.h>
#include <libavcodec/packet.h>
#include <libavutil/intreadwrite.h>
#include "config.h"
#include "osdep/io.h"
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#include "mpv_talloc.h"
#include "audio/aframe.h"
#include "audio/chmap.h"
#include "audio/format.h"
#include "common/codecs.h"
#include "common/common.h"
#include "common/msg.h"
#include "demux/packet.h"
#include "demux/stheader.h"
#include "filters/f_decoder_wrapper.h"
#include "filters/filter_internal.h"
#include "options/m_config.h"

#include "orender.h"

#define OPT_BASE_STRUCT struct ad_orender_params
struct ad_orender_params {
    // 内置输出配置：0=音箱（speakers.yaml），1=耳机（binaural.yaml）。
    int output;
    // 显式指定 Omniphony 配置 YAML 的绝对路径。只覆盖音箱配置，双耳始终使用内置配置
    // 避免重开音轨时读到旧的多声道布局，让上层脚本把 PAD/DirAC 天空生成器等派生配置交给渲染库。
    // orender_set_option 只认 decode_thread 与 heard_us，生成器只能在建立会话时
    // 通过配置生效，所以这里保留一个完整的配置路径入口。
    char *config;
};
const struct m_sub_options ad_orender_conf = {
    .opts = (const m_option_t[]) {
        {"output", OPT_CHOICE(output, {"speakers", 0}, {"binaural", 1})},
        {"config", OPT_STRING(config)},
        {0}
    },
    .size = sizeof(struct ad_orender_params),
};

struct priv {
    struct mp_decoder public;
    HMODULE module;
    OrenderRenderer *renderer;
    int rate;
    float *samples;
    bool reported, draining, dolby_core, iamf;
    struct mp_frame held;
    __typeof__(&orender_drain) drain;
    __typeof__(&orender_output_packet_pts) packet_pts;
    __typeof__(&orender_output_latency_samples) latency;
    __typeof__(&orender_process) process;
    __typeof__(&orender_channel_layout) layout;
    __typeof__(&orender_reset) reset;
    __typeof__(&orender_destroy) destroy;
    __typeof__(&orender_is_spatial) spatial;
    __typeof__(&orender_object_count) objects;
    // 以下为可选的曲目信息查询（ABI 0.12 起提供），缺失时跳过，不影响解码。
    __typeof__(&orender_source_label) source_label;
    __typeof__(&orender_bed_layout) bed_layout;
    __typeof__(&orender_dialnorm_db) dialnorm;
};

enum {
    OR_L = 0, OR_R = 1, OR_C = 2, OR_LFE = 3, OR_LS = 4, OR_RS = 5,
    OR_TFL = 6, OR_TFR = 7, OR_TSL = 8, OR_TSR = 9, OR_TBL = 10, OR_TBR = 11,
    OR_LSC = 12, OR_RSC = 13, OR_LB = 14, OR_RB = 15, OR_CB = 16, OR_TC = 17,
    OR_LSD = 18, OR_RSD = 19, OR_LW = 20, OR_RW = 21, OR_TFC = 22, OR_LFE2 = 23,
    OR_UNKNOWN = 255,
};

static int label_to_mp_speaker(uint8_t lbl)
{
    switch (lbl) {
    case OR_L:    return MP_SPEAKER_ID_FL;
    case OR_R:    return MP_SPEAKER_ID_FR;
    case OR_C:    return MP_SPEAKER_ID_FC;
    case OR_LFE:  return MP_SPEAKER_ID_LFE;
    case OR_LS:   return MP_SPEAKER_ID_SL;
    case OR_RS:   return MP_SPEAKER_ID_SR;
    case OR_LB:   return MP_SPEAKER_ID_BL;
    case OR_RB:   return MP_SPEAKER_ID_BR;
    case OR_CB:   return MP_SPEAKER_ID_BC;
    case OR_LSC:  return MP_SPEAKER_ID_FLC;
    case OR_RSC:  return MP_SPEAKER_ID_FRC;
    case OR_LW:   return MP_SPEAKER_ID_WL;
    case OR_RW:   return MP_SPEAKER_ID_WR;
    case OR_LFE2: return MP_SPEAKER_ID_LFE2;
    case OR_TFL:  return MP_SPEAKER_ID_TFL;
    case OR_TFR:  return MP_SPEAKER_ID_TFR;
    case OR_TFC:  return MP_SPEAKER_ID_TFC;
    case OR_TBL:  return MP_SPEAKER_ID_TBL;
    case OR_TBR:  return MP_SPEAKER_ID_TBR;
    case OR_TC:   return MP_SPEAKER_ID_TC;
    default:      return MP_SPEAKER_ID_NA;  /* incl. TSL/TSR/LSD/RSD */
    }
}


static void reset(struct mp_filter *da)
{
    struct priv *p = da->priv;
    if (p->renderer) p->reset(p->renderer);
    mp_frame_unref(&p->held);
    p->reported = p->draining = false;
}

static void destroy(struct mp_filter *da)
{
    struct priv *p = da->priv;
    mp_frame_unref(&p->held);
    if (p->renderer) p->destroy(p->renderer);
    if (p->module) FreeLibrary(p->module);
}

#define CAPACITY (8192 * MP_NUM_CHANNELS)
static void process(struct mp_filter *da)
{
    struct priv *p = da->priv;
    if (!mp_pin_in_needs_data(da->ppins[1])) return;
    struct mp_frame frame = {0};
    if (!p->draining) {
        frame = mp_pin_out_read(da->ppins[0]);
        if (!frame.type) return;
        if (frame.type == MP_FRAME_EOF) p->draining = true;
        else if (frame.type != MP_FRAME_PACKET) {
            mp_frame_unref(&frame);
            mp_filter_internal_mark_failed(da);
            return;
        }
    }
    uintptr_t frames = 0;
    uint32_t channels = 0;
    int64_t clock = 0, stamp = INT64_MIN;
    int rc;
    struct mp_frame source = {0};
    bool boundary = p->draining && p->held.type;
    if (boundary) {
        // Dolby 桥保留独立帧等待附属子流。用最后的独立帧划定边界，
        // 只接收原来待输出的那一帧，随后重置以丢弃边界包。
        source = p->held;
        p->held = (struct mp_frame){0};
        struct demux_packet *end = source.data;
        rc = p->process(p->renderer, end->buffer, end->len, 0,
                        p->samples, CAPACITY, &frames, &channels, &clock);
    } else if (p->draining) {
        rc = p->drain(p->renderer, p->samples, CAPACITY, &frames, &channels, &clock);
        if (!rc && !frames) {
            p->draining = false;
            mp_pin_in_write(da->ppins[1], MAKE_FRAME(MP_FRAME_EOF, NULL));
            return;
        }
    } else {
        struct demux_packet *pkt = frame.data;
        if (pkt->pts != MP_NOPTS_VALUE) stamp = (int64_t)(pkt->pts * 1e6);
        rc = p->process(p->renderer, pkt->buffer, pkt->len, stamp,
                        p->samples, CAPACITY, &frames, &channels, &clock);
        if (p->dolby_core && !rc && (!frames || p->held.type)) {
            source = p->held;
            p->held = frame;
        } else {
            source = frame;
        }
    }
    uint32_t skip = 0, trim = 0;
    if (source.type) {
        struct demux_packet *pkt = source.data;
        if (p->dolby_core) stamp = pkt->pts == MP_NOPTS_VALUE ? INT64_MIN : (int64_t)(pkt->pts * 1e6);
        // IAMF 的 trimming 已在 Audio Frame OBU 中由桥处理，容器 side data
        // 仅用于转封装和时间轴，不能再裁一次。
        if (!p->iamf) {
            size_t size = 0;
            const uint8_t *sd = pkt->avpacket ? av_packet_get_side_data(pkt->avpacket, AV_PKT_DATA_SKIP_SAMPLES, &size) : NULL;
            if (sd && size >= 10) {
                skip = AV_RL32(sd);
                trim = AV_RL32(sd + 4);
            }
        }
        mp_frame_unref(&source);
    }
    if (rc) goto fail;
    if (!frames) {
        mp_filter_internal_mark_progress(da);
        return;
    }
    uint8_t labels[MP_NUM_CHANNELS];
    if (!channels || channels > MP_NUM_CHANNELS || frames > CAPACITY / channels ||
        p->layout(p->renderer, labels, MP_NUM_CHANNELS) != channels) goto fail;
    struct mp_chmap map = {.num = channels};
    for (int i = 0; i < channels; i++)
        map.speaker[i] = label_to_mp_speaker(labels[i]);
    if (!mp_chmap_is_valid(&map)) goto fail;
    struct mp_aframe *out = mp_aframe_create();
    mp_aframe_set_format(out, AF_FORMAT_FLOAT);
    mp_aframe_set_rate(out, p->rate);
    mp_aframe_set_chmap(out, &map);
    // 跳转时渲染器的内部时钟归零，保留解复用器的时间轴。
    if (!p->dolby_core) p->packet_pts(p->renderer, &stamp);
    if (stamp != INT64_MIN)
        mp_aframe_set_pts(out, stamp / 1e6 - (double)p->latency(p->renderer) / p->rate);
    if (!mp_aframe_alloc_data(out, frames)) {
        talloc_free(out);
        goto fail;
    }
    memcpy(mp_aframe_get_data_rw(out)[0], p->samples, frames * channels * sizeof(float));
    if (skip) mp_aframe_skip_samples(out, MPMIN(skip, mp_aframe_get_size(out)));
    if (trim) mp_aframe_set_size(out, mp_aframe_get_size(out) - MPMIN(trim, mp_aframe_get_size(out)));
    mp_aframe_sanitize_float(out);
    if (!mp_aframe_get_size(out)) {
        talloc_free(out);
        mp_filter_internal_mark_progress(da);
        return;
    }
    if (!p->reported) {
        MP_INFO(da, "Omniphony: %u channels, spatial=%d, objects=%d\n",
                channels, p->spatial(p->renderer), p->objects(p->renderer));
        // 有曲目信息接口时再补一行，供日志与菜单诊断；接口缺失则整段跳过。
        if (p->source_label || p->bed_layout || p->dialnorm) {
            char label[128] = {0};
            uint8_t bed[MP_NUM_CHANNELS];
            uint32_t bed_n = 0;
            int dial = 0;
            bool have_dial = false;
            if (p->source_label) p->source_label(p->renderer, label, sizeof(label));
            if (p->bed_layout) bed_n = p->bed_layout(p->renderer, bed, MP_NUM_CHANNELS);
            if (p->dialnorm) {
                dial = p->dialnorm(p->renderer);
                have_dial = dial != INT32_MIN;
            }
            MP_INFO(da, "Omniphony: source=\"%s\", bed=%u, dialnorm=%d%s\n",
                    label[0] ? label : "?", bed_n, have_dial ? dial : 0,
                    have_dial ? " dB" : "");
        }
        p->reported = true;
    }
    if (boundary) p->reset(p->renderer);
    mp_pin_in_write(da->ppins[1], MAKE_FRAME(MP_FRAME_AUDIO, out));
    return;
fail:
    MP_ERR(da, "Omniphony: render failed (%d, %u channels)\n", rc, channels);
    mp_filter_internal_mark_failed(da);
}

static const struct mp_filter_info filter = {
    .name = "ad_orender", .priv_size = sizeof(struct priv),
    .process = process, .reset = reset, .destroy = destroy,
};

static struct mp_decoder *create(struct mp_filter *parent,
                                 struct mp_codec_params *codec, const char *decoder)
{
    struct mp_filter *da = mp_filter_create(parent, &filter);
    if (!da) return NULL;
    struct priv *p = da->priv;
    p->public.f = da;
    mp_filter_add_pin(da, MP_PIN_IN, "in");
    mp_filter_add_pin(da, MP_PIN_OUT, "out");
    struct ad_orender_params *opts = mp_get_config_group(da, da->global, &ad_orender_conf);
    wchar_t exe[32768];
    DWORD len = GetModuleFileNameW(NULL, exe, MP_ARRAY_SIZE(exe));
    if (!len || len >= MP_ARRAY_SIZE(exe)) goto fail;
    wchar_t *tail = wcsrchr(exe, 92);
    if (!tail) goto fail;
    *tail = 0;
    char *root = talloc_asprintf(da, "%s/runtimes/omniphony", mp_to_utf8(da, exe));
    if (strchr(root, ';')) goto fail;
    char *bridge = talloc_asprintf(da, "%s/harletty_%s_bridge.dll", root,
                                   !strcmp(codec->codec, "iamf") ? "iamf" :
                                   !strcmp(codec->codec, "dts") ? "dts" : "dolby");
    // 优先用上层脚本指定的完整配置（PAD/DirAC 等派生配置）；否则回落到内置
    // 的 speakers/binaural。显式配置必须是绝对路径，由脚本先做 expand-path。
    char *yaml = !opts->output && opts->config && opts->config[0]
        ? talloc_strdup(da, opts->config)
        : talloc_asprintf(da, "%s/%s.yaml", root, opts->output ? "binaural" : "speakers");
    if (GetFileAttributesW(mp_from_utf8(da, bridge)) == INVALID_FILE_ATTRIBUTES ||
        GetFileAttributesW(mp_from_utf8(da, yaml)) == INVALID_FILE_ATTRIBUTES) goto fail;
    char *lib = talloc_asprintf(da, "%s/orender.dll", root);
    p->module = LoadLibraryExW(mp_from_utf8(da, lib), NULL,
                              LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!p->module) goto fail;
#define LOAD(target, symbol) do { target = (__typeof__(target))GetProcAddress(p->module, #symbol); if (!target) goto fail; } while (0)
    __typeof__(&orender_version_major) major_fn;
    __typeof__(&orender_version_minor) minor_fn;
    __typeof__(&orender_create) start;
    __typeof__(&orender_set_option) set_option;
    __typeof__(&orender_set_channel_mode) set_mode;
    LOAD(major_fn, orender_version_major);
    LOAD(minor_fn, orender_version_minor);
    if (major_fn() != ORENDER_ABI_MAJOR || minor_fn() < ORENDER_ABI_MINOR) goto fail;
    LOAD(start, orender_create);
    LOAD(set_option, orender_set_option);
    LOAD(set_mode, orender_set_channel_mode);
    LOAD(p->process, orender_process);
    LOAD(p->drain, orender_drain);
    LOAD(p->packet_pts, orender_output_packet_pts);
    LOAD(p->latency, orender_output_latency_samples);
    LOAD(p->reset, orender_reset);
    LOAD(p->destroy, orender_destroy);
    LOAD(p->layout, orender_channel_layout);
    LOAD(p->spatial, orender_is_spatial);
    LOAD(p->objects, orender_object_count);
    // 曲目信息查询是 ABI 0.12 的可选补充，缺失时保持为空指针，仅少打一行诊断。
    p->source_label = (__typeof__(p->source_label))GetProcAddress(p->module, "orender_source_label");
    p->bed_layout = (__typeof__(p->bed_layout))GetProcAddress(p->module, "orender_bed_layout");
    p->dialnorm = (__typeof__(p->dialnorm))GetProcAddress(p->module, "orender_dialnorm_db");
#undef LOAD
    p->rate = codec->samplerate > 0 ? codec->samplerate : 48000;
    OrenderConfig cfg = {.sample_rate = p->rate, .config_yaml_path = yaml,
                         .bridge_path = bridge, .codec = codec->codec};
    // 渲染库的线程局部析构函数会在宿主线程退出时执行。解码会话按轨道释放，
    // DLL 保留到进程结束，防止切轨或退出时调用已经卸载的代码。
    HMODULE pinned;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                            (LPCWSTR)start, &pinned) || pinned != p->module) goto fail;
    p->renderer = start(&cfg);
    if (!p->renderer) goto fail;
    p->iamf = strcmp(codec->codec, "iamf") == 0;
    p->dolby_core = strcmp(codec->codec, "eac3") == 0 || strcmp(codec->codec, "ac3") == 0;
    if (set_option(p->renderer, "decode_thread", "off") < 0) goto fail;
    set_mode(p->renderer, 1);
    p->samples = talloc_array(da, float, CAPACITY);
    if (!strcmp(codec->codec, "iamf")) {
        uintptr_t frames = 0;
        uint32_t channels = 0;
        int64_t clock = 0;
        if (!codec->extradata_size || p->process(p->renderer, codec->extradata,
            codec->extradata_size, INT64_MIN, p->samples, CAPACITY, &frames, &channels, &clock) || frames)
            goto fail;
    }
    return &p->public;
fail:
    MP_WARN(da, "Omniphony initialization failed, trying PCM\n");
    talloc_free(da);
    return NULL;
}

static void add_decoders(struct mp_decoder_list *list)
{
    mp_add_decoder(list, "iamf", "orender", "IAMF via Omniphony");
    mp_add_decoder(list, "truehd", "orender",
                   "Spatial audio via liborender (VBAP object rendering)");
    mp_add_decoder(list, "eac3", "orender",
                   "Spatial audio via liborender (VBAP object rendering)");
    mp_add_decoder(list, "ac3", "orender",
                   "Spatial audio via liborender (VBAP object rendering)");
    mp_add_decoder(list, "dts", "orender",
                   "Spatial audio via liborender (VBAP object rendering)");
}

const struct mp_decoder_fns ad_orender = {
    .create = create,
    .add_decoders = add_decoders,
};
