-- 从真实 mpv 发出候选脚本消息并读取最终属性，不实现被测算法。
local mp = require 'mp'
local utils = require 'mp.utils'

local case = os.getenv('AV10_FATE_CASE') or ''
local out_path = os.getenv('AV10_FATE_OUT')
local done = false

local function value(name, default)
    local ok, result = pcall(mp.get_property_native, name, default)
    if not ok then result = mp.get_property(name, default) end
    if type(result) == 'boolean' then return result and 'yes' or 'no' end
    return result == nil and '' or tostring(result)
end

local function number(name)
    return string.format('%.3g', tonumber(mp.get_property(name, '0')) or 0)
end

local function filter_rows()
    local names, owned = {}, {}
    for _, filter in ipairs(mp.get_property_native('af') or {}) do
        local label = tostring(filter.label or filter.name or '')
        names[#names + 1] = label
        if label == 'audio-upmix' or label == 'audio-loudness' or label == 'audio-speaker-test' then
            local graph = type(filter.params) == 'table' and tostring(filter.params.graph or '') or ''
            owned[#owned + 1] = label .. '=' .. graph
        end
    end
    return table.concat(names, ','), owned
end

local function write_result(extra)
    local labels, owned = filter_rows()
    local lines = {
        'case=' .. case,
        'af=' .. labels,
        'output_channels=' .. value('audio-out-params/channels'),
        'output_count=' .. number('audio-out-params/channel-count'),
        'track_decoder=' .. value('current-tracks/audio/decoder'),
        'mode=' .. value('user-data/audio-passthrough/mode'),
        'upmix_active=' .. value('user-data/audio-controls/upmix_active'),
        'upmix=' .. value('user-data/audio-controls/upmix'),
        'loudness_active=' .. value('user-data/audio-controls/loudness_active'),
        'loudness=' .. value('user-data/audio-controls/loudness'),
        'test_slot=' .. value('user-data/audio-controls/test_slot'),
    }
    for _, line in ipairs(owned) do lines[#lines + 1] = line end
    for _, line in ipairs(extra or {}) do lines[#lines + 1] = line end
    local file = assert(io.open(out_path, 'wb'))
    file:write(table.concat(lines, '\n') .. '\n')
    file:close()
    mp.commandv('quit')
end

mp.register_event('file-loaded', function()
    if done then return end
    done = true
    mp.add_timeout(0.12, function()
        if case == 'upmix-tv' or case == 'upmix-film' or case == 'upmix-music' then
            mp.commandv('script-message-to', 'audio_controls', 'upmix', case:sub(7))
        elseif case == 'loudness-dialogue' or case == 'loudness-r128' then
            mp.commandv('script-message-to', 'audio_controls', 'loudness', case:sub(10))
        elseif case == 'test-slot' then
            mp.commandv('script-message-to', 'audio_controls', 'upmix', 'film')
            mp.add_timeout(0.5, function()
                mp.commandv('script-message-to', 'audio_controls', 'speaker-test', '5')
            end)
        elseif case == 'combo' then
            mp.commandv('script-message-to', 'audio_controls', 'upmix', 'film')
            mp.commandv('script-message-to', 'audio_controls', 'loudness', 'r128')
        elseif case == 'menu-state' then
            mp.commandv('script-message-to', 'audio_controls', 'upmix', 'tv')
            mp.add_timeout(0.85, function()
                mp.commandv('script-message-to', 'audio_controls', 'menu')
                mp.add_timeout(0.15, function() write_result() end)
            end)
            return
        end
        local wait = case == 'test-slot' and 1.15 or 0.9
        mp.add_timeout(wait, function() write_result() end)
    end)
end)
