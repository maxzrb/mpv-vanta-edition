-- Per-monitor picture presets and calibration, without mpv (see vision_monitor.lua).
-- Certification and EDID values are starting points; the manual and calibrated
-- values of a monitor always win over its preset.
-- Labels are marked with _N and translated where they are shown; summary() translates its sentences.
-- 界面文字跟界面语言（docs/i18n.md）。载入它的脚本还没装 _t、或在 LuaJIT 里单独测试时，自己试着装；装不上就原样显示简体
if not rawget(_G, '_t') then
    pcall(function() dofile(require('mp').command_native({'expand-path', '~~/script-modules/vision-i18n.lua'})) end)
end
local function plain(text, ...)
    local args = {...}
    return (tostring(text):gsub('^[^:]-::', ''):gsub('{(%d+)}', function(i) return tostring(args[tonumber(i)]) end))
end
local _N = rawget(_G, '_N') or function(text) return text end
local _t = rawget(_G, '_t') or setmetatable({n = plain}, {__call = function(_, ...) return plain(...) end})
local M = {}

-- peak: HDR mapping target in nit, or a fallback for a believable reported one
--       inside `range`. nil: as before (target-peak, else the display's report).
-- contrast: SDR on a Windows HDR desktop only ('inf': none).
-- black: HDR black in nit. nil: as reported (raising it would show grey blacks).
-- All are reference values. 1300, 8000, 30000 and 50000:1 are the static contrast
-- minimums of DisplayHDR 400, 600, 1000 and 1400 (CTS 1.2); True Black's black is
-- at most 0.0005 nit. 3000:1 for VA and 2000:1 for projectors are conventions, as are
-- the TVs' peaks, which have no such standard. 99.995 / 0.30 are mpv's high-quality
-- values, for the screens with the least highlight range.
-- A saved id keeps its meaning: rename the label, not the id.
M.list = {
    {id = 'auto', label = _N('自动（默认）'), about = _N('按显示器上报的亮度和黑位，和没选过一样')},
    {id = 'sdr', label = _N('普通 SDR 显示器'), about = _N('不支持 HDR 的屏：只让 HDR 片转 SDR 时多留高光细节'),
     percentile = 99.995, recovery = 0.30},
    {id = 'lcd', label = 'HDR400 · IPS / TN', about = _N('也适合其他不分区背光的 HDR 液晶'),
     peak = 400, contrast = 1300, percentile = 99.995, recovery = 0.30},
    {id = 'va', label = 'HDR400 · VA', about = _N('原生对比度较高的 VA 液晶'),
     peak = 400, contrast = 3000, percentile = 99.995, recovery = 0.30},
    {id = 'hdr600', label = 'HDR500 / HDR600', about = _N('侧入式分区背光'),
     peak = 600, range = {500, 999}, contrast = 8000},
    {id = 'hdr1000', label = _N('HDR1000 · Mini-LED 显示器'), about = _N('多分区背光'),
     peak = 1000, range = {900, 2000}, contrast = 30000},
    {id = 'hdr1400', label = _N('HDR1400 及以上'), about = _N('高亮多分区显示器'),
     peak = 1400, range = {1300, 4000}, contrast = 50000},
    {id = 'miniled', label = _N('Mini-LED 电视'), about = _N('各型号差得多，读不到时取保守值'),
     peak = 800, range = {600, 4000}, contrast = 8000},
    {id = 'oled400', label = _N('OLED 显示器 · True Black 400'), about = _N('显示器菜单里选了 True Black 时'),
     peak = 400, range = {400, 499}, contrast = 'inf', black = 0},
    {id = 'oled', label = _N('OLED 电视'), about = _N('普通亮度的 OLED 电视'),
     peak = 600, range = {400, 2000}, contrast = 'inf', black = 0},
    {id = 'oled1000', label = _N('高亮 QD-OLED / OLED 1000 nit'),
     about = _N('高亮 QD-OLED 电视，或显示器开了 1000 nit 峰值模式'),
     peak = 1000, range = {800, 4000}, contrast = 'inf', black = 0},
    {id = 'projector', label = _N('投影'), about = _N('家用投影和幕布'),
     peak = 100, contrast = 2000, percentile = 99.995, recovery = 0.30},
}

-- What a monitor can be tuned for, by the signal it gets. option: --vision-tune-*
M.modes = {
    {id = 'sdr', label = 'SDR', option = 'vision-tune-sdr'},
    {id = 'sdr_hdr', label = _N('SDR（Windows 开着 HDR 时）'), option = 'vision-tune-sdr-hdr'},
    {id = 'hdr', label = 'HDR', option = 'vision-tune-hdr', pq = true},
    {id = 'dv', label = _N('杜比视界（播放器映射）'), option = 'vision-tune-dv', pq = true},
}

-- An option's fields, in its order (see display_tuning.h for their meaning).
M.fields = {
    {id = 'gray', neutral = 1, low = 0.7, high = 1.4},
    {id = 'warm', neutral = 0, low = -0.1, high = 0.1},
    {id = 'tint', neutral = 0, low = -0.1, high = 0.1},
    {id = 'shadow', neutral = 0, low = 0, high = 0.08, sdr = true},
    {id = 'highlight', neutral = 1, low = 0.9, high = 1, sdr = true},
}

function M.mode(id)
    for _, mode in ipairs(M.modes) do
        if mode.id == id then return mode end
    end
end

function M.find(id)
    for _, preset in ipairs(M.list) do
        if preset.id == id then return preset end
    end
    return M.list[1]
end

-- What a preset sets, for the menu: short, and as a sentence
function M.summary(preset)
    if not preset.peak then
        return preset.percentile and _t('只管 HDR 转 SDR') or _t('按上报'), _t(preset.about)
    end
    local about = _t(preset.about)
    if preset.contrast == 'inf' then
        return _t('{1} nit · 黑位 0', preset.peak), preset.range
            and _t('{1}。参考值：峰值按上报，不可信时 {2} nit，黑位 0；HDR 桌面上的 SDR 按纯 2.4', about, preset.peak)
            or _t('{1}。参考值：峰值 {2} nit，黑位 0；HDR 桌面上的 SDR 按纯 2.4', about, preset.peak)
    end
    return preset.peak .. ' nit · ' .. preset.contrast .. ':1', preset.range
        and _t('{1}。参考值：峰值按上报，不可信时 {2} nit；HDR 桌面上的 SDR 按 {3}:1', about, preset.peak, preset.contrast)
        or _t('{1}。参考值：峰值 {2} nit；HDR 桌面上的 SDR 按 {3}:1', about, preset.peak, preset.contrast)
end

-- user-data/vision/display-report: "<hdr|sdr|unknown> <max> <min> <max full frame> <SDR white>"
function M.parse_report(text)
    if type(text) ~= 'string' then return nil end
    local desktop, max, min, fall, white = text:match('^(%a+) (%S+) (%S+) (%S+) (%S+)$')
    max, min, fall, white = tonumber(max), tonumber(min), tonumber(fall), tonumber(white)
    if not (desktop and max and min and fall and white) then return nil end
    return {desktop = desktop, max = max, min = min, fall = fall, white = white}
end

-- Safe conservative peak cap (nit) for experimental SDR->HDR (ITMO) when a display
-- reports no static EDID peak or reports Windows DXGI's 1499/799 placeholder.
M.ITMO_SAFE_FALLBACK_PEAK = 500

-- Windows' placeholder for a display that reports nothing
function M.is_default_report(report)
    if type(report) ~= 'table' or not report.max or not report.fall then return false end
    return math.floor(report.max + 0.5) == 1499 and math.floor(report.fall + 0.5) == 799
end

local function within(value, low, high)
    value = tonumber(value)
    if value and value >= low and value <= high then return value end
end

-- An empty one comes back from JSON as an array, which can't be given names: start afresh.
local function named(value)
    if type(value) == 'table' and next(value) ~= nil then return value end
end

local function saved_modes(entry)
    return named(entry.modes) or {}
end

-- Dolby Vision has values of its own, rather than following HDR's
function M.own_dv(entry)
    return type(saved_modes(entry).dv) == 'table'
end

-- What is saved for one mode, checked, neutral where nothing is: the fields,
-- plus peak and black for HDR and DV, whether the patterns measured it, and whether
-- that included the curve (shadow or gray).
function M.values(entry, id)
    local from = id
    if id == 'dv' and not M.own_dv(entry) then from = 'hdr' end
    local saved = saved_modes(entry)[from]
    if type(saved) ~= 'table' then saved = {} end
    local pq, out = M.mode(id).pq, {measured = saved.measured == true, curve = saved.curve == true}
    for _, field in ipairs(M.fields) do
        local value = tonumber(saved[field.id])
        if not value or value < field.low or value > field.high or (pq and field.sdr) then
            value = field.neutral
        end
        out[field.id] = value
    end
    if pq then
        local top = from == 'dv' and saved or entry -- HDR's peak and black are the monitor's
        out.peak, out.black = top.peak, top.black
    elseif id == 'sdr' then
        out.peak, out.black = saved.peak, saved.black
    end
    return out
end

-- --vision-tune-*'s value, '' when it changes nothing
function M.tune_text(values)
    local parts, changed = {}, false
    for i, field in ipairs(M.fields) do
        local value = values[field.id] or field.neutral
        changed = changed or math.abs(value - field.neutral) >= 0.0005
        parts[i] = string.format('%g', math.floor(value * 1000 + 0.5) / 1000)
    end
    return changed and table.concat(parts, ':') or ''
end

local TOP = {peak = true, black = true}

local function accepts(mode, name)
    if TOP[name] then return mode.pq == true or mode.id == 'sdr' end
    for _, field in ipairs(M.fields) do
        if field.id == name then return not (field.sdr and mode.pq) end
    end
    return false
end

-- Changes one value of one mode (nil: back to the preset's, or neutral). The
-- first change to DV gives it a copy of HDR's values, its own from then on.
-- Returns false for what that mode doesn't have.
function M.set(entry, id, name, value)
    local mode = M.mode(id)
    if not mode or not accepts(mode, name) then return false end
    if id == 'hdr' and TOP[name] then
        entry[name] = value
        return true
    end
    local modes = saved_modes(entry)
    local saved = named(modes[id])
    if not saved then
        if value == nil then return true end
        saved = {}
        if id == 'dv' then
            local hdr = M.values(entry, 'hdr')
            for _, field in ipairs(M.fields) do
                if hdr[field.id] ~= field.neutral then saved[field.id] = hdr[field.id] end
            end
            saved.peak, saved.black = hdr.peak, hdr.black
            saved.own = true
        end
    end
    saved[name] = value
    modes[id], entry.modes = saved, modes
    return true
end

-- The patterns' answers; what was skipped keeps its value.
function M.calibrated(entry, id, answers)
    local any = false
    for name, value in pairs(answers) do
        any = M.set(entry, id, name, value) or any
    end
    if any then
        local modes = saved_modes(entry)
        local saved = named(modes[id]) or {}
        saved.measured = true
        if answers.shadow or answers.gray then saved.curve = true end
        modes[id], entry.modes = saved, modes
    end
    return any
end

function M.reset(entry, id)
    if not M.mode(id) then return false end
    local function clear(from)
        if id == 'hdr' then from.peak, from.black = nil, nil end
        if id == 'sdr' then from.contrast = nil end
        local modes = named(from.modes)
        if modes then
            modes[id] = nil
            if next(modes) == nil then from.modes = nil end
        end
    end
    clear(entry)
    -- also from what a preset put aside, or 自定义 would bring back what was cleared
    local aside = named(entry.custom)
    if aside then
        clear(aside)
        if aside.peak == nil and aside.black == nil and aside.contrast == nil and not named(aside.modes) then
            entry.custom = nil
        end
    end
    return true
end

local function manual_peak(value, preset)
    -- 'display' is what 自动 stores over a global target-peak: a preset still wins
    if value == 'display' and preset.id == 'auto' then return 'display' end
    local peak = within(value, 10, 10000)
    if peak then return string.format('%d', math.floor(peak + 0.5)) end
end

local function manual_contrast(value)
    if value == 'inf' then return 'inf' end
    local contrast = within(value, 10, 1000000)
    if contrast then return string.format('%d', math.floor(contrast + 0.5)) end
end

local function derived_sdr_contrast(entry)
    local sdr = saved_modes(entry).sdr
    if type(sdr) ~= 'table' then return nil end
    local sdr_peak = within(sdr.peak, 10, 1000)
    local sdr_black = within(sdr.black, 0, 5)
    if not sdr_peak or sdr_black == nil then return nil end
    if sdr_black == 0 then return 'inf' end
    local ratio = within(sdr_peak / sdr_black, 10, 1000000)
    if ratio then return string.format('%d', math.floor(ratio + 0.5)) end
end

-- entry: the monitor's saved {preset, peak, black, modes}, possibly from an edited
-- or restored file. paused: compare with the picture without its calibration
-- (peak and black stay, so the display isn't sent other HDR metadata for it).
-- Returns the options to use, as strings, plus what chose them.
function M.resolve(entry, report, paused)
    if type(entry) ~= 'table' then entry = {} end
    local preset = M.find(entry.preset)
    local out = {
        preset = preset.id,
        peak = 'auto', peak_from = 'default',
        black = '-1', contrast = 'auto', black_from = 'default',
        percentile = preset.percentile, recovery = preset.recovery,
    }

    local peak = manual_peak(entry.peak, preset)
    if peak then
        out.peak, out.peak_from = peak, 'manual'
    elseif preset.peak then
        local value, from = preset.peak, 'preset'
        if preset.range and report and not M.is_default_report(report) then
            local reported = within(report.max, preset.range[1], preset.range[2])
            if reported then value, from = reported, 'report' end
        end
        out.peak, out.peak_from = string.format('%d', math.floor(value + 0.5)), from
    end

    local black = within(entry.black, 0, 1)
    if black then
        out.black, out.black_from = string.format('%g', black), 'manual'
    elseif preset.black then
        out.black, out.black_from = string.format('%g', preset.black), 'preset'
    end
    -- the contrast is SDR's on an HDR desktop, the black HDR's
    out.contrast_from = 'default'
    local contrast = manual_contrast(entry.contrast) or derived_sdr_contrast(entry)
    if contrast then
        out.contrast, out.contrast_from = contrast, 'manual'
    elseif preset.contrast then
        out.contrast, out.contrast_from = tostring(preset.contrast), 'preset'
    end
    -- its shadow and gray are judged on the pure curve, so that is what they calibrate
    if not paused and M.values(entry, 'sdr_hdr').curve then
        out.contrast, out.contrast_from = 'inf', 'calibrated'
    end

    out.tune = {}
    for _, mode in ipairs(M.modes) do
        out.tune[mode.id] = paused and '' or M.tune_text(M.values(entry, mode.id))
    end

    out.peak_dv, out.peak_dv_from = 'same', 'default'
    out.black_dv, out.black_dv_from = '-2', 'default'
    if M.own_dv(entry) then
        local dv = M.values(entry, 'dv')
        local own_peak, own_black = manual_peak(dv.peak, preset), within(dv.black, 0, 1)
        local plain = M.resolve({preset = preset.id}, report)
        -- When DV has own=true without an explicit dv.peak, inherit monitor-level manual HDR peak
        -- instead of dropping back to the preset default. Explicit dv.peak still wins.
        if own_peak then
            out.peak_dv, out.peak_dv_from = own_peak, 'manual'
        elseif out.peak_from == 'manual' then
            out.peak_dv, out.peak_dv_from = out.peak, 'hdr'
        else
            out.peak_dv, out.peak_dv_from = plain.peak, 'manual'
        end
        out.black_dv, out.black_dv_from = own_black and string.format('%g', own_black) or plain.black, 'manual'
    elseif out.peak_from == 'manual' and tonumber(out.peak) then
        out.peak_dv, out.peak_dv_from = out.peak, 'hdr' -- said here so that it wins over CB1's global one
    end

    -- HDR / DV mapped to SDR peak:
    --   1. explicit measured modes.sdr.peak (10..1000)
    --   2. manual entry.peak='display' (opt out of global --target-peak for this monitor)
    --   3. manual numeric entry.peak on SDR-only displays / sdr & projector presets
    --   4. otherwise 'auto' (global --target-peak, else display SDR white; never leaks an
    --      HDR-only one-click preset like oled=600 or hdr1000=1000 into SDR mapping).
    out.peak_sdr, out.peak_sdr_from = 'auto', 'default'
    local sdr_saved = saved_modes(entry).sdr
    local sdr_peak = type(sdr_saved) == 'table' and within(sdr_saved.peak, 10, 1000) or nil
    if sdr_peak then
        out.peak_sdr, out.peak_sdr_from = string.format('%d', math.floor(sdr_peak + 0.5)), 'manual'
    elseif out.peak_from == 'manual' and out.peak == 'display' then
        out.peak_sdr, out.peak_sdr_from = 'display', 'manual'
    elseif out.peak_from == 'manual' and tonumber(out.peak)
        and (preset.id == 'sdr' or preset.id == 'projector' or (report and report.desktop == 'sdr')) then
        out.peak_sdr, out.peak_sdr_from = out.peak, 'hdr'
    end

    -- HDR / DV mapped to SDR: the display's gamut and gamma, the user's choice, no preset's
    for field, list in pairs(M.map) do
        local value = M.map_value(field, entry['map_' .. field])
        out['map_' .. field] = value or 'auto'
        out['map_' .. field .. '_from'] = value and 'manual' or 'default'
    end

    -- Per-monitor safe peak cap (nit) for experimental SDR->HDR (ITMO):
    -- explicit sdr_to_hdr_peak > manual HDR peak > preset/trusted report peak > 500 nit safe fallback
    -- (never trusts Windows DXGI's 1499/799 placeholder when static EDID peak is absent).
    local sdr_hdr_peak = within(entry.sdr_to_hdr_peak, 100, 10000)
    if sdr_hdr_peak then
        out.sdr_to_hdr_peak_cap = math.floor(sdr_hdr_peak + 0.5)
        out.sdr_to_hdr_peak_from = 'manual'
    elseif out.peak_from == 'manual' and within(out.peak, 100, 10000) then
        out.sdr_to_hdr_peak_cap = math.floor(tonumber(out.peak) + 0.5)
        out.sdr_to_hdr_peak_from = 'manual'
    elseif preset.peak and within(out.peak, 100, 10000) then
        out.sdr_to_hdr_peak_cap = math.floor(tonumber(out.peak) + 0.5)
        out.sdr_to_hdr_peak_from = out.peak_from
    elseif report and not M.is_default_report(report) and within(report.max, 100, 10000) then
        out.sdr_to_hdr_peak_cap = math.floor(report.max + 0.5)
        out.sdr_to_hdr_peak_from = 'report'
    else
        out.sdr_to_hdr_peak_cap = M.ITMO_SAFE_FALLBACK_PEAK
        out.sdr_to_hdr_peak_from = 'fallback'
    end
    return out
end

-- --vision-map-sdr-prim / --vision-map-sdr-trc: what can be chosen, besides auto
M.map = {
    prim = {'display', 'bt.709', 'display-p3', 'bt.2020'},
    trc = {'bt.1886', 'gamma2.2', 'gamma2.4', 'srgb'},
}

-- A saved or sent value of map_<field>, nil for auto or one that isn't
function M.map_value(field, value)
    for _, known in ipairs(M.map[field] or {}) do
        if value == known then return value end
    end
end

-- Changed by hand or by the patterns since its preset was chosen
function M.customised(entry)
    if type(entry) ~= 'table' then return false end
    local sdr = M.values(entry, 'sdr')
    if manual_peak(entry.peak, M.find(entry.preset)) or within(entry.black, 0, 1)
        or manual_contrast(entry.contrast)
        or within(sdr.peak, 10, 1000) or within(sdr.black, 0, 5)
        or M.own_dv(entry) then
        return true
    end
    for _, mode in ipairs(M.modes) do
        local values = M.values(entry, mode.id)
        if values.measured or M.tune_text(values) ~= '' then return true end
    end
    return false
end

-- One click: exactly that preset ('auto': as if none was ever chosen). What was changed
-- by hand is put aside as 'custom', which brings it back. What is put aside later is
-- added to it, so a calibration is never lost to a click. Returns false for no such one.
function M.choose(entry, id)
    local custom = M.customised(entry)
    local aside = named(entry.custom)
    if id == 'custom' then
        if custom then return true end -- it is the one in use
        if not aside then return false end
        entry.preset, entry.peak, entry.black, entry.contrast = aside.preset, aside.peak, aside.black, aside.contrast
        entry.modes, entry.custom = named(aside.modes), nil
        return true
    end
    if M.find(id).id ~= id then return false end
    if custom then
        aside = aside or {}
        local modes = saved_modes(aside)
        for name, saved in pairs(saved_modes(entry)) do modes[name] = saved end
        aside.modes = named(modes)
        aside.preset = entry.preset
        if entry.peak ~= nil then aside.peak = entry.peak end
        if entry.black ~= nil then aside.black = entry.black end
        if entry.contrast ~= nil then aside.contrast = entry.contrast end
        entry.custom = aside
    end
    entry.peak, entry.black, entry.contrast, entry.modes = nil, nil, nil, nil
    entry.preset = id ~= 'auto' and id or nil
    return true
end

-- Extract trailing "(<uint32>)" EDID serial/index suffix from a display key or name
-- (matching desktop-shell extractTrailingParenUint32). Returns integer or nil.
function M.extract_serial(raw)
    if type(raw) ~= 'string' then return nil end
    local s = raw:gsub('^%s+', ''):gsub('%s+$', '')
    if s == '' or s:match('^cg:%d+$') then return nil end
    s = s:gsub('^name:', ''):gsub('^%s+', ''):gsub('%s+$', '')
    local prefix, digits = s:match('^(.+)%s+%((%d+)%)$')
    if not prefix or not digits then return nil end
    local v = tonumber(digits)
    if not v or v < 0 or v > 4294967295 or math.floor(v) ~= v then return nil end
    return v
end

-- Normalized display name for macOS cg:<id> <-> name:<display> alias reconciliation.
-- Strips leading "name:" and one trailing macOS duplicate/serial suffix like " (1)".
function M.normalize_name(raw)
    if type(raw) ~= 'string' then return '' end
    local s = raw:gsub('^%s+', ''):gsub('%s+$', '')
    if s == '' or s:match('^cg:%d+$') then return '' end
    s = s:gsub('^name:', ''):gsub('^%s+', ''):gsub('%s+$', '')
    s = s:gsub('%s+%((%d+)%)$', ''):gsub('^%s+', ''):gsub('%s+$', '')
    return s:lower()
end

-- The key to save a monitor's settings under, nil: none (global settings only).
-- display_names: for platforms that give no ID (macOS); \\.\DISPLAY1 is no key.
function M.key(id, display_names)
    if type(id) == 'string' and id ~= '' then return id end
    local name = type(display_names) == 'table' and display_names[1]
    if type(name) == 'string' and name ~= '' and name:sub(1, 4) ~= '\\\\.\\' then
        return 'name:' .. name
    end
end

local function same(a, b)
    return a ~= nil and b ~= nil and math.abs(a - b) < 1e-4
end

-- An option a preset may set (percentile, contrast recovery) is changed only
-- while it has mpv's default or the value set here, so mpv.conf and the user win.
-- owned: the value set here, if any. Returns the value to set (nil: leave it)
-- and the new owned.
function M.knob(current, default, owned, wanted)
    local ours
    if owned ~= nil then ours = same(current, owned) else ours = same(current, default) end
    if not ours then return nil, nil end
    local value = wanted
    if value == nil then value = default end
    if same(current, value) then return nil, wanted end
    return value, wanted
end

return M
