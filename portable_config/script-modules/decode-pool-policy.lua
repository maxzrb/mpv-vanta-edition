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

-- 首帧前只有解复用器的格式名。半平面格式的编号不等于分量位深。
local SEMIPLANAR = {
    nv12 = '420', nv21 = '420', nv16 = '422', nv24 = '444', nv42 = '444',
    p010 = '420', p012 = '420', p016 = '420',
    p210 = '422', p212 = '422', p216 = '422',
    p410 = '444', p412 = '444', p416 = '444',
}
local PACKED_BYTES = {
    rgb24 = 3, bgr24 = 3, rgb48 = 6, bgr48 = 6,
    rgba = 4, bgra = 4, argb = 4, abgr = 4, rgba64 = 8, bgra64 = 8,
    rgb0 = 4, bgr0 = 4, ['0rgb'] = 4, ['0bgr'] = 4,
    yuyv422 = 2, uyvy422 = 2, yvyu422 = 2,
}

function M.frame_bytes(width, height, format, average_bpp)
    width, height = tonumber(width), tonumber(height)
    if not width or not height or width <= 0 or height <= 0 then return end
    local pixels = width * height
    local bpp = tonumber(average_bpp)
    -- 核心按平面存储位数报告 average-bpp，包含每个分量的对齐位和透明通道。
    -- 奇数宽高的色度需独立向上取整。行跨度和分配开销仍由原生队列核算。
    local reported = bpp and bpp > 0 and math.ceil(pixels * bpp / 8) or nil
    if reported and width % 2 == 0 and height % 2 == 0 then return reported end

    format = tostring(format or ''):lower():gsub('[bl]e$', '')
    local semi = SEMIPLANAR[format]
    local chroma = semi or format:match('^yuva?j?(%d%d%d)p')
    local depth = tonumber(format:match('pf?(%d+)$') or format:match('^grayf?(%d+)$')) or 8
    local bytes = depth > 16 and 4 or depth > 8 and 2 or 1
    if semi then bytes = format:sub(1, 1) == 'p' and 2 or 1 end
    if chroma == '420' or chroma == '422' or chroma == '444' then
        local cw = chroma == '444' and width or math.ceil(width / 2)
        local ch = chroma == '420' and math.ceil(height / 2) or height
        local alpha = format:match('^yuva') and pixels or 0
        return (pixels + alpha + 2 * cw * ch) * bytes
    end
    if reported then return reported end
    if PACKED_BYTES[format] then return pixels * PACKED_BYTES[format] end
    if format:match('^gray') or format:match('^yuv400') then return pixels * bytes end
    if format:match('^gbrap') then return pixels * 4 * bytes end
    if format:match('^gbrp') then return pixels * 3 * bytes end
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
    local bytes = M.frame_bytes(width, height, input.pixelformat, input.average_bpp)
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

    function self:limit(frame_cap)
        return QueueLimit(self.bytes, frame_cap or self.frame_cap, self:budget())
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
