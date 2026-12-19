-- 连续同步健康窗口；只处理数值与状态，不直接依赖 mpv，便于固定输入回归。
local M = {}

local DEFAULTS = {
    window_sec = 30,
    burst_sec = 10,
    warmup_sec = 15,
    grace_sec = 8,
    severe_drops_30s = 8,
    severe_drops_10s = 5,
    severe_av_sec = 0.15,
    severe_av_streak = 8,
    collapse_drops_30s = 4,
    collapse_timing_30s = 16,
    mild_drops_30s = 4,
    mild_av_sec = 0.09,
    mild_av_streak = 8,
    mild_jitter_sec = 15,
    jitter_high_hz = 0.12,
    jitter_std_hz = 0.08,
    safe_av_sec = 0.08,
    event_lines_per_minute = 10,
    show_health_rows = true,
}

local COUNTERS = {
    { key = 'drop', property = 'frame-drop-count' },
    { key = 'delayed', property = 'vo-delayed-frame-count' },
    { key = 'mistimed', property = 'mistimed-frame-count' },
    { key = 'decoder', property = 'decoder-frame-drop-count' },
}

M.COUNTERS = COUNTERS
M.DEFAULTS = DEFAULTS

local function number_or(value, default, minimum)
    local number = tonumber(value)
    if not number then return default end
    if minimum and number < minimum then return minimum end
    return number
end

local function integer_or(value, default, minimum)
    return math.floor(number_or(value, default, minimum) + 0.5)
end

local function build_options(options)
    options = type(options) == 'table' and options or {}
    local cfg = {}
    for name, default in pairs(DEFAULTS) do
        if type(default) == 'boolean' then
            local value = options[name]
            if type(value) == 'string' then
                value = value:lower()
                cfg[name] = value == 'yes' or value == 'true' or value == '1' or value == 'on'
            else
                cfg[name] = value == nil and default or value == true
            end
        else
            cfg[name] = options[name] == nil and default or options[name]
        end
    end
    cfg.window_sec = integer_or(cfg.window_sec, DEFAULTS.window_sec, 1)
    cfg.burst_sec = integer_or(cfg.burst_sec, DEFAULTS.burst_sec, 1)
    if cfg.burst_sec > cfg.window_sec then cfg.burst_sec = cfg.window_sec end
    cfg.warmup_sec = integer_or(cfg.warmup_sec, DEFAULTS.warmup_sec, 0)
    cfg.grace_sec = integer_or(cfg.grace_sec, DEFAULTS.grace_sec, 0)
    cfg.severe_drops_30s = integer_or(cfg.severe_drops_30s, DEFAULTS.severe_drops_30s, 1)
    cfg.severe_drops_10s = integer_or(cfg.severe_drops_10s, DEFAULTS.severe_drops_10s, 1)
    cfg.severe_av_sec = number_or(cfg.severe_av_sec, DEFAULTS.severe_av_sec, 0)
    cfg.severe_av_streak = integer_or(cfg.severe_av_streak, DEFAULTS.severe_av_streak, 1)
    cfg.collapse_drops_30s = integer_or(cfg.collapse_drops_30s, DEFAULTS.collapse_drops_30s, 1)
    cfg.collapse_timing_30s = integer_or(cfg.collapse_timing_30s, DEFAULTS.collapse_timing_30s, 1)
    cfg.mild_drops_30s = integer_or(cfg.mild_drops_30s, DEFAULTS.mild_drops_30s, 1)
    cfg.mild_av_sec = number_or(cfg.mild_av_sec, DEFAULTS.mild_av_sec, 0)
    cfg.mild_av_streak = integer_or(cfg.mild_av_streak, DEFAULTS.mild_av_streak, 1)
    cfg.mild_jitter_sec = integer_or(cfg.mild_jitter_sec, DEFAULTS.mild_jitter_sec, 1)
    cfg.jitter_high_hz = number_or(cfg.jitter_high_hz, DEFAULTS.jitter_high_hz, 0)
    cfg.jitter_std_hz = number_or(cfg.jitter_std_hz, DEFAULTS.jitter_std_hz, 0)
    cfg.safe_av_sec = number_or(cfg.safe_av_sec, DEFAULTS.safe_av_sec, 0)
    cfg.event_lines_per_minute = integer_or(
        cfg.event_lines_per_minute,
        DEFAULTS.event_lines_per_minute,
        0
    )
    return cfg
end

local Health = {}
Health.__index = Health

local function is_display_sync(sync_mode)
    return type(sync_mode) == 'string' and sync_mode:match('^display%-') ~= nil
end

function Health:clear_window(set_grace, clear_reported)
    self.recent_samples = {}
    self.high_jitter_streak = 0
    self.severe_av_streak = 0
    self.mild_av_streak = 0
    self.last_avsync = nil
    self.window_drops = 0
    self.window_burst_drops = 0
    self.window_timing_faults = 0
    self.window_decoder_drops = 0
    self.window_max_avsync = 0
    if set_grace then
        self.grace_until = self.played + self.config.grace_sec
    end
    if clear_reported then
        self.health_severity = ''
        self.health_reason = ''
    end
end

function Health:reset_window(reason, set_grace, clear_reported)
    self:clear_window(set_grace == true, clear_reported == true)
    self.reset_reason = reason or 'reset'
    return self:state()
end

function Health:reset_playback(reason)
    self.last = {}
    self.played = 0
    self.lines = 0
    self.held = 0
    self.grace_until = 0
    self.current_avsync = 0
    self.current_jitter = 0
    self.display_hz = 0
    self.reset_reason = reason or 'playback'
    self:clear_window(false, true)
    return self:state()
end

function Health:reset(reason)
    return self:reset_playback(reason or 'manual')
end

function Health:set_sync_mode(sync_mode)
    self.last_sync_mode = type(sync_mode) == 'string' and sync_mode or ''
    return self:state()
end

function Health:state(status_override)
    local cfg = self.config
    local status = status_override
    if not status then
        if not is_display_sync(self.last_sync_mode) then
            status = 'bypassed'
        elseif self.played < cfg.warmup_sec then
            status = 'warming'
        elseif self.played <= self.grace_until then
            status = 'grace'
        elseif self.health_severity ~= '' then
            status = self.health_severity
        else
            status = 'stable'
        end
    end
    local totals = {}
    for _, counter in ipairs(COUNTERS) do
        totals[counter.key] = self.last[counter.key] or 0
    end
    return {
        unstable = self.health_severity ~= '',
        severity = self.health_severity,
        reason = self.health_reason,
        status = status,
        drops_30s = self.window_drops,
        drops_10s = self.window_burst_drops,
        timing_faults_30s = self.window_timing_faults,
        decoder_drops_30s = self.window_decoder_drops,
        max_avsync = self.window_max_avsync,
        avsync = self.current_avsync,
        jitter = self.current_jitter,
        display_hz = self.display_hz,
        sync = self.last_sync_mode or '',
        played = self.played,
        warmup = cfg.warmup_sec,
        window = cfg.window_sec,
        burst = cfg.burst_sec,
        grace = math.max(0, self.grace_until - self.played),
        reset_reason = self.reset_reason or '',
        totals = totals,
    }
end

local function read_counter(snapshot, counter)
    local counters = snapshot.counters
    local value = snapshot[counter.property]
    if value == nil and type(counters) == 'table' then
        value = counters[counter.property]
        if value == nil then value = counters[counter.key] end
    end
    return tonumber(value)
end

function Health:sample(snapshot)
    snapshot = type(snapshot) == 'table' and snapshot or {}
    local cfg = self.config
    self.played = self.played + 1

    local delta, changed = {}, false
    for _, counter in ipairs(COUNTERS) do
        local value = read_counter(snapshot, counter)
        if value then
            local before = self.last[counter.key]
            if before and value < before then
                -- 播放器切换输出链时可能把累计计数归零，不把归零当成负丢帧。
                self:clear_window(true, true)
            elseif before and value > before then
                delta[counter.key] = value - before
                changed = true
            end
            self.last[counter.key] = value
        end
    end

    local av = tonumber(snapshot.avsync)
    local av_jump = nil
    if av and self.last_avsync and math.abs(av - self.last_avsync) >= 0.025 and self.played > 3 then
        av_jump = av - self.last_avsync
    end
    self.last_avsync = av
    self.current_avsync = av or 0

    local sync_mode = snapshot.video_sync or snapshot.sync or self.last_sync_mode or ''
    if type(sync_mode) ~= 'string' then sync_mode = tostring(sync_mode) end
    self.last_sync_mode = sync_mode

    local jitter = tonumber(snapshot.jitter) or 0
    self.current_jitter = jitter
    local display_hz = tonumber(snapshot.display_fps)
    if not display_hz or display_hz <= 0 then
        display_hz = tonumber(snapshot.estimated_display_fps) or 0
    end
    self.display_hz = display_hz

    local abs_av = av and math.abs(av) or 0
    local display_sync = is_display_sync(sync_mode)
    local in_window = display_sync and self.played >= cfg.warmup_sec and self.played > self.grace_until
    local events = {}
    local health_changed = false

    if in_window then
        local samples = self.recent_samples
        samples[#samples + 1] = {
            t = self.played,
            drop = delta.drop or 0,
            delayed = delta.delayed or 0,
            mistimed = delta.mistimed or 0,
            decoder = delta.decoder or 0,
            av = abs_av,
        }

        local keep = {}
        local drops_30s, drops_10s, timing_faults_30s = 0, 0, 0
        local decoder_drops_30s, max_avsync = 0, 0
        for _, entry in ipairs(samples) do
            local age = self.played - entry.t
            if age < cfg.window_sec then
                keep[#keep + 1] = entry
                drops_30s = drops_30s + entry.drop
                if age < cfg.burst_sec then
                    drops_10s = drops_10s + entry.drop
                end
                timing_faults_30s = timing_faults_30s + entry.delayed + entry.mistimed
                decoder_drops_30s = decoder_drops_30s + entry.decoder
                if entry.av > max_avsync then max_avsync = entry.av end
            end
        end
        self.recent_samples = keep
        self.window_drops = drops_30s
        self.window_burst_drops = drops_10s
        self.window_timing_faults = timing_faults_30s
        self.window_decoder_drops = decoder_drops_30s
        self.window_max_avsync = max_avsync

        local jitter_limit = display_hz >= 90 and cfg.jitter_high_hz or cfg.jitter_std_hz
        if jitter >= jitter_limit then
            self.high_jitter_streak = self.high_jitter_streak + 1
        else
            self.high_jitter_streak = 0
        end
        if abs_av >= cfg.severe_av_sec then
            self.severe_av_streak = self.severe_av_streak + 1
        else
            self.severe_av_streak = 0
        end
        if abs_av >= cfg.mild_av_sec then
            self.mild_av_streak = self.mild_av_streak + 1
        else
            self.mild_av_streak = 0
        end

        local severity, reason = nil, nil
        local safe_baseline = drops_30s == 0 and max_avsync < cfg.safe_av_sec
        if not safe_baseline then
            if drops_30s >= cfg.severe_drops_30s then
                severity = 'severe'
                reason = string.format('sustained_frame_drops(%d_in_%ds)', drops_30s, cfg.window_sec)
            elseif drops_10s >= cfg.severe_drops_10s then
                severity = 'severe'
                reason = string.format('burst_frame_drops(%d_in_%ds)', drops_10s, cfg.burst_sec)
            elseif self.severe_av_streak >= cfg.severe_av_streak then
                severity = 'severe'
                reason = string.format(
                    'sustained_av_drift(%.3fs_%ds)',
                    max_avsync,
                    self.severe_av_streak
                )
            elseif drops_30s >= cfg.collapse_drops_30s
                and timing_faults_30s >= cfg.collapse_timing_30s then
                severity = 'severe'
                reason = string.format(
                    'drops_and_timing_collapse(drop=%d,timing=%d)',
                    drops_30s,
                    timing_faults_30s
                )
            elseif drops_30s >= cfg.mild_drops_30s
                and self.high_jitter_streak >= cfg.mild_jitter_sec then
                severity = 'mild'
                reason = string.format(
                    'drops_with_high_jitter(drop=%d,jitter=%.1f%%)',
                    drops_30s,
                    jitter * 100
                )
            elseif drops_30s >= cfg.mild_drops_30s
                and self.mild_av_streak >= cfg.mild_av_streak then
                severity = 'mild'
                reason = string.format(
                    'drops_with_av_drift(drop=%d,av=%.3fs)',
                    drops_30s,
                    max_avsync
                )
            end
        end

        if severity
            and (self.health_severity == ''
                or (self.health_severity == 'mild' and severity == 'severe')) then
            self.health_severity = severity
            self.health_reason = reason
            health_changed = true
            events[#events + 1] = {
                type = 'health',
                severity = severity,
                reason = reason,
            }
        elseif not severity
            and self.health_severity ~= ''
            and drops_30s == 0
            and timing_faults_30s == 0
            and self.severe_av_streak == 0
            and self.mild_av_streak == 0 then
            self.health_severity = ''
            self.health_reason = ''
            health_changed = true
            events[#events + 1] = { type = 'health', severity = '', reason = '' }
        end
    else
        self.window_drops = 0
        self.window_burst_drops = 0
        self.window_timing_faults = 0
        self.window_decoder_drops = 0
        self.window_max_avsync = 0
        if not display_sync then
            self.high_jitter_streak = 0
            self.severe_av_streak = 0
            self.mild_av_streak = 0
            if self.health_severity ~= '' then
                self.health_severity = ''
                self.health_reason = ''
                health_changed = true
                events[#events + 1] = { type = 'health', severity = '', reason = '' }
            end
        end
    end

    if self.played % 60 == 0 then
        if self.held > 0 then
            events[#events + 1] = { type = 'held', count = self.held }
        end
        events[#events + 1] = { type = 'minute', delta = delta, av_jump = av_jump }
        self.lines = 0
        self.held = 0
    elseif changed or av_jump then
        if self.lines < cfg.event_lines_per_minute then
            self.lines = self.lines + 1
            events[#events + 1] = { type = 'change', delta = delta, av_jump = av_jump }
        else
            self.held = self.held + 1
        end
    end

    return self:state(), events
end

function M.new(options)
    local self = setmetatable({}, Health)
    self.config = build_options(options)
    self.last = {}
    self.played = 0
    self.lines = 0
    self.held = 0
    self.grace_until = 0
    self.current_avsync = 0
    self.current_jitter = 0
    self.display_hz = 0
    self.reset_reason = ''
    self:clear_window(false, true)
    return self
end

return M
