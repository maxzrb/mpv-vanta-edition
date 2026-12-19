-- FATE 驱动：复制为 uosc.lua 后加载，捕获真实 av3a.lua 的菜单与选择流程。
local mp = require 'mp'
local options = require 'mp.options'
local utils = require 'mp.utils'

local o = {
    ['av3a-probe-out'] = 'av3a-script-probe.txt',
}
options.read_options(o, 'uosc')

local captured = {}
local finished = false

local function snapshot()
    return mp.get_property_native('user-data/av3a') or {}
end

local function text(value)
    if value == nil then return 'null' end
    return tostring(value)
end

local function write_result()
    if finished then return end
    finished = true
    local file = assert(io.open(o['av3a-probe-out'], 'wb'))
    local initial = captured.initial or {}
    local menu = captured.menu or {}
    local after_select = captured.after_select or {}
    local after_cycle = captured.after_cycle or {}
    local info = captured.info or {}
    file:write('state.initial.supported=' .. text(initial.supported) .. '\n')
    file:write('state.initial.av3a=' .. text(initial.av3a) .. '\n')
    file:write('state.initial.status=' .. text(initial.status) .. '\n')
    file:write('state.initial.selected=' .. text(initial.selected) .. '\n')
    file:write('state.initial.render=' .. text(initial.render) .. '\n')
    file:write('menu.type=' .. text(menu.type) .. '\n')
    file:write('menu.title=' .. text(menu.title) .. '\n')
    file:write('menu.selected_index=' .. text(menu.selected_index) .. '\n')
    local items = type(menu.items) == 'table' and menu.items or {}
    file:write('menu.count=' .. tostring(#items) .. '\n')
    for index, item in ipairs(items) do
        file:write(string.format('menu.item[%d].title=%s\n', index,
            text(item.title)))
        file:write(string.format('menu.item[%d].active=%s\n', index,
            text(item.active == true)))
    end
    file:write('content_info.status=' .. text(info.status) .. '\n')
    file:write('content_info.selected=' .. text(info.selected) .. '\n')
    file:write('content_info.applied=' .. text(info.applied) .. '\n')
    file:write('select.option=' .. text(captured.option_after_select) .. '\n')
    file:write('select.state=' .. text(after_select.selected) .. '\n')
    file:write('invalid.option=' .. text(captured.invalid_option) .. '\n')
    file:write('cycle.option=' .. text(captured.option_after_cycle) .. '\n')
    file:write('cycle.state=' .. text(after_cycle.selected) .. '\n')
    file:write('binaural.option=' .. text(captured.binaural_option) .. '\n')
    file:write('speakers.option=' .. text(captured.speakers_option) .. '\n')
    file:write('native.option=' .. text(captured.native_option) .. '\n')
    file:close()
    mp.commandv('quit')
end

mp.register_script_message('open-menu', function(payload)
    captured.menu = utils.parse_json(payload)
    mp.add_timeout(0.05, function()
        mp.commandv('script-message-to', 'av3a', 'av3a-select', '5')
        mp.add_timeout(0.35, function()
            captured.after_select = snapshot()
            captured.option_after_select =
                mp.get_property('file-local-options/ad-av3a-content')
            local raw = mp.get_property('audio-av3a-content-info')
            captured.info = type(raw) == 'string' and utils.parse_json(raw) or {}
            mp.commandv('script-message-to', 'av3a', 'av3a-select', '999')
            mp.add_timeout(0.15, function()
                captured.invalid_option =
                    mp.get_property('file-local-options/ad-av3a-content')
                mp.commandv('script-message-to', 'av3a', 'av3a-cycle')
                mp.add_timeout(0.3, function()
                    captured.after_cycle = snapshot()
                    captured.option_after_cycle =
                        mp.get_property('file-local-options/ad-av3a-content')
                    mp.commandv('script-message-to', 'av3a', 'av3a-render', 'binaural')
                    mp.add_timeout(0.5, function()
                        captured.binaural_option =
                            mp.get_property('file-local-options/ad-av3a-render')
                        mp.commandv('script-message-to', 'av3a', 'av3a-render', 'speakers')
                        mp.add_timeout(0.5, function()
                            captured.speakers_option =
                                mp.get_property('file-local-options/ad-av3a-render')
                            mp.commandv('script-message-to', 'av3a', 'av3a-render', 'native')
                            mp.add_timeout(0.5, function()
                                captured.native_option =
                                    mp.get_property('file-local-options/ad-av3a-render')
                                write_result()
                            end)
                        end)
                    end)
                end)
            end)
        end)
    end)
end)

mp.register_script_message('update-menu', function() end)
mp.register_script_message('close-menu', function() end)

mp.register_event('file-loaded', function()
    mp.add_timeout(0.3, function()
        captured.initial = snapshot()
        mp.commandv('script-message-to', 'av3a', 'av3a-menu')
    end)
    -- 防止菜单协议故障时 FATE 永久等待。
    mp.add_timeout(4, write_result)
end)
