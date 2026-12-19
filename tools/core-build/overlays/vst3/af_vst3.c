#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif

#include <windows.h>

#include <ctype.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

#include "audio/aframe.h"
#include "audio/chmap.h"
#include "audio/format.h"
#include "common/common.h"
#include "common/msg.h"
#include "filters/f_autoconvert.h"
#include "filters/filter_internal.h"
#include "filters/user_filters.h"
#include "options/m_option.h"

#include "vst3_host.h"

#ifndef LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR
#define LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR 0x00000100
#endif
#ifndef LOAD_LIBRARY_SEARCH_SYSTEM32
#define LOAD_LIBRARY_SEARCH_SYSTEM32 0x00000800
#endif

#define VST3_HOST_RELATIVE_PATH L"runtimes\\vst3\\vst3_host.dll"

struct f_opts {
    char *file;
    char *uid;
    char *state;
    int block_size;
    bool bypass;
};

typedef uint32_t (*fn_abi_version)(void);
typedef vst3_host *(*fn_create)(const vst3_host_desc *, char *, size_t);
typedef void (*fn_destroy)(vst3_host *);
typedef int (*fn_reset)(vst3_host *, char *, size_t);
typedef int (*fn_process)(vst3_host *, const float *const *, float *const *,
                          uint32_t, char *, size_t);
typedef int (*fn_set_bypass)(vst3_host *, int);
typedef int (*fn_get_status)(vst3_host *, vst3_host_status *);
typedef int (*fn_param_set)(vst3_host *, uint32_t, double);
typedef int (*fn_param_set_plain)(vst3_host *, uint32_t, double);
typedef int (*fn_state_path)(vst3_host *, const char *, char *, size_t);
typedef int (*fn_has_editor)(vst3_host *);
typedef int (*fn_open_editor)(vst3_host *, const char *, uint64_t, char *,
                              size_t);
typedef int (*fn_close_editor)(vst3_host *, char *, size_t);
typedef int (*fn_editor_is_open)(vst3_host *);

struct priv {
    struct f_opts *opts;
    struct mp_pin *in_pin;
    HMODULE host_module;

    fn_abi_version abi_version;
    fn_create create;
    fn_destroy destroy;
    fn_reset reset;
    fn_process process;
    fn_set_bypass set_bypass;
    fn_get_status get_status;
    fn_param_set param_set;
    fn_param_set_plain param_set_plain;
    fn_state_path save_state;
    fn_state_path load_state;
    fn_state_path write_status_json;
    fn_has_editor has_editor;
    fn_open_editor open_editor;
    fn_close_editor close_editor;
    fn_editor_is_open editor_is_open;

    CRITICAL_SECTION lock;
    bool lock_initialized;
    vst3_host *host;
    bool host_attempted;
    bool faulted;
    bool bypassed;
    char fault_stage[64];
    char fault_msg[512];

    int rate;
    int channels;
    uint64_t speakers;
};

static bool is_absolute_utf8_path(const char *path)
{
    if (!path || !*path)
        return false;
    const unsigned char c0 = (unsigned char)path[0];
    if (isalpha(c0) && path[1] == ':' &&
        (path[2] == '\\' || path[2] == '/'))
        return true;
    if ((path[0] == '\\' && path[1] == '\\') ||
        (path[0] == '/' && path[1] == '/'))
        return true;
    return false;
}

static void set_fault(struct priv *p, const char *stage, const char *message)
{
    p->faulted = true;
    snprintf(p->fault_stage, sizeof(p->fault_stage), "%s",
             stage ? stage : "");
    snprintf(p->fault_msg, sizeof(p->fault_msg), "%s",
             message ? message : "");
}

static void clear_fault(struct priv *p)
{
    p->faulted = false;
    p->fault_stage[0] = '\0';
    p->fault_msg[0] = '\0';
}

static uint64_t mp_chmap_to_vst3(const struct mp_chmap *map)
{
    if (!map || !map->num)
        return 0;
    if (map->num == 1)
        return UINT64_C(1) << 19;

    uint64_t arrangement = 0;
    for (int i = 0; i < map->num; i++) {
        uint64_t bit = 0;
        switch (map->speaker[i]) {
        case MP_SPEAKER_ID_FL:
        case MP_SPEAKER_ID_DL: bit = UINT64_C(1) << 0; break;
        case MP_SPEAKER_ID_FR:
        case MP_SPEAKER_ID_DR: bit = UINT64_C(1) << 1; break;
        case MP_SPEAKER_ID_FC: bit = UINT64_C(1) << 2; break;
        case MP_SPEAKER_ID_LFE: bit = UINT64_C(1) << 3; break;
        case MP_SPEAKER_ID_BL: bit = UINT64_C(1) << 4; break;
        case MP_SPEAKER_ID_BR: bit = UINT64_C(1) << 5; break;
        case MP_SPEAKER_ID_FLC: bit = UINT64_C(1) << 6; break;
        case MP_SPEAKER_ID_FRC: bit = UINT64_C(1) << 7; break;
        case MP_SPEAKER_ID_BC: bit = UINT64_C(1) << 8; break;
        case MP_SPEAKER_ID_SL:
        case MP_SPEAKER_ID_SDL: bit = UINT64_C(1) << 9; break;
        case MP_SPEAKER_ID_SR:
        case MP_SPEAKER_ID_SDR: bit = UINT64_C(1) << 10; break;
        case MP_SPEAKER_ID_TC: bit = UINT64_C(1) << 11; break;
        case MP_SPEAKER_ID_TFL: bit = UINT64_C(1) << 12; break;
        case MP_SPEAKER_ID_TFC: bit = UINT64_C(1) << 13; break;
        case MP_SPEAKER_ID_TFR: bit = UINT64_C(1) << 14; break;
        case MP_SPEAKER_ID_TBL: bit = UINT64_C(1) << 15; break;
        case MP_SPEAKER_ID_TBC: bit = UINT64_C(1) << 16; break;
        case MP_SPEAKER_ID_TBR: bit = UINT64_C(1) << 17; break;
        case MP_SPEAKER_ID_LFE2: bit = UINT64_C(1) << 18; break;
        case MP_SPEAKER_ID_TSL: bit = UINT64_C(1) << 24; break;
        case MP_SPEAKER_ID_TSR: bit = UINT64_C(1) << 25; break;
        case MP_SPEAKER_ID_BFL: bit = UINT64_C(1) << 28; break;
        case MP_SPEAKER_ID_BFC: bit = UINT64_C(1) << 29; break;
        case MP_SPEAKER_ID_BFR: bit = UINT64_C(1) << 30; break;
        case MP_SPEAKER_ID_WL: bit = UINT64_C(1) << 59; break;
        case MP_SPEAKER_ID_WR: bit = UINT64_C(1) << 60; break;
        default: return 0;
        }
        if (arrangement & bit)
            return 0;
        arrangement |= bit;
    }

    const uint64_t side = (UINT64_C(1) << 9) | (UINT64_C(1) << 10);
    const uint64_t surround = (UINT64_C(1) << 4) | (UINT64_C(1) << 5);
    if (map->num <= 6 && (arrangement & side) && !(arrangement & surround)) {
        arrangement &= ~side;
        arrangement |= surround;
    }
    return arrangement;
}

static HMODULE load_fixed_host_dll(char *err, size_t err_size)
{
    wchar_t *path = talloc_array(NULL, wchar_t, 32768);
    if (!path) {
        snprintf(err, err_size, "内存不足");
        return NULL;
    }
    const DWORD length = GetModuleFileNameW(NULL, path, 32768);
    if (!length || length >= 32768) {
        snprintf(err, err_size, "无法取得播放器可执行文件路径");
        talloc_free(path);
        return NULL;
    }
    wchar_t *slash = wcsrchr(path, L'\\');
    wchar_t *slash2 = wcsrchr(path, L'/');
    if (slash2 && (!slash || slash2 > slash))
        slash = slash2;
    if (!slash) {
        snprintf(err, err_size, "播放器可执行文件路径无效");
        talloc_free(path);
        return NULL;
    }
    slash[1] = L'\0';
    const size_t base_len = wcslen(path);
    const size_t rel_len = wcslen(VST3_HOST_RELATIVE_PATH);
    if (base_len + rel_len + 1 >= 32768) {
        snprintf(err, err_size, "宿主 DLL 路径过长");
        talloc_free(path);
        return NULL;
    }
    wmemcpy(path + base_len, VST3_HOST_RELATIVE_PATH, rel_len + 1);

    HMODULE module = LoadLibraryExW(
        path, NULL,
        LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (!module) {
        snprintf(err, err_size,
                 "无法加载固定宿主 runtimes\\vst3\\vst3_host.dll "
                 "(Windows error %lu)",
                 (unsigned long)GetLastError());
    }
    talloc_free(path);
    return module;
}

static bool load_host_symbols(struct priv *p, char *err, size_t err_size)
{
#define LOAD_SYMBOL(field, type, name)                                      \
    do {                                                                    \
        p->field = (type)(void *)GetProcAddress(p->host_module, name);      \
        if (!p->field) {                                                    \
            snprintf(err, err_size, "vst3_host.dll 缺少导出 %s", name);     \
            return false;                                                   \
        }                                                                   \
    } while (0)

    LOAD_SYMBOL(abi_version, fn_abi_version, "vst3_host_abi_version");
    LOAD_SYMBOL(create, fn_create, "vst3_host_create");
    LOAD_SYMBOL(destroy, fn_destroy, "vst3_host_destroy");
    LOAD_SYMBOL(reset, fn_reset, "vst3_host_reset");
    LOAD_SYMBOL(process, fn_process, "vst3_host_process");
    LOAD_SYMBOL(set_bypass, fn_set_bypass, "vst3_host_set_bypass");
    LOAD_SYMBOL(get_status, fn_get_status, "vst3_host_get_status");
    LOAD_SYMBOL(param_set, fn_param_set, "vst3_host_param_set");
    LOAD_SYMBOL(param_set_plain, fn_param_set_plain,
                "vst3_host_param_set_plain");
    LOAD_SYMBOL(save_state, fn_state_path, "vst3_host_save_state");
    LOAD_SYMBOL(load_state, fn_state_path, "vst3_host_load_state");
    LOAD_SYMBOL(write_status_json, fn_state_path,
                "vst3_host_write_status_json");
    // 编辑器导出是增量能力；旧版宿主 DLL 仍可继续提供音频处理。
    p->has_editor = (fn_has_editor)(void *)GetProcAddress(
        p->host_module, "vst3_host_has_editor");
    p->open_editor = (fn_open_editor)(void *)GetProcAddress(
        p->host_module, "vst3_host_open_editor");
    p->close_editor = (fn_close_editor)(void *)GetProcAddress(
        p->host_module, "vst3_host_close_editor");
    p->editor_is_open = (fn_editor_is_open)(void *)GetProcAddress(
        p->host_module, "vst3_host_editor_is_open");
#undef LOAD_SYMBOL

    if (p->abi_version() != VST3_HOST_ABI_VERSION) {
        snprintf(err, err_size, "vst3_host.dll ABI 版本不匹配");
        return false;
    }
    return true;
}

static void destroy_host_locked(struct priv *p)
{
    if (p->host && p->destroy)
        p->destroy(p->host);
    p->host = NULL;
    p->rate = 0;
    p->channels = 0;
    p->speakers = 0;
}

static bool ensure_host_locked(struct mp_filter *f, struct mp_aframe *fr)
{
    struct priv *p = f->priv;
    if (mp_aframe_get_format(fr) != AF_FORMAT_FLOATP) {
        set_fault(p, "format", "VST3 滤镜只接受平面 float 音频");
        return false;
    }
    const int rate = mp_aframe_get_rate(fr);
    const int channels = mp_aframe_get_channels(fr);
    if (rate < 1000 || rate > 768000 || channels <= 0 ||
        channels > MP_NUM_CHANNELS) {
        set_fault(p, "format", "VST3 音频格式或声道数不受支持");
        return false;
    }
    struct mp_chmap chmap;
    uint64_t speakers = 0;
    if (mp_aframe_get_chmap(fr, &chmap))
        speakers = mp_chmap_to_vst3(&chmap);

    if (p->host &&
        (rate != p->rate || channels != p->channels ||
         speakers != p->speakers)) {
        destroy_host_locked(p);
        p->host_attempted = false;
        clear_fault(p);
    }
    if (p->host)
        return true;
    if (p->host_attempted)
        return false;
    p->host_attempted = true;

    struct vst3_host_desc desc = {
        .struct_size = sizeof(desc),
        .sample_rate = (uint32_t)rate,
        .max_block_size = (uint32_t)p->opts->block_size,
        .channels = (uint32_t)channels,
        .speaker_arrangement = speakers,
        .module_path = p->opts->file,
        .class_uid = p->opts->uid,
        .state_path = p->opts->state,
    };
    char err[512] = {0};
    p->host = p->create(&desc, err, sizeof(err));
    if (!p->host) {
        set_fault(p, "init", err[0] ? err : "VST3 宿主初始化失败");
        MP_ERR(f, "vst3: 加载插件失败：%s\n",
               p->fault_msg[0] ? p->fault_msg : "未知错误");
        return false;
    }
    p->rate = rate;
    p->channels = channels;
    p->speakers = speakers;
    clear_fault(p);
    p->set_bypass(p->host, p->bypassed ? 1 : 0);

    vst3_host_status status = {.struct_size = sizeof(status)};
    if (p->get_status(p->host, &status)) {
        MP_INFO(f,
                "vst3: 已加载 %s (%s), %d Hz, %d 声道, 布局 %s\n",
                status.plugin_name, status.plugin_vendor, status.sample_rate,
                status.channels,
                status.arrangement[0] ? status.arrangement : "unknown");
    }
    return true;
}

static void af_vst3_process(struct mp_filter *f)
{
    struct priv *p = f->priv;
    if (!mp_pin_can_transfer_data(f->ppins[1], p->in_pin))
        return;

    struct mp_frame frame = mp_pin_out_read(p->in_pin);
    // MP_FRAME_NONE 表示当前暂无帧，等待上游再次调度，不能按非法帧报错。
    if (!frame.type)
        return;
    if (frame.type == MP_FRAME_EOF) {
        mp_pin_in_write(f->ppins[1], frame);
        return;
    }
    if (frame.type != MP_FRAME_AUDIO) {
        MP_ERR(f, "vst3: 收到非音频帧\n");
        mp_frame_unref(&frame);
        mp_filter_internal_mark_failed(f);
        return;
    }

    struct mp_aframe *fr = frame.data;
    if (mp_aframe_get_format(fr) != AF_FORMAT_FLOATP) {
        MP_ERR(f, "vst3: 输入不是平面 float\n");
        mp_frame_unref(&frame);
        mp_filter_internal_mark_failed(f);
        return;
    }

    const int frames = mp_aframe_get_size(fr);
    const int channels = mp_aframe_get_channels(fr);
    EnterCriticalSection(&p->lock);
    if (ensure_host_locked(f, fr) && p->host && !p->faulted && frames > 0) {
        if (mp_aframe_get_planes(fr) != channels) {
            set_fault(p, "format", "VST3 平面数与声道数不一致");
        } else {
            uint8_t **planes = mp_aframe_get_data_rw(fr);
            if (!planes) {
                set_fault(p, "buffer", "无法取得 VST3 音频平面");
            } else {
                const float *inputs[MP_NUM_CHANNELS] = {0};
                float *outputs[MP_NUM_CHANNELS] = {0};
                for (int n = 0; n < channels; n++) {
                    outputs[n] = (float *)planes[n];
                    inputs[n] = outputs[n];
                }
                char err[512] = {0};
                if (!p->process(p->host, inputs, outputs, (uint32_t)frames,
                                err, sizeof(err))) {
                    set_fault(p, "process",
                              err[0] ? err : "VST3 音频处理失败");
                    MP_ERR(f, "vst3: 处理失败，已直通：%s\n", p->fault_msg);
                }
            }
        }
    }
    LeaveCriticalSection(&p->lock);
    mp_pin_in_write(f->ppins[1], frame);
}

static bool parse_bool_toggle(const char *arg, bool current, bool *out)
{
    if (!arg || !*arg || !strcmp(arg, "toggle")) {
        *out = !current;
        return true;
    }
    if (!strcmp(arg, "yes") || !strcmp(arg, "on") || !strcmp(arg, "true") ||
        !strcmp(arg, "1")) {
        *out = true;
        return true;
    }
    if (!strcmp(arg, "no") || !strcmp(arg, "off") || !strcmp(arg, "false") ||
        !strcmp(arg, "0")) {
        *out = false;
        return true;
    }
    return false;
}

static bool parse_param_arg(const char *arg, uint32_t *id, double *value)
{
    if (!arg || !*arg)
        return false;
    char *end = NULL;
    unsigned long parsed_id = strtoul(arg, &end, 10);
    if (end == arg || !end || *end != '=' || parsed_id > UINT32_MAX)
        return false;
    const char *value_start = end + 1;
    char *value_end = NULL;
    const double parsed_value = strtod(value_start, &value_end);
    if (value_end == value_start || !value_end || *value_end != '\0' ||
        !isfinite(parsed_value))
        return false;
    *id = (uint32_t)parsed_id;
    *value = parsed_value;
    return true;
}

static bool af_vst3_command(struct mp_filter *f, struct mp_filter_command *cmd)
{
    struct priv *p = f->priv;
    if (cmd->type != MP_FILTER_COMMAND_TEXT)
        return false;
    const char *name = cmd->cmd ? cmd->cmd : "";
    const char *arg = cmd->arg ? cmd->arg : "";

    if (!strcmp(name, "set-bypass")) {
        EnterCriticalSection(&p->lock);
        const bool current = p->bypassed;
        bool value = false;
        if (!parse_bool_toggle(arg, current, &value)) {
            LeaveCriticalSection(&p->lock);
            return false;
        }
        p->bypassed = value;
        if (p->host && p->set_bypass)
            p->set_bypass(p->host, value ? 1 : 0);
        LeaveCriticalSection(&p->lock);
        return true;
    }

    if (!strcmp(name, "set-param") || !strcmp(name, "set-param-plain")) {
        uint32_t id = 0;
        double value = 0.0;
        if (!parse_param_arg(arg, &id, &value))
            return false;
        EnterCriticalSection(&p->lock);
        bool ok = false;
        if (p->host && !p->faulted) {
            if (!strcmp(name, "set-param")) {
                const double normalized = value < 0.0 ? 0.0
                                         : value > 1.0 ? 1.0 : value;
                ok = p->param_set(p->host, id, normalized) != 0;
            } else {
                ok = p->param_set_plain(p->host, id, value) != 0;
            }
        }
        LeaveCriticalSection(&p->lock);
        return ok;
    }

    if (!strcmp(name, "reset")) {
        EnterCriticalSection(&p->lock);
        bool ok = true;
        if (p->host) {
            char err[512] = {0};
            if (!p->reset(p->host, err, sizeof(err))) {
                set_fault(p, "reset", err[0] ? err : "VST3 重置失败");
                ok = false;
            } else {
                clear_fault(p);
            }
        } else {
            p->host_attempted = false;
            clear_fault(p);
        }
        LeaveCriticalSection(&p->lock);
        return ok;
    }

    if (!strcmp(name, "save-state") || !strcmp(name, "load-state")) {
        const char *path = arg[0] ? arg : p->opts->state;
        if (!path || !*path)
            return false;
        EnterCriticalSection(&p->lock);
        bool ok = false;
        if (p->host) {
            char err[512] = {0};
            if (!strcmp(name, "save-state"))
                ok = p->save_state(p->host, path, err, sizeof(err)) != 0;
            else
                ok = p->load_state(p->host, path, err, sizeof(err)) != 0;
            if (!ok)
                MP_ERR(f, "vst3: %s 失败：%s\n", name, err);
        }
        LeaveCriticalSection(&p->lock);
        return ok;
    }

    if (!strcmp(name, "write-status")) {
        if (!arg[0])
            return false;
        EnterCriticalSection(&p->lock);
        bool ok = false;
        if (p->host) {
            char err[512] = {0};
            ok = p->write_status_json(p->host, arg, err, sizeof(err)) != 0;
            if (!ok)
                MP_ERR(f, "vst3: write-status 失败：%s\n", err);
        }
        LeaveCriticalSection(&p->lock);
        return ok;
    }

    if (!strcmp(name, "open-editor") || !strcmp(name, "close-editor") ||
        !strcmp(name, "toggle-editor")) {
        EnterCriticalSection(&p->lock);
        bool ok = false;
        if (!p->host || p->faulted) {
            MP_ERR(f, "vst3: 插件尚未初始化，无法操作原生界面\n");
        } else if (!p->has_editor || !p->open_editor || !p->close_editor ||
                   !p->editor_is_open) {
            MP_ERR(f, "vst3: 当前宿主 DLL 不支持原生界面\n");
        } else if (!p->has_editor(p->host)) {
            MP_ERR(f, "vst3: 该插件未提供原生图形界面\n");
        } else if (!strcmp(name, "close-editor")) {
            char err[512] = {0};
            ok = p->close_editor(p->host, err, sizeof(err)) != 0;
            if (!ok)
                MP_ERR(f, "vst3: 关闭原生界面失败：%s\n", err);
        } else {
            const bool close_existing =
                !strcmp(name, "toggle-editor") &&
                p->editor_is_open(p->host) != 0;
            char err[512] = {0};
            if (close_existing) {
                ok = p->close_editor(p->host, err, sizeof(err)) != 0;
                if (!ok)
                    MP_ERR(f, "vst3: 关闭原生界面失败：%s\n", err);
            } else {
                const char *title = arg[0] ? arg : NULL;
                ok = p->open_editor(p->host, title, 0, err, sizeof(err)) != 0;
                if (!ok)
                    MP_ERR(f, "vst3: 打开原生界面失败：%s\n", err);
            }
        }
        LeaveCriticalSection(&p->lock);
        return ok;
    }

    return false;
}

static void af_vst3_reset(struct mp_filter *f)
{
    struct priv *p = f->priv;
    if (!p->lock_initialized)
        return;
    EnterCriticalSection(&p->lock);
    if (p->host) {
        char err[512] = {0};
        if (!p->reset(p->host, err, sizeof(err))) {
            set_fault(p, "reset", err[0] ? err : "VST3 重置失败");
            MP_ERR(f, "vst3: 重置失败：%s\n", p->fault_msg);
        } else {
            clear_fault(p);
        }
    } else {
        p->host_attempted = false;
        clear_fault(p);
    }
    LeaveCriticalSection(&p->lock);
}

static void af_vst3_destroy(struct mp_filter *f)
{
    struct priv *p = f->priv;
    if (p->lock_initialized) {
        EnterCriticalSection(&p->lock);
        destroy_host_locked(p);
        LeaveCriticalSection(&p->lock);
        DeleteCriticalSection(&p->lock);
        p->lock_initialized = false;
    } else if (p->host && p->destroy) {
        p->destroy(p->host);
        p->host = NULL;
    }
    if (p->host_module) {
        FreeLibrary(p->host_module);
        p->host_module = NULL;
    }
}

static const struct mp_filter_info af_vst3_filter = {
    .name = "vst3",
    .priv_size = sizeof(struct priv),
    .process = af_vst3_process,
    .command = af_vst3_command,
    .reset = af_vst3_reset,
    .destroy = af_vst3_destroy,
};

static struct mp_filter *af_vst3_create(struct mp_filter *parent,
                                        void *options)
{
    struct mp_filter *f = mp_filter_create(parent, &af_vst3_filter);
    if (!f) {
        talloc_free(options);
        return NULL;
    }

    struct priv *p = f->priv;
    p->opts = talloc_steal(p, options);
    if (!p->opts) {
        MP_ERR(f, "vst3: 选项解析结果为空\n");
        talloc_free(f);
        return NULL;
    }
    p->bypassed = p->opts->bypass;
    InitializeCriticalSection(&p->lock);
    p->lock_initialized = true;

    if (!p->opts->file || !*p->opts->file) {
        MP_ERR(f, "vst3: 缺少必填选项 file\n");
        talloc_free(f);
        return NULL;
    }
    if (!is_absolute_utf8_path(p->opts->file)) {
        MP_ERR(f, "vst3: file 必须是绝对路径\n");
        talloc_free(f);
        return NULL;
    }
    if (p->opts->state && *p->opts->state &&
        !is_absolute_utf8_path(p->opts->state)) {
        MP_ERR(f, "vst3: state 必须是绝对路径\n");
        talloc_free(f);
        return NULL;
    }
    if (p->opts->block_size <= 0 || p->opts->block_size > 65536) {
        MP_ERR(f, "vst3: block-size 超出 1..65536\n");
        talloc_free(f);
        return NULL;
    }

    char err[512] = {0};
    p->host_module = load_fixed_host_dll(err, sizeof(err));
    if (!p->host_module) {
        MP_ERR(f, "vst3: %s\n", err);
        talloc_free(f);
        return NULL;
    }
    if (!load_host_symbols(p, err, sizeof(err))) {
        MP_ERR(f, "vst3: %s\n", err);
        talloc_free(f);
        return NULL;
    }

    mp_filter_add_pin(f, MP_PIN_IN, "in");
    mp_filter_add_pin(f, MP_PIN_OUT, "out");

    struct mp_autoconvert *conv = mp_autoconvert_create(f);
    if (!conv)
        abort();
    mp_autoconvert_add_afmt(conv, AF_FORMAT_FLOATP);
    mp_pin_connect(conv->f->pins[0], f->ppins[0]);
    p->in_pin = conv->f->pins[1];

    MP_INFO(f, "vst3: 使用固定宿主 runtimes\\vst3\\vst3_host.dll\n");
    return f;
}

#define OPT_BASE_STRUCT struct f_opts

const struct mp_user_filter_entry af_vst3 = {
    .desc = {
        .description = "Load and process audio with a VST3 effect plugin",
        .name = "vst3",
        .priv_size = sizeof(struct f_opts),
        .priv_defaults = &(const struct f_opts) {
            .block_size = 1024,
            .bypass = false,
        },
        .options = (const struct m_option[]) {
            {"file", OPT_STRING(file)},
            {"uid", OPT_STRING(uid)},
            {"state", OPT_STRING(state)},
            {"block-size", OPT_INT(block_size), M_RANGE(1, 65536)},
            {"bypass", OPT_BOOL(bypass)},
            {0}
        },
    },
    .create = af_vst3_create,
};
