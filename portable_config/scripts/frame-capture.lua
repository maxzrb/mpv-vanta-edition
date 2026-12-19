-- 旋转和精确跳转都会重建当前帧。等播放核心提交新帧后再执行单张截图。
local mp = require 'mp'
local pending = {}

local function capture(mode)
    local ok, err = mp.commandv('screenshot', mode)
    if not ok then mp.msg.error('截图失败：' .. tostring(err)) end
end

local function flush()
    if mp.get_property_bool('seeking') then return end
    local requests = pending
    pending = {}
    for _, mode in ipairs(requests) do capture(mode) end
end

mp.register_script_message('capture', function(mode)
    if mode ~= 'video' and mode ~= 'subtitles' then return end
    if mp.get_property_bool('seeking') then
        pending[#pending + 1] = mode
    else
        capture(mode)
    end
end)
mp.register_event('playback-restart', flush)
mp.register_event('end-file', function() pending = {} end)
