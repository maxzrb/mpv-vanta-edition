#ifndef MPV_AV3A_COMMON_H
#define MPV_AV3A_COMMON_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "audio/chmap.h"

#define AV3A_HEADER_BYTES 9
#define AV3A_MAX_PAYLOAD_BYTES 12300
#define AV3A_MAX_FRAME_BYTES 65536
#define AV3A_MAX_CHANNELS 16
#define AV3A_FRAME_SAMPLES 1024

enum {
    AV3A_PROFILE_CHANNEL = 0,
    AV3A_PROFILE_MIXED = 1,
    AV3A_PROFILE_HOA = 2,
};

enum {
    AV3A_BED_OBJECTS_ONLY = 0,
    AV3A_BED_CHANNEL = 1,
};

enum {
    AV3A_CHANNEL_CONFIG_MONO = 0,
    AV3A_CHANNEL_CONFIG_STEREO = 1,
    AV3A_CHANNEL_CONFIG_5_1 = 2,
    AV3A_CHANNEL_CONFIG_7_1 = 3,
    AV3A_CHANNEL_CONFIG_4_0 = 6,
    AV3A_CHANNEL_CONFIG_5_1_2 = 7,
    AV3A_CHANNEL_CONFIG_5_1_4 = 8,
    AV3A_CHANNEL_CONFIG_7_1_2 = 9,
    AV3A_CHANNEL_CONFIG_7_1_4 = 10,
    AV3A_CHANNEL_CONFIG_HOA1 = 11,
    AV3A_CHANNEL_CONFIG_HOA2 = 12,
    AV3A_CHANNEL_CONFIG_HOA3 = 13,
    AV3A_CHANNEL_CONFIG_INVALID = 0xff,
};

typedef struct Av3aHeader {
    uint32_t sample_rate;
    uint32_t bitrate;
    uint32_t bed_bitrate;
    uint32_t object_bitrate;
    uint32_t frame_len;
    uint32_t header_len;
    uint32_t payload_len;
    uint16_t crc;
    uint8_t profile;
    uint8_t sound_bed_type;
    uint8_t channel_config;
    uint8_t bed_channels;
    uint8_t objects;
    uint8_t channels;
    uint8_t has_lfe;
    uint8_t hoa_order;
} Av3aHeader;

bool av3a_parse_header(const uint8_t *data, size_t size, Av3aHeader *header);
void av3a_make_chmap(struct mp_chmap *map, uint32_t channels,
                     uint32_t bed_channels, uint32_t channel_config,
                     uint32_t profile);

#endif
