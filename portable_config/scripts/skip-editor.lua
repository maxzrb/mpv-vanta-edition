--[[
  * skip-editor.lua v.1.0.0
  * 本地片头片尾编辑与撤销的稳定菜单入口。
]]

local mp = require 'mp'

local function forward(command)
    return function(...)
        mp.commandv('script-message-to', 'episode_preferences', command, ...)
    end
end

mp.register_script_message('edit', forward('editor-edit'))
mp.register_script_message('confirm', forward('editor-confirm'))
mp.register_script_message('cancel', forward('editor-cancel'))
mp.register_script_message('undo', forward('editor-undo'))
mp.register_script_message('remove-range', forward('editor-remove-range'))
mp.register_script_message('clear', forward('editor-clear'))
mp.register_script_message('toggle-auto', forward('editor-toggle-auto'))
mp.register_script_message('refresh', forward('editor-refresh'))
mp.register_script_message('select-handle', forward('editor-select-handle'))
mp.register_script_message('move-handle', forward('editor-move-handle'))
mp.register_script_message('skip-now', forward('editor-skip-now'))
