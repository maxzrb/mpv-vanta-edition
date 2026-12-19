--[[
  * bluray-titles-menu.lua - 光盘完整菜单：标题/版本、导航、区码、最短时长
  *
  * 统一入口：  script-message-to bluray-titles-menu menu
  * 合并了杳知 bluray-titles-menu / disc-menu 的标题切换与 discnav 导航，以及
  * 视界 vision.lua DISC 菜单（6512 行）的区码/最短时长/跳过限制/视角等设置，
  * 只走单核心真实支持的接口：discnav 命令 + edition-list/current-edition +
  * bluray-region / dvd-region / bluray-min-title-length / bluray-uo-restriction /
  * disc-menu / bluray-angle。没有 discnav 或选项时对应项自动隐藏。
  *
  * 不修改任何共享菜单/加载器；不写生产配置。按键导航只在“光盘菜单确实显示中”
  * 时临时接管方向键/回车/左键，菜单消失立即还原，可在脚本配置里关闭。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'
local options = require 'mp.options'

local o = {
    title_format = 'full',        -- full | index
    osd_feedback = true,
    slow_feedback_delay = 3,
    slow_feedback_timeout = 12,
    auto_navigate_keys = true,    -- 仅在 disc-menu-active 且无 uosc 菜单时接管方向键/回车/左键
    module_dir = '',
}
options.read_options(o, 'bluray_titles_menu')

-- 模块目录：显式选项 > 脚本所在目录 > ~~/script-modules
local MOD_DIR
do
    local explicit = (o.module_dir ~= '' and o.module_dir) or mp.get_opt('bluray_module_dir')
    if explicit and explicit ~= '' then
        MOD_DIR = explicit
    else
        local dir
        for lvl = 1, 12 do
            local ok, info = pcall(debug.getinfo, lvl, 'S')
            if ok and info and type(info.source) == 'string' and info.source:sub(1, 1) == '@' then
                local p = info.source:sub(2)
                dir = p:match('^(.*)[/\\][^/\\]+$')
                if dir and dir ~= '' then break end
            end
        end
        if dir and dir ~= '' then
            MOD_DIR = (dir:gsub('[/\\]scripts$', '')) .. '/script-modules'
        else
            MOD_DIR = mp.command_native({ 'expand-path', '~~/script-modules' }) or 'portable_config/script-modules'
        end
    end
end
local function load_module(name)
    local ok, mod = pcall(dofile, utils.join_path(MOD_DIR, name))
    if not ok then error('无法加载模块 ' .. name .. ': ' .. tostring(mod)) end
    return mod
end
local core = load_module('bluray-disc-core.lua')
local menu_builder = load_module('bluray-disc-menu.lua')

local SCRIPT = mp.get_script_name()
local MENU_TYPE = 'bluray_titles_menu'
local open_menu
local menu_open_type

---------------------------------------------------------------- 能力探测

local function has_command(name)
    for _, c in ipairs(mp.get_property_native('command-list') or {}) do
        if type(c) == 'table' and c.name == name then return true end
    end
    return false
end

local function opt_exists(name)
    return mp.get_property_native('option-info/' .. name) ~= nil
end

local caps = {
    discnav = has_command('discnav'),
    editions = true,
    region = opt_exists('bluray-region') and opt_exists('dvd-region'),
    min_length = opt_exists('bluray-min-title-length'),
    uo = opt_exists('bluray-uo-restriction'),
    disc_menu = opt_exists('disc-menu'),
    angle = opt_exists('bluray-angle'),
}

local function check_bdj_ready()
    local candidates_jvm = {
        mp.command_native({ 'expand-path', '~~exe_dir/java/bin/server/jvm.dll' }),
        mp.command_native({ 'expand-path', '~~exe_dir/../runtime/jre/bin/server/jvm.dll' }),
        mp.command_native({ 'expand-path', '~~/../runtime/jre/bin/server/jvm.dll' }),
    }
    local has_jvm = false
    for _, p in ipairs(candidates_jvm) do
        local info = p and utils.file_info(p)
        if info and not info.is_dir then has_jvm = true break end
    end
    if not has_jvm then return false end
    local jar = mp.command_native({ 'expand-path', '~~exe_dir/../runtime/libbluray-j2se-1.5.1.jar' })
    local info = jar and utils.file_info(jar)
    return info ~= nil and not info.is_dir
end
local bdj_ready = check_bdj_ready()

---------------------------------------------------------------- 状态采集

local last_target = ''
local disc_session_loaded = false

local function current_kind()
    return core.classify_source(
        mp.get_property('path') or '',
        mp.get_property('stream-open-filename') or '',
        mp.get_property('demuxer') or '')
end

local function compute_target()
    local dev = mp.get_property('bluray-device', '') or ''
    if dev == '' then dev = mp.get_property('options/bluray-device', '') or '' end
    if dev ~= '' then return dev end
    local dvd = mp.get_property('dvd-device', '') or ''
    if dvd == '' then dvd = mp.get_property('options/dvd-device', '') or '' end
    if dvd ~= '' then return dvd end
    local src = mp.get_property('stream-open-filename', '') or ''
    if src ~= '' and not src:match('^bd://') and not src:match('^dvd://') then return src end
    local path = mp.get_property('path', '') or ''
    if path ~= '' and not path:match('^bd://') and not path:match('^dvd://') then return path end
    return ''
end

local function gather_state()
    local kind = current_kind()
    local disc = core.is_disc(kind)
    local minlen = tonumber(mp.get_property('options/bluray-min-title-length')) or 0
    local titles = core.parse_editions(mp.get_property_native('edition-list'))
    local filtered = core.filter_min_duration(titles, minlen)
    return {
        script = SCRIPT,
        title_format = o.title_format,
        supported = caps.discnav,
        disc = disc,
        source_kind = kind,
        menu_active = mp.get_property_native('disc-menu-active') == true,
        auto_menu = (mp.get_property('options/disc-menu') == 'yes'),
        editions = filtered,
        all_count = #titles,
        current_edition = mp.get_property_native('current-edition'),
        min_length = minlen,
        region = mp.get_property('options/bluray-region') or 'auto',
        dvd_region = mp.get_property('options/dvd-region') or 'auto',
        uo = mp.get_property('options/bluray-uo-restriction') or 'auto',
        angle = mp.get_property_number('bluray-angle') or 1,
        angle_count = 0,
        bdj_ready = bdj_ready,
        caps = caps,
    }
end

local function publish(state, extra)
    state = state or gather_state()
    extra = extra or {}
    local editions = {}
    for _, t in ipairs(state.editions or {}) do
        editions[#editions + 1] = {
            id = t.id, ordinal = t.ordinal, title = t.title,
            duration = t.duration_text, playlist = t.playlist,
        }
    end
    pcall(mp.set_property_native, 'user-data/bluray-titles-menu/state', {
        active = state.disc, source_kind = state.source_kind, supported = state.supported,
        count = #editions, current_id = tonumber(state.current_edition) or -1,
        editions = editions,
        region = state.region, dvd_region = state.dvd_region, min_length = state.min_length,
        uo = state.uo, disc_menu = state.auto_menu and 'yes' or 'no', bdj_ready = bdj_ready,
        menu_active = state.menu_active,
        capabilities = caps,
        switch_state = extra.switch_state or 'idle',
        switch_target_id = extra.switch_target_id or -1,
        last_action = extra.last_action or '',
        last_nav = extra.last_nav or '',
        time = os.date('%Y-%m-%d %H:%M:%S'),
    })
    pcall(mp.set_property_bool, 'user-data/bluray-titles-menu/active', state.disc)
    pcall(mp.set_property_number, 'user-data/bluray-titles-menu/count', #editions)
    pcall(mp.set_property_number, 'user-data/bluray-titles-menu/current-id',
        tonumber(state.current_edition) or -1)
end

---------------------------------------------------------------- 标题切换（失败/缓慢反馈）

local pending = nil
local health_timer, slow_timer, timeout_timer = nil, nil, nil
local last_extra = { switch_state = 'idle', switch_target_id = -1, last_action = '', last_nav = '' }

local function stop(t) if t then t:kill() end end

local function publish_switch(state, id, action, nav)
    last_extra.switch_state = state or last_extra.switch_state
    last_extra.switch_target_id = tonumber(id) or last_extra.switch_target_id
    if action then last_extra.last_action = action end
    if nav then last_extra.last_nav = nav end
    publish(nil, last_extra)
end

local function clear_switch(state)
    stop(health_timer); stop(slow_timer); stop(timeout_timer)
    health_timer, slow_timer, timeout_timer = nil, nil, nil
    pending = nil
    publish_switch(state or 'idle', -1)
end

local function switch_label(title)
    return title.has_ordinal and string.format('标题 %02d', title.ordinal) or title.title
end

local function find_title(id)
    for _, t in ipairs(core.parse_editions(mp.get_property_native('edition-list'))) do
        if t.id == id then return t end
    end
end

local function begin_switch(title)
    clear_switch('switching')
    pending = { id = title.id, label = switch_label(title), confirmed = false, last_pos = nil }
    publish_switch('switching', title.id)
    if o.osd_feedback then
        mp.osd_message('正在切换到 ' .. pending.label .. '…', math.max(2, tonumber(o.slow_feedback_delay) or 3))
    end
    local expected = pending
    slow_timer = mp.add_timeout(math.max(1, tonumber(o.slow_feedback_delay) or 3), function()
        if pending ~= expected then return end
        if o.osd_feedback then
            mp.osd_message((pending.confirmed and '已选定' or '正在切换到') .. pending.label .. '，原盘画面读取中…', 6)
        end
    end)
    timeout_timer = mp.add_timeout(math.max(4, tonumber(o.slow_feedback_timeout) or 12), function()
        if pending ~= expected then return end
        publish_switch('slow', expected.id)
        msg.warn('[bluray-titles-menu] ' .. expected.label .. ' 已请求，尚未确认播放恢复')
        if o.osd_feedback then mp.osd_message(expected.label .. ' 读取较慢 · 请稍候，也可重新选择标题', 7) end
    end)
    health_timer = mp.add_periodic_timer(0.25, function()
        local p = pending
        if not p then return end
        if tonumber(mp.get_property_native('current-edition')) ~= p.id
            or mp.get_property_native('seeking')
            or mp.get_property_native('eof-reached')
            or mp.get_property_native('idle-active')
            or mp.get_property_native('paused-for-cache') then return end
        local pos = mp.get_property_number('time-pos')
        if not pos then return end
        local paused = mp.get_property_native('pause')
        if not paused then
            local progressed = p.last_pos and pos > p.last_pos + 0.05
            p.last_pos = pos
            if not progressed then return end
        end
        clear_switch('ready')
        msg.info('[bluray-titles-menu] ' .. p.label .. ' 已' .. (paused and '就绪（暂停）' or '开始播放'))
        if o.osd_feedback then
            mp.osd_message(p.label .. (paused and ' 已就绪（暂停）' or ' 已开始播放'), 2)
        end
    end)
end

local function switch_title(id)
    id = tonumber(id)
    if not id then return end
    if not core.is_disc(current_kind()) then publish_switch('idle', -1, 'select-title'); return end
    local title = find_title(id)
    if not title then
        mp.osd_message('该蓝光标题已不可用', 3)
        publish_switch('failed', id, 'select-title')
        return
    end
    if tonumber(mp.get_property_native('current-edition')) == id then
        clear_switch('ready')
        if o.osd_feedback then mp.osd_message('当前已是 ' .. switch_label(title), 2) end
        return
    end
    begin_switch(title)
    publish_switch('switching', id, 'select-title')
    local ok, res, err = pcall(mp.commandv, 'set', 'edition', tostring(id))
    local failed = (not ok) or (res == false) or (res == nil and err ~= nil)
    if failed then
        clear_switch('failed')
        msg.error('[bluray-titles-menu] 原生标题切换失败：' .. tostring((not ok) and res or err or '未知错误'))
        if o.osd_feedback then mp.osd_message(switch_label(title) .. ' 切换失败', 4) end
    end
end

---------------------------------------------------------------- 导航

local function nav(action, expected_path)
    if expected_path and expected_path ~= '' and expected_path ~= mp.get_property('path') then return end
    if not core.is_disc(current_kind()) then
        if o.osd_feedback then mp.osd_message('没有在播放光盘（ISO / BDMV / VIDEO_TS）', 3) end
        publish_switch(nil, nil, 'nav:' .. tostring(action), 'unavailable')
        return
    end
    if not caps.discnav then
        if o.osd_feedback then mp.osd_message('当前核心未包含光盘菜单导航（discnav）', 3) end
        publish_switch(nil, nil, 'nav:' .. tostring(action), 'unsupported')
        return
    end
    local main_menu = (action == 'menu' or action == 'title-menu')
    local menu_active = mp.get_property_native('disc-menu-active') == true
    -- 方向键/选择仅在菜单确实显示时发送；主/弹出菜单允许在正片播放中请求
    if not main_menu and action ~= 'popup' and not menu_active then
        if o.osd_feedback then mp.osd_message('光盘菜单未显示，方向/选择导航暂不发送', 2) end
        publish_switch(nil, nil, 'nav:' .. tostring(action), 'inactive')
        return
    end
    local ok, ret = pcall(mp.commandv, 'discnav', action)
    local success = ok and ret ~= false
    if not success and (main_menu or action == 'popup') then
        if o.osd_feedback then mp.osd_message('当前标题无法打开这张光盘的菜单，可尝试重新打开并进入菜单', 4) end
    end
    publish_switch(nil, nil, 'nav:' .. tostring(action), success and 'ok' or 'failed')
end

---------------------------------------------------------------- 设置循环

local OPTION_OF = {
    region = 'bluray-region', dvd_region = 'dvd-region',
    min_length = 'bluray-min-title-length', uo = 'bluray-uo-restriction',
    disc_menu = 'disc-menu',
}

local function option_value(name)
    if name == 'disc_menu' then return mp.get_property('options/disc-menu') == 'yes' and 'yes' or 'no' end
    return tostring(mp.get_property('options/' .. OPTION_OF[name]) or '')
end

local function set_option(name, value)
    local opt = OPTION_OF[name]
    if not opt then return false end
    local ok = pcall(mp.set_property, 'options/' .. opt, tostring(value))
    return ok
end

local REOPEN_HINT = {
    region = '下次打开原盘生效，可直接用“重新打开并进入菜单”',
    dvd_region = '下次打开原盘生效',
    min_length = '下次打开原盘生效（标题列表在打开时枚举）',
    uo = '下一次进入菜单生效',
    disc_menu = '下次打开原盘生效',
}

local function cycle(name)
    local list = menu_builder.choices[name]
    if not list then return end
    local cur = option_value(name)
    local idx = 1
    for i, v in ipairs(list) do if tostring(v) == cur then idx = i break end end
    local nxt = list[(idx % #list) + 1]
    if not set_option(name, nxt) then
        mp.osd_message('当前核心不支持该设置', 3)
        return
    end
    local label
    if name == 'region' then label = '蓝光区码：' .. menu_builder.region_label(nxt)
    elseif name == 'dvd_region' then label = 'DVD 区码：' .. menu_builder.dvd_region_label(nxt)
    elseif name == 'min_length' then label = '隐藏短标题：' .. menu_builder.min_length_label(nxt)
    elseif name == 'uo' then label = '跳过限制：' .. menu_builder.uo_label(nxt)
    elseif name == 'disc_menu' then label = '打开原盘时：' .. menu_builder.disc_menu_label(nxt) end
    if o.osd_feedback then
        mp.osd_message((label or name) .. ((REOPEN_HINT[name] and ('\n' .. REOPEN_HINT[name])) or ''), 3)
    end
    publish_switch(nil, nil, 'cycle:' .. name)
    -- 自动打开的原盘模式下，刷新菜单高亮
    if menu_open_type == MENU_TYPE then open_menu() end
end

local function cycle_angle()
    local cur = mp.get_property_number('bluray-angle') or 1
    pcall(mp.commandv, 'cycle', 'angle')
    local now = mp.get_property_number('bluray-angle') or cur
    if o.osd_feedback then mp.osd_message(string.format('视角 %d', now), 2) end
    publish_switch(nil, nil, 'cycle-angle')
end

---------------------------------------------------------------- 重新打开

local function reopen(mode, region)
    if last_target == '' then last_target = compute_target() end
    if last_target == '' then
        mp.osd_message('没有记住原盘路径，无法重新打开', 4)
        return
    end
    if mode == 'menu' then
        pcall(mp.set_property, 'options/disc-menu', 'yes')
    elseif mode == 'main' then
        pcall(mp.set_property, 'options/disc-menu', 'no')
    end
    if region and region ~= '' then
        pcall(mp.set_property, 'options/bluray-region', region)
    elseif (mp.get_property('options/bluray-region') or 'auto') == 'auto' then
        pcall(mp.set_property, 'options/bluray-region', core.resolve_region(last_target))
    end
    pcall(mp.commandv, 'script-message-to', 'uosc', 'close-menu', MENU_TYPE)
    if o.osd_feedback then mp.osd_message('正在重新打开原盘' .. (mode == 'menu' and '并进入菜单' or '') .. '…', 3) end
    publish_switch(nil, nil, 'reopen:' .. tostring(mode) .. (region and (':' .. region) or ''))
    mp.commandv('loadfile', last_target, 'replace')
end

---------------------------------------------------------------- uosc 菜单

open_menu = function()
    local state = gather_state()
    local payload = menu_builder.build(state)
    publish(state, last_extra)
    local json = utils.format_json(payload)
    local current_type = mp.get_property_native('user-data/uosc/menu/type')
    if current_type == MENU_TYPE then
        mp.commandv('script-message-to', 'uosc', 'update-menu', json)
    else
        mp.commandv('script-message-to', 'uosc', 'open-menu', json)
    end
    menu_open_type = MENU_TYPE
end

---------------------------------------------------------------- 缩略的状态显示

local function status_osd()
    local state = gather_state()
    local parts = {}
    parts[#parts + 1] = state.disc and ('光盘：' .. state.source_kind) or '未打开光盘'
    if state.disc then
        parts[#parts + 1] = string.format('标题 %d / 当前 %s', #state.editions, tostring(state.current_edition or '-'))
        parts[#parts + 1] = '区 ' .. menu_builder.region_label(state.region)
        parts[#parts + 1] = '最短 ' .. menu_builder.min_length_label(state.min_length)
        parts[#parts + 1] = caps.discnav and '导航可用' or '无 discnav'
    end
    parts[#parts + 1] = bdj_ready and 'BD-J 就绪' or 'BD-J 无 Java'
    mp.osd_message('光盘菜单：' .. table.concat(parts, ' · '), 4)
end

---------------------------------------------------------------- 自动按键接管（仅菜单显示时）

local nav_keys_installed = false
local MOUSE_INSTALLED = false

local function remove_nav_keys()
    if not nav_keys_installed and not MOUSE_INSTALLED then return end
    for _, key in ipairs({ 'UP', 'DOWN', 'LEFT', 'RIGHT', 'KP_UP', 'KP_DOWN', 'KP_LEFT', 'KP_RIGHT',
        'ENTER', 'KP_ENTER', 'HOME', 'KP_HOME', 'MBTN_LEFT' }) do
        mp.remove_key_binding('bdtm-' .. key)
    end
    nav_keys_installed, MOUSE_INSTALLED = false, false
end

local function nav_key_handler(action)
    return function()
        if mp.get_property_native('disc-menu-active') ~= true then return end
        if mp.get_property_native('user-data/uosc/menu/type') ~= nil then return end
        mp.commandv('discnav', action)
    end
end

local function install_nav_keys()
    if nav_keys_installed then return end
    local map = {
        UP = 'up', DOWN = 'down', LEFT = 'left', RIGHT = 'right',
        KP_UP = 'up', KP_DOWN = 'down', KP_LEFT = 'left', KP_RIGHT = 'right',
        ENTER = 'select', KP_ENTER = 'select', HOME = 'menu', KP_HOME = 'menu',
    }
    for key, action in pairs(map) do
        mp.add_forced_key_binding(key, 'bdtm-' .. key, nav_key_handler(action), { repeatable = (action ~= 'select' and action ~= 'menu') })
    end
    mp.add_forced_key_binding('MBTN_LEFT', 'bdtm-MBTN_LEFT', function()
        if mp.get_property_native('disc-menu-active') == true
            and mp.get_property_native('user-data/uosc/menu/type') == nil then
            mp.commandv('discnav', 'mouse-click')
        end
    end)
    nav_keys_installed, MOUSE_INSTALLED = true, true
end

local function update_nav_keys()
    local should = o.auto_navigate_keys
        and core.is_disc(current_kind())
        and mp.get_property_native('disc-menu-active') == true
        and mp.get_property_native('user-data/uosc/menu/type') == nil
        and caps.discnav
    if should then install_nav_keys() else remove_nav_keys() end
end

---------------------------------------------------------------- 事件 / 消息

mp.register_event('start-file', function()
    clear_switch('idle')
    disc_session_loaded = false
    publish_switch('idle', -1)
end)
mp.register_event('file-loaded', function()
    last_target = compute_target()
    disc_session_loaded = core.is_disc(current_kind())
    publish_switch('idle', -1)
    update_nav_keys()
end)
mp.register_event('end-file', function()
    disc_session_loaded = false
    clear_switch('idle')
    remove_nav_keys()
    publish_switch('idle', -1)
end)

mp.observe_property('current-edition', 'native', function()
    if pending and tonumber(mp.get_property_native('current-edition')) == pending.id and not pending.confirmed then
        pending.confirmed = true
        publish_switch('confirmed', pending.id)
    end
    publish_switch(nil, nil)
end)
mp.observe_property('edition-list', 'native', function() publish_switch(nil, nil) end)
mp.observe_property('disc-menu-active', 'bool', function() update_nav_keys(); publish_switch(nil, nil) end)
mp.observe_property('user-data/uosc/menu/type', 'native', function() update_nav_keys() end)

-- 统一入口 + 各类动作
mp.register_script_message('menu', open_menu)
mp.register_script_message('open', open_menu)
mp.register_script_message('status', status_osd)
mp.register_script_message('select-title', function(id) switch_title(id) end)
mp.register_script_message('nav', function(action, expected_path) nav(action, expected_path) end)
mp.register_script_message('nav-up', function(p) nav('up', p) end)
mp.register_script_message('nav-down', function(p) nav('down', p) end)
mp.register_script_message('nav-left', function(p) nav('left', p) end)
mp.register_script_message('nav-right', function(p) nav('right', p) end)
mp.register_script_message('nav-select', function(p) nav('select', p) end)
mp.register_script_message('cycle', function(name) cycle(name) end)
mp.register_script_message('cycle-angle', cycle_angle)
mp.register_script_message('set-region', function(r) if set_option('region', r) then publish_switch(nil, nil, 'set-region:' .. tostring(r)) end end)
mp.register_script_message('set-dvd-region', function(r) if set_option('dvd_region', r) then publish_switch(nil, nil, 'set-dvd-region:' .. tostring(r)) end end)
mp.register_script_message('set-min-length', function(v) if set_option('min_length', v) then publish_switch(nil, nil, 'set-min-length:' .. tostring(v)) end end)
mp.register_script_message('set-uo', function(v) if set_option('uo', v) then publish_switch(nil, nil, 'set-uo:' .. tostring(v)) end end)
mp.register_script_message('set-disc-menu', function(v) if set_option('disc_menu', v) then publish_switch(nil, nil, 'set-disc-menu:' .. tostring(v)) end end)
mp.register_script_message('reopen', function(mode) reopen(mode) end)
mp.register_script_message('reopen-region', function(region) reopen('menu', region) end)

-- menu-event 兼容（若 uosc 以 callback 方式回传 activate）
mp.register_script_message('menu-event', function(json)
    local event = utils.parse_json(json)
    if type(event) ~= 'table' or event.type ~= 'activate' then return end
    local value = event.value
    if type(value) == 'table' then value = value[#value] end
    value = tostring(value or '')
    if value:match('^%d+$') then switch_title(value) end
end)

-- 命名绑定：不指定按键，不抢占全局键位
mp.add_key_binding(nil, 'menu', open_menu)
mp.add_key_binding(nil, 'open', open_menu)
mp.add_key_binding(nil, 'title-menu', function() nav('title-menu') end)
mp.add_key_binding(nil, 'popup', function() nav('popup') end)
mp.add_key_binding(nil, 'root', function() nav('menu') end)
mp.add_key_binding(nil, 'prev', function() nav('prev') end)
mp.add_key_binding(nil, 'status', status_osd)

publish_switch('idle', -1)
msg.info('[bluray-titles-menu] 已加载：discnav=' .. tostring(caps.discnav)
    .. ' region=' .. tostring(caps.region) .. ' min-length=' .. tostring(caps.min_length)
    .. ' bdj=' .. tostring(bdj_ready))
