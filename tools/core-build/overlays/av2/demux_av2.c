#include <libavutil/intreadwrite.h>
#include "mpv_talloc.h"
#include "common/msg.h"
#include "demux.h"
#include "codec_tags.h"
#include "stream/stream.h"
#include "av2_obu.h"

struct priv {
    struct sh_stream *video;
    bool raw;
    double tick;
    int64_t first;
};

static bool is_key(const uint8_t *buf, int size)
{
    bool sequence = false;
    while (size > 0) {
        int type;
        int n = av2_obu_size(buf, size, &type);
        if (n < 0)
            break;
        if (type == 1)
            sequence = true;
        if (type >= 4 && type <= 7)
            return sequence && type == 4;
        if (n > size)
            break;
        buf += n;
        size -= n;
    }
    return false;
}

static int open_av2(struct demuxer *d, enum demux_check check)
{
    stream_t *s = d->stream;
    uint8_t h[32];
    int got = stream_read_peek(s, h, sizeof(h));
    bool ivf = got == 32 && !memcmp(h, "DKIF", 4) && mp_is_av2_tag(AV_RL32(h + 8));
    unsigned rate = 25, scale = 1;
    if (ivf) {
        rate = AV_RL32(h + 16);
        scale = AV_RL32(h + 20);
        if (AV_RL16(h + 4) || AV_RL16(h + 6) != 32 || !AV_RL16(h + 12) ||
            !AV_RL16(h + 14) || !rate || !scale || rate > INT_MAX || scale > INT_MAX ||
            stream_read(s, h, 32) != 32)
            return -1;
    } else {
        // 同名 .obu 也可能是 AV1。要求时间分隔符、序列头及闭合关键帧。
        if (got < 4 || h[0] != 1 || h[1] != 8)
            return -1;
        uint8_t probe[2048];
        if (!is_key(probe, stream_read_peek(s, probe, sizeof(probe))))
            return -1;
        d->seekable = false;
    }
    struct priv *p = talloc_zero(d, struct priv);
    d->priv = p;
    p->raw = !ivf;
    p->first = stream_tell(s);
    p->tick = (double)scale / rate;
    p->video = demux_alloc_sh_stream(STREAM_VIDEO);
    struct mp_codec_params *c = p->video->codec;
    c->codec = "av2";
    c->codec_desc = "Alliance for Open Media AV2";
    c->fps = (double)rate / scale;
    c->native_tb_num = scale;
    c->native_tb_den = rate;
    if (ivf) {
        c->disp_w = AV_RL16(h + 12);
        c->disp_h = AV_RL16(h + 14);
        uint32_t duration = AV_RL32(h + 24);
        if (duration && duration != UINT32_MAX)
            d->duration = duration * p->tick;
    } else {
        p->video->missing_timestamps = true;
    }
    demux_add_sh_stream(d, p->video);
    return 0;
}

static bool read_packet(struct demuxer *d, struct demux_packet **out)
{
    struct priv *p = d->priv;
    stream_t *s = d->stream;
    int64_t pos = stream_tell(s);
    uint8_t h[12];
    int got = stream_read_peek(s, h, sizeof(h));
    if (!got)
        return false;
    int type = 0;
    int64_t size = p->raw ? (int64_t)av2_obu_size(h, got, &type) :
                   got == 12 ? AV_RL32(h) : 0;
    if (size <= 0 || size > AV2_MAX_PACKET || (!p->raw && stream_read(s, h, 12) != 12)) {
        MP_ERR(d, "AV2 包头无效或截断\n");
        return false;
    }
    struct demux_packet *pkt = new_demux_packet(d->packet_pool, size);
    if (!pkt || stream_read(s, pkt->buffer, size) != size) {
        free_demux_packet(pkt);
        MP_ERR(d, "AV2 包读取失败或截断\n");
        return false;
    }
    pkt->stream = p->video->index;
    pkt->pos = pos;
    pkt->pts = p->raw ? MP_NOPTS_VALUE : AV_RL64(h + 4) * p->tick;
    pkt->keyframe = p->raw ? pos == p->first : is_key(pkt->buffer, size);
    *out = pkt;
    return true;
}

// IVF 没有随机访问索引。只扫描包头和 OBU 前缀，从目标之前的闭合关键帧解码。
static void seek_av2(struct demuxer *d, double target, int flags)
{
    struct priv *p = d->priv;
    stream_t *s = d->stream;
    if (flags & SEEK_FACTOR)
        target *= d->duration;
    int64_t best = p->first;
    if (!p->raw && target > 0 && stream_seek(s, best)) {
        uint8_t h[12], prefix[2048];
        while (stream_read(s, h, 12) == 12) {
            uint32_t n = AV_RL32(h);
            int64_t start = stream_tell(s);
            if (!n || n > AV2_MAX_PACKET || start > INT64_MAX - n ||
                AV_RL64(h + 4) * p->tick > target)
                break;
            int len = stream_read_peek(s, prefix, MPMIN(n, sizeof(prefix)));
            if (is_key(prefix, len))
                best = start - 12;
            if (!stream_seek(s, start + n))
                break;
        }
    }
    if (!stream_seek(s, best))
        MP_ERR(d, "AV2 定位失败\n");
}

const demuxer_desc_t demuxer_desc_av2 = {
    .name = "av2", .desc = "AV2 IVF / OBU",
    .open = open_av2, .read_packet = read_packet, .seek = seek_av2,
};
