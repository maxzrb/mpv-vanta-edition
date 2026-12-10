-- 固定快照只替换过载传感输入；解码、定位、轨道及事件使用真实 mpv。
local mp = require 'mp'
local original = mp.get_property_number
local sensors = {avsync = 'lag', ['frame-drop-count'] = 'dropped', ['container-fps'] = 'fps'}
local rate, decoded, sampled_at = nil, 0, mp.get_time()
mp.observe_property('user-data/fate-overload/decode_rate', 'number', function(_, value)
    local now = mp.get_time()
    decoded = decoded + (now - sampled_at) * (rate or 0)
    rate, sampled_at = value, now
end)
mp.get_property_number = function(name, fallback)
    if name == 'video-decoded-frame-count' and rate then
        return math.floor(decoded + (mp.get_time() - sampled_at) * rate)
    end
    local sensor = sensors[name]
    if sensor then
        local value = mp.get_property_native('user-data/fate-overload/' .. sensor)
        if type(value) == 'number' then return value end
    end
    return original(name, fallback)
end
dofile(mp.find_config_file('scripts/decode-performance.lua'))
