// 候选 MVC 3D 立体输出转换着色器。来源为 VisionMPV 的
// vision-3d-output.glsl（Unlicense），适配独立 mvc-3d.lua 的参数与状态管理。
// 同时适用于 MVC 输出的全宽 SBS、全高 TAB，以及已有 SBS/TAB 3D 文件。
//
// 通过 libplacebo 的 //!WHEN / //!WIDTH / //!HEIGHT 保持单眼分辨率：
//   MAIN 通路 SBS -> 2D／红蓝：输出半宽，保留单眼水平分辨率。
//   MAIN 通路 TAB -> 2D／红蓝：输出半高，保留单眼垂直分辨率。
//   MAIN 通路 SBS -> TAB：宽度减半、高度加倍，避免垂直分辨率损失。
//   MAIN 通路 TAB -> SBS：宽度加倍、高度减半，避免水平分辨率损失。
//   MAIN 同方向重排：保持尺寸，仅交换左右眼或重新排列。
//   SCALED 行交错：按输出扫描线交替采样未放大的 MAIN。
//
// 脚本通过 glsl-shader-opts 实时更新：
//   vision_3d_in        ：0=sbs2l，1=sbs2r，2=ab2l，3=ab2r
//   vision_3d_out       ：0=关闭/透传，1=2d_left，2=sbs_full，3=sbs_half，
//                         4=tab_full，5=tab_half，6=Dubois 红蓝，7=行交错
//   vision_3d_swap      ：0=正常，1=交换左右眼
//   vision_3d_row_phase ：0=顶部偶相位，1=顶部奇相位
//   vision_3d_hdr       ：0=SDR（红蓝结果钳制到 0..1），1=HDR（保留高光）

//!PARAM vision_3d_in
//!DESC Input 3D packing (0=sbs2l, 1=sbs2r, 2=ab2l, 3=ab2r)
//!TYPE int
//!MINIMUM 0
//!MAXIMUM 3
0

//!PARAM vision_3d_out
//!DESC Output 3D mode (0=pass, 1=2d_left, 2=sbs_full, 3=sbs_half, 4=tab_full, 5=tab_half, 6=anaglyph, 7=row_interleaved)
//!TYPE int
//!MINIMUM 0
//!MAXIMUM 7
0

//!PARAM vision_3d_swap
//!DESC Swap left and right eyes (0=normal, 1=swap)
//!TYPE int
//!MINIMUM 0
//!MAXIMUM 1
0

//!PARAM vision_3d_row_phase
//!DESC Row-interleaved vertical parity phase (0=even top margin, 1=odd top margin)
//!TYPE int
//!MINIMUM 0
//!MAXIMUM 1
0

//!PARAM vision_3d_hdr
//!DESC HDR source flag (0=SDR clamp 0..1, 1=HDR preserve highlights above 1.0)
//!TYPE int
//!MINIMUM 0
//!MAXIMUM 1
0

//!HOOK MAIN
//!BIND HOOKED
//!WHEN vision_3d_out 1 = vision_3d_out 6 = + vision_3d_in 2 < *
//!WIDTH MAIN.w 2 /
//!HEIGHT MAIN.h
//!DESC 3D：SBS 转 2D／Dubois 红蓝
vec4 vision3d_sample_sbs(vec2 uv, int eye)
{
    bool src_right_first = (vision_3d_in == 1);
    bool use_second_half = (eye == 1);
    if (src_right_first)
        use_second_half = !use_second_half;
    if (vision_3d_swap != 0)
        use_second_half = !use_second_half;

    vec2 p = clamp(uv, vec2(0.0), vec2(1.0));
    float half_px = 0.5 * HOOKED_pt.x;
    float lo = use_second_half ? (0.5 + half_px) : half_px;
    float hi = use_second_half ? (1.0 - half_px) : (0.5 - half_px);
    float half_uv = p.x * 0.5 + (use_second_half ? 0.5 : 0.0);
    p.x = clamp(half_uv, lo, hi);
    return HOOKED_tex(p);
}

vec4 hook()
{
    vec2 pos = HOOKED_pos;

    // 1：输出单眼 2D，默认左眼；交换后输出右眼
    if (vision_3d_out == 1)
        return vision3d_sample_sbs(pos, 0);

    // 6：Dubois 色彩优化红蓝立体，兼容 Rec.709 与 HDR
    if (vision_3d_out == 6) {
        vec4 left  = vision3d_sample_sbs(pos, 0);
        vec4 right = vision3d_sample_sbs(pos, 1);
        mat3 dubois_l = mat3(
             0.456100, -0.040082, -0.015216,
             0.500484, -0.037825, -0.020597,
             0.176381, -0.015759, -0.005469
        );
        mat3 dubois_r = mat3(
            -0.043471,  0.378476, -0.072153,
            -0.087939,  0.733640, -0.112961,
            -0.001555, -0.018450,  1.226400
        );
        vec3 raw = dubois_l * left.rgb + dubois_r * right.rgb;
        vec3 rgb = (vision_3d_hdr != 0) ? max(raw, vec3(0.0)) : clamp(raw, 0.0, 1.0);
        return vec4(rgb, max(left.a, right.a));
    }

    return HOOKED_tex(pos);
}

//!HOOK MAIN
//!BIND HOOKED
//!WHEN vision_3d_out 1 = vision_3d_out 6 = + vision_3d_in 1 > *
//!WIDTH MAIN.w
//!HEIGHT MAIN.h 2 /
//!DESC 3D：TAB 转 2D／Dubois 红蓝
vec4 vision3d_sample_tab(vec2 uv, int eye)
{
    bool src_right_first = (vision_3d_in == 3);
    bool use_second_half = (eye == 1);
    if (src_right_first)
        use_second_half = !use_second_half;
    if (vision_3d_swap != 0)
        use_second_half = !use_second_half;

    vec2 p = clamp(uv, vec2(0.0), vec2(1.0));
    float half_px = 0.5 * HOOKED_pt.y;
    float lo = use_second_half ? (0.5 + half_px) : half_px;
    float hi = use_second_half ? (1.0 - half_px) : (0.5 - half_px);
    float half_uv = p.y * 0.5 + (use_second_half ? 0.5 : 0.0);
    p.y = clamp(half_uv, lo, hi);
    return HOOKED_tex(p);
}

vec4 hook()
{
    vec2 pos = HOOKED_pos;

    if (vision_3d_out == 1)
        return vision3d_sample_tab(pos, 0);

    if (vision_3d_out == 6) {
        vec4 left  = vision3d_sample_tab(pos, 0);
        vec4 right = vision3d_sample_tab(pos, 1);
        mat3 dubois_l = mat3(
             0.456100, -0.040082, -0.015216,
             0.500484, -0.037825, -0.020597,
             0.176381, -0.015759, -0.005469
        );
        mat3 dubois_r = mat3(
            -0.043471,  0.378476, -0.072153,
            -0.087939,  0.733640, -0.112961,
            -0.001555, -0.018450,  1.226400
        );
        vec3 raw = dubois_l * left.rgb + dubois_r * right.rgb;
        vec3 rgb = (vision_3d_hdr != 0) ? max(raw, vec3(0.0)) : clamp(raw, 0.0, 1.0);
        return vec4(rgb, max(left.a, right.a));
    }

    return HOOKED_tex(pos);
}

//!HOOK MAIN
//!BIND HOOKED
//!WHEN vision_3d_out 4 = vision_3d_out 5 = + vision_3d_in 2 < *
//!WIDTH MAIN.w 2 /
//!HEIGHT MAIN.h 2 *
//!DESC 3D：SBS 转 TAB
vec4 vision3d_sample_sbs_to_tab(vec2 uv, int eye)
{
    bool src_right_first = (vision_3d_in == 1);
    bool use_second_half = (eye == 1);
    if (src_right_first)
        use_second_half = !use_second_half;
    if (vision_3d_swap != 0)
        use_second_half = !use_second_half;

    vec2 p = clamp(uv, vec2(0.0), vec2(1.0));
    float half_px = 0.5 * HOOKED_pt.x;
    float lo = use_second_half ? (0.5 + half_px) : half_px;
    float hi = use_second_half ? (1.0 - half_px) : (0.5 - half_px);
    float half_uv = p.x * 0.5 + (use_second_half ? 0.5 : 0.0);
    p.x = clamp(half_uv, lo, hi);
    return HOOKED_tex(p);
}

vec4 hook()
{
    vec2 pos = HOOKED_pos;
    if (pos.y < 0.5)
        return vision3d_sample_sbs_to_tab(vec2(pos.x, pos.y * 2.0), 0);
    return vision3d_sample_sbs_to_tab(vec2(pos.x, (pos.y - 0.5) * 2.0), 1);
}

//!HOOK MAIN
//!BIND HOOKED
//!WHEN vision_3d_out 2 = vision_3d_out 3 = + vision_3d_in 1 > *
//!WIDTH MAIN.w 2 *
//!HEIGHT MAIN.h 2 /
//!DESC 3D：TAB 转 SBS
vec4 vision3d_sample_tab_to_sbs(vec2 uv, int eye)
{
    bool src_right_first = (vision_3d_in == 3);
    bool use_second_half = (eye == 1);
    if (src_right_first)
        use_second_half = !use_second_half;
    if (vision_3d_swap != 0)
        use_second_half = !use_second_half;

    vec2 p = clamp(uv, vec2(0.0), vec2(1.0));
    float half_px = 0.5 * HOOKED_pt.y;
    float lo = use_second_half ? (0.5 + half_px) : half_px;
    float hi = use_second_half ? (1.0 - half_px) : (0.5 - half_px);
    float half_uv = p.y * 0.5 + (use_second_half ? 0.5 : 0.0);
    p.y = clamp(half_uv, lo, hi);
    return HOOKED_tex(p);
}

vec4 hook()
{
    vec2 pos = HOOKED_pos;
    if (pos.x < 0.5)
        return vision3d_sample_tab_to_sbs(vec2(pos.x * 2.0, pos.y), 0);
    return vision3d_sample_tab_to_sbs(vec2((pos.x - 0.5) * 2.0, pos.y), 1);
}

//!HOOK MAIN
//!BIND HOOKED
//!WHEN vision_3d_out 2 = vision_3d_out 3 = + vision_3d_in 2 < * vision_3d_out 4 = vision_3d_out 5 = + vision_3d_in 1 > * +
//!DESC 3D：同方向重排／左右眼交换
vec4 vision3d_sample_same(vec2 uv, int eye)
{
    bool is_tab = (vision_3d_in == 2 || vision_3d_in == 3);
    bool src_right_first = (vision_3d_in == 1 || vision_3d_in == 3);
    bool use_second_half = (eye == 1);
    if (src_right_first)
        use_second_half = !use_second_half;
    if (vision_3d_swap != 0)
        use_second_half = !use_second_half;

    vec2 p = clamp(uv, vec2(0.0), vec2(1.0));
    if (is_tab) {
        float half_px = 0.5 * HOOKED_pt.y;
        float lo = use_second_half ? (0.5 + half_px) : half_px;
        float hi = use_second_half ? (1.0 - half_px) : (0.5 - half_px);
        float half_uv = p.y * 0.5 + (use_second_half ? 0.5 : 0.0);
        p.y = clamp(half_uv, lo, hi);
    } else {
        float half_px = 0.5 * HOOKED_pt.x;
        float lo = use_second_half ? (0.5 + half_px) : half_px;
        float hi = use_second_half ? (1.0 - half_px) : (0.5 - half_px);
        float half_uv = p.x * 0.5 + (use_second_half ? 0.5 : 0.0);
        p.x = clamp(half_uv, lo, hi);
    }
    return HOOKED_tex(p);
}

vec4 hook()
{
    vec2 pos = HOOKED_pos;

    // 2 / 3：左右并排；Full/Half 的显示比例由脚本设置
    if (vision_3d_out == 2 || vision_3d_out == 3) {
        if (pos.x < 0.5)
            return vision3d_sample_same(vec2(pos.x * 2.0, pos.y), 0);
        return vision3d_sample_same(vec2((pos.x - 0.5) * 2.0, pos.y), 1);
    }

    // 4 / 5：上下排列；Full/Half 的显示比例由脚本设置
    if (vision_3d_out == 4 || vision_3d_out == 5) {
        if (pos.y < 0.5)
            return vision3d_sample_same(vec2(pos.x, pos.y * 2.0), 0);
        return vision3d_sample_same(vec2(pos.x, (pos.y - 0.5) * 2.0), 1);
    }

    return HOOKED_tex(pos);
}

//!HOOK SCALED
//!BIND MAIN
//!WHEN vision_3d_out 7 =
//!DESC 3D：行交错偏振输出
vec4 vision3d_out_sample(vec2 uv, int eye)
{
    bool is_tab = (vision_3d_in == 2 || vision_3d_in == 3);
    bool src_right_first = (vision_3d_in == 1 || vision_3d_in == 3);
    bool use_second_half = (eye == 1);
    if (src_right_first)
        use_second_half = !use_second_half;
    if (vision_3d_swap != 0)
        use_second_half = !use_second_half;

    vec2 p = clamp(uv, vec2(0.0), vec2(1.0));
    if (is_tab) {
        float half_px = 0.5 * MAIN_pt.y;
        float lo = use_second_half ? (0.5 + half_px) : half_px;
        float hi = use_second_half ? (1.0 - half_px) : (0.5 - half_px);
        float half_uv = p.y * 0.5 + (use_second_half ? 0.5 : 0.0);
        p.y = clamp(half_uv, lo, hi);
    } else {
        float half_px = 0.5 * MAIN_pt.x;
        float lo = use_second_half ? (0.5 + half_px) : half_px;
        float hi = use_second_half ? (1.0 - half_px) : (0.5 - half_px);
        float half_uv = p.x * 0.5 + (use_second_half ? 0.5 : 0.0);
        p.x = clamp(half_uv, lo, hi);
    }
    return MAIN_tex(p);
}

vec4 hook()
{
    if (vision_3d_out != 7)
        return MAIN_tex(MAIN_pos);

    float row = floor(gl_FragCoord.y) + float(vision_3d_row_phase);
    int eye = (mod(row, 2.0) < 0.5) ? 0 : 1;
    return vision3d_out_sample(MAIN_pos, eye);
}
