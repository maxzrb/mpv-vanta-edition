-- 音频控制 FATE 探针：只读取真实 mpv 状态，不实现被测逻辑。
local mp = require 'mp'
local case = os.getenv('AV10_FATE_CASE') or ''
local out_path = os.getenv('AV10_FATE_OUT')
local done = false

local function value(name, default)
    local ok, v = pcall(mp.get_property_native, name, default)
    if not ok then v = mp.get_property(name, default) end
    if type(v) == 'boolean' then return v and 'yes' or 'no' end
    return v == nil and '' or tostring(v)
end

local function number(name)
    return string.format('%.3g', tonumber(mp.get_property(name, '0')) or 0)
end

local function write_lines(lines)
    local file = assert(io.open(out_path, 'wb'))
    file:write(table.concat(lines, '\n') .. '\n')
    file:close()
end

local function finish(lines)
    write_lines(lines)
    mp.commandv('quit')
end

mp.register_event('file-loaded', function()
    if done then return end
    done = true
    mp.add_timeout(0.2, function()
        if case == 'vst3' then
            local labels = {}
            for _, filter in ipairs(mp.get_property_native('af') or {}) do
                labels[#labels + 1] = tostring(filter.label or filter.name or '')
            end
            local status_path = out_path .. '.status.json'
            local ok = mp.commandv('af-command', 'vst3-2', 'write-status', status_path)
            os.remove(status_path)
            finish({
                'case=vst3',
                'af_count=' .. tostring(#labels),
                'af_labels=' .. table.concat(labels, ','),
                'status_command=' .. tostring(ok == true),
            })
            return
        end

        mp.commandv('script-message-to', 'audio_passthrough', 'set', 'home')
        mp.add_timeout(0.3, function()
            finish({
                'case=' .. case,
                'mode=' .. value('user-data/audio-passthrough/mode'),
                'enabled=' .. value('user-data/audio-passthrough/enabled'),
                'detail=' .. value('user-data/audio-passthrough/detail'),
                'exclusive=' .. value('audio-exclusive'),
                'channels=' .. value('audio-channels'),
                'buffer=' .. number('audio-buffer'),
            })
        end)
    end)
end)
