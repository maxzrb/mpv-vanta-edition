local mp = require 'mp'
local utils = require 'mp.utils'

local actions_path = os.getenv('AV9_FATE_ACTIONS')
    or 'tmp/av9/channel/fate/samples/audio-devices-actions.lua'
local actions = dofile(actions_path)

local output_path = os.getenv('AV9_FATE_OUT') or 'audio-devices-script.actual'
local lines = {}
local index = 0

local function text(value)
    if value == nil or value == '' then return '-' end
    return tostring(value)
end

local function capture(action)
    if action.event then
        local menu = mp.get_property_native('user-data/audio-devices-menu') or {}
        local custom
        for _, item in ipairs(menu.items or {}) do
            if item.value == 'map:custom' then custom = item end
        end
        lines[#lines + 1] = string.format(
            'menu page=%s title=%s custom_active=%s custom_hint=%s',
            text(menu.page), text(menu.title),
            tostring(custom ~= nil and custom.active == true),
            custom and text(custom.hint) or '-')
        return
    end
    local state = mp.get_property_native('user-data/audio-devices') or {}
    lines[#lines + 1] = string.format(
        'state %s profile=%s active=%s slots=%d device=%s map=%s error=%s',
        action.name, text(state.channel_map_profile),
        tostring(state.channel_map_active == true),
        tonumber(state.channel_map_slots) or 0,
        text(state.channel_map_device), text(state.channel_map_value),
        text(state.last_error))
end

local function finish()
    local file = assert(io.open(output_path, 'wb'))
    file:write(table.concat(lines, '\n') .. '\n')
    file:close()
    mp.commandv('quit')
end

local function run_next()
    index = index + 1
    local action = actions[index]
    if not action then
        finish()
        return
    end
    if action.event then
        mp.commandv('script-message-to', 'audio_devices', 'menu-event',
            utils.format_json(action.event))
    else
        mp.commandv('script-message-to', 'audio_devices', unpack(action.message))
    end
    mp.add_timeout(0.18, function()
        local ok, err = pcall(capture, action)
        if not ok then
            lines[#lines + 1] = 'error ' .. tostring(err)
        end
        run_next()
    end)
end

mp.add_timeout(0.25, run_next)
