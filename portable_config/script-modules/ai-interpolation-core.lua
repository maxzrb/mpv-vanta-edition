-- AI 补帧能力门控、自动选择、预热核验与过载回退；不启动外部程序。
-- License: MIT
local M = {}

local PRESETS = {
    ['rife-dml'] = {backend = 'directml', label = 'RIFE 4.25 Lite · DirectML'},
    ['rife-dml-426'] = {backend = 'directml', label = 'RIFE 4.26 · DirectML'},
    ['rife-dml-heavy'] = {backend = 'directml', label = 'RIFE 4.26 Heavy · DirectML'},
    ['rife-dml-720'] = {backend = 'directml', label = 'RIFE DirectML · 720p 性能模式'},
    ['rife-std'] = {backend = 'ncnn', label = 'RIFE-STD · NCNN'},
    ['rife-trt'] = {backend = 'tensorrt', label = 'RIFE 4.25 Lite · TensorRT'},
    ['rife-trt-426'] = {backend = 'tensorrt', label = 'RIFE 4.26 · TensorRT'},
    ['rife-trt-heavy'] = {backend = 'tensorrt', label = 'RIFE 4.26 Heavy · TensorRT'},
}

local BACKEND_PRESETS = {
    tensorrt = 'rife-trt',
    directml = 'rife-dml',
    ncnn = 'rife-std',
    mvt = 'mvt',
}

local BACKEND_ORDER = {'tensorrt', 'directml', 'ncnn'}
local VALID_BACKENDS = {auto = true, tensorrt = true, directml = true, ncnn = true}
local VALID_FALLBACKS = {native = true, off = true, mvt = true}
local MVT_FALLBACK_REASONS = {
    ['runtime-unavailable'] = true,
    ['unsupported-gpu'] = true,
    ['capability-unavailable'] = true,
}

local function trim(value)
    return tostring(value or ''):match('^%s*(.-)%s*$')
end

local function number(value, fallback)
    local parsed = tonumber(value)
    if not parsed or parsed ~= parsed or math.abs(parsed) == math.huge then return fallback end
    return parsed
end

local function boolean(value, fallback)
    if value == nil then return fallback end
    if type(value) == 'boolean' then return value end
    local text = trim(value):lower()
    if text == 'yes' or text == 'true' or text == 'on' or text == '1' then return true end
    if text == 'no' or text == 'false' or text == 'off' or text == '0' then return false end
    return fallback
end

local function copy(source)
    local result = {}
    for key, value in pairs(source or {}) do result[key] = value end
    return result
end

function M.is_ai_preset(id)
    return PRESETS[tostring(id or '')] ~= nil
end

function M.presets()
    local result = {}
    for id, spec in pairs(PRESETS) do
        result[id] = copy(spec)
    end
    return result
end

function M.validate_preset(id, capability, options)
    id = tostring(id or '')
    local spec = PRESETS[id]
    if not spec then
        return {ok = false, preset = id, reason = 'unknown-preset', detail = '不是受管的 AI 补帧预设'}
    end
    options = type(options) == 'table' and options or {}
    local entry = type(capability) == 'table' and type(capability.presets) == 'table'
        and capability.presets[id] or nil
    if not entry then
        return {
            ok = false, preset = id, backend = spec.backend,
            label = spec.label, reason = 'capability-unavailable',
            detail = '尚未取得运行库与显卡能力信息', missing = {},
        }
    end
    local missing = {}
    for index, path in ipairs(entry.missing or {}) do missing[index] = path end
    if entry.ready == true then
        return {
            ok = true, preset = id, backend = spec.backend,
            label = spec.label, reason = 'ready', detail = '运行库、模型与目标显卡就绪',
            missing = {},
        }
    end
    local reason = entry.reason or 'runtime-unavailable'
    if options.force and entry.state == 'unsupported' then
        reason = entry.reason or 'unsupported'
    end
    return {
        ok = false, preset = id, backend = spec.backend, label = spec.label,
        reason = entry.state == 'unsupported' and 'unsupported-gpu' or 'runtime-unavailable',
        detail = reason, missing = missing,
    }
end

local function normalize_options(options)
    options = type(options) == 'table' and options or {}
    local backend = trim(options.backend):lower()
    if not VALID_BACKENDS[backend] then backend = 'auto' end
    local fallback = trim(options.fallback):lower()
    if not VALID_FALLBACKS[fallback] then fallback = 'native' end
    return {
        auto = boolean(options.auto, false),
        backend = backend,
        fallback = fallback == 'mvt' and 'mvt' or 'native',
        protect_4k = boolean(options.protect_4k, true),
        allow_hdr = boolean(options.allow_hdr, false),
        max_width = math.max(320, math.floor(number(options.max_width, 1920))),
        max_height = math.max(180, math.floor(number(options.max_height, 1080))),
        max_pixels = math.max(57600, math.floor(number(options.max_pixels, 2100000))),
        max_fps = math.max(1, number(options.max_fps, 30.5)),
        vfr_tolerance = math.max(0, number(options.vfr_tolerance, 0.018)),
        min_speed = number(options.min_speed, 0.98),
        max_speed = number(options.max_speed, 1.02),
    }
end

local function base_result(state, reason, detail)
    return {
        state = state, reason = reason, detail = detail,
        automatic = false, safe = false, managed = false,
        backend = '', backend_requested = 'auto', preset = '', label = '',
        fallback = 'native', requires_2x = true,
    }
end

local function backend_ready(capability, backend)
    return type(capability) == 'table' and type(capability.backends) == 'table'
        and capability.backends[backend] and capability.backends[backend].ready == true
end

local function choose_backend(capability, requested)
    if requested ~= 'auto' then
        if backend_ready(capability, requested) then return requested end
        return nil, requested
    end
    for _, backend in ipairs(BACKEND_ORDER) do
        if backend_ready(capability, backend) then return backend end
    end
    return nil
end

local function fallback_result(result, capability, opts, reason, detail)
    result.state, result.reason, result.detail = 'fallback', reason, detail
    result.fallback = 'native'
    if MVT_FALLBACK_REASONS[reason] and opts.fallback == 'mvt' and capability and capability.fallback
        and capability.fallback.mvt and capability.fallback.mvt.ready == true then
        result.fallback = 'mvt'
        result.managed = true
        result.preset = 'mvt'
        result.backend = 'mvt'
        result.label = 'MVTools 二倍帧'
    end
    return result
end

function M.plan(input, options)
    input = type(input) == 'table' and input or {}
    local opts = normalize_options(options)
    local capability = type(input.capability) == 'table' and input.capability or {}
    local result = base_result('disabled', 'default-off', 'AI 补帧自动管理默认关闭')
    result.automatic, result.backend_requested = opts.auto, opts.backend
    result.fallback = opts.fallback

    if input.manual_active == true then
        result.state, result.reason, result.detail = 'manual', 'manual-selection', '用户手动选择的补帧保持不变'
        result.backend = input.manual_backend or ''
        result.preset = input.manual_preset or ''
        result.label = input.manual_label or ''
        return result
    end
    if not opts.auto then return result end
    if input.blocked == true then
        return fallback_result(result, capability, opts, 'per-file-block', '本文件已触发保护，等待换片或手动重试')
    end

    result.state, result.reason, result.detail = 'waiting', 'video', '等待视频参数'
    result.automatic = true
    local video = type(input.video) == 'table' and input.video or nil
    if not video or input.video_ready == false then return result end
    if video.exists == false then
        result.reason, result.detail = 'no-video', '当前没有视频轨'
        return result
    end
    if video.image == true then
        return fallback_result(result, capability, opts, 'image', '图片不启用 AI 补帧')
    end
    if video.dolby_vision == true then
        return fallback_result(result, capability, opts, 'dolby-vision', '杜比视界片源保持原处理链')
    end
    if not opts.allow_hdr and (video.hdr == true or video.hdr == 'pq' or video.hdr == 'hlg') then
        return fallback_result(result, capability, opts, 'hdr', 'HDR 片源保持原处理链')
    end
    if video.interlaced == true then
        return fallback_result(result, capability, opts, 'interlaced', '隔行片源保持原处理链')
    end

    local speed = number(video.speed, 1)
    if video.backward == true or speed < opts.min_speed or speed > opts.max_speed then
        return fallback_result(result, capability, opts, 'playback-speed', '倍速或倒放时保持原帧率')
    end

    local width, height = number(video.w, 0), number(video.h, 0)
    local fps, container_fps = number(video.fps, 0), number(video.container_fps, number(video.fps, 0))
    if width <= 0 or height <= 0 or fps <= 0 then
        result.reason, result.detail = 'video-parameters', '等待完整视频尺寸与帧率'
        return result
    end
    if container_fps <= 0 then container_fps = fps end
    if fps > opts.max_fps then
        return fallback_result(result, capability, opts, 'high-fps',
            string.format('%.3ffps 超出当前 AI 安全范围', fps))
    end
    if math.abs(fps - container_fps) / container_fps > opts.vfr_tolerance then
        return fallback_result(result, capability, opts, 'vfr', '检测到非恒定帧率风险，保持原播放')
    end
    if opts.protect_4k and (width > opts.max_width or height > opts.max_height
        or width * height > opts.max_pixels) then
        return fallback_result(result, capability, opts, 'resolution',
            string.format('%d×%d 超出默认 AI 补帧安全范围', width, height))
    end

    local tier = capability.tier or 'balanced'
    if tier == 'low' or tier == 'balanced' then
        return fallback_result(result, capability, opts, 'gpu-tier', '当前显卡档位保持原帧率')
    end

    local backend, missing_backend = choose_backend(capability, opts.backend)
    if not backend then
        local failed = missing_backend and capability.backends and capability.backends[missing_backend]
        local detail = failed and failed.reason or '没有可用的 AI 补帧后端与模型'
        local reason = failed and failed.state == 'unsupported' and 'unsupported-gpu' or 'runtime-unavailable'
        return fallback_result(result, capability, opts, reason, detail)
    end

    local preset = BACKEND_PRESETS[backend]
    local validated = M.validate_preset(preset, capability, opts)
    if not validated.ok then
        return fallback_result(result, capability, opts, validated.reason, validated.detail)
    end

    result.state, result.reason, result.detail = 'ready', 'ready', 'AI 补帧自动方案就绪'
    result.backend, result.preset, result.label = backend, preset, validated.label
    result.safe, result.managed = true, true
    return result
end

local function warmup_defaults(options)
    options = type(options) == 'table' and options or {}
    return {
        timeout = math.max(1, number(options.timeout, 12)),
        interval = math.max(0.05, number(options.interval, 0.25)),
        tolerance = math.max(0.001, number(options.tolerance, 0.035)),
        multiplier = math.max(1, number(options.multiplier, 2)),
    }
end

function M.new_warmup(options)
    local self = {
        o = warmup_defaults(options),
        phase = 'idle', started_at = 0, deadline = 0,
        source_fps = 0, target_fps = 0, last_fps = 0,
        last_now = 0, initialized = false, committed = false,
        reason = '', duration = 0,
    }

    function self:start(now, source_fps, preset)
        self.phase = 'warming'
        self.started_at = number(now, 0)
        self.deadline = self.started_at + self.o.timeout
        self.last_now = self.started_at
        self.source_fps = number(source_fps, 0)
        self.target_fps = self.source_fps * self.o.multiplier
        self.last_fps = 0
        self.initialized, self.committed = false, false
        self.reason, self.duration, self.preset = '', 0, preset
        return {phase = self.phase, action = 'wait'}
    end

    function self:mark_initialized(now)
        now = number(now, 0)
        if self.phase == 'warming' then
            self.phase = 'verifying'
            self.initialized = true
            self.last_now = now
        end
        return {phase = self.phase, action = 'wait'}
    end

    function self:step(now, measured_fps, playback)
        playback = type(playback) == 'table' and playback or {}
        now = number(now, self.last_now)
        if self.phase == 'ready' or self.phase == 'failed' or self.phase == 'idle' then
            return {phase = self.phase, action = 'done', reason = self.reason}
        end
        if playback.paused == true or playback.seeking == true
            or playback.paused_for_cache == true then
            local elapsed = math.max(0, now - self.last_now)
            self.deadline = self.deadline + elapsed
            self.last_now = now
            return {phase = self.phase, action = 'wait', paused = true}
        end
        self.last_now = now
        if not self.initialized then
            if now >= self.deadline then
                self.phase, self.reason = 'failed', 'filter-not-initialized'
                self.duration = math.max(0, now - self.started_at)
                return {phase = self.phase, action = 'fallback', reason = self.reason, duration = self.duration}
            end
            return {phase = self.phase, action = 'wait'}
        end

        local fps = number(measured_fps, 0)
        self.last_fps = fps
        if fps > 0 and self.target_fps > 0
            and math.abs(fps - self.target_fps) / self.target_fps <= self.o.tolerance then
            self.phase, self.committed = 'ready', true
            self.duration = math.max(0, now - self.started_at)
            self.reason = 'cadence-confirmed'
            return {
                phase = self.phase, action = 'commit', reason = self.reason,
                duration = self.duration, measured_fps = fps, target_fps = self.target_fps,
            }
        end
        if now >= self.deadline then
            self.phase = 'failed'
            self.reason = fps > 0 and 'cadence-timeout' or 'no-output-fps'
            self.duration = math.max(0, now - self.started_at)
            return {
                phase = self.phase, action = 'fallback', reason = self.reason,
                duration = self.duration, measured_fps = fps, target_fps = self.target_fps,
            }
        end
        return {phase = self.phase, action = 'wait', measured_fps = fps, target_fps = self.target_fps}
    end

    function self:abort(reason)
        self.phase, self.reason = 'failed', tostring(reason or 'aborted')
        return {phase = self.phase, action = 'fallback', reason = self.reason}
    end

    return self
end

local function guard_defaults(options)
    options = type(options) == 'table' and options or {}
    return {
        interval = math.max(0.5, number(options.interval, 2)),
        start_delay = math.max(0, number(options.start_delay, 8)),
        change_cooldown = math.max(0, number(options.change_cooldown, 8)),
        bad_samples = math.max(1, math.floor(number(options.bad_samples, 2))),
        drop_only_samples = math.max(2, math.floor(number(options.drop_only_samples, 5))),
        drop_delta = math.max(1, number(options.drop_delta, 3)),
        mistimed_delta = math.max(1, number(options.mistimed_delta, 5)),
        avsync = math.max(0, number(options.avsync, 0.20)),
        progress_ratio = math.max(0.1, number(options.progress_ratio, 0.82)),
    }
end

function M.new_guard(options)
    local self = {
        o = guard_defaults(options),
        state = 'idle', ready_at = 0, bad = 0, drop_only = 0,
        last_drops = nil, last_mistimed = nil, last_vo_delayed = nil,
        last_wall = nil, last_pos = nil, last_action = nil,
    }

    function self:reset(now, delay)
        now = number(now, 0)
        self.state = 'stable'
        self.ready_at = now + math.max(0, number(delay, self.o.start_delay))
        self.bad, self.drop_only = 0, 0
        self.last_drops, self.last_mistimed, self.last_vo_delayed = nil, nil, nil
        self.last_wall, self.last_pos = nil, nil
        self.last_action = nil
    end

    function self:interrupt(now, delay)
        now = number(now, 0)
        self.state = 'cooldown'
        self.ready_at = math.max(self.ready_at, now + math.max(0, number(delay, self.o.interval)))
        self.bad, self.drop_only = 0, 0
        self.last_drops, self.last_mistimed, self.last_vo_delayed = nil, nil, nil
        self.last_wall, self.last_pos = nil, nil
    end

    function self:step(sample, now)
        sample = type(sample) == 'table' and sample or {}
        now = number(now, 0)
        if sample.paused == true or sample.seeking == true or sample.core_idle == true
            or sample.paused_for_cache == true then
            self:interrupt(now, self.o.interval)
            return nil
        end
        if now < self.ready_at then
            self.state = 'cooldown'
            return nil
        end

        local drops = math.max(0, number(sample.drops, 0))
        local mistimed = math.max(0, number(sample.mistimed, 0))
        local vo_delayed = math.max(0, number(sample.vo_delayed, 0))
        if self.last_drops == nil or drops < self.last_drops or mistimed < self.last_mistimed
            or vo_delayed < self.last_vo_delayed then
            self.last_drops, self.last_mistimed, self.last_vo_delayed = drops, mistimed, vo_delayed
            self.last_wall, self.last_pos = now, tonumber(sample.time_pos)
            self.bad, self.drop_only = 0, 0
            return nil
        end

        local drop_delta = drops - self.last_drops
        local mistimed_delta = mistimed - self.last_mistimed
        local vo_delta = vo_delayed - self.last_vo_delayed
        local speed = math.max(0.01, number(sample.speed, 1))
        local progress_ratio = tonumber(sample.progress_ratio)
        local progress_valid = progress_ratio ~= nil
        if not progress_valid and self.last_wall and self.last_pos and tonumber(sample.time_pos) then
            local wall_delta = now - self.last_wall
            local position_delta = tonumber(sample.time_pos) - self.last_pos
            local expected = wall_delta * speed
            if wall_delta >= math.max(0.25, self.o.interval * 0.45)
                and position_delta >= -0.05
                and position_delta <= expected * 2.5 + 0.5 and expected > 0 then
                progress_ratio = math.max(0, position_delta / expected)
                progress_valid = true
            end
        end
        self.last_drops, self.last_mistimed, self.last_vo_delayed = drops, mistimed, vo_delayed
        self.last_wall, self.last_pos = now, tonumber(sample.time_pos)

        local avsync = math.abs(number(sample.avsync, 0))
        local render_bad = drop_delta >= self.o.drop_delta or vo_delta >= self.o.drop_delta
        local mistimed_bad = mistimed_delta >= self.o.mistimed_delta
        local clock_bad = avsync >= self.o.avsync
            or (progress_valid and progress_ratio < self.o.progress_ratio)
        local drop_only = render_bad and not mistimed_bad and not clock_bad

        if drop_only then
            self.state = 'drop-pressure'
            self.drop_only, self.bad = self.drop_only + 1, 0
            if self.drop_only >= self.o.drop_only_samples then
                return self:fallback(now, 'drop-only', drop_delta, vo_delta, mistimed_delta, 0, avsync, progress_ratio)
            end
            return nil
        elseif render_bad or mistimed_bad or clock_bad then
            self.state = 'pressure'
            self.bad, self.drop_only = self.bad + 1, 0
            if self.bad >= self.o.bad_samples then
                local reasons = {}
                if render_bad then reasons[#reasons + 1] = 'drops' end
                if mistimed_bad then reasons[#reasons + 1] = 'mistimed' end
                if clock_bad then reasons[#reasons + 1] = 'clock' end
                return self:fallback(now, table.concat(reasons, '+'), drop_delta, vo_delta,
                    mistimed_delta, 0, avsync, progress_ratio)
            end
        else
            self.state = 'stable'
            self.bad, self.drop_only = 0, 0
        end
        return nil
    end

    function self:fallback(now, reason, drop_delta, vo_delta, mistimed_delta, _, avsync, progress_ratio)
        local action = {
            action = 'fallback', reason = reason,
            drop_delta = drop_delta, vo_delta = vo_delta,
            mistimed_delta = mistimed_delta, avsync = avsync,
            progress_ratio = progress_ratio or 1,
        }
        self.last_action = action
        self.bad, self.drop_only = 0, 0
        self.ready_at = now + self.o.change_cooldown
        self.state = 'cooldown'
        return copy(action)
    end

    return self
end

function M.normalize_backend(value)
    value = trim(value):lower()
    return VALID_BACKENDS[value] and value or 'auto'
end

function M.normalize_fallback(value)
    value = trim(value):lower()
    if value == 'off' or value == 'native' then return 'native' end
    if value == 'mvt' then return 'mvt' end
    return 'native'
end

return M
