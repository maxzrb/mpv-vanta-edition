#include <libavutil/intreadwrite.h>
// 把同一混音呈现的各子流按时间单元交给 IAMF 复用器，恢复描述符和参数块。
#include <libavutil/iamf.h>
struct ia_mix {
    struct ia_mix *next;
    struct sh_stream *sh;
    AVFormatContext *mux;
    AVStreamGroup **original;
    int *indices, count;
    bool *seen;
    unsigned received;
    double pts, pts_offset, duration;
    int64_t pos;
};

static void ia_drop(struct ia_mix *m)
{
    if (m->mux && m->mux->pb) {
        uint8_t *bytes = NULL;
        avio_close_dyn_buf(m->mux->pb, &bytes);
        m->mux->pb = NULL;
        av_free(bytes);
    }
    m->received = 0;
    memset(m->seen, 0, m->count * sizeof(bool));
}

static void ia_free(struct ia_mix *m)
{
    ia_drop(m);
    if (m->mux) {
        // 复用器借用输入组元数据，销毁前换回自己创建的空对象。
        for (unsigned i = 0; i < m->mux->nb_stream_groups; i++) {
            if (m->original[i]) m->mux->stream_groups[i]->params = m->original[i]->params;
        }
        avformat_free_context(m->mux);
    }
    talloc_free(m);
}

static bool ia_contains(AVStreamGroup *g, AVStream *st)
{
    for (unsigned i = 0; i < group_num_entries(g); i++)
        if (st && group_entry_stream(g, i) == st) return true;
    return false;
}

static unsigned ia_opus_pre_skip(AVCodecParameters *par)
{
    if (par->codec_id != AV_CODEC_ID_OPUS || par->extradata_size < 12 ||
        memcmp(par->extradata, "OpusHead", 8))
        return 0;
    return AV_RL16(par->extradata + 10);
}

// FFmpeg 的 IAMF 解复用会把 OpusHead 的 pre_skip 又暴露为首个 Audio Frame
// OBU 的 start trim。桥只应看到一次，因此重建虚拟轨道时去掉这份重复信息，
// end trim 仍由 OBU 携带。其他 IAMF 编解码器没有内建的等效 pre_skip。
static void ia_strip_duplicate_opus_trim(AVPacket *pkt, AVStream *st)
{
    size_t size = 0;
    uint8_t *sd = av_packet_get_side_data(pkt, AV_PKT_DATA_SKIP_SAMPLES,
                                          &size);
    if (!sd || size < 10)
        return;
    unsigned skip = AV_RL32(sd);
    if (skip && skip == ia_opus_pre_skip(st->codecpar))
        AV_WL32(sd, 0);
}

static void ia_open(demuxer_t *d, AVStreamGroup *mix)
{
    lavf_priv_t *priv = d->priv;
    AVFormatContext *input = priv->avfc;
    if (!group_num_entries(mix) || group_num_entries(mix) > 128) return;
    struct ia_mix *m = talloc_zero(priv, struct ia_mix);
    m->count = priv->num_streams;
    m->indices = talloc_zero_array(m, int, m->count);
    m->seen = talloc_zero_array(m, bool, m->count);
    m->original = talloc_zero_array(m, AVStreamGroup *, input->nb_stream_groups);
    if (avformat_alloc_output_context2(&m->mux, NULL, "iamf", NULL) < 0) goto fail;
    AVFormatContext *out = m->mux;
    for (unsigned i = 0; i < input->nb_stream_groups; i++) {
        AVStreamGroup *g = input->stream_groups[i];
        if (g != mix && (g->type != AV_STREAM_GROUP_PARAMS_IAMF_AUDIO_ELEMENT ||
            !group_num_entries(g) || !ia_contains(mix, group_entry_stream(g, 0)))) continue;
        AVStreamGroup *copy = avformat_stream_group_create(out, g->type, NULL);
        if (!copy) goto fail;
        copy->id = g->id;
        m->original[copy->index] = talloc_zero(m, AVStreamGroup);
        m->original[copy->index]->params = copy->params;
        copy->params = g->params;
        for (unsigned j = 0; j < group_num_entries(g); j++) {
            AVStream *st = group_entry_stream(g, j);
            if (!st || st->index < 0 || st->index >= m->count || !ia_contains(mix, st)) goto fail;
            int *idx = &m->indices[st->index];
            if (!*idx) {
                AVStream *dst = avformat_new_stream(out, NULL);
                if (!dst || avcodec_parameters_copy(dst->codecpar, st->codecpar) < 0) goto fail;
                dst->id = dst->index;
                dst->time_base = st->time_base;
                dst->codecpar->codec_tag = 0;
                *idx = dst->index + 1;
            }
            if (avformat_stream_group_add_stream(copy, out->streams[*idx - 1]) < 0) goto fail;
        }
    }
    if (!out->nb_streams || avio_open_dyn_buf(&out->pb) < 0 || avformat_write_header(out, NULL) < 0) goto fail;
    uint8_t *header = NULL;
    int size = avio_close_dyn_buf(out->pb, &header);
    out->pb = NULL;
    if (size <= 0) { av_free(header); goto fail; }
    m->sh = demux_alloc_sh_stream(STREAM_AUDIO);
    struct mp_codec_params *codec = m->sh->codec;
    codec->codec = "iamf";
    codec->codec_desc = "Immersive Audio Model and Formats";
    codec->samplerate = out->streams[0]->codecpar->sample_rate;
    codec->extradata = talloc_memdup(codec, header, size);
    codec->extradata_size = size;
    av_free(header);
    if (codec->samplerate > 0)
        m->pts_offset = out->streams[0]->codecpar->initial_padding /
                        (double)codec->samplerate;
    m->sh->default_track = mix->disposition & AV_DISPOSITION_DEFAULT;
    AVDictionaryEntry *title = av_dict_get(mix->metadata, "title", NULL, 0);
    m->sh->title = talloc_asprintf(m->sh, "IAMF · %s", title ? title->value : "混音呈现");
    demux_add_sh_stream(d, m->sh);
    m->next = priv->ia;
    priv->ia = m;
    return;
fail:
    MP_WARN(d, "IAMF mix %u: cannot restore descriptors\n", mix->index);
    ia_free(m);
}

static bool ia_packet(demuxer_t *d, struct ia_mix *m, AVPacket *src, AVStream *st,
                      struct demux_packet **output)
{
    int n = src->stream_index;
    if (n >= m->count || !m->indices[n] || !demux_stream_should_read(m->sh)) return false;
    AVFormatContext *out = m->mux;
    if (m->seen[n]) ia_drop(m);
    if (!m->received) {
        if (avio_open_dyn_buf(&out->pb) < 0) goto fail;
        // ISO-BMFF 的 CodecDelay 会让内部 Opus 包从负时间开始，裸 IAMF 又从零
        // 开始。只补容器声明的 initial_padding，不能补每包重复暴露的 OBU trim。
        m->pts = mp_pts_from_av(src->pts, &st->time_base);
        if (m->pts != MP_NOPTS_VALUE)
            m->pts += m->pts_offset;
        m->duration = src->duration * av_q2d(st->time_base);
        m->pos = src->pos;
    }
    AVPacket *pkt = av_packet_clone(src);
    if (!pkt) goto fail;
    pkt->stream_index = m->indices[n] - 1;
    ia_strip_duplicate_opus_trim(pkt, st);
    // 复用器内时钟独立于外层可跳转的 mpv 时间轴。
    pkt->dts = pkt->pts = out->streams[pkt->stream_index]->nb_frames;
    int rc = av_write_frame(out, pkt);
    av_packet_free(&pkt);
    if (rc < 0) goto fail;
    m->seen[n] = true;
    if (++m->received == out->nb_streams) {
        uint8_t *bytes = NULL;
        int len = avio_close_dyn_buf(out->pb, &bytes);
        out->pb = NULL;
        struct demux_packet *dp = len > 0 ? new_demux_packet_from(d->packet_pool, bytes, len) : NULL;
        av_free(bytes);
        if (!dp) goto fail;
        dp->stream = m->sh->index;
        dp->pts = dp->dts = m->pts;
        dp->duration = m->duration;
        dp->pos = m->pos;
        dp->keyframe = true;
        *output = dp;
        ia_drop(m);
    }
    return true;
fail:
    MP_ERR(d, "IAMF: invalid temporal unit\n");
    ia_drop(m);
    return true;
}
