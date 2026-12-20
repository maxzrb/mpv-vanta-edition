#ifndef MP_AV2_OBU_H
#define MP_AV2_OBU_H

#include <stdint.h>

#define AV2_MAX_PACKET (256u << 20)

// AV2 的长度字段包含 OBU 头，最多八字节 LEB128。
static inline int av2_obu_size(const uint8_t *data, int len, int *type)
{
    uint64_t size = 0;
    for (int i = 0; i < 8 && i + 1 < len; i++) {
        size |= (uint64_t)(data[i] & 127) << (7 * i);
        if (!(data[i] & 128)) {
            uint8_t header = data[i + 1];
            if (size < 1u + (header >> 7) || size > AV2_MAX_PACKET - 8)
                return -1;
            *type = (header >> 2) & 31;
            return size + i + 1;
        }
    }
    return -1;
}

#endif
