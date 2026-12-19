-- FATE 驱动：把真实 mpv 解码后的 AV3A 属性和参数写成稳定文本。
local mp = require 'mp'
local options = require 'mp.options'
local utils = require 'mp.utils'

local o = {
    out = 'av3a-probe.txt',
}
options.read_options(o, 'av3a-probe')

local attempts = 0

local function text(value)
    if value == nil then return 'null' end
    return tostring(value)
end

local function join_list(value)
    if type(value) ~= 'table' then return '' end
    local items = {}
    for _, item in ipairs(value) do items[#items + 1] = tostring(item) end
    return table.concat(items, ',')
end

local function write_result()
    local raw = mp.get_property('audio-av3a-content-info')
    local info = type(raw) == 'string' and utils.parse_json(raw) or nil
    local params = mp.get_property_native('audio-params') or {}
    local file = assert(io.open(o.out, 'wb'))
    if type(info) ~= 'table' then
        file:write('content_info=unavailable\n')
    else
        local contents = type(info.contents) == 'table' and #info.contents or 0
        local objects = type(info.objects) == 'table' and #info.objects or 0
        file:write('content_info.version=' .. text(info.version) .. '\n')
        file:write('content_info.status=' .. text(info.status) .. '\n')
        file:write('content_info.render=' .. text(info.render) .. '\n')
        file:write('content_info.render_modes='
            .. join_list(info.render_modes) .. '\n')
        file:write('content_info.speaker_layout='
            .. text(info.speaker_layout) .. '\n')
        file:write('content_info.content_in_native='
            .. text(info.content_in_native) .. '\n')
        file:write('content_info.selected=' .. text(info.selected) .. '\n')
        file:write('content_info.applied=' .. text(info.applied) .. '\n')
        file:write('content_info.contents=' .. tostring(contents) .. '\n')
        file:write('content_info.objects=' .. tostring(objects) .. '\n')
    end
    file:write('audio.samplerate=' .. text(params.samplerate) .. '\n')
    file:write('audio.channels=' .. text(params['channel-count']) .. '\n')
    file:write('audio.layout=' .. text(params.channels) .. '\n')
    file:write('audio.format=' .. text(params.format) .. '\n')
    file:write('option.render='
        .. text(mp.get_property('ad-av3a-render')) .. '\n')
    file:write('option.content='
        .. text(mp.get_property('ad-av3a-content')) .. '\n')
    file:write('file_option.content='
        .. text(mp.get_property('file-local-options/ad-av3a-content')) .. '\n')
    file:close()
end

local function poll()
    local raw = mp.get_property('audio-av3a-content-info')
    attempts = attempts + 1
    if (type(raw) == 'string' and #raw > 0) or attempts >= 40 then
        write_result()
        mp.commandv('quit')
        return
    end
    mp.add_timeout(0.05, poll)
end

mp.register_event('file-loaded', function()
    mp.add_timeout(0.05, poll)
end)
