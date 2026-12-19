--[[
  * music-mode.lua v.1.0.0
  * 音乐后台播放：列表循环、随机防重复、单曲循环与关闭。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local options = require 'mp.options'
local utils = require 'mp.utils'

local o = {
    mode = 'off',
    show_osd = true,
}
options.read_options(o, 'music_mode')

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

local Core = load_module('music-mode-core.lua')
local config_path = resolve_config_path('script-opts/music_mode.conf')

local function normalize_bool(value, default)
    if type(value) == 'boolean' then return value end
    local text = tostring(value or ''):lower()
    if text == 'yes' or text == 'true' or text == '1' or text == 'on' then return true end
    if text == 'no' or text == 'false' or text == '0' or text == 'off' then return false end
    return default
end

o.mode = Core.normalize_mode(o.mode, 'off')
o.show_osd = normalize_bool(o.show_osd, true)

local store_ok, store = pcall(load_module, 'safe-file.lua')
if not store_ok then
    store = nil
    msg.warn('音乐模式无法加载安全文件模块，模式更改不会持久化')
end

local evaluate_timer = nil
local active = false
local last_announced_mode = nil
local saved_loop_playlist = nil
local saved_loop_file = nil
local loop_playlist_owned = false
local loop_file_owned = false
local random_queue = Core.new_random_queue()
local random_current_pos = -1
local random_media_active = false

local seed = os.time()
local pid_ok, pid = pcall(utils.getpid)
if pid_ok then seed = seed + (tonumber(pid) or 0) end
math.randomseed(seed)

local function has_real_video()
    local vid = mp.get_property_native('vid')
    if not vid or vid == 'no' then return false end
    local track = mp.get_property_native('current-tracks/video')
    if not track then return false end
    return not (track.albumart or track.image)
end

local function has_audio()
    local aid = mp.get_property_native('aid')
    if aid and aid ~= 'no' then return true end
    return mp.get_property_native('current-tracks/audio') ~= nil
end

local function is_audio_only()
    return Core.is_audio_only({
        path = mp.get_property('path', ''),
        real_video = has_real_video(),
        has_audio = has_audio(),
    })
end

local function playlist_signature()
    return Core.playlist_signature(mp.get_property_native('playlist') or {})
end

local function current_playlist_pos()
    return mp.get_property_number('playlist-pos', -1)
end

local function restore_loop_playlist()
    if loop_playlist_owned then
        mp.set_property('loop-playlist', saved_loop_playlist or 'no')
    end
    loop_playlist_owned = false
    saved_loop_playlist = nil
end

local function ensure_loop_playlist()
    if not loop_playlist_owned then
        saved_loop_playlist = mp.get_property('loop-playlist', 'no')
        loop_playlist_owned = true
    end
    if mp.get_property('loop-playlist', 'no') ~= 'inf' then
        mp.set_property('loop-playlist', 'inf')
    end
end

local function restore_loop_file()
    if loop_file_owned then
        mp.set_property('loop-file', saved_loop_file or 'no')
    end
    loop_file_owned = false
    saved_loop_file = nil
end

local function ensure_loop_file()
    if not loop_file_owned then
        saved_loop_file = mp.get_property('loop-file', 'no')
        loop_file_owned = true
    end
    if mp.get_property('loop-file', 'no') ~= 'inf' then
        mp.set_property('loop-file', 'inf')
    end
end

local function publish_state(is_active, mode)
    mode = Core.normalize_mode(mode, 'off')
    local label = Core.mode_label(mode)
    local detail = is_active and Core.mode_detail(mode) or '等待音乐文件'
    local minimize_bypass = is_active and mode ~= 'off'
    local random_nav = is_active and mode == 'random'
    mp.set_property('user-data/music-mode/mode', mode)
    mp.set_property('user-data/music-mode/label', label)
    mp.set_property('user-data/music-mode/detail', detail)
    mp.set_property('user-data/music-mode/active', is_active and 'yes' or 'no')
    mp.set_property('user-data/music-mode/minimize-bypass', minimize_bypass and 'yes' or 'no')
    mp.set_property('user-data/music-mode/random-nav', random_nav and 'yes' or 'no')
    mp.set_property_native('user-data/music-mode/state', {
        mode = mode,
        label = label,
        detail = detail,
        active = is_active,
        minimize_bypass = minimize_bypass,
        random_nav = random_nav,
    })
end

local function show_mode_osd(mode, is_active)
    if not o.show_osd then return end
    if mode == 'off' then
        mp.osd_message('已退出音乐播放模式', 2.4)
    elseif is_active then
        mp.osd_message('已进入音乐播放模式 · ' .. Core.mode_detail(mode), 2.4)
    else
        mp.osd_message('音乐播放模式：' .. Core.mode_label(mode) .. '（等待音乐文件）', 2.4)
    end
end

local function evaluate_mode(show_enter_osd)
    local mode = Core.normalize_mode(o.mode, 'off')
    local is_active = mode ~= 'off' and is_audio_only()

    if mode ~= 'random' or not is_active then
        random_media_active = false
        random_current_pos = -1
        random_queue:reset()
    end

    if is_active and mode == 'single' then
        restore_loop_playlist()
        ensure_loop_file()
    elseif is_active and (mode == 'loop' or mode == 'random') then
        restore_loop_file()
        ensure_loop_playlist()
        if mode == 'random' then
            local playlist = mp.get_property_native('playlist') or {}
            local pos = current_playlist_pos()
            random_media_active = true
            random_current_pos = pos
            random_queue:mark_current(playlist, pos)
            random_queue:ensure(playlist, pos)
        end
    else
        restore_loop_playlist()
        restore_loop_file()
    end

    active = is_active
    publish_state(is_active, mode)

    if mode == 'off' then
        last_announced_mode = nil
    elseif is_active and (show_enter_osd or last_announced_mode ~= mode) then
        show_mode_osd(mode, true)
        last_announced_mode = mode
    elseif not is_active then
        last_announced_mode = nil
    end
end

local function schedule_evaluate(show_enter_osd, delay)
    if evaluate_timer then
        evaluate_timer:kill()
        evaluate_timer = nil
    end
    evaluate_timer = mp.add_timeout(delay or 0.05, function()
        evaluate_timer = nil
        evaluate_mode(show_enter_osd)
    end)
end

local function persist_mode(mode)
    if not store then return false end
    local ok, err = store.update_options(config_path, {
        mode = mode,
        show_osd = o.show_osd,
    })
    if not ok then
        msg.error('无法保存音乐播放模式：' .. tostring(err))
        return false
    end
    return true
end

local function play_random_next(ended_pos)
    if Core.normalize_mode(o.mode, 'off') ~= 'random' then
        random_media_active = false
        random_current_pos = -1
        return
    end
    local playlist = mp.get_property_native('playlist') or {}
    local next_entry = random_queue:next(playlist, ended_pos)
    if next_entry then
        random_media_active = true
        random_current_pos = next_entry.pos
        mp.commandv('playlist-play-index', tostring(next_entry.pos))
    else
        random_media_active = false
        random_current_pos = -1
    end
end

mp.register_script_message('set', function(value)
    local mode = Core.normalize_mode(value, 'off')
    o.mode = mode
    persist_mode(mode)
    if mode == 'off' then
        restore_loop_playlist()
        restore_loop_file()
        show_mode_osd(mode, false)
    end
    publish_state(active, mode)
    schedule_evaluate(true, 0)
end)

mp.register_script_message('toggle', function()
    local order = {
        loop = 'random',
        random = 'single',
        single = 'off',
        off = 'loop',
    }
    local mode = order[Core.normalize_mode(o.mode, 'off')] or 'loop'
    o.mode = mode
    persist_mode(mode)
    schedule_evaluate(true, 0)
end)

mp.register_script_message('cycle', function()
    local order = {
        loop = 'random',
        random = 'single',
        single = 'off',
        off = 'loop',
    }
    local mode = order[Core.normalize_mode(o.mode, 'off')] or 'loop'
    o.mode = mode
    persist_mode(mode)
    schedule_evaluate(true, 0)
end)

mp.register_event('start-file', function()
    schedule_evaluate(false, 0.05)
end)

mp.register_event('file-loaded', function()
    schedule_evaluate(true, 0.15)
end)

mp.register_event('end-file', function(event)
    local mode = Core.normalize_mode(o.mode, 'off')
    local was_random = mode == 'random'
        and event
        and event.reason == 'eof'
        and random_media_active
    local playlist = mp.get_property_native('playlist') or {}
    local pos = random_current_pos
    if pos == nil or pos < 0 then pos = current_playlist_pos() end
    if was_random then
        random_queue:mark_current(playlist, pos)
    end
    active = false
    publish_state(false, mode)
    if was_random then
        play_random_next(pos)
    else
        random_media_active = false
        random_current_pos = -1
    end
end)

mp.observe_property('idle-active', 'bool', function(_, idle)
    if idle then
        if evaluate_timer then
            evaluate_timer:kill()
            evaluate_timer = nil
        end
        active = false
        restore_loop_playlist()
        restore_loop_file()
        random_media_active = false
        random_current_pos = -1
        random_queue:reset()
        publish_state(false, Core.normalize_mode(o.mode, 'off'))
    end
end)

mp.observe_property('playlist-count', 'number', function()
    if active and Core.normalize_mode(o.mode, 'off') == 'random' then
        schedule_evaluate(false, 0.1)
    end
end)

mp.observe_property('current-tracks/video', 'native', function()
    schedule_evaluate(false, 0.1)
end)

mp.observe_property('current-tracks/audio', 'native', function()
    schedule_evaluate(false, 0.1)
end)

mp.register_event('shutdown', function()
    if evaluate_timer then
        evaluate_timer:kill()
        evaluate_timer = nil
    end
    restore_loop_playlist()
    restore_loop_file()
end)

schedule_evaluate(false, 0)
