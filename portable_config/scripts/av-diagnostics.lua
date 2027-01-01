--[[
  * av-diagnostics.lua v.1.1.0
  * 专有影音诊断面板：输出链、音频后端、片源状态和连续同步健康。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'
local options = require 'mp.options'

local o = {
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
    playback_summary = true,
}
options.read_options(o, 'av_diagnostics')

local MENU_TYPE = 'av_diagnostics'

local function resolve_config_path(relative)
    local directory = mp.get_property('config-dir', '')
    if directory and directory ~= '' then
        directory = directory:gsub('[/\\]+$', '')
        local separator = package.config:sub(1, 1)
        return directory .. separator .. relative:gsub('/', separator)
    end
    return mp.command_native({ 'expand-path', '~~/' .. relative })
end

local function load_module(name)
    local candidates = {}
    local expanded = resolve_config_path('script-modules/' .. name)
    if expanded and expanded ~= '' then candidates[#candidates + 1] = expanded end
    local found = mp.find_config_file('script-modules/' .. name)
    if found and found ~= '' then candidates[#candidates + 1] = found end
    local last_error = nil
    for _, path in ipairs(candidates) do
        local loader, err = loadfile(path)
        if loader then return loader() end
        last_error = err
    end
    error(last_error or ('无法加载脚本模块：' .. tostring(name)))
end

local SyncHealth = load_module('sync-health-core.lua')
local health = SyncHealth.new(o)
local health_state = health:state('idle')

local is_idle = mp.get_property_native('idle-active') == true
local is_paused = mp.get_property_native('pause') == true
local vo_configured = mp.get_property_native('vo-configured') == true
local video_image = mp.get_property_native('current-tracks/video/image')
local paused_for_cache = mp.get_property_native('paused-for-cache') == true
local is_seeking = mp.get_property_native('seeking') == true
local last_display_fps = mp.get_property_number('display-fps') or 0
local last_sync_mode = mp.get_property('video-sync', '')
local health_timer = nil

local STATUS_LABEL = {
    idle = '空闲',
    paused = '已暂停',
    cache = '缓存等待',
    seek = '跳转中',
    warming = '预热中',
    grace = '恢复校准',
    stable = '稳定',
    mild = '轻度异常',
    severe = '严重异常',
    bypassed = '同步模式旁路',
}

local function publish_state(status_override)
    health_state = health:state(status_override)
    mp.set_property_native('user-data/sync-health', health_state)
end

local function health_active()
    return not is_idle
        and not is_paused
        and vo_configured
        and not paused_for_cache
        and not is_seeking
        and video_image == false
end

local function inactive_status()
    if is_idle then return 'idle' end
    if is_paused then return 'paused' end
    if paused_for_cache then return 'cache' end
    if is_seeking then return 'seek' end
    return 'idle'
end

local function current_status()
    if health_active() then return nil end
    return inactive_status()
end

local function fixed(value, format)
    return value and string.format(format, value) or '-'
end

-- 按进程标记并在锁内滚动整行。多开时没有共用的文件偏移，也不写媒体地址。
local summary_limit = 128 * 1024
local summary_path = resolve_config_path('files/playback-diagnostics.log')
local pid = mp.get_property_number('pid')
local store, metrics
local function write_summary(text)
    if not o.playback_summary then return end
    if not store then
        local loaded, module = pcall(load_module, 'safe-file.lua')
        if not loaded then
            msg.warn(tostring(module))
            o.playback_summary = false
            return
        end
        store = module
        local ready, err = store.ensure_directory(utils.split_path(summary_path))
        if not ready then
            msg.warn(tostring(err))
            o.playback_summary = false
            return
        end
    end
    local line = os.date('%Y-%m-%d %H:%M:%S') .. ' pid=' .. tostring(pid) .. ' ' .. text .. '\n'
    local ok, err = store.update(summary_path, function(previous)
        local excess = #previous + #line - summary_limit
        if excess > 0 then
            local newline = previous:find('\n', excess, true)
            previous = newline and previous:sub(newline + 1) or ''
        end
        return previous .. line
    end)
    if not ok then msg.warn('写入播放摘要失败：' .. tostring(err)) end
end

local function render_ms(passes)
    local total = 0
    for _, pass in ipairs(passes or {}) do total = total + (tonumber(pass.avg) or 0) end
    return total > 0 and string.format('%.3f', total / 1e6) or '-'
end

local function gpu_3d(prime_only)
    if metrics == nil then
        local loaded, module = pcall(load_module, 'system_metrics.lua')
        metrics = loaded and module or false
        if not loaded then msg.warn(tostring(module)) end
    end
    if not metrics then return end
    local ok, rows = pcall(metrics.gpu, pid, '3D', prime_only)
    if not ok then
        msg.warn('采集 3D 占用失败：' .. tostring(rows))
        metrics.close()
        metrics = false
        return
    end
    -- 选择本进程最忙的显卡，在同一张卡上比较播放器与整机。
    local busiest
    for _, row in pairs(rows or {}) do
        if not busiest or row.process > busiest.process then busiest = row end
    end
    return busiest
end

local last_focus, last_sample, sampling = nil, 0, nil
local function sample_rendering()
    if not o.playback_summary then return end
    local played = health_state.played
    local focused = mp.get_property('focused', '-')
    local elapsed = played - last_sample
    if sampling ~= focused then sampling = nil end
    if not sampling and last_focus and elapsed < 59 and (last_focus == focused or elapsed < 5) then return end
    local vo = mp.get_property('current-vo', '-')
    local gpu_output = vo == 'gpu-next' or vo == 'gpu'
    -- 只在起播、焦点切换和分钟摘要前取一对计数器，避免把后台时间混入前台读数。
    if not sampling then
        sampling = focused
        if gpu_output then gpu_3d(true) end
        return
    end
    last_focus, last_sample, sampling = focused, played, nil
    local gpu = gpu_output and gpu_3d()
    -- 只共享同卡、同区间的结果。呈现策略由播放性能模块独立决定。
    mp.set_property_native('user-data/render-load', gpu and {
        total = gpu.total, process = gpu.process, played = played,
    } or {})
    local passes = mp.get_property_native('vo-passes') or {}
    local target = mp.get_property_native('video-target-params') or {}
    local context = mp.get_property('current-gpu-context', '-')
    local flip = context == 'd3d11' and mp.get_property('d3d11-flip', '-') or '-'
    write_summary(string.format(
        'played=%ds focused=%s vo=%s hwdec=%s source=%sx%s@%s output=%sx%s@%s %s/%s '
        .. 'api=%s flip=%s peak=%s sync=%s render_ms=%s redraw_ms=%s '
        .. 'mpv_3d_pct=%s system_3d_pct=%s drop=%d decoder=%d',
        played, focused, vo, mp.get_property('hwdec-current', '-'),
        mp.get_property('width', '-'), mp.get_property('height', '-'), fixed(mp.get_property_number('container-fps'), '%.3f'),
        mp.get_property('osd-width', '-'), mp.get_property('osd-height', '-'), fixed(mp.get_property_number('display-fps'), '%.2f'),
        target.pixelformat or '-', target.gamma or '-', context, flip, mp.get_property('hdr-compute-peak', '-'), health_state.sync,
        render_ms(passes.fresh), render_ms(passes.redraw), fixed(gpu and gpu.process, '%.1f'), fixed(gpu and gpu.total, '%.1f'),
        health_state.totals.drop, health_state.totals.decoder))
end

local function speed(value)
    return value and string.format('%+.3f%%', (value - 1) * 100) or '-'
end

local function audio_tag()
    local decoder = mp.get_property('current-tracks/audio/decoder-desc')
        or mp.get_property('audio-codec-name')
        or '-'
    local ao = mp.get_property('current-ao') or '-'
    local samplerate = mp.get_property_number('audio-params/samplerate')
    local channels = mp.get_property_number('audio-params/channel-count')
    local format = samplerate and channels
        and string.format('%dch@%dHz', channels, samplerate)
        or '-'
    return string.format('%s -> %s (%s)', decoder, ao, format)
end

local function report_event(kind, event)
    local parts = {}
    for _, counter in ipairs(SyncHealth.COUNTERS) do
        local total = health_state.totals[counter.key] or 0
        local added = event and event.delta and event.delta[counter.key]
        parts[#parts + 1] = counter.key .. ' ' .. tostring(total)
            .. (added and string.format(' (+%d)', added) or '')
    end
    local jitter = mp.get_property_number('vsync-jitter')
    local extra = ''
    if event and event.av_jump then
        extra = string.format(' | A/V 跳变 %+.3f 秒', event.av_jump)
    end
    msg.info(string.format(
        '%s @ %s 秒：%s | A-V %s 秒 | 显示 %s Hz，实测 %s Hz，抖动 %s | 视频速度 %s，音频速度 %s | %s | 音频 %s%s',
        kind,
        fixed(mp.get_property_number('time-pos'), '%.1f'),
        table.concat(parts, ', '),
        fixed(mp.get_property_number('avsync'), '%+.3f'),
        fixed(mp.get_property_number('display-fps'), '%.3f'),
        fixed(mp.get_property_number('estimated-display-fps'), '%.3f'),
        fixed(jitter and jitter * 100, '%.1f%%'),
        speed(mp.get_property_number('video-speed-correction')),
        speed(mp.get_property_number('audio-speed-correction')),
        mp.get_property('video-sync', '?'),
        audio_tag(),
        extra
    ))
end

local function handle_events(events)
    for _, event in ipairs(events) do
        if event.type == 'health' then
            if event.severity ~= '' then
                msg.warn(string.format(
                    '同步健康异常 [%s]（%s），同步模式 %s',
                    event.severity,
                    event.reason,
                    health_state.sync
                ))
            else
                msg.info(string.format('同步健康恢复稳定，同步模式 %s', health_state.sync))
            end
        elseif event.type == 'held' then
            msg.info(string.format('上一分钟另有 %d 次同步计数变化未逐条记录', event.count))
        elseif event.type == 'minute' then
            report_event('同步分钟汇总', event)
        elseif event.type == 'change' then
            report_event('同步变化', event)
        end
    end
end

local function on_tick()
    local state, events = health:sample({
        ['frame-drop-count'] = mp.get_property_number('frame-drop-count'),
        ['vo-delayed-frame-count'] = mp.get_property_number('vo-delayed-frame-count'),
        ['mistimed-frame-count'] = mp.get_property_number('mistimed-frame-count'),
        ['decoder-frame-drop-count'] = mp.get_property_number('decoder-frame-drop-count'),
        avsync = mp.get_property_number('avsync'),
        video_sync = mp.get_property('video-sync', ''),
        jitter = mp.get_property_number('vsync-jitter'),
        display_fps = mp.get_property_number('display-fps'),
        estimated_display_fps = mp.get_property_number('estimated-display-fps'),
    })
    health_state = state
    mp.set_property_native('user-data/sync-health', state)
    handle_events(events)
    sample_rendering()
end

local function sync_timer()
    if health_active() then
        if not health_timer then health_timer = mp.add_periodic_timer(1, on_tick) end
    elseif health_timer then
        health_timer:kill()
        health_timer = nil
        sampling = nil
    end
end

local function open_diagnostics()
    local state = mp.get_property_native('user-data/color-target', {}) or {}
    local target = mp.get_property_native('video-target-params', {}) or {}
    local audio = mp.get_property_native('current-tracks/audio', {}) or {}
    local video = mp.get_property_native('current-tracks/video', {}) or {}
    local audio_state = mp.get_property_native('user-data/audio-devices', {}) or {}
    local rows = {}

    local function add(title, value)
        if value == nil or value == '' then return end
        rows[#rows + 1] = { title = title, hint = tostring(value), selectable = false }
    end

    add('视频解码器', video.decoder)
    local hw = mp.get_property('hwdec-current')
    if video.decoder then add('解码方式', hw and hw ~= 'no' and hw or '软件解码') end
    add('视频输出', mp.get_property('current-vo'))
    local gpu_api, gpu_context = mp.get_property('gpu-api'), mp.get_property('gpu-context')
    local backend = {}
    if gpu_api and gpu_api ~= '' then backend[#backend + 1] = gpu_api end
    if gpu_context and gpu_context ~= '' then backend[#backend + 1] = gpu_context end
    add('图形后端', table.concat(backend, ' / '))
    add('色彩管线', state.pipeline_name)
    add('实际映射', ({ sdr = 'CB1 · SDR', hdr10 = 'CB1 · HDR10' })[state.cb1_mapping])
    if state.custom and state.custom.dv == 'tv-led' then add('TV-led', state.tunnel) end
    add('交换链格式', target.pixelformat)
    add('RPU 来源', target['cb1-rpu-source'])
    -- 取最近一次新帧的合成与传输记录。用户允许硬解直采不代表这一帧实际使用了它。
    local composed, transfer
    local passes = mp.get_property_native('vo-passes') or {}
    for _, pass in ipairs(passes.fresh or {}) do
        local desc = pass.desc or ''
        if desc:find('enhancement layer', 1, true) then composed = true end
        if desc == 'map EL (hwdec) [D3D11VA direct]' then transfer = 'D3D11VA 直采'
        elseif desc == 'map EL (hwdec)' and hw == 'd3d11va' then transfer = 'D3D11VA 复制' end
    end
    if composed then
        add('FEL 增强层', transfer and '已合成 · ' .. transfer or '已合成')
    end
    if target['cb1-l8-present'] then
        add('L8 元数据', target['cb1-l8-applied'] and '已应用' or '未应用')
    end
    add('映射回退', target['cb1-fallback'])
    add('输出色域', target.primaries)
    add('传递函数', target.gamma)
    add('音频格式', audio['codec-profile'] or audio.codec)
    add('音频解码器', audio.decoder)
    if audio.codec then
        local passthrough = mp.get_property('user-data/audio-passthrough/output', '')
        local current_ao = mp.get_property('current-ao', '')
        local actual = passthrough ~= '' and passthrough or current_ao
        if actual ~= '' and audio_state.output_format and audio_state.output_format ~= '' then
            actual = actual .. ' · ' .. tostring(audio_state.output_format)
            local rate = tonumber(audio_state.output_samplerate)
            local channels = tonumber(audio_state.output_channels)
            if rate and rate > 0 then actual = actual .. ' · ' .. tostring(rate) .. ' Hz' end
            if channels and channels > 0 then actual = actual .. ' · ' .. tostring(channels) .. ' 声道' end
        end
        add('音频输出', actual)
    end
    add('输出设备', audio_state.device_label
        or mp.get_property('user-data/audio-passthrough/device'))
    add('显示刷新率', mp.get_property('display-fps'))
    add('片源帧率', mp.get_property('container-fps'))
    add('显示器', state.display)
    add('FFmpeg', mp.get_property('ffmpeg-version'))

    if o.show_health_rows then
        add('同步健康', STATUS_LABEL[health_state.status] or health_state.status)
        add('同步模式', health_state.sync)
        add('近 30 秒丢帧', tostring(health_state.drops_30s) .. ' 帧')
        add('近 10 秒突发丢帧', tostring(health_state.drops_10s) .. ' 帧')
        add('计时异常', tostring(health_state.timing_faults_30s) .. ' 帧')
        add('最大 A/V 偏差', string.format('%.3f 秒', health_state.max_avsync))
        add('V-Sync 抖动', string.format('%.1f%%', health_state.jitter * 100))
        add('连续播放计数', tostring(health_state.played) .. ' 秒')
        add('异常原因', health_state.reason)
    end

    mp.set_property_native('user-data/playback-diagnostics', rows)
    local payload = {
        type = MENU_TYPE,
        title = '影音诊断',
        fixed_columns = true,
        items = rows,
    }
    mp.commandv('script-message-to', 'uosc', 'open-menu', utils.format_json(payload))
end

local function reset_health()
    last_focus, last_sample, sampling = nil, 0, nil
    health:reset_playback('manual')
    sync_timer()
    publish_state(current_status())
end

mp.register_script_message('open', open_diagnostics)
mp.register_script_message('reset', reset_health)
mp.register_script_message('health-reset', reset_health)
mp.add_key_binding(nil, 'open', open_diagnostics)

mp.observe_property('idle-active', 'bool', function(_, value)
    local previous = is_idle
    is_idle = value == true
    if is_idle and not previous then
        health:reset_window('idle', false, true)
    end
    sync_timer()
    publish_state(current_status())
end)

mp.observe_property('pause', 'bool', function(_, value)
    local previous = is_paused
    is_paused = value == true
    if is_paused and not previous then
        health:reset_window('pause', true, true)
    elseif not is_paused and previous then
        health:reset_window('resume', true, true)
    end
    sync_timer()
    publish_state(current_status())
end)

mp.observe_property('paused-for-cache', 'bool', function(_, value)
    local previous = paused_for_cache
    paused_for_cache = value == true
    if paused_for_cache and not previous then
        health:reset_window('cache', true, true)
    elseif not paused_for_cache and previous then
        health:reset_window('resume', true, true)
    end
    sync_timer()
    publish_state(current_status())
end)

mp.observe_property('seeking', 'bool', function(_, value)
    local previous = is_seeking
    is_seeking = value == true
    if is_seeking and not previous then
        health:reset_window('seek', true, true)
    elseif not is_seeking and previous then
        health:reset_window('resume', true, true)
    end
    sync_timer()
    publish_state(current_status())
end)

mp.observe_property('vo-configured', 'bool', function(_, value)
    local previous = vo_configured
    vo_configured = value == true
    if vo_configured and not previous then
        health:reset_window('vo-reconfigured', true, true)
    end
    sync_timer()
    publish_state(current_status())
end)

mp.observe_property('current-tracks/video/image', 'native', function(_, value)
    if value ~= video_image then
        video_image = value
        health:reset_window('video-track', true, true)
    end
    sync_timer()
    publish_state(current_status())
end)

mp.observe_property('video-sync', 'string', function(_, value)
    value = value or ''
    if value ~= last_sync_mode then
        last_sync_mode = value
        health:set_sync_mode(value)
        health:reset_window('video-sync', true, true)
    end
    sync_timer()
    publish_state(current_status())
end)

mp.observe_property('display-fps', 'number', function(_, value)
    value = tonumber(value) or 0
    if value > 0 and last_display_fps > 0 and math.abs(value - last_display_fps) > 0.2 then
        health:reset_window('display-fps', true, true)
        publish_state(current_status())
    end
    if value > 0 then last_display_fps = value end
end)

mp.register_event('start-file', function()
    last_focus, last_sample, sampling = nil, 0, nil
    if health_timer then
        health_timer:kill()
        health_timer = nil
    end
    health:reset_playback('start-file')
    publish_state('idle')
end)

mp.register_event('file-loaded', function()
    health:reset_playback('file-loaded')
    last_display_fps = mp.get_property_number('display-fps') or last_display_fps
    last_sync_mode = mp.get_property('video-sync', '')
    health:set_sync_mode(last_sync_mode)
    sync_timer()
    publish_state(current_status())
end)

mp.register_event('playback-restart', function()
    health:reset_window('playback-restart', true, true)
    sync_timer()
    publish_state(current_status())
end)

mp.register_event('seek', function()
    health:reset_window('seek', true, true)
    sync_timer()
    publish_state(current_status())
end)

mp.register_event('end-file', function()
    mp.set_property_native('user-data/render-load', {})
    if metrics then metrics.close() end
    if health_timer then
        health_timer:kill()
        health_timer = nil
    end
    if health_state.played >= 10 then
        local parts = {}
        for _, counter in ipairs(SyncHealth.COUNTERS) do
            parts[#parts + 1] = counter.key .. ' ' .. tostring(health_state.totals[counter.key] or 0)
        end
        local summary = string.format(
            '本文件累计播放 %d 秒：%s',
            health_state.played,
            table.concat(parts, ', ')
        )
        msg.info(summary)
        write_summary(summary)
    end
    health:reset_window('end-file', false, true)
    publish_state('idle')
end)

mp.register_event('shutdown', function()
    if metrics then metrics.close() end
    if health_timer then
        health_timer:kill()
        health_timer = nil
    end
end)

publish_state('idle')
sync_timer()
