--[[
  * beq-catalogue.lua - 本地 BEQ 目录的读取、归一化与索引
  *
  * 支持两种输入：
  *   1. 官方 beqcatalogue 的 database.json（对象数组，字段为 title/audioTypes/filters…）
  *   2. 本模块导入后的紧凑目录（{entries={…}}，字段缩短、滤镜为数组），加载更快
  * 归一化本身是纯函数，可用 luajit 直接回归；真正的 JSON 解码交给 mp.utils.parse_json。
]]

local M = {}

local function as_list(v)
    if type(v) == 'table' then return v end
    if type(v) ~= 'string' or v == '' then return {} end
    -- 官方数据库用 "|a|b|" 形式存列表
    if v:sub(1, 1) == '|' then
        local out = {}
        for part in v:gmatch('[^|]+') do out[#out + 1] = part end
        return out
    end
    return { v }
end

local function num(v, default)
    local n = tonumber(v)
    if n == nil then
        n = tonumber((tostring(v or ''):gsub('[^%d%+%-%.]', ''))) or default
    end
    return n
end

-- 单条滤镜 → 紧凑数组 [type, freq, gain, q, count]
local function compact_filter(f)
    if type(f) ~= 'table' then return nil end
    local t = f.type or f[1]
    local freq = num(f.freq or f[2])
    local gain = num(f.gain or f[3])
    local q = num(f.q or f[4])
    local count = num(f.count or f[5], 1)
    if t == nil or freq == nil or gain == nil or q == nil then return nil end
    if q <= 0 or freq <= 0 then return nil end
    if not count or count < 1 then count = 1 end
    return { tostring(t), freq, gain, q, math.floor(count + 0.5) }
end

-- 官方条目 / 紧凑条目 → 统一紧凑条目
function M.normalize_entry(raw)
    if type(raw) ~= 'table' then return nil end
    -- 已经是紧凑格式（含 t 字段）
    if raw.t ~= nil and raw.title == nil then
        return {
            id = tostring(raw.id or ''), t = tostring(raw.t or ''), y = tonumber(raw.y) or 0,
            tmdb = tostring(raw.tmdb or ''), ct = tostring(raw.ct or 'film'), a = tostring(raw.a or ''),
            fa = tostring(raw.fa or ''), mv = num(raw.mv, 0) or 0, w = raw.w or '',
            ed = tostring(raw.ed or ''), src = tostring(raw.src or ''), lang = tostring(raw.lang or ''),
            se = raw.se, ep = raw.ep, at = raw.at or {}, ac = raw.ac or {}, acc = raw.acc or {},
            f = raw.f or {}, sortt = tostring(raw.sortt or ''),
        }
    end
    local filters = {}
    for _, f in ipairs(as_list(raw.filters)) do
        local cf = compact_filter(f)
        if cf then filters[#filters + 1] = cf end
    end
    local warning = raw.warning
    if type(warning) == 'table' then warning = table.concat(warning, ' ') end
    local id = raw.digest
    if type(id) ~= 'string' or id == '' then
        id = tostring(raw.theMovieDB or '') .. ':' .. tostring(raw.title or '') .. ':' .. tostring(raw.author or '')
            .. ':' .. tostring(#filters)
    end
    return {
        id = id,
        t = tostring(raw.title or ''),
        y = tonumber(raw.year) or 0,
        tmdb = tostring(raw.theMovieDB or ''),
        ct = tostring(raw.content_type or 'film'),
        a = tostring(raw.author or ''),
        fa = tostring(raw.filterAuthor or ''),
        mv = num(raw.mv, 0) or 0,
        w = warning or '',
        ed = tostring(raw.edition or ''),
        src = tostring(raw.source or ''),
        lang = tostring(raw.language or ''),
        se = raw.season ~= '' and raw.season or nil,
        ep = raw.episode ~= '' and raw.episode or nil,
        at = as_list(raw.audioTypes),
        ac = as_list(raw.audioCodecs),
        acc = as_list(raw.audioChannelCounts),
        f = filters,
        sortt = tostring(raw.sortTitle or ''),
    }
end

-- 解码后的整份数据 → 紧凑目录对象
-- 传入的 decoded 可能是官方数组，也可能是本模块导入的 {entries=…}
function M.from_decoded(decoded)
    local entries = {}
    if type(decoded) == 'table' and type(decoded.entries) == 'table' then
        for _, e in ipairs(decoded.entries) do
            local n = M.normalize_entry(e)
            if n then entries[#entries + 1] = n end
        end
        return { version = tonumber(decoded.version) or 1, source = decoded.source or '', entries = entries }
    end
    if type(decoded) == 'table' then
        for _, e in ipairs(decoded) do
            local n = M.normalize_entry(e)
            if n and #n.f > 0 then entries[#entries + 1] = n end
        end
    end
    return { version = 1, source = '', entries = entries }
end

local function get_parse_json()
    local ok, utils = pcall(require, 'mp.utils')
    if ok and utils and utils.parse_json then return utils.parse_json end
    return nil
end

-- 读取并解析一个 JSON 目录文件；decode 可注入（测试用），否则用 mp.utils
function M.load_json_text(text, decode)
    decode = decode or get_parse_json()
    if not decode then return nil, '没有可用的 JSON 解码器（需要 mp.utils.parse_json）' end
    local decoded, err = decode(text)
    if type(decoded) ~= 'table' then return nil, 'JSON 解析失败：' .. tostring(err or '空结果') end
    return M.from_decoded(decoded)
end

function M.load_file(path, decode)
    local f, ferr = io.open(path, 'rb')
    if not f then return nil, '打不开目录文件：' .. tostring(ferr or path) end
    local text = f:read('*a')
    f:close()
    if not text or text == '' then return nil, '目录文件为空' end
    return M.load_json_text(text, decode)
end

-- 建立常用索引
function M.index(cat)
    local entries = (cat and cat.entries) or {}
    local by_tmdb, by_title = {}, {}
    for _, e in ipairs(entries) do
        if e.tmdb and e.tmdb ~= '' then
            by_tmdb[e.tmdb] = by_tmdb[e.tmdb] or {}
            table.insert(by_tmdb[e.tmdb], e)
        end
        local nt = tostring(e.t or ''):lower()
        by_title[nt] = by_title[nt] or {}
        table.insert(by_title[nt], e)
    end
    return { entries = entries, by_tmdb = by_tmdb, by_title = by_title, count = #entries,
             version = cat and cat.version or 1, source = cat and cat.source or '' }
end

-- 把紧凑目录编码成紧凑 JSON（用于导入缓存）。不依赖外部库，手工序列化。
local function json_escape(s)
    s = tostring(s or '')
    s = s:gsub('[%z\1-\31\\"]', function(c)
        if c == '"' then return '\\"' end
        if c == '\\' then return '\\\\' end
        if c == '\n' then return '\\n' end
        if c == '\r' then return '\\r' end
        if c == '\t' then return '\\t' end
        return string.format('\\u%04x', c:byte())
    end)
    return '"' .. s .. '"'
end
M.json_escape = json_escape

local function json_number(v)
    if v ~= v or v == math.huge or v == -math.huge then return '0' end
    local s = string.format('%.9g', v)
    if s == '-0' then s = '0' end
    return s
end

local function list_to_json(list, is_num)
    local parts = {}
    for _, v in ipairs(list or {}) do
        parts[#parts + 1] = is_num and json_number(tonumber(v) or 0) or json_escape(v)
    end
    return '[' .. table.concat(parts, ',') .. ']'
end

function M.encode(cat)
    local out = { '{', '"version":' .. json_number(cat.version or 1), ',"entries":[' }
    local entries = (cat and cat.entries) or {}
    for i, e in ipairs(entries) do
        local fs = {}
        for _, f in ipairs(e.f or {}) do
            fs[#fs + 1] = '[' .. json_escape(f[1]) .. ',' .. json_number(f[2]) .. ',' ..
                json_number(f[3]) .. ',' .. json_number(f[4]) .. ',' .. string.format('%d', f[5] or 1) .. ']'
        end
        local obj = string.format(
            '{"id":%s,"t":%s,"y":%s,"tmdb":%s,"ct":%s,"a":%s,"fa":%s,"mv":%s,"w":%s,"ed":%s,"src":%s,"lang":%s,"se":%s,"ep":%s,"at":%s,"ac":%s,"acc":%s,"f":[%s],"sortt":%s}',
            json_escape(e.id), json_escape(e.t), json_number(tonumber(e.y) or 0), json_escape(e.tmdb),
            json_escape(e.ct), json_escape(e.a), json_escape(e.fa), json_number(tonumber(e.mv) or 0),
            json_escape(e.w), json_escape(e.ed), json_escape(e.src), json_escape(e.lang),
            e.se and json_escape(e.se) or 'null', e.ep and json_escape(e.ep) or 'null',
            list_to_json(e.at, false), list_to_json(e.ac, false), list_to_json(e.acc, false),
            table.concat(fs, ','), json_escape(e.sortt))
        out[#out + 1] = (i > 1 and ',' or '') .. obj
    end
    out[#out + 1] = ']}'
    return table.concat(out)
end

function M.save_file(cat, path)
    local enc = M.encode(cat)
    local mp=require 'mp'
    local store=dofile(mp.find_config_file('script-modules/safe-file.lua') or mp.command_native({'expand-path','~~/script-modules/safe-file.lua'}))
    local directory=require('mp.utils').split_path(path)
    local ok,err=store.ensure_directory(directory)
    if not ok then return false,err end
    return store.write(path,enc)
end

return M
