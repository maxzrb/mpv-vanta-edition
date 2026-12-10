-- 重放固定诊断快照；队列设置和实际接收上限由真实核心处理。
local mp = require 'mp'
local original = mp.get_property_number
local sensors = {
    ['video-queue-pump-ticks'] = 'pump', ['video-queue-bound-ticks'] = 'bound',
    ['video-queue-starved-ticks'] = 'starved', ['frame-drop-count'] = 'dropped',
    ['video-decoded-frame-count'] = 'decoded', ['video-presented-frame-count'] = 'presented',
    ['video-upload-total-ns'] = 'upload',
}
mp.get_property_number = function(name, fallback)
    local sensor = sensors[name]
    if sensor then
        local value = mp.get_property_native('user-data/fate-pool/' .. sensor)
        if type(value) == 'number' then return value end
    end
    return original(name, fallback)
end
dofile(mp.find_config_file('scripts/decode-performance.lua'))
