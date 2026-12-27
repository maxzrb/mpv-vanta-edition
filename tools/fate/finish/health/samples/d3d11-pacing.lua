-- 固定输入取自 120 帧 SDR ACM 窗口。只记录实际写入，跳过策略内部状态。
local install = dofile(arg[1])
local key = 'd3d11-sync-interval'
local props, events, observers, writes = {}, {}, {}, {}
local mp = {}
function mp.get_property_native(name) return props[name] end
function mp.set_property_native(name, value)
    assert(name == 'file-local-options/' .. key and (value == 0 or value == 1))
    if props.reject then return nil, '拒绝写入' end
    writes[#writes + 1] = value
    props[key] = value
    props['option-info/' .. key .. '/set-locally'] = true
    return true
end
function mp.observe_property(name, _, fn) observers[name] = fn end
function mp.unobserve_property(fn)
    for name, cb in pairs(observers) do if cb == fn then observers[name] = nil end end
end
function mp.register_event(name, fn) events[name] = fn end
local function change(name, value)
    props[name] = value
    if observers[name] then observers[name](name, value) end
end
local function sample(total, process)
    change('user-data/render-load', {total = total, process = process})
end
local function hot() sample(99, 38) end
local function begin()
    props = {
        [key] = 1, ['container-fps'] = 120, ['display-fps'] = 165,
        ['user-data/adaptive-quality/gpu'] = 'AMD Radeon RX 6600',
        ['user-data/color-target/pipeline'] = 'hq', ['user-data/color-target/signal'] = 'sdr',
        ['user-data/color-target/mode'] = 'sdr-acm', ['current-vo'] = 'gpu-next',
        ['current-gpu-context'] = 'd3d11', ['hwdec-current'] = 'd3d11va',
        ['video-sync'] = 'audio', ['d3d11-flip'] = true, ['swapchain-depth'] = 2,
        ['window-maximized'] = false, ['window-minimized'] = false,
        focused = true, fullscreen = false, speed = 1, interpolation = false,
        ['frame-drop-count'] = 4, ['decoder-frame-drop-count'] = 0, ['vo-delayed-frame-count'] = 0,
    }
    writes = {}
end
local function finish(label)
    events['end-file']()
    for name in pairs(observers) do assert(name == 'user-data/render-load', name) end
    io.write(label, ' writes=', #writes == 0 and '-' or table.concat(writes, ','), ' final=', props[key], '\n')
end
install(mp, {verbose = function() end, warn = function() writes[#writes + 1] = 'warn' end})
begin()
sample(84, 38); sample(99, 72); sample(nil, nil)
finish('idle-or-self')
begin()
hot(); hot(); change('focused', false); assert(props[key] == 0); hot()
assert(props[key] == 1); change('focused', true); hot()
change('fullscreen', true); hot()
finish('focus-and-fullscreen')
begin()
hot(); change('focused', false); change('focused', true); hot()
assert(props[key] == 0)
finish('brief-focus-change')
begin()
hot(); sample(70, 37); hot(); sample(nil, nil)
finish('pressure')
begin()
hot(); change(key, 2); hot()
finish('manual')
begin()
props.reject = true; hot(); hot()
finish('write-error')
for _, name in ipairs({'frame-drop-count', 'decoder-frame-drop-count', 'vo-delayed-frame-count'}) do
    begin(); hot(); change(name, props[name]); change(name, props[name] + 1); hot()
    finish(name)
end
for _, pair in ipairs({
    {'user-data/sync-health/unstable', true}, {'display-fps', 120}, {'video-sync', 'display-resample'},
    {'user-data/color-target/mode', 'hdr-scrgb'}, {'vf', {{name='format'}}}, {'interpolation', true},
}) do
    begin(); hot(); change(pair[1], pair[2])
    assert(props[key] == 1)
    finish('exit-' .. pair[1])
end
for _, pair in ipairs({
    {'option-info/' .. key .. '/set-from-commandline', true},
    {'option-info/' .. key .. '/set-locally', true}, {key, 0}, {'container-fps', 60},
    {'user-data/adaptive-quality/gpu', 'other'}, {'current-gpu-context', 'vulkan'},
    {'hwdec-current', 'no'}, {'user-data/color-target/signal', 'dv'},
    {'glsl-shaders', {'custom'}}, {'speed', 2}, {'window-maximized', true},
}) do
    begin(); change(pair[1],pair[2]); hot(); finish('skip-' .. pair[1])
end
begin(); hot(); finish('file-end')
begin(); hot(); events.shutdown(); finish('shutdown')
