local mp = require 'mp'
local pending

local function failure_reason(path)
    local file = io.open(path, 'rb')
    if not file then return '无法读取镜像文件' end
    file:seek('set', 16 * 2048)
    local headers = file:read(48 * 2048) or ''
    file:close()
    for offset = 1, #headers - 5, 2048 do
        local tag = headers:sub(offset + 1, offset + 5)
        if tag == 'CD001' or tag == 'NSR02' or tag == 'NSR03' then
            return '镜像可读，蓝光和 DVD 读取器均未能打开可播放标题'
        end
    end
    return '未找到 ISO 9660 或 UDF 卷标识'
end

mp.register_event('start-file', function() pending = nil end)
mp.add_hook('on_load_fail', 50, function()
    if mp.get_property('stream-open-filename') ~= 'bd://' then return end
    local bd = mp.get_property('bluray-device', '')
    if bd == '' or bd ~= mp.get_property('dvd-device', '') then return end
    if bd:lower():match('%.iso$') and not bd:find('://',1,true) then pending = bd end
    mp.set_property('stream-open-filename','dvd://')
end)
mp.register_event('end-file', function(event)
    if pending and event.reason == 'error' then
        local text = failure_reason(pending)
        mp.msg.error(text)
        mp.osd_message(text, 5)
    end
    pending = nil
end)
