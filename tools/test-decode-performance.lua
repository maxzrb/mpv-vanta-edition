-- 验证资源不足、手动参数、硬解隔离和解码切换的所有权，不依赖视频文件。
local props, hooks, events, messages, writes, commands, observers = {}, {}, {}, {}, {}, {}, {}
local periodic, now = {}, 0
local total, available = 32 * 1024^3, 20 * 1024^3
local function Copy(t)
    if type(t) ~= 'table' then return t end
    local result = {}
    for k, v in pairs(t) do result[k] = Copy(v) end
    return result
end
local mp = {}
function mp.get_property_native(k, default) local v = props[k]; if v == nil then return default end; return Copy(v) end
function mp.get_property(k, default) local v = props[k]; if v == nil then return default end; return tostring(v) end
function mp.get_property_number(k, default) return tonumber(props[k]) or default end
function mp.get_property_bool(k, default)
    local v = props[k]
    if v == nil then return default end
    if type(v) == 'string' then
        if v == 'yes' or v == 'true' then return true end
        if v == 'no' or v == 'false' or v == '' then return false end
        return (tonumber(v) or 0) ~= 0
    end
    return not not v
end
function mp.set_property_native(k, v)
    writes[k] = Copy(v)
    if k:match('^file%-local%-options/') then props[k:sub(20)] = Copy(v) end
    return true
end
function mp.set_property(k, v)
    if k == 'file-local-options/vd-lavc-o' and v == '' then
        writes[k], props['vd-lavc-o'] = '', {}
    elseif k:match('^file%-local%-options/') then props[k:sub(20)] = v
    else props[k] = v end
    return true
end
function mp.add_hook(name, priority, callback)
    hooks[name] = hooks[name] or {}
    hooks[name][#hooks[name] + 1] = {priority = priority, callback = callback}
end
function mp.register_event(name, callback) events[name] = callback end
function mp.observe_property(name, _, callback)
    observers[name] = callback
    if name == 'current-tracks/video/decoder-desc' then events.observe = callback end
end
function mp.register_script_message(name, callback) messages[name] = callback end
function mp.add_key_binding(_, _, callback) events.toggle = callback end
function mp.command_native(command) commands[#commands + 1] = Copy(command) end
function mp.command(command)
    commands[#commands + 1] = command
    local threads = command:match('vd%-lavc%-threads%s+(%d+)')
    if threads then props['vd-lavc-threads'] = tonumber(threads) end
    local delay = command:match('vd%-lavc%-o%s+max_frame_delay=(%d+)')
    if delay then props['vd-lavc-o'] = props['vd-lavc-o'] or {}; props['vd-lavc-o'].max_frame_delay = delay end
    return true
end
function mp.add_timeout(_, callback) events.timeout = callback end
function mp.find_config_file(name)
    -- 仅隔离偏好写入，其余模块与真实播放器一致，包含进程的处理器预算。
    if name == 'script-modules/preference-store.lua' then return 'tools/test-preference-store-stub.lua' end
    if name:match('^script%-modules/[%w%-]+%.lua$') then return 'portable_config/' .. name end
end
function mp.get_time() return now end
function mp.add_periodic_timer(_, callback)
    periodic[#periodic + 1] = callback
    return {kill = function() end}
end
function mp.osd_message() end
package.loaded.mp = mp
package.loaded['mp.msg'] = {info = function() end, verbose = function() end,
    warn = function() end, error = function(e) error(e) end}
package.loaded['mp.options'] = {read_options = function() end}
package.loaded['mp.utils'] = {file_info = function(path) return path == 'local.mkv' and {} or nil end}
package.loaded.ffi = {os = 'Windows', cdef = function() end, sizeof = function() return 64 end,
    new = function() return {} end, load = function() return {GlobalMemoryStatusEx = function(data)
        data.total_phys, data.avail_phys = total, available; return 1
    end} end}
dofile('portable_config/scripts/decode-performance.lua')

local function RunHook(name)
    local list = hooks[name] or {}
    table.sort(list, function(a, b) return a.priority < b.priority end)
    for _, item in ipairs(list) do item.callback() end
end

local function Start(codec, policy, threads, avopts, decoder)
    if events['start-file'] then events['start-file']() end
    props = {['current-tracks/video'] = {codec = codec, ['demux-w'] = 3840, ['demux-h'] = 2160},
        ['vd-lavc-threads'] = threads or 0, ['vd-lavc-o'] = avopts or {}, hwdec = policy,
        ['property-list'] = {'video-decoded-frame-count', 'video-presented-frame-count'},
        path = 'local.mkv', ['time-pos'] = 12.5, pause = true, seekable = true,
        ['video-decoded-frame-count'] = 0, ['video-presented-frame-count'] = 0,
        vid = 1, aid = 2, sid = 3, ['secondary-sid'] = 'no'}
    if decoder then props.vd = decoder end
    writes, commands = {}, {}
    RunHook('on_loaded')
end
Start('hevc', 'no')
assert(props['vd-lavc-threads'] == 4 and writes['file-local-options/vd-lavc-threads'] == 4)
assert(props['vd-queue-enable'] == 'yes' and tonumber(props['vd-queue-max-samples']) == 3)

-- 没有核心诊断属性时保留自动线程，不能把旧核心误固定成 4 线程。
props['video-decoded-frame-count'] = nil
props['video-presented-frame-count'] = nil
props['property-list'] = {}
props['vd-lavc-threads'] = 0
RunHook('on_loaded')
assert(props['vd-lavc-threads'] == 0)

-- 动态线程梯子必须按实际供帧缺口一次升到 16 核预算上限 12，避免逐档多次重建。
local old_getenv = os.getenv
os.getenv = function(name)
    if name == 'NUMBER_OF_PROCESSORS' then return '16' end
    return old_getenv(name)
end
Start('hevc', 'no')
props.pause = false
now = 1.1
props['vd-lavc-threads'] = 0
RunHook('on_loaded')
props['container-fps'] = 60
-- 首次获知帧率时才建立观察窗口。此前缺少需求帧率，不能作为供帧不足的证据。
periodic[#periodic]()
assert(props['vd-lavc-threads'] == 4)
props['video-decoded-frame-count'] = 60
props['video-presented-frame-count'] = 0
now = 3.2
periodic[#periodic]()
assert(props['vd-lavc-threads'] == 12)
events['playback-restart']()
now = 4.3
periodic[#periodic]()
assert(props['vd-lavc-threads'] == 12)
props['video-decoded-frame-count'] = 120
now = 6.4
periodic[#periodic]()
assert(props['vd-lavc-threads'] == 12)
-- 只有倍帧滤镜占用视频链时推迟按吞吐重建。移除后必须用全新的观察窗口。
local function FilterPressure()
    local previous_time = now
    local ref = assert(io.open('tools/fate/ref/decode-filter-load', 'r'))
    local output = {}
    local function SetChain(chain)
        props.vf = chain
        if observers.vf then observers.vf('vf', Copy(chain)) end
    end
    local function Tick(delta, decoded)
        now = now + delta
        props['video-decoded-frame-count'] = decoded
        props['video-presented-frame-count'] = decoded
        periodic[#periodic]()
    end
    for _, case in ipairs(dofile('tools/fate/samples/decode-filter-load.lua')) do
        Start('ffv1', 'no')
        props.pause, props['container-fps'] = false, 24
        SetChain(case.chain)
        Tick(1.1, 0)
        Tick(2, 32)
        local active, rebuilds = props['vd-lavc-threads'], #commands
        if rebuilds > 0 then events['playback-restart']() end
        SetChain({})
        Tick(1.1, 52)
        assert(props['vd-lavc-threads'] == active, case.name)
        Tick(2, 84)
        output[#output+1] = ('%s threads=%d rebuilds=%d removed=%d'):format(
            case.name, active, rebuilds, props['vd-lavc-threads'])
        if #commands > 0 then events['playback-restart']() end
    end
    local expected = ref:read('*a')
    ref:close()
    local actual = table.concat(output, '\n') .. '\n'
    assert(actual == expected, actual)
    io.write(actual)
    now = previous_time
end
FilterPressure()
os.getenv = old_getenv

-- 通用准入池按帧字节开档；达到五帧上限后，压力不会触发只涨内存的空升档。
Start('hevc', 'no')
props.pause = false
props['video-params'] = {w = 3840, h = 2160, pixelformat = 'yuv420p10le'}
props['container-fps'] = 30
props['current-tracks/video']['decoder-desc'] = 'HEVC 主配置'
events.observe()
-- 解码器描述可先到，首帧确认软解之前保持初始准入量。
assert(tonumber(props['vd-queue-max-samples']) == 3)
props['hwdec-current'] = 'no'
events['playback-restart']()
assert(tonumber(props['vd-queue-max-samples']) == 5)
assert(tonumber(props['vd-queue-max-bytes']) == 256 * 1024 * 1024)
props['video-queue-pump-ticks'] = 100
props['video-queue-bound-ticks'] = 90
props['video-queue-starved-ticks'] = 0
props['frame-drop-count'] = 5
props['video-decoded-frame-count'] = 80
props['video-presented-frame-count'] = 40
now = 8.5
periodic[#periodic]()
assert(tonumber(props['vd-queue-max-bytes']) == 256 * 1024 * 1024)

Start('vp9', 'no', 0, nil, 'libvpx-vp9')
assert(props['vd-lavc-threads'] == 4)
Start('av1', 'no', 8)
assert(props['vd-lavc-threads'] == 8 and props['vd-lavc-o'].max_frame_delay == nil)
Start('av1', 'no', 0, {max_frame_delay = '12'})
assert(props['vd-lavc-threads'] == 4 and props['vd-lavc-o'].max_frame_delay == '12')
available = 512 * 1024^2
Start('av1', 'no')
assert(props['vd-lavc-threads'] == 4 and props['vd-lavc-o'].max_frame_delay == nil)
available = 20 * 1024^3
Start('av1', 'd3d11va')
assert(props['vd-lavc-threads'] == 0 and props['vd-lavc-o'].max_frame_delay == nil)
Start('av1', 'no', 8)
props['vd-lavc-threads'], props.vd = 0, 'libaom-av1'
RunHook('on_loaded')
assert(props['vd-lavc-threads'] == 4 and props['vd-lavc-o'].max_frame_delay == nil)
Start('av1', 'auto-safe')
props['current-tracks/video']['decoder-desc'] = 'Alliance for Open Media AV1'
props['hwdec-current'] = 'd3d11va'
props['video-params'] = {w = 3840, h = 2160, pixelformat = 'd3d11'}
events.observe()
assert(props['vd-lavc-o'].max_frame_delay == nil and #commands == 0)
Start('av1', 'no', 0, {skip_loop_filter = 'default'})
assert(props['vd-lavc-threads'] == 4 and props['vd-lavc-o'].max_frame_delay == nil)
assert(props['vd-lavc-o'].skip_loop_filter == 'default')
props['vd-lavc-o'].other_user_option = 'a,b=c'
props['file-local-options'] = {'target-trc', 'vf'}
props['option-info/target-trc/set-locally'], props['option-info/vf/set-locally'] = true, true
props['file-local-options/target-trc'], props['file-local-options/vf'] = 'scrgb', 'format=yuv444p12'
messages['decode-performance-hwdec']('auto-safe')
assert(#commands == 1 and commands[1][1] == 'playlist-play-index')
assert(commands[1][2] == 'current' and commands[1][3] == true)
assert(props.hwdec == 'no')
RunHook('on_load')
assert(props.start == '12.5' and props.pause == true)
assert(props['vd-lavc-o'].max_frame_delay == nil)
assert(props['vd-lavc-o'].other_user_option == 'a,b=c')
assert(props['vd-lavc-threads'] == 0)
assert(props['file-local-options/target-trc'] == 'scrgb' and props['file-local-options/vf'] == 'format=yuv444p12')
assert(props.vid == 1 and props.aid == 2 and props.sid == 3 and props['secondary-sid'] == 'no')
RunHook('on_loaded')
Start('av1', 'no')
messages['decode-performance-hwdec']('auto-safe')
RunHook('on_load')
assert(writes['file-local-options/vd-lavc-o'] == '' and next(props['vd-lavc-o']) == nil)
RunHook('on_loaded')

-- 普通视频必须在可定位位置上重建，不能直接 set 当前 hwdec。
Start('hevc', 'auto-safe')
props['hwdec-current'] = 'd3d11va'
props['hr-seek'] = 'no'
messages['decode-performance-hwdec']('no')
assert(#commands == 1 and commands[1][1] == 'playlist-play-index' and props.hwdec == 'auto-safe')
RunHook('on_load')
assert(props.hwdec == 'no' and props.start == '12.5' and props.pause == true)
assert(props['hr-seek'] == 'yes')
RunHook('on_loaded')
assert(props['vd-lavc-threads'] == 4)
events['playback-restart']()
assert(props['hr-seek'] == 'no')

-- 重载期间再次选择只排队，当前事务完成后再重建一次。
Start('hevc', 'auto-safe')
messages['decode-performance-hwdec']('no')
assert(#commands == 1)
events['end-file']({reason = 'stop'})
messages['decode-performance-hwdec']('auto-safe')
assert(#commands == 1)
events['start-file']()
RunHook('on_load')
assert(props.hwdec == 'no')
RunHook('on_loaded')
assert(events.timeout)
events.timeout()
assert(#commands == 2 and commands[2][1] == 'playlist-play-index')
RunHook('on_load')
RunHook('on_loaded')

-- 新文件打开失败后必须释放事务，空闲时再选解码方式可立即生效。
Start('hevc', 'auto-safe')
messages['decode-performance-hwdec']('no')
events['end-file']({reason = 'stop'})
events['start-file']()
RunHook('on_load')
events['end-file']({reason = 'error'})
props = {hwdec = 'auto-safe'}
messages['decode-performance-hwdec']('no')
assert(props.hwdec == 'no' and #commands == 1)

-- 加载期间停止与尚未开始加载就回到空闲，均不能遗留排队请求。
for _, started in ipairs({true, false}) do
    Start('hevc', 'auto-safe')
    messages['decode-performance-hwdec']('no')
    messages['decode-performance-hwdec']('auto-safe')
    events['end-file']({reason = 'stop'})
    if started then
        events['start-file']()
        events['end-file']({reason = 'stop'})
    else
        props['idle-active'] = true
        observers['idle-active']('idle-active', true)
    end
    props = {hwdec = 'auto-safe'}
    messages['decode-performance-hwdec']('no')
    assert(props.hwdec == 'no' and #commands == 1)
end

-- 完成加载后排队的零延迟回调，不得覆盖更新的用户选择或影响下一文件。
for _, interrupt in ipairs({'choice', 'file', 'stop'}) do
    Start('hevc', 'auto-safe')
    messages['decode-performance-hwdec']('no')
    messages['decode-performance-hwdec']('auto-safe')
    RunHook('on_load')
    RunHook('on_loaded')
    local stale = events.timeout
    if interrupt == 'choice' then
        messages['decode-performance-hwdec']('no')
    elseif interrupt == 'file' then
        events['start-file']()
        props.path = 'next.mkv'
    else
        events['end-file']({reason = 'stop'})
    end
    local count = #commands
    stale()
    assert(#commands == count)
    if interrupt == 'choice' then RunHook('on_load'); RunHook('on_loaded') end
end

-- 不可定位的直播流不能中途破坏解码器；保留当前播放并让选择下次生效。
Start('hevc', 'd3d11va')
props.seekable = false
messages['decode-performance-hwdec']('no')
assert(#commands == 0 and props.hwdec == 'd3d11va')

-- 没有活动视频时不需要重建，可直接设置全局解码策略。
props = {hwdec = 'auto-safe'}
commands = {}
messages['decode-performance-hwdec']('no')
assert(props.hwdec == 'no' and #commands == 0)
messages['decode-performance-hwdec']('auto-safe')
assert(props.hwdec == 'auto-safe')

props = {hwdec = 'no'}
RunHook('on_load')
assert(props.hwdec == 'auto-safe')
props = {hwdec = 'd3d11va', ['option-info/hwdec/set-locally'] = true}
RunHook('on_load')
assert(props.hwdec == 'd3d11va')
io.write('PASS 编码隔离／安全重建／正常卸载不解锁／失败与停止清理／过期回调隔离／不可定位保护\n')
