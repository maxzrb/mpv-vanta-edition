--[[
  * bluray-disc-core.lua - 光盘菜单的纯逻辑（标题解析、最短时长过滤、区码推断、来源识别）
  *
  * 不依赖 mpv，可在 LuaJIT 下单独回归。把蓝光 edition-list（标题列表）与
  * mkv edition 统一成同一结构，供 bluray-titles-menu.lua 与菜单构建模块共用。
]]

local M = {}

local function pad2(n)
    return string.format('%02d', math.floor(tonumber(n) or 0))
end

-- 秒 → HH:MM:SS
function M.format_clock(seconds)
    seconds = tonumber(seconds)
    if not seconds or seconds < 0 then return nil end
    seconds = math.floor(seconds + 0.5)
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    local s = seconds % 60
    return string.format('%s:%s:%s', pad2(h), pad2(m), pad2(s))
end

-- "HH:MM:SS[.frac]" → 秒；找不到返回 nil
function M.parse_clock(text)
    local h, m, s = tostring(text or ''):match('(%d+):(%d%d):(%d%d)')
    if not h then return nil end
    return tonumber(h) * 3600 + tonumber(m) * 60 + tonumber(s)
end

-- 单条 edition（蓝光标题或 mkv 版本）→ 统一结构
-- 蓝光: title 形如 "Title: 01 Length: 01:23:45.678 Chapters: ... 00001.mpls"
-- mkv : 只有版本名，无 Title 前缀与时长
function M.parse_edition(edition)
    if type(edition) ~= 'table' then return nil end
    local id = tonumber(edition.id)
    if id == nil then return nil end
    local title = tostring(edition.title
        or (edition.metadata and (edition.metadata.TITLE or edition.metadata.title)) or '')
    local low = title:lower()
    local ordinal = tonumber(low:match('title:%s*(%d+)') or low:match('title%s+(%d+)'))
    local seconds = M.parse_clock(title)
    local playlist = low:match('(%d+%.mpls)')
    return {
        id = id,
        ordinal = ordinal or id,
        has_ordinal = ordinal ~= nil,
        title = title ~= '' and title or ('Edition ' .. tostring(id)),
        seconds = seconds,
        duration_text = seconds and M.format_clock(seconds) or nil,
        playlist = playlist,
    }
end

-- edition-list → 排序后的标题数组
function M.parse_editions(list)
    local out = {}
    for _, edition in ipairs(type(list) == 'table' and list or {}) do
        local parsed = M.parse_edition(edition)
        if parsed then out[#out + 1] = parsed end
    end
    table.sort(out, function(a, b)
        if a.ordinal == b.ordinal then return a.id < b.id end
        return a.ordinal < b.ordinal
    end)
    return out
end

-- 最短时长过滤：未知时长的条目保留（mkv edition 常无时长）
function M.filter_min_duration(titles, min_seconds)
    min_seconds = tonumber(min_seconds) or 0
    if min_seconds <= 0 then return titles end
    local out = {}
    for _, t in ipairs(titles or {}) do
        if not t.seconds or t.seconds >= min_seconds then out[#out + 1] = t end
    end
    return out
end

-- 区码推断用的关键词（按小写分词/子串匹配）
local REGION_TOKENS = {
    a = { 'usa', 'us', 'region a', 'region-a', 'r-a', 'jpn', 'japan', 'hkg', 'hong kong', 'twn',
          'taiwan', 'kor', 'korea', '美版', '美国', '日版', '台版', '港版' },
    b = { 'eur', 'europe', 'uk', 'gbr', 'ger', 'deu', 'fra', 'aus', 'australia', 'cee',
          'region b', 'region-b', 'r-b', '欧版', '欧洲', '英版', '德版', '澳版' },
    c = { 'chn', 'china', 'rus', 'russia', 'ind', 'india', 'region c', 'region-c', 'r-c',
          '国版', '中国', '俄版' },
}

-- 从文件名/发行说明推断区码，找不到返回 nil
function M.guess_region(name)
    local low = tostring(name or ''):lower()
    for region, keys in pairs(REGION_TOKENS) do
        for _, key in ipairs(keys) do
            -- 词边界：前后是非字母数字（或字符串边界）
            local init = 1
            while true do
                local s = low:find(key, init, true)
                if not s then break end
                local before = s > 1 and low:sub(s - 1, s - 1) or ''
                local after = low:sub(s + #key, s + #key)
                local okb = before == '' or not before:match('[%w]')
                local oka = after == '' or not after:match('[%w]')
                if okb and oka then return region end
                init = s + 1
            end
        end
    end
    return nil
end

-- auto 模式下的最终区码：按名字推断，推断不出用 B（视界同规则）
function M.resolve_region(name)
    return M.guess_region(name) or 'b'
end

-- 是否为光盘来源，返回 'bluray' | 'dvd' | 'iso' | 'none'
function M.classify_source(path, stream, demuxer)
    path, stream, demuxer = tostring(path or ''), tostring(stream or ''), tostring(demuxer or '')
    local p, s = path:lower(), stream:lower()
    if p:match('^dvd://') or s:match('^dvd://') or s:match('^dvdnav://') then return 'dvd' end
    if p:match('^bd://') or p:match('^br://') or p:match('^bluray://')
        or s:match('^bd://') or s:match('^br://') or s:match('^bluray://') then return 'bluray' end
    if demuxer == 'disc' then return 'bluray' end
    local src = s ~= '' and s or p
    if src:match('%.iso$') then return 'iso' end
    return 'none'
end

function M.is_disc(kind)
    return kind == 'bluray' or kind == 'dvd' or kind == 'iso'
end

-- 视角显示文本
function M.angle_text(angle, count)
    angle = tonumber(angle)
    count = tonumber(count)
    if not angle then return nil end
    if count and count > 1 then return string.format('视角 %d/%d', angle, count) end
    return string.format('视角 %d', angle)
end

return M
