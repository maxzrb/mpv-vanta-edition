-- 在真实双音轨样例上切换音轨并重建一次直通链，记录换轨保护后的可播放状态。
local mp = require 'mp'
local out_path = os.getenv('AV10_FATE_OUT')
local done = false

local function value(name)
    local ok, result = pcall(mp.get_property_native, name)
    if not ok then result = mp.get_property(name, '') end
    if type(result) == 'boolean' then return result and 'yes' or 'no' end
    return result == nil and '' or tostring(result)
end

mp.register_event('file-loaded', function()
    if done then return end
    done = true
    local aid_before = value('aid')
    mp.add_timeout(0.35, function()
        mp.commandv('cycle', 'audio')
        mp.add_timeout(0.35, function()
            local aid_after = value('aid')
            mp.commandv('script-message-to', 'audio_passthrough', 'reapply')
            mp.add_timeout(0.35, function()
                local lines = {
                    'aid_before=' .. aid_before,
                    'aid_after=' .. aid_after,
                    'aid_final=' .. value('aid'),
                    'codec=' .. value('audio-codec-name'),
                    'format=' .. value('audio-out-params/format'),
                    'seeking=' .. value('seeking'),
                    'idle=' .. value('idle-active'),
                    'guard_phase=' .. value('user-data/audio-switch-guard/phase'),
                }
                local file = assert(io.open(out_path, 'wb'))
                file:write(table.concat(lines, '\n') .. '\n')
                file:close()
                mp.commandv('quit')
            end)
        end)
    end)
end)
