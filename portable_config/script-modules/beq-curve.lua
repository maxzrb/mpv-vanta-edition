--[[
  * beq-curve.lua - BEQ 低频均衡的曲线、双二阶系数与防削波计算
  *
  * 纯计算模块，不依赖 mpv，可在 LuaJIT 下单独回归（tools/fate/samples/beq-run.lua）。
  * 双二阶系数严格对照 ezbeq 客户端 biquad.js（RBJ cookbook），因此曲线、峰值与
  * 实际喂给 FFmpeg biquad 滤波器的系数同源，便于用样例输入与参考输出核对。
]]

local M = {}

local DEFAULT_FS = 48000
local log10 = math.log10 or function(x) return math.log(x) / math.log(10) end

-- 将一条滤镜统一成 {type=,freq=,gain=,q=,count=}
-- 兼容目录对象写法 {type,freq,gain,q,count} 与面板紧凑数组 [type,freq,gain,q,count]
local function norm_filter(f)
    if type(f) ~= 'table' then return nil end
    local t = f.type or f[1]
    local freq = f.freq or f[2]
    local gain = f.gain or f[3]
    local q = f.q or f[4]
    local count = f.count or f[5] or 1
    t = tostring(t or '')
    if t == 'LS' then t = 'LowShelf'
    elseif t == 'HS' then t = 'HighShelf'
    elseif t == 'PEQ' or t == 'Peaking' then t = 'PeakingEQ' end
    freq, gain, q, count = tonumber(freq), tonumber(gain), tonumber(q), tonumber(count)
    if not (freq and gain and q) then return nil end
    if freq <= 0 or freq > 1000000 then return nil end
    if q <= 0 then return nil end
    if not count or count < 1 then count = 1 end
    count = math.floor(count + 0.5)
    if t ~= 'LowShelf' and t ~= 'HighShelf' and t ~= 'PeakingEQ' then return nil end
    return { type = t, freq = freq, gain = gain, q = q, count = count }
end
M.normalize_filter = norm_filter

function M.normalize_filters(filters)
    local out = {}
    for _, f in ipairs(filters or {}) do
        local n = norm_filter(f)
        if n then out[#out + 1] = n end
    end
    return out
end

-- RBJ cookbook 双二阶系数，返回按 a0 归一化的 {b0,b1,b2,a1,a2}
function M.coeffs(ftype, freq, q, gain, fs)
    fs = tonumber(fs) or DEFAULT_FS
    freq, q, gain = tonumber(freq), tonumber(q), tonumber(gain)
    if not (freq and q and gain) or q <= 0 or freq <= 0 or freq >= fs / 2 then return nil end
    local w0 = 2.0 * math.pi * freq / fs
    local cosw0 = math.cos(w0)
    local sinw0 = math.sin(w0)
    local alpha = sinw0 / (2.0 * q)
    local A = 10.0 ^ (gain / 40.0)
    local sqrtA = math.sqrt(A)
    local b0, b1, b2, a0, a1, a2
    if ftype == 'LowShelf' then
        a0 = (A + 1) + (A - 1) * cosw0 + 2.0 * sqrtA * alpha
        a1 = -2.0 * ((A - 1) + (A + 1) * cosw0)
        a2 = (A + 1) + (A - 1) * cosw0 - 2.0 * sqrtA * alpha
        b0 = A * ((A + 1) - (A - 1) * cosw0 + 2.0 * sqrtA * alpha)
        b1 = 2.0 * A * ((A - 1) - (A + 1) * cosw0)
        b2 = A * ((A + 1) - (A - 1) * cosw0 - 2.0 * sqrtA * alpha)
    elseif ftype == 'HighShelf' then
        a0 = (A + 1) - (A - 1) * cosw0 + 2.0 * sqrtA * alpha
        a1 = 2.0 * ((A - 1) - (A + 1) * cosw0)
        a2 = (A + 1) - (A - 1) * cosw0 - 2.0 * sqrtA * alpha
        b0 = A * ((A + 1) + (A - 1) * cosw0 + 2.0 * sqrtA * alpha)
        b1 = -2.0 * A * ((A - 1) + (A + 1) * cosw0)
        b2 = A * ((A + 1) + (A - 1) * cosw0 - 2.0 * sqrtA * alpha)
    elseif ftype == 'PeakingEQ' then
        a0 = 1.0 + alpha / A
        a1 = -2.0 * cosw0
        a2 = 1.0 - alpha / A
        b0 = 1.0 + alpha * A
        b1 = -2.0 * cosw0
        b2 = 1.0 - alpha * A
    else
        return nil
    end
    if a0 == 0 then return nil end
    return { b0 = b0 / a0, b1 = b1 / a0, b2 = b2 / a0, a1 = a1 / a0, a2 = a2 / a0 }
end

-- 单个双二阶在指定频率的幅度（dB）
function M.magnitude_db(c, freq, fs)
    fs = tonumber(fs) or DEFAULT_FS
    if not c then return 0 end
    local w = 2.0 * math.pi * freq / fs
    local cos1, sin1 = math.cos(w), math.sin(w)
    local cos2, sin2 = math.cos(2.0 * w), math.sin(2.0 * w)
    local nr = c.b0 + c.b1 * cos1 + c.b2 * cos2
    local ni = -c.b1 * sin1 - c.b2 * sin2
    local dr = 1.0 + c.a1 * cos1 + c.a2 * cos2
    local di = -c.a1 * sin1 - c.a2 * sin2
    local den = math.sqrt(dr * dr + di * di)
    if den == 0 then return 0 end
    return 20.0 * log10(math.sqrt(nr * nr + ni * ni) / den)
end

-- 对数频率网格
function M.logspace(minf, maxf, points)
    points = tonumber(points) or 1
    if points <= 1 then return { minf } end
    local out = {}
    local l0, l1 = math.log(minf), math.log(maxf)
    for i = 1, points do
        out[i] = math.exp(l0 + (i - 1) / (points - 1) * (l1 - l0))
    end
    return out
end

-- 级联响应（dB），每条滤镜按 count 次累加
function M.cascade_db(filters, freqs, fs)
    local n = #freqs
    local totals = {}
    for i = 1, n do totals[i] = 0 end
    for _, f in ipairs(filters or {}) do
        local c = M.coeffs(f.type, f.freq, f.q, f.gain, fs)
        if c then
            local cnt = f.count or 1
            for i = 1, n do
                totals[i] = totals[i] + cnt * M.magnitude_db(c, freqs[i], fs)
            end
        end
    end
    return totals
end

-- 二阶高通幅频近似（仅用于面板显示，防削波峰值不计入，因为高通只会削减）
local function highpass_db(f, fc)
    if not fc or fc <= 0 then return 0 end
    local x = f / fc
    local x4 = x * x * x * x
    return 10.0 * log10(x4 / (1.0 + x4))
end

-- 分析：峰值、防削波余量（trim）、预衰减（preamp）、应用后曲线
-- opts.max_boost_db 允许的最大正增益（默认 0，即严格防削波）
-- opts.hpf_hz       次声高通频率（默认 0 关闭）
-- opts.fs           采样率（默认 48000）
function M.analyze(filters, opts)
    opts = opts or {}
    local fs = tonumber(opts.fs) or DEFAULT_FS
    local max_boost = tonumber(opts.max_boost_db) or 0.0
    local hpf = tonumber(opts.hpf_hz) or 0.0
    if hpf < 0 then hpf = 0 end
    local list = M.normalize_filters(filters)

    -- 低频细网格（1Hz 起），配合下面的直流精确值一起取峰值
    local freqs = M.logspace(1, math.min(600, fs / 2 * 0.9), 1600)
    local resp = M.cascade_db(list, freqs, fs)

    local peak = -math.huge
    for _, v in ipairs(resp) do if v > peak then peak = v end end
    -- 直流精确增益（低频架与峰值滤波的直流极限）
    local dc = 0.0
    for _, f in ipairs(list) do
        if f.type == 'LowShelf' then
            dc = dc + f.gain * f.count
        end
    end
    if dc > peak then peak = dc end
    if peak == -math.huge then peak = 0.0 end

    local trim = peak - max_boost
    if trim < 0 then trim = 0 end
    local preamp = -trim

    local applied = {}
    for i = 1, #freqs do
        local v = resp[i] + preamp
        if hpf > 0 then v = v + highpass_db(freqs[i], hpf) end
        applied[i] = v
    end

    return {
        fs = fs, filters = list, freqs = freqs,
        response = resp, applied = applied,
        peak = peak, trim = trim, preamp = preamp,
        max_boost_db = max_boost, hpf = hpf,
    }
end

local function fmt_num(v)
    local s = string.format('%.9g', v)
    if s == '-0' then s = '0' end
    return s
end

-- 生成 mpv af lavfi 图字符串：可选预衰减音量 + 次声高通 + 若干 biquad
function M.graph(filters, opts)
    local a = M.analyze(filters, opts)
    local parts = {}
    if a.preamp < -0.0005 then
        parts[#parts + 1] = string.format('volume=%.4fdB', a.preamp)
    end
    if a.hpf and a.hpf > 0 then
        parts[#parts + 1] = string.format('highpass=f=%s:poles=2', fmt_num(a.hpf))
    end
    for _, f in ipairs(a.filters) do
        local c = M.coeffs(f.type, f.freq, f.q, f.gain, a.fs)
        if c then
            for _ = 1, (f.count or 1) do
                parts[#parts + 1] = string.format(
                    'biquad=b0=%s:b1=%s:b2=%s:a0=1:a1=%s:a2=%s',
                    fmt_num(c.b0), fmt_num(c.b1), fmt_num(c.b2), fmt_num(c.a1), fmt_num(c.a2))
            end
        end
    end
    a.graph = table.concat(parts, ',')
    a.filter_count = #a.filters
    return a
end

-- 采样率变化时数值格式化（供面板显示用）
function M.round(v, n)
    local m = 10 ^ (n or 0)
    return math.floor(v * m + 0.5) / m
end

return M
