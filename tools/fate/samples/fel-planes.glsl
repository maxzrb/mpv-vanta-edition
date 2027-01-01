//!HOOK OUTPUT
//!BIND LUMA
//!BIND CHROMA
//!DESC FEL planes

// 横向交错取一半色度网格，亮度覆盖四种奇偶相位。直接取合成平面，跳过显示映射。
// 左右半幅各保存六位，避免读回路径的 FP16 把 2048 以上的奇数码舍入。
vec4 hook() {
    ivec2 xy = ivec2(gl_FragCoord.xy);
    int x = xy.x % 960;
    ivec2 p = ivec2(2 * x + ((xy.y >> 1) & 1), xy.y);
    ivec2 q = 2 * p + (ivec2(x, xy.y) & ivec2(1));
    vec3 v = vec3(texelFetch(LUMA_raw, q, 0).r, texelFetch(CHROMA_raw, p, 0).rg);
    vec3 code = floor(v * 4096.0 + 0.5);
    vec3 chunk = xy.x < 960 ? floor(code / 64.0) : mod(code, 64.0);
    return vec4(chunk / 64.0, 1.0);
}
