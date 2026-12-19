//!PARAM vt_kind
//!TYPE DYNAMIC float
1.0

//!PARAM vt_gray
//!TYPE DYNAMIC float
1.0

//!PARAM vt_red
//!TYPE DYNAMIC float
1.0

//!PARAM vt_green
//!TYPE DYNAMIC float
1.0

//!PARAM vt_blue
//!TYPE DYNAMIC float
1.0

//!PARAM vt_shadow
//!TYPE DYNAMIC float
1.0

//!PARAM vt_highlight
//!TYPE DYNAMIC float
1.0

//!PARAM vt_low
//!TYPE DYNAMIC float
1.0

//!PARAM vt_high
//!TYPE DYNAMIC float
1.0

//!HOOK OUTPUT
//!BIND HOOKED
//!DESC Vision display calibration
float vt_nits(float nits, float gain) { float bend = 0.0; if (nits > 1.0 && nits < 50.0) bend = log(0.5) * log(nits) / log(50.0); if (nits >= 50.0 && nits < 100.0) bend = log(nits / 100.0); return nits * exp((vt_gray - 1.0) * bend) * gain; } float vt_linear(float v, float gain) { if (v <= 0.0) return v * gain; return vt_nits(v * 203.0, gain) / 203.0; } float vt_pq(float v, float gain) { float p = pow(v, 1.0 / 78.84375); float top = p - 0.8359375; if (top <= 0.0) return 0.0; float nits = 10000.0 * pow(top / (18.8515625 - 18.6875 * p), 1.0 / 0.1593017578125); nits = vt_nits(nits, gain); float y = pow(nits / 10000.0, 0.1593017578125); return pow((0.8359375 + 18.8515625 * y) / (1.0 + 18.6875 * y), 78.84375); } float vt_sdr(float v, float gain) { bool desktop = vt_kind > 0.5; float power = desktop ? 2.4 : 2.2; float s = v; if (desktop) { s = v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4); s = pow(s, 1.0 / 2.4); } s = pow(s, vt_gray) * pow(gain, 1.0 / power); if (vt_shadow > 0.0 && s < 0.3) { float t = 1.0 - s / 0.3; s = s + vt_shadow * (1.0 - exp(-4.0 * s / vt_shadow)) * t * t; } if (vt_highlight < 1.0 && s > 0.7) { float t = (s - 0.7) / 0.3; if (t > 1.0) t = 1.0; s = s - (1.0 - vt_highlight) * t * t; } if (desktop) { s = pow(s, 2.4); s = s <= 0.0031308 ? 12.92 * s : 1.055 * pow(s, 1.0 / 2.4) - 0.055; } return s; } float vt_code(float v, float gain) { if (vt_kind > 2.5) return vt_linear(v, gain); if (v <= 0.0) return 0.0; if (v > 1.0) v = 1.0; return vt_kind > 1.5 ? vt_pq(v, gain) : vt_sdr(v, gain); }
vec4 hook() {
    vec4 c = HOOKED_tex(HOOKED_pos);
    float span = vt_high - vt_low;
    vec3 v = (c.rgb - vec3(vt_low)) / span;
    if (vt_kind > 2.5) {
        float y_in = dot(v, vec3(0.2126, 0.7152, 0.0722));
        float y_out = y_in > 0.0 ? vt_nits(y_in * 203.0, 1.0) / 203.0 : y_in;
        float scale = y_in > 1e-6 ? (y_out / y_in) : 1.0;
        v = v * scale * vec3(vt_red, vt_green, vt_blue);
    } else {
        v = vec3(vt_code(v.r, vt_red), vt_code(v.g, vt_green), vt_code(v.b, vt_blue));
    }
    return vec4(v * span + vec3(vt_low), c.a);
}

// 来源：视界 mpv 1.38.14，vision-mpv-core.dll 内嵌输出校准着色器，GPL-3.0。
