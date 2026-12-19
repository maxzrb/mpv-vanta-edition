-- 音频设备切换、重连、设备丢失恢复与输出参数细化。
-- 入口：script-message-to audio_devices menu
-- 设备切换只修改 audio-device；ao、asio-device、audio-spdif、audio-exclusive、
-- audio-channels、audio-buffer 等直通相关属性由 audio-passthrough.lua 管理。

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'

local core = dofile(mp.command_native({
    'expand-path',
    '~~/script-modules/audio-devices-core.lua',
}))

local MENU_TYPE = core.MENU_TYPE
local SCRIPT_NAME = mp.get_script_name()

local function prop(name, default)
    return mp.get_property(name, default)
end

local function prop_native(name, default)
    return mp.get_property_native(name, default)
end

local function set_native(name, value)
    local ok, result = pcall(mp.set_property_native, name, value)
    if not ok then return false, tostring(result) end
    if result == false then return false, 'mpv 拒绝设置 ' .. name end
    return true
end

local function set_text(name, value)
    local ok, result = pcall(mp.set_property, name, tostring(value))
    if not ok then return false, tostring(result) end
    if result == false then return false, 'mpv 拒绝设置 ' .. name end
    return true
end

local function option_exists(name)
    return prop_native('option-info/' .. name) ~= nil
end

local function media_loaded()
    return not mp.get_property_bool('idle-active', true)
        and prop('path', '') ~= ''
end

local function playback_alive()
    return media_loaded()
        and not mp.get_property_bool('eof-reached', false)
end

local function osd(text, seconds)
    if text and text ~= '' then mp.osd_message(text, seconds or 2.4) end
end

local devices = {}
local devices_initialized = false
local desired_device = prop('audio-device', 'auto')
local last_good_device = nil
local lost_device = nil
local lost_since = nil
local recovering = false
local auto_recover = true
local auto_retry_attempts = 0
local last_reconnect_at = 0
local last_recovered_at = 0
local reconnect_cooldown_until = 0
local last_error = ''
local temp_fallback = false
local fallback_original = prop_native('audio-fallback-to-null', false) == true

local reconnect_timer = nil
local verify_timer = nil
local retry_timer = nil
local menu_timer = nil
local setting_timer = nil
local loss_reopen_timer = nil
local select_check_timer = nil
local pending_select = nil

local current_page = 'main'
local current_setting_id = nil
local last_menu_json = nil
local custom_channel_map = nil
local startup_values = {}
local runtime_changed = {}

local refresh_devices
local publish_state
local push_menu
local reconnect
local finish_recovery
local begin_loss
local clear_loss
local restore_temp_fallback
local schedule_auto_retry
local schedule_verify
local select_device
local apply_setting_value
local apply_channel_map

local function kill_timer(timer)
    if timer then timer:kill() end
    return nil
end

local function refresh_devices_value(raw)
    devices = core.normalize_device_list(raw)
    if #devices > 0 then devices_initialized = true end
end

refresh_devices = function()
    refresh_devices_value(prop_native('audio-device-list', {}))
end

refresh_devices()

local function current_device_entry()
    return core.find_device(devices, desired_device)
end

local function current_device_label()
    local entry = current_device_entry()
    if entry then return entry.label end
    if desired_device == 'auto' or desired_device == '' then
        return core.device_label('auto')
    end
    if lost_device == desired_device then
        return core.device_label(desired_device) .. '（已丢失）'
    end
    return core.device_label(desired_device)
end

local function passthrough_state()
    local mode = prop_native('user-data/audio-passthrough/mode')
    local enabled_value = prop_native('user-data/audio-passthrough/enabled', '')
    local function text(name, default)
        local value = prop_native(name, default)
        if type(value) == 'string' then return value end
        if value == nil then return default end
        return tostring(value)
    end
    local spdif = prop('audio-spdif', '')
    local loaded = mode ~= nil or enabled_value ~= ''
    return {
        loaded = loaded,
        mode = text('user-data/audio-passthrough/mode', ''),
        enabled = enabled_value == 'yes' or enabled_value == true or spdif ~= '',
        label = text('user-data/audio-passthrough/label', ''),
        detail = text('user-data/audio-passthrough/detail', ''),
        device = text('user-data/audio-passthrough/device', ''),
        output = text('user-data/audio-passthrough/output', ''),
        spdif = spdif,
    }
end

local function asio_selected()
    local ao = prop('current-ao', '')
    return core.is_asio(desired_device) or ao == 'asio' or core.is_asio(ao)
end

local function wasapi_selected()
    return core.is_wasapi(desired_device) or prop('current-ao', '') == 'wasapi'
end

local function channel_map_supported()
    return option_exists('audio-device-channel-map')
        and option_exists('audio-device-channel-map-device')
end

local function current_channel_map_info()
    local auto = {
        id = 'auto',
        label = '自动识别',
        hint = '由 mpv 按设备和音轨协商',
        map = '',
        slots = 0,
    }
    if not channel_map_supported() then return auto end
    local map = prop('audio-device-channel-map', 'auto')
    if map == '' or map == 'auto' then return auto end
    local map_device = prop('audio-device-channel-map-device', '')
    if map_device ~= '' and map_device ~= desired_device then
        return auto
    end
    local info = core.inspect_channel_map(map)
    if not info.valid then
        return {
            id = 'invalid',
            label = '无效映射',
            hint = info.error,
            map = map,
            slots = 0,
            named_slots = 0,
            padding_slots = 0,
            invalid = true,
        }
    end
    local preset = core.channel_map_profile_for(info.map)
    if preset then
        return {
            id = preset.id,
            label = preset.label,
            hint = preset.hint,
            map = preset.map,
            slots = preset.slots,
            named_slots = preset.named_slots,
            padding_slots = preset.padding_slots,
            custom = false,
        }
    end
    local profile = core.custom_channel_map_profile(info.map)
    if profile then return profile end
    return {
        id = 'invalid',
        label = '无效映射',
        hint = info.error,
        map = map,
        slots = 0,
    }
end

local function build_context()
    local pt = passthrough_state()
    return {
        passthrough_loaded = pt.loaded,
        passthrough_enabled = pt.enabled,
        temp_fallback = temp_fallback,
        asio_selected = asio_selected(),
        wasapi_selected = wasapi_selected(),
    }
end

for _, spec in ipairs(core.SETTINGS) do
    if option_exists(spec.prop) then
        startup_values[spec.prop] = prop_native(spec.prop)
    end
end

local function supported_settings(only_asio)
    local out = {}
    for _, spec in ipairs(core.SETTINGS) do
        if option_exists(spec.prop) then
            if only_asio then
                if spec.requires == 'asio' then out[#out + 1] = spec end
            elseif spec.requires ~= 'asio' then
                out[#out + 1] = spec
            end
        end
    end
    return out
end

local function settings_state()
    local ctx = build_context()
    local out = {}
    for _, spec in ipairs(core.SETTINGS) do
        if option_exists(spec.prop) then
            local value = prop_native(spec.prop)
            out[spec.id] = {
                prop = spec.prop,
                label = spec.label,
                value = value,
                text = core.choice_label(spec, value),
                blocked = core.setting_block_reason(spec, ctx) or '',
            }
        end
    end
    return out
end

publish_state = function()
    local aop = prop_native('audio-out-params', {}) or {}
    local ap = prop_native('audio-params', {}) or {}
    local pt = passthrough_state()
    local map_state = current_channel_map_info()
    local state = {
        version = 1,
        script = SCRIPT_NAME,
        device = desired_device,
        device_label = current_device_label(),
        driver = core.driver_of(desired_device),
        current_ao = prop('current-ao', ''),
        ao_chain = prop('options/ao', ''),
        output_format = tostring(aop.format or ''),
        output_samplerate = tonumber(aop.samplerate) or 0,
        output_channels = aop['channel-count'] or aop.channels or 0,
        output_params = aop,
        audio_params = ap,
        passthrough = pt,
        lost = lost_device ~= nil,
        lost_device = lost_device or '',
        lost_seconds = lost_since and math.max(0, mp.get_time() - lost_since) or 0,
        recovering = recovering,
        temp_fallback = temp_fallback,
        auto_recover = auto_recover,
        reconnect_attempts = auto_retry_attempts,
        last_reconnect_at = last_reconnect_at,
        last_recovered_at = last_recovered_at,
        last_error = last_error,
        asio_selected = asio_selected(),
        wasapi_selected = wasapi_selected(),
        channel_map_supported = channel_map_supported(),
        channel_map_profile = map_state.id,
        channel_map_label = map_state.label,
        channel_map_value = map_state.map or '',
        channel_map_device = prop('audio-device-channel-map-device', ''),
        channel_map_active = map_state.id ~= 'auto' and map_state.id ~= 'invalid',
        channel_map_slots = map_state.slots or 0,
        devices = devices,
        settings = settings_state(),
    }
    mp.set_property_native('user-data/audio-devices', state)
    if prop_native('user-data/uosc/menu/type') == MENU_TYPE then
        if menu_timer then menu_timer:kill() end
        menu_timer = mp.add_timeout(0.05, function()
            menu_timer = nil
            if prop_native('user-data/uosc/menu/type') == MENU_TYPE then
                push_menu(current_page, true)
            end
        end)
    end
end

local function enable_temp_fallback()
    if temp_fallback then return true end
    if fallback_original then return false end
    temp_fallback = true
    local ok = set_native('audio-fallback-to-null', true)
    if not ok then
        temp_fallback = false
        return false
    end
    msg.info('audio-devices: 临时启用 audio-fallback-to-null 以保持播放')
    return true
end

restore_temp_fallback = function()
    if not temp_fallback then return end
    set_native('audio-fallback-to-null', fallback_original)
    temp_fallback = false
    msg.info('audio-devices: 已还原 audio-fallback-to-null')
end

local function valid_aid(value)
    return value ~= nil and value ~= false
        and tostring(value) ~= '' and tostring(value) ~= 'no'
end

local function reopen_audio_track(reason)
    if not media_loaded() then
        return false
    end
    local track = prop_native('current-tracks/audio')
    local aid = track and track.id or prop_native('aid')
    if not valid_aid(aid) then
        for _, item in ipairs(prop_native('track-list', {}) or {}) do
            if item.type == 'audio' and item.selected and valid_aid(item.id) then
                aid = item.id
                break
            end
        end
    end
    if not valid_aid(aid) then
        for _, item in ipairs(prop_native('track-list', {}) or {}) do
            if item.type == 'audio' and valid_aid(item.id) then
                aid = item.id
                break
            end
        end
    end
    if not valid_aid(aid) then return false end
    local selection = prop('options/aid', 'auto')
    set_text('aid', 'no')
    local ok = set_text('aid', tostring(aid))
    if not ok then set_text('aid', selection) end
    msg.verbose('audio-devices: 重新打开当前音轨（' .. tostring(reason or '') .. '）')
    return ok
end

local function replay_current_entry(reason)
    local playlist = prop_native('playlist', {})
    if type(playlist) ~= 'table' or #playlist == 0 then return false end
    local pos = prop_native('playlist-current-pos', -1)
    if type(pos) ~= 'number' or pos < 0 then
        pos = prop_native('playlist-playing-pos', -1)
    end
    if type(pos) ~= 'number' or pos < 0 then pos = 0 end
    local ok = mp.commandv('playlist-play-index', tostring(math.floor(pos))) ~= false
    msg.info('audio-devices: 重新打开当前播放项（' .. tostring(reason or '') .. '）')
    return ok
end

local function clear_pending_select()
    pending_select = nil
    select_check_timer = kill_timer(select_check_timer)
end

local function cancel_retry_timers()
    retry_timer = kill_timer(retry_timer)
    verify_timer = kill_timer(verify_timer)
    loss_reopen_timer = kill_timer(loss_reopen_timer)
end

clear_loss = function(restore_fallback)
    lost_device = nil
    lost_since = nil
    recovering = false
    auto_retry_attempts = 0
    cancel_retry_timers()
    clear_pending_select()
    if restore_fallback then restore_temp_fallback() end
end

finish_recovery = function()
    if not lost_device then return end
    local restored = lost_device
    restore_temp_fallback()
    lost_device = nil
    lost_since = nil
    recovering = false
    auto_retry_attempts = 0
    last_recovered_at = mp.get_time()
    last_error = ''
    msg.info('audio-devices: 设备已恢复 ' .. tostring(restored))
    osd('音频设备已恢复：' .. core.device_label(restored), 2.8)
    local pt = passthrough_state()
    if not media_loaded() then
        if replay_current_entry('device-restored') then
            recovering = true
            schedule_verify(1.5)
        end
    elseif pt.enabled then
        if prop('current-ao', '') == '' then
            reconnect('device-restored', true)
        end
    else
        reconnect('device-restored', true)
    end
    publish_state()
end

schedule_verify = function(delay)
    verify_timer = kill_timer(verify_timer)
    verify_timer = mp.add_timeout(delay or 1.2, function()
        verify_timer = nil
        local ao = prop('current-ao', '')
        if ao ~= '' then
            recovering = false
            last_error = ''
            auto_retry_attempts = 0
            if lost_device and core.find_device(devices, lost_device) then
                finish_recovery()
            end
        else
            recovering = false
            if playback_alive() then
                last_error = '音频输出尚未恢复'
                if auto_recover then schedule_auto_retry() end
            end
        end
        publish_state()
    end)
end

schedule_auto_retry = function()
    if retry_timer or pending_select or not auto_recover or not playback_alive() then return end
    if auto_retry_attempts >= core.RECOVERY_MAX_ATTEMPTS then return end
    retry_timer = mp.add_timeout(core.RECOVERY_RETRY_DELAY, function()
        retry_timer = nil
        if not playback_alive() or prop('current-ao', '') ~= '' then return end
        if lost_device and not core.find_device(devices, lost_device) then
            -- 设备仍不在列表中，有限重开音轨，之后等待热插拔事件。
            if auto_retry_attempts >= 3 then return end
        end
        auto_retry_attempts = auto_retry_attempts + 1
        reconnect('auto-retry', true)
    end)
end

begin_loss = function(device)
    if not core.is_explicit_device(device) then return end
    if lost_device == device then
        publish_state()
        return
    end
    if lost_device then clear_loss(true) end
    lost_device = device
    lost_since = mp.get_time()
    auto_retry_attempts = 0
    last_error = ''
    recovering = false

    local pt = passthrough_state()
    if not pt.enabled then
        enable_temp_fallback()
    end
    if playback_alive() and not pt.enabled then
        local ao = prop('current-ao', '')
        if ao ~= '' then
            mp.commandv('ao-reload')
            last_reconnect_at = mp.get_time()
            recovering = true
            schedule_verify(1.2)
        else
            loss_reopen_timer = kill_timer(loss_reopen_timer)
            loss_reopen_timer = mp.add_timeout(0.25, function()
                loss_reopen_timer = nil
                if playback_alive() and prop('current-ao', '') == '' then
                    reopen_audio_track('device-lost')
                    schedule_verify(1.2)
                end
            end)
        end
    elseif media_loaded() and pt.enabled then
        last_error = '源码直通设备丢失，等待设备恢复'
    end

    msg.warn('audio-devices: 设备缺失，等待恢复：' .. tostring(device))
    if media_loaded() then
        osd('音频设备已丢失，等待恢复：' .. core.device_label(device), 3.2)
    end
    publish_state()
end

reconnect = function(reason, force)
    local now = mp.get_time()
    if not force and now < reconnect_cooldown_until then return false end
    reconnect_cooldown_until = now + core.RECONNECT_COOLDOWN
    local ao = prop('current-ao', '')
    if ao == '' and not media_loaded() then
        last_error = '当前没有音频输出'
        publish_state()
        if not force then osd(last_error, 2) end
        return false
    end

    local ok = true
    if ao ~= '' then
        ok = mp.commandv('ao-reload') ~= false
    else
        ok = reopen_audio_track(reason or 'reconnect')
    end
    last_reconnect_at = now
    recovering = true
    if ok then
        last_error = ''
    else
        last_error = '重连音频设备失败'
    end
    schedule_verify(1.2)
    publish_state()
    if force or reason == 'user' or reason == 'menu' then
        if reason == 'device-restored' then
            osd('音频设备已恢复，正在重连…', 2.4)
        else
            osd('正在重连当前音频设备…', 2.0)
        end
    end
    return ok
end

select_device = function(name, show_osd, opts)
    opts = opts or {}
    if type(name) ~= 'string' or name == '' then return false end
    if name ~= 'auto' and devices_initialized and not core.find_device(devices, name) then
        last_error = '设备当前不可用：' .. name
        osd(last_error, 3)
        publish_state()
        return false
    end
    local was_lost = lost_device ~= nil
    local previous_good = last_good_device
    local playlist = prop_native('playlist', {})
    local unloaded_entry = type(playlist) == 'table' and #playlist > 0
        and not media_loaded() and prop('current-ao', '') == ''
    if lost_device and name ~= lost_device then clear_loss(true) end
    desired_device = name
    local old = prop('audio-device', 'auto')
    local ok, err = true, nil
    if old ~= name then ok, err = set_text('audio-device', name) end
    if not ok then
        last_error = '切换音频设备失败：' .. tostring(err or name)
        osd(last_error, 3)
        publish_state()
        return false
    end
    last_error = ''
    clear_pending_select()
    if auto_recover and name ~= previous_good then
        pending_select = {
            device = name,
            previous = previous_good,
            started = mp.get_time(),
        }
        select_check_timer = mp.add_timeout(1.6, function()
            select_check_timer = nil
            local pending = pending_select
            pending_select = nil
            if not pending or desired_device ~= pending.device then
                publish_state()
                return
            end
            if prop('current-ao', '') ~= '' then
                last_good_device = pending.device
                last_error = ''
                publish_state()
                return
            end
            last_error = '设备打开失败：' .. core.device_label(pending.device)
            msg.warn('audio-devices: ' .. last_error)
            if auto_recover and pending.previous
                and pending.previous ~= pending.device
                and core.find_device(devices, pending.previous) then
                osd('设备打开失败，已恢复上一设备', 3.2)
                select_device(pending.previous, false, { replay = true })
                last_error = '设备打开失败：' .. core.device_label(pending.device)
                    .. '，已恢复上一设备'
            elseif playback_alive() then
                reopen_audio_track('device-select-failed')
                schedule_verify(1.2)
            elseif opts.replay or was_lost or unloaded_entry then
                replay_current_entry('device-select-failed')
                schedule_verify(1.5)
            end
            publish_state()
        end)
    end
    if prop('current-ao', '') == '' and media_loaded() then
        mp.add_timeout(0.15, function()
            if media_loaded() and prop('current-ao', '') == '' then
                reopen_audio_track('device-select')
            end
        end)
    end
    if (opts.replay or was_lost or unloaded_entry) and prop('current-ao', '') == '' then
        mp.add_timeout(0.15, function()
            if prop('current-ao', '') == '' then
                replay_current_entry('device-select')
                schedule_verify(1.5)
            end
        end)
    end
    if show_osd ~= false then
        osd('音频设备：' .. current_device_label(), 2.2)
    end
    publish_state()
    return true
end

local function schedule_setting_verify()
    setting_timer = kill_timer(setting_timer)
    setting_timer = mp.add_timeout(0.8, function()
        setting_timer = nil
        if playback_alive() and prop('current-ao', '') == '' and auto_recover then
            reconnect('setting-reload', true)
        end
        publish_state()
    end)
end

apply_setting_value = function(spec, value)
    if not spec then return false end
    if not option_exists(spec.prop) then
        last_error = '当前核心不支持选项 ' .. spec.prop
        osd(last_error, 3)
        publish_state()
        return false
    end
    local blocked = core.setting_block_reason(spec, build_context())
    if blocked then
        last_error = spec.label .. '：' .. blocked
        osd(last_error, 3)
        publish_state()
        return false
    end
    local previous = prop_native(spec.prop)
    local ok, err
    if spec.kind == 'bool' then
        local normalized = value == true or value == 'yes' or value == 'true'
            or value == 'on' or value == '1'
        ok, err = set_native(spec.prop, normalized)
    elseif spec.kind == 'number' then
        local number = tonumber(value)
        if number == nil then
            last_error = spec.label .. '：无效数值'
            osd(last_error, 3)
            publish_state()
            return false
        end
        ok, err = set_native(spec.prop, number)
    else
        ok, err = set_text(spec.prop, tostring(value))
    end
    if not ok then
        if previous ~= nil then
            if spec.kind == 'bool' or spec.kind == 'number' then
                set_native(spec.prop, previous)
            else
                set_text(spec.prop, tostring(previous))
            end
        end
        last_error = spec.label .. '设置失败：' .. tostring(err or value)
        osd(last_error, 3.2)
        publish_state()
        return false
    end
    runtime_changed[spec.prop] = true
    if spec.prop == 'audio-fallback-to-null' then
        fallback_original = prop_native(spec.prop, false) == true
    end
    last_error = ''
    local current = prop_native(spec.prop)
    osd(spec.label .. '：' .. core.choice_label(spec, current), 2.0)
    publish_state()
    schedule_setting_verify()
    return true
end

local function reset_runtime_settings()
    local restored = 0
    local ctx = build_context()
    for _, spec in ipairs(core.SETTINGS) do
        local initial = startup_values[spec.prop]
        if initial ~= nil and option_exists(spec.prop)
            and not core.setting_block_reason(spec, ctx) then
            local current = prop_native(spec.prop)
            if not core.same_value(current, initial) then
                if spec.kind == 'bool' or spec.kind == 'number' then
                    set_native(spec.prop, initial)
                else
                    set_text(spec.prop, tostring(initial))
                end
                restored = restored + 1
            end
        end
    end
    if temp_fallback then restore_temp_fallback() end
    runtime_changed = {}
    last_error = ''
    osd('已恢复启动时音频输出设置（' .. restored .. ' 项）', 2.4)
    publish_state()
    return true
end

local function write_channel_map_properties(map_text, device_text)
    local old_map = prop('audio-device-channel-map', 'auto')
    local old_device = prop('audio-device-channel-map-device', '')
    -- 先撤下旧映射，避免同一回调内切换设备时把旧槽位带入新设备。
    local ok, err = set_text('audio-device-channel-map', 'auto')
    if not ok then return false, err end
    if map_text == 'auto' then
        local dev_ok, dev_err = set_text('audio-device-channel-map-device', '')
        if not dev_ok then
            set_text('audio-device-channel-map-device', old_device)
            if old_map ~= '' and old_map ~= 'auto' then
                set_text('audio-device-channel-map', old_map)
            end
            return false, dev_err
        end
        return true
    end
    local dev_ok, dev_err = set_text('audio-device-channel-map-device', device_text)
    if not dev_ok then
        if old_map ~= '' and old_map ~= 'auto' then
            set_text('audio-device-channel-map', old_map)
        end
        return false, dev_err
    end
    ok, err = set_text('audio-device-channel-map', map_text)
    if not ok then
        set_text('audio-device-channel-map-device', old_device)
        if old_map ~= '' and old_map ~= 'auto' then
            set_text('audio-device-channel-map', old_map)
        end
        return false, err
    end
    return true
end

apply_channel_map = function(id, raw_map)
    if not channel_map_supported() then
        last_error = '当前核心不支持设备声道映射'
        osd(last_error, 3.2)
        publish_state()
        return false
    end
    if id == 'auto' then
        local ok, err = write_channel_map_properties('auto', '')
        if not ok then
            last_error = '恢复自动声道映射失败：' .. tostring(err or '')
            osd(last_error, 3.2)
            publish_state()
            return false
        end
        last_error = ''
        osd('设备声道映射：自动', 2.2)
        publish_state()
        return true
    end

    local profile, err
    if id == 'custom' then
        profile, err = core.custom_channel_map_profile(raw_map)
    else
        profile = core.channel_map_profile(id)
        if not profile then err = '未知方案：' .. tostring(id) end
    end
    if not profile then
        last_error = (id == 'custom' and '自定义声道映射无效：' or '')
            .. tostring(err or '未知声道映射')
        osd(last_error, 3.2)
        publish_state()
        return false
    end
    if not core.is_explicit_device(desired_device) then
        last_error = '请先选择具体 WASAPI / ASIO 设备'
        osd(last_error, 3)
        publish_state()
        return false
    end
    local ok, set_err = write_channel_map_properties(profile.map, desired_device)
    if not ok then
        last_error = '设备声道映射设置失败：' .. tostring(set_err or profile.map)
        osd(last_error, 3.2)
        publish_state()
        return false
    end
    if id == 'custom' then custom_channel_map = profile.map end
    last_error = ''
    osd('设备声道映射：' .. profile.label .. '（' .. tostring(profile.slots) .. ' 槽）', 2.6)
    publish_state()
    return true
end

local function prompt_custom_channel_map()
    if not channel_map_supported() then
        last_error = '当前核心不支持设备声道映射'
        osd(last_error, 3.2)
        publish_state()
        return false
    end
    if not core.is_explicit_device(desired_device) then
        last_error = '请先选择具体 WASAPI / ASIO 设备'
        osd(last_error, 3)
        publish_state()
        return false
    end
    local input_loaded, input = pcall(require, 'mp.input')
    if not input_loaded or type(input) ~= 'table' or type(input.get) ~= 'function' then
        last_error = '当前环境缺少文本输入组件，无法编辑自定义声道映射'
        osd(last_error, 3.2)
        publish_state()
        return false
    end
    local current = current_channel_map_info()
    local initial = custom_channel_map
    if not initial and current.id ~= 'invalid' and current.map ~= '' then
        initial = current.map
    end
    if not initial then
        initial = core.CHANNEL_MAP_PROFILES[1].map
    end
    if prop_native('user-data/uosc/menu/type') == MENU_TYPE then
        mp.commandv('script-message-to', 'uosc', 'close-menu')
    end
    input.get({
        prompt = '物理声道槽位（- 分隔，如 fl-fr-fc-lfe-bl-br-sl-sr-tfl-tfr-tbl-tbr-na）',
        default_text = initial,
        submit = function(text)
            if type(text) == 'string' then
                apply_channel_map('custom', text)
            end
        end,
        closed = function()
            if prop_native('user-data/uosc/menu/type') ~= MENU_TYPE then
                push_menu('channel-map', true)
            end
        end,
    })
    return true
end

local function add_item(items, item)
    items[#items + 1] = item
end

local function menu_header(items)
    local ao = prop('current-ao', '')
    local aop = prop_native('audio-out-params', {}) or {}
    local pt = passthrough_state()
    add_item(items, {
        title = '当前设备',
        hint = current_device_label(),
        selectable = false,
        muted = true,
    })
    if ao ~= '' then
        local pieces = { ao:upper() }
        if aop.format and aop.format ~= '' then pieces[#pieces + 1] = tostring(aop.format) end
        if aop.samplerate then pieces[#pieces + 1] = tostring(aop.samplerate) .. ' Hz' end
        if aop['channel-count'] then pieces[#pieces + 1] = tostring(aop['channel-count']) .. ' 声道' end
        add_item(items, {
            title = '实际输出',
            hint = table.concat(pieces, ' · '),
            selectable = false,
            muted = true,
        })
    else
        add_item(items, {
            title = '实际输出',
            hint = '未打开',
            selectable = false,
            muted = true,
        })
    end
    if pt.loaded then
        local hint = pt.label ~= '' and pt.label or (pt.mode ~= '' and pt.mode or '已加载')
        if pt.output ~= '' then hint = hint .. ' · ' .. pt.output end
        add_item(items, {
            title = '音频直通 / 空间模式',
            hint = hint,
            selectable = false,
            muted = true,
        })
    end
    if lost_device then
        add_item(items, {
            title = '设备丢失恢复',
            hint = '等待 ' .. core.device_label(lost_device)
                .. ' · 临时空输出=' .. (temp_fallback and '开' or '关'),
            selectable = false,
        })
    end
end

local function build_main_menu()
    local items = {}
    menu_header(items)
    add_item(items, { title = '输出设备…', hint = current_device_label(), value = 'page:devices' })
    add_item(items, { title = '音频输出设置…', hint = '缓冲、格式、采样率、恢复选项', value = 'page:output' })
    if asio_selected() and #supported_settings(true) > 0 then
        add_item(items, { title = 'ASIO 输出设置…', hint = '缓冲、采样率、采样类型', value = 'page:asio' })
    end
    if channel_map_supported() then
        local map_state = current_channel_map_info()
        local map_hint = map_state.id == 'auto' and '自动识别'
            or (map_state.label
                .. (map_state.slots and map_state.slots > 0
                    and (' · ' .. tostring(map_state.slots) .. ' 槽') or ''))
        add_item(items, {
            title = '设备声道映射…',
            hint = map_hint,
            value = 'page:channel-map',
        })
    end
    add_item(items, {
        title = '重连音频设备',
        hint = recovering and '正在重连…' or 'ao-reload',
        value = 'action:reconnect',
        separator = true,
    })
    add_item(items, {
        title = '恢复启动时输出设置',
        hint = '只还原运行时改动，不写配置文件',
        value = 'action:reset-settings',
    })
    if lost_device then
        add_item(items, {
            title = '改用系统默认设备',
            hint = '结束等待并清除丢失状态',
            value = 'action:fallback-auto',
        })
    end
    return '音频设备与输出', items,
        '设置仅在当前会话生效 · 直通/空间模式与 ASIO 驱动由 audio-passthrough 管理'
end

local function build_devices_menu()
    local items = {}
    add_item(items, { title = '返回', value = 'page:main', separator = true })
    add_item(items, {
        title = '输出设备',
        hint = '选择后由 mpv 重开音频输出',
        selectable = false,
        muted = true,
    })
    local pt = passthrough_state()
    for _, device in ipairs(devices) do
        local hint = device.is_auto and '跟随 Windows 默认播放设备' or device.name
        if device.is_asio and pt.loaded then
            hint = hint .. ' · ASIO 驱动由 audio-passthrough 协调'
        end
        add_item(items, {
            title = device.label,
            hint = hint,
            value = 'device:' .. device.name,
            active = device.name == desired_device,
        })
    end
    if lost_device and not core.find_device(devices, lost_device) then
        add_item(items, {
            title = core.device_label(lost_device) .. '（已丢失）',
            hint = '设备重新出现后自动恢复',
            selectable = false,
            muted = true,
        })
    end
    return '选择音频输出设备', items, '只修改 audio-device，不覆盖 ASIO / 直通 / 独占等属性'
end

local function build_settings_menu(only_asio)
    local items = {}
    add_item(items, {
        title = '返回',
        value = only_asio and 'page:main' or 'page:main',
        separator = true,
    })
    local ctx = build_context()
    for _, spec in ipairs(supported_settings(only_asio)) do
        local value = prop_native(spec.prop)
        local blocked = core.setting_block_reason(spec, ctx)
        add_item(items, {
            title = spec.label,
            hint = blocked or core.choice_label(spec, value),
            value = 'setting:' .. spec.id,
            selectable = blocked == nil,
            muted = blocked ~= nil,
        })
    end
    return only_asio and 'ASIO 输出设置' or '音频输出设置', items,
        '所有修改仅作用于当前会话；恢复启动设置可一次还原'
end

local function build_setting_menu()
    local spec = core.get_setting(current_setting_id)
    local items = {}
    local back = (spec and spec.requires == 'asio') and 'page:asio' or 'page:output'
    add_item(items, { title = '返回', value = back, separator = true })
    if not spec then return '音频输出设置', items, '' end
    local current = prop_native(spec.prop)
    local ctx = build_context()
    local blocked = core.setting_block_reason(spec, ctx)
    add_item(items, {
        title = spec.label,
        hint = blocked or core.choice_label(spec, current),
        selectable = false,
        muted = true,
    })
    for index, choice in ipairs(spec.choices) do
        add_item(items, {
            title = choice.label,
            hint = blocked,
            value = 'set:' .. spec.id .. ':' .. tostring(index),
            active = core.same_value(choice.value, current),
            selectable = blocked == nil,
            muted = blocked ~= nil,
        })
    end
    return spec.label, items, blocked or ('当前值：' .. core.choice_label(spec, current))
end

local function build_channel_map_menu()
    local items = {}
    add_item(items, { title = '返回', value = 'page:main', separator = true })
    local current = current_channel_map_info()
    local explicit = core.is_explicit_device(desired_device)
    add_item(items, {
        title = '当前设备',
        hint = current_device_label(),
        selectable = false,
        muted = true,
    })
    add_item(items, {
        title = '当前映射',
        hint = current.id == 'auto' and '自动识别'
            or (current.id == 'invalid' and current.hint or current.label),
        selectable = false,
        muted = true,
    })
    add_item(items, {
        title = '自动识别（默认）',
        value = 'map:auto',
        active = current.id == 'auto',
        selectable = true,
    })
    for _, profile in ipairs(core.CHANNEL_MAP_PROFILES) do
        add_item(items, {
            title = profile.label,
            hint = profile.hint,
            value = 'map:' .. profile.id,
            active = current.id == profile.id and current.map == profile.map,
            selectable = explicit,
            muted = not explicit,
        })
    end
    local custom_hint = current.id == 'custom'
        and (tostring(current.slots) .. ' 槽 · ' .. current.hint)
        or '按端口顺序输入名称与 na 占位'
    add_item(items, {
        title = '自定义槽位映射…',
        hint = custom_hint,
        value = 'map:custom',
        active = current.id == 'custom',
        selectable = explicit,
        muted = not explicit,
    })
    local footnote
    if not explicit then
        footnote = '请先选择具体 WASAPI / ASIO 设备'
    elseif current.id == 'invalid' then
        footnote = '当前映射无效：' .. tostring(current.hint)
    else
        footnote = '槽位 1..N 对应物理端口；仅对 PCM 生效，驱动改槽会拒绝输出'
    end
    return '设备声道映射', items, footnote
end

push_menu = function(page, update)
    if page then current_page = page end
    if current_page ~= 'main' and current_page ~= 'devices'
        and current_page ~= 'output' and current_page ~= 'setting'
        and current_page ~= 'asio' and current_page ~= 'channel-map' then
        current_page = 'main'
    end
    local title, items, footnote
    if current_page == 'devices' then
        title, items, footnote = build_devices_menu()
    elseif current_page == 'output' then
        title, items, footnote = build_settings_menu(false)
    elseif current_page == 'setting' then
        title, items, footnote = build_setting_menu()
    elseif current_page == 'asio' then
        title, items, footnote = build_settings_menu(true)
    elseif current_page == 'channel-map' then
        title, items, footnote = build_channel_map_menu()
    else
        title, items, footnote = build_main_menu()
    end
    local payload = {
        type = MENU_TYPE,
        title = title,
        min_width = 560,
        search_style = 'disabled',
        callback = { SCRIPT_NAME, 'menu-event' },
        items = items,
        footnote = footnote,
    }
    local json = utils.format_json(payload)
    last_menu_json = json
    mp.set_property_native('user-data/audio-devices-menu', {
        page = current_page,
        title = title,
        items = items,
        footnote = footnote,
    })
    local current_type = prop_native('user-data/uosc/menu/type')
    local command = (update and current_type == MENU_TYPE) and 'update-menu' or 'open-menu'
    mp.commandv('script-message-to', 'uosc', command, json)
end

local function open_menu()
    current_page = 'main'
    current_setting_id = nil
    push_menu('main', false)
end

local function check_topology()
    if not devices_initialized then return end
    if lost_device then
        if core.find_device(devices, lost_device) then
            finish_recovery()
        end
    elseif core.device_missing(desired_device, devices, true) then
        begin_loss(desired_device)
    end
end

mp.register_script_message('menu', open_menu)
mp.register_script_message('select', function(device)
    select_device(device, true)
end)
mp.register_script_message('reconnect', function()
    reconnect('user', true)
end)
mp.register_script_message('reset', function()
    reset_runtime_settings()
end)
mp.register_script_message('channel-map', function(id, raw)
    if type(id) ~= 'string' then return end
    apply_channel_map(id, raw)
end)
mp.register_script_message('channel-map-custom', function(raw)
    apply_channel_map('custom', raw)
end)
mp.register_script_message('set', function(name, raw)
    if not name then return end
    local spec = nil
    for _, item in ipairs(core.SETTINGS) do
        if item.prop == name or item.id == name then spec = item break end
    end
    if not spec or raw == nil then
        last_error = '未知或不完整的设置命令：' .. tostring(name)
        publish_state()
        return
    end
    apply_setting_value(spec, raw)
end)
mp.register_script_message('menu-event', function(raw)
    local event = utils.parse_json(raw)
    if type(event) ~= 'table' or event.type ~= 'activate' or event.action then return end
    local value = event.value
    if type(value) ~= 'string' then return end

    if value:sub(1, 5) == 'page:' then
        current_setting_id = nil
        push_menu(value:sub(6), true)
    elseif value:sub(1, 7) == 'device:' then
        select_device(value:sub(8), true)
        push_menu('main', true)
    elseif value:sub(1, 8) == 'setting:' then
        current_setting_id = value:sub(9)
        push_menu('setting', true)
    elseif value:sub(1, 4) == 'set:' then
        local id, index_text = value:match('^set:([^:]+):(%d+)$')
        local spec = core.get_setting(id)
        local index = tonumber(index_text)
        if spec and index and spec.choices[index] then
            apply_setting_value(spec, spec.choices[index].value)
        end
        push_menu('setting', true)
    elseif value:sub(1, 4) == 'map:' then
        local id = value:sub(5)
        if id == 'custom' then
            prompt_custom_channel_map()
        else
            apply_channel_map(id)
            push_menu('channel-map', true)
        end
    elseif value == 'action:reconnect' then
        reconnect('menu', true)
        push_menu('main', true)
    elseif value == 'action:reset-settings' then
        reset_runtime_settings()
        push_menu('output', true)
    elseif value == 'action:fallback-auto' then
        select_device('auto', true, { replay = true })
        push_menu('main', true)
    end
end)

mp.add_key_binding(nil, 'menu', open_menu)
mp.add_key_binding(nil, 'reconnect', function()
    reconnect('user', true)
end)

mp.observe_property('audio-device', 'string', function(_, value)
    local new_value = value or 'auto'
    if new_value ~= desired_device then
        if lost_device and new_value ~= lost_device then clear_loss(true) end
        desired_device = new_value
    end
    check_topology()
    publish_state()
end)

mp.observe_property('audio-device-list', 'native', function(_, value)
    refresh_devices_value(value or {})
    check_topology()
    publish_state()
end)

mp.observe_property('current-ao', 'string', function(_, value)
    local ao = value or ''
    if ao ~= '' then
        recovering = false
        auto_retry_attempts = 0
        if lost_device and core.find_device(devices, lost_device) then
            finish_recovery()
        else
            if not lost_device then
                last_good_device = desired_device
                if pending_select and pending_select.device == desired_device then
                    clear_pending_select()
                end
            end
            if temp_fallback and not lost_device then
                restore_temp_fallback()
            end
        end
    elseif playback_alive() then
        if core.device_missing(desired_device, devices, devices_initialized) then
            begin_loss(desired_device)
        elseif auto_recover and not lost_device and not pending_select then
            schedule_auto_retry()
        end
    end
    publish_state()
end)

mp.observe_property('audio-fallback-to-null', 'native', function(_, value)
    if not temp_fallback then
        fallback_original = value == true
    end
    publish_state()
end)

for _, name in ipairs({
    'audio-out-params',
    'audio-params',
    'options/ao',
    'options/asio-device',
    'audio-buffer',
    'audio-exclusive',
    'audio-channels',
    'audio-format',
    'audio-samplerate',
    'audio-wait-open',
    'audio-stream-silence',
    'audio-normalize-downmix',
    'wasapi-exclusive-buffer',
    'audio-spdif',
    'audio-device-channel-map',
    'audio-device-channel-map-device',
    'ad',
    'user-data/audio-passthrough/mode',
    'user-data/audio-passthrough/enabled',
    'user-data/audio-passthrough/device',
    'user-data/audio-passthrough/output',
}) do
    mp.observe_property(name, 'native', function() publish_state() end)
end

mp.register_event('start-file', function()
    cancel_retry_timers()
    clear_pending_select()
    auto_retry_attempts = 0
    recovering = false
    last_error = ''
    if devices_initialized and core.device_missing(desired_device, devices, true) then
        begin_loss(desired_device)
    end
    publish_state()
end)

mp.register_event('file-loaded', function()
    check_topology()
    if lost_device and playback_alive() and not passthrough_state().enabled then
        enable_temp_fallback()
    end
    publish_state()
end)

mp.register_event('playback-restart', function()
    check_topology()
    if lost_device then
        local pt = passthrough_state()
        if playback_alive() and not pt.enabled then
            enable_temp_fallback()
            if prop('current-ao', '') ~= '' then
                mp.commandv('ao-reload')
            else
                reopen_audio_track('playback-restart-loss')
            end
            recovering = true
            schedule_verify(1.2)
        end
    end
    publish_state()
end)

mp.register_event('end-file', function()
    cancel_retry_timers()
    if not lost_device then restore_temp_fallback() end
    recovering = false
    publish_state()
end)

mp.register_event('shutdown', function()
    cancel_retry_timers()
    clear_pending_select()
    menu_timer = kill_timer(menu_timer)
    setting_timer = kill_timer(setting_timer)
    restore_temp_fallback()
end)

publish_state()
