-- 自适应画质分档与连续过载保护；纯状态机，不直接读写播放器属性。
-- License: MIT
local M = {}

local VALID_TIERS = {low = true, balanced = true, medium = true, high = true}
local TIER_ORDER = {low = 1, balanced = 2, medium = 3, high = 4}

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

local function threshold_scale(class)
    if class == 'flagship' then return 1.9 end
    if class == 'upper_high' then return 1.45 end
    if class == 'high' then return 1.0 end
    return 0.78
end

local function ladder_for(tier, class, concurrent)
    local definitions
    if tier == 'high' then
        definitions = {
            {id = 'fsrcnnx', max = 310000000},
            {id = 'nscale', max = 520000000},
            {id = 'nscale-fast', max = 820000000},
        }
    elseif tier == 'medium' then
        definitions = {
            {id = 'nscale', max = 190000000},
            {id = 'nscale-fast', max = 330000000},
        }
    elseif tier == 'balanced' then
        definitions = {
            {id = 'nscale-fast', max = 105000000},
        }
    else
        definitions = {}
    end
    local scale = threshold_scale(class)
    if concurrent then scale = scale * 0.55 end
    local ladder = {}
    for _, definition in ipairs(definitions) do
        ladder[#ladder + 1] = {
            id = definition.id,
            max_pixel_rate = math.floor(definition.max * scale + 0.5),
            estimated = false,
        }
    end
    ladder[#ladder + 1] = {id = 'off', max_pixel_rate = 0, estimated = false}
    return ladder
end

local function default_plan()
    return {
        state = 'disabled', reason = '默认关闭', detail = '自适应画质默认关闭',
        enabled = false, auto_superres = false, guard_enabled = false,
        tier = 'balanced', gpu = 'unknown', gpu_class = 'balanced', vendor = 'unknown',
        profile = 'off', suggested = 'off', level = 0, ladder = {},
        pixel_rate = 0, source_w = 0, source_h = 0, source_fps = 0,
        protected = false, concurrent_ai = false, estimate = false,
        recommendations = {chroma = 'keep', smooth = 'keep', deband = 'keep'},
    }
end

local function normalize_options(options)
    options = type(options) == 'table' and options or {}
    local tier = trim(options.tier):lower()
    if not VALID_TIERS[tier] then tier = 'auto' end
    return {
        enabled = boolean(options.enabled, false),
        tier = tier,
        superres = boolean(options.superres, false),
        guard = boolean(options.guard, false),
        protect_4k = boolean(options.protect_4k, true),
        protect_hdr = boolean(options.protect_hdr, false),
        max_fps = math.max(1, number(options.max_fps, 60.5)),
        recover = boolean(options.recover, false),
    }
end

function M.plan(input, options)
    input = type(input) == 'table' and input or {}
    local opts = normalize_options(options)
    local result = default_plan()
    result.enabled, result.auto_superres, result.guard_enabled =
        opts.enabled, opts.superres, opts.guard
    if not opts.enabled then return result end
    result.reason, result.detail = 'waiting', '等待视频与显卡信息'

    local capability = type(input.capability) == 'table' and input.capability or {}
    local video = type(input.video) == 'table' and input.video or nil
    local tier = opts.tier ~= 'auto' and opts.tier
        or (VALID_TIERS[capability.tier] and capability.tier or 'balanced')
    local gpu_class = capability.class or tier
    result.tier, result.gpu_class = tier, gpu_class
    result.gpu = capability.gpu or 'unknown'
    result.vendor = capability.vendor or 'unknown'
    result.ladder = ladder_for(tier, gpu_class, input.ai_active == true)
    result.concurrent_ai = input.ai_active == true

    if input.manual == true then
        result.state, result.reason, result.detail = 'manual', 'manual-selection', '用户已选画质保持不变'
        return result
    end
    if input.rules_active ~= true then
        result.state, result.reason, result.detail = 'standby', 'master-off', '自动超分总开关关闭，不启用自适应超分'
        return result
    end
    if not opts.superres then
        result.state, result.reason, result.detail = 'standby', 'superres-disabled', '未明确开启自适应超分'
        return result
    end
    if not video then
        result.state = 'waiting'
        return result
    end

    local width = math.max(0, number(video.w, 0))
    local height = math.max(0, number(video.h, 0))
    local fps = math.max(0, number(video.fps, 0))
    result.source_w, result.source_h, result.source_fps = width, height, fps
    if width <= 0 or height <= 0 or fps <= 0 then
        result.state = 'waiting'
        result.reason, result.detail = 'video-parameters', '等待完整视频尺寸和帧率'
        return result
    end

    local display_w = math.max(width, number(video.target_w, width))
    local display_h = math.max(height, number(video.target_h, height))
    result.pixel_rate = display_w * display_h * fps

    local guarded
    if video.stereo == true then
        guarded = {'3d', '3D 转换中不启用自适应超分'}
    elseif video.tv_led == true then
        guarded = {'tv-led', 'TV-led 直通中不启用自适应超分'}
    elseif video.dolby_vision == true then
        guarded = {'dv', '杜比视界片源保持原处理链'}
    elseif video.interlaced == true then
        guarded = {'interlaced', '隔行片源保持原处理链'}
    elseif video.image == true then
        guarded = {'image', '图片不启用自适应超分'}
    elseif width > 7000 or height > 3000 then
        guarded = {'8k', '8K 片源不启用自适应超分'}
    elseif opts.protect_hdr and (video.hdr == true or video.hdr == 'pq' or video.hdr == 'hlg') then
        guarded = {'hdr', 'HDR 片源保持原色彩处理链'}
    elseif opts.protect_4k and (width > 1920 or height > 1080 or width * height > 2100000) then
        guarded = {'4k', '4K 保护保持原画质处理链'}
    end
    if guarded then
        result.state, result.reason, result.detail = 'protected', guarded[1], guarded[2]
        result.protected = true
        result.recommendations = {chroma = 'keep', smooth = 'keep', deband = 'keep'}
        return result
    end

    if fps > opts.max_fps then
        result.state, result.reason, result.detail = 'standby', 'high-fps', '高帧率片源不启用自适应超分'
        return result
    end

    if tier == 'low' then
        result.state, result.reason, result.detail = 'standby', 'low-tier', '入门显卡保持原画质'
        return result
    end

    local selected_index
    for index, item in ipairs(result.ladder) do
        if item.id ~= 'off' and result.pixel_rate <= item.max_pixel_rate then
            selected_index = index
            break
        end
    end
    if not selected_index or not result.ladder[selected_index]
        or result.ladder[selected_index].id == 'off' then
        result.state, result.reason, result.detail = 'standby', 'pixel-rate', '当前像素率超过自动超分预算'
        result.level = #result.ladder
        return result
    end

    local suggested = result.ladder[selected_index].id
    result.suggested, result.level = suggested, selected_index
    if not opts.superres then
        result.state, result.reason, result.detail = 'standby', 'superres-disabled', '已推荐超分，但自动应用默认关闭'
    else
        result.state, result.reason, result.detail = 'active', 'budget-fit', '按显卡档位与像素率选择'
        result.profile = suggested
    end

    -- 只发布建议；用户已有的缩放、色度、平滑和去色带设置不在这里改动。
    local load = result.pixel_rate / math.max(1, result.ladder[1].max_pixel_rate or 1)
    result.recommendations = {
        chroma = load <= 0.75 and 'available' or 'keep',
        smooth = load <= 0.90 and 'available' or 'keep',
        deband = (video.bitrate_bpppf and video.bitrate_bpppf > 0
            and video.bitrate_bpppf <= 0.06) and 'low-bitrate' or 'keep',
    }
    return result
end

local function guard_defaults(options)
    options = type(options) == 'table' and options or {}
    return {
        interval = math.max(0.5, number(options.interval, 2)),
        start_delay = math.max(0, number(options.start_delay, 8)),
        change_cooldown = math.max(0, number(options.change_cooldown, 8)),
        bad_samples = math.max(1, math.floor(number(options.bad_samples, 2))),
        good_samples = math.max(1, math.floor(number(options.good_samples, 15))),
        recover = boolean(options.recover, false),
        high_ratio = math.max(0.01, number(options.high_ratio, 0.78)),
        low_ratio = math.max(0, number(options.low_ratio, 0.50)),
        drop_delta = math.max(1, number(options.drop_delta, 2)),
        mistimed_delta = math.max(1, number(options.mistimed_delta, 3)),
        avsync = math.max(0, number(options.avsync, 0.25)),
        progress_ratio = math.max(0.1, number(options.progress_ratio, 0.85)),
    }
end

function M.new_guard(options)
    local self = {
        o = guard_defaults(options),
        state = 'idle', ready_at = 0, bad = 0, good = 0,
        last_drops = nil, last_mistimed = nil, last_vo_delayed = nil,
        last_wall = nil, last_pos = nil, last_action = nil,
    }

    function self:reset(now, delay)
        now = number(now, 0)
        self.state = 'stable'
        self.ready_at = now + math.max(0, number(delay, self.o.start_delay))
        self.bad, self.good = 0, 0
        self.last_drops, self.last_mistimed, self.last_vo_delayed = nil, nil, nil
        self.last_wall, self.last_pos = nil, nil
        self.last_action = nil
    end

    function self:interrupt(now, delay)
        now = number(now, 0)
        self.state = 'cooldown'
        self.ready_at = math.max(self.ready_at, now + math.max(0, number(delay, self.o.interval)))
        self.bad, self.good = 0, 0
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
            self.last_wall = now
            self.last_pos = tonumber(sample.time_pos)
            self.bad, self.good = 0, 0
            return nil
        end

        local drop_delta = drops - self.last_drops
        local mistimed_delta = mistimed - self.last_mistimed
        local vo_delta = vo_delayed - self.last_vo_delayed
        local ratio = tonumber(sample.ratio)
        if ratio and (ratio ~= ratio or ratio < 0 or ratio == math.huge) then ratio = nil end
        local avsync = math.abs(number(sample.avsync, 0))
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

        local render_bad = ratio ~= nil and ratio >= self.o.high_ratio
        local drop_bad = drop_delta >= self.o.drop_delta or vo_delta >= self.o.drop_delta
        local mistimed_bad = mistimed_delta >= self.o.mistimed_delta
        local clock_bad = avsync >= self.o.avsync
        local progress_bad = progress_valid and progress_ratio < self.o.progress_ratio
        local bad = render_bad or drop_bad or mistimed_bad or clock_bad or progress_bad
        local good = self.o.recover and ratio ~= nil and ratio <= self.o.low_ratio
            and drop_delta == 0 and vo_delta == 0 and mistimed_delta == 0
            and not clock_bad and not progress_bad

        if bad then
            self.state = 'pressure'
            self.bad, self.good = self.bad + 1, 0
            if self.bad >= self.o.bad_samples then
                local reasons = {}
                if render_bad then reasons[#reasons + 1] = 'render' end
                if drop_bad then reasons[#reasons + 1] = 'drops' end
                if mistimed_bad then reasons[#reasons + 1] = 'mistimed' end
                if clock_bad then reasons[#reasons + 1] = 'avsync' end
                if progress_bad then reasons[#reasons + 1] = 'progress' end
                local action = {
                    action = 'downgrade',
                    reason = table.concat(reasons, '+'),
                    bad_samples = self.bad,
                    drop_delta = drop_delta, vo_delta = vo_delta,
                    mistimed_delta = mistimed_delta, ratio = ratio or 0,
                    avsync = avsync, progress_ratio = progress_ratio or 1,
                }
                self.last_action = action
                self.bad, self.good = 0, 0
                self.ready_at = now + self.o.change_cooldown
                self.state = 'cooldown'
                return copy(action)
            end
        elseif good then
            self.state = 'headroom'
            self.good, self.bad = self.good + 1, 0
            if self.good >= self.o.good_samples then
                local action = {
                    action = 'recover', reason = 'headroom', good_samples = self.good,
                    ratio = ratio or 0,
                }
                self.last_action = action
                self.bad, self.good = 0, 0
                self.ready_at = now + self.o.change_cooldown
                self.state = 'cooldown'
                return copy(action)
            end
        else
            self.state = 'stable'
            self.bad, self.good = 0, 0
        end
        return nil
    end

    return self
end

function M.next_level(ladder, level, direction)
    level = math.max(1, math.floor(number(level, 1)))
    direction = direction == -1 and -1 or 1
    local next_level = math.max(1, math.min(#(ladder or {}), level + direction))
    local entry = ladder and ladder[next_level] or nil
    return next_level, entry and entry.id or 'off', entry
end

function M.valid_tier(value)
    return VALID_TIERS[trim(value):lower()] == true
end

function M.tier_rank(value)
    return TIER_ORDER[trim(value):lower()] or 0
end

return M
