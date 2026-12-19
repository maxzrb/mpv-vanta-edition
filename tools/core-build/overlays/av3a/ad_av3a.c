// 独立 AV3A 解码器：动态加载运行库，不依赖共享 FFmpeg 的解码器补丁。
#include <windows.h>

#include <libavcodec/packet.h>
#include <libavutil/intreadwrite.h>

#include <limits.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>

#include "config.h"
#include "osdep/io.h"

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

#include "audio/decode/av3a_common.h"
#include "audio/decode/av3a_runtime.h"

#define AV3A_SAMPLE_CAPACITY (AV3A_MAX_CHANNELS * 2048)

#define OPT_BASE_STRUCT struct ad_av3a_params
struct ad_av3a_params {
    int render;
    char *content;
};

const struct m_sub_options ad_av3a_conf = {
    .opts = (const m_option_t[]) {
        {"render", OPT_CHOICE(render, {"native", 0}, {"binaural", 1}, {"speakers", 2})},
        {"content", OPT_STRING(content)},
        {0}
    },
    .change_flags = UPDATE_AD,
    .size = sizeof(struct ad_av3a_params),
    .defaults = &(const struct ad_av3a_params){
        .render = AV3A_RENDER_NATIVE,
        .content = "-1",
    },
};

struct priv {
    struct mp_decoder public;
    struct mp_codec_params *codec;
    HMODULE module;
    Av3aRuntime *runtime;
    int rate;
    float *samples;
    struct mp_chmap chmap;
    bool have_format;
    bool draining;
    bool eof_sent;
    bool reported;
    double next_pts;
    uint32_t skip_samples;
    uint32_t trim_samples;

    uint32_t (*abi_version)(void);
    Av3aRuntime *(*create_runtime)(void);
    void (*destroy_runtime)(Av3aRuntime *runtime);
    int32_t (*set_policy)(Av3aRuntime *runtime, int32_t content_id, uint32_t render_mode);
    int32_t (*feed)(Av3aRuntime *runtime, const uint8_t *data, size_t length,
                    char *error_buffer, size_t error_buffer_size);
    int32_t (*pop)(Av3aRuntime *runtime, float *output, size_t capacity_samples,
                   uint32_t *out_channels, uint32_t *out_samples_per_channel,
                   char *error_buffer, size_t error_buffer_size);
    int32_t (*get_layout)(Av3aRuntime *runtime, Av3aRuntimeLayout *output);
    int32_t (*reset_runtime)(Av3aRuntime *runtime, char *error_buffer, size_t error_buffer_size);
    int32_t (*flush)(Av3aRuntime *runtime, char *error_buffer, size_t error_buffer_size);
    int32_t (*content_info)(Av3aRuntime *runtime, char *buffer, size_t buffer_size);
};

static bool codec_is_av3a(const char *codec)
{
    return codec && (!strcmp(codec, "av3a") || !strcmp(codec, "avs3a") ||
                     !strcmp(codec, "libarcdav3a"));
}

static void log_runtime_error(struct mp_filter *da, const char *prefix, const char *error)
{
    MP_ERR(da, "AV3A: %s: %s\n", prefix, error && error[0] ? error : "未知错误");
}

static bool load_runtime(struct mp_filter *da, struct priv *p,
                         struct mp_codec_params *codec)
{
    wchar_t exe[32768];
    DWORD length = GetModuleFileNameW(NULL, exe, MP_ARRAY_SIZE(exe));
    if (!length || length >= MP_ARRAY_SIZE(exe))
        return false;
    wchar_t *tail = wcsrchr(exe, L'\\');
    if (!tail)
        return false;
    *tail = 0;

    char *root = talloc_asprintf(da, "%s/runtimes/av3a", mp_to_utf8(da, exe));
    char *library = talloc_asprintf(da, "%s/av3a_decoder.dll", root);
    if (!library || strchr(root, ';'))
        goto fail;
    if (GetFileAttributesW(mp_from_utf8(da, library)) == INVALID_FILE_ATTRIBUTES) {
        MP_WARN(da, "AV3A: 缺少运行库 %s\n", library);
        goto fail;
    }
    p->module = LoadLibraryExW(mp_from_utf8(da, library), NULL,
                              LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR |
                              LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!p->module) {
        MP_ERR(da, "AV3A: 无法加载 %s（Win32 错误 %lu）\n", library,
               (unsigned long)GetLastError());
        goto fail;
    }

#define LOAD_RUNTIME(target, symbol) do { \
    target = (__typeof__(target))GetProcAddress(p->module, #symbol); \
    if (!target) goto fail; \
} while (0)
    LOAD_RUNTIME(p->abi_version, av3a_runtime_abi_version);
    LOAD_RUNTIME(p->create_runtime, av3a_runtime_create);
    LOAD_RUNTIME(p->destroy_runtime, av3a_runtime_destroy);
    LOAD_RUNTIME(p->set_policy, av3a_runtime_set_policy);
    LOAD_RUNTIME(p->feed, av3a_runtime_feed);
    LOAD_RUNTIME(p->pop, av3a_runtime_pop);
    LOAD_RUNTIME(p->get_layout, av3a_runtime_get_layout);
    LOAD_RUNTIME(p->reset_runtime, av3a_runtime_reset);
    LOAD_RUNTIME(p->flush, av3a_runtime_flush);
    LOAD_RUNTIME(p->content_info, av3a_runtime_content_info);
#undef LOAD_RUNTIME
    if (p->abi_version() != AV3A_RUNTIME_ABI_VERSION) {
        MP_ERR(da, "AV3A: 运行库 ABI 不匹配：0x%08x\n", p->abi_version());
        goto fail;
    }

    HMODULE pinned;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS |
                            GET_MODULE_HANDLE_EX_FLAG_PIN,
                            (LPCWSTR)p->create_runtime, &pinned) ||
        pinned != p->module)
        goto fail;

    p->runtime = p->create_runtime();
    if (!p->runtime)
        goto fail;

    struct ad_av3a_params *opts =
        mp_get_config_group(da, da->global, &ad_av3a_conf);
    int32_t content = -1;
    if (opts->content && opts->content[0]) {
        char *end = NULL;
        long value = strtol(opts->content, &end, 10);
        if (end && !end[0] && value >= -1 && value <= 255)
            content = (int32_t)value;
        else
            MP_WARN(da, "AV3A: 无效的内容预选 ID '%s'，使用默认全部对象\n",
                    opts->content);
    }
    if (p->set_policy(p->runtime, content, (uint32_t)opts->render) != 0) {
        MP_WARN(da, "AV3A: 当前运行库不接受所选模式，回退原生 PCM\n");
        p->set_policy(p->runtime, content, AV3A_RENDER_NATIVE);
    }

    p->rate = codec->samplerate > 0 ? codec->samplerate : 48000;
    if (mp_chmap_is_valid(&codec->channels)) {
        p->chmap = codec->channels;
    } else {
        memset(&p->chmap, 0, sizeof(p->chmap));
        p->chmap.num = MPCLAMP(codec->channels.num, 0, MP_NUM_CHANNELS);
        for (int i = 0; i < p->chmap.num; i++)
            p->chmap.speaker[i] = MP_SPEAKER_ID_NA;
    }
    p->samples = talloc_array(da, float, AV3A_SAMPLE_CAPACITY);
    if (!p->samples)
        goto fail;
    return true;

fail:
    if (p->runtime && p->destroy_runtime)
        p->destroy_runtime(p->runtime);
    p->runtime = NULL;
    if (p->module)
        FreeLibrary(p->module);
    p->module = NULL;
    return false;
}

static void reset(struct mp_filter *da)
{
    struct priv *p = da->priv;
    char error[512] = {0};
    p->draining = p->eof_sent = p->reported = false;
    p->next_pts = MP_NOPTS_VALUE;
    p->skip_samples = p->trim_samples = 0;
    if (p->runtime && p->reset_runtime &&
        p->reset_runtime(p->runtime, error, sizeof(error)) != 0)
        log_runtime_error(da, "复位失败", error);
}

static void destroy(struct mp_filter *da)
{
    struct priv *p = da->priv;
    if (p->runtime && p->destroy_runtime)
        p->destroy_runtime(p->runtime);
    p->runtime = NULL;
    if (p->module)
        FreeLibrary(p->module);
    p->module = NULL;
}

static bool ensure_output_format(struct priv *p, uint32_t channels)
{
    if (p->have_format)
        return channels == p->chmap.num;

    Av3aRuntimeLayout layout = {0};
    int32_t result = p->get_layout(p->runtime, &layout);
    if (result != 1 || !layout.channels || layout.channels > MP_NUM_CHANNELS ||
        layout.channels != channels)
        return false;
    p->rate = layout.sample_rate ? (int)layout.sample_rate : p->rate;
    av3a_make_chmap(&p->chmap, layout.channels, layout.bed_channels,
                    layout.channel_config, layout.profile);
    if (!mp_chmap_is_valid(&p->chmap))
        return false;

    p->codec->samplerate = p->rate;
    p->codec->channels = p->chmap;
    p->codec->bitrate = (int)layout.bitrate;
    p->have_format = true;
    return true;
}

static int emit_frame(struct mp_filter *da)
{
    struct priv *p = da->priv;
    uint32_t channels = 0, samples_per_channel = 0;
    char error[512] = {0};
    int32_t result = p->pop(p->runtime, p->samples, AV3A_SAMPLE_CAPACITY,
                            &channels, &samples_per_channel, error, sizeof(error));
    if (result < 0) {
        log_runtime_error(da, "解码失败", error);
        return -1;
    }
    if (result == 0)
        return 0;
    if (!samples_per_channel || !channels || channels > MP_NUM_CHANNELS ||
        (uint64_t)channels * samples_per_channel > AV3A_SAMPLE_CAPACITY) {
        MP_ERR(da, "AV3A: 输出尺寸无效（%u 声道 × %u 样本）\n",
               channels, samples_per_channel);
        return -1;
    }
    if (!ensure_output_format(p, channels)) {
        MP_ERR(da, "AV3A: 输出声道布局无效（%u 声道）\n", channels);
        return -1;
    }

    struct mp_aframe *frame = mp_aframe_create();
    mp_aframe_set_format(frame, AF_FORMAT_FLOAT);
    mp_aframe_set_rate(frame, p->rate);
    mp_aframe_set_chmap(frame, &p->chmap);
    if (p->next_pts != MP_NOPTS_VALUE) {
        mp_aframe_set_pts(frame, p->next_pts);
        p->next_pts += (double)samples_per_channel / p->rate;
    }
    if (!mp_aframe_alloc_data(frame, samples_per_channel)) {
        talloc_free(frame);
        return -1;
    }
    memcpy(mp_aframe_get_data_rw(frame)[0], p->samples,
           (size_t)channels * samples_per_channel * sizeof(float));

    uint32_t skip = MPMIN(p->skip_samples, samples_per_channel);
    if (skip) {
        mp_aframe_skip_samples(frame, skip);
        p->skip_samples -= skip;
    }
    uint32_t current_size = mp_aframe_get_size(frame);
    uint32_t trim = MPMIN(p->trim_samples, current_size);
    if (trim) {
        mp_aframe_set_size(frame, current_size - trim);
        p->trim_samples -= trim;
    }
    mp_aframe_sanitize_float(frame);
    if (!mp_aframe_get_size(frame)) {
        talloc_free(frame);
        mp_filter_internal_mark_progress(da);
        return 0;
    }
    if (!p->reported) {
        MP_INFO(da, "AV3A: %u 声道，%d Hz\n", channels, p->rate);
        p->reported = true;
    }
    mp_pin_in_write(da->ppins[1], MAKE_FRAME(MP_FRAME_AUDIO, frame));
    return 1;
}

static void process(struct mp_filter *da)
{
    struct priv *p = da->priv;
    if (!mp_pin_in_needs_data(da->ppins[1]))
        return;

    for (;;) {
        int emitted = emit_frame(da);
        if (emitted < 0) {
            mp_filter_internal_mark_failed(da);
            return;
        }
        if (emitted > 0)
            return;

        if (p->draining) {
            if (!p->eof_sent) {
                mp_pin_in_write(da->ppins[1], MAKE_FRAME(MP_FRAME_EOF, NULL));
                p->eof_sent = true;
            }
            return;
        }

        struct mp_frame input = mp_pin_out_read(da->ppins[0]);
        if (!input.type)
            return;
        if (input.type == MP_FRAME_EOF) {
            char error[512] = {0};
            if (p->flush(p->runtime, error, sizeof(error)) != 0)
                MP_WARN(da, "AV3A: 结尾不完整帧：%s\n", error);
            p->draining = true;
            mp_filter_internal_mark_progress(da);
            continue;
        }
        if (input.type != MP_FRAME_PACKET) {
            mp_frame_unref(&input);
            mp_filter_internal_mark_failed(da);
            return;
        }

        struct demux_packet *packet = input.data;
        if (p->next_pts == MP_NOPTS_VALUE && packet->pts != MP_NOPTS_VALUE)
            p->next_pts = packet->pts;
        if (packet->avpacket) {
            size_t side_size = 0;
            const uint8_t *side = av_packet_get_side_data(packet->avpacket,
                                                         AV_PKT_DATA_SKIP_SAMPLES,
                                                         &side_size);
            if (side && side_size >= 10) {
                p->skip_samples += AV_RL32(side);
                p->trim_samples += AV_RL32(side + 4);
            }
        }

        char error[512] = {0};
        int32_t result = p->feed(p->runtime, packet->buffer, packet->len,
                                 error, sizeof(error));
        mp_frame_unref(&input);
        if (result != 0) {
            log_runtime_error(da, "分帧失败", error);
            mp_filter_internal_mark_failed(da);
            return;
        }
        mp_filter_internal_mark_progress(da);
    }
}

static int control(struct mp_filter *da, enum dec_ctrl cmd, void *arg)
{
    struct priv *p = da->priv;
    if (cmd != ADCTRL_GET_AUDIO_AV3A_INFO || !p->runtime || !arg)
        return CONTROL_UNKNOWN;
    struct mp_audio_av3a_info_request *request = arg;
    if (!request->buffer || !request->buffer_size)
        return CONTROL_UNKNOWN;
    int32_t required = p->content_info(p->runtime, request->buffer,
                                       request->buffer_size);
    if (required <= 0 || (size_t)required > request->buffer_size)
        return CONTROL_UNKNOWN;
    return CONTROL_OK;
}

static const struct mp_filter_info filter = {
    .name = "ad_av3a",
    .priv_size = sizeof(struct priv),
    .process = process,
    .reset = reset,
    .destroy = destroy,
};

static struct mp_decoder *create(struct mp_filter *parent,
                                 struct mp_codec_params *codec,
                                 const char *decoder)
{
    (void)decoder;
    if (!codec_is_av3a(codec->codec))
        return NULL;
    struct mp_filter *da = mp_filter_create(parent, &filter);
    if (!da)
        return NULL;
    mp_filter_add_pin(da, MP_PIN_IN, "in");
    mp_filter_add_pin(da, MP_PIN_OUT, "out");
    da->log = mp_log_new(da, parent->log, NULL);

    struct priv *p = da->priv;
    p->public.f = da;
    p->public.control = control;
    p->codec = codec;
    p->next_pts = MP_NOPTS_VALUE;

    if (!load_runtime(da, p, codec)) {
        talloc_free(da);
        return NULL;
    }
    codec->codec_desc = talloc_strdup(codec, "AV3A / Audio Vivid");
    return &p->public;
}

static void add_decoders(struct mp_decoder_list *list)
{
    mp_add_decoder(list, "av3a", "av3a", "AV3A / Audio Vivid via avs3a-rust");
    mp_add_decoder(list, "avs3a", "av3a", "AV3A / Audio Vivid via avs3a-rust");
    mp_add_decoder(list, "libarcdav3a", "av3a",
                   "AV3A / Audio Vivid via avs3a-rust");
}

const struct mp_decoder_fns ad_av3a = {
    .create = create,
    .add_decoders = add_decoders,
};
