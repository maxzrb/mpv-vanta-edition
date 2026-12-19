/*
 * TV-led Dolby Vision 打包与 NVIDIA HDMI 信令动态桥公开 C ABI。
 *
 * 打包实现派生自 Kodi 的 DvGpuCarrier、DoviTunnel、DvMappingTables 和
 * DvRpuTransport，许可证为 GPL-2.0-or-later。信令后端使用 NVIDIA NVAPI
 * 头文件，许可证为 MIT。完整许可见覆盖层根目录 LICENSE.GPL、
 * third_party/nvapi/License.txt 和 THIRD_PARTY_NOTICES.md。
 */

#ifndef TVLED_BRIDGE_H
#define TVLED_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define TVLED_ABI_VERSION 1u

#if defined(_WIN32)
#  if defined(TVLED_BUILD_DLL)
#    define TVLED_API __declspec(dllexport)
#  else
#    define TVLED_API __declspec(dllimport)
#  endif
#  define TVLED_CALL __cdecl
#else
#  define TVLED_API
#  define TVLED_CALL
#endif

typedef int32_t tvled_status;

enum {
    TVLED_OK = 0,
    TVLED_ERR_INVALID_ARGUMENT = 1,
    TVLED_ERR_UNSUPPORTED = 2,
    TVLED_ERR_NOT_NVIDIA = 3,
    TVLED_ERR_NOT_HDMI = 4,
    TVLED_ERR_NOT_TV_LED = 5,
    TVLED_ERR_NOT_FULLSCREEN = 6,
    TVLED_ERR_MODE_MISMATCH = 7,
    TVLED_ERR_METADATA = 8,
    TVLED_ERR_COEFFICIENTS = 9,
    TVLED_ERR_GPU = 10,
    TVLED_ERR_SIGNAL = 11,
    TVLED_ERR_VERIFY = 12,
    TVLED_ERR_DEVICE_LOST = 13,
    TVLED_ERR_INTERNAL = 14,
};

typedef struct tvled_packer tvled_packer;
typedef struct tvled_display tvled_display;

/* 元数据判定结果。 */
enum {
    TVLED_METADATA_ACCEPTED = 0,
    TVLED_METADATA_UNSUPPORTED_PROFILE = 1,
    TVLED_METADATA_UNREADABLE = 2,
    TVLED_METADATA_RESIDUAL_OUTSIDE_PROFILE7 = 3,
    TVLED_METADATA_OUT_OF_RANGE = 4,
};

/* 打包器映射模式。 */
enum {
    TVLED_MAPPING_RESHAPE = 0,
    TVLED_MAPPING_COMPOSE = 1,
};

/* 打包器缩放核。 */
enum {
    TVLED_SCALE_CATMULL_ROM = 0,
    TVLED_SCALE_LINEAR = 1,
    TVLED_SCALE_NEAREST = 2,
};

/*
 * 色度采样位置，数值与 FFmpeg AVChromaLocation 及 libplacebo 的
 * pl_chroma_location 一致。仅 TOP_LEFT 在未缩放打包时启用专用垂直滤波。
 */
enum {
    TVLED_CHROMA_UNKNOWN = 0,
    TVLED_CHROMA_LEFT = 1,
    TVLED_CHROMA_CENTER = 2,
    TVLED_CHROMA_TOP_LEFT = 3,
};

/* 内容映射 v2.9 以 v4.0 发送的策略。 */
enum {
    TVLED_CMV40_OFF = 0,
    TVLED_CMV40_WITHOUT_TRIMS = 1,
    TVLED_CMV40_ALWAYS = 2,
    TVLED_CMV40_AUTO = 3,
};

/* 打包帧标志。 */
enum {
    /* GUI 或字幕可见时，把整张画布作为有效区域。 */
    TVLED_PACK_GUI_VISIBLE = 1u << 0,
    /* 禁止使用增强层，只保留基础层映射。 */
    TVLED_PACK_DISABLE_EL = 1u << 1,
    /* 强制写入 scene_refresh_flag。 */
    TVLED_PACK_FORCE_SCENE_REFRESH = 1u << 2,
};

/* 打包结果标志。 */
enum {
    TVLED_PACKED_RESHAPE = 1u << 0,
    TVLED_PACKED_RESIDUAL = 1u << 1,
    TVLED_PACKED_MMR_CHROMA = 1u << 2,
    TVLED_PACKED_EL_USED = 1u << 3,
    TVLED_PACKED_EL_MISSING = 1u << 4,
    TVLED_PACKED_SCALED = 1u << 5,
    TVLED_PACKED_CMV40 = 1u << 6,
    TVLED_PACKED_CMV40_APPENDED = 1u << 7,
};

/* 显示能力标志。 */
enum {
    TVLED_CAP_NVIDIA = 1u << 0,
    TVLED_CAP_HDMI = 1u << 1,
    TVLED_CAP_DOLBY_VISION = 1u << 2,
    TVLED_CAP_TV_LED = 1u << 3,
    TVLED_CAP_SDR_DESKTOP = 1u << 4,
    TVLED_CAP_MATCHING_ADAPTER = 1u << 5,
};

/* 信令启用标志。 */
enum {
    TVLED_SIGNAL_REQUIRE_FULLSCREEN = 1u << 0,
    TVLED_SIGNAL_ALLOW_BORDERLESS = 1u << 1,
    TVLED_SIGNAL_VERIFY = 1u << 2,
};

/* 信令状态标志。 */
enum {
    TVLED_SIGNAL_ACTIVE = 1u << 0,
    TVLED_SIGNAL_MODE7_VERIFIED = 1u << 1,
    TVLED_SIGNAL_TIMING_VERIFIED = 1u << 2,
    TVLED_SIGNAL_RGB8_VERIFIED = 1u << 3,
};

/* 全屏检查标志。 */
enum {
    TVLED_FULLSCREEN_EXCLUSIVE = 1u << 0,
    TVLED_FULLSCREEN_BORDERLESS = 1u << 1,
    TVLED_FULLSCREEN_FOREGROUND = 1u << 2,
    TVLED_FULLSCREEN_COVERS_MONITOR = 1u << 3,
    TVLED_FULLSCREEN_SWAPCHAIN_MATCHES = 1u << 4,
};

typedef struct tvled_metadata_info {
    uint32_t struct_size;
    uint32_t verdict;
    uint32_t mapping_mode;
    uint32_t flags;
    int32_t profile;
    int32_t compatibility_id;
} tvled_metadata_info;

typedef struct tvled_packer_options {
    uint32_t struct_size;
    uint32_t cmv40_policy;
    uint32_t cmv40_max_source_pq;
    uint32_t scale_mode;
    uint32_t flags;
} tvled_packer_options;

/*
 * 打包帧描述。
 *
 * decoded_texture 与 el_texture 是 ID3D11Texture2D 指针，格式必须为
 * DXGI_FORMAT_P010，可以是纹理数组。slice_index 是该数组的切片下标。
 * target_texture 是单切片、单采样的 ID3D11Texture2D，格式必须为
 * DXGI_FORMAT_B8G8R8A8_UNORM 或 DXGI_FORMAT_R8G8B8A8_UNORM。
 * 打包器把载体字节按逻辑 RGB 通道写入，由 D3D11 负责 BGRA8/RGBA8 的
 * 存储重排，两种格式的扫描输出逻辑通道一致。
 *
 * dovi_metadata 指向 FFmpeg AV_FRAME_DATA_DOVI_METADATA 侧数据中的
 * AVDOVIMetadata。它是从 RPU 解析出的结构，而不是裸 RPU 字节流。
 */
typedef struct tvled_pack_frame {
    uint32_t struct_size;
    uint32_t source_width;
    uint32_t source_height;
    uint32_t slice_index;
    int32_t chroma_location;
    int32_t profile;
    int32_t compatibility_id;
    uint32_t flags;
    double pts_seconds;
    const uint8_t *dovi_metadata;
    size_t dovi_metadata_size;
    void *decoded_texture;
    void *el_texture;
    uint32_t el_slice_index;
    uint32_t reserved;
    void *target_texture;
} tvled_pack_frame;

/*
 * 原位 GUI、字幕与 OSD 合成描述。
 *
 * frame_texture 是刚由 tvled_packer_pack 写入的载体帧，gui_texture 是
 * 同尺寸的预乘 sRGB RGBA8/BGRA8 纹理，target_texture 接收最终载体帧。
 * 三张纹理都必须为单切片、单采样，target_texture 不能与另两张相同。
 * packet_count 必须等于最近一次打包写回的 packet_count，合成时会保护
 * 对应数量的 RPU 传输位并按奇偶校验重新写入最低位。
 *
 * peak_nits 是 GUI 纯白对应的绝对亮度，推荐 200 cd/m²，范围 0..10000。
 */
typedef struct tvled_gui_frame {
    uint32_t struct_size;
    uint32_t packet_count;
    float peak_nits;
    uint32_t flags;
    uint32_t reserved;
    void *frame_texture;
    void *gui_texture;
    void *target_texture;
} tvled_gui_frame;

typedef struct tvled_pack_info {
    uint32_t struct_size;
    uint32_t flags;
    uint32_t packet_count;
    uint32_t metadata_id;
    uint32_t content_mapping;
    uint32_t master_peak_nits;
    uint32_t width;
    uint32_t height;
    uint32_t profile;
    int32_t compatibility_id;
    uint16_t active_left;
    uint16_t active_right;
    uint16_t active_top;
    uint16_t active_bottom;
} tvled_pack_info;

typedef struct tvled_display_caps {
    uint32_t struct_size;
    uint32_t flags;
    uint32_t vsvdb_version;
    uint32_t interface_supported_by_sink;
    uint32_t display_peak_pq;
    uint32_t current_width;
    uint32_t current_height;
    uint32_t refresh_num;
    uint32_t refresh_den;
    char adapter_name[128];
    char display_name[32];
    char status[256];
} tvled_display_caps;

typedef struct tvled_fullscreen_info {
    uint32_t struct_size;
    uint32_t flags;
    uint32_t swapchain_width;
    uint32_t swapchain_height;
    uint32_t swapchain_format;
    int32_t window_left;
    int32_t window_top;
    int32_t window_right;
    int32_t window_bottom;
    int32_t monitor_left;
    int32_t monitor_top;
    int32_t monitor_right;
    int32_t monitor_bottom;
} tvled_fullscreen_info;

typedef struct tvled_signal_desc {
    uint32_t struct_size;
    uint32_t width;
    uint32_t height;
    uint32_t fps_num;
    uint32_t fps_den;
    uint32_t flags;
    uint32_t reserved;
} tvled_signal_desc;

typedef struct tvled_signal_state {
    uint32_t struct_size;
    uint32_t flags;
    uint32_t width;
    uint32_t height;
    uint32_t refresh_num;
    uint32_t refresh_den;
    int32_t hdr_mode;
    int32_t color_format;
    int32_t dynamic_range;
    int32_t bpc;
    uint32_t timing_status;
} tvled_signal_state;

/* 返回当前 DLL 实现的 ABI 版本，目前固定为 TVLED_ABI_VERSION。 */
TVLED_API uint32_t TVLED_CALL tvled_abi_version(void);

/*
 * 只读判定 AVDOVIMetadata 是否能由当前打包器处理。
 * profile 为 0 时尝试从 RPU 头推断基础层 Profile；能显式传入时优先显式值。
 */
TVLED_API tvled_status TVLED_CALL tvled_metadata_classify(
    const void *dovi_metadata,
    size_t dovi_metadata_size,
    int32_t profile,
    int32_t compatibility_id,
    tvled_metadata_info *out_info);

/* 创建离屏打包器。device 与 context 是 ID3D11Device / ID3D11DeviceContext。 */
TVLED_API tvled_status TVLED_CALL tvled_packer_create(
    void *device,
    void *context,
    const tvled_packer_options *options,
    tvled_packer **out_packer);

TVLED_API void TVLED_CALL tvled_packer_destroy(tvled_packer *packer);

/* 同步录制并提交一帧的 GPU 打包，完成后目标纹理可直接呈现。 */
TVLED_API tvled_status TVLED_CALL tvled_packer_pack(
    tvled_packer *packer,
    const tvled_pack_frame *frame,
    tvled_pack_info *out_info);

/*
 * 把预乘 sRGB 的 GUI、字幕或 OSD 混合进载体帧，并输出到 target_texture。
 * 变换参数取自最近一次成功打包的 RPU 色彩元数据。失败时返回错误，
 * 调用方应回退普通渲染。
 */
TVLED_API tvled_status TVLED_CALL tvled_packer_composite_gui(
    tvled_packer *packer,
    const tvled_gui_frame *frame);

/* 只读探测当前窗口所在显示器及 D3D11 设备是否支持 TV-led 输出。 */
TVLED_API tvled_status TVLED_CALL tvled_display_probe(
    void *device,
    void *hwnd,
    tvled_display_caps *out_caps);

/* 创建 NVIDIA HDMI 信令句柄。非支持硬件会在此处返回错误，不会启用信令。 */
TVLED_API tvled_status TVLED_CALL tvled_display_create(
    void *device,
    void *context,
    void *hwnd,
    tvled_display **out_display);

TVLED_API void TVLED_CALL tvled_display_destroy(tvled_display *display);

/* 检查独占全屏或无遮挡的覆盖监视器全屏，以及 8 位交换链格式。 */
TVLED_API tvled_status TVLED_CALL tvled_display_check_fullscreen(
    tvled_display *display,
    void *swapchain,
    tvled_fullscreen_info *out_info);

/*
 * 在当前已匹配的 HDMI_VIC 模式上临时启用 TV-led 信令。
 * 不切换 Windows 显示模式，不写注册表，不修改 NVIDIA DRS 配置。
 */
TVLED_API tvled_status TVLED_CALL tvled_display_enable(
    tvled_display *display,
    void *swapchain,
    const tvled_signal_desc *signal,
    tvled_signal_state *out_state);

/* 回读验证 NVAPI HDR 模式、RGB8 配置和 HDMI_VIC 0 标签。 */
TVLED_API tvled_status TVLED_CALL tvled_display_verify(
    tvled_display *display,
    tvled_signal_state *out_state);

/* 恢复启用前的 HDR 模式和原始 timing。可重复调用。 */
TVLED_API tvled_status TVLED_CALL tvled_display_disable(tvled_display *display);

/*
 * 返回当前线程最近一次错误的 UTF-8 文本。指针在下一次调用任何 tvled_*
 * 接口前有效；传入 NULL 也可取得线程错误。
 */
TVLED_API const char *TVLED_CALL tvled_last_error(const void *handle);

#ifdef __cplusplus
}
#endif

#endif /* TVLED_BRIDGE_H */
