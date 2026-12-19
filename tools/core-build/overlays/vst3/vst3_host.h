#ifndef MPV_VST3_HOST_H
#define MPV_VST3_HOST_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define VST3_HOST_ABI_VERSION 1u

typedef struct vst3_host vst3_host;

typedef struct vst3_host_desc {
    uint32_t struct_size;
    uint32_t sample_rate;
    uint32_t max_block_size;
    uint32_t channels;
    uint64_t speaker_arrangement;
    const char *module_path;
    const char *class_uid;
    const char *state_path;
} vst3_host_desc;

typedef struct vst3_host_status {
    uint32_t struct_size;
    int32_t active;
    int32_t bypassed;
    int32_t faulted;
    int32_t sample_rate;
    int32_t channels;
    int32_t input_channels;
    int32_t output_channels;
    uint32_t latency_samples;
    uint32_t tail_samples;
    int32_t has_editor;
    int32_t state_dirty;
    double latency_ms;
    char plugin_name[160];
    char plugin_vendor[128];
    char plugin_uid[40];
    char arrangement[64];
    char fault_stage[64];
    char fault_msg[512];
    char state_path[1024];
    char last_error[256];
    int32_t editor_open;
    uint64_t editor_hwnd;
    char editor_error[256];
} vst3_host_status;

typedef struct vst3_host_param_info {
    uint32_t struct_size;
    uint32_t id;
    int32_t index;
    int32_t step_count;
    int32_t flags;
    double default_normalized;
    double min_plain;
    double max_plain;
    char title[160];
    char short_title[80];
    char units[64];
} vst3_host_param_info;

uint32_t vst3_host_abi_version(void);

vst3_host *vst3_host_create(const vst3_host_desc *desc, char *err, size_t err_size);
void vst3_host_destroy(vst3_host *host);

int vst3_host_reset(vst3_host *host, char *err, size_t err_size);
int vst3_host_process(vst3_host *host, const float *const *inputs,
                      float *const *outputs, uint32_t frames,
                      char *err, size_t err_size);

int vst3_host_set_bypass(vst3_host *host, int bypass);
int vst3_host_get_status(vst3_host *host, vst3_host_status *status);

int vst3_host_param_count(vst3_host *host);
int vst3_host_get_param_info(vst3_host *host, int index,
                             vst3_host_param_info *info);
int vst3_host_param_get(vst3_host *host, uint32_t id, double *normalized);
int vst3_host_param_set(vst3_host *host, uint32_t id, double normalized);
int vst3_host_param_get_plain(vst3_host *host, uint32_t id, double *plain);
int vst3_host_param_set_plain(vst3_host *host, uint32_t id, double plain);

int vst3_host_save_state(vst3_host *host, const char *path,
                         char *err, size_t err_size);
int vst3_host_load_state(vst3_host *host, const char *path,
                         char *err, size_t err_size);

int vst3_host_write_status_json(vst3_host *host, const char *path,
                                char *err, size_t err_size);

int vst3_host_has_editor(vst3_host *host);
int vst3_host_open_editor(vst3_host *host, const char *title,
                          uint64_t parent_hwnd, char *err, size_t err_size);
int vst3_host_close_editor(vst3_host *host, char *err, size_t err_size);
int vst3_host_editor_is_open(vst3_host *host);

#ifdef __cplusplus
}
#endif

#endif
