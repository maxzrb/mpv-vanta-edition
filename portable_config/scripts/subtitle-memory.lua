--[[
  * subtitle-memory.lua v.1.0.0
  * 外部字幕身份记忆的稳定菜单入口，状态由 episode-preferences.lua 统一发布。
]]

local mp = require 'mp'

local function forward(command)
    return function(...)
        mp.commandv('script-message-to', 'episode_preferences', command, ...)
    end
end

mp.register_script_message('forget-current', forward('forget-subtitle-memory'))
mp.register_script_message('restore-current', forward('restore-external'))
mp.register_script_message('refresh', forward('refresh-subtitle-memory'))
