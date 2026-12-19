#ifndef MPV_AV3A_RUNTIME_H
#define MPV_AV3A_RUNTIME_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define AV3A_RUNTIME_ABI_VERSION 0x00010000u

#define AV3A_RENDER_NATIVE   0u
#define AV3A_RENDER_BINAURAL 1u
#define AV3A_RENDER_SPEAKERS 2u

typedef struct Av3aRuntime Av3aRuntime;

typedef struct Av3aRuntimeLayout {
    uint32_t channels;
    uint32_t bed_channels;
    uint32_t sample_rate;
    uint32_t bitrate;
    uint32_t profile;
    uint32_t channel_config;
    uint32_t objects;
    uint32_t has_lfe;
} Av3aRuntimeLayout;

uint32_t av3a_runtime_abi_version(void);
Av3aRuntime *av3a_runtime_create(void);
void av3a_runtime_destroy(Av3aRuntime *runtime);
int32_t av3a_runtime_set_policy(Av3aRuntime *runtime, int32_t content_id, uint32_t render_mode);
int32_t av3a_runtime_feed(Av3aRuntime *runtime, const uint8_t *data, size_t length,
                          char *error_buffer, size_t error_buffer_size);
int32_t av3a_runtime_pop(Av3aRuntime *runtime, float *output, size_t capacity_samples,
                         uint32_t *out_channels, uint32_t *out_samples_per_channel,
                         char *error_buffer, size_t error_buffer_size);
int32_t av3a_runtime_get_layout(Av3aRuntime *runtime, Av3aRuntimeLayout *output);
int32_t av3a_runtime_reset(Av3aRuntime *runtime, char *error_buffer, size_t error_buffer_size);
int32_t av3a_runtime_flush(Av3aRuntime *runtime, char *error_buffer, size_t error_buffer_size);
int32_t av3a_runtime_content_info(Av3aRuntime *runtime, char *buffer, size_t buffer_size);

#ifdef __cplusplus
}
#endif

#endif
