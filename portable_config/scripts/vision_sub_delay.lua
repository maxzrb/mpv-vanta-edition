-- Interactive visual subtitle timeline delay HUD for Vision MPV.
-- Displays current delay (ms/s), target toggle (Primary / Secondary), live subtitle text,
-- nearby prev/current/next cue preview with shifted timestamps, clickable nudge/align/seek/save
-- buttons, keyboard & mouse wheel shortcuts — positioned safely clear of subtitles and faces.
local mp = require 'mp'
local utils = require 'mp.utils'

if not rawget(_G, '_t') then
    _G._t = setmetatable({
        font = function() return mp.get_property('options/osd-font') or 'Microsoft YaHei UI' end,
        on_change = function() end,
    }, {
        __call = function(_, s, ...)
            local out = tostring(s or '')
            local args = {...}
            for i = 1, #args do out = out:gsub('{' .. i .. '}', tostring(args[i])) end
            return out
        end,
    })
end
if not rawget(_G, '_N') then
    _G._N = function(s) return s end
end

local function ui_font()
    local t = rawget(_G, '_t')
    if type(t) == 'table' and t.font then return t.font() end
    return mp.get_property('options/osd-font') or 'Microsoft YaHei UI'
end

local store=dofile(mp.find_config_file('script-modules/safe-file.lua') or mp.command_native({'expand-path','~~/script-modules/safe-file.lua'}))
local MEMORY_PATH = mp.command_native({'expand-path', '~~/files/subtitle-delays.json'})

---------------------------------------------------------------- Palette & ASS Primitives

local C = {
    bg = '0D1724',
    well = '111F2E',
    rim = '48647A',
    rim_active = '55E6F2',
    btn = '182839',
    btn_hover = '263D54',
    btn_active = '154254',
    btn_danger_hover = '9B3B45',
    accent = '55E6F2',
    green = '6EE7B7',
    amber = 'FCD34D',
    text = 'F2F7FA',
    soft = 'C8D6E4',
    muted = '8FA4B8',
    dim = '5F7488',
    black = '000000',
    sheen = 'E6F4FA',
}

local function clamp(v, lo, hi)
    if hi < lo then return lo end
    return math.max(lo, math.min(hi, v))
end

local function num(v, fallback)
    local n = tonumber(v)
    if n and n == n and n ~= math.huge and n ~= -math.huge then return n end
    return fallback
end

local function round_ms(sec)
    local v = num(sec, 0) * 1000
    return v >= 0 and math.floor(v + 0.5) or math.ceil(v - 0.5)
end

local function round3(sec)
    return round_ms(sec) / 1000
end

local function fmt(n)
    if type(n) ~= 'number' or n ~= n or n == math.huge or n == -math.huge then return '0' end
    if math.abs(n) < 0.005 then return '0' end
    return string.format('%.2f', n)
end

local function bgr(c)
    c = tostring(c or 'FFFFFF')
    if #c ~= 6 then return 'FFFFFF' end
    return c:sub(5, 6) .. c:sub(3, 4) .. c:sub(1, 2)
end

local function esc(s)
    return (tostring(s or ''):gsub('\\', '\\\226\129\160'):gsub('{', '\\{'):gsub('}', '\\}'):gsub('[\r\n]+', '  '))
end

local function utf8_chars(s)
    local out = {}
    for ch in tostring(s or ''):gmatch('[%z\1-\127\194-\244][\128-\191]*') do out[#out + 1] = ch end
    return out
end

local function char_em(ch)
    if #ch > 1 then return 1.0 end
    if ch == ' ' then return 0.32 end
    if ch:match('[%u%d]') then return 0.60 end
    if ch:match('[ilI1%.,:;|!\']') then return 0.30 end
    return 0.54
end

local function fit_text(s, max_w, size)
    s = tostring(s or ''):gsub('[\r\n]+', '  '):gsub('^%s+', ''):gsub('%s+$', '')
    if max_w <= size then return '' end
    local w = 0
    local chars = utf8_chars(s)
    for _, ch in ipairs(chars) do w = w + char_em(ch) * size end
    if w <= max_w then return s end
    local out, acc, limit = {}, 0, max_w - size * 0.9
    for _, ch in ipairs(chars) do
        local cw = char_em(ch) * size
        if acc + cw > limit then break end
        acc = acc + cw
        out[#out + 1] = ch
    end
    return table.concat(out) .. '…'
end

local function rrect(w, h, r)
    r = clamp(r or 0, 0, math.min(w, h) * 0.5)
    if r < 0.5 then
        return string.format('m 0 0 l %s 0 %s %s 0 %s', fmt(w), fmt(w), fmt(h), fmt(h))
    end
    local k = r * 0.448
    return string.format(
        'm %s 0 l %s 0 b %s 0 %s %s %s %s l %s %s b %s %s %s %s %s %s l %s %s b %s %s 0 %s 0 %s l 0 %s b 0 %s %s 0 %s 0',
        fmt(r), fmt(w - r), fmt(w - k), fmt(w), fmt(k), fmt(w), fmt(r),
        fmt(w), fmt(h - r), fmt(w), fmt(h - k), fmt(w - k), fmt(h), fmt(w - r), fmt(h),
        fmt(r), fmt(h), fmt(k), fmt(h), fmt(h - k), fmt(h - r),
        fmt(r), fmt(k), fmt(k), fmt(r))
end

local function add_box(out, x, y, w, h, color, opts)
    if w <= 0 or h <= 0 then return end
    opts = opts or {}
    local border = opts.border or 0
    local fa = opts.alpha or 0
    local ba = opts.border_alpha or fa
    out[#out + 1] = string.format(
        '{\\an7\\pos(%s,%s)\\bord%s\\shad0\\blur%s\\1c&H%s&\\3c&H%s&\\1a&H%02X&\\3a&H%02X&\\p1}%s{\\p0}',
        fmt(x), fmt(y), fmt(border), fmt(opts.blur or 0),
        bgr(color), bgr(opts.border_color or color), fa, ba, rrect(w, h, opts.r or 0))
end

local function add_text(out, x, y, text, size, color, opts)
    opts = opts or {}
    out[#out + 1] = string.format(
        '{\\an%d\\pos(%s,%s)\\fn%s\\fs%s\\q2\\b%d\\bord0\\shad0\\1c&H%s&\\1a&H%02X&}%s',
        opts.an or 4, fmt(x), fmt(y), ui_font(), fmt(size), opts.bold and 1 or 0,
        bgr(color or C.text), clamp(opts.alpha or 0, 0, 255), esc(text))
end

local function fmt_clock(sec)
    sec = math.max(0, num(sec, 0))
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    if h > 0 then return string.format('%d:%02d:%04.1f', h, m, s) end
    return string.format('%02d:%04.1f', m, s)
end

local function format_delay_readout(delay_sec)
    local ms = round_ms(delay_sec)
    local sec = ms / 1000
    if ms == 0 then
        return '0.00s (0ms)', _t('已同步 · 0ms'), C.green
    elseif ms > 0 then
        return string.format('+%.2fs (+%dms)', sec, ms),
               _t('延后 {1}ms · 字幕更晚出现', ms), C.accent
    else
        return string.format('%.2fs (%dms)', sec, ms),
               _t('提前 {1}ms · 字幕更早出现', -ms), C.amber
    end
end

---------------------------------------------------------------- Pure-Lua Subtitle Parser & Shifter

local function parse_ts(str)
    if not str then return nil end
    str = str:match('^%s*(.-)%s*$')
    local h, m, s, frac = str:match('^(%d+):(%d+):(%d+)[%.,:](%d+)$')
    if not h then
        h = '0'
        m, s, frac = str:match('^(%d+):(%d+)[%.,](%d+)$')
    end
    if not m then
        h, m, s = str:match('^(%d+):(%d+):(%d+)$')
        frac = '0'
    end
    if not m then return nil end
    local ms = 0
    if #frac == 1 then ms = tonumber(frac) * 100
    elseif #frac == 2 then ms = tonumber(frac) * 10
    else ms = tonumber(frac:sub(1, 3)) or 0 end
    return (tonumber(h) or 0) * 3600 + (tonumber(m) or 0) * 60 + (tonumber(s) or 0) + ms / 1000
end

local function strip_cue_tags(text)
    local s = tostring(text or '')
    s = s:gsub('\\N', ' '):gsub('\\n', ' '):gsub('\\h', ' ')
    s = s:gsub('%b{}', ''):gsub('<[^>]+>', '')
    s = s:gsub('[\r\n]+', ' '):gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', '')
    return s
end

local function parse_subtitle_content(content, ext)
    if not content or content == '' then return {}, 'unknown' end
    content = content:gsub('^\239\187\191', ''):gsub('\r\n', '\n'):gsub('\r', '\n')
    ext = tostring(ext or ''):lower():gsub('^%.', '')
    local cues = {}

    local is_ass = (ext == 'ass' or ext == 'ssa')
        or (content:find('%[Events%]') ~= nil and content:find('Dialogue%s*:') ~= nil)

    if is_ass then
        local start_col, end_col, text_col, n_cols = 2, 3, 10, 10
        local in_events = false
        for line in (content .. '\n'):gmatch('(.-)\n') do
            local trimmed = line:match('^%s*(.-)%s*$')
            if trimmed:match('^%[.+%]$') then
                in_events = trimmed:lower() == '[events]'
            elseif in_events then
                if trimmed:lower():sub(1, 7) == 'format:' then
                    local idx = 0
                    for col in trimmed:sub(8):gmatch('[^,]+') do
                        idx = idx + 1
                        local c = col:match('^%s*(.-)%s*$'):lower()
                        if c == 'start' then start_col = idx
                        elseif c == 'end' then end_col = idx
                        elseif c == 'text' then text_col = idx end
                    end
                    if idx > 0 then n_cols = idx end
                elseif trimmed:lower():sub(1, 9) == 'dialogue:' then
                    local body = trimmed:sub(10):match('^%s*(.*)$')
                    local parts = {}
                    local pos = 1
                    for i = 1, n_cols - 1 do
                        local comma = body:find(',', pos, true)
                        if not comma then break end
                        parts[i] = body:sub(pos, comma - 1)
                        pos = comma + 1
                    end
                    parts[n_cols] = body:sub(pos)
                    local st = parse_ts(parts[start_col])
                    local en = parse_ts(parts[end_col])
                    local raw_text = parts[text_col] or ''
                    if st and en and not raw_text:find('\\p[1-9]') then
                        local clean = strip_cue_tags(raw_text)
                        if clean ~= '' then
                            cues[#cues + 1] = {start = st, ['end'] = math.max(st, en), text = clean}
                        end
                    end
                end
            end
        end
        table.sort(cues, function(a, b) return a.start < b.start end)
        return cues, ext == 'ssa' and 'ssa' or 'ass'
    end

    -- SRT / WebVTT parser
    local fmt_name = content:match('^%s*WEBVTT') and 'vtt' or (ext == 'vtt' and 'vtt' or 'srt')
    local lines = {}
    for line in (content .. '\n'):gmatch('(.-)\n') do lines[#lines + 1] = line end
    local i = 1
    while i <= #lines do
        local line = lines[i]
        local left, right = line:match('^%s*(.-)%s*%-%->%s*(.-)%s*$')
        if left and right then
            local st = parse_ts(left)
            local en = parse_ts(right:match('^(%S+)'))
            i = i + 1
            local buf = {}
            while i <= #lines and lines[i]:match('%S') do
                buf[#buf + 1] = lines[i]
                i = i + 1
            end
            if st and en then
                local clean = strip_cue_tags(table.concat(buf, ' '))
                if clean ~= '' then
                    cues[#cues + 1] = {start = st, ['end'] = math.max(st, en), text = clean}
                end
            end
        else
            i = i + 1
        end
    end
    table.sort(cues, function(a, b) return a.start < b.start end)
    return cues, fmt_name
end

-- Find prev / current / next cues at `video_time` with applied `delay`
-- In mpv: cue [start, end] appears at [start + delay, end + delay].
local function find_nearby_cues(cues, video_time, delay)
    if not cues or #cues == 0 then return nil, nil, nil end
    local sub_t = num(video_time, 0) - num(delay, 0)
    -- Binary search for last cue with start <= sub_t
    local lo, hi, idx = 1, #cues, 0
    while lo <= hi do
        local mid = math.floor((lo + hi) * 0.5)
        if cues[mid].start <= sub_t then
            idx = mid
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    local prev_c, curr_c, next_c
    if idx >= 1 then
        local c = cues[idx]
        if sub_t <= c['end'] + 0.05 then
            curr_c = c
            prev_c = idx > 1 and cues[idx - 1] or nil
            next_c = idx < #cues and cues[idx + 1] or nil
        else
            prev_c = c
            curr_c = nil
            next_c = idx < #cues and cues[idx + 1] or nil
        end
    else
        next_c = cues[1]
    end
    local function decorate(c)
        if not c then return nil end
        return {
            start = c.start,
            ['end'] = c['end'],
            shown_start = c.start + delay,
            shown_end = c['end'] + delay,
            text = c.text,
        }
    end
    return decorate(prev_c), decorate(curr_c), decorate(next_c)
end

---------------------------------------------------------------- Per-File Delay Memory

local function read_delay_memory()
    if not MEMORY_PATH or MEMORY_PATH == '' then return {} end
    local f = io.open(MEMORY_PATH, 'rb')
    if not f then return {} end
    local raw = f:read('*a')
    f:close()
    local data = raw and utils.parse_json(raw)
    return type(data) == 'table' and data or {}
end

local function write_delay_memory(tbl)
    if not MEMORY_PATH or MEMORY_PATH == '' then return false end
    local payload = utils.format_json(tbl)
    if not payload then return false end
    local ok,err=store.write(MEMORY_PATH,payload)
    if not ok then mp.msg.error(tostring(err)) end
    return ok
end

---------------------------------------------------------------- HUD State & Logic

local overlay = mp.create_osd_overlay and mp.create_osd_overlay('ass-events') or nil
if overlay then
    overlay.z = 24500 -- Above uosc/subtitles/PiP; below volume OSD (26000)
end

local S = {
    open = false,
    target = 'primary',      -- 'primary' | 'secondary'
    bound = false,
    hits = {},
    hover_id = nil,
    card = {x = 0, y = 0, w = 0, h = 0, rx = 1920, ry = 1080},
    cue_cache = {key = '', cues = {}, ext = ''},
    status_note = '',
    status_until = 0,
    tick_timer = nil,
}

local render, close_hud, open_hud

local function delay_prop()
    return S.target == 'secondary' and 'secondary-sub-delay' or 'sub-delay'
end

local function text_prop()
    return S.target == 'secondary' and 'secondary-sub-text' or 'sub-text'
end

local function lines_prop()
    return S.target == 'secondary' and 'secondary-sub-lines' or 'sub-lines'
end

local function active_track()
    return mp.get_property_native(S.target == 'secondary' and 'current-tracks/sub2' or 'current-tracks/sub')
end

local function current_delay()
    return round3(mp.get_property_number(delay_prop(), 0))
end

local function set_status(msg, duration)
    S.status_note = tostring(msg or '')
    S.status_until = mp.get_time() + (duration or 2.8)
end

local function get_cues_for_target()
    local track = active_track()
    if not track then return {}, '' end
    local ext_path = track['external-filename'] or ''
    local key = S.target .. ':' .. tostring(track.id) .. ':' .. ext_path
    if S.cue_cache.key == key and #S.cue_cache.cues > 0 then
        return S.cue_cache.cues, ext_path
    end

    local cues, ext = {}, ''
    if ext_path ~= '' and not ext_path:find('://', 1, true) then
        local f = io.open(ext_path, 'rb')
        if f then
            local raw = f:read(4 * 1024 * 1024)
            f:close()
            ext = (ext_path:match('%.([^%.\\/]+)$') or ''):lower()
            cues = parse_subtitle_content(raw, ext)
        end
    end
    -- Fallback to mpv's in-memory `sub-lines` / `secondary-sub-lines` (works for embedded MKV subs!)
    if #cues == 0 then
        local lines = mp.get_property_native(lines_prop())
        if type(lines) == 'table' and #lines > 0 then
            for _, ln in ipairs(lines) do
                local st = num(ln.start)
                local en = num(ln['end'] or ln.stop) or (st and st + 2)
                local txt = strip_cue_tags(ln.text or '')
                if st and txt ~= '' then
                    cues[#cues + 1] = {start = st, ['end'] = math.max(st, en or st), text = txt}
                end
            end
            table.sort(cues, function(a, b) return a.start < b.start end)
        end
    end
    S.cue_cache = {key = key, cues = cues, ext = ext}
    return cues, ext_path
end

local function publish_state(prev_c, curr_c, next_c, cue_count, ext_path)
    local delay = current_delay()
    local live_text = mp.get_property(text_prop()) or ''
    local can_save = ext_path ~= '' and not ext_path:find('://', 1, true)
        and ({srt = true, vtt = true, ass = true, ssa = true})[(ext_path:match('%.([^%.\\/]+)$') or ''):lower()] == true
    mp.set_property_native('user-data/vision/sub-delay-hud', {
        open = S.open == true,
        target = S.target,
        delay = delay,
        delay_ms = round_ms(delay),
        sub_text = live_text,
        prev_cue = prev_c,
        curr_cue = curr_c,
        next_cue = next_c,
        cue_count = cue_count or 0,
        external_path = ext_path or '',
        can_save = can_save,
        status_note = (mp.get_time() <= S.status_until) and S.status_note or '',
    })
end

local function nudge_delay(delta)
    delta = num(delta, 0)
    if delta == 0 then return current_delay() end
    local next_val = round3(clamp(current_delay() + delta, -600, 600))
    mp.set_property_number('file-local-options/'..delay_prop(), next_val)
    if S.open then render() end
    return next_val
end

local function reset_delay()
    mp.set_property_number('file-local-options/'..delay_prop(), 0)
    set_status(_t('已将时间偏移归零'), 2.0)
    if S.open then render() end
    return 0
end

local function switch_target(target)
    if target ~= 'primary' and target ~= 'secondary' then
        target = S.target == 'primary' and 'secondary' or 'primary'
    end
    if target == 'secondary' and not mp.get_property_native('current-tracks/sub2') then
        set_status(_t('当前未挂载副字幕轨，请在「双字幕同屏」中先选择副字幕'), 3.0)
        if S.open then render() end
        return false
    end
    S.target = target
    S.cue_cache.key = ''
    if S.open then render() end
    return true
end

local function seek_cue(dir)
    dir = tonumber(dir) or 1
    if S.target == 'secondary' then
        local ok = pcall(mp.commandv, 'sub-seek', tostring(dir), 'secondary')
        if not ok then
            -- Fallback using parsed cues
            local cues = get_cues_for_target()
            local prev_c, _, next_c = find_nearby_cues(cues, mp.get_property_number('time-pos', 0), current_delay())
            local target = dir < 0 and prev_c or next_c
            if target then mp.commandv('seek', tostring(math.max(0, target.shown_start)), 'absolute') end
        end
    else
        mp.commandv('sub-seek', tostring(dir))
    end
    if S.open then render() end
end

local function align_to_current_time()
    local time_pos = num(mp.get_property_number('time-pos'))
    if not time_pos then
        set_status(_t('无法读取当前播放时间'), 2.5)
        if S.open then render() end
        return nil
    end
    local cues = get_cues_for_target()
    local delay = current_delay()
    local prev_c, curr_c, next_c = find_nearby_cues(cues, time_pos, delay)
    -- Pick the upcoming cue if we are in a gap (most common: character just spoke, sub hasn't shown yet),
    -- else pick the currently active cue if it started slightly early, else the nearest previous cue.
    local chosen = next_c or curr_c or prev_c
    if curr_c and next_c then
        -- If current cue started very recently (< 1.5s ago), align current; otherwise pull next cue to now
        if math.abs(time_pos - curr_c.shown_start) <= math.abs(next_c.shown_start - time_pos) then
            chosen = curr_c
        else
            chosen = next_c
        end
    end
    if not chosen then
        -- Fallback to mpv's sub-start if available
        local sub_start = num(mp.get_property_number(S.target == 'secondary' and 'secondary-sub-start' or 'sub-start'))
        if sub_start then
            local raw_start = sub_start - delay
            local new_delay = round3(clamp(time_pos - raw_start, -600, 600))
            mp.set_property_number('file-local-options/'..delay_prop(), new_delay)
            set_status(_t('已对齐当前台词（{1}）', string.format('%+.2fs', new_delay)), 3.0)
            if S.open then render() end
            return new_delay
        end
        set_status(_t('未读取到可对齐的台词时间轴'), 3.0)
        if S.open then render() end
        return nil
    end
    local new_delay = round3(clamp(time_pos - chosen.start, -600, 600))
    mp.set_property_number('file-local-options/'..delay_prop(), new_delay)
    set_status(_t('已将「{1}」对齐至此刻（{2}）', fit_text(chosen.text, 240, 16), string.format('%+.2fs', new_delay)), 3.2)
    if S.open then render() end
    return new_delay
end

local function save_current_delay()
    local delay = current_delay()
    -- 主副轨偏移只写入播放器的影片记忆，不改写外挂字幕。
    local media = mp.get_property('path') or ''
    if media ~= '' then
        local mem = read_delay_memory()
        local rec = type(mem[media]) == 'table' and mem[media] or {}
        rec[S.target] = delay
        rec.updated_at = os.time()
        mem[media] = rec
        -- Keep memory file bounded to latest 300 media entries
        local keys = {}
        for k in pairs(mem) do keys[#keys + 1] = k end
        if #keys > 300 then
            table.sort(keys, function(a, b)
                return ((mem[a] and mem[a].updated_at) or 0) < ((mem[b] and mem[b].updated_at) or 0)
            end)
            for i = 1, #keys - 300 do mem[keys[i]] = nil end
        end
        if write_delay_memory(mem) then
            set_status(_t('已为本片记住 {1} 偏移（{2}），下次播放自动恢复',
                S.target == 'secondary' and _t('副字幕') or _t('主字幕'), string.format('%+.2fs', delay)), 3.5)
            if S.open then render() end
            return true, 'memory'
        end
    end
    set_status(_t('保存偏移失败，请检查文件写入权限'), 3.0)
    if S.open then render() end
    return false, 'error'
end

---------------------------------------------------------------- Hit-Testing & Pointer/Keyboard Input

local function get_osd_dims()
    if mp.get_osd_size then
        local ow, oh = mp.get_osd_size()
        if ow and oh and ow > 0 and oh > 0 then return ow, oh end
    end
    local d = mp.get_property_native('osd-dimensions')
    if type(d) == 'table' and (d.w or 0) > 0 and (d.h or 0) > 0 then return d.w, d.h end
    return 0, 0
end

local function cursor_in_overlay(pos)
    pos = pos or mp.get_property_native('mouse-pos')
    local ow, oh = get_osd_dims()
    if type(pos) ~= 'table' or ow <= 0 or oh <= 0 then return -1, -1 end
    local sx = (S.card.rx or 1920) / ow
    local sy = (S.card.ry or 1080) / oh
    return (num(pos.x, -100)) * sx, (num(pos.y, -100)) * sy
end

local function hit_at(cx, cy)
    for i = #S.hits, 1, -1 do
        local h = S.hits[i]
        if cx >= h.x and cx <= h.x + h.w and cy >= h.y and cy <= h.y + h.h then
            return h
        end
    end
    return nil
end

local function run_button(btn)
    if not btn then return end
    if btn.kind == 'close' then
        close_hud()
    elseif btn.kind == 'target' then
        switch_target(btn.value)
    elseif btn.kind == 'nudge' then
        nudge_delay(btn.value)
    elseif btn.kind == 'reset' then
        reset_delay()
    elseif btn.kind == 'seek' then
        seek_cue(btn.value)
    elseif btn.kind == 'align' then
        align_to_current_time()
    elseif btn.kind == 'save' then
        save_current_delay()
    end
end

local function handle_click(ev)
    if not S.open then return end
    if ev and ev.event == 'down' then return end
    local cx, cy = cursor_in_overlay()
    local h = hit_at(cx, cy)
    if h then
        run_button(h)
        return
    end
    -- Clicking outside the card closes the HUD gracefully
    local c = S.card
    if cx < c.x or cx > c.x + c.w or cy < c.y or cy > c.y + c.h then
        close_hud()
    end
end

local function bind_keys(on)
    if on == S.bound then return end
    S.bound = on
    local names = {
        'vsub_delay_esc', 'vsub_delay_mback', 'vsub_delay_gback', 'vsub_delay_left', 'vsub_delay_right',
        'vsub_delay_sleft', 'vsub_delay_sright', 'vsub_delay_aleft', 'vsub_delay_aright',
        'vsub_delay_zero', 'vsub_delay_bs', 'vsub_delay_tab',
        'vsub_delay_up', 'vsub_delay_down', 'vsub_delay_align', 'vsub_delay_enter',
        'vsub_delay_wup', 'vsub_delay_wdn', 'vsub_delay_click', 'vsub_delay_dbl',
    }
    if not on then
        for _, name in ipairs(names) do mp.remove_key_binding(name) end
        return
    end
    mp.add_forced_key_binding('ESC', 'vsub_delay_esc', function() close_hud() end)
    mp.add_forced_key_binding('MBTN_BACK', 'vsub_delay_mback', function() close_hud() end)
    mp.add_forced_key_binding('GO_BACK', 'vsub_delay_gback', function() close_hud() end)
    mp.add_forced_key_binding('LEFT', 'vsub_delay_left', function() nudge_delay(-0.1) end, {repeatable = true})
    mp.add_forced_key_binding('RIGHT', 'vsub_delay_right', function() nudge_delay(0.1) end, {repeatable = true})
    mp.add_forced_key_binding('Shift+LEFT', 'vsub_delay_sleft', function() nudge_delay(-0.5) end, {repeatable = true})
    mp.add_forced_key_binding('Shift+RIGHT', 'vsub_delay_sright', function() nudge_delay(0.5) end, {repeatable = true})
    mp.add_forced_key_binding('Alt+LEFT', 'vsub_delay_aleft', function() nudge_delay(-0.05) end, {repeatable = true})
    mp.add_forced_key_binding('Alt+RIGHT', 'vsub_delay_aright', function() nudge_delay(0.05) end, {repeatable = true})
    mp.add_forced_key_binding('0', 'vsub_delay_zero', function() reset_delay() end)
    mp.add_forced_key_binding('BS', 'vsub_delay_bs', function() reset_delay() end)
    mp.add_forced_key_binding('TAB', 'vsub_delay_tab', function() switch_target() end)
    mp.add_forced_key_binding('UP', 'vsub_delay_up', function() seek_cue(-1) end, {repeatable = true})
    mp.add_forced_key_binding('DOWN', 'vsub_delay_down', function() seek_cue(1) end, {repeatable = true})
    mp.add_forced_key_binding('a', 'vsub_delay_align', function() align_to_current_time() end)
    mp.add_forced_key_binding('ENTER', 'vsub_delay_enter', function() align_to_current_time() end)
    mp.add_forced_key_binding('WHEEL_UP', 'vsub_delay_wup', function() nudge_delay(0.05) end, {repeatable = true})
    mp.add_forced_key_binding('WHEEL_DOWN', 'vsub_delay_wdn', function() nudge_delay(-0.05) end, {repeatable = true})
    mp.add_forced_key_binding('MBTN_LEFT', 'vsub_delay_click', handle_click, {complex = true})
    mp.add_forced_key_binding('MBTN_LEFT_DBL', 'vsub_delay_dbl', function() handle_click({event = 'up'}) end)
end

---------------------------------------------------------------- Sleek Frosted-Glass Renderer

render = function()
    if not S.open then return end
    local cues, ext_path = get_cues_for_target()
    local delay = current_delay()
    local time_pos = num(mp.get_property_number('time-pos'), 0)
    local prev_c, curr_c, next_c = find_nearby_cues(cues, time_pos, delay)
    publish_state(prev_c, curr_c, next_c, #cues, ext_path)

    local ow, oh = get_osd_dims()
    if ow <= 0 or oh <= 0 or not overlay then return end

    local ry = 1080
    local rx = math.max(960, math.floor(ry * ow / oh + 0.5))
    local cw = math.min(880, rx - 48)
    local ch = 304
    local cx = math.floor((rx - cw) * 0.5 + 0.5)
    local sub_pos = num(mp.get_property_number('sub-pos'), 100)
    -- Position safely above bottom subtitles (y ≈ 920..1060) & uosc controls, and clear of center faces.
    -- If user pushed primary subtitles high up (< 72), move HUD to upper safe band (y = 110).
    local cy = sub_pos < 72 and 110 or 588
    S.card = {x = cx, y = cy, w = cw, h = ch, rx = rx, ry = ry}
    S.hits = {}

    local mx, my = cursor_in_overlay()
    local out = {}
    local pad = 20

    local function register_btn(id, x, y, w, h, kind, value)
        local hovered = mx >= x and mx <= x + w and my >= y and my <= y + h
        S.hits[#S.hits + 1] = {id = id, x = x, y = y, w = w, h = h, kind = kind, value = value}
        return hovered
    end

    -- Ambient shadow + frosted dark slate panel + top sheen
    add_box(out, cx - 4, cy + 8, cw + 8, ch + 4, C.black, {r = 22, alpha = 0x8C, blur = 22})
    add_box(out, cx, cy, cw, ch, C.bg, {
        r = 18, alpha = 0x16, border = 1.4, border_color = C.rim, border_alpha = 0x70,
    })
    add_box(out, cx + 28, cy + 1.5, cw - 56, 1.5, C.sheen, {r = 0.75, alpha = 0xDB})

    -- Header row: title + target pill tabs + close button
    local hy = cy + 14
    add_text(out, cx + pad, hy + 15, _t('字幕时间轴微调'), 20, C.text, {an = 4, bold = true})

    local has_sec = mp.get_property_native('current-tracks/sub2') ~= nil
    local tab_w, tab_h, tab_gap = 92, 30, 8
    local close_d = 30
    local close_x = cx + cw - pad - close_d
    local tab2_x = close_x - 14 - tab_w
    local tab1_x = tab2_x - tab_gap - tab_w

    local h_pri = register_btn('tab-primary', tab1_x, hy, tab_w, tab_h, 'target', 'primary')
    local pri_on = S.target == 'primary'
    add_box(out, tab1_x, hy, tab_w, tab_h, pri_on and C.btn_active or (h_pri and C.btn_hover or C.btn), {
        r = 15, alpha = 0x14, border = pri_on and 1.2 or 0.8,
        border_color = pri_on and C.rim_active or C.rim, border_alpha = pri_on and 0x28 or 0x99,
    })
    add_text(out, tab1_x + tab_w * 0.5, hy + tab_h * 0.5, _t('主字幕'), 15, pri_on and C.accent or C.soft,
        {an = 5, bold = pri_on})

    local h_sec = register_btn('tab-secondary', tab2_x, hy, tab_w, tab_h, 'target', 'secondary')
    local sec_on = S.target == 'secondary'
    add_box(out, tab2_x, hy, tab_w, tab_h, sec_on and C.btn_active or (h_sec and C.btn_hover or C.btn), {
        r = 15, alpha = has_sec and 0x14 or 0x55, border = sec_on and 1.2 or 0.8,
        border_color = sec_on and C.rim_active or C.rim, border_alpha = sec_on and 0x28 or 0xAA,
    })
    add_text(out, tab2_x + tab_w * 0.5, hy + tab_h * 0.5, _t('副字幕'), 15,
        sec_on and C.accent or (has_sec and C.soft or C.dim), {an = 5, bold = sec_on})

    local h_close = register_btn('close', close_x, hy, close_d, close_d, 'close', nil)
    add_box(out, close_x, hy, close_d, close_d, h_close and C.btn_danger_hover or C.btn, {
        r = 15, alpha = 0x1A,
    })
    add_text(out, close_x + close_d * 0.5, hy + close_d * 0.5, '×', 20, C.text, {an = 5, bold = true})

    -- Prominent delay readout + signed mini ruler bar
    local ry_read = cy + 56
    local big_label, dir_label, accent_color = format_delay_readout(delay)
    add_text(out, cx + pad, ry_read + 16, big_label, 28, accent_color, {an = 4, bold = true})
    add_text(out, cx + cw - pad, ry_read + 16, dir_label, 15, C.soft, {an = 6})

    -- Signed gauge (-5s .. +5s visual reference around 0 center tick)
    local gx, gy, gw, gh = cx + pad, ry_read + 38, cw - pad * 2, 5
    add_box(out, gx, gy, gw, gh, '24374A', {r = 2.5, alpha = 0x20})
    local mid_x = gx + gw * 0.5
    add_box(out, mid_x - 1, gy - 3, 2, gh + 6, C.soft, {r = 1, alpha = 0x55})
    local frac = clamp(delay / 5.0, -1, 1)
    if math.abs(frac) > 0.005 then
        local span = math.abs(frac) * (gw * 0.5)
        local fx = frac >= 0 and mid_x or (mid_x - span)
        add_box(out, fx, gy, math.max(4, span), gh, accent_color, {r = 2.5, alpha = 0x10})
    end

    -- Recessed live cue preview panel (prev / current / next + fallback to live sub-text)
    local wx, wy, ww, wh = cx + pad, gy + 14, cw - pad * 2, 92
    add_box(out, wx, wy, ww, wh, C.well, {
        r = 12, alpha = 0x14, border = 1, border_color = '283D52', border_alpha = 0x60,
    })

    local live_sub = (mp.get_property(text_prop()) or ''):gsub('[\r\n]+', '  '):gsub('^%s+', ''):gsub('%s+$', '')
    local row_h = 26
    local ts_col = 148
    local text_max = ww - ts_col - 26

    -- Row 1: Previous cue
    local r1_y = wy + 17
    if prev_c then
        add_text(out, wx + 12, r1_y, _t('上一句  {1}', fmt_clock(prev_c.shown_start)), 14, C.dim, {an = 4})
        add_text(out, wx + ts_col, r1_y, fit_text(prev_c.text, text_max, 15), 15, C.muted, {an = 4})
    else
        add_text(out, wx + 12, r1_y, _t('上一句'), 14, C.dim, {an = 4})
        add_text(out, wx + ts_col, r1_y, _t('—'), 14, C.dim, {an = 4})
    end

    -- Row 2: Current cue (highlighted pill)
    local r2_y = wy + 17 + row_h
    add_box(out, wx + 6, wy + 31, ww - 12, 28, '1A3245', {r = 7, alpha = (curr_c or live_sub ~= '') and 0x26 or 0x70})
    if live_sub ~= '' then
        local ts_str = curr_c and fmt_clock(curr_c.shown_start) or fmt_clock(time_pos)
        add_text(out, wx + 12, r2_y, _t('● 当前  {1}', ts_str), 14, C.accent, {an = 4, bold = true})
        add_text(out, wx + ts_col, r2_y, fit_text(live_sub, text_max, 16), 16, C.text, {an = 4, bold = true})
    elseif curr_c then
        add_text(out, wx + 12, r2_y, _t('● 当前  {1}', fmt_clock(curr_c.shown_start)), 14, C.accent, {an = 4, bold = true})
        add_text(out, wx + ts_col, r2_y, fit_text(curr_c.text, text_max, 16), 16, C.text, {an = 4, bold = true})
    else
        add_text(out, wx + 12, r2_y, _t('○ 当前  {1}', fmt_clock(time_pos)), 14, C.muted, {an = 4})
        local empty_hint = active_track() and _t('（当前处于台词间隙）') or _t('（当前未加载字幕轨）')
        add_text(out, wx + ts_col, r2_y, empty_hint, 15, C.dim, {an = 4})
    end

    -- Row 3: Next cue
    local r3_y = wy + 17 + row_h * 2
    if next_c then
        local eta = next_c.shown_start - time_pos
        local eta_str = eta >= 0 and string.format('+%.1fs', eta) or string.format('%.1fs', eta)
        add_text(out, wx + 12, r3_y, _t('下一句  {1}', eta_str), 14, C.soft, {an = 4})
        add_text(out, wx + ts_col, r3_y, fit_text(next_c.text, text_max, 15), 15, C.soft, {an = 4})
    else
        add_text(out, wx + 12, r3_y, _t('下一句'), 14, C.dim, {an = 4})
        add_text(out, wx + ts_col, r3_y, _t('（已到字幕末尾或暂无后续台词）'), 14, C.dim, {an = 4})
    end

    -- Button Row 1: Nudge buttons + Reset
    local row1_y = wy + wh + 12
    local btn_h = 34
    local gap = 6
    local nudges = {
        {id = 'n-1000', label = '-1.0s', kind = 'nudge', value = -1.0,  w = 1},
        {id = 'n-500',  label = '-0.5s', kind = 'nudge', value = -0.5,  w = 1},
        {id = 'n-100',  label = '-0.1s', kind = 'nudge', value = -0.1,  w = 1},
        {id = 'n-50',   label = '-0.05s',kind = 'nudge', value = -0.05, w = 1.08},
        {id = 'reset',  label = _t('归零 0s'), kind = 'reset', value = 0, w = 1.24},
        {id = 'p50',    label = '+0.05s',kind = 'nudge', value = 0.05,  w = 1.08},
        {id = 'p100',   label = '+0.1s', kind = 'nudge', value = 0.1,   w = 1},
        {id = 'p500',   label = '+0.5s', kind = 'nudge', value = 0.5,   w = 1},
        {id = 'p1000',  label = '+1.0s', kind = 'nudge', value = 1.0,   w = 1},
    }
    local sum_w = 0
    for _, b in ipairs(nudges) do sum_w = sum_w + b.w end
    local usable_w = ww - gap * (#nudges - 1)
    local bx = wx
    for _, b in ipairs(nudges) do
        local bw = usable_w * (b.w / sum_w)
        local hov = register_btn(b.id, bx, row1_y, bw, btn_h, b.kind, b.value)
        local is_reset = b.kind == 'reset'
        local bg_c = hov and C.btn_hover or (is_reset and C.btn_active or C.btn)
        local txt_c = is_reset and C.accent or (b.value < 0 and C.amber or C.text)
        add_box(out, bx, row1_y, bw, btn_h, bg_c, {
            r = 8, alpha = 0x16, border = hov and 1.2 or 0.8,
            border_color = hov and C.rim_active or (is_reset and C.rim_active or C.rim),
            border_alpha = hov and 0x20 or 0x99,
        })
        add_text(out, bx + bw * 0.5, row1_y + btn_h * 0.5, b.label, 15, txt_c, {an = 5, bold = is_reset or hov})
        bx = bx + bw + gap
    end

    -- Button Row 2: Seek prev/next + Align to now + Save offset
    local row2_y = row1_y + btn_h + 8
    local actions = {
        {id = 'seek-prev', label = _t('⏮ 上一句'),       kind = 'seek',  value = -1,  w = 1.0},
        {id = 'seek-next', label = _t('⏭ 下一句'),       kind = 'seek',  value = 1,   w = 1.0},
        {id = 'align-now', label = _t('◎ 对齐此刻台词'),  kind = 'align', value = 0,   w = 1.55, accent = true},
        {id = 'save',      label = _t('💾 保存偏移'),     kind = 'save',  value = 0,   w = 1.2},
    }
    local sum_a = 0
    for _, b in ipairs(actions) do sum_a = sum_a + b.w end
    local usable_a = ww - gap * (#actions - 1)
    local ax = wx
    for _, b in ipairs(actions) do
        local bw = usable_a * (b.w / sum_a)
        local hov = register_btn(b.id, ax, row2_y, bw, btn_h, b.kind, b.value)
        local bg_c = hov and C.btn_hover or (b.accent and C.btn_active or C.btn)
        add_box(out, ax, row2_y, bw, btn_h, bg_c, {
            r = 8, alpha = 0x14, border = (hov or b.accent) and 1.1 or 0.8,
            border_color = (hov or b.accent) and C.rim_active or C.rim,
            border_alpha = hov and 0x18 or 0x85,
        })
        add_text(out, ax + bw * 0.5, row2_y + btn_h * 0.5, b.label, 15,
            b.accent and C.accent or C.text, {an = 5, bold = b.accent or hov})
        ax = ax + bw + gap
    end

    -- Footer status / shortcut legend
    local foot_y = cy + ch - 13
    local note = (mp.get_time() <= S.status_until) and S.status_note or ''
    if note ~= '' then
        add_text(out, cx + cw * 0.5, foot_y, fit_text(note, cw - pad * 2, 14), 14, C.green, {an = 5, bold = true})
    else
        add_text(out, cx + cw * 0.5, foot_y,
            _t('←/→ ±0.1s · Shift ±0.5s · Alt ±0.05s · 滚轮微调 · Tab 切主/副 · 0 归零 · Esc 关闭'),
            13, C.muted, {an = 5})
    end

    overlay.res_x = rx
    overlay.res_y = ry
    overlay.data = table.concat(out, '\n')
    overlay:update()
end

---------------------------------------------------------------- Open / Close Lifecycle

local function on_mouse(_, pos)
    if not S.open then return end
    local cx, cy = cursor_in_overlay(pos)
    local h = hit_at(cx, cy)
    local next_id = h and h.id or nil
    if next_id ~= S.hover_id then
        S.hover_id = next_id
        render()
    end
end

local function sync_mouse(on)
    on = on == true
    if on == (S.mouse_observed == true) then return end
    S.mouse_observed = on
    if on then mp.observe_property('mouse-pos', 'native', on_mouse)
    else mp.unobserve_property(on_mouse) end
end

open_hud = function(initial_target)
    if initial_target == 'primary' or initial_target == 'secondary' then
        if initial_target == 'secondary' and mp.get_property_native('current-tracks/sub2') then
            S.target = 'secondary'
        else
            S.target = 'primary'
        end
    end
    S.open = true
    S.cue_cache.key = ''
    local self_name = (mp.get_script_name and mp.get_script_name()) or 'vision_sub_delay'
    mp.set_property_native('user-data/vision/overlay', self_name)
    bind_keys(true)
    sync_mouse(true)
    if not S.tick_timer then
        S.tick_timer = mp.add_periodic_timer(0.15, function()
            if S.open then render() end
        end)
    else
        S.tick_timer:resume()
    end
    render()
end

close_hud = function()
    if not S.open then return end
    S.open = false
    sync_mouse(false)
    bind_keys(false)
    local self_name = (mp.get_script_name and mp.get_script_name()) or 'vision_sub_delay'
    if mp.get_property_native('user-data/vision/overlay') == self_name then
        mp.set_property_native('user-data/vision/overlay', nil)
    end
    if S.tick_timer then S.tick_timer:kill(); S.tick_timer = nil end
    S.hits = {}
    if overlay then overlay:remove() end
    publish_state(nil, nil, nil, 0, '')
end

mp.register_script_message('overlay-back', function() close_hud() end)

local function toggle_hud(target)
    if S.open then close_hud() else open_hud(target) end
end

---------------------------------------------------------------- Observers, Messages & Bindings

mp.observe_property('sub-delay', 'number', function() if S.open and S.target == 'primary' then render() end end)
mp.observe_property('secondary-sub-delay', 'number', function() if S.open and S.target == 'secondary' then render() end end)
mp.observe_property('sub-text', 'string', function() if S.open and S.target == 'primary' then render() end end)
mp.observe_property('secondary-sub-text', 'string', function() if S.open and S.target == 'secondary' then render() end end)
mp.observe_property('current-tracks/sub', 'native', function()
    S.cue_cache.key = ''
    if S.open then render() end
end)
mp.observe_property('current-tracks/sub2', 'native', function()
    S.cue_cache.key = ''
    if S.open then render() end
end)
mp.observe_property('osd-dimensions', 'native', function() if S.open then render() end end)
mp.register_event('shutdown', function() close_hud(); sync_mouse(false) end)

mp.register_event('file-loaded', function()
    S.cue_cache.key = ''
    local media = mp.get_property('path') or ''
    if media ~= '' then
        local mem = read_delay_memory()
        local rec = mem[media]
        if type(rec) == 'table' then
            if type(rec.primary) == 'number' and math.abs(rec.primary) >= 0.001 then
                pcall(mp.set_property_number, 'file-local-options/sub-delay', rec.primary)
            end
            if type(rec.secondary) == 'number' and math.abs(rec.secondary) >= 0.001 then
                pcall(mp.set_property_number, 'file-local-options/secondary-sub-delay', rec.secondary)
            end
        end
    end
    if S.open then render() end
end)

mp.register_event('end-file', function()
    S.cue_cache.key = ''
    close_hud()
end)

mp.register_script_message('vision-sub-delay-toggle', function(target) toggle_hud(target) end)
mp.register_script_message('vision-sub-delay-open', function(target) open_hud(target) end)
mp.register_script_message('vision-sub-delay-close', function() close_hud() end)

mp.register_script_message('toggle', function(target) toggle_hud(target) end)
mp.register_script_message('open', function(target) open_hud(target) end)
mp.register_script_message('close', function() close_hud() end)
mp.register_script_message('nudge', function(delta) nudge_delay(delta) end)
mp.register_script_message('reset', function() reset_delay() end)
mp.register_script_message('align', function() align_to_current_time() end)
mp.register_script_message('target', function(t) switch_target(t) end)
mp.register_script_message('save', function() save_current_delay() end)
mp.register_script_message('seek', function(d) seek_cue(d) end)

mp.add_key_binding(nil, 'toggle', function() toggle_hud() end)
mp.add_key_binding(nil, 'open', function() open_hud() end)
mp.add_key_binding(nil, 'close', function() close_hud() end)

local i18n = rawget(_G, '_t')
if type(i18n) == 'table' and i18n.on_change then
    i18n.on_change(function() if S.open then render() end end)
end

publish_state(nil, nil, nil, 0, '')
