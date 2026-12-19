--[[
  空间音频（PAD / DirAC 天空生成 + 声场对象视图）的统一入口。

  对外只暴露一套 script-message，菜单、OSC、右键、快捷键都走它：
    spatial-menu                       打开统一菜单（uosc open-menu）
    spatial-set-generator <off|pad|dirac>
    spatial-cycle-generator            off → pad → dirac → off
    spatial-param <gen> <key> <+|-|=>  调一个生成器参数（加/减/重置）
    spatial-toggle-overlay             声场对象视图开关
    spatial-overlay <cmd> [arg]        透传给 omniphony-overlay（labels/trails…）
    spatial-status                     屏幕提示当前状态

  PAD / DirAC 是 orender 内部的天棚生成器，只能由建立会话时的配置开启：
  orender_set_option 只认 decode_thread / heard_us。所以这里把内置 speakers.yaml
  派生成一份带 object_generator_id 的配置写到 cache，再设 ad-orender-config，
  换生成器时重开一次当前音轨让它生效。片源须是 5.1/7.1 这类多声道（PAD/DirAC 才
  有东西可提）；已带天空声道的片源生成器本就 no-op。

  输出模式由 audio-passthrough 统一切换，直通和双耳不抢占。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'
local options = require 'mp.options'

local core = dofile(mp.find_config_file('script-modules/spatial-core.lua')
    or mp.command_native({ 'expand-path', '~~/script-modules/spatial-core.lua' }))

local o = {
    generator = 'off',      -- off / pad / dirac
}
options.read_options(o, 'spatial')

local BUILTIN_YAML = mp.command_native({ 'expand-path', '~~exe_dir/runtimes/omniphony/speakers.yaml' })
local STATE_PATH = mp.command_native({ 'expand-path', '~~/files/spatial-state.json' })
local CAPABLE = mp.get_property_native('option-info/ad-orender-output') ~= nil
-- 未重建的核心尚无 --ad-orender-config；此时给出提示而不报错。
local CONFIG_CAPABLE = mp.get_property_native('option-info/ad-orender-config') ~= nil
local warned_config = false
local store=dofile(mp.find_config_file('script-modules/safe-file.lua') or mp.command_native({'expand-path','~~/script-modules/safe-file.lua'}))
local initial=mp.get_property('ad-orender-config','')
local owned

local menu_open = false

local function read_text(path)
    local f = path and io.open(path, 'rb')
    if not f then return nil end
    local s = f:read('*a'); f:close()
    return s
end

local function read_json(path)
    local t = utils.parse_json(read_text(path) or '')
    return type(t) == 'table' and t or {}
end

local state = { generator = core.normalize_id(o.generator), params = {} }
do
    local saved = read_json(STATE_PATH)
    if saved.generator then state.generator = core.normalize_id(saved.generator) end
    if type(saved.params) == 'table' then
        for _, g in ipairs({ 'pad', 'dirac' }) do
            state.params[g] = core.coerce_params(g, saved.params[g])
        end
    end
    for _, g in ipairs({ 'pad', 'dirac' }) do
        state.params[g] = state.params[g] or core.defaults(g)
    end
end

local function persist()
    local ok,err=store.write(STATE_PATH,utils.format_json({generator=state.generator,params=state.params}))
    if not ok then msg.error(tostring(err)) end
end

-- 生成派生配置并设 ad-orender-config；off 时清空。
local function apply_config()
    if not CAPABLE then return end
    if not CONFIG_CAPABLE then
        if not warned_config then
            msg.warn('空间音频：当前核心没有 --ad-orender-config，需重建核心后 PAD/DirAC 才生效')
            warned_config = true
        end
        return
    end
    if state.generator=='off' then
        if owned and mp.get_property('ad-orender-config')==owned then mp.set_property('ad-orender-config',initial) end
        if owned then os.remove(owned) end
        owned=nil;return
    end
    local base=read_text(initial) or read_text(BUILTIN_YAML)
    if not base then msg.error('缺少空间音频配置');return end
    local text=core.derive(base,{generator=state.generator,params=state.params})
    local out=mp.command_native({'expand-path','~~/cache/spatial-'..mp.get_property('pid')..'.yaml'})
    local ok,err=store.ensure_directory(utils.split_path(out))
    if ok then ok,err=store.write(out,text) end
    if ok then ok,err=mp.set_property('ad-orender-config',out) end
    if not ok then msg.error(tostring(err));return end
    owned=out
end

local function reload_audio()
    if mp.get_property_bool('idle-active', true) then return end
    local aid = mp.get_property('aid')
    if not aid or aid == 'no' then return end
    local selection = mp.get_property('options/aid', 'auto')
    mp.set_property('aid', 'no')
    mp.set_property('aid', selection)
end

local function overlay_flag(name, default)
    local v = mp.get_property_native('user-data/spatial/' .. name)
    if v == nil then return default end
    return v == true
end

local function current_state()
    return core.normalize_state({
        generator = state.generator,
        overlay = overlay_flag('overlay', false),
        labels = overlay_flag('overlay-labels', true),
        objects = overlay_flag('overlay-objects', true),
        trails = overlay_flag('overlay-trails', true),
        heatmap = overlay_flag('overlay-heatmap', false),
        params = state.params,
    })
end

local function publish()
    mp.set_property('user-data/spatial/generator', state.generator)
    mp.set_property('user-data/spatial/generator-name', core.NAME[state.generator] or '')
    mp.set_property('user-data/spatial/capable', CAPABLE and 'yes' or 'no')
end

local function open_menu()
    local menu = core.menu(current_state())
    menu.on_close = { 'script-message-to', mp.get_script_name(), 'uosc-menu-closed', 'spatial' }
    mp.commandv('script-message-to', 'uosc', 'open-menu', utils.format_json(menu))
    menu_open = true
end

local function refresh_menu()
    if not menu_open then return end
    mp.commandv('script-message-to', 'uosc', 'update-menu', utils.format_json(core.menu(current_state())))
end

local function set_generator(id)
    id = core.normalize_id(id)
    local changed = id ~= state.generator
    state.generator = id
    persist()
    apply_config()
    local mode = mp.get_property_native('user-data/audio-passthrough/mode')
    if changed then
        mp.commandv('script-message-to', 'audio_passthrough', 'speaker-request', 'spatial',
            id ~= 'off' and owned and 'yes' or 'no')
    end
    publish()
    refresh_menu()
    local name = core.NAME[id] or id
    if id ~= 'off' and mode ~= 'speakers' and mode ~= 'off' then
        mp.osd_message(name .. ' · 切到音箱空间渲染后生效', 2)
        return
    end
    mp.osd_message(id == 'off' and '空间生成：关闭' or ('空间生成：' .. name), 2)
end

local function set_param(gen, key, delta)
    gen = core.normalize_id(gen)
    if gen == 'off' then return end
    state.params[gen] = state.params[gen] or core.defaults(gen)
    local cur = state.params[gen][key]
    local nv = core.step_param(gen, key, cur, delta)
    if nv == nil then return end
    state.params[gen][key] = nv
    persist()
    if gen == state.generator then
        apply_config()
        if mp.get_property_native('user-data/audio-passthrough/mode') == 'speakers' then reload_audio() end
    end
    refresh_menu()
    mp.osd_message(string.format('%s：%s', key, core.format_number(nv)), 1.5)
end

mp.register_script_message('spatial-menu', function() open_menu() end)
mp.register_script_message('spatial-set-generator', function(id) set_generator(id) end)
mp.register_script_message('spatial-cycle-generator', function()
    set_generator(core.next(state.generator))
end)
mp.register_script_message('spatial-param', function(gen, key, delta) set_param(gen, key, delta) end)
mp.register_script_message('spatial-toggle-overlay', function()
    mp.commandv('script-message', 'omniphony-overlay', 'toggle')
end)
mp.register_script_message('spatial-overlay', function(cmd, arg)
    mp.commandv('script-message', 'omniphony-overlay', cmd, arg or '')
end)
mp.register_script_message('spatial-status', function()
    local s = current_state()
    mp.osd_message(string.format('空间生成：%s｜声场视图：%s',
        core.NAME[s.generator] or s.generator, s.overlay and '开' or '关'), 2.5)
end)
mp.register_script_message('spatial-overlay-state', function() refresh_menu() end)

-- 菜单关闭后允许下次重新打开
mp.register_script_message('uosc-menu-closed', function(name)
    if name ~= nil then menu_open = false end
end)
mp.observe_property('user-data/uosc/menu/type', 'native', function(_, v)
    if v == nil then menu_open = false end
end)

-- 开播/换轨道时把已选生成器的配置就位（不强制改解码器，交给 audio-passthrough）
mp.register_event('shutdown',function() if owned then os.remove(owned) end end)
mp.register_event('start-file', function()
    if not CAPABLE then return end
    if state.generator ~= 'off' then apply_config() end
end)
mp.register_event('file-loaded', function()
    publish()
end)

publish()
if CAPABLE and state.generator ~= 'off' then apply_config() end
