-- 3FP 软件解码线程梯子；纯计算，不直接操作播放器。
-- 仅 CPU 软解使用；固定档位 4／8／16／24／32，按 2 秒窗口只升不降。
-- License: MIT
local M = {}

local LADDER = {4, 8, 16, 24, 32}
local MINIMUM_THREADS = 4
local MAXIMUM_THREADS = 64
local COLD_START_WORST_FRAME_BYTES = 6
-- max_frame_delay 是 FFmpeg AV1/dav1d 的私有解码选项；其它解码器
-- 只接收通用线程数，避免把不存在的 AVOption 注入普通 H.264/HEVC 解码器。
local FRAME_DELAY_CODECS = {av1 = true}

local function Clamp(value, minimum, maximum)
    return math.max(minimum, math.min(maximum, value))
end

function M.plan(input, options)
    input, options = input or {}, options or {}
    local cores = math.max(1, math.floor(tonumber(input.cores) or 8))
    local max_threads = math.max(1, math.floor(tonumber(options.max_threads) or 32))
    local reserve = math.max(0, math.floor(tonumber(options.reserve) or 4))
    -- 3FP 的自适应路径从 floor 起步；硬件解码不进入这里。
    -- 线程预算先于 floor 生效，小机器不会为了凑 4 线程而越过预算。
    local requested_ceiling = math.floor(tonumber(input.ceiling) or 0)
    local ceiling = requested_ceiling > 0
        and Clamp(requested_ceiling, 1, math.min(max_threads, MAXIMUM_THREADS))
        or math.max(1, math.min(max_threads, MAXIMUM_THREADS, cores - reserve))
    local initial = math.min(
        math.max(1, math.floor(tonumber(input.initial) or MINIMUM_THREADS)), ceiling)
    return {
        initial = initial,
        ceiling = ceiling,
        boundary = math.max(0, math.floor(tonumber(options.boundary) or 0)),
        ladder = LADDER,
        cores = cores,
        reserve = reserve,
    }
end

function M.frame_delay(input, options)
    input, options = input or {}, options or {}
    local codec = tostring(input.codec or ''):lower()
    local w = math.max(0, math.floor(tonumber(input.width) or 0))
    local h = math.max(0, math.floor(tonumber(input.height) or 0))
    local threads = math.max(1, math.floor(tonumber(input.threads) or MINIMUM_THREADS))
    local budget = math.max(0, tonumber(input.budget) or 0)
    local frame_step = w * h * COLD_START_WORST_FRAME_BYTES * 4
    local max_frame_delay = math.max(0, math.floor(tonumber(options.max_frame_delay) or 32))
    local frame_delay = 0
    if FRAME_DELAY_CODECS[codec] and budget > 0 and frame_step > 0 and max_frame_delay > 0 then
        frame_delay = math.floor(budget / frame_step) - 8
        frame_delay = Clamp(frame_delay, 0, math.min(threads, max_frame_delay))
        -- 过小深度没有稳定收益，交回解码器的默认调度。
        if frame_delay <= math.min(8, math.ceil(math.sqrt(threads))) then frame_delay = 0 end
    end
    return frame_delay
end

local function NextRung(self, target)
    local next = self.ceiling
    for _, value in ipairs(self.ladder) do
        if value > self.threads and value <= self.ceiling
            and (not target or value >= target) then
            next = value
            break
        end
    end
    if self.boundary > self.threads and next > self.boundary then
        next = self.boundary
    end
    return next
end

function M.new(o)
    o = o or {}
    local ceiling = math.max(1, math.floor(tonumber(o.ceiling) or tonumber(o.initial) or 4))
    local initial = Clamp(math.floor(tonumber(o.initial) or MINIMUM_THREADS), 1, ceiling)
    local self = {
        threads = initial,
        initial = initial,
        ceiling = ceiling,
        boundary = math.max(0, math.floor(tonumber(o.boundary) or 0)),
        ladder = o.ladder or LADDER,
        window_seconds = tonumber(o.window) or 2,
        settle = tonumber(o.settle) or 1,
        changes = 0,
        settled_until = 0,
        window = nil,
        verdict = 'hold',
        last_now = 0,
    }
    function self:current()
        return self.threads
    end

    function self:reset(now)
        self.threads = Clamp(self.initial, 1, self.ceiling)
        self.changes = 0
        -- 3FP 在打开解码器时立即开始第一个窗口，不额外等一个 settle。
        self.settled_until = tonumber(now) or 0
        self.window = nil
        self.verdict = 'hold'
        return self.threads
    end

    function self:interrupt(now)
        self.window = nil
        self.verdict = 'hold'
        if now then self.settled_until = now + self.settle end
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
        local decoded = math.max(0, tonumber(s.decoded) or 0)
        local presented = math.max(0, tonumber(s.presented) or 0)
        if not self.window or decoded < self.window.decoded or presented < self.window.presented then
            -- 任一计数回退后重新取样，本窗口的帧增量已经不可比较。
            self.window = {now = now, decoded = decoded, presented = presented}
            self.verdict = 'hold'
            return nil
        end
        if now - self.window.now < self.window_seconds - 1e-6 then return nil end
        local decoded_delta = decoded - self.window.decoded
        local presented_delta = presented - self.window.presented
        local elapsed = math.max(1e-6, now - self.window.now)
        self.window = {now = now, decoded = decoded, presented = presented}
        if decoded_delta == 0 and presented_delta == 0 then
            self.verdict = 'hold'
            return nil
        end
        local source = math.max(0, tonumber(s.source_fps) or 0)
        local speed = math.max(.01, tonumber(s.speed) or 1)
        local demand = source * speed
        local decoded_fps = decoded_delta / elapsed
        -- 解码器供帧必须达到片源实际需求。VO 掉帧只说明呈现侧受限，
        -- 不能拿“解码积压高于呈现增量”反过来掩盖解码吞吐不足。
        local decoder_short = demand > 0 and decoded_fps < demand * .95
        local healthy = not decoder_short
        if healthy then
            self.verdict = 'healthy'
            return nil
        end
        if self.threads >= self.ceiling then
            self.verdict = 'cap'
            return nil
        end
        -- 按当前缺口的比例预测所需并发，一次升到足够档位。4 线程仅输出
        -- 20–40% 需求时直接到预算上限，避免逐档重建多次视频链。
        local target = self.threads
        if demand > 0 then
            if decoded_fps <= 0 then
                target = self.ceiling
            else
                target = math.ceil(self.threads * demand / decoded_fps)
            end
        end
        local next = NextRung(self, target)
        if next <= self.threads then
            self.verdict = 'cap'
            return nil
        end
        self.threads = next
        self.changes = self.changes + 1
        -- 3FP 在线程升档后同时清零窗口起点：settle 结束后重新开一个完整窗口。
        self.window = nil
        self.settled_until = now + self.settle
        self.verdict = 'climb'
        return {threads = next, verdict = 'climb'}
    end

    self:reset(tonumber(o.now) or 0)
    return self
end

return M
