/*
 * mpv gpu_next 与 tvled_bridge.dll 之间的最小动态桥接口。
 *
 * 该头文件不依赖 Windows 类型，便于在 video.c 中条件包含。
 */

#pragma once

#include <stdbool.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

struct mp_image;
struct mp_log;
struct ra_ctx;
struct tvled_mpv;

/*
 * 创建桥接状态。非 D3D11 后端返回 NULL，不加载任何 DLL。
 * 实际 DLL 与 D3D11 打包器在第一次 pack 时延迟初始化。
 */
struct tvled_mpv *tvled_mpv_create(struct ra_ctx *ra_ctx, struct mp_log *log);

/* 恢复 HDMI 信令并释放全部 GPU、NVAPI 与 DLL 资源。 */
void tvled_mpv_destroy(struct tvled_mpv **ctxp);

/* 当前 DLL 是否提供原位 GUI 合成接口。 */
bool tvled_mpv_gui_available(struct tvled_mpv *ctx);

/*
 * 取得与交换链同尺寸的 RGBA8 GUI 离屏纹理，供 libplacebo 绘制预乘 sRGB
 * 字幕与 OSD。返回值是借用指针，生命周期由桥接上下文管理。
 */
void *tvled_mpv_gui_texture(struct tvled_mpv *ctx, uint32_t width, uint32_t height);

/*
 * 尝试把一帧 D3D11VA P010 画面打包到当前交换链后备缓冲。
 *
 * gui_texture 为空时直接写入交换链；非空时先打包到内部载体纹理，再把
 * GUI 原位混合到交换链。osd 或有字幕需要合成时传 gui_texture 和
 * peak_nits，交互式 OSD 可在调用方按选项优先回退普通渲染。
 *
 * 返回 true 表示当前后备缓冲已经是完整 TV-led 载体帧，调用方应跳过
 * libplacebo 渲染；返回 false 表示调用方应执行普通渲染。
 */
bool tvled_mpv_pack(struct tvled_mpv *ctx, const struct mp_image *mpi,
                    void *gui_texture, float peak_nits);

/* 主动恢复 HDMI 信令；可重复调用。 */
void tvled_mpv_release_signal(struct tvled_mpv *ctx);

#ifdef __cplusplus
}
#endif
