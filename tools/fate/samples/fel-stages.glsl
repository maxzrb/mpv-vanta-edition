//!HOOK OUTPUT
//!BIND NATIVE
//!BIND MAIN
//!BIND SCALED
//!BIND HOOKED
//!DESC FEL color stages

// 四个象限读取相同位置。线性 RGB 用 16 个参考白为单位储存，避免高光截断。
vec4 hook() {
    ivec2 at = ivec2(gl_FragCoord.xy);
    ivec2 p = 2 * (at % ivec2(960, 540));
    if (at.y < 540) {
        if (at.x < 960)
            return texelFetch(NATIVE_raw, 2 * p, 0);
        return texelFetch(MAIN_raw, 2 * p, 0);
    }
    if (at.x < 960)
        return vec4(texelFetch(SCALED_raw, p, 0).rgb / 16.0, 1.0);
    return texelFetch(HOOKED_raw, p, 0);
}
