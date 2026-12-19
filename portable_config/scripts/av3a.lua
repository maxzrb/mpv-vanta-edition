--[[
  AV3A / Audio Vivid 内容选择与状态入口。

  对外 script-message：
    av3a-menu              打开 uosc 菜单
    av3a-select <ID>       选择内容，-1 表示保留全部对象
    av3a-cycle             在“全部”和当前音轨可选内容间循环
    av3a-render <MODE>     native / binaural / speakers
    av3a-cycle-render      在运行库当前支持的输出模式间循环
    av3a-status            显示当前状态
    av3a-refresh           重新读取内容属性

  选择只写入 file-local-options/ad-av3a-content，不会修改全局配置，
  换片后由 mpv 恢复文件级默认值。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'

local SCRIPT = 'av3a'
local PROPERTY = 'audio-av3a-content-info'
local OPTION = 'ad-av3a-content'
local RENDER_OPTION = 'ad-av3a-render'
local MENU_TYPE = 'av3a'
local MAX_JSON = 16384
local MAX_ITEMS = 64

local AV3A_CODECS = {
    av3a = true,
    avs3a = true,
    ['libarcdav3a'] = true,
}

local RENDER_LABELS = {
    native = '原生 PCM',
    binaural = '双耳 HRTF',
    speakers = '7.1.4 扬声器',
}
local RENDER_HINTS = {
    native = '保留解码器运输声道',
    binaural = '实测 SAF KEMAR HRIR 卷积，输出真实双耳立体声',
    speakers = '输出 12 声道 7.1.4 扬声器布局',
}

local SUPPORTED = mp.get_property_native('option-info/' .. OPTION) ~= nil
local menu_open = false
local invalid_warned = false
local last_published

local function integer(value, minimum, maximum)
    return type(value) == 'number' and value == math.floor(value)
        and value >= minimum and value <= maximum
end

local function safe_text(value)
    if type(value) ~= 'string' or #value == 0 or #value > 128 then return '' end
    -- 元数据来自码流，uosc 会按 ASS 文本渲染，剔除控制字符。
    return (value:gsub('[%z\1-\31\127]', ' '))
end

local function selected_audio()
    local main_selected
    for _, track in ipairs(mp.get_property_native('track-list') or {}) do
        if track.type == 'audio' and track.selected then
            if track['main-selection'] == 0 then return track end
            main_selected = main_selected or track
        end
    end
    return main_selected
end

local function is_av3a_track(track)
    if not track then return false end
    local codec = tostring(track.codec or ''):lower()
    if AV3A_CODECS[codec] then return true end
    local desc = tostring(track['codec-desc'] or '')
    return desc:find('AV3A', 1, true) ~= nil
        or desc:find('Audio Vivid', 1, true) ~= nil
end

local function option_content_id()
    local value
    local ok, result = pcall(mp.get_property, 'file-local-options/' .. OPTION)
    if ok then value = result end
    if value == nil or value == '' then
        ok, result = pcall(mp.get_property, OPTION)
        if ok then value = result end
    end
    local id = tonumber(value)
    if integer(id, -1, 255) then return id end
    return -1
end

local function option_render_mode()
    local value
    local ok, result = pcall(mp.get_property, 'file-local-options/' .. RENDER_OPTION)
    if ok then value = result end
    if value == nil or value == '' then
        ok, result = pcall(mp.get_property, RENDER_OPTION)
        if ok then value = result end
    end
    return RENDER_LABELS[value] and value or 'native'
end

local function render_available(info, mode)
    if mode == 'native' then return true end
    if not info or type(info.render_modes) ~= 'table' then return false end
    for _, value in ipairs(info.render_modes) do
        if value == mode then return true end
    end
    return false
end

local function read_info()
    local track = selected_audio()
    if not is_av3a_track(track) then return nil end
    local raw = mp.get_property(PROPERTY)
    if type(raw) ~= 'string' or #raw == 0 or #raw > MAX_JSON then return nil end
    local info = utils.parse_json(raw)
    if type(info) ~= 'table' or info.version ~= 1
        or (info.status ~= 'ok' and info.status ~= 'no-metadata'
            and info.status ~= 'unsupported' and info.status ~= 'invalid')
        or (info.render ~= 'native' and info.render ~= 'binaural'
            and info.render ~= 'speakers')
        or not integer(info.selected, -1, 255)
        or type(info.applied) ~= 'boolean'
        or type(info.contents) ~= 'table' or #info.contents > MAX_ITEMS
        or type(info.objects) ~= 'table' or #info.objects > MAX_ITEMS
        or type(info.render_modes) ~= 'table' then
        if not invalid_warned then
            msg.warn('AV3A：内容属性格式无效，已忽略')
            invalid_warned = true
        end
        return nil
    end

    local objects, contents = {}, {}
    for _, object in ipairs(info.objects) do
        if type(object) ~= 'table' or not integer(object.id, 0, 255)
            or objects[object.id] then return nil end
        objects[object.id] = { id = object.id, name = safe_text(object.name) }
    end
    for _, content in ipairs(info.contents) do
        if type(content) ~= 'table' or not integer(content.id, 0, 255)
            or contents[content.id] or type(content.objects) ~= 'table'
            or #content.objects > MAX_ITEMS then return nil end
        local refs, seen = {}, {}
        for _, id in ipairs(content.objects) do
            if not integer(id, 0, 255) or not objects[id] or seen[id] then return nil end
            seen[id] = true
            refs[#refs + 1] = id
        end
        contents[content.id] = { id = content.id, objects = refs }
    end
    info.object_map, info.content_map = objects, contents
    invalid_warned = false
    return info
end

local function status_summary(info, supported)
    if not supported then
        return '当前核心未接入 AV3A 解码', '缺少 ad-av3a 选项，无法读取内容信息'
    end
    local track = selected_audio()
    if not track then return '没有音轨', '当前文件未选中音频轨' end
    if not is_av3a_track(track) then
        return '当前音轨不是 AV3A', '播放 AV3A / Audio Vivid 音轨后可选择内容'
    end
    if not info then
        return '等待 AV3A 内容信息', '已接入解码器，等待首帧元数据或运行库'
    end
    if info.status == 'ok' then
        return string.format('可选内容 %d 项', #info.contents),
            info.applied and string.format('当前已筛选内容 %d', info.selected)
                or '当前保留全部声道'
    elseif info.status == 'invalid' then
        return '内容元数据无效', '音轨中的静态内容表无法使用'
    elseif info.status == 'unsupported' then
        return '当前模式或内容选择不受支持', '解码仍按运行库支持的原生 PCM 输出'
    end
    return '声道床音轨', '未发现对象内容表，保留全部原生声道'
end

local function content_hint(info, content)
    local names = {}
    for _, id in ipairs(content.objects) do
        local name = info.object_map[id] and info.object_map[id].name or ''
        if name ~= '' then names[#names + 1] = name end
    end
    if #names > 0 then return table.concat(names, ' + ') end
    if #content.objects > 0 then
        return '对象 ID：' .. table.concat(content.objects, ', ')
    end
    return '该内容未引用对象'
end

local function build_menu(info)
    local track = selected_audio()
    local av3a = is_av3a_track(track)
    local selected = info and info.selected or option_content_id()
    local render = info and info.render or option_render_mode()
    local summary, detail = status_summary(info, SUPPORTED)
    local items = {}
    local selected_index

    items[#items + 1] = {
        title = 'AV3A / Audio Vivid',
        hint = summary,
        description = detail,
        selectable = false,
        muted = true,
        separator = true,
    }

    if SUPPORTED and av3a then
        items[#items + 1] = {
            title = '输出模式',
            hint = RENDER_LABELS[render] or render,
            selectable = false,
            muted = true,
            separator = true,
        }
        for _, mode in ipairs({ 'native', 'binaural', 'speakers' }) do
            local available = render_available(info, mode)
            local active = render == mode
            local hint = RENDER_HINTS[mode]
            if not available then hint = '当前运行库或声道布局不支持' end
            items[#items + 1] = {
                title = RENDER_LABELS[mode],
                hint = hint,
                value = available and {
                    'script-message-to', SCRIPT, 'av3a-render', mode,
                } or nil,
                active = active,
                bold = active,
                selectable = available,
                muted = not available,
                icon = active and 'radio_button_checked' or 'radio_button_unchecked',
            }
            if active then selected_index = #items end
        end

        local all_active = selected == -1
        items[#items + 1] = {
            title = '全部内容（原生 PCM）',
            hint = all_active and '当前保留全部对象' or '恢复全部声道',
            value = { 'script-message-to', SCRIPT, 'av3a-select', '-1' },
            active = all_active,
            bold = all_active,
            icon = all_active and 'radio_button_checked' or 'radio_button_unchecked',
            break_here = true,
        }
        if all_active and not selected_index then selected_index = #items end

        if info and info.status == 'ok' and #info.contents > 0 then
            for index, content in ipairs(info.contents) do
                local active = info.selected == content.id
                items[#items + 1] = {
                    title = string.format('内容 %d', content.id),
                    hint = content_hint(info, content),
                    value = {
                        'script-message-to', SCRIPT, 'av3a-select',
                        tostring(content.id),
                    },
                    active = active,
                    bold = active,
                    icon = active and 'radio_button_checked' or 'radio_button_unchecked',
                }
                if active and not selected_index then selected_index = #items end
            end
        else
            local label = not info and '等待首帧内容信息'
                or info.status == 'no-metadata' and '声道床音轨，没有可选对象内容'
                or info.status == 'invalid' and '音轨内容元数据无效'
                or '当前运行库模式不支持内容筛选'
            items[#items + 1] = {
                title = label,
                selectable = false,
                muted = true,
                break_here = true,
            }
        end
        if info then
            local applied = info.selected >= 0 and info.applied
                and '已应用内容 ' .. info.selected
                or info.selected >= 0 and '已请求内容 ' .. info.selected
                or '原样输出'
            items[#items + 1] = {
                title = '运行状态',
                hint = string.format('%s · %s', info.status, applied),
                description = '输出模式：' .. info.render
                    .. '；可用模式：' .. table.concat(info.render_modes, ', '),
                selectable = false,
                muted = true,
                separator = true,
            }
        end
        items[#items + 1] = {
            title = '刷新内容信息',
            value = { 'script-message-to', SCRIPT, 'av3a-refresh' },
            icon = 'refresh',
        }
    else
        items[#items + 1] = {
            title = not SUPPORTED and '需要接入 AV3A 的解码核心'
                or '当前没有可选择的 AV3A 音轨',
            description = detail,
            selectable = false,
            muted = true,
        }
    end

    return {
        type = MENU_TYPE,
        title = 'AV3A 内容选择',
        min_width = 430,
        search_style = 'disabled',
        fixed_columns = true,
        uniform_title_size = true,
        selected_index = selected_index or 1,
        items = items,
        on_close = { 'script-message-to', SCRIPT, 'av3a-menu-closed' },
    }
end

local function publish(info)
    local track = selected_audio()
    local av3a = is_av3a_track(track)
    local payload = {
        version = 1,
        supported = SUPPORTED,
        av3a = av3a,
        status = info and info.status or (av3a and 'pending' or 'unavailable'),
        selected = info and info.selected or option_content_id(),
        applied = info and info.applied or false,
        content_count = info and #info.contents or 0,
        object_count = info and #info.objects or 0,
        render = info and info.render or 'unknown',
        render_modes = info and info.render_modes or { 'native' },
    }
    local encoded = utils.format_json(payload)
    if encoded ~= last_published then
        last_published = encoded
        mp.set_property_native('user-data/av3a', payload)
    end
end

local function refresh_menu(info)
    if not menu_open then return end
    local ok, result = pcall(mp.commandv, 'script-message-to', 'uosc', 'update-menu',
        utils.format_json(build_menu(info)))
    if not ok or result == false then menu_open = false end
end

local function refresh()
    local info = read_info()
    publish(info)
    refresh_menu(info)
end

local function format_selection(info, id)
    if id == -1 then return '全部对象' end
    if info and info.content_map[id] then
        return string.format('内容 %d', id)
    end
    return string.format('内容 %d（待验证）', id)
end

local function select_content(value)
    local id = tonumber(value)
    if not integer(id, -1, 255) then
        mp.osd_message('AV3A 内容 ID 必须在 -1 到 255 之间', 3)
        return false
    end
    if not SUPPORTED then
        mp.osd_message('当前核心未提供 AV3A 内容选择', 3)
        return false
    end
    if mp.get_property_bool('idle-active', true) then
        mp.osd_message('请先播放 AV3A 文件再选择内容', 3)
        return false
    end

    local ok, err = mp.set_property(
        'file-local-options/' .. OPTION, tostring(id))
    if not ok then
        msg.error('AV3A：写入文件级内容选项失败：' .. tostring(err))
        mp.osd_message('AV3A 内容选择失败', 3)
        return false
    end

    local info = read_info()
    publish(info)
    refresh_menu(info)
    mp.osd_message('AV3A：' .. format_selection(info, id), 2)
    return true
end

local function cycle_content()
    local info = read_info()
    local options = { -1 }
    if info then
        for _, content in ipairs(info.contents) do options[#options + 1] = content.id end
    end
    local current = info and info.selected or option_content_id()
    local next_index = 1
    for index, id in ipairs(options) do
        if id == current then next_index = index % #options + 1 break end
    end
    select_content(options[next_index])
end

local function format_render(mode)
    return RENDER_LABELS[mode] or mode
end

local function select_render(value)
    if not RENDER_LABELS[value] then
        mp.osd_message('AV3A 输出模式必须是 native、binaural 或 speakers', 3)
        return false
    end
    if not SUPPORTED then
        mp.osd_message('当前核心未提供 AV3A 输出模式选项', 3)
        return false
    end
    if mp.get_property_bool('idle-active', true) then
        mp.osd_message('请先播放 AV3A 文件再切换输出模式', 3)
        return false
    end
    -- 属性在解码器重建期间可能缺失，模式兼容性由运行库按真实布局裁定。
    local ok, err = mp.set_property(
        'file-local-options/' .. RENDER_OPTION, value)
    if not ok then
        msg.error('AV3A：写入文件级输出模式失败：' .. tostring(err))
        mp.osd_message('AV3A 输出模式切换失败', 3)
        return false
    end
    local updated = read_info()
    publish(updated)
    refresh_menu(updated)
    mp.osd_message('AV3A 输出：' .. format_render(value), 2)
    return true
end

local function cycle_render()
    local info = read_info()
    local modes = info and info.render_modes or { 'native' }
    if #modes == 0 then return end
    local current = info and info.render or option_render_mode()
    local next_index = 1
    for index, mode in ipairs(modes) do
        if mode == current then next_index = index % #modes + 1 break end
    end
    select_render(modes[next_index])
end

local function open_menu()
    local info = read_info()
    publish(info)
    local ok, result = pcall(mp.commandv, 'script-message-to', 'uosc', 'open-menu',
        utils.format_json(build_menu(info)))
    if ok and result ~= false then
        menu_open = true
    else
        msg.warn('AV3A：无法打开 uosc 菜单：' .. tostring(result))
        mp.osd_message('无法打开 AV3A 菜单', 3)
    end
end

mp.register_script_message('av3a-menu', open_menu)
mp.register_script_message('av3a-select', select_content)
mp.register_script_message('av3a-cycle', cycle_content)
mp.register_script_message('av3a-render', select_render)
mp.register_script_message('av3a-cycle-render', cycle_render)
mp.register_script_message('av3a-refresh', refresh)
mp.register_script_message('av3a-status', function()
    local info = read_info()
    local summary, detail = status_summary(info, SUPPORTED)
    mp.osd_message(string.format('AV3A：%s｜%s', summary, detail), 3)
end)
mp.register_script_message('av3a-menu-closed', function()
    menu_open = false
end)
mp.add_key_binding(nil, 'av3a-menu', open_menu)
mp.add_key_binding(nil, 'av3a-cycle', cycle_content)
mp.add_key_binding(nil, 'av3a-cycle-render', cycle_render)

mp.observe_property(PROPERTY, 'string', function()
    -- 属性通知可能携带旧解码器值，重新读取当前选中轨道。
    refresh()
end)
mp.observe_property('track-list', 'native', refresh)
mp.observe_property('audio', 'number', refresh)
mp.observe_property('audio-params', 'native', refresh)
mp.observe_property('user-data/uosc/menu/type', 'native', function(_, value)
    if value ~= MENU_TYPE then menu_open = false end
end)

mp.register_event('start-file', function()
    invalid_warned = false
    publish(nil)
end)
mp.register_event('file-loaded', refresh)
mp.register_event('audio-reconfig', refresh)
mp.register_event('end-file', function()
    publish(nil)
end)

refresh()
