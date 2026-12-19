// 裸 AV3A（Audio Vivid）解复用器，避免修改共享 FFmpeg 的解复用注册表。
#include <stdbool.h>
#include <stdint.h>
#include <string.h>

#include "common/common.h"
#include "common/msg.h"
#include "demux/demux.h"
#include "demux/packet.h"
#include "demux/stheader.h"
#include "mpv_talloc.h"
#include "stream/stream.h"

#include "audio/decode/av3a_common.h"

struct priv {
    struct sh_stream *stream_header;
    uint32_t sample_rate;
    uint32_t samples_per_channel;
    uint32_t initial_frame_len;
    uint64_t frame_number;
    bool seekable;
    int64_t *offsets;
    size_t num_offsets;
    size_t capacity_offsets;
};

static double frame_pts(const struct priv *priv, uint64_t frame)
{
    return (double)frame * priv->samples_per_channel / priv->sample_rate;
}

static bool extension_is_av3a(const char *url)
{
    if (!url)
        return false;
    const char *end = strpbrk(url, "?#");
    size_t length = end ? (size_t)(end - url) : strlen(url);
    if (length < 5)
        return false;
    return !_strnicmp(url + length - 5, ".av3a", 5);
}

static bool probe_header(stream_t *stream, Av3aHeader *header)
{
    uint8_t bytes[AV3A_HEADER_BYTES];
    int got = stream_read_peek(stream, bytes, sizeof(bytes));
    if (got < AV3A_HEADER_BYTES)
        return false;
    return av3a_parse_header(bytes, got, header);
}

static bool has_second_frame(stream_t *stream, const Av3aHeader *header)
{
    if (header->frame_len > 16384)
        return false;
    int need = (int)header->frame_len + AV3A_HEADER_BYTES;
    if (stream_peek(stream, need) < need)
        return false;
    uint8_t second[AV3A_HEADER_BYTES];
    if (stream_seek(stream, header->frame_len)) {
        int got = stream_read_peek(stream, second, sizeof(second));
        stream_seek(stream, 0);
        Av3aHeader parsed;
        return got >= AV3A_HEADER_BYTES && av3a_parse_header(second, got, &parsed);
    }
    return false;
}

static int demux_av3a_open(demuxer_t *demuxer, enum demux_check check)
{
    struct stream *stream = demuxer->stream;
    Av3aHeader header;
    if (!probe_header(stream, &header))
        return -1;
    if (check != DEMUX_CHECK_FORCE && check != DEMUX_CHECK_REQUEST &&
        !extension_is_av3a(stream->url) && !has_second_frame(stream, &header))
        return -1;

    struct sh_stream *sh = demux_alloc_sh_stream(STREAM_AUDIO);
    struct mp_codec_params *codec = sh->codec;
    codec->codec = talloc_strdup(codec, "av3a");
    codec->codec_desc = talloc_strdup(codec, "AV3A / Audio Vivid");
    codec->samplerate = (int)header.sample_rate;
    codec->bitrate = (int)header.bitrate;
    av3a_make_chmap(&codec->channels, header.channels, header.bed_channels,
                    header.channel_config, header.profile);
    codec->native_tb_num = 1;
    codec->native_tb_den = (int)header.sample_rate;
    demux_add_sh_stream(demuxer, sh);

    struct priv *p = talloc_zero(demuxer, struct priv);
    p->stream_header = sh;
    p->sample_rate = header.sample_rate;
    p->samples_per_channel = AV3A_FRAME_SAMPLES;
    p->initial_frame_len = header.frame_len;
    p->seekable = stream_seek(stream, 0);
    demuxer->priv = p;

    int64_t size = stream_get_size(stream);
    if (size > 0 && header.frame_len)
        demuxer->duration = ((double)size / header.frame_len) *
                            AV3A_FRAME_SAMPLES / header.sample_rate;
    return 0;
}

static bool read_packet(demuxer_t *demuxer, struct demux_packet **out_packet)
{
    struct priv *p = demuxer->priv;
    struct stream *stream = demuxer->stream;
    for (;;) {
        if (stream->eof)
            return false;
        uint8_t header_bytes[AV3A_HEADER_BYTES];
        int peeked = stream_read_peek(stream, header_bytes, sizeof(header_bytes));
        if (peeked < AV3A_HEADER_BYTES)
            return false;
        Av3aHeader header;
        if (!av3a_parse_header(header_bytes, sizeof(header_bytes), &header)) {
            stream_read_char(stream);
            continue;
        }

        // 帧头实际长度随配置变化，peek 后必须从当前位置完整读取整帧，
        // 不能把固定的最大探测长度当作已经消费的字节数。
        int64_t position = stream_tell(stream);
        struct demux_packet *packet =
            new_demux_packet(demuxer->packet_pool, header.frame_len);
        if (!packet)
            return true;
        if (stream_read(stream, packet->buffer, header.frame_len) !=
            (int)header.frame_len) {
            talloc_free(packet);
            return false;
        }
        packet->keyframe = true;
        packet->pos = position;
        packet->pts = frame_pts(p, p->frame_number);
        packet->stream = p->stream_header->index;
        p->frame_number++;
        *out_packet = packet;
        return true;
    }
}

static void build_index(demuxer_t *demuxer)
{
    struct priv *p = demuxer->priv;
    struct stream *stream = demuxer->stream;
    if (!p->seekable || p->offsets || !stream_seek(stream, 0))
        return;
    uint8_t header_bytes[AV3A_HEADER_BYTES];
    while (!stream->eof && p->num_offsets < 1u << 24) {
        int peeked = stream_read_peek(stream, header_bytes, sizeof(header_bytes));
        Av3aHeader header;
        if (peeked < AV3A_HEADER_BYTES ||
            !av3a_parse_header(header_bytes, sizeof(header_bytes), &header))
            break;
        if (p->num_offsets == p->capacity_offsets) {
            size_t capacity = p->capacity_offsets ? p->capacity_offsets * 2 : 1024;
            p->offsets = talloc_realloc(demuxer, p->offsets, int64_t, capacity);
            p->capacity_offsets = capacity;
        }
        p->offsets[p->num_offsets++] = stream_tell(stream);
        if (!stream_seek(stream, stream_tell(stream) + header.frame_len))
            break;
    }
}

static void seek(demuxer_t *demuxer, double seek_pts, int flags)
{
    struct priv *p = demuxer->priv;
    struct stream *stream = demuxer->stream;
    if (!p->seekable)
        return;
    int64_t size = stream_get_size(stream);
    if (flags & SEEK_FACTOR) {
        int64_t position = size > 0 ? (int64_t)(seek_pts * size) : 0;
        stream_seek(stream, MPCLAMP(position, 0, size > 0 ? size : INT64_MAX));
        p->frame_number = size > 0 && p->initial_frame_len ?
            (uint64_t)(position / p->initial_frame_len) : 0;
        return;
    }
    if (seek_pts < 0)
        seek_pts = 0;

    build_index(demuxer);
    if (!p->offsets || !p->num_offsets)
        return;
    uint64_t target = (uint64_t)(seek_pts * p->sample_rate /
                                 p->samples_per_channel);
    size_t low = 0, high = p->num_offsets;
    while (low < high) {
        size_t middle = low + (high - low) / 2;
        if ((uint64_t)middle < target)
            low = middle + 1;
        else
            high = middle;
    }
    if (low >= p->num_offsets)
        low = p->num_offsets - 1;
    p->frame_number = low;
    stream_seek(stream, p->offsets[low]);
}

const demuxer_desc_t demuxer_desc_av3a = {
    .name = "av3a",
    .desc = "Raw AV3A (Audio Vivid)",
    .open = demux_av3a_open,
    .read_packet = read_packet,
    .seek = seek,
};
