-- 生产 quality.lua 的隔离集成样例；固定输入只需给出配置根与运行目录。
local cfg = assert(arg[1], '缺少隔离配置目录')
local work = assert(arg[2], '缺少运行目录')

local props = {
    scale = 'ewa_lanczossharp',
    cscale = 'spline36',
    dscale = 'catmull_rom',
    ['scale-antiring'] = 0.5,
    ['sigmoid-upscaling'] = true,
    deband = false,
    interpolation = false,
    ['video-sync'] = 'audio',
    vf = {},
    ['glsl-shaders'] = {},
    ['video-params'] = {
        w = 854, h = 480, gamma = 'bt.1886', primaries = 'bt.709',
        colormatrix = 'bt.709', colorlevels = 'limited',
    },
    ['video-dec-params'] = {gamma = 'bt.1886', colormatrix = 'bt.709'},
    ['video-target-params'] = {gamma = 'gamma2.4'},
    ['osd-dimensions'] = {w = 1920, h = 1080, ml = 0, mr = 0, mt = 0, mb = 0},
    ['current-tracks/video'] = {id = 1, type = 'video', image = false},
    ['user-data/mvc-3d/state'] = {active = false},
    ['dovi-tunnel'] = false,
    ['inverse-tone-mapping'] = false,
    path = '',
    ['working-directory'] = 'C:/media',
    ['container-fps'] = 24,
    ['estimated-vf-fps'] = 24,
    ['display-fps'] = 60,
    ['estimated-display-fps'] = 60,
    ['video-bitrate'] = 2000000,
    ['profile-list'] = {
        {name = 'Performance-Balanced'},
        {name = 'Performance-HighQuality'},
    },
    ['user-data/video-visual'] = {},
    ['user-data/quality'] = {},
    vid = 1,
    ['video-frame-info/interlaced'] = false,
    speed = 1,
    ['play-direction'] = 'forward',
    pause = false,
    seeking = false,
    ['core-idle'] = false,
    ['paused-for-cache'] = false,
    ['frame-drop-count'] = 0,
    ['mistimed-frame-count'] = 0,
    ['vo-delayed-frame-count'] = 0,
    avsync = 0,
    ['time-pos'] = 0,
    ['d3d11-adapter'] = '',
}

local messages, events, observers, timers, periodic, errors = {}, {}, {}, {}, {}, {}
local clock, fs_ready = 0, false

local function copy(value)
    if type(value) ~= 'table' then return value end
    local result = {}
    for key, item in pairs(value) do result[key] = copy(item) end
    return result
end

local function json(value)
    if type(value) == 'table' then
        local keys = {}
        for key in pairs(value) do keys[#keys + 1] = key end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        local array = #keys > 0 and keys[#keys] == #keys
        local out = {}
        for _, key in ipairs(keys) do
            out[#out + 1] = array and json(value[key])
                or json(tostring(key)) .. ':' .. json(value[key])
        end
        return (array and '[' or '{') .. table.concat(out, ',') .. (array and ']' or '}')
    elseif type(value) == 'string' then
        return '"' .. value:gsub('\\', '\\\\'):gsub('"', '\\"') .. '"'
    elseif type(value) == 'number' then
        return string.format('%.12g', value)
    elseif type(value) == 'boolean' then
        return value and 'true' or 'false'
    end
    return 'null'
end

local function parse(text)
    local result = {}
    for key, value in text:gmatch('"([^"]+)"%s*:%s*([^,}]+)') do
        if value == 'true' then
            result[key] = true
        elseif value == 'false' then
            result[key] = false
        elseif value:sub(1, 1) == '"' then
            result[key] = value:sub(2, -2):gsub('\\"', '"')
        else
            result[key] = tonumber(value) or value
        end
    end
    return result
end

local mp = {}
local visual_reads = 0
function mp.get_property_native(key, default)
    if key == 'video-params' or key == 'video-target-params' or key == 'glsl-shaders' then
        visual_reads = visual_reads + 1
    end
    if props[key] == nil then return default end
    return props[key]
end
function mp.get_property_bool(key, default)
    local value = props[key]
    if value == nil then return default end
    return value == true or value == 'yes'
end
function mp.get_property_number(key, default)
    local value = tonumber(props[key])
    if value == nil then return default end
    return value
end
function mp.get_property(key, default)
    local value = props[key]
    if value == nil then return default end
    return tostring(value)
end
local status_writes, shader_writes = 0, 0
local refuse_motion=false
function mp.set_property_native(key, value)
    if refuse_motion and key=='interpolation' and value=='motion' then return nil,'拒绝运动补偿' end
    if key:match('^user%-data/') then status_writes = status_writes + 1 end
    if key == 'glsl-shaders' then shader_writes = shader_writes + 1 end
    props[key] = value
    return true
end
function mp.set_property(key, value)
    props[key] = value
    return true
end
function mp.command_native(command)
    if command[1] == 'expand-path' then
        local path = command[2]
        if path == '~~exe_dir/' then return work .. '/app/' end
        if path:sub(1, 3) == '~~/' then return cfg .. '/' .. path:sub(4) end
        return path
    end
    return nil
end
function mp.commandv() end
function mp.command() return true end
function mp.osd_message() end
function mp.enable_messages() end
function mp.get_time() return clock end
function mp.get_script_directory() return cfg .. '/scripts' end
function mp.find_config_file(name) return cfg .. '/' .. name end
function mp.add_timeout(delay, callback)
    local timer = {due = clock + (tonumber(delay) or 0), callback = callback, killed = false}
    function timer:kill() self.killed = true end
    timers[#timers + 1] = timer
    return timer
end
function mp.add_periodic_timer(interval, callback)
    local timer = {interval = interval, callback = callback, killed = false}
    function timer:kill() self.killed = true end
    periodic[#periodic + 1] = timer
    return timer
end
function mp.register_script_message(name, callback) messages[name] = callback end
function mp.register_event(name, callback)
    events[name] = events[name] or {}
    events[name][#events[name] + 1] = callback
end
function mp.observe_property(name, _, callback)
    observers[name] = observers[name] or {}
    observers[name][#observers[name] + 1] = callback
end

package.loaded.mp = mp
package.loaded['mp.msg'] = {
    error = function(text) errors[#errors + 1] = tostring(text) end,
    warn = function() end,
    info = function() end,
    debug = function() end,
}
package.loaded['mp.options'] = nil
package.loaded['mp.utils'] = {
    format_json = json,
    parse_json = parse,
    join_path = function(left, right) return left .. '/' .. right:gsub('^/+', '') end,
    split_path = function(path)
        return path:match('^(.*)[/\\][^/\\]+$') or '.', path:match('([^/\\]+)$') or path
    end,
    file_info = function(path)
        if not fs_ready then return nil end
        local lowered = tostring(path):lower()
        if lowered:find('rife.dll', 1, true) or lowered:find('librife.dll', 1, true) then
            return nil
        end
        return {is_file = true, is_dir = false}
    end,
}

local function fire(name, ...)
    local callbacks = events[name] or {}
    for index = 1, #callbacks do callbacks[index](...) end
end
local function trigger(name, value)
    local callbacks = observers[name] or {}
    for index = 1, #callbacks do callbacks[index](name, value) end
end
local function run_timers(delta)
    local target = clock + delta
    while true do
        local chosen
        for index, timer in ipairs(timers) do
            if not timer.killed and timer.due <= target
                and (not chosen or timer.due < timers[chosen].due) then
                chosen = index
            end
        end
        if not chosen then break end
        local timer = table.remove(timers, chosen)
        clock = math.max(clock, timer.due)
        timer.callback()
    end
    clock = target
end
local function quality() return props['user-data/quality'] or {} end
local function adaptive() return props['user-data/adaptive-quality'] or quality().adaptive or {} end
local function ai() return props['user-data/ai-interpolation'] or quality().ai or {} end
local function glsl_has(fragment)
    for _, path in ipairs(props['glsl-shaders'] or {}) do
        if tostring(path):find(fragment, 1, true) then return true end
    end
    return false
end
local function vf_has(label)
    for _, filter in ipairs(props.vf or {}) do
        if filter.label == label and filter.enabled ~= false then return true end
    end
    return false
end
local function line(name, ...)
    local values = {...}
    for index, value in ipairs(values) do values[index] = tostring(value) end
    io.write(name .. '=' .. table.concat(values, ',') .. '\n')
end
local function fresh_file()
    messages['quality-reset']()
    fire('start-file')
    props['estimated-vf-fps'] = 24
    props['frame-drop-count'] = 0
    props['mistimed-frame-count'] = 0
    props['vo-delayed-frame-count'] = 0
    props.avsync = 0
    props['time-pos'] = 0
    props.vf = {}
    props['glsl-shaders'] = {}
    clock = 0
end

local rules_file = assert(io.open(cfg .. '/files/upscale-rules.json', 'wb'))
rules_file:write('{"enabled":false,"mode":"same","base":"off"}')
rules_file:close()

dofile(cfg .. '/scripts/quality.lua')
local q = quality()
line('default', q.state, adaptive().state, adaptive().superres_enabled,
    adaptive().superres_requested, adaptive().tier_requested,
    ai().state, tostring(ai().auto), #(props.vf or {}),
    props.scale, props.interpolation)

-- 同一秒内的逐帧通知只改变无关元数据，切换输出时仍须立即更新状态。
local function repeated_frames()
    -- 先发送首次观察值，再单独统计稳定播放期间的重复读取。
    trigger('video-target-params', props['video-target-params'])
    trigger('video-params', props['video-params'])
    status_writes, visual_reads = 0, 0
    for frame = 1, 30 do
        props['video-target-params'].par = 0 / 0
        props['video-params']['scene-avg'] = frame
        trigger('video-target-params', props['video-target-params'])
        trigger('video-params', props['video-params'])
        fire('video-reconfig')
    end
    return status_writes, visual_reads
end
local sdr_writes, sdr_reads = repeated_frames()
props['video-target-params'].gamma = 'pq'
trigger('video-target-params', props['video-target-params'])
local blocked = quality().visual_effects.waiting
local hdr_writes, hdr_reads = repeated_frames()
props['video-target-params'] = {gamma = 'gamma2.4'}
props['video-params']['scene-avg'] = nil
trigger('video-target-params', props['video-target-params'])
line('steady_frames', sdr_writes, blocked or 'nil', hdr_writes, quality().visual_effects.waiting or 'sdr')

line('steady_reads', sdr_reads, hdr_reads)
props['video-target-params'] = {gamma = 'scrgb', ['max-luma'] = 80}
trigger('video-target-params', props['video-target-params'])
props['inverse-tone-mapping'] = true
trigger('inverse-tone-mapping', true)
local inverse = quality().visual_effects.waiting
props['inverse-tone-mapping'] = false
trigger('inverse-tone-mapping', false)
local restored = quality().visual_effects.waiting
props['video-params']['dolby-vision-paired'] = true
trigger('video-params', props['video-params'])
local paired = quality().visual_effects.waiting
props['video-params']['dolby-vision-paired'] = nil
trigger('video-params', props['video-params'])
local unpaired = quality().visual_effects.waiting
props['video-target-params']['max-luma'] = 400
trigger('video-target-params', props['video-target-params'])
line('visual_route', inverse or 'sdr', restored or 'sdr', paired or 'sdr', unpaired or 'sdr',
    quality().visual_effects.waiting or 'sdr')
props['video-target-params'] = {gamma = 'gamma2.4'}
trigger('video-target-params', props['video-target-params'])
-- 外部着色器允许动态插入，输出校准仍在最后。自身写回的通知不能再触发重排。
props['glsl-shaders'] = {'display-tune.glsl', 'external-a.glsl', 'external-b.glsl'}
shader_writes = 0
trigger('glsl-shaders', props['glsl-shaders'])
trigger('glsl-shaders', props['glsl-shaders'])
line('shader_order', table.concat(props['glsl-shaders'], '>'), shader_writes)
props['glsl-shaders'] = {}
trigger('glsl-shaders', props['glsl-shaders'])
messages['quality-select']('fsrcnnx')
messages['quality-select']('rife-dml')
q = quality()
line('ai_missing', q.active.shader or 'nil', #(props.vf or {}),
    tostring(q.active.memc or 'nil'), ai().state, ai().reason)

fresh_file()
messages['upscale-rule']('base', 'fsrcnnx')
messages['upscale-rule']('enabled', 'yes')
q = quality()
line('rules_only', q.active.shader or 'nil', tostring(adaptive().owned),
    tostring(adaptive().superres_enabled), q.state)

messages['quality-adaptive']('state', 'on')
messages['quality-adaptive']('tier', 'high')
messages['quality-adaptive']('superres', 'off')
q = quality()
line('adaptive_superres_off', adaptive().state, adaptive().reason,
    tostring(adaptive().superres_requested), tostring(adaptive().superres_enabled),
    adaptive().tier_requested,
    q.active.shader or 'nil', tostring(adaptive().owned))

messages['quality-adaptive']('superres', 'on')
q = quality()
line('adaptive_master_on', adaptive().state, adaptive().profile,
    tostring(adaptive().superres_requested), tostring(adaptive().superres_enabled),
    q.active.shader or 'nil',
    tostring(adaptive().owned), props.scale, props.cscale, props.dscale)

messages['quality-adaptive']('superres', 'off')
q = quality()
line('adaptive_superres_off_rules_resume', adaptive().state, adaptive().reason,
    tostring(adaptive().superres_requested), tostring(adaptive().superres_enabled),
    q.active.shader or 'nil', glsl_has('FSRCNNX'), tostring(adaptive().owned))

messages['quality-adaptive']('superres', 'on')
q = quality()
line('adaptive_superres_on_again', adaptive().state,
    tostring(adaptive().superres_requested), tostring(adaptive().superres_enabled),
    q.active.shader or 'nil', tostring(adaptive().owned))

messages['upscale-rule']('enabled', 'no')
q = quality()
line('adaptive_master_off_release', adaptive().state, adaptive().profile,
    tostring(adaptive().superres_requested), tostring(adaptive().superres_enabled),
    q.active.shader or 'nil',
    glsl_has('FSRCNNX'), tostring(adaptive().owned), props.scale)

messages['upscale-rule']('enabled', 'yes')
line('adaptive_master_reapply', adaptive().state, adaptive().profile,
    quality().active.shader or 'nil', glsl_has('FSRCNNX'))

messages['quality-select']('artcnn')
messages['quality-adaptive']('refresh')
line('manual_takeover', adaptive().state, quality().active.shader or 'nil',
    tostring(adaptive().owned), glsl_has('ArtCNN'))
messages['upscale-rule']('enabled', 'no')
line('manual_preserved', quality().active.shader or 'nil', glsl_has('ArtCNN'),
    tostring(adaptive().owned))

fresh_file()
messages['quality-adaptive']('state', 'off')
fs_ready = true
messages['quality-ai']('refresh')
messages['quality-ai']('guard', 'on')
messages['quality-ai']('state', 'auto')
q = quality()
line('ai_auto_warming', ai().state, ai().preset, ai().backend,
    ai().warmup_phase, tostring(vf_has('quality-memc')), props.interpolation)

fire('log-message', {prefix = 'vapoursynth', level = 'debug', text = 'initialized.\n'})
fire('playback-restart')
props['estimated-vf-fps'] = 48
trigger('estimated-vf-fps', 48)
q = quality()
line('ai_auto_active', ai().state, ai().warmup_phase,
    q.active.memc or 'nil', tostring(vf_has('quality-memc')),
    props.interpolation, tostring(ai().owned))

clock = 20
props['time-pos'] = 40
props['frame-drop-count'] = 3
props.avsync = 0.01
periodic[2].callback()
clock = 22
props['time-pos'] = 42
props['frame-drop-count'] = 6
periodic[2].callback()
clock = 24
props['time-pos'] = 44
props['frame-drop-count'] = 9
periodic[2].callback()
clock = 26
props['time-pos'] = 46
props['frame-drop-count'] = 12
periodic[2].callback()
clock = 28
props['time-pos'] = 48
props['frame-drop-count'] = 15
periodic[2].callback()
clock = 30
props['time-pos'] = 50
props['frame-drop-count'] = 18
periodic[2].callback()
q = quality()
line('ai_guard_fallback', ai().state, ai().reason, tostring(ai().blocked),
    tostring(ai().fallback), q.active.memc or 'nil',
    tostring(vf_has('quality-memc')), props.interpolation)

messages['quality-ai']('retry')
props['estimated-vf-fps'] = 24
fire('log-message', {prefix = 'vapoursynth', level = 'debug', text = 'initialized.\n'})
fire('playback-restart')
run_timers(13)
q = quality()
line('ai_warmup_timeout', ai().state, ai().warmup_phase,
    tostring(vf_has('quality-memc')), q.active.memc or 'nil')

-- 旧核心没有运动接口时不得更改同步、卸下滤镜或偷偷改用轻量混帧。
fresh_file()
props['current-vo']='gpu-next'
messages['quality-interpolation']('motion')
line('motion_missing', quality().state, props.interpolation, props['video-sync'])
props['option-info/motion-algo']={choices={'gather','visualize'}}
props['current-vo']='gpu'
messages['quality-interpolation']('motion')
line('motion_wrong_vo', quality().state, props.interpolation, props['video-sync'])
props['current-vo']='gpu-next'
refuse_motion=true
messages['quality-interpolation']('motion')
refuse_motion=false
line('motion_write_failed', quality().state, props.interpolation, props['video-sync'])
messages['quality-interpolation']('motion')
line('motion_on', props.interpolation, props['video-sync'], #props.vf)
messages['quality-interpolation']()
line('motion_light', props.interpolation, props['video-sync'], #props.vf)
messages['quality-interpolation']('motion')
messages['quality-disable']('vs-memc')
line('motion_off', props.interpolation, props['video-sync'], #props.vf)
props['video-sync']='display-vdrop'
messages['quality-interpolation']('motion')
props['video-sync']='display-tempo'
messages['quality-interpolation']('motion')
line('motion_external_sync', props.interpolation, props['video-sync'])
messages['quality-interpolation']('motion')
messages['quality-clear-filters']()
line('motion_clear', props.interpolation, props['video-sync'])
props['video-sync']='audio'
messages['quality-interpolation']('motion')
fire('end-file')
line('motion_next', props.interpolation, props['video-sync'])

-- 从内置模式换到 VS 时，失败要恢复原值，不能替用户改同步选项。
messages['quality-ai']('state','off')
fresh_file()
local function vs_ready()
    fire('log-message',{prefix='vapoursynth',level='debug',text='initialized.\n'})
    fire('playback-restart')
end
local function vs_fail()
    fire('log-message',{prefix='vapoursynth',level='error',text='初始化失败\n'})
    run_timers(0.1)
end
local function modes(name)
    line(name,props.interpolation,props['video-sync'],vf_has('quality-memc'),vf_has('quality-upscale'))
end
props.interpolation=true
messages['quality-select']('mvt')
vs_fail()
modes('motion_vs_external')
props.interpolation=false
fresh_file()
messages['quality-interpolation']('motion')
messages['quality-select']('mvt')
vs_fail()
modes('motion_vs_fail')
messages['quality-select']('mvt')
vs_ready()
modes('motion_vs_ready')
refuse_motion=true
messages['quality-interpolation']('motion')
refuse_motion=false
modes('motion_vs_refuse')
messages['quality-interpolation']('yes')
modes('motion_vs_light')
messages['quality-interpolation']('motion')
messages['quality-select']('uai-dml')
vs_fail()
modes('motion_unrelated_fail')
messages['quality-select']('mvt')
messages['quality-select']('uai-dml')
vs_fail()
modes('motion_vs_retry_fail')
messages['quality-interpolation']('motion')
messages['quality-interpolation']('yes')
messages['quality-select']('mvt')
props['video-sync']='display-tempo'
vs_fail()
modes('motion_vs_user_sync')
messages['quality-disable']('vs-memc')
modes('motion_vs_off')

fresh_file()
messages['upscale-rule']('base','fsrcnnx')
messages['upscale-rule']('enabled','yes')
messages['quality-adaptive']('state','on')
messages['quality-adaptive']('tier','high')
messages['quality-adaptive']('superres','on')
-- 24 fps 的新画面和运动估计只按源帧率计算，合成按 60 Hz 计算。
messages['quality-adaptive']('guard','on')
props.interpolation='motion'
props['display-sync-active']=true
local function motion_budget(t,fresh,motion,redraw)
    clock=t
    props['time-pos']=t
    props['vo-passes']={fresh={{avg=fresh*1000000}},motion={{avg=motion*1000000}},
        redraw={{avg=redraw*1000000}}}
    periodic[1].callback()
end
motion_budget(20,15,4,2)
motion_budget(22,15,4,2)
line('motion_budget_576',adaptive().guard_state,props.interpolation)
motion_budget(24,3,22,4)
line('motion_budget_840',adaptive().guard_state,props.interpolation)
props.interpolation=false
props['display-sync-active']=false
props['vo-passes']=nil
messages['quality-adaptive']('guard','off')

local function shutdown()
    local callbacks = events.shutdown or {}
    for index = 1, #callbacks do callbacks[index]() end
end
shutdown()
