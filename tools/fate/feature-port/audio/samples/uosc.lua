-- FATE 专用 uosc 接收桩：脚本名必须是 uosc，只记录菜单 JSON。
local mp = require 'mp'
local path = os.getenv('AV10_MENU_OUT')
local function save(payload)
    if not path then return end
    local file = io.open(path, 'wb')
    if not file then return end
    file:write(tostring(payload or ''))
    file:close()
end
mp.register_script_message('open-menu', save)
mp.register_script_message('update-menu', save)
