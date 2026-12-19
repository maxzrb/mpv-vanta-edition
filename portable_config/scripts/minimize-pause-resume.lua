--[[
  * minimize-pause-resume.lua v.2.0.0
  * 最小化三态策略：继续播放、暂停后恢复、停止当前播放。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local options = require 'mp.options'

local o = {
    minimize_action = '',
    pause_on_minimize = '',
    minimize_delay = 0.2,
    resume_delay = 0.5,
}
options.read_options(o, 'minimize_pause_resume')

local function resolve_config_path(relative)
    local directory = mp.get_property('config-dir', '')
    if directory and directory ~= '' then
        directory = directory:gsub('[/\\]+$', '')
        local separator = package.config:sub(1, 1)
        return directory .. separator .. relative:gsub('/', separator)
    end
    return mp.command_native({ 'expand-path', '~~/' .. relative })
end

local config_path = resolve_config_path('script-opts/minimize_pause_resume.conf')

local MODE_LABEL = {
    continue = '最小化后继续播放',
    pause = '最小化后暂停',
    stop = '最小化后停止',
}

local MODE_DETAIL = {
    continue = '最小化不改变播放状态',
    pause = '视频最小化时暂停，恢复窗口后继续；音乐模式优先放行',
    stop = '最小化后停止当前播放',
}

local MODE_ORDER = { continue = 'pause', pause = 'stop', stop = 'continue' }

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

local function normalize_action(value)
    local text = tostring(value or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
    if text == 'continue' then return 'continue' end
    if text == 'pause' then return 'pause' end
    if text == 'stop' then return 'stop' end
    if text == 'yes' or text == 'true' or text == '1' or text == 'on' or text == 'enable' then
        return 'pause'
    end
    if text == 'no' or text == 'false' or text == '0' or text == 'off' or text == 'disable' then
        return 'continue'
    end
    return nil
end

local function normalize_number(value, default)
    value = tonumber(value)
    if not value or value < 0 then return default end
    return value
end

local function has_real_video()
    local vid = mp.get_property_native('vid')
    if not vid or vid == 'no' then return false end
    local track = mp.get_property_native('current-tracks/video')
    if not track then return false end
    return not (track.albumart or track.image)
end

local function music_bypass()
    local value = mp.get_property_native('user-data/music-mode/minimize-bypass')
    if value == true or value == 'yes' then return true end
    local state = mp.get_property_native('user-data/music-mode/state')
    return type(state) == 'table' and state.minimize_bypass == true
end

local function resolve_initial_mode()
    local action = normalize_action(o.minimize_action)
    if action then return action end
    local legacy = normalize_action(o.pause_on_minimize)
    if legacy == 'pause' or legacy == 'continue' then return legacy end
    return 'continue'
end

local mode = resolve_initial_mode()
o.minimize_delay = normalize_number(o.minimize_delay, 0.2)
o.resume_delay = normalize_number(o.resume_delay, 0.5)

local store_ok, store = pcall(load_module, 'safe-file.lua')
if not store_ok then
    store = nil
    msg.warn('最小化策略无法加载安全文件模块，策略更改不会持久化')
end

local resume_timer = nil
local minimize_timer = nil
local paused_by_minimize = false
local last_action = mode

local function publish_state()
    local label = MODE_LABEL[mode]
    local detail = MODE_DETAIL[mode]
    mp.set_property('user-data/minimize-pause-resume/mode', mode)
    mp.set_property('user-data/minimize-pause-resume/label', label)
    mp.set_property('user-data/minimize-pause-resume/detail', detail)
    mp.set_property('user-data/minimize-pause-resume/pause-on-minimize', mode == 'pause' and 'yes' or 'no')
    mp.set_property('user-data/minimize-pause-resume/last-action', last_action)
    mp.set_property('user-data/window-controls/minimize-action', mode)
    mp.set_property('user-data/window-controls/minimize-label', label)
end

local function persist_config()
    if not store then return false end
    local ok, err = store.update_options(config_path, {
        minimize_action = mode,
        pause_on_minimize = mode == 'pause',
    })
    if not ok then msg.error('无法保存最小化策略：' .. tostring(err)) end
    return ok
end

local function cancel_resume_timer()
    if resume_timer then
        resume_timer:kill()
        resume_timer = nil
    end
end

local function cancel_minimize_timer()
    if minimize_timer then
        minimize_timer:kill()
        minimize_timer = nil
    end
end

local function set_mode(value, show_osd)
    local next_mode = normalize_action(value)
    if not next_mode then
        msg.warn('忽略无效的最小化策略：' .. tostring(value))
        return false
    end
    mode = next_mode

    if mode ~= 'pause' and paused_by_minimize then
        cancel_resume_timer()
        paused_by_minimize = false
        if mp.get_property_native('pause') then
            mp.set_property_native('pause', false)
        end
    end

    persist_config()
    publish_state()
    if show_osd then
        mp.osd_message(MODE_LABEL[mode] .. '：已开启', 2.2)
    end
    return true
end

local function apply_minimize()
    if not mp.get_property_bool('window-minimized', false) then return end
    if mp.get_property_bool('idle-active', true) then return end

    last_action = mode
    if mode == 'pause' then
        local should_pause = has_real_video()
            and not music_bypass()
            and not mp.get_property_native('pause')
        paused_by_minimize = should_pause
        if paused_by_minimize then
            mp.set_property_native('pause', true)
        end
    elseif mode == 'stop' then
        paused_by_minimize = false
        mp.commandv('stop')
    end
    publish_state()
end

mp.register_script_message('set', function(value)
    set_mode(value, true)
end)

mp.register_script_message('set-minimize-action', function(value)
    set_mode(value, true)
end)

local function cycle_mode()
    set_mode(MODE_ORDER[mode] or 'continue', true)
end

mp.register_script_message('toggle', cycle_mode)
mp.register_script_message('cycle-minimize-action', cycle_mode)

mp.observe_property('window-minimized', 'bool', function(_, minimized)
    if minimized then
        cancel_resume_timer()
        cancel_minimize_timer()
        minimize_timer = mp.add_timeout(o.minimize_delay, function()
            minimize_timer = nil
            apply_minimize()
        end)
        return
    end

    cancel_minimize_timer()
    if paused_by_minimize then
        cancel_resume_timer()
        resume_timer = mp.add_timeout(o.resume_delay, function()
            resume_timer = nil
            if paused_by_minimize and not mp.get_property_bool('window-minimized', false) then
                mp.set_property_native('pause', false)
            end
            paused_by_minimize = false
            last_action = 'continue'
            publish_state()
        end)
    end
end)

mp.register_event('start-file', function()
    cancel_resume_timer()
    cancel_minimize_timer()
    paused_by_minimize = false
    last_action = mode
    publish_state()
end)

mp.register_event('end-file', function()
    cancel_resume_timer()
    cancel_minimize_timer()
    paused_by_minimize = false
    publish_state()
end)

mp.add_timeout(0, publish_state)
