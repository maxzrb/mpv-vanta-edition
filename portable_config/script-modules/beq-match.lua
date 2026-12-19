--[[
  * beq-match.lua - BEQ 片库的匹配、检索与作者选择
  *
  * 纯计算模块，不依赖 mpv，可在 LuaJIT 下单独回归。负责把“正在播放的文件 + 当前音轨”
  * 与本地 BEQ 目录条目对齐：优先用文件名/界面里的 TMDB 编号，其次用片名与年份，
  * 再按音轨编码族和声道数打分，最后按作者优先级挑选一条。
]]

local M = {}

-- 技术标记词，仅用于清洗片名，不参与匹配
local STOP = {}
for _, w in ipairs({
    '2160p', '1080p', '1080i', '720p', '576p', '480p', 'uhd', '4k', '8k', 'hdr', 'hdr10',
    'hdr10+', 'dv', 'dovi', 'sdr', 'hlg', 'web', 'webdl', 'webrip', 'web-dl', 'web-rip',
    'bluray', 'blu-ray', 'bdrip', 'brrip', 'bdremux', 'remux', 'x264', 'x265', 'h264', 'h265',
    'hevc', 'avc', 'av1', '10bit', '8bit', '12bit', 'aac', 'ac3', 'eac3', 'ddp', 'dd+',
    'truehd', 'atmos', 'dts', 'dtshd', 'dts-hd', 'dtsx', 'dts:x', 'flac', 'proper', 'repack',
    'internal', 'complete', 'limited', 'ntsc', 'pal', '50fps', '60fps', '24fps', '23.976',
    '5.1', '7.1', '2.0', '1.0', '3.0', '6.1',
}) do STOP[w] = true end

-- 片名归一化：小写、去括号标签、去技术词、去标点、合并空白
function M.norm_title(s)
    s = tostring(s or '')
    -- 去掉明显的文件扩展名
    s = s:gsub('%.%a%a%a?%a?$', '')
    -- 去掉方括号/圆括号/花括号内容（多为发布组、技术参数）
    s = s:gsub('%b[]', ' ')
    s = s:gsub('%b()', ' ')
    s = s:gsub('%b{}', ' ')
    s = s:lower()
    s = s:gsub('&', ' and ')
    s = s:gsub('[\194\160]', ' ')      -- 不换行空格
    s = s:gsub('[%._%-]', ' ')
    s = s:gsub('[%p]', ' ')
    local parts = {}
    for tok in s:gmatch('%S+') do
        if not STOP[tok] and not tok:match('^%d%d%d%d$') then
            parts[#parts + 1] = tok
        end
    end
    local out = table.concat(parts, ' ')
    return (out:gsub('%s+', ' '):gsub('^%s+', ''):gsub('%s+$', ''))
end

-- 从文件名提取年份（1900–2099）
function M.parse_year(s)
    local y = tostring(s or ''):match('[(%[]?(19%d%d)%)%]]?')
    if not y then y = tostring(s or ''):match('[%._ %-](19%d%d)[%._ %-]') end
    if not y then
        local y2 = tostring(s or ''):match('[(%[]?(20%d%d)%)%]]?')
        if y2 then y = y2 end
    end
    if not y then y = tostring(s or ''):match('[%._ %-](20%d%d)[%._ %-]') end
    return y and tonumber(y) or nil
end

-- 从文件名/字符串提取 TMDB 编号，支持 {tmdb-123}、[tmdb=123]、.tmdb.123.、tmdb123、链接
function M.parse_tmdb(s)
    s = tostring(s or '')
    local pats = {
        'tmdb[%-_%.:= ]*[(%[]?(%d%d%d+)',
        'themoviedb%.org/[%a]+/(%d%d%d+)',
        '{[%w%-_%.]*tmdb[%w%-_%.=]*(%d%d%d+)',
        '%[tmdb[=%s]*(%d%d%d+)%]',
    }
    for _, p in ipairs(pats) do
        local v = s:lower():match(p)
        if v then return tostring(v) end
    end
    return nil
end

-- 基本的中英文件名 → 媒体信息
function M.media_from_path(path, media_title)
    local name = tostring(path or '')
    name = name:gsub('^.*[/\\]', '')
    name = name:gsub('%.[%w]+$', '')
    local tmdb = M.parse_tmdb(name) or M.parse_tmdb(media_title)
    -- 标题优先用文件名清洗结果；界面标题更干净时（无技术词）优先用界面标题
    local by_file = M.norm_title(name)
    local by_ui = M.norm_title(media_title)
    local title = by_file
    if by_ui ~= '' and (#by_ui >= #by_file or by_file == '') then title = by_ui end
    if title == '' then title = by_file end
    return {
        title = title,
        year = M.parse_year(name) or M.parse_year(media_title),
        tmdb = tmdb,
        edition = M.parse_edition(name),
        season = M.parse_season(name),
        episode = M.parse_episode(name),
    }
end

-- 版本标记（导演剪辑/加长/未分级等）
function M.parse_edition(s)
    local low = tostring(s or ''):lower()
    local map = {
        ['director\'s cut'] = "director's cut", ['directors cut'] = "director's cut",
        ['extended'] = 'extended', ['unrated'] = 'unrated', ['imax'] = 'imax',
        ['theatrical'] = 'theatrical', ['final cut'] = 'final cut', ['remastered'] = 'remastered',
    }
    for k, v in pairs(map) do
        if low:find(k, 1, true) then return v end
    end
    return ''
end

function M.parse_season(s)
    return tonumber(tostring(s or ''):lower():match('s(%d%d?)e%d')) or
        tonumber(tostring(s or ''):lower():match('season[%._ ]?(%d%d?)'))
end

function M.parse_episode(s)
    return tonumber(tostring(s or ''):lower():match('s%d%d?e(%d%d?)')) or
        tonumber(tostring(s or ''):lower():match('episode[%._ ]?(%d%d?)'))
end

-- 目录音轨字符串 → 编码族 + 声道（如 "DD+ Atmos" → eac3+atmos, nil）
function M.audio_of(s)
    local t = tostring(s or ''):lower()
    local fam = 'other'
    if t:find('dd+ atmos', 1, true) or (t:find('dd+', 1, true) and t:find('atmos', 1, true)) then
        fam = 'eac3+atmos'
    elseif t:find('atmos', 1, true) then
        fam = 'truehd+atmos'
    elseif t:find('dd+', 1, true) or t:find('eac3', 1, true) or t:find('ddp', 1, true) then
        fam = 'eac3'
    elseif t:find('truehd', 1, true) then
        fam = 'truehd'
    elseif t:find('dts-x', 1, true) or t:find('dtsx', 1, true) or t:find('dts:x', 1, true) then
        fam = 'dtsx'
    elseif t:find('dts-hd', 1, true) or t:find('dts hd', 1, true) then
        fam = 'dtshd'
    elseif t:find('dts', 1, true) then
        fam = 'dts'
    elseif t:find('lpcm', 1, true) or t:find('pcm', 1, true) then
        fam = 'pcm'
    elseif t:find('aac', 1, true) then
        fam = 'aac'
    elseif t:find('dd', 1, true) or t:find('ac3', 1, true) or t:find('dolby digital', 1, true) then
        fam = 'ac3'
    end
    local ch = t:match('(%d%.%d)')
    return fam, ch
end

-- mpv 当前音轨 → 编码族 + 声道
function M.track_desc(track, ap)
    track = type(track) == 'table' and track or {}
    ap = type(ap) == 'table' and ap or {}
    local codec = tostring(track.codec or ''):lower()
    local prof = tostring(track['codec-profile'] or ''):lower()
    local title = tostring(track.title or ''):lower()
    local hay = codec .. ' ' .. prof .. ' ' .. title
    local atmos = hay:find('atmos', 1, true) ~= nil
    local fam
    if codec == 'truehd' then
        fam = atmos and 'truehd+atmos' or 'truehd'
    elseif codec == 'eac3' then
        fam = atmos and 'eac3+atmos' or 'eac3'
    elseif codec == 'ac3' then
        fam = 'ac3'
    elseif codec == 'dts' or codec == 'dca' then
        if hay:find('dts:x', 1, true) or hay:find('dtsx', 1, true) then fam = 'dtsx'
        elseif hay:find('ma', 1, true) or hay:find('hd', 1, true) then fam = 'dtshd'
        else fam = 'dts' end
    elseif codec:find('pcm', 1, true) or codec:find('lpcm', 1, true) then
        fam = 'pcm'
    elseif codec == 'aac' then
        fam = 'aac'
    else
        fam = 'other'
    end
    local cc = tonumber(track['demux-channel-count']) or tonumber(ap['channel-count'])
    local ch
    if cc == 1 then ch = '1.0'
    elseif cc == 2 then ch = '2.0'
    elseif cc == 6 then ch = '5.1'
    elseif cc == 7 then ch = '6.1'
    elseif cc == 8 then ch = '7.1'
    end
    return { family = fam, channel = ch, atmos = atmos, codec = codec, count = cc }
end

-- 单条目录音轨与当前音轨的匹配度
local function audio_score(audio_type, tdesc)
    local fam, ch = M.audio_of(audio_type)
    if fam == 'other' then return 0, 'diff' end
    local family_ok = (fam == tdesc.family)
    -- Atmos 与 TrueHD/DD+ 基础层视为同一族系的可接受变体
    if not family_ok then
        local base_fam = fam:gsub('%+atmos$', '')
        local base_t = (tdesc.family or ''):gsub('%+atmos$', '')
        family_ok = (base_fam == base_t) and (fam:find('atmos') or (tdesc.family or ''):find('atmos'))
    end
    local both_ch = (ch ~= nil and tdesc.channel ~= nil)
    local channel_ok = both_ch and ch == tdesc.channel
    -- 编码族一致且声道同等（或某一方未标注声道，如 "Atmos"/"DD+"）视为一致
    if family_ok and channel_ok then return 10, 'exact' end
    if family_ok and (ch == nil or tdesc.channel == nil) then return 9, 'exact' end
    if family_ok and both_ch then return 6, 'close' end
    if (not family_ok) and channel_ok and tdesc.family == 'other' then return 2, 'close' end
    return -6, 'diff'
end

-- 版本是否一致：两边都有值且不同才算不同
local function edition_ok(media_ed, entry_ed)
    local a = tostring(media_ed or ''):lower()
    local b = tostring(entry_ed or ''):lower()
    if a == '' or b == '' then return true end
    return a == b
end

local DEFAULT_AUTHOR_PRIORITY = { 'aron7awol', 'mobe1969', 't1g8rsfan' }

local function author_rank(author, priority)
    for i, a in ipairs(priority) do
        if a == author then return i end
    end
    return #priority + 1
end

-- 在候选中挑选：可指定作者，否则按优先级与分数
local function choose_one(candidates, opts)
    if #candidates == 0 then return nil end
    local priority = opts.author_priority or DEFAULT_AUTHOR_PRIORITY
    table.sort(candidates, function(x, y)
        if x.score ~= y.score then return x.score > y.score end
        local rx = author_rank(x.entry.a, priority)
        local ry = author_rank(y.entry.a, priority)
        if rx ~= ry then return rx < ry end
        local fx = #(x.entry.f or {})
        local fy = #(y.entry.f or {})
        if fx ~= fy then return fx > fy end
        return tostring(x.entry.id) < tostring(y.entry.id)
    end)
    if opts.preferred_author and opts.preferred_author ~= '' then
        for _, c in ipairs(candidates) do
            if c.entry.a == opts.preferred_author then return c end
        end
    end
    return candidates[1]
end

-- 解析并排序某部片子的所有候选条目
-- entries: 紧凑条目数组；media: {title,year,tmdb,edition,season,episode}
-- track: mpv 音轨描述 {family,channel,...}
function M.resolve(entries, media, track, opts)
    opts = opts or {}
    track = track or { family = 'other' }
    local want_title = M.norm_title(media.title)
    local want_tmdb = media.tmdb and tostring(media.tmdb) or ''
    local want_year = tonumber(media.year)

    local pool = {}
    for _, e in ipairs(entries or {}) do
        local basis = nil
        if opts.manual then
            basis = 'manual'
        elseif want_tmdb ~= '' and tostring(e.tmdb or '') == want_tmdb then
            basis = 'tmdb'
        else
            local et = M.norm_title(e.t)
            if want_title ~= '' and et == want_title then
                basis = 'title'
            elseif want_title ~= '' and #want_title >= 3 and
                (et:find(want_title, 1, true) or want_title:find(et, 1, true)) then
                basis = 'fuzzy'
            end
        end
        if basis then pool[#pool + 1] = { entry = e, basis = basis } end
    end

    local candidates = {}
    for _, item in ipairs(pool) do
        local e = item.entry
        local score = (item.basis == 'manual') and 50
            or (item.basis == 'tmdb') and 100
            or (item.basis == 'title') and 30 or 12
        local differs = {}
        -- 年份
        local ey = tonumber(e.y)
        if want_year and ey then
            if ey == want_year then score = score + 8
            elseif math.abs(ey - want_year) <= 1 then score = score + 2
            else score = score - 3 end
        end
        -- 音轨
        local best_audio, best_match, best_as = nil, 'diff', -1000
        for _, at in ipairs(e.at or {}) do
            local sc, mt = audio_score(at, track)
            if sc > best_as then best_as, best_match, best_audio = sc, mt, at end
        end
        score = score + best_as
        -- 剧集季/集
        if media.season and tonumber(e.se) then
            if tonumber(e.se) == tonumber(media.season) then score = score + 3 else score = score - 2 end
        end
        -- 版本
        local ed_ok = edition_ok(media.edition, e.ed)
        if media.edition and media.edition ~= '' and e.ed and e.ed ~= '' then
            score = score + (ed_ok and 2 or -1)
            if not ed_ok then differs[#differs + 1] = '版本 ' .. tostring(e.ed) end
        end
        if best_match ~= 'exact' and best_audio then differs[#differs + 1] = '音轨 ' .. best_audio end
        candidates[#candidates + 1] = {
            entry = e, basis = item.basis, score = score,
            audio = best_audio, match = best_match, edition_ok = ed_ok, differs = differs,
        }
    end

    local chosen = choose_one(candidates, opts)
    return { candidates = candidates, chosen = chosen, media = media, track = track }
end

-- 检索：把目录按“片名+年份+类型”分组，返回可供菜单选择的结果
function M.search(entries, query, limit)
    limit = tonumber(limit) or 25
    local q = M.norm_title(query)
    local q_raw = tostring(query or ''):lower()
    local qt = M.parse_tmdb(query)
    local groups = {}
    local order = {}
    for _, e in ipairs(entries or {}) do
        local et = M.norm_title(e.t)
        local matched = false
        if qt and tostring(e.tmdb or '') == qt then
            matched = true
        elseif q ~= '' and (et:find(q, 1, true) or et == q) then
            matched = true
        elseif q_raw ~= '' and tostring(e.tmdb or '') ~= '' and q_raw == tostring(e.tmdb) then
            matched = true
        end
        if matched then
            local key = (e.tmdb and tostring(e.tmdb) ~= '') and ('tmdb:' .. tostring(e.tmdb))
                or (et .. '::' .. tostring(e.y or ''))
            local g = groups[key]
            if not g then
                g = { key = key, title = e.t, year = e.y, tmdb = e.tmdb, kind = e.ct,
                      count = 0, audios = {}, authors = {} }
                groups[key] = g
                order[#order + 1] = key
            end
            g.count = g.count + 1
            local seen_a = false
            for _, a in ipairs(g.audios) do if a == e.at[1] then seen_a = true end end
            if not seen_a and e.at and e.at[1] then g.audios[#g.audios + 1] = e.at[1] end
            local seen_w = false
            for _, a in ipairs(g.authors) do if a == e.a then seen_w = true end end
            if not seen_w and e.a then g.authors[#g.authors + 1] = e.a end
        end
    end
    local out = {}
    for _, key in ipairs(order) do out[#out + 1] = groups[key] end
    table.sort(out, function(x, y)
        if x.count ~= y.count then return x.count > y.count end
        return tostring(x.title) < tostring(y.title)
    end)
    local total = #out
    while #out > limit do table.remove(out) end
    return { items = out, total = total }
end

-- 供外部取某分组下的全部条目
function M.entries_for_key(entries, key)
    local out = {}
    for _, e in ipairs(entries or {}) do
        local et = M.norm_title(e.t)
        local k = (e.tmdb and tostring(e.tmdb) ~= '') and ('tmdb:' .. tostring(e.tmdb))
            or (et .. '::' .. tostring(e.y or ''))
        if k == key then out[#out + 1] = e end
    end
    return out
end

return M
