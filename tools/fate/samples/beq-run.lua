-- BEQ 纯计算回归：加载 beq-curve / beq-match / beq-catalogue，用固定输入打印规范化结果，
-- 与 tools/fate/ref/beq 逐字比较。参考值由独立的
-- Python（biquad.js 公式）实现生成，不复用本目录的 Lua 代码。
local sample_path = arg and arg[1] or 'tools/fate/samples/beq.lua'
local mod_dir = (arg and arg[2]) or 'portable_config/script-modules'

local curve = dofile(mod_dir .. '/beq-curve.lua')
local match = dofile(mod_dir .. '/beq-match.lua')
local catalogue = dofile(mod_dir .. '/beq-catalogue.lua')
local sample = dofile(sample_path)

-- 归一化官方条目
local entries = {}
for i, raw in ipairs(sample.official) do
    entries[i] = catalogue.normalize_entry(raw)
end

for i, e in ipairs(entries) do
    print(string.format('norm idx=%d t=%s tmdb=%s mv=%s nf=%d',
        i - 1, e.t, e.tmdb, tostring(e.mv), #e.f))
end

-- 曲线与响应
for _, c in ipairs(sample.curve) do
    local fl = sample.official[c.entry + 1].filters
    local nf = curve.normalize_filters(fl)
    local a = curve.graph(nf, { fs = c.fs, max_boost_db = c.max_boost, hpf_hz = c.hpf })
    local nb = 0
    for _, f in ipairs(nf) do nb = nb + (f.count or 1) end
    local vol = (a.preamp < -0.0005) and 1 or 0
    print(string.format('curve name=%s peak=%.2f trim=%.2f preamp=%.2f nbiquad=%d vol=%d',
        c.name, a.peak, a.trim, a.preamp, nb, vol))
    local r = curve.cascade_db(nf, { 20.0, 40.0, 80.0, 120.0 }, c.fs)
    print(string.format('resp name=%s f20=%.2f f40=%.2f f80=%.2f f120=%.2f',
        c.name, r[1], r[2], r[3], r[4]))
end

-- 匹配与作者选择
for _, c in ipairs(sample.match) do
    local subset = {}
    for _, idx in ipairs(c.indices) do subset[#subset + 1] = entries[idx + 1] end
    local track = {
        codec = c.track.codec,
        ['codec-profile'] = c.track.profile or '',
        ['demux-channel-count'] = c.track.channel_count,
        title = c.track.title or '',
    }
    local tdesc = match.track_desc(track, {})
    local res = match.resolve(subset, c.media, tdesc, {})
    local ch = res.chosen
    print(string.format('match name=%s author=%s audio=%s match=%s',
        c.name, ch and ch.entry.a or '?', ch and tostring(ch.audio or '') or '?', ch and ch.match or '?'))
end
