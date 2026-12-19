--[[
  gamepad-navigation.lua v1.0.0

  独立手柄映射与菜单导航。使用 mpv 自带的 input-gamepad / GAMEPAD_* 键，
  不注册强制键位，不修改 input.conf 或用户已有键位。

  入口：
    script-message-to gamepad_navigation menu
    script-message-to gamepad_navigation reload
    script-message-to gamepad_navigation press <按钮id>
    script-message-to gamepad_navigation status
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'
local options = require 'mp.options'

local SCRIPT = 'gamepad_navigation'
local STATE_PROPERTY = 'user-data/gamepad/state'

local function module_path(name)
    local source = debug.getinfo(1, 'S').source
    if source:sub(1, 1) == '@' then
        local script_file = source:sub(2)
        local script_dir = script_file:match('^(.*)[/\\][^/\\]+$')
        local config_dir = script_dir and script_dir:match('^(.*)[/\\][^/\\]+$')
        if config_dir then
            local separator = script_file:find('\\', 1, true) and '\\' or '/'
            local candidate = config_dir .. separator .. 'script-modules' .. separator .. name
            local file = io.open(candidate, 'rb')
            if file then
                file:close()
                return candidate
            end
        end
    end
    local expanded = mp.command_native({ 'expand-path', '~~/script-modules/' .. name })
    local file = io.open(expanded, 'rb')
    if file then
        file:close()
        return expanded
    end
    return mp.find_config_file('script-modules/' .. name) or expanded
end

local core_path = module_path('gamepad-navigation-core.lua')
local loaded, core = pcall(dofile, core_path)
if not loaded then
    msg.error('[gamepad-navigation] 无法加载映射核心：' .. tostring(core))
    return
end

local cfg = core.normalize({})
local capability = core.capability(false, false, false, false)
local bound = {}
local state = {
    seen = false,
    physical_presses = 0,
    repeat_presses = 0,
    virtual_presses = 0,
    ignored_events = 0,
    last_button = '',
    last_scope = '',
    last_action = '',
    last_key = '',
    last_repeatable = false,
    last_source = '',
    last_outcome = '',
}

local function read_options()
    local raw = core.defaults()
    options.read_options(raw, SCRIPT)
    return raw
end

local function read_input_gamepad()
    local ok, value = pcall(mp.get_property_native, 'input-gamepad')
    if not ok or value == nil then
        return false, false
    end
    return true, value == true
end

local function refresh_capability(try_enable)
    local present, value = read_input_gamepad()
    if try_enable and present and cfg.enabled and cfg.enable_input_gamepad and not value then
        pcall(mp.set_property_bool, 'input-gamepad', true)
        present, value = read_input_gamepad()
    end
    capability = core.capability(present, value, cfg.enabled, cfg.enable_input_gamepad)
    return capability
end

local function observe_context()
    local menu_type = mp.get_property_native('user-data/uosc/menu/type')
    local file_browser = mp.get_property_native('user-data/file_browser/open') == true
    local disc_menu = mp.get_property_native('disc-menu-active') == true
    local context = 'play'
    if type(menu_type) == 'string' and menu_type ~= '' then
        context = 'uosc-menu'
    elseif file_browser then
        context = 'file-browser'
    elseif disc_menu then
        context = 'disc-menu'
    end
    return {
        mode = context == 'play' and 'play' or 'ui',
        context = context,
        menu_type = type(menu_type) == 'string' and menu_type or '',
        file_browser = file_browser,
        disc_menu = disc_menu,
    }
end

local function copy_table(source)
    local result = {}
    for key, value in pairs(source or {}) do
        result[key] = value
    end
    return result
end

local function build_snapshot(ctx)
    return {
        version = core.VERSION,
        available = capability.available,
        enabled = capability.enabled,
        active = capability.active,
        input_gamepad = capability.input_gamepad,
        reason = capability.reason,
        enable_input_gamepad = cfg.enable_input_gamepad,
        require_focus = cfg.require_focus,
        mode = ctx.mode,
        context = ctx.context,
        menu_type = ctx.menu_type,
        file_browser = ctx.file_browser,
        disc_menu = ctx.disc_menu,
        seen = state.seen,
        physical_presses = state.physical_presses,
        repeat_presses = state.repeat_presses,
        virtual_presses = state.virtual_presses,
        ignored_events = state.ignored_events,
        last_button = state.last_button,
        last_scope = state.last_scope,
        last_action = state.last_action,
        last_key = state.last_key,
        last_repeatable = state.last_repeatable,
        last_source = state.last_source,
        last_outcome = state.last_outcome,
        player = copy_table(cfg.player),
        nav = copy_table(cfg.nav),
        conflicts = copy_table(cfg.conflicts),
    }
end

local function set_state_property(path, value)
    pcall(mp.set_property_native, path, value)
end

local function publish_state(ctx)
    ctx = ctx or observe_context()
    local snapshot = build_snapshot(ctx)
    set_state_property(STATE_PROPERTY, snapshot)
    set_state_property('user-data/gamepad/available', snapshot.available)
    set_state_property('user-data/gamepad/enabled', snapshot.enabled)
    set_state_property('user-data/gamepad/active', snapshot.active)
    set_state_property('user-data/gamepad/mode', snapshot.mode)
    set_state_property('user-data/gamepad/context', snapshot.context)
    return snapshot
end

local function clear_last()
    state.last_scope = ''
    state.last_action = ''
    state.last_key = ''
    state.last_repeatable = false
end

local function execute(action, ctx)
    if action.key ~= '' then
        if ctx.context == 'disc-menu' and action.action == 'back' then
            mp.commandv('discnav', 'prev')
            return
        end
        mp.commandv('keypress', action.key)
        return
    end
    local name = action.action
    if name == 'play_pause' then
        mp.commandv('cycle', 'pause')
    elseif name == 'back' then
        mp.commandv('set', 'fullscreen', 'no')
        mp.commandv('set', 'window-maximized', 'no')
    elseif name == 'info' then
        mp.commandv('script-binding', 'stats/display-stats-toggle')
    elseif name == 'playlist' then
        mp.commandv('script-binding', 'uosc/playlist')
    elseif name == 'prev' then
        mp.commandv('script-binding', 'uosc/prev')
    elseif name == 'next' then
        mp.commandv('script-binding', 'uosc/next')
    elseif name == 'jump_back' then
        mp.commandv('seek', '-60')
    elseif name == 'jump_forward' then
        mp.commandv('seek', '60')
    elseif name == 'seek_back' then
        mp.commandv('seek', '-10')
    elseif name == 'seek_forward' then
        mp.commandv('seek', '10')
    elseif name == 'volume_up' then
        mp.commandv('add', 'volume', '5')
        mp.commandv('script-message-to', 'uosc', 'flash-volume')
    elseif name == 'volume_down' then
        mp.commandv('add', 'volume', '-5')
        mp.commandv('script-message-to', 'uosc', 'flash-volume')
    elseif name == 'mute' then
        mp.commandv('cycle', 'mute')
    elseif name == 'fullscreen' then
        mp.commandv('cycle', 'fullscreen')
    elseif name == 'menu' then
        mp.commandv('script-binding', 'uosc/menu')
    end
end

local function dispatch(button_id, held, source, observed)
    local ctx = observed or observe_context()
    refresh_capability(false)
    state.last_button = button_id or ''
    state.last_source = source
    state.last_outcome = ''
    clear_last()
    if source == 'key' then
        if held then
            state.repeat_presses = state.repeat_presses + 1
        else
            state.seen = true
            state.physical_presses = state.physical_presses + 1
        end
    else
        state.virtual_presses = state.virtual_presses + 1
    end

    if not capability.active then
        state.ignored_events = state.ignored_events + 1
        state.last_outcome = 'ignored-inactive'
        publish_state(ctx)
        return nil
    end
    if source == 'key' and cfg.require_focus and mp.get_property_native('focused') == false then
        state.ignored_events = state.ignored_events + 1
        state.last_outcome = 'ignored-focus'
        publish_state(ctx)
        return nil
    end

    local action = core.resolve(cfg, button_id, {
        mode = ctx.mode,
        context = ctx.context,
        active = true,
    }, held)
    if not action then
        if held then
            state.last_outcome = 'ignored-repeat'
        else
            state.last_outcome = 'unmapped'
            state.ignored_events = state.ignored_events + 1
        end
        publish_state(ctx)
        return nil
    end

    state.last_scope = action.scope
    state.last_action = action.action
    state.last_key = action.key
    state.last_repeatable = action.repeatable
    state.last_outcome = 'executed'
    publish_state(ctx)
    execute(action, ctx)
    publish_state()
    return action
end

local function bind_keys()
    for _, name in ipairs(bound) do
        pcall(mp.remove_key_binding, name)
    end
    bound = {}
    if not capability.active then
        return
    end
    for _, button in ipairs(core.BUTTONS) do
        local button_id = button.id
        local name = 'gamepad-' .. button_id
        mp.add_key_binding(button.key, name, function(event)
            local event_name = type(event) == 'table' and event.event or ''
            if event_name == 'repeat' then
                dispatch(button_id, true, 'key')
            elseif event_name == 'down' or event_name == 'press' then
                dispatch(button_id, false, 'key')
            end
        end, { complex = true, repeatable = true })
        bound[#bound + 1] = name
    end
end

local function apply(reason)
    cfg = core.normalize(read_options())
    for _, conflict in ipairs(cfg.conflicts) do
        msg.warn('[gamepad-navigation] 映射冲突，后项已停用：' .. conflict)
    end
    refresh_capability(true)
    bind_keys()
    local snapshot = publish_state()
    msg.info(string.format('[gamepad-navigation] %s：可用=%s 启用=%s 模式=%s 原因=%s',
        tostring(reason or 'apply'), tostring(snapshot.available), tostring(snapshot.active),
        snapshot.mode, snapshot.reason))
end

local function mapping_items(actions, mapping)
    local items = {}
    for _, action in ipairs(actions) do
        local button_id = mapping[action.id] or ''
        items[#items + 1] = {
            title = action.label,
            hint = button_id ~= '' and (core.BUTTON_LABEL[button_id] or button_id) or '未绑定',
            selectable = false,
            muted = true,
        }
    end
    return items
end

local function open_menu()
    local ctx = observe_context()
    local snapshot = publish_state(ctx)
    local availability = snapshot.available and (snapshot.active and '已启用' or '已停用')
        or '核心不支持'
    local items = {
        {
            title = '内核与运行状态',
            hint = availability .. ' · ' .. snapshot.reason,
            icon = snapshot.active and 'gamepad' or 'gamepad_off',
            selectable = false,
            separator = true,
        },
        {
            title = '当前上下文',
            hint = snapshot.context == 'play' and '播放画面'
                or snapshot.context == 'uosc-menu' and 'uosc 菜单'
                or snapshot.context == 'file-browser' and '文件浏览器'
                or snapshot.context == 'disc-menu' and '光盘菜单'
                or snapshot.context,
            selectable = false,
            muted = true,
        },
        {
            title = '播放画面映射',
            hint = 'A/B 确认与返回在菜单内自动切换',
            items = mapping_items(core.PLAYER_ACTIONS, snapshot.player),
        },
        {
            title = '菜单导航映射',
            hint = '方向键和摇杆方向固定用于移动',
            items = mapping_items(core.NAV_ACTIONS, snapshot.nav),
        },
        {
            title = '重新读取配置',
            hint = 'reload',
            icon = 'refresh',
            value = { 'script-message-to', SCRIPT, 'reload' },
            separator = true,
        },
    }
    local payload = {
        type = SCRIPT,
        title = '手柄导航',
        items = items,
        footnote = '菜单内：方向移动，A 确认，B 返回，Start 关闭；播放画面：A 播放/暂停。',
    }
    mp.commandv('script-message-to', 'uosc', 'open-menu', utils.format_json(payload))
end

mp.register_script_message('menu', open_menu)
mp.register_script_message('open', open_menu)
mp.register_script_message('reload', function()
    apply('reload')
end)
mp.register_script_message('press', function(button_id)
    dispatch(tostring(button_id or ''):lower(), false, 'virtual')
end)
mp.register_script_message('status', function()
    local snapshot = publish_state()
    local summary
    if not snapshot.available then
        summary = '手柄导航：当前核心不支持 input-gamepad'
    elseif not snapshot.active then
        summary = '手柄导航：已停用（' .. snapshot.reason .. '）'
    else
        summary = string.format('手柄导航：已启用 · %s · %s',
            snapshot.mode == 'ui' and '菜单模式' or '播放模式',
            snapshot.seen and '已收到手柄输入' or '等待手柄输入')
    end
    mp.osd_message(summary, 2.5)
end)

for _, property in ipairs({
    'user-data/uosc/menu/type',
    'user-data/file_browser/open',
    'disc-menu-active',
}) do
    mp.observe_property(property, 'native', function()
        publish_state()
    end)
end

apply('startup')
