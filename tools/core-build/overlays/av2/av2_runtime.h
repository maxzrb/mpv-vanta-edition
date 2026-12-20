#ifndef MPV_AV2_RUNTIME_H
#define MPV_AV2_RUNTIME_H

#include <stdint.h>
#include <stddef.h>

// 只跨 DLL 传递固定布局的元数据和只读平面。成功接收的每个引用由宿主调用 release 归还。
#define AV2_RUNTIME_ABI 0x00030000u

typedef struct Av2Runtime Av2Runtime;

enum Av2Layout { AV2_GRAY, AV2_I420, AV2_I422, AV2_I444 };
enum Av2Status { AV2_ERROR = -1, AV2_OK, AV2_AGAIN, AV2_END };

typedef struct Av2Frame {
    int32_t width, height, depth, layout;
    void *picture;
    uint8_t *planes[3];
    ptrdiff_t stride[3];
    double pts, duration;
    uint32_t sar_w, sar_h;
    uint8_t primaries, transfer, matrix, range, chroma;
    uint16_t max_cll, max_fall;
    float mastering_xy[4][2];
    float min_luma, max_luma;
} Av2Frame;

typedef struct Av2Api {
    uint32_t abi;
    Av2Runtime *(*create)(void);
    void (*destroy)(Av2Runtime *runtime);
    // 空指针启动片尾排空。AV2_AGAIN 表示调用者保留输入，先读取输出再送包。
    int (*send)(Av2Runtime *runtime, const uint8_t *data, size_t size,
                double pts, double duration);
    int (*receive)(Av2Runtime *runtime, Av2Frame *frame);
    void (*release)(void *picture);
    void (*reset)(Av2Runtime *runtime);
} Av2Api;

typedef const Av2Api *(*Av2GetApi)(void);

#endif
