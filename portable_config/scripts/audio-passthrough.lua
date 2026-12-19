local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'
local has_store, safe_file = pcall(dofile, mp.find_config_file('script-modules/safe-file.lua')
    or mp.command_native({'expand-path','~~/script-modules/safe-file.lua'}))
local options = require 'mp.options'
local upmix_core = dofile(mp.find_config_file('script-modules/audio-upmix-core.lua')
    or mp.command_native({'expand-path','~~/script-modules/audio-upmix-core.lua'}))
local guard_ok, guard_module = pcall(dofile, mp.find_config_file('script-modules/audio-switch-guard.lua')
    or mp.command_native({'expand-path','~~/script-modules/audio-switch-guard.lua'}))
local audio_guard = guard_ok and guard_module.new(mp, msg) or {
    is_local_source = function() return true end,
    arm = function() end,
}

local o = {
    mode = 'off',
    automatic_speakers = false,
    show_osd = true,
    reload_current = true,
    passthrough_audio_buffer = 1.0,
}
options.read_options(o, 'audio_passthrough')

-- 关闭直通时恢复脚本启动前的配置，避免覆盖用户既有声道与独占设置。
local spatial_capable = mp.get_property_native('option-info/ad-orender-output') ~= nil
local asio_available = mp.get_property_native('option-info/asio-device') ~= nil
local startup_audio = {
    decoder = mp.get_property('ad', ''),
    render = mp.get_property('ad-orender-output', 'speakers'),
    spdif = mp.get_property('audio-spdif', ''),
    exclusive = mp.get_property('audio-exclusive', 'no'),
    channels = mp.get_property('audio-channels', 'auto-safe'),
    buffer = mp.get_property('audio-buffer', '0.2'),
}

local config_path = mp.command_native({
    'expand-path',
    '~~/script-opts/audio_passthrough.conf',
})
local process_path = mp.command_native({
    'expand-path',
    '~~/files/audio-processing.json',
})
local builtin_yaml = mp.command_native({
    'expand-path',
    '~~exe_dir/runtimes/omniphony/speakers.yaml',
})

local function read_text(path)
    if not path or path == '' then return nil end
    local file = io.open(path, 'rb')
    if not file then return nil end
    local text = file:read('*a')
    file:close()
    return text
end

local function current_stereo_upmix()
    if not has_store then return false end
    local parsed = utils.parse_json(safe_file.read(process_path) or '')
    local scheme = type(parsed) == 'table' and upmix_core.normalize_scheme(parsed.upmix) or 'off'
    if scheme == 'off' or upmix_core.kind(mp.get_property_native('current-tracks/audio')) ~= 'stereo' then
        return false
    end
    local own = mp.get_property('ad-orender-config', '')
    local text = own ~= '' and read_text(own) or nil
    if not text then text = read_text(builtin_yaml) end
    return true, upmix_core.channel_layout(upmix_core.layout_names(text))
end

local modes = {
    off = {
        label = '自动解码',
        detail = '由 mpv 解码为 PCM',
    },
    speakers = {label = '音箱空间渲染', spatial = true},
    binaural = {label = '耳机双耳渲染', spatial = true},
    home = {
        label = '开启直通',
        detail = 'Dolby / DTS',
        spdif = 'ac3,eac3,truehd,dts,dts-hd',
        exclusive = 'yes',
        channels = '7.1,5.1,stereo',
    },
    dolby = {
        label = '仅 Dolby',
        detail = '兼容',
        spdif = 'ac3,eac3,truehd',
        exclusive = 'yes',
        channels = '7.1,5.1,stereo',
    },
    dts = {
        label = '仅 DTS',
        detail = '兼容',
        spdif = 'dts,dts-hd',
        exclusive = 'yes',
        channels = '7.1,5.1,stereo',
    },
}

local function normalize_mode(mode)
    mode = tostring(mode or ''):lower()
    if modes[mode] and modes[mode].spatial and not spatial_capable then return 'off' end
    return modes[mode] and mode or 'off'
end

local function mode_data(mode)
    return modes[normalize_mode(mode)] or modes.off
end

local function selected_asio()
    return asio_available and tostring(mp.get_property('audio-device', 'auto')):match('^asio/') ~= nil
end

-- ASIO 独占驱动无法同时走 WASAPI 源码直通；保留用户偏好，实际按 PCM 输出。
local function effective_mode(mode)
    mode = normalize_mode(mode)
    if selected_asio() and mode_data(mode).spdif then return 'off' end
    return mode
end

local function media_loaded()
    return not mp.get_property_bool('idle-active', true)
        and mp.get_property('path', '') ~= ''
end

local function output_device_label()
    local device = mp.get_property('audio-device', 'auto')
    if device == 'auto' or device == '' then
        return 'Windows 默认'
    end
    local list = mp.get_property_native('audio-device-list') or {}
    for _, item in ipairs(list) do
        if item.name == device then
            return item.description or device
        end
    end
    return device
end

local function current_audio_label()
    local track = mp.get_property_native('current-tracks/audio')
    if not track then return '未加载音轨' end
    local codec = track.codec or mp.get_property('audio-codec-name', '')
    local channels = track['audio-channels'] or track['demux-channel-count']
    local parts = {}
    if codec and codec ~= '' then parts[#parts + 1] = tostring(codec) end
    if channels then parts[#parts + 1] = tostring(channels) .. 'ch' end
    return #parts > 0 and table.concat(parts, ' · ') or '当前音轨'
end

local function current_passthrough_codec()
    local track = mp.get_property_native('current-tracks/audio')
    local codec = track and track.codec or mp.get_property('audio-codec-name', '')
    codec = tostring(codec or ''):lower()

    if codec:find('truehd', 1, true) or codec:find('mlp', 1, true) then return 'truehd' end
    if codec:find('eac3', 1, true) or codec:find('e-ac-3', 1, true) then return 'eac3' end
    if codec:find('ac3', 1, true) or codec:find('ac-3', 1, true) then return 'ac3' end
    if codec:find('dts', 1, true) or codec:find('dca', 1, true) then return 'dts' end
    return nil
end

local function mode_accepts_current_codec(mode)
    local codec = current_passthrough_codec()
    if not codec then return false, nil end

    local enabled = ',' .. mode_data(mode).spdif .. ','
    return enabled:find(',' .. codec .. ',', 1, true) ~= nil, codec
end

local function is_passthrough_format(format)
    return tostring(format or ''):lower():find('spdif-', 1, true) == 1
end

local function set_property_if_changed(name, value)
    local current = mp.get_property(name, '')
    if name == 'audio-buffer' then
        if tonumber(current) == tonumber(value) then return end
    elseif tostring(current) == tostring(value) then
        return
    end
    mp.set_property(name, tostring(value))
end

local function publish_state(mode)
    local requested = normalize_mode(mode)
    local active_mode = effective_mode(requested)
    local requested_preset = mode_data(requested)
    local preset = mode_data(active_mode)
    local asio_blocked = requested ~= active_mode
    mp.set_property('user-data/audio-passthrough/mode', requested)
    mp.set_property('user-data/audio-passthrough/label', requested_preset.label)
    mp.set_property('user-data/audio-passthrough/detail', asio_blocked
        and 'ASIO 独占驱动启用时暂停源码直通' or (preset.detail or ''))
    mp.set_property('user-data/audio-passthrough/enabled', preset.spdif and 'yes' or 'no')
    mp.set_property('user-data/audio-passthrough/device', output_device_label())
    mp.set_property('user-data/audio-passthrough/audio', current_audio_label())
    local ao=mp.get_property('current-ao','')
    local fmt=mp.get_property('audio-out-params/format','')
    local output='等待音频输出'
    if ao~='' and fmt~='' then
        local active = mp.get_property('current-tracks/audio/decoder') == 'orender'
        local route = is_passthrough_format(fmt) and '源码直通' or active and preset.spatial and preset.label or 'PCM'
        output = ao:upper()..' · '..route..' · '..mp.get_property('audio-out-params/channels', fmt)
    end
    mp.set_property('user-data/audio-passthrough/output',output)
end

local function persist_mode(mode, automatic)
    if not has_store then msg.error(tostring(safe_file));return false end
    local ok, err = safe_file.update_options(config_path, {mode=mode, automatic_speakers=automatic == true})
    if not ok then msg.error('无法保存音频模式：' .. tostring(err)) end
    return ok
end

local reapply_timer = nil
local passthrough_check_timer = nil
local passthrough_check_empty_count = 0
local passthrough_check_not_before = 0
local run_passthrough_check
local fallback_to_pcm

local function clear_passthrough_check()
    if passthrough_check_timer then
        passthrough_check_timer:kill()
        passthrough_check_timer = nil
    end
    passthrough_check_empty_count = 0
end

local function mark_passthrough_settling(delay)
    passthrough_check_not_before = math.max(
        passthrough_check_not_before,
        mp.get_time() + (delay or 0.8)
    )
end

local function schedule_passthrough_check(delay)
    if not mode_data(effective_mode(o.mode)).spdif then return end
    if passthrough_check_timer then passthrough_check_timer:kill() end

    local wait = math.max(delay or 0.2, passthrough_check_not_before - mp.get_time())
    passthrough_check_timer = mp.add_timeout(wait, function()
        passthrough_check_timer = nil
        run_passthrough_check()
    end)
end

run_passthrough_check = function()
    local mode = effective_mode(o.mode)
    if not mode_data(mode).spdif or not media_loaded() then return end

    local eligible, codec = mode_accepts_current_codec(mode)
    if not eligible then return end

    local output_format = mp.get_property('audio-out-params/format', '')
    if output_format == '' then
        passthrough_check_empty_count = passthrough_check_empty_count + 1
        if passthrough_check_empty_count <= 4 then
            schedule_passthrough_check(0.25)
            return
        end
        -- 输出格式持续不可用（如 WASAPI 独占失败且无输出参数）：判定直通失败
        passthrough_check_empty_count = 0
        fallback_to_pcm(codec, 'unavailable')
        return
    end

    passthrough_check_empty_count = 0
    if is_passthrough_format(output_format) then
        msg.verbose('audio passthrough active: ' .. output_format)
        return
    end

    fallback_to_pcm(codec, output_format)
end

-- 解码器只在打开音轨时选，换模式后重开当前音轨。
-- 同步重建与网络换轨保护共用同一 aid 事务，避免读头倒退或误跳下一集。
local reload_timer, reselecting = nil, false
local audio_switch_sync_timer, pending_audio_switch = nil, nil
local audio_switch_sync_ready, last_aid = false, nil

local function valid_aid(value)
    return value ~= nil and value ~= false and tostring(value) ~= ''
        and tostring(value) ~= 'no'
end

local function command_quiet(...)
    local ok, err = pcall(mp.commandv, ...)
    if not ok then msg.verbose('音频链重建步骤跳过：' .. tostring(err)) end
end

local function clear_audio_switch_sync()
    if audio_switch_sync_timer then
        audio_switch_sync_timer:kill()
        audio_switch_sync_timer = nil
    end
    pending_audio_switch = nil
end

local function arm_audio_switch_sync(aid)
    clear_audio_switch_sync()
    audio_guard.arm(aid)
    if not audio_guard.is_local_source() then return end
    pending_audio_switch = { aid = tostring(aid), started = mp.get_time() }
    audio_switch_sync_timer = mp.add_timeout(0.01, function()
        audio_switch_sync_timer = nil
        local pending = pending_audio_switch
        pending_audio_switch = nil
        if not pending or not media_loaded() or not audio_guard.is_local_source() then return end
        local current = mp.get_property_native('aid')
        if not valid_aid(current) or tostring(current) ~= pending.aid then return end
        if not mp.get_property_bool('seekable', false)
            or mp.get_property_bool('seeking', false) then return end
        -- 精确零点重定位让解码器重新对齐到当前位置，避免已选音轨仍停在缓存旧读头。
        msg.verbose('换轨后重新对齐当前播放位置')
        command_quiet('seek', '0', 'relative+exact')
    end)
end

local function reload_audio_chain()
    if not o.reload_current or not media_loaded() or reload_timer then return end
    reload_timer = mp.add_timeout(0.05, function()
        reload_timer = nil
        local track = mp.get_property_native('current-tracks/audio')
        local aid = track and track.id
        if not valid_aid(aid) or mp.get_property('aid', '') ~= tostring(aid) then return end
        if not audio_guard.is_local_source() then audio_guard.arm(aid) end
        reselecting = true
        command_quiet('set', 'aid', 'no')
        command_quiet('set', 'aid', tostring(aid))
        reselecting = false
        if audio_guard.is_local_source() and mp.get_property_bool('seekable', false)
            and not mp.get_property_bool('seeking', false) then
            command_quiet('seek', '0', 'relative+exact')
        end
    end)
end

local function apply_mode(mode, show_osd, reload_now)
    local requested = normalize_mode(mode)
    local asio_blocked = effective_mode(requested) ~= requested
    mode = effective_mode(requested)
    local preset = mode_data(mode)

    if not preset.spdif then
        clear_passthrough_check()
        passthrough_check_not_before = 0
    elseif reload_now then
        mark_passthrough_settling(0.8)
    end

    if spatial_capable then
        -- 立体声启用 tv/film/music 时由 FFmpeg surround 扩声道，不能再交给 Omniphony。
        local stereo_upmix, stereo_layout = current_stereo_upmix()
        local use_stereo_upmix = mode == 'speakers' and stereo_upmix
        local render = preset.spatial and not use_stereo_upmix
        set_property_if_changed('ad-orender-output', preset.spatial and mode or startup_audio.render)
        set_property_if_changed('ad', render and 'orender' or startup_audio.decoder)
        if use_stereo_upmix and stereo_layout then
            set_property_if_changed('audio-channels', stereo_layout)
        end
    end
    if preset.spatial then
        set_property_if_changed('audio-spdif', '')
        set_property_if_changed('audio-exclusive', startup_audio.exclusive)
        local stereo_upmix = current_stereo_upmix()
        if not (mode == 'speakers' and stereo_upmix) then
            set_property_if_changed('audio-channels', mode == 'binaural' and 'stereo' or 'auto')
        end
        set_property_if_changed('audio-buffer', startup_audio.buffer)
    elseif mode == 'off' then
        set_property_if_changed('audio-spdif', startup_audio.spdif)
        set_property_if_changed('audio-exclusive', startup_audio.exclusive)
        set_property_if_changed('audio-channels', startup_audio.channels)
        set_property_if_changed('audio-buffer', startup_audio.buffer)
    else
        set_property_if_changed('audio-spdif', preset.spdif)
        -- WASAPI/IEC61937 会自行申请所需模式，不把独占和声道强加给 AAC/PCM。
        set_property_if_changed('audio-exclusive', startup_audio.exclusive)
        set_property_if_changed('audio-channels', startup_audio.channels)
        local eligible = media_loaded() and mode_accepts_current_codec(mode)
        set_property_if_changed('audio-buffer', eligible and o.passthrough_audio_buffer or startup_audio.buffer)
    end
    publish_state(requested)

    if reload_now then
        reload_audio_chain()
    end

    if preset.spdif then
        schedule_passthrough_check(reload_now and 0.8 or 0.25)
    end

    if show_osd and o.show_osd then
        if asio_blocked then
            mp.osd_message('ASIO 独占驱动已启用：暂停源码直通，保留偏好', 3)
        elseif preset.spatial then
            mp.osd_message('音频模式：' .. preset.label, 2)
        elseif mode == 'off' then
            mp.osd_message('音频输出：自动解码为 PCM', 2.4)
        else
            mp.osd_message('音频直通已开启 · ' .. preset.label, 2.4)
        end
    end
end

fallback_to_pcm = function(codec, output_format)
    if not mode_data(effective_mode(o.mode)).spdif then return end

    clear_passthrough_check()
    if reapply_timer then
        reapply_timer:kill()
        reapply_timer = nil
    end

    o.mode = 'off'
    persist_mode('off')
    apply_mode('off', false, true)

    msg.warn(string.format(
        'passthrough failed for %s: audio output is %s; switched to PCM',
        tostring(codec or 'unknown'),
        tostring(output_format or 'unavailable')
    ))
    if o.show_osd then
        mp.osd_message('音频直通失败，已切换至 PCM', 3.5)
    end
end

local function schedule_reapply(delay, reload_now)
    if reapply_timer then
        reapply_timer:kill()
        reapply_timer = nil
    end
    reapply_timer = mp.add_timeout(delay or 0.05, function()
        reapply_timer = nil
        apply_mode(normalize_mode(o.mode), false, reload_now)
    end)
end

-- 两个处理器可以同时借用音箱模式。仅在最后一个退出时恢复自动解码。
local speaker_requests = {}
local function select_mode(mode)
    mode = normalize_mode(mode)
    if not persist_mode(mode, false) then return end
    o.mode, o.automatic_speakers = mode, false
    apply_mode(mode, true, true)
end

mp.register_script_message('set', select_mode)
mp.register_script_message('toggle', function()
    select_mode(o.mode == 'off' and 'home' or 'off')
end)

mp.register_script_message('speaker-request', function(source, value)
    if source ~= 'upmix' and source ~= 'spatial' then return end
    if not spatial_capable then return end
    local enabled = value == 'yes'
    speaker_requests[source] = enabled or nil
    local mode = o.mode
    if enabled and mode == 'off' then
        mode = 'speakers'
    elseif not next(speaker_requests) and o.automatic_speakers then
        mode = 'off'
    end
    if mode ~= o.mode then
        local automatic = mode == 'speakers'
        if not persist_mode(mode, automatic) then return end
        o.mode, o.automatic_speakers = mode, automatic
        apply_mode(mode, false, true)
    elseif mode == 'speakers' then
        apply_mode(mode, false, true)
    end
end)

mp.register_script_message('reapply', function()
    apply_mode(normalize_mode(o.mode), false, true)
end)

local last_audio_device = mp.get_property('audio-device', 'auto')
mp.observe_property('audio-device', 'native', function(_, value)
    local now = tostring(value or 'auto')
    if now ~= last_audio_device then
        last_audio_device = now
        schedule_reapply(0.05, false)
    end
    publish_state(normalize_mode(o.mode))
end)

-- 换轨后按新音轨的声道类型重算布局，避免立体声扩展的输出布局带到下一轨。
local previous_kind
mp.observe_property('current-tracks/audio', 'native', function(_, track)
    if type(track) == 'table' then
        local kind = upmix_core.kind(track)
        if kind ~= previous_kind and o.mode == 'speakers' then
            schedule_reapply(0, false)
        end
        previous_kind = kind
    end
    publish_state(normalize_mode(o.mode))
    if mode_data(effective_mode(o.mode)).spdif then
        mark_passthrough_settling(0.8)
        schedule_passthrough_check(0.8)
    end
end)

mp.observe_property('audio-out-params/format', 'string', function(_, format)
    publish_state(normalize_mode(o.mode))
    if mode_data(effective_mode(o.mode)).spdif and format and format ~= '' then
        schedule_passthrough_check(0.25)
    end
end)

mp.observe_property('current-ao','string',function() publish_state(normalize_mode(o.mode)) end)

mp.observe_property('aid', 'native', function(_, value)
    local previous = last_aid
    last_aid = value
    if reselecting or not audio_switch_sync_ready then return end
    if valid_aid(previous) and valid_aid(value) and tostring(previous) ~= tostring(value) then
        arm_audio_switch_sync(value)
    else
        clear_audio_switch_sync()
    end
end)

mp.register_event('start-file', function()
    audio_switch_sync_ready, last_aid = false, nil
    clear_audio_switch_sync()
    if reload_timer then reload_timer:kill() reload_timer = nil end
    if mode_data(effective_mode(o.mode)).spdif then
        mark_passthrough_settling(1.0)
    end
    schedule_reapply(0.05, false)
end)

mp.register_event('file-loaded', function()
    last_aid = mp.get_property_native('aid')
    if mode_data(effective_mode(o.mode)).spdif then
        mark_passthrough_settling(0.6)
    end
    schedule_reapply(0.15, false)
end)

mp.register_event('playback-restart', function()
    audio_switch_sync_ready = true
    schedule_passthrough_check(0.2)
end)

mp.register_event('end-file', function()
    audio_switch_sync_ready = false
    if reload_timer then reload_timer:kill() reload_timer = nil end
    clear_audio_switch_sync()
end)

-- 在首条音轨打开之前应用解码偏好。
o.mode = normalize_mode(o.mode)
if o.automatic_speakers and o.mode == 'speakers' and has_store then
    local processing = utils.parse_json(safe_file.read(process_path) or '') or {}
    local spatial_path = mp.command_native({'expand-path', '~~/files/spatial-state.json'})
    local spatial = utils.parse_json(safe_file.read(spatial_path) or '') or {}
    if upmix_core.normalize_scheme(processing.upmix) ~= 'off' then speaker_requests.upmix = true end
    if spatial.generator == 'pad' or spatial.generator == 'dirac' then speaker_requests.spatial = true end
    if not next(speaker_requests) then o.mode, o.automatic_speakers = 'off', false end
else
    o.automatic_speakers = false
end
apply_mode(o.mode, false, false)
