-- 过载追赶的时间判定；输入播放快照，输出请求，不直接操作播放器。
-- License: MIT
local M = {}

function M.new(o)
    local self = {o = o, high_since = nil, low_since = nil, not_before = 0,
        changed_at = 0, retry_at = 0, retries = 0, probe_at = nil,
        sync_at = 0, sync_retries = 0, sync_suppressed = false,
        sync_supply_sample = nil, sync_supply_short = nil}

    function self:interrupt(now)
        self.high_since, self.low_since, self.lag_sample = nil, nil, nil
        self.sync_since, self.sync_base = nil, nil
        self.drop_sample, self.drop_pressure = nil, false
        self.drop_seen, self.decoded_seen, self.drop_at = nil, nil, nil
        self.sync_supply_sample, self.sync_supply_short = nil, nil
        self.not_before = now + self.o.settle
    end

    function self:reset(now)
        self.changed_at, self.retry_at, self.retries, self.probe_at = now, 0, 0, nil
        self.sync_at, self.sync_retries = now, 0
        self.sync_suppressed = false
        self:interrupt(now)
    end

    function self:commit(reference, now)
        if reference then
            if self.probe_at and now - self.probe_at < self.o.retry then
                self.retries = math.min(self.retries + 1, 3)
            end
            self.retry_at = now + math.min(self.o.retry * 2 ^ self.retries, 240)
            self.probe_at = nil
        else
            self.probe_at = now
        end
        self.changed_at = now
        self.sync_at, self.sync_retries = now + (self.o.sync_interval or 10), 0
        if not reference then self.sync_suppressed = false end
        self:interrupt(now)
    end

    function self:resynced(now)
        self.sync_retries = self.sync_retries + 1
        local maximum = math.max(1, math.floor(tonumber(self.o.sync_max_retries) or 1))
        if self.sync_retries >= maximum then
            self.sync_suppressed = true
            self.sync_at = math.huge
        else
            self.sync_at = now + (self.o.sync_interval or 10)
        end
        self:interrupt(now)
    end

    function self:decode_supply_short(s)
        local decoded, fps, speed = tonumber(s.decoded), tonumber(s.fps), tonumber(s.speed) or 1
        if not decoded or not fps or fps <= 0 or speed <= 0 then
            self.sync_supply_sample, self.sync_supply_short = nil, nil
            return nil
        end
        local previous = self.sync_supply_sample
        if not previous or decoded < previous.decoded or fps ~= previous.fps
            or speed ~= previous.speed then
            self.sync_supply_sample = {now = s.now, decoded = decoded, fps = fps, speed = speed}
            self.sync_supply_short = nil
            return nil
        end
        local elapsed = s.now - previous.now
        if elapsed < (self.o.drop_window or 2) then return self.sync_supply_short end
        local decoded_fps = (decoded - previous.decoded) / elapsed
        self.sync_supply_short = decoded_fps < fps * speed * (self.o.supply_ratio or .9)
        self.sync_supply_sample = {now = s.now, decoded = decoded, fps = fps, speed = speed}
        return self.sync_supply_short
    end

    function self:lag_pressure(s, lag)
        -- 声音领先也可能由输出阻塞或外部音轨引起。只有同一持续落后窗口
        -- 确实少解出了帧，才允许自动切到参考帧。缺计数时保持完整解码。
        local decoded, fps, speed = tonumber(s.decoded), tonumber(s.fps), tonumber(s.speed) or 1
        if lag < self.o.enter_lag or not decoded or not fps or fps <= 0 or speed <= 0 then
            self.lag_sample = nil
            return false
        end
        local sample = self.lag_sample
        if not sample or sample.fps ~= fps or sample.speed ~= speed
            or decoded < sample.last or s.now < sample.now then
            self.lag_sample = {now = s.now, decoded = decoded, last = decoded, fps = fps, speed = speed}
            return false
        end
        sample.last = decoded
        local elapsed = s.now - sample.now
        if elapsed < self.o.enter_hold then return false end
        self.lag_sample = nil
        return decoded - sample.decoded < fps * speed * elapsed * (self.o.supply_ratio or .9)
    end

    function self:decode_drop_pressure(s)
        local count, fps, speed = tonumber(s.dropped), tonumber(s.fps), tonumber(s.speed) or 1
        local decoded = tonumber(s.decoded)
        if not count or not decoded or not fps or fps <= 0 or speed <= 0 then
            self.drop_sample, self.drop_pressure = nil, false
            self.drop_seen, self.decoded_seen, self.drop_at = nil, nil, nil
            return false
        end
        local previous = self.drop_sample
        local window = self.o.drop_window or 2
        if not previous or count < self.drop_seen or decoded < self.decoded_seen
            or speed ~= previous.speed or fps ~= previous.fps then
            self.drop_sample = {now = s.now, count = count, decoded = decoded, speed = speed, fps = fps}
            self.drop_seen, self.decoded_seen, self.drop_at = count, decoded, nil
            self.drop_pressure = false
            return false
        end
        if self.drop_seen and count > self.drop_seen then self.drop_at = s.now
        end
        self.drop_seen, self.decoded_seen = count, decoded
        local elapsed = s.now - previous.now
        if elapsed >= window then
            local demand = fps * speed * elapsed
            local drops = count - previous.count
            -- 用同一个实际时间窗统计 VO 掉帧与解码输出，倍速只影响需求。
            self.drop_pressure = drops >= 3 and drops >= demand * (self.o.drop_ratio or .05)
                and decoded - previous.decoded < demand * (self.o.supply_ratio or .9)
            self.drop_sample = {now = s.now, count = count, decoded = decoded, speed = speed, fps = fps}
        end
        -- 窗口统计不能让已经停止的瞬间掉帧继续积累“持续过载”时间。
        return self.drop_pressure and self.drop_at and s.now - self.drop_at <= window / 2
    end

    function self:step(s)
        if s.blocked or s.busy then self:interrupt(s.now); return end
        if s.now < self.not_before then return end
        local lag = tonumber(s.lag)
        if not lag or lag ~= lag or lag == math.huge or lag == -math.huge then
            self:interrupt(s.now)
            return
        end
        if s.reference or s.sync_only then
            self.high_since = nil
            local supply_short = self:decode_supply_short(s)
            -- 只在完整观测窗证明供帧充足、但落后仍没有改善时做限频补救。
            -- 正在追上、计数缺失或解码器仍饱和时，重新定位会额外打断播放。
            if lag >= (self.o.sync_lag or .75) and not self.sync_suppressed
                and not supply_short and tonumber(s.decoded) then
                if not self.sync_since or lag < self.sync_base - self.o.leave_lag then
                    self.sync_since, self.sync_base = s.now, lag
                end
                if supply_short == false and s.now >= self.sync_at
                    and s.now - self.sync_since >= (self.o.sync_hold or 2) then
                    return 'resync'
                end
            else
                self.sync_since, self.sync_base = nil, nil
            end
            if s.reference and (self.o.recover or s.recover_reference) and math.abs(lag) <= self.o.leave_lag then
                self.low_since = self.low_since or s.now
                if s.now >= self.retry_at and s.now - self.low_since >= self.o.leave_hold
                    and s.now - self.changed_at >= self.o.minimum then return 'full' end
            else
                self.low_since = nil
            end
        else
            self.low_since = nil
            local decode_drop = self:decode_drop_pressure(s)
            if self:lag_pressure(s, lag) then return 'reference' end
            if decode_drop then
                self.high_since = self.high_since or s.now
                if s.now - self.high_since >= self.o.enter_hold then return 'reference' end
            else
                self.high_since = nil
            end
        end
    end

    return self
end

return M
