-- 立体声升混与音箱名称解析的纯函数模块，不依赖 mpv。
local M = {}

M.SCHEMES = {
    { id = 'off',   label = '原声', hint = '不升混' },
    { id = 'tv',    label = '电视剧', hint = '对白居中，环绕适度，适合连续剧与综艺' },
    { id = 'film',  label = '电影', hint = '更强的侧后环绕氛围，适合电影与游戏' },
    { id = 'music', label = '音乐', hint = '保留前方舞台，只给环绕少量氛围' },
}

local NAME = {}
for _, item in ipairs(M.SCHEMES) do NAME[item.id] = item.label end
M.NAME = NAME
M.ORDER = { 'off', 'tv', 'film', 'music' }
M.BUILTIN_LAYOUT = { 'FL', 'FR', 'FC', 'LFE', 'BL', 'BR', 'SL', 'SR', 'TFL', 'TFR', 'TBL', 'TBR' }

local ALIAS = {
    FL = 'FL', L = 'FL', FR = 'FR', R = 'FR', C = 'FC', FC = 'FC', LFE = 'LFE', LFE1 = 'LFE',
    SW = 'LFE', SUB = 'LFE', SL = 'SL', LS = 'SL', LSS = 'SL', SR = 'SR', RS = 'SR', RSS = 'SR',
    BL = 'BL', LB = 'BL', LRS = 'BL', BR = 'BR', RB = 'BR', RRS = 'BR', BC = 'BC', CB = 'BC',
    FWL = 'FWL', LW = 'FWL', WL = 'FWL', FWR = 'FWR', RW = 'FWR', WR = 'FWR',
    TFL = 'TFL', LTF = 'TFL', TFR = 'TFR', RTF = 'TFR', TSL = 'TSL', LTM = 'TSL',
    TSR = 'TSR', RTM = 'TSR', TBL = 'TBL', LTR = 'TBL', TBR = 'TBR', RTR = 'TBR',
    TFC = 'TFC', TC = 'TC', TBC = 'TBC',
}
local TOPS = {
    TFL = true, TFR = true, TSL = true, TSR = true, TBL = true, TBR = true,
    TFC = true, TC = true, TBC = true,
}

function M.normalize_scheme(value)
    value = tostring(value or ''):lower()
    return NAME[value] and value or 'off'
end

function M.next_scheme(value)
    value = M.normalize_scheme(value)
    for index, id in ipairs(M.ORDER) do
        if id == value then return M.ORDER[index % #M.ORDER + 1] end
    end
    return 'tv'
end

-- 只把明确是立体声的音轨交给 FFmpeg surround；多声道与天空声轨由空间音频处理。
function M.kind(track)
    if type(track) ~= 'table' then return nil end
    local channels = tonumber(track['demux-channel-count'] or track['audio-channels']) or 0
    if channels == 2 then return 'stereo' end
    if channels > 0 then return channels == 1 and 'mono' or 'multi' end
    return nil
end

-- 从 Omniphony 配置里读取 current_layout；兼容配置里省略布局时使用随包 7.1.4。
function M.layout_names(text)
    text = tostring(text or ''):gsub('^\239\187\191', ''):gsub('\r\n', '\n'):gsub('\r', '\n')
    local lines = {}
    for line in (text .. '\n'):gmatch('(.-)\n') do lines[#lines + 1] = line end
    local in_layout, child_indent, names = false, nil, {}
    for _, line in ipairs(lines) do
        local indent = #line:match('^ *')
        if line:match('^%s*current_layout%s*:') then
            in_layout, child_indent = true, nil
        elseif in_layout then
            local stripped = line:match('^%s*(.-)%s*$')
            if stripped ~= '' and stripped:sub(1, 1) ~= '#' then
                if indent == 0 then break end
                if stripped:sub(1, 1) == '-' then
                    child_indent = child_indent or indent
                    names[#names + 1] = stripped
                elseif child_indent and indent < child_indent then
                    break
                end
            end
        end
    end
    local out = {}
    for _, row in ipairs(names) do
        local name = row:match('name%s*:%s*["\']?([%w_+%-]+)')
        if name then out[#out + 1] = name:upper() end
    end
    if #out > 0 then return out end
    return M.BUILTIN_LAYOUT
end

-- 把布局音箱名转成 mpv 可接受的显式 audio-channels 顺序。
function M.channel_layout(names)
    if type(names) ~= 'table' or #names == 0 then names = M.BUILTIN_LAYOUT end
    local out = {}
    for _, value in ipairs(names) do
        local key = tostring(type(value) == 'table' and value.name or value):upper()
        local name = ALIAS[key]
        if not name then return nil end
        out[#out + 1] = name == 'C' and 'fc' or name:lower()
    end
    return #out > 0 and table.concat(out, '-') or nil
end

local function speaker_names(names)
    if type(names) ~= 'table' or #names == 0 then return M.BUILTIN_LAYOUT end
    return names
end

local function surround_options(scheme, back)
    local rows
    if scheme == 'music' then
        rows = { 'fc_out=0.7', 'sl_out=0.5', 'sr_out=0.5' }
        if back then rows[#rows + 1] = 'bl_out=0.4' rows[#rows + 1] = 'br_out=0.4' end
    elseif scheme == 'film' then
        rows = { 'fc_out=0.9', 'sl_out=0.8', 'sr_out=0.8' }
        if back then rows[#rows + 1] = 'bl_out=0.65' rows[#rows + 1] = 'br_out=0.65' end
    else
        rows = { 'fc_out=1.0', 'sl_out=0.65', 'sr_out=0.65' }
        if back then rows[#rows + 1] = 'bl_out=0.45' rows[#rows + 1] = 'br_out=0.45' end
    end
    return table.concat(rows, ':')
end

-- 生成单个 lavfi graph。pan 输出不带标准布局的 N 路，第 k 路严格对应布局第 k 只音箱。
-- surround 使用 4096 点窗口并重叠一半，会晚 2048 采样；asetpts 提前时间戳以保持同步。
function M.stereo_graph(scheme, names)
    scheme = M.normalize_scheme(scheme)
    if scheme == 'off' then return nil end
    names = speaker_names(names)
    local canon = {}
    for index, name in ipairs(names) do
        canon[index] = ALIAS[tostring(type(name) == 'table' and name.name or name):upper()]
    end
    local has = {}
    for _, name in ipairs(canon) do if name then has[name] = true end end
    local back = has.BL and has.BR
    local bl, br = back and 'BL' or 'SL', back and 'BR' or 'SR'
    local ambience = scheme == 'music' and '0.5' or '0.6'
    local src = {
        FL = 'FL', FR = 'FR', FC = 'FC', LFE = 'LFE', SL = 'SL', SR = 'SR',
        BL = bl, BR = br, BC = '0.5*' .. bl .. '+0.5*' .. br,
        FWL = '0.5*FL+0.5*SL', FWR = '0.5*FR+0.5*SR',
        TFL = ambience .. '*SL', TFR = ambience .. '*SR',
        TSL = ambience .. '*SL', TSR = ambience .. '*SR',
        TBL = ambience .. '*' .. bl, TBR = ambience .. '*' .. br,
        TFC = '0.25*SL+0.25*SR', TC = '0.25*SL+0.25*SR',
        TBC = '0.25*' .. bl .. '+0.25*' .. br,
    }
    local pan = {}
    for index, name in ipairs(canon) do
        pan[#pan + 1] = 'c' .. (index - 1) .. '=' .. (name and src[name] or '0*FL')
    end
    local out_layout = (back and '7.1' or '5.1(side)')
    local graph = table.concat({
        'surround=chl_out=' .. out_layout .. ':win_size=4096:overlap=0.5:' .. surround_options(scheme, back),
        'pan=' .. #names .. 'C|' .. table.concat(pan, '|'),
        'asetpts=PTS-2048/SR/TB',
    }, ',')
    return graph, out_layout, #names
end

-- 逐路测试音：只保留目标输出槽位上的 1 kHz 正弦波，其余槽位静音。
function M.tone_graph(channel_count, target_index, frequency)
    channel_count = math.floor(tonumber(channel_count) or 0)
    target_index = math.floor(tonumber(target_index) or 0)
    if channel_count < 1 or channel_count > 64 or target_index < 1 or target_index > channel_count then
        return nil
    end
    local pan, exprs = {}, {}
    for index = 0, channel_count - 1 do
        pan[#pan + 1] = 'c' .. index .. '=0*c0'
        exprs[#exprs + 1] = index == target_index - 1
            and string.format('0.25*sin(2*PI*%d*t)', math.floor(tonumber(frequency) or 1000))
            or '0'
    end
    return 'pan=' .. channel_count .. 'C|' .. table.concat(pan, '|')
        .. ",aeval=exprs='" .. table.concat(exprs, '|') .. "'"
end

function M.slot_label(index, names)
    local key = names and names[index]
    if key then return string.format('第 %d 路 · %s', index, tostring(type(key) == 'table' and key.name or key)) end
    return string.format('第 %d 路', index)
end

return M
