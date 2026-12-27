-- License: MIT
-- 优先在包边界切换参考帧追赶。只保存开关，不持久化临时跳帧或解码参数。
local mp = require 'mp'
local msg = require 'mp.msg'
local options = require 'mp.options'
local utils = require 'mp.utils'

local o = { enabled = true, max_threads = 32, max_frame_delay = 32,
    max_memory_mib = 8192, catchup = false,
    pool = true, pool_settle = 2, pool_growth_mib = 64, lookahead_seconds = .15,
    d3d11_pacing = true,
    thread_ladder = true, thread_ladder_reserve = -1,
    thread_ladder_window = 2, thread_ladder_settle = 1,
    thread_ladder_boundary = 0,
    catchup_enter_lag = 0.35, catchup_enter_hold = 1.5, catchup_leave_lag = 0.06,
    catchup_leave_hold = 8, catchup_minimum = 12, catchup_retry = 30, catchup_settle = 2,
    catchup_recover = false, catchup_drop_window = 2, catchup_drop_ratio = .05,
    catchup_supply_ratio = .9,
    catchup_sync_lag = .75, catchup_sync_hold = 2, catchup_sync_interval = 10,
    catchup_sync_max_retries = 1 }
options.read_options(o, 'decode-performance')

if o.enabled and o.d3d11_pacing then
    local path = mp.find_config_file('script-modules/d3d11-pacing.lua')
    if path then
        local ok, err = pcall(function() dofile(path)(mp, msg) end)
        if not ok then msg.warn('D3D11 窗口调度不可用：' .. tostring(err)) end
    end
end

local pool_ok, pool_policy = pcall(function()
    local path = mp.find_config_file('script-modules/decode-pool-policy.lua')
    if not path then error('找不到解码准入池预测模块') end
    return dofile(path)
end)
if not pool_ok then msg.warn('解码准入池预测模块不可用：' .. tostring(pool_policy)) end
if not pool_ok then pool_policy = nil end

local ladder_ok, ladder_policy = pcall(function()
    local path = mp.find_config_file('script-modules/decode-thread-policy.lua')
    if not path then error('找不到解码线程梯子模块') end
    return dofile(path)
end)
if not ladder_ok then msg.warn('解码线程梯子模块不可用：' .. tostring(ladder_policy)) end
if not ladder_ok then ladder_policy = nil end

local memory_status
local ffi_ok, ffi = pcall(require, 'ffi')
if ffi_ok and ffi.os == 'Windows' then
    local ok, kernel = pcall(function()
        ffi.cdef[[
            typedef struct {
                unsigned long length, load;
                unsigned long long total_phys, avail_phys, total_page, avail_page;
                unsigned long long total_virtual, avail_virtual, avail_extended;
            } DecodePerformanceMemory;
            int __stdcall GlobalMemoryStatusEx(DecodePerformanceMemory *);
        ]]
        return ffi.load('kernel32')
    end)
    if ok then
        memory_status = function()
            local data = ffi.new('DecodePerformanceMemory')
            data.length = ffi.sizeof(data)
            if kernel.GlobalMemoryStatusEx(data) == 0 then return end
            return tonumber(data.total_phys), tonumber(data.avail_phys)
        end
    else
        msg.warn('无法读取内存状态，解码资源估算采用通用预算')
    end
end

local state = {}
local pool = {owned = false, plan = nil, state = nil, original = nil, set = nil, verdict = nil}
local threads = {state = nil, plan = nil, path = nil, generation = nil,
    current = nil, verdict = nil, suspended = false, applying = false, deadline = nil}
local pending
local reload_state = {active = false, path = nil, queued = nil, started = false}
local reload_serial, file_generation = 0, 0
local seek_restore
local RestoreSeek
local FinishReload
local catchup = {enabled = o.catchup, reference = false, phase = '关闭', switches = 0, resyncs = 0}
local policy
-- 已在当前核心验证这些后端和编码组合会跳过非参考帧。
local NONREF_HARDWARE = {d3d11va = true, ['d3d11va-copy'] = true}
local NONREF_CODECS = {h264 = true, hevc = true, mpeg2video = true}
-- 老静态核心有补丁标记。共享运行库的版本串不足以判定能力，
-- 首次需要 AV1 硬解追赶时再核对通过帧数和时间戳回归的解码器。
local AV1_NONREF_SHA256 = 'c1b8b9867d718fd0715100d04fad9ce5722f48476143372acce3affa3e1fb995'
local CatchupReset, CatchupComplete, CatchupInterrupt, CatchupPublish
local user_policy
local requested_policy = mp.get_property('hwdec', 'no')
local preferences_loaded, preferences = pcall(function()
    local path = mp.find_config_file('script-modules/preference-store.lua')
    if not path then error('找不到播放偏好保存模块') end
    return dofile(path)
end)
if preferences_loaded then
    local err
    user_policy, err = preferences.restore('hwdec')
    if user_policy then requested_policy = user_policy end
    if err then msg.error(err) end
    local saved, save_err = preferences.restore('overload-catchup')
    local explicit = mp.get_property_native('script-opts', {}) or {}
    if saved ~= nil and explicit['decode-performance-catchup'] == nil then catchup.enabled = saved end
    if save_err then msg.error(save_err) end
else
    msg.error('解码偏好保存模块无法加载：' .. tostring(preferences))
end
local function Copy(value)
    local result = {}
    for k, v in pairs(value or {}) do result[k] = v end
    return result
end

local function TrackSelection()
    local selection = {}
    for _, name in ipairs({'vid', 'aid', 'sid', 'secondary-sid'}) do
        local value = mp.get_property_native(name)
        if value ~= nil and value ~= '' then selection[name] = value end
    end
    return selection
end

local last_status
local function Status(phase)
    state.phase = phase
    local hw_policy = requested_policy
    if hw_policy == 'auto' then hw_policy = 'auto-safe'
    elseif hw_policy == 'auto-copy' then hw_policy = 'auto-copy-safe' end
    local samples = pool.state and pool.set and pool.set['vd-queue-max-samples'] or nil
    local payload = {
        state = phase, threads = state.threads, frame_delay = state.frame_delay,
        ['hwdec-policy'] = hw_policy,
        ['catchup-enabled'] = catchup.enabled, ['catchup-active'] = catchup.reference,
        ['catchup-mode'] = catchup.reference and (catchup.reference_hwdec ~= 'no' and 'hardware-reference' or 'reference')
            or catchup.sync_only and (catchup.software_sync and 'software-sync' or 'hardware-sync') or nil,
        ['catchup-live'] = catchup.reference and catchup.live or false,
        ['catchup-state'] = catchup.phase, ['catchup-switches'] = catchup.switches,
        ['catchup-resyncs'] = catchup.resyncs,
        ['catchup-sync-suppressed'] = policy and policy.sync_suppressed or nil,
        ['catchup-auto-recover'] = o.catchup_recover or (catchup.reference and catchup.reference_hwdec ~= 'no'),
        ['catchup-reason'] = catchup.reason, ['reload-active'] = reload_state.active,
        ['pool-level'] = pool.plan and pool.plan.opening_rung or nil,
        ['pool-tier'] = pool.plan and pool.plan.opening_rung and pool.plan.opening_rung + 1 or nil,
        ['pool-samples'] = samples,
        ['pool-rung'] = pool.state and pool.state.rung or nil,
        ['pool-max-samples'] = samples and math.max(samples, pool.plan.pool_max) or nil,
        ['pool-verdict'] = pool.verdict or nil,
        ['logical-processors'] = state.cores, ['processor-source'] = state.processor_source,
        ['thread-ladder'] = threads.state and threads.state.threads or nil,
        ['thread-ladder-base'] = threads.plan and threads.plan.initial or nil,
        ['thread-ladder-cap'] = threads.plan and threads.plan.ceiling or state.ceiling,
        ['thread-ladder-steps'] = threads.state and threads.state.changes or nil,
        ['thread-ladder-verdict'] = threads.verdict or nil,
    }
    -- 采样不等于界面刷新；只在状态变化时通知菜单，避免高负载下反复重建。
    local changed = not last_status
    for key, value in pairs(payload) do if not last_status or last_status[key] ~= value then changed = true end end
    for key in pairs(last_status or {}) do if payload[key] == nil then changed = true end end
    if changed then
        last_status = payload
        mp.set_property_native('user-data/decode-performance', payload)
    end
end
Status('标准解码')

local function CancelReload(reason)
    if RestoreSeek then RestoreSeek() end
    reload_serial = reload_serial + 1
    reload_state = {active = false, path = nil, queued = nil, started = false}
    pending = nil
    if CatchupReset then CatchupReset('重载取消：' .. reason) end
    Status('解码切换已取消')
    msg.warn('取消解码器重载：' .. reason .. '；已保存的用户选择保留')
end

local function Local(name, value)
    -- Lua 空表会被 native 接口编码为数组；键值选项用空字符串显式清空。
    local ok, err
    if name == 'vd-lavc-o' and next(value) == nil then
        ok, err = mp.set_property('file-local-options/' .. name, '')
    else
        ok, err = mp.set_property_native('file-local-options/' .. name, value)
    end
    if not ok then msg.error('设置解码并行参数失败：' .. name .. '：' .. tostring(err)) end
    return ok
end

RestoreSeek = function()
    local saved = seek_restore
    seek_restore = nil
    if saved and saved.path == mp.get_property('path')
        and mp.get_property('hr-seek') == 'yes' then
        Local('hr-seek', saved.value)
    end
end

local processor_path = mp.find_config_file('script-modules/decode-processors.lua')
local processor_info
if processor_path then
    local ok, value = pcall(dofile, processor_path)
    if ok then processor_info = value
    else msg.warn('读取进程 CPU 预算模块失败：' .. tostring(value)) end
end

local function CoreCount()
    if processor_info then return processor_info.available() end
    return math.max(1, math.floor(tonumber(os.getenv('NUMBER_OF_PROCESSORS')) or 8)), 'environment'
end

local function HasDecoderDiagnostics()
    local wanted = {
        ['video-decoded-frame-count'] = false,
        ['video-presented-frame-count'] = false,
    }
    for _, name in ipairs(mp.get_property_native('property-list', {}) or {}) do
        if wanted[name] ~= nil then wanted[name] = true end
        if name == 'video-decoder-live-nonref' then state.group_decoder_options = true end
    end
    return wanted['video-decoded-frame-count']
        and wanted['video-presented-frame-count']
end

local function MemoryBudget()
    local budget = math.max(0, o.max_memory_mib) * 1024 * 1024
    local total, available
    if memory_status then total, available = memory_status() end
    local limit = total and available and math.min(total / 3, available / 2) or 1024 * 1024 * 1024
    return math.min(budget, limit), limit
end

local QUEUE_OPTIONS = {'vd-queue-enable', 'vd-queue-max-samples',
    'vd-queue-max-bytes', 'vd-queue-max-secs'}
local QUEUE_DEFAULTS = {['vd-queue-enable'] = false,
    ['vd-queue-max-samples'] = 50, ['vd-queue-max-bytes'] = 512 * 1024 * 1024,
    ['vd-queue-max-secs'] = 2}

local function QueueValue(name)
    if name == 'vd-queue-enable' then return mp.get_property_bool(name, false) end
    if name == 'vd-queue-max-secs' then return mp.get_property_number(name, 2) end
    return mp.get_property_number(name, QUEUE_DEFAULTS[name])
end

local function QueueIsDefault()
    return not QueueValue('vd-queue-enable')
        and QueueValue('vd-queue-max-samples') == 50
        and QueueValue('vd-queue-max-bytes') == 512 * 1024 * 1024
        and math.abs(QueueValue('vd-queue-max-secs') - 2) < 1e-6
end

local function QueueIsCommandline()
    for _, name in ipairs(QUEUE_OPTIONS) do
        if mp.get_property_bool('option-info/' .. name .. '/set-from-commandline', false) then
            return true
        end
    end
    return false
end

local function QueueValueText(value)
    if type(value) == 'boolean' then return value and 'yes' or 'no' end
    return tostring(value)
end

local function SetQueue(name, value)
    local ok, err = mp.set_property('file-local-options/' .. name, QueueValueText(value))
    if not ok then msg.warn('设置解码准入池失败：' .. name .. '：' .. tostring(err)) end
    return ok
end

local function QueueMatchesOwned()
    if not pool.owned or not pool.set then return true end
    for _, name in ipairs(QUEUE_OPTIONS) do
        local current, ours = QueueValue(name), pool.set[name]
        if name == 'vd-queue-max-secs' then
            if math.abs(current - ours) >= 1e-6 then return false end
        elseif current ~= ours then
            return false
        end
    end
    return true
end

local function RestorePool(reason)
    if not pool.owned then return end
    if pool.generation and pool.generation ~= file_generation then return end
    local original = pool.original or QUEUE_DEFAULTS
    for _, name in ipairs(QUEUE_OPTIONS) do
        local current, ours = QueueValue(name), pool.set and pool.set[name]
        local unchanged = ours == nil or current == ours
        if name == 'vd-queue-max-secs' and ours ~= nil then
            unchanged = math.abs(current - ours) < 1e-6
        end
        if unchanged then SetQueue(name, original[name]) end
    end
    pool.owned, pool.plan, pool.state, pool.original, pool.set = false, nil, nil, nil, nil
    pool.generation = nil
    pool.verdict = nil
    Status(state.phase or '标准解码')
    msg.info('解码准入池已恢复：' .. tostring(reason or '结束'))
end

local function SetPoolQueue(samples, budget)
    local settings = {['vd-queue-enable'] = true, ['vd-queue-max-samples'] = samples,
        ['vd-queue-max-bytes'] = budget, ['vd-queue-max-secs'] = 2}
    pool.set = pool.set or {}
    for _, name in ipairs(QUEUE_OPTIONS) do
        local value = settings[name]
        if QueueValue(name) ~= value and not SetQueue(name, value) then
            RestorePool('队列设置失败')
            return false
        end
        pool.set[name] = value
    end
    return true
end

local function ApplyPoolLimit()
    if not pool.owned or not pool.state or pool.generation ~= file_generation then return false end
    if not QueueMatchesOwned() then
        RestorePool('队列选项已由用户接管')
        return false
    end
    -- 参考帧可能成批交付。仅在确认软解后使用现有字节预算内的前瞻空间。
    -- 不改常规档位，退出追赶时恢复原上限，硬解表面池也不参与扩容。
    local reference = catchup.reference and not catchup.suspended and catchup.reference_hwdec == 'no'
        and mp.get_property('hwdec-current') == 'no'
    local samples = pool.state:limit(reference and pool.plan.lookahead_frames or nil)
    return SetPoolQueue(samples, pool.state:budget())
end

local function DormantPool(reason)
    if not pool.owned then return end
    if not QueueMatchesOwned() then RestorePool('队列选项已由用户接管'); return end
    local budget = math.min(pool.set['vd-queue-max-bytes'], math.max(1, math.floor(state.budget)))
    if not SetPoolQueue(1, budget) then return end
    pool.plan, pool.state, pool.verdict = nil, nil, reason or 'dormant'
    Status(state.phase or '标准解码')
end

local function SetupPool(plan)
    if not plan or not o.pool or not pool_policy then return false end
    if not pool.owned and (QueueIsCommandline() or not QueueIsDefault()) then return false end
    if not pool.owned then
        pool.original = {}
        for _, name in ipairs(QUEUE_OPTIONS) do pool.original[name] = QueueValue(name) end
        pool.owned = true
    end
    pool.generation = file_generation
    if not pool.state or pool.state.bytes ~= plan.frame_bytes or pool.state.frame_cap ~= plan.frame_cap then
        pool.state = pool_policy.new_pool({
            bytes = plan.frame_bytes,
            frame_cap = plan.frame_cap,
            opening_rung = plan.opening_rung,
            budget_limit = state.budget,
            memory_limit = state.memory_limit,
            growth_bytes = o.pool_growth_mib * 1024 * 1024,
            settle = o.pool_settle,
            now = mp.get_time(),
        })
    end
    pool.plan = plan
    if not ApplyPoolLimit() then return false end
    pool.verdict = pool.state.verdict
    Status(state.phase or '标准解码')
    return true
end

local function DynamicPool()
    if not pool.state or not pool.owned or not o.pool then return end
    if mp.get_property_bool('idle-active', false) then return end
    local now = mp.get_time()
    if reload_state.active or catchup.transition or catchup.reference then
        pool.state:interrupt(now)
        return
    end
    local blocked = mp.get_property_bool('seeking', false)
        or mp.get_property_bool('pause', false)
        or mp.get_property_bool('paused-for-cache', false)
        or mp.get_property_bool('user-data/color-output-rebuilding', false)
    local action = pool.state:step({
        now = now, blocked = blocked,
        pump = mp.get_property_number('video-queue-pump-ticks', 0),
        bound = mp.get_property_number('video-queue-bound-ticks', 0),
        starved = mp.get_property_number('video-queue-starved-ticks', 0),
        dropped = mp.get_property_number('frame-drop-count', 0),
        decoded = mp.get_property_number('video-decoded-frame-count', 0),
        presented = mp.get_property_number('video-presented-frame-count', 0),
        upload_total = mp.get_property_number('video-upload-total-ns', 0),
        source_fps = mp.get_property_number('container-fps',
            mp.get_property_number('estimated-vf-fps', 30)),
        speed = mp.get_property_number('speed', 1),
    })
    if action then
        if not QueueMatchesOwned() then RestorePool('队列选项已由用户接管'); return end
        if not SetPoolQueue(action.samples, action.budget) then return end
        pool.verdict = pool.state.verdict
        msg.verbose(('解码准入池加深：档 %d，%d 帧／%.1f MiB'):format(
            action.rung, action.samples, action.budget / (1024 * 1024)))
        Status(state.phase or '标准解码')
    elseif pool.verdict ~= pool.state.verdict then
        pool.verdict = pool.state.verdict
        Status(state.phase or '标准解码')
    end
end

local function TunePool(track, params, hwdec)
    if not o.pool or not pool_policy then return end
    if not state.prepared and not pool.owned then return end
    if not params.w or not params.h then return end
    local eligible = hwdec == 'no' and track and not track.image and not track.external
    if not eligible then
        if pool.owned then DormantPool(hwdec ~= 'no' and '硬解成功' or '当前视频不适用') end
        return
    end
    local fps = mp.get_property_number('container-fps', tonumber(track['demux-fps']) or 30)
    local plan = pool_policy.plan({w = params.w, h = params.h, fps = fps,
        pixelformat = params.pixelformat, average_bpp = params['average-bpp']}, {
        lookahead_seconds = o.lookahead_seconds,
        budget_limit = state.budget})
    if plan then
        if SetupPool(plan) then state.plan = plan end
    elseif pool.owned then
        DormantPool('内存预算不足')
    end
end

local function Reload(policy, threads, avopts, change)
    change = change or {}
    local path = mp.get_property('path')
    local position = change.position or mp.get_property_number('time-pos', 0)
    if not pending then pending = {path = path, reprepare = true} end
    pending.overrides = {policy = policy, threads = threads, avopts = Copy(avopts),
        position = position, pause = mp.get_property_native('pause', false),
        selection = TrackSelection(), skipframe = change.skipframe, native_delay = change.native_delay}
    -- 将运行时添加的字幕／音轨纳入本文件选项，重播时保留内容与选择。
    local extra = {}
    for _, track in ipairs(mp.get_property_native('track-list', {})) do
        local filename = track['external-filename']
        local key = track.type == 'sub' and 'sub-files' or track.type == 'audio' and 'audio-files'
        if track.external and key and filename then
            local files = extra[key] or Copy(mp.get_property_native(key, {}))
            local found = false
            for _, file in ipairs(files) do if file == filename then found = true end end
            if not found then files[#files + 1] = filename end
            extra[key] = files
        end
    end
    pending.overrides.extra = extra
    -- 一次加载事务先设置全部参数再创建解码器，避免带旧码流状态的逐项重建。
    -- 重播当前条目，保留播放列表及文件局部选项，不替换或清空播放列表。
    local ok, result, err = pcall(mp.command_native,
        {'playlist-play-index', 'current', true})
    if not ok or err then
        pending = nil
        msg.error('切换解码并行失败：' .. tostring(err or result))
        return false, err or result
    end
    return true
end

local function Tune()
    -- 解码器描述可能先于首帧到达。此时尚未确定是否落回软解。
    local params = mp.get_property_native('video-params', {})
    if not params.pixelformat then return end
    local hwdec = mp.get_property('hwdec-current')
    if not hwdec then return end
    local track = mp.get_property_native('current-tracks/video', {})
    TunePool(track, params, hwdec)
    -- 真实像素格式就绪后立刻开窗，避免第一个 1 秒定时器再拖慢池判定。
    DynamicPool()
    if not state.prepared then return end
    Status(hwdec == 'no' and '软解并行' or '硬解播放')
end

local function Prepare()
    if pending and pending.path == mp.get_property('path') and not pending.reprepare then
        local values = pending.overrides
        state, pending = pending, nil
        Status('软解并行')
        local preserved = state.prepared and state.threads
            or values and values.threads
        if preserved and preserved > 0 then
            state.threads = preserved
            state.prepared = true
            state.original_threads = state.original_threads or 0
            if not state.budget then state.budget, state.memory_limit = MemoryBudget() end
            local pool_note = pool.plan and ('；准入池 '
                .. pool.plan.pool_initial .. '/' .. pool.plan.pool_max .. ' 帧') or ''
            local delay_note = state.frame_delay and ('／%d 帧延迟'):format(state.frame_delay) or ''
            msg.info(('软解并行：%d 工作线程%s%s；像素处理不变')
                :format(state.threads, delay_note, pool_note))
        else
            -- 解码方式切换后重新按当前策略接管；硬件路径会在 Prepare 内直接退出。
            Prepare()
            return
        end
        return
    end
    pending = nil
    -- 切到显式硬解时下面会提前返回。清空预算前要归还上一策略接管的队列，
    -- 否则第一帧到达后仍会按旧队列访问已经失效的软解预算。
    RestorePool('重新评估解码策略')
    state = {}
    Status(o.enabled and '标准解码' or '已关闭')
    if not o.enabled then return end
    local policy = mp.get_property('hwdec', 'no')
    if policy ~= 'no' and policy ~= 'auto-safe' and policy ~= 'auto'
        and policy ~= 'auto-copy' and policy ~= 'auto-copy-safe' then return end
    -- 3FP 的线程梯子面向所有 CPU 软解，不按编码器或解码器名称设白名单。
    local track = mp.get_property_native('current-tracks/video', {})
    local w, h = tonumber(track['demux-w']), tonumber(track['demux-h'])
    if track.image or track.external or not w or not h then return end
    local videos = 0
    for _, item in ipairs(mp.get_property_native('track-list', {})) do
        if item.type == 'video' and not item.image and not item.albumart and not item.dependent then
            videos = videos + 1
        end
    end
    if videos > 1 then return end
    local old_threads = mp.get_property_native('vd-lavc-threads', 0)
    local avopts = mp.get_property_native('vd-lavc-o', {})
    -- 用户显式指定的工作线程数优先；自定义帧延迟只接管该项，不影响线程策略。
    if old_threads ~= 0 or avopts.threads ~= nil then return end
    local auto_requested = mp.get_property_bool('option-info/vd-lavc-threads/set-from-commandline', false)
    state.cores, state.processor_source = CoreCount()
    state.budget, state.memory_limit = MemoryBudget()
    local native_delay = mp.get_property_number('vd-lavc-dav1d-frame-delay')
    state.native_delay = native_delay ~= nil
    state.user_frame_delay = avopts.max_frame_delay ~= nil or (native_delay or 0) ~= 0
        or mp.get_property_bool('option-info/vd-lavc-dav1d-frame-delay/set-from-commandline', false)
    if auto_requested or not o.thread_ladder or not ladder_policy then
        -- 用户明确要求 mpv 自动分配，或关闭线程梯子。仍可独立管理准入池。
        state.automatic = true
    elseif HasDecoderDiagnostics() then
        local plan = ladder_policy.startup({
            codec = track.codec, width = w, height = h,
            frame_bytes = pool_policy and pool_policy.frame_bytes(w, h, track['format-name']),
            fps = track['demux-fps'], speed = mp.get_property_number('speed', 1),
            cores = state.cores, budget = state.budget, custom_delay = state.user_frame_delay,
        }, {
            ladder = o.thread_ladder, reserve = o.thread_ladder_reserve, max_threads = o.max_threads,
            max_frame_delay = o.max_frame_delay, boundary = o.thread_ladder_boundary,
        })
        state.threads, state.original_threads = plan.initial, old_threads
        state.ceiling = plan.ceiling
        state.prepared = Local('vd-lavc-threads', state.threads)
        if not state.prepared then return end
        -- 由核心只在真正打开 libdav1d 时读取，硬解探测不接收私有 AVOption。
        if state.native_delay and plan.delay > 0
            and Local('vd-lavc-dav1d-frame-delay', plan.delay) then
            state.frame_delay = plan.delay
        end
    else
        -- 旧核心没有梯子判定所需的解码/呈现计数；保留 mpv 自动线程，
        -- 避免把动态梯子误固定成 4 线程。重建带补丁核心后自动启用。
        state.compat = true
        msg.warn('当前核心缺少 3FP 解码诊断属性，保留 mpv 自动线程')
    end
    -- 空队列先开 3 帧；真实像素格式到达后由 TunePool 按帧字节选预算档。
    if o.pool and pool_policy and not pool.owned
        and not QueueIsCommandline() and QueueIsDefault() then
        pool.original = {}
        for _, name in ipairs(QUEUE_OPTIONS) do pool.original[name] = QueueValue(name) end
        pool.owned, pool.generation = true, file_generation
        local budget = math.max(1, math.floor(math.min(state.budget, QUEUE_DEFAULTS['vd-queue-max-bytes'])))
        SetPoolQueue(3, budget)
    end
    if state.automatic then
        Status('自动线程／准入池')
    elseif state.compat then
        Status('自动线程／准入池（核心诊断缺失）')
    else
        Status('硬解优先／软解预备')
    end
end
mp.add_hook('on_load', 55, function()
    if reload_state.active then
        if reload_state.path ~= mp.get_property('path') then
            CancelReload('已切换到其他文件')
        else
            reload_state.started = true
        end
    end
    local loaded_override = false
    if pending and pending.path == mp.get_property('path') and pending.overrides then
        local values = pending.overrides
        if values.skipframe ~= nil then Local('vd-lavc-skipframe', values.skipframe) end
        Local('hwdec', values.policy)
        Local('vd-lavc-threads', values.threads)
        Local('vd-lavc-o', values.avopts)
        if values.native_delay ~= nil then Local('vd-lavc-dav1d-frame-delay', values.native_delay) end
        -- 恢复位置必须精确，不能受用户日常关键帧跳转偏好影响；首帧恢复后还原。
        RestoreSeek()
        local seek_mode = mp.get_property('hr-seek', 'yes')
        if seek_mode ~= 'yes' and seek_mode ~= 'always' then
            seek_restore = {path = mp.get_property('path'), value = seek_mode}
            Local('hr-seek', 'yes')
        end
        Local('start', tostring(values.position))
        Local('resume-playback', false)
        Local('pause', values.pause)
        for key, files in pairs(values.extra) do Local(key, files) end
        for name, value in pairs(values.selection) do Local(name, value) end
        pending.overrides = nil
        loaded_override = true
    end
    -- 菜单选择跨文件保留；显式文件配置仍优先，CPU 滤镜的预加载选择随后运行。
    if not loaded_override and user_policy
        and not mp.get_property_bool('option-info/hwdec/set-locally', false) then
        Local('hwdec', user_policy)
    end
end)
mp.add_hook('on_loaded', 55, Prepare)
mp.register_event('playback-restart', function()
    RestoreSeek()
    Tune()
    if threads.applying then
        threads.applying, threads.deadline = false, nil
        catchup.clock = nil
    end
    if reload_state.kind == 'catchup-video' and FinishReload then
        -- 原地视频重建没有文件加载事件，以第一帧恢复作为事务完成边界。
        FinishReload()
    end
end)
mp.add_hook('on_unload', 55, RestoreSeek)
mp.add_hook('on_unload', 54, function()
    -- 追赶／解码切换的内部重开保留准入池，只有正常文件卸载才恢复。
    if not reload_state.active then RestorePool('卸载') end
end)
mp.observe_property('current-tracks/video/decoder-desc', 'string', Tune)

local function OriginalOptions()
    local current = mp.get_property_native('vd-lavc-o', {})
    if state.frame_delay and state.original_avopts
        and tostring(current.max_frame_delay) == tostring(state.frame_delay) then
        current.max_frame_delay = state.original_avopts.max_frame_delay
    end
    local threads = mp.get_property_native('vd-lavc-threads', 0)
    if state.prepared and threads == state.threads then threads = state.original_threads end
    local native = mp.get_property_number('vd-lavc-dav1d-frame-delay')
    if state.native_delay and state.frame_delay and native == state.frame_delay then native = 0 end
    return threads, current, native
end

local function ActiveVideo()
    local track = mp.get_property_native('current-tracks/video')
    if not track or not track.codec or track.image or track.albumart then return end
    return track
end

-- 解码帧计数受下游取帧速度限制。插帧滤镜可能占满流水线，重建解码器还会重载整套模型。
-- 分开判断是否需要完整输入、是否改变帧率。单独降噪或普通格式转换不影响线程升档。
local function FilterRequirements(chain)
    local complete = false
    for _, filter in ipairs(chain or {}) do
        if filter.enabled ~= false then
            local name = tostring(filter.name or ''):lower()
            local vs = name:find('vapoursynth', 1, true)
            if (vs and filter.label == 'quality-memc') or name:find('rife', 1, true)
                or (name == 'lavfi' and tostring(filter.params and filter.params.graph or ''):find('minterpolate', 1, true)) then
                return true, true
            end
            if vs then complete = true end
        end
    end
    return complete, false
end
local complete_input, generating_frames = FilterRequirements(mp.get_property_native('vf'))

local function ResetThreadLadder()
    threads.state, threads.plan, threads.path, threads.generation = nil, nil, nil, nil
    threads.current, threads.verdict, threads.suspended = nil, nil, false
    threads.applying, threads.deadline = false, nil
end

local function ThreadLadderEligible()
    if not o.thread_ladder or not ladder_policy then return false, '线程梯子关闭' end
    if generating_frames then return false, '插帧期间保留当前解码线程' end
    if not state.prepared or not state.threads then
        return false, '解码并行尚未应用'
    end
    local track = ActiveVideo()
    if not track then return false, '没有活动视频' end
    if mp.get_property('hwdec-current', 'no') ~= 'no' then return false, '当前为硬解' end
    local path = mp.get_property('path', '')
    if path == '' then return false, '文件路径不可用' end
    if not mp.get_property_bool('seekable', false) then return false, '当前流不可定位' end
    if mp.get_property_bool('untimed', false)
        or mp.get_property('video-sync') == 'desync' then
        return false, '非实时播放'
    end
    if (mp.get_property_native('vd-lavc-o', {})).threads ~= nil then
        return false, '外部线程设置优先'
    end
    if threads.state then
        if path ~= threads.path or file_generation ~= threads.generation then
            return false, '文件代次已变化'
        end
        if tonumber(mp.get_property_native('vd-lavc-threads', 0)) ~= threads.current then
            return false, '外部线程设置优先'
        end
    end
    return true
end

local function SetupThreadLadder()
    local plan = ladder_policy.plan({
        initial = state.threads, cores = state.cores, ceiling = state.ceiling,
    }, {max_threads = o.max_threads, reserve = o.thread_ladder_reserve,
        boundary = o.thread_ladder_boundary})
    if not plan then return false end
    threads.plan = plan
    threads.state = ladder_policy.new({
        initial = plan.initial, ceiling = plan.ceiling, boundary = plan.boundary,
        ladder = plan.ladder, window = o.thread_ladder_window,
        settle = o.thread_ladder_settle,
        now = mp.get_time(),
    })
    threads.path = mp.get_property('path', '')
    threads.generation = file_generation
    threads.current = plan.initial
    threads.suspended = false
    threads.verdict = 'hold'
    msg.info(('3FP 线程梯子：可用逻辑处理器 %d，起步 %d，上限 %d，每 %.1f 秒按供帧缺口评估')
        :format(plan.cores, plan.initial, plan.ceiling, o.thread_ladder_window))
    return true
end

local function ApplyThreadLadder(action)
    local previous = threads.current
    local previous_delay = state.frame_delay
    local avopts = mp.get_property_native('vd-lavc-o', {})
    local current_delay = avopts.max_frame_delay
    if state.native_delay then
        if current_delay ~= nil then state.user_frame_delay = true end
        current_delay = mp.get_property_number('vd-lavc-dav1d-frame-delay', 0)
        if current_delay == 0 then current_delay = nil end
    end
    local supports_owned_delay = ladder_policy
        and type(ladder_policy.frame_delay) == 'function'
        and not state.user_frame_delay
    if supports_owned_delay and current_delay ~= nil and previous_delay == nil then
        -- 用户在播放期间自行接管帧延迟后，梯子只继续管理线程数。
        state.user_frame_delay = true
        supports_owned_delay = false
    elseif supports_owned_delay and previous_delay ~= nil
        and tostring(current_delay) ~= tostring(previous_delay) then
        state.user_frame_delay = true
        supports_owned_delay = false
    end
    local delay
    local updated_avopts
    if supports_owned_delay then
        local track = ActiveVideo()
        local params = mp.get_property_native('video-dec-params',
            mp.get_property_native('video-params', {}))
        delay = ladder_policy.frame_delay({
            codec = track and track.codec,
            width = tonumber(params.w or params.dw),
            height = tonumber(params.h or params.dh),
            threads = action.threads,
            budget = state.budget,
        }, {max_frame_delay = o.max_frame_delay})
        if delay and delay > 0 and not state.native_delay then
            updated_avopts = Copy(avopts)
            if previous_delay == nil then state.original_avopts = Copy(avopts) end
            updated_avopts.max_frame_delay = tostring(delay)
        end
    end
    local vid = mp.get_property('vid', 'auto')
    if vid ~= 'auto' and not vid:match('^%d+$') then vid = 'auto' end
    local paused = mp.get_property_bool('pause', false)
    local position = mp.get_property_number('time-pos', 0)
    local update_delay = delay and delay > 0 and delay ~= previous_delay
    local avopts_count = 0
    for _ in pairs(avopts) do avopts_count = avopts_count + 1 end
    -- 本套核心同一补丁提供原位跳帧属性和文件级线程合并。这里只检查
    -- 接口是否存在；不要求当前编码能跳帧。旧核心保留原来的升档流程。
    local grouped = state.native_delay and state.group_decoder_options
    local batchable = grouped or avopts_count == 0
        or (updated_avopts and previous_delay ~= nil and avopts_count == 1)
    threads.applying, threads.deadline = true, mp.get_time() + 20
    if batchable then
        local command = grouped and {} or {
            'no-osd set pause yes',
            'no-osd set file-local-options/hwdec no',
            'no-osd set file-local-options/vid no',
        }
        command[#command + 1] = 'no-osd set file-local-options/vd-lavc-threads ' .. tostring(action.threads)
        if update_delay then
            local target = state.native_delay and 'vd-lavc-dav1d-frame-delay ' or 'vd-lavc-o max_frame_delay='
            command[#command + 1] = 'no-osd set file-local-options/' .. target .. tostring(delay)
        end
        -- 合并更新时，核心负责在新解码器取包之前回位。额外撤轨会切到
        -- 空闲画面并打开两次解码器，手动定位还可能覆盖用户同时发出的跳转。
        if not grouped then
            command[#command + 1] = 'no-osd set file-local-options/vid ' .. vid
            command[#command + 1] = ('no-osd seek %.6f absolute+exact'):format(position)
            command[#command + 1] = 'no-osd set pause ' .. (paused and 'yes' or 'no')
        end
        local called, ok, err = pcall(mp.command, table.concat(command, '; '))
        if not called or not ok then
            threads.applying, threads.deadline = false, nil
            msg.warn('线程升档事务失败：' .. tostring(err or ok))
            return
        end
        threads.current = action.threads
        state.threads = action.threads
        if update_delay then state.frame_delay = delay end
        catchup.clock = nil
        local delay_text = update_delay and ('／%d 帧延迟'):format(delay) or ''
        msg.info(('解码供帧不足：工作线程 %d→%d%s，同一受控事务完成后回到当前播放位置')
            :format(previous, action.threads, delay_text))
        return
    end
    -- 先撤下视频轨，再一次性写入线程与帧延迟，最后只恢复一次视频链。
    -- 这样不会让两个属性各触发一次解码器重建。
    local called, prepared, prepare_err = pcall(mp.command,
        'no-osd set pause yes; no-osd set file-local-options/hwdec no; '
        .. 'no-osd set file-local-options/vid no')
    if not called or not prepared then
        threads.applying, threads.deadline = false, nil
        msg.warn('线程升档未能暂时撤下视频轨：' .. tostring(prepare_err or prepared))
        return
    end
    local function RestoreVideo()
        local command = ('no-osd set file-local-options/vid %s; '
            .. 'no-osd seek %.6f absolute+exact; no-osd set pause %s')
            :format(vid, position, paused and 'yes' or 'no')
        local called, ok, err = pcall(mp.command, command)
        if not called or not ok then msg.warn('线程升档后恢复视频失败：' .. tostring(err or ok)) end
        catchup.clock = nil
    end
    if not Local('vd-lavc-threads', action.threads) then
        threads.applying, threads.deadline = false, nil
        RestoreVideo()
        return
    end
    if update_delay and not Local(state.native_delay and 'vd-lavc-dav1d-frame-delay' or 'vd-lavc-o',
            state.native_delay and delay or updated_avopts) then
        Local('vd-lavc-threads', previous)
        threads.applying, threads.deadline = false, nil
        RestoreVideo()
        return
    end
    threads.current = action.threads
    state.threads = action.threads
    if update_delay then state.frame_delay = delay end
    local delay_text = update_delay and ('／%d 帧延迟'):format(delay) or ''
    msg.info(('解码供帧不足：工作线程 %d→%d%s，视频链重建后回到当前播放位置')
        :format(previous, action.threads, delay_text))
    RestoreVideo()
end

local function DynamicThreads()
    if not o.thread_ladder or not ladder_policy then return end
    if state.compat and not state.prepared and not state.compat_checked then
        state.compat_checked = true
        if HasDecoderDiagnostics() then
            -- 解码器可能比 on_loaded 稍晚就绪；属性出现后补一次接管。
            Prepare()
        end
    end
    local now = mp.get_time()
    if threads.applying and threads.deadline and now >= threads.deadline then
        threads.applying, threads.deadline = false, nil
        msg.warn('线程升档等待恢复首帧超时，已解除梯子事务锁')
    end
    if not threads.state then
        local ready = ThreadLadderEligible()
        if not ready or not SetupThreadLadder() then return end
    end
    local ready, reason = ThreadLadderEligible()
    if not ready then
        threads.state:interrupt(now)
        if threads.verdict ~= 'hold' then
            threads.verdict = 'hold'
            Status(state.phase or '标准解码')
        end
        if not threads.suspended and reason == '外部线程设置优先' then
            threads.suspended = true
            msg.info('动态线程梯子让出：' .. reason)
        end
        return
    end
    local blocked = mp.get_property_bool('seeking', false)
        or mp.get_property_bool('pause', false)
        or mp.get_property_bool('paused-for-cache', false)
        or mp.get_property_bool('user-data/color-output-rebuilding', false)
        or reload_state.active or catchup.transition or threads.applying
    local action = threads.state:step({
        now = now, blocked = blocked,
        decoded = mp.get_property_number('video-decoded-frame-count'),
        presented = mp.get_property_number('video-presented-frame-count'),
        source_fps = catchup.reference
            and mp.get_property_number('estimated-vf-fps')
            or mp.get_property_number('container-fps')
            or mp.get_property_number('estimated-vf-fps'),
        speed = mp.get_property_number('speed', 1),
    })
    threads.verdict = threads.state.verdict
    if action then ApplyThreadLadder(action) end
    Status(state.phase or '标准解码')
end

local function CanReposition()
    local path = mp.get_property('path', '')
    if not path or path == '' then return false, '文件路径不可用' end
    if not mp.get_property_bool('seekable', false) then return false, '当前流不可定位' end
    if mp.get_property_number('time-pos') == nil then return false, '当前位置未知' end
    return true
end

local function SavePolicy(policy)
    local saved, err
    if preferences_loaded then saved, err = preferences.set('hwdec', policy) end
    if not saved then
        msg.error('解码偏好保存失败，原文件保留：' .. tostring(err or preferences))
        mp.osd_message('解码选择未能保存，仅在本次会话保留', 3)
    end
end

local ApplyHardware
ApplyHardware = function(policy)
    -- 新请求使上一事务遗留的延迟回调失效，防止旧选择覆盖新选择。
    reload_serial = reload_serial + 1
    local threads, avopts, native_delay = OriginalOptions()
    local restore_skip = (catchup.reference or catchup.transition) and catchup.baseline or nil
    local managed_skip = catchup.managed or restore_skip ~= nil
    if CatchupReset then CatchupReset('用户选择解码方式') end
    catchup.managed = managed_skip
    if ActiveVideo() then
        local safe, reason = CanReposition()
        if not safe then
            msg.warn('未重建解码器：' .. reason .. '；选择将在下个可定位文件生效')
            Status('等待下次文件安全切换')
            mp.osd_message(reason .. '，已保留当前解码器；选择将在下次打开文件时生效', 5)
            return false
        end
        local position = mp.get_property_number('time-pos')
        reload_state.active, reload_state.path = true, mp.get_property('path')
        reload_state.kind = 'hardware'
        reload_state.queued, reload_state.started = nil, false
        pending = nil
        local ok, err = Reload(policy, threads, avopts, {skipframe = restore_skip, native_delay = native_delay})
        if not ok then
            CancelReload('重载命令执行失败')
            msg.error('安全重建解码器失败：' .. tostring(err))
            mp.osd_message('解码方式切换失败，当前播放未改变', 4)
            return false
        end
        msg.info(('安全重建解码器：%s -> %s，位置 %.3f 秒')
            :format(mp.get_property('hwdec-current', '?'), policy, position))
        mp.osd_message('正在安全切换解码器并恢复播放位置', 3)
        return true
    end
    local ok, err = mp.set_property('hwdec', policy)
    if not ok then
        msg.error('设置解码方式失败：' .. tostring(err))
        return false
    end
    Prepare()
    Tune()
    return true
end

local function Hardware(policy)
    if not policy or policy == '' then return end
    if preferences_loaded and not preferences.valid('hwdec', policy) then
        msg.error('无效的解码方式：' .. tostring(policy))
        return
    end
    user_policy = policy
    requested_policy = policy
    if reload_state.kind == 'catchup-video' then
        -- 用户明确选择优先于自动追赶，不等待自动事务的后续回调。
        reload_state.active = false
    end
    if reload_state.active then
        reload_state.queued = policy
        SavePolicy(policy)
        mp.osd_message('解码器正在重建，完成后应用最新选择', 3)
        return
    end
    ApplyHardware(policy)
    -- 仅菜单／绑定调用保存用户策略；hwdec-current 和局部软解／复制回退不保存。
    SavePolicy(policy)
end

FinishReload = function()
    if not reload_state.active then return end
    local path = mp.get_property('path')
    if path ~= reload_state.path then
        CancelReload('已切换到其他文件')
        return
    end
    local kind = reload_state.kind
    reload_state.active, reload_state.path, reload_state.started, reload_state.kind = false, nil, false, nil
    if (kind == 'catchup' or kind == 'catchup-video') and CatchupComplete then CatchupComplete() end
    local queued = reload_state.queued
    reload_state.queued = nil
    msg.info('解码器重载参数已应用：' .. tostring(mp.get_property('hwdec')))
    Status(state.phase or '标准解码')
    if queued and queued ~= mp.get_property('hwdec') then
        local serial, generation = reload_serial, file_generation
        mp.add_timeout(0, function()
            if serial ~= reload_serial or generation ~= file_generation
                or path ~= mp.get_property('path')
                or mp.get_property_bool('idle-active', false) then return end
            ApplyHardware(queued)
        end)
    end
end

mp.register_event('start-file', function()
    ResetThreadLadder()
    local internal = reload_state.active
    if not internal then RestorePool('新文件') end
    file_generation = file_generation + 1
    if internal and pool.owned then pool.generation = file_generation end
    if not reload_state.active and CatchupReset then CatchupReset('新文件') end
    if not reload_state.active then return end
    if reload_state.started then
        CancelReload('加载过程已被另一轮打开替换')
    else
        reload_state.started = true
    end
end)
mp.register_event('end-file', function(event)
    file_generation = file_generation + 1
    local internal = reload_state.active and not reload_state.started and event.reason == 'stop'
    if not internal and CatchupReset then CatchupReset('文件结束') end
    if not reload_state.active then return end
    -- 重播当前项会先结束旧文件；只有这一次正常卸载不能提前解锁。
    if not reload_state.started and event.reason == 'stop' then return end
    CancelReload('加载结束（' .. tostring(event.reason) .. '）')
end)
mp.observe_property('idle-active', 'bool', function(_, idle)
    if not idle or not mp.get_property_bool('idle-active', false) then return end
    ResetThreadLadder()
    file_generation = file_generation + 1
    if CatchupReset then CatchupReset('空闲') end
    if reload_state.active then CancelReload('播放器已停止或返回空闲') end
    RestorePool('空闲')
end)
mp.add_hook('on_loaded', 56, FinishReload)
mp.register_script_message('decode-performance-hwdec', Hardware)
mp.add_key_binding(nil, 'decode-performance-toggle-hwdec', function()
    -- 快速连按时以最近一次用户请求为准，避免重载尚未生效时两次都得到同一策略。
    Hardware(requested_policy == 'no' and 'auto-safe' or 'no')
end)

-- 追赶判定与解码器操作分离；所有模式切换仍经过上面的单一重载事务。
local policy_ok, policy_module = pcall(function()
    local path = mp.find_config_file('script-modules/overload-policy.lua')
    if not path then error('找不到过载追赶判定模块') end
    return dofile(path)
end)
local function Bounded(value, fallback, minimum, maximum)
    value = tonumber(value)
    if not value or value ~= value then value = fallback end
    return math.max(minimum, math.min(maximum, value))
end
if policy_ok and type(policy_module) == 'table' and type(policy_module.new) == 'function' then
    policy = policy_module.new({
        enter_lag = Bounded(o.catchup_enter_lag, .35, .1, 10),
        enter_hold = Bounded(o.catchup_enter_hold, 1.5, .5, 30),
        leave_lag = Bounded(o.catchup_leave_lag, .06, .01, .1),
        leave_hold = Bounded(o.catchup_leave_hold, 8, 2, 60),
        minimum = Bounded(o.catchup_minimum, 12, 5, 120),
        retry = Bounded(o.catchup_retry, 30, 10, 120),
        settle = Bounded(o.catchup_settle, 2, .5, 15),
        recover = o.catchup_recover,
        drop_window = Bounded(o.catchup_drop_window, 2, 1, 10),
        drop_ratio = Bounded(o.catchup_drop_ratio, .05, .01, .5),
        supply_ratio = Bounded(o.catchup_supply_ratio, .9, .5, 1),
        sync_lag = Bounded(o.catchup_sync_lag, .75, .35, 10),
        sync_hold = Bounded(o.catchup_sync_hold, 2, 1, 30),
        sync_interval = Bounded(o.catchup_sync_interval, 10, 5, 60),
        sync_max_retries = Bounded(o.catchup_sync_max_retries, 1, 1, 4),
    })
else
    msg.warn('过载追赶判定模块不可用，保留完整解码')
end

CatchupPublish = function()
    Status(state.phase or '标准解码')
end

CatchupInterrupt = function()
    -- 线程梯子的内部暂停／定位不是用户操作，不应清空追赶判定窗口。
    if threads.applying then return end
    if policy then policy:interrupt(mp.get_time()) end
    catchup.clock = nil
end

-- 独立 ASS 层固定在左上角；不覆盖音量、进度条或用户自己的 OSD 对齐方式。
local notice, notice_timer
local function clear_notice()
    if notice_timer then notice_timer:kill(); notice_timer = nil end
    if notice then notice:remove() end
end

local function catchup_notice(text)
    clear_notice()
    if mp.get_property_number('osd-level', 1) == 0 then return end
    notice = notice or mp.create_osd_overlay('ass-events')
    notice.res_y = 720
    notice.data = '{\\an7\\pos(18,18)\\fs22\\bord1.4\\shad0\\1c&HFFFFFF&\\3c&H151515&}' .. text
    notice:update()
    notice_timer = mp.add_timeout(1.8, clear_notice)
end

CatchupReset = function(reason)
    clear_notice()
    local was_reference = catchup.reference
    catchup.live, catchup.software_sync = false, false
    catchup.reference, catchup.baseline, catchup.transition = false, nil, nil
    if was_reference then ApplyPoolLimit() end
    catchup.reference_hwdec, catchup.sync_only = nil, false
    catchup.reason, catchup.suspended = reason, false
    catchup.managed = false
    catchup.phase = catchup.enabled and '等待稳定播放' or '关闭'
    catchup.clock = nil
    if policy then policy:reset(mp.get_time()) end
    CatchupPublish()
end

local function Eligible()
    if not policy then return false, '判定模块不可用' end
    if catchup.suspended then return false, '当前文件尊重外部解码设置' end
    if not ActiveVideo() then return false, '没有活动视频' end
    local safe, reason = CanReposition()
    if not safe and not mp.get_property_bool('video-decoder-live-nonref', false) then
        return false, reason
    end
    if mp.get_property_bool('untimed', false) or mp.get_property('video-sync') == 'desync' then
        return false, '非实时播放不介入'
    end
    local track = ActiveVideo()
    local intra = {rawvideo = true, ffv1 = true, mjpeg = true, png = true, bmp = true}
    if intra[track.codec] then return false, '帧内编码保持完整解码' end
    if mp.get_property_native('interpolation', false) then return false, '插值需要完整输入帧' end
    if complete_input then return false, '时域滤镜需要完整输入帧' end
    local current = mp.get_property('vd-lavc-skipframe', 'default')
    local avopts = mp.get_property_native('vd-lavc-o', {})
    if not catchup.reference and avopts.skip_frame ~= nil then return false, '保留用户指定的解码跳帧' end
    if not catchup.reference and current ~= 'default' then return false, '保留用户指定的解码跳帧' end
    if not catchup.reference and mp.get_property_bool('option-info/vd-lavc-skipframe/set-from-commandline', false) then
        return false, '命令行解码跳帧优先'
    end
    if not catchup.reference and not catchup.managed
        and mp.get_property_bool('option-info/vd-lavc-skipframe/set-locally', false) then
        return false, '文件专用解码跳帧优先'
    end
    return true
end

local function Lag(now)
    local position = mp.get_property_number('time-pos')
    if not position then return end
    local lag = mp.get_property_number('avsync')
    if mp.get_property_native('current-tracks/audio') and lag then return lag end
    -- 没有音轨时使用媒体位置与墙钟的差，暂停／跳转／变速后重新建立锚点。
    local speed = mp.get_property_number('speed', 1)
    catchup.clock = catchup.clock or {now = now, position = position}
    return catchup.clock.position + (now - catchup.clock.now) * speed - position
end

local function HardwareNonref(hwdec, track)
    if not NONREF_HARDWARE[hwdec] or not track then return false end
    if track.codec == 'av1' and NONREF_CODECS.av1 == nil then
        NONREF_CODECS.av1 = mp.get_property('ffmpeg-version', ''):find('-vanta-av1-nonref', 1, true) ~= nil
            or mp.get_property('ffmpeg-avcodec-sha256', ''):lower() == AV1_NONREF_SHA256
    end
    return NONREF_CODECS[track.codec] == true
end

local function CatchupPosition()
    local position = mp.get_property_number('time-pos', 0) + math.max(0, Lag(mp.get_time()) or 0)
    local duration = mp.get_property_number('duration')
    if duration then position = math.min(position, math.max(0, duration - .1)) end
    return position
end

local function supports_nonref(hwdec, track)
    if not track then return false end
    -- 普通视频共用监测，只有当前解码器确认能在包边界切换时才省略画面。
    -- 旧核心缺少能力属性时保留已经验证的兼容路径。
    local live = mp.get_property_native('video-decoder-live-nonref')
    if live == false then return false end
    if hwdec ~= 'no' then return HardwareNonref(hwdec, track) end
    return live == true or track.codec == 'av1' or NONREF_CODECS[track.codec] == true
end

local function resync_playback()
    if not CanReposition() then return end
    local position = CatchupPosition()
    local ok, err = mp.commandv('no-osd', 'seek', ('%.6f'):format(position), 'absolute+exact')
    policy:resynced(mp.get_time())
    catchup.clock = nil
    if not ok then
        msg.warn('过载追赶重新同步失败：' .. tostring(err))
        return
    end
    catchup.resyncs = catchup.resyncs + 1
    msg.info(('过载追赶重新同步：位置 %.3f 秒'):format(position))
    catchup_notice('已重新同步')
end

local function Reference(reference, automatic, resync)
    if reload_state.active or catchup.transition then return false, '解码器事务忙' end
    if reference == catchup.reference and not resync then return true end
    if resync and not catchup.reference then return false, '完整解码不执行参考帧重新同步' end
    local hwdec = mp.get_property('hwdec-current', 'no')
    if reference then
        if not catchup.enabled then return false, '过载追赶未开启' end
        if not supports_nonref(hwdec, ActiveVideo()) then
            return false, '此解码路径仅支持重新同步'
        end
        local ready, reason = Eligible()
        if not ready then return false, reason end
    elseif not ActiveVideo() or (not CanReposition()
        and not mp.get_property_bool('video-decoder-live-nonref', false)) then
        if mp.get_property_bool('idle-active', false) or mp.get_property('path', '') == '' then
            CatchupReset('播放已结束')
            return true
        end
        -- 色彩／画质事务可能暂时撤下视频轨；保留所有权，等其恢复后再退出追赶。
        return false, '等待视频轨和可定位位置恢复'
    end
    local skip = reference and 'nonref' or catchup.baseline or 'default'
    if reference and not resync then catchup.baseline = mp.get_property('vd-lavc-skipframe', 'default') end
    if not resync and mp.get_property_bool('video-decoder-live-nonref', false) then
        -- 此路径无需暂停、撤轨或定位。已入队帧自然呈现，后续包应用新策略。
        local ok = Local('vd-lavc-skipframe', skip)
        if not ok then return false, '解码器未接受参考帧策略' end
        catchup.transition = {reference = reference, skip = skip, live = true,
            path = mp.get_property('path'), hwdec = hwdec}
        CatchupComplete()
        CatchupPublish()
        return true
    end
    if not CanReposition() then return false, '当前流不可定位' end
    local position = automatic and reference and CatchupPosition() or mp.get_property_number('time-pos', 0)
    reload_serial = reload_serial + 1
    reload_state.active, reload_state.path = true, mp.get_property('path')
    reload_state.queued, reload_state.started, reload_state.kind = nil, true, 'catchup-video'
    catchup.transition = {reference = reference, skip = skip, path = reload_state.path,
        deadline = mp.get_time() + 20, position = position, resync = resync, hwdec = hwdec}
    catchup.phase = resync and '参考帧重新同步' or reference and '进入参考帧追赶' or '恢复完整解码'
    CatchupPublish()
    local vid = mp.get_property('vid', 'auto')
    if vid ~= 'auto' and not vid:match('^%d+$') then vid = 'auto' end
    local paused = mp.get_property_bool('pause', false)
    -- 同一核心命令批次先撤下视频、清空旧码流，再设置模式和恢复轨道。
    -- 显式两次定位保证新解码器从安全位置取流，保留音轨、字幕、线程及文件选项。
    local command = ('no-osd set pause yes; no-osd set file-local-options/vid no; '
        .. 'no-osd seek %.6f absolute+keyframes; '
        .. 'no-osd set file-local-options/vd-lavc-skipframe %s; '
        .. 'no-osd set file-local-options/vid %s; '
        .. 'no-osd seek %.6f absolute+exact; no-osd set pause %s')
        :format(position, skip, vid, position, paused and 'yes' or 'no')
    if resync then
        -- 模式不变时只刷新定位，不撤轨／改参数／重建解码器；仍走同一事务锁。
        command = ('no-osd seek %.6f absolute+exact'):format(position)
    end
    local called, ok, err = pcall(mp.command, command)
    if not called or not ok then
        CancelReload('追赶切换失败')
        return false, err or ok
    end
    CatchupPublish()
    msg.info(('%s：%s，位置 %.3f 秒')
        :format(resync and '参考帧重新同步' or '过载追赶原地视频重建', skip, position))
    return true
end

CatchupComplete = function()
    local transition = catchup.transition
    if not transition then return end
    catchup.transition = nil
    local actual = mp.get_property('vd-lavc-skipframe', 'default')
    if actual ~= transition.skip or mp.get_property('path') ~= transition.path then
        catchup.suspended, catchup.phase = true, '切换未应用，当前文件停止自动追赶'
        if catchup.reference then ApplyPoolLimit() end
        msg.error('过载追赶解码参数未按请求生效')
        return
    end
    catchup.reference = transition.reference
    if not transition.resync then catchup.live = transition.live == true end
    catchup.reference_hwdec = transition.reference and transition.hwdec or nil
    if not transition.resync then ApplyPoolLimit() end
    catchup.sync_only = false
    catchup.managed = true
    if transition.resync then catchup.resyncs = catchup.resyncs + 1
    else catchup.switches = catchup.switches + 1 end
    catchup.phase = catchup.reference and (transition.hwdec == 'no' and '参考帧追赶' or '硬解参考帧追赶')
        or '完整解码'
    if not catchup.reference then catchup.baseline = nil end
    catchup.clock = nil
    if transition.resync then policy:resynced(mp.get_time())
    else policy:commit(catchup.reference, mp.get_time()) end
    msg.info((transition.resync and '参考帧重新同步完成：' or '过载追赶切换完成：') .. actual
        .. ' / ' .. mp.get_property('hwdec-current', 'no'))
    catchup_notice(transition.resync and '已重新同步'
        or catchup.reference and '过载追赶 · 省略非参考帧'
        or catchup.enabled and '已恢复完整解码' or '过载追赶已关闭 · 已恢复完整解码')
end

local function CatchupToggle(action)
    local enabled
    if action == 'toggle' then enabled = not catchup.enabled
    elseif action == 'on' then enabled = true
    elseif action == 'off' then enabled = false
    else msg.error('无效的过载追赶操作：' .. tostring(action)); return end
    catchup.enabled = enabled
    if not enabled then catchup.sync_only, catchup.reason = false, nil end
    CatchupInterrupt()
    local saved, err
    if preferences_loaded then saved, err = preferences.set('overload-catchup', enabled) end
    if not saved then msg.error('过载追赶开关未能保存：' .. tostring(err or preferences)) end
    catchup.phase = enabled and '等待稳定播放' or catchup.reference and '等待恢复完整解码' or '关闭'
    CatchupPublish()
    if enabled or not catchup.reference then
        catchup_notice(enabled and '过载追赶已开启 · 按需跳帧' or '过载追赶已关闭')
    end
end

mp.register_script_message('decode-performance-catchup', CatchupToggle)
mp.register_script_message('decode-performance-reference', function(value)
    -- 手动控制与自动判定复用同一事务，便于明确选择和固定样本回归。
    if value ~= 'yes' and value ~= 'no' then msg.error('参考帧模式只接受 yes/no'); return end
    local ok, err = Reference(value == 'yes', false)
    if not ok then msg.warn('参考帧模式未切换：' .. tostring(err)) end
end)

for _, property in ipairs({'pause', 'seeking', 'speed'}) do
    local observed_property = property
    mp.observe_property(property, 'native', function(_, value)
        if observed_property == 'pause' and pending and pending.overrides and type(value) == 'boolean' then
            pending.overrides.pause = value
        end
        CatchupInterrupt()
    end)
end
mp.register_event('seek', CatchupInterrupt)

-- 内置混帧和运动补偿都要完整输入。原位追赶正在跳帧时，选项改变就退出，
-- 不必等到下一次负载采样。外部接管的跳帧选项仍由原有所有权检查处理。
local function TemporalChanged(_, active)
    CatchupInterrupt()
    if active and catchup.reference and catchup.live and not threads.applying
        and mp.get_property('vd-lavc-skipframe') == 'nonref' then
        Reference(false, false)
    end
end
mp.observe_property('interpolation', 'native', TemporalChanged)
mp.observe_property('vf', 'native', function(_, chain)
    local complete, generating = FilterRequirements(chain)
    if generating ~= generating_frames then
        generating_frames = generating
        -- 同一采样周期内加上又撤掉的滤镜也要作废旧窗口。
        if threads.state then threads.state:interrupt(mp.get_time()) end
    end
    if complete ~= complete_input then
        complete_input = complete
        TemporalChanged(nil, complete)
    end
end)

if policy then
    policy:reset(mp.get_time())
    mp.add_periodic_timer(.25, function()
        if reload_state.active or catchup.transition or threads.applying then
            local transition = catchup.transition
            if reload_state.kind == 'catchup-video' and transition and transition.deadline
                and mp.get_time() >= transition.deadline then
                -- 坏流／极长预热未恢复时只回退一次整文件事务，避免悬挂重载锁。
                transition.deadline = nil
                reload_state.kind, reload_state.started = 'catchup', false
                pending = Copy(state)
                pending.path, pending.reprepare = transition.path, false
                local ok = Reload(mp.get_property('hwdec', 'no'),
                    mp.get_property_native('vd-lavc-threads', 0), mp.get_property_native('vd-lavc-o', {}),
                    {skipframe = transition.skip, position = transition.position})
                if not ok then CancelReload('原地重建和安全回退均失败') end
                msg.warn('过载追赶原地重建等待超时，已采用安全文件重载回退')
            end
            return
        end
        if catchup.reference and mp.get_property('vd-lavc-skipframe', 'default') ~= 'nonref' then
            catchup.reference, catchup.baseline, catchup.suspended = false, nil, true
            ApplyPoolLimit()
            catchup.phase, catchup.reason = '尊重外部覆盖', '跳帧参数已被外部修改'
            CatchupPublish()
            return
        end
        if not catchup.enabled then
            if catchup.reference then Reference(false, false) end
            return
        end
        local rebuilding = mp.get_property_bool('seeking', false)
            or mp.get_property_bool('user-data/color-output-rebuilding', false)
        local ready, reason = Eligible()
        local hwdec = mp.get_property('hwdec-current', 'no')
        if not ready or (catchup.reference and catchup.reference_hwdec ~= hwdec) then
            if catchup.reference and not rebuilding then Reference(false, false) end
            catchup.sync_only, catchup.phase = false, '等待'
            catchup.reason = reason or '等待解码方式稳定'
            policy:interrupt(mp.get_time())
            CatchupPublish()
            return
        end
        local now = mp.get_time()
        local blocked = rebuilding or mp.get_property_bool('pause', false)
            or mp.get_property_bool('paused-for-cache', false)
        if blocked then catchup.clock = nil end
        local hardware = hwdec ~= 'no'
        local sync_only = not supports_nonref(hwdec, ActiveVideo())
        catchup.sync_only, catchup.software_sync = sync_only, sync_only and not hardware
        local action = policy:step({now = now, blocked = blocked,
            reference = catchup.reference, sync_only = sync_only, recover_reference = hardware,
            lag = not blocked and Lag(now) or nil,
            dropped = mp.get_property_number('frame-drop-count'),
            fps = mp.get_property_number('container-fps'),
            decoded = mp.get_property_number('video-decoded-frame-count'),
            speed = mp.get_property_number('speed', 1)})
        catchup.phase = sync_only and '同步监测'
            or catchup.reference and (hardware and '硬解参考帧追赶' or '参考帧追赶') or '完整解码'
        catchup.reason = blocked and '暂停／跳转／缓存／画质重建期间不触发' or nil
        if not blocked then
            if sync_only then
                catchup.reason = '此解码路径在持续声画落后时重新同步'
            elseif catchup.reference and policy.sync_suppressed then
                catchup.reason = '解码供帧仍不足，已停止重复重新同步'
            elseif catchup.reference and not hardware and not o.catchup_recover then
                catchup.reason = '本片保持参考帧模式。关闭追赶可恢复完整解码'
            end
        end
        if action then
            if sync_only then resync_playback()
            else Reference(action ~= 'full', true, action == 'resync') end
        end
        CatchupPublish()
    end)
end
-- 文件加载后立即开线程窗口；之后半秒采样一次，2 秒窗口不会因 1 秒定时器抖动。
mp.add_hook('on_loaded', 57, function()
    DynamicPool()
    DynamicThreads()
end)
CatchupPublish()
mp.add_periodic_timer(.5, function()
    DynamicPool()
    DynamicThreads()
end)
