-- 3FP 通用软件准入池；纯计算，不直接操作播放器。
-- 预算与帧上限取自 3FP PlayerSession.cpp，按帧字节和 look-ahead 选开局档。
-- License: MIT
local M = {}

local MIB = 1024 * 1024
local SOFTWARE_POOL_BUDGETS = {
    128 * MIB, 256 * MIB, 384 * MIB, 512 * MIB, 768 * MIB, 2048 * MIB,
}
local MAXIMUM_RUNG = #SOFTWARE_POOL_BUDGETS - 1
local MINIMUM_QUEUED_VIDEO_FRAMES = 3
local MINIMUM_POOL_LOOKAHEAD_FRAMES = 4
local MAXIMUM_SOFTWARE_LOOKAHEAD_FRAMES = 16
local SINGLE_ROUTE_EMPTY_QUEUE_FRAMES = 3
local SINGLE_ROUTE_SOFTWARE_BUDGET_CAP = 640 * MIB
local POOL_BOUND_RATIO_FLOOR = .80
local POOL_STARVED_RATIO_CEILING = .20
local POOL_UPLOAD_SATURATE_SHARE = .80
local POOL_UPLOAD_HEADROOM_SHARE = .50
local POOL_PRECLIMB_BOUND_RATIO = .95
local POOL_PRECLIMB_MAX_RUNG = 2
local POOL_SETTLING_SECONDS = 2
local POOL_GROWTH_WINDOWS = 2
local POOL_GROWTH_PRESENT_RATIO = .75
local POOL_GROWTH_DECODE_RATIO = .90
local POOL_GROWTH_DROP_RATIO = .05
local POOL_GROWTH_BUDGET_SHARE = .25

local function Clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

local function PixelBytes(format)
    format = tostring(format or ''):lower()
    if format == '' then return nil end
    local bytes_per_sample
    local depth = tonumber(format:match('p0*(%d+)'))
    if format:find('p010', 1, true) or format:find('p016', 1, true) then
        depth = format:find('p016', 1, true) and 16 or 10
        bytes_per_sample = 2
    elseif depth and depth > 8 then
        bytes_per_sample = 2
    else
        bytes_per_sample = 1
    end
    local samples_per_pixel
    if format:find('p010', 1, true) or format:find('p016', 1, true) then
        samples_per_pixel = 1.5
    elseif format:find('gray', 1, true) or format:find('yuv400', 1, true) then
        samples_per_pixel = 1
    elseif format:find('nv12', 1, true) or format:find('nv21', 1, true)
        or format:find('420', 1, true) then
        samples_per_pixel = 1.5
    elseif format:find('422', 1, true) then
        samples_per_pixel = 2
    elseif format:find('444', 1, true) or format:find('gbr', 1, true)
        or format:find('rgb', 1, true) then
        samples_per_pixel = 3
    else
        return nil
    end
    local alpha = 0
    if format:find('yuva', 1, true) or format:find('gbrap', 1, true)
        or format:find('rgba', 1, true) then
        alpha = bytes_per_sample
    end
    return samples_per_pixel * bytes_per_sample + alpha
end

function M.frame_bytes(width, height, format)
    width, height = tonumber(width), tonumber(height)
    if not width or not height or width <= 0 or height <= 0 then return end
    local pixel_bytes = PixelBytes(format)
    if not pixel_bytes then return end
    return math.floor(width * height * pixel_bytes + .5)
end

function M.lookahead_frames(fps, seconds)
    fps = tonumber(fps) or 30
    seconds = tonumber(seconds) or .15
    local frames = math.ceil(fps * seconds) + 2
    return Clamp(frames, MINIMUM_QUEUED_VIDEO_FRAMES, MAXIMUM_SOFTWARE_LOOKAHEAD_FRAMES)
end

function M.single_route_frame_cap(bytes)
    if bytes <= 16 * MIB then return 8 end
    if bytes <= 32 * MIB then return 5 end
    if bytes <= 64 * MIB then return 3 end
    return 2
end

function M.budget_bytes(rung, limit)
    rung = Clamp(math.floor(tonumber(rung) or 0), 0, MAXIMUM_RUNG)
    return math.max(1, math.floor(math.min(SOFTWARE_POOL_BUDGETS[rung + 1],
        SINGLE_ROUTE_SOFTWARE_BUDGET_CAP, limit or math.huge)))
end

local function QueueLimit(bytes, frame_cap, budget)
    -- mpv 的异步队列至少准入一帧，随后同时检查样本数与字节数。
    return math.max(1, math.min(frame_cap, math.floor(budget / bytes)))
end

function M.plan(input, options)
    input, options = input or {}, options or {}
    local width, height = tonumber(input.w), tonumber(input.h)
    local fps = tonumber(input.fps) or 30
    if not width or not height or width <= 0 or height <= 0 then return end
    local bytes = M.frame_bytes(width, height, input.pixelformat)
    if not bytes then return end
    local lookahead = M.lookahead_frames(fps,
        tonumber(options.lookahead_seconds) or .15)
    local floor_frames = math.max(MINIMUM_POOL_LOOKAHEAD_FRAMES + 1, lookahead)
    local budget_limit = tonumber(options.budget_limit)
    local floor_bytes = math.min(floor_frames * bytes, M.budget_bytes(MAXIMUM_RUNG, budget_limit))
    local rung = MAXIMUM_RUNG
    for index, budget in ipairs(SOFTWARE_POOL_BUDGETS) do
        if budget >= floor_bytes then rung = index - 1; break end
    end
    if options.current_rung then
        rung = math.max(rung, Clamp(math.floor(tonumber(options.current_rung) or 0),
            0, MAXIMUM_RUNG))
    end
    local budget = M.budget_bytes(rung, budget_limit)
    local frame_cap = math.min(lookahead, M.single_route_frame_cap(bytes))
    local queue_max = QueueLimit(bytes, frame_cap, budget)
    return {
        frame_bytes = bytes,
        frame_mib = bytes / MIB,
        lookahead_frames = lookahead,
        opening_rung = rung,
        budget_bytes = budget,
        budget_mib = budget / MIB,
        frame_cap = frame_cap,
        queue_max = queue_max,
        pool_initial = math.min(SINGLE_ROUTE_EMPTY_QUEUE_FRAMES, queue_max),
        pool_max = queue_max,
    }
end

function M.new_pool(o)
    o = o or {}
    local bytes = math.max(1, tonumber(o.bytes) or 1)
    local frame_cap = math.max(1, math.floor(tonumber(o.frame_cap) or 8))
    local budget_limit = M.budget_bytes(MAXIMUM_RUNG, tonumber(o.budget_limit))
    local self = {
        bytes = bytes,
        frame_cap = frame_cap,
        budget_limit = budget_limit,
        growth_limit = math.floor(math.min(SINGLE_ROUTE_SOFTWARE_BUDGET_CAP,
            tonumber(o.memory_limit) or budget_limit,
            budget_limit + math.min(bytes, math.max(0, tonumber(o.growth_bytes) or 0),
                budget_limit * POOL_GROWTH_BUDGET_SHARE))),
        rung = Clamp(math.floor(tonumber(o.opening_rung) or 0), 0, MAXIMUM_RUNG),
        settle = tonumber(o.settle) or POOL_SETTLING_SECONDS,
        window_seconds = tonumber(o.window) or tonumber(o.settle) or POOL_SETTLING_SECONDS,
        growth_windows = 0,
        changes = 0,
        settled_until = 0,
        window = nil,
        verdict = 'hold',
        last_now = 0,
    }

    function self:limit()
        return QueueLimit(self.bytes, self.frame_cap, self:budget())
    end

    function self:budget()
        return self.growth_budget or M.budget_bytes(self.rung, self.budget_limit)
    end

    function self:reset(now, rung)
        self.rung = Clamp(math.floor(tonumber(rung) or self.rung),
            0, MAXIMUM_RUNG)
        self.growth_windows, self.growth_budget = 0, nil
        self.changes = 0
        -- 3FP 在打开解码器时立即开始第一个池窗口，不额外等一个 settle。
        self.settled_until = tonumber(now) or 0
        self.window = nil
        self.verdict = 'hold'
        return self.rung
    end

    function self:interrupt(now)
        self.window = nil
        self.growth_windows = 0
        self.verdict = 'hold'
        if now then self.settled_until = now + self.settle end
    end

    local function Promote(rung, growth_budget)
        self.rung = rung
        self.growth_budget = growth_budget
        self.growth_windows = 0
        self.window = nil
        self.changes = self.changes + 1
        self.settled_until = (self.last_now or 0) + self.settle
        self.verdict = 'pool'
        return {rung = rung, samples = self:limit(), budget = self:budget()}
    end

    function self:step(s)
        s = s or {}
        local now = tonumber(s.now) or 0
        self.last_now = now
        if s.blocked then
            self:interrupt(now)
            return nil
        end
        if now + 1e-6 < self.settled_until then
            self.window = nil
            return nil
        end
        local keys = {'pump', 'bound', 'starved', 'dropped', 'decoded', 'presented',
            'upload_total'}
        local speed = math.max(.01, tonumber(s.speed) or 1)
        if not self.window then
            self.window = {now = now, speed = speed}
            for _, key in ipairs(keys) do self.window[key] = math.max(0, tonumber(s[key]) or 0) end
            self.verdict = 'hold'
            return nil
        end
        if speed ~= self.window.speed then self:interrupt(now); return nil end
        if now - self.window.now < self.window_seconds - 1e-6 then
            return nil
        end
        local elapsed = now - self.window.now
        if elapsed < 1e-6 then return nil end
        local delta = {}
        for _, key in ipairs(keys) do
            local current = math.max(0, tonumber(s[key]) or 0)
            delta[key] = current - self.window[key]
            if delta[key] < 0 then self:interrupt(now); return nil end
        end
        self.window = {now = now, speed = speed}
        for _, key in ipairs(keys) do self.window[key] = math.max(0, tonumber(s[key]) or 0) end
        local source = math.max(0, tonumber(s.source_fps) or 0)
        local demand = source * speed
        local pump_ratio = delta.pump > 0 and delta.pump or 0
        local bound_ratio = pump_ratio > 0 and delta.bound / pump_ratio or 0
        local starved_ratio = pump_ratio > 0 and delta.starved / pump_ratio or 0
        local presented_fps = delta.presented / elapsed
        local missing_source = demand > 0 and presented_fps < demand * .9
        local frame_period = demand > 0 and 1 / demand or 0
        local upload_cost = delta.presented > 0
            and (delta.upload_total / 1e9) / delta.presented or 0
        local pre_climb = delta.dropped == 0 and bound_ratio >= POOL_PRECLIMB_BOUND_RATIO
        local verdict = 'hold'
        if delta.presented == 0 then
            verdict = 'stalled'
        elseif missing_source and starved_ratio > POOL_STARVED_RATIO_CEILING then
            verdict = 'decode'
        elseif frame_period > 0 and bound_ratio >= POOL_BOUND_RATIO_FLOOR
            and upload_cost >= frame_period * POOL_UPLOAD_SATURATE_SHARE then
            verdict = 'present'
        elseif missing_source and (delta.dropped > 0 or pre_climb)
            and bound_ratio >= POOL_BOUND_RATIO_FLOOR
            and starved_ratio <= POOL_STARVED_RATIO_CEILING
            and (frame_period == 0 or upload_cost < frame_period * POOL_UPLOAD_HEADROOM_SHARE) then
            verdict = 'climb'
        end
        if verdict == 'climb' then
            local current = self:limit()
            local last = pre_climb and POOL_PRECLIMB_MAX_RUNG or MAXIMUM_RUNG
            for target = self.rung + 1, last do
                local budget = M.budget_bytes(target, self.budget_limit)
                if QueueLimit(self.bytes, self.frame_cap, budget) > current then
                    return Promote(target)
                end
            end
            -- 预算内没有可增帧的档位，持续严重缺帧时只借够一个实际帧的内存。
            local needed = self.bytes * (current + 1)
            if not self.growth_budget and current < self.frame_cap
                and needed > self.budget_limit and needed <= self.growth_limit
                and presented_fps < demand * POOL_GROWTH_PRESENT_RATIO
                and delta.decoded >= demand * elapsed * POOL_GROWTH_DECODE_RATIO
                and delta.dropped >= math.max(3, demand * elapsed * POOL_GROWTH_DROP_RATIO) then
                self.growth_windows = self.growth_windows + 1
                if self.growth_windows >= POOL_GROWTH_WINDOWS then
                    return Promote(self.rung, needed)
                end
            else
                self.growth_windows = 0
            end
        else
            self.growth_windows = 0
        end
        -- 供帧恢复后保留已升高的预算，避免同一软解播放段反复改写队列上限。
        self.verdict = verdict
        return nil
    end

    self:reset(tonumber(o.now) or 0, tonumber(o.opening_rung) or self.rung)
    return self
end

return M
