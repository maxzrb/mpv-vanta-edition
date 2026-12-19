#include <string.h>

#include "av3a_common.h"
#include "common/common.h"

static const uint32_t sample_rates[9] = {
    192000, 96000, 48000, 44100, 32000, 24000, 22050, 16000, 8000,
};

static const uint32_t bitrate_mono[] = {
    16000, 32000, 44000, 56000, 64000, 72000, 80000, 96000, 128000, 144000,
    164000, 192000,
};
static const uint32_t bitrate_stereo[] = {
    24000, 32000, 48000, 64000, 80000, 96000, 128000, 144000, 192000, 256000,
    320000,
};
static const uint32_t bitrate_5_1[] = {
    192000, 256000, 320000, 384000, 448000, 512000, 640000, 720000, 144000,
    96000, 128000, 160000,
};
static const uint32_t bitrate_7_1[] = {
    192000, 480000, 256000, 384000, 576000, 640000, 128000, 160000,
};
static const uint32_t bitrate_4_0[] = {
    48000, 96000, 128000, 192000, 256000,
};
static const uint32_t bitrate_5_1_2[] = {
    152000, 320000, 480000, 576000,
};
static const uint32_t bitrate_5_1_4[] = {
    176000, 384000, 576000, 704000, 256000, 448000,
};
static const uint32_t bitrate_7_1_2[] = {
    216000, 480000, 576000, 384000, 768000,
};
static const uint32_t bitrate_7_1_4[] = {
    240000, 608000, 384000, 512000, 832000,
};
static const uint32_t bitrate_foa[] = {
    48000, 96000, 128000, 192000, 256000,
};
static const uint32_t bitrate_hoa2[] = {
    192000, 256000, 320000, 384000, 480000, 512000, 640000,
};
static const uint32_t bitrate_hoa3[] = {
    256000, 320000, 384000, 512000, 640000, 896000,
};

static const struct {
    const uint32_t *values;
    size_t count;
} bitrate_tables[14] = {
    [0] = { bitrate_mono, sizeof(bitrate_mono) / sizeof(bitrate_mono[0]) },
    [1] = { bitrate_stereo, sizeof(bitrate_stereo) / sizeof(bitrate_stereo[0]) },
    [2] = { bitrate_5_1, sizeof(bitrate_5_1) / sizeof(bitrate_5_1[0]) },
    [3] = { bitrate_7_1, sizeof(bitrate_7_1) / sizeof(bitrate_7_1[0]) },
    [6] = { bitrate_4_0, sizeof(bitrate_4_0) / sizeof(bitrate_4_0[0]) },
    [7] = { bitrate_5_1_2, sizeof(bitrate_5_1_2) / sizeof(bitrate_5_1_2[0]) },
    [8] = { bitrate_5_1_4, sizeof(bitrate_5_1_4) / sizeof(bitrate_5_1_4[0]) },
    [9] = { bitrate_7_1_2, sizeof(bitrate_7_1_2) / sizeof(bitrate_7_1_2[0]) },
    [10] = { bitrate_7_1_4, sizeof(bitrate_7_1_4) / sizeof(bitrate_7_1_4[0]) },
    [11] = { bitrate_foa, sizeof(bitrate_foa) / sizeof(bitrate_foa[0]) },
    [12] = { bitrate_hoa2, sizeof(bitrate_hoa2) / sizeof(bitrate_hoa2[0]) },
    [13] = { bitrate_hoa3, sizeof(bitrate_hoa3) / sizeof(bitrate_hoa3[0]) },
};

static const uint8_t channel_counts[14] = {
    1, 2, 6, 8, 12, 24, 4, 8, 10, 10, 12, 4, 9, 16,
};

typedef struct BitReader {
    const uint8_t *data;
    size_t size;
    size_t bit;
} BitReader;

static uint32_t read_bits(BitReader *reader, unsigned count)
{
    uint32_t value = 0;
    if (count > 32 || reader->bit + count > reader->size * 8)
        return UINT32_MAX;
    for (unsigned i = 0; i < count; i++) {
        size_t position = reader->bit++;
        value = (value << 1) | ((reader->data[position / 8] >> (7 - position % 8)) & 1u);
    }
    return value;
}

static bool read_within(BitReader *reader, unsigned count, uint32_t *value)
{
    uint32_t result = read_bits(reader, count);
    if (result == UINT32_MAX)
        return false;
    *value = result;
    return true;
}

static bool config_channels(uint32_t config, uint8_t *channels)
{
    if (config >= sizeof(channel_counts) || !channel_counts[config])
        return false;
    *channels = channel_counts[config];
    return true;
}

static bool config_has_lfe(uint32_t config)
{
    return config == 2 || config == 3 || (config >= 7 && config <= 10);
}

static bool config_bitrate(uint32_t config, uint32_t index, uint32_t *bitrate)
{
    if (config >= 14 || !bitrate_tables[config].values || index >= bitrate_tables[config].count)
        return false;
    *bitrate = bitrate_tables[config].values[index];
    return true;
}

bool av3a_parse_header(const uint8_t *data, size_t size, Av3aHeader *header)
{
    if (!data || !header || size < AV3A_HEADER_BYTES)
        return false;

    BitReader reader = { .data = data, .size = size };
    Av3aHeader parsed = { .channel_config = AV3A_CHANNEL_CONFIG_INVALID };
    uint32_t value, crc_high, crc_low;
    uint32_t header_budget;
    uint64_t total_bits, payload_bits;

    if (!read_within(&reader, 12, &value) || value != 0x0fff)
        return false;
    if (!read_within(&reader, 4, &value) || value != 2)
        return false;
    if (!read_within(&reader, 1, &value) || value != 0)
        return false;
    if (!read_within(&reader, 3, &value) || value > 1)
        return false;
    if (!read_within(&reader, 3, &value) || value > AV3A_PROFILE_HOA)
        return false;
    parsed.profile = (uint8_t)value;
    if (!read_within(&reader, 4, &value) || value >= sizeof(sample_rates) / sizeof(sample_rates[0]))
        return false;
    parsed.sample_rate = sample_rates[value];
    if (!read_within(&reader, 8, &crc_high))
        return false;

    if (parsed.profile == AV3A_PROFILE_CHANNEL) {
        uint32_t config, resolution, bitrate_index;
        if (!read_within(&reader, 7, &config) || config >= 11 ||
            config == 4 || config == 5 ||
            !config_channels(config, &parsed.channels))
            return false;
        parsed.channel_config = config;
        parsed.bed_channels = parsed.channels;
        parsed.has_lfe = config_has_lfe(config);
        if (parsed.channels > AV3A_MAX_CHANNELS)
            return false;
        if (!read_within(&reader, 2, &resolution) || resolution > 2)
            return false;
        if (!read_within(&reader, 4, &bitrate_index) ||
            !config_bitrate(config, bitrate_index, &parsed.bitrate))
            return false;
        parsed.bed_bitrate = parsed.bitrate;
        header_budget = 56;
    } else if (parsed.profile == AV3A_PROFILE_MIXED) {
        uint32_t bed_type;
        if (!read_within(&reader, 2, &bed_type) || bed_type > AV3A_BED_CHANNEL)
            return false;
        parsed.sound_bed_type = bed_type;
        if (bed_type == AV3A_BED_OBJECTS_ONLY) {
            uint32_t encoded_objects, bitrate_index;
            if (!read_within(&reader, 7, &encoded_objects) || encoded_objects >= AV3A_MAX_CHANNELS)
                return false;
            parsed.objects = encoded_objects + 1;
            if (!read_within(&reader, 4, &bitrate_index) ||
                !config_bitrate(AV3A_CHANNEL_CONFIG_MONO, bitrate_index, &parsed.object_bitrate))
                return false;
            parsed.channels = parsed.objects;
            parsed.bitrate = parsed.object_bitrate * parsed.objects;
            header_budget = 64;
        } else {
            uint32_t config, bed_index, encoded_objects, object_index;
            if (!read_within(&reader, 7, &config) || config == 0 || config >= 11 ||
                config == 4 || config == 5 ||
                !config_channels(config, &parsed.bed_channels))
                return false;
            parsed.channel_config = config;
            if (!read_within(&reader, 4, &bed_index) ||
                !config_bitrate(config, bed_index, &parsed.bed_bitrate))
                return false;
            if (!read_within(&reader, 7, &encoded_objects) || encoded_objects >= AV3A_MAX_CHANNELS)
                return false;
            parsed.objects = encoded_objects + 1;
            if (!read_within(&reader, 4, &object_index) ||
                !config_bitrate(AV3A_CHANNEL_CONFIG_MONO, object_index, &parsed.object_bitrate))
                return false;
            if (parsed.bed_channels + parsed.objects > AV3A_MAX_CHANNELS)
                return false;
            parsed.channels = parsed.bed_channels + parsed.objects;
            parsed.bitrate = parsed.bed_bitrate + parsed.object_bitrate * parsed.objects;
            parsed.has_lfe = config_has_lfe(config);
            header_budget = 72;
        }
        uint32_t resolution;
        if (!read_within(&reader, 2, &resolution) || resolution > 2)
            return false;
    } else {
        uint32_t encoded_order, config, resolution, bitrate_index;
        if (!read_within(&reader, 4, &encoded_order) || encoded_order > 2)
            return false;
        parsed.hoa_order = encoded_order + 1;
        config = AV3A_CHANNEL_CONFIG_HOA1 + encoded_order;
        parsed.channel_config = config;
        config_channels(config, &parsed.bed_channels);
        parsed.channels = parsed.bed_channels;
        if (!read_within(&reader, 2, &resolution) || resolution > 2)
            return false;
        if (!read_within(&reader, 4, &bitrate_index) ||
            !config_bitrate(config, bitrate_index, &parsed.bitrate))
            return false;
        header_budget = 56;
    }

    if (!read_within(&reader, 8, &crc_low) || reader.bit > AV3A_HEADER_BYTES * 8)
        return false;
    if (!parsed.channels || parsed.channels > AV3A_MAX_CHANNELS || !parsed.sample_rate)
        return false;
    parsed.crc = (uint16_t)((crc_high << 8) | crc_low);
    parsed.header_len = (uint32_t)((reader.bit + 7) / 8);
    total_bits = ((uint64_t)parsed.bitrate * AV3A_FRAME_SAMPLES) / parsed.sample_rate;
    if (total_bits <= header_budget)
        return false;
    payload_bits = total_bits - header_budget;
    parsed.payload_len = (uint32_t)((payload_bits + 7) / 8);
    if (parsed.payload_len > AV3A_MAX_PAYLOAD_BYTES)
        return false;
    parsed.frame_len = parsed.header_len + parsed.payload_len;
    if (parsed.frame_len < parsed.header_len || parsed.frame_len > AV3A_MAX_FRAME_BYTES)
        return false;
    *header = parsed;
    return true;
}

void av3a_make_chmap(struct mp_chmap *map, uint32_t channels,
                     uint32_t bed_channels, uint32_t channel_config,
                     uint32_t profile)
{
    static const uint8_t mono[] = { MP_SPEAKER_ID_FC };
    static const uint8_t stereo[] = { MP_SPEAKER_ID_FL, MP_SPEAKER_ID_FR };
    static const uint8_t config_4_0[] = {
        MP_SPEAKER_ID_FL, MP_SPEAKER_ID_FR, MP_SPEAKER_ID_FC, MP_SPEAKER_ID_BC,
    };
    static const uint8_t config_5_1[] = {
        MP_SPEAKER_ID_FL, MP_SPEAKER_ID_FR, MP_SPEAKER_ID_FC,
        MP_SPEAKER_ID_LFE, MP_SPEAKER_ID_BL, MP_SPEAKER_ID_BR,
    };
    static const uint8_t config_7_1[] = {
        MP_SPEAKER_ID_FL, MP_SPEAKER_ID_FR, MP_SPEAKER_ID_FC,
        MP_SPEAKER_ID_LFE, MP_SPEAKER_ID_BL, MP_SPEAKER_ID_BR,
        MP_SPEAKER_ID_SL, MP_SPEAKER_ID_SR,
    };
    static const uint8_t config_5_1_2[] = {
        MP_SPEAKER_ID_FL, MP_SPEAKER_ID_FR, MP_SPEAKER_ID_FC,
        MP_SPEAKER_ID_LFE, MP_SPEAKER_ID_BL, MP_SPEAKER_ID_BR,
        MP_SPEAKER_ID_TSL, MP_SPEAKER_ID_TSR,
    };
    static const uint8_t config_5_1_4[] = {
        MP_SPEAKER_ID_FL, MP_SPEAKER_ID_FR, MP_SPEAKER_ID_FC,
        MP_SPEAKER_ID_LFE, MP_SPEAKER_ID_BL, MP_SPEAKER_ID_BR,
        MP_SPEAKER_ID_TFL, MP_SPEAKER_ID_TFR, MP_SPEAKER_ID_TBL, MP_SPEAKER_ID_TBR,
    };
    static const uint8_t config_7_1_2[] = {
        MP_SPEAKER_ID_FL, MP_SPEAKER_ID_FR, MP_SPEAKER_ID_FC,
        MP_SPEAKER_ID_LFE, MP_SPEAKER_ID_BL, MP_SPEAKER_ID_BR,
        MP_SPEAKER_ID_SL, MP_SPEAKER_ID_SR, MP_SPEAKER_ID_TSL, MP_SPEAKER_ID_TSR,
    };
    static const uint8_t config_7_1_4[] = {
        MP_SPEAKER_ID_FL, MP_SPEAKER_ID_FR, MP_SPEAKER_ID_FC,
        MP_SPEAKER_ID_LFE, MP_SPEAKER_ID_BL, MP_SPEAKER_ID_BR,
        MP_SPEAKER_ID_SL, MP_SPEAKER_ID_SR,
        MP_SPEAKER_ID_TFL, MP_SPEAKER_ID_TFR, MP_SPEAKER_ID_TBL, MP_SPEAKER_ID_TBR,
    };

    const uint8_t *layout = NULL;
    size_t layout_count = 0;
    switch (channel_config) {
    case AV3A_CHANNEL_CONFIG_MONO: layout = mono; layout_count = sizeof(mono); break;
    case AV3A_CHANNEL_CONFIG_STEREO: layout = stereo; layout_count = sizeof(stereo); break;
    case AV3A_CHANNEL_CONFIG_4_0: layout = config_4_0; layout_count = sizeof(config_4_0); break;
    case AV3A_CHANNEL_CONFIG_5_1: layout = config_5_1; layout_count = sizeof(config_5_1); break;
    case AV3A_CHANNEL_CONFIG_7_1: layout = config_7_1; layout_count = sizeof(config_7_1); break;
    case AV3A_CHANNEL_CONFIG_5_1_2: layout = config_5_1_2; layout_count = sizeof(config_5_1_2); break;
    case AV3A_CHANNEL_CONFIG_5_1_4: layout = config_5_1_4; layout_count = sizeof(config_5_1_4); break;
    case AV3A_CHANNEL_CONFIG_7_1_2: layout = config_7_1_2; layout_count = sizeof(config_7_1_2); break;
    case AV3A_CHANNEL_CONFIG_7_1_4: layout = config_7_1_4; layout_count = sizeof(config_7_1_4); break;
    default: break;
    }

    memset(map, 0, sizeof(*map));
    map->num = (uint8_t)MPMIN(channels, MP_NUM_CHANNELS);
    for (int i = 0; i < map->num; i++)
        map->speaker[i] = MP_SPEAKER_ID_NA;

    if (!layout || profile == AV3A_PROFILE_HOA)
        return;

    size_t named = layout_count;
    if (profile == AV3A_PROFILE_MIXED)
        named = MPMIN(named, bed_channels);
    named = MPMIN(named, map->num);
    memcpy(map->speaker, layout, named);
}
