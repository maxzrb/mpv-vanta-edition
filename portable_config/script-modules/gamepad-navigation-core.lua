-- 手柄映射与模式切换的纯逻辑，不直接依赖 mp 全局对象。
local M = {}

M.VERSION = '1.0.0'

-- 与 mpv 的 input/keycodes.c 中 GAMEPAD_* 名称保持一致。
M.BUTTONS = {
    { id = 'a', key = 'GAMEPAD_ACTION_DOWN', label = 'A' },
    { id = 'b', key = 'GAMEPAD_ACTION_RIGHT', label = 'B' },
    { id = 'x', key = 'GAMEPAD_ACTION_LEFT', label = 'X' },
    { id = 'y', key = 'GAMEPAD_ACTION_UP', label = 'Y' },
    { id = 'lb', key = 'GAMEPAD_LEFT_SHOULDER', label = 'LB' },
    { id = 'rb', key = 'GAMEPAD_RIGHT_SHOULDER', label = 'RB' },
    { id = 'lt', key = 'GAMEPAD_LEFT_TRIGGER', label = 'LT' },
    { id = 'rt', key = 'GAMEPAD_RIGHT_TRIGGER', label = 'RT' },
    { id = 'back', key = 'GAMEPAD_BACK', label = '返回键' },
    { id = 'start', key = 'GAMEPAD_START', label = '开始键' },
    { id = 'ls', key = 'GAMEPAD_LEFT_STICK', label = '左摇杆按下' },
    { id = 'rs', key = 'GAMEPAD_RIGHT_STICK', label = '右摇杆按下' },
    { id = 'dpad_up', key = 'GAMEPAD_DPAD_UP', label = '方向键上' },
    { id = 'dpad_down', key = 'GAMEPAD_DPAD_DOWN', label = '方向键下' },
    { id = 'dpad_left', key = 'GAMEPAD_DPAD_LEFT', label = '方向键左' },
    { id = 'dpad_right', key = 'GAMEPAD_DPAD_RIGHT', label = '方向键右' },
    { id = 'lstick_up', key = 'GAMEPAD_LEFT_STICK_UP', label = '左摇杆上', stick = 'dpad_up' },
    { id = 'lstick_down', key = 'GAMEPAD_LEFT_STICK_DOWN', label = '左摇杆下', stick = 'dpad_down' },
    { id = 'lstick_left', key = 'GAMEPAD_LEFT_STICK_LEFT', label = '左摇杆左', stick = 'dpad_left' },
    { id = 'lstick_right', key = 'GAMEPAD_LEFT_STICK_RIGHT', label = '左摇杆右', stick = 'dpad_right' },
    { id = 'rstick_up', key = 'GAMEPAD_RIGHT_STICK_UP', label = '右摇杆上', stick = 'dpad_up' },
    { id = 'rstick_down', key = 'GAMEPAD_RIGHT_STICK_DOWN', label = '右摇杆下', stick = 'dpad_down' },
    { id = 'rstick_left', key = 'GAMEPAD_RIGHT_STICK_LEFT', label = '右摇杆左', stick = 'dpad_left' },
    { id = 'rstick_right', key = 'GAMEPAD_RIGHT_STICK_RIGHT', label = '右摇杆右', stick = 'dpad_right' },
}

M.PLAYER_ACTIONS = {
    { id = 'play_pause', label = '播放/暂停', default = 'a' },
    { id = 'back', label = '退出全屏/最大化', default = 'b' },
    { id = 'info', label = '统计信息', default = 'x' },
    { id = 'playlist', label = '播放列表', default = 'y' },
    { id = 'prev', label = '上一个文件', default = 'lb' },
    { id = 'next', label = '下一个文件', default = 'rb' },
    { id = 'jump_back', label = '后退 60 秒', default = 'lt' },
    { id = 'jump_forward', label = '前进 60 秒', default = 'rt' },
    { id = 'fullscreen', label = '全屏', default = 'back' },
    { id = 'menu', label = '主菜单', default = 'start' },
    { id = 'seek_back', label = '后退 10 秒', default = 'dpad_left' },
    { id = 'seek_forward', label = '前进 10 秒', default = 'dpad_right' },
    { id = 'volume_up', label = '音量加', default = 'dpad_up' },
    { id = 'volume_down', label = '音量减', default = 'dpad_down' },
    { id = 'mute', label = '静音', default = 'rs' },
}

M.NAV_ACTIONS = {
    { id = 'confirm', label = '确认', default = 'a' },
    { id = 'back', label = '返回', default = 'b' },
    { id = 'tab_prev', label = '上一项操作', default = 'lb' },
    { id = 'tab_next', label = '下一项操作', default = 'rb' },
    { id = 'page_up', label = '上一页', default = 'lt' },
    { id = 'page_down', label = '下一页', default = 'rt' },
    { id = 'search', label = '搜索', default = 'y' },
    { id = 'context', label = '循环操作', default = 'x' },
}

M.REPEAT_ACTIONS = {
    seek_back = true,
    seek_forward = true,
    jump_back = true,
    jump_forward = true,
    volume_up = true,
    volume_down = true,
}

M.REPEAT_NAV = {
    page_up = true,
    page_down = true,
}

local DIRECTION_KEY = {
    dpad_up = 'UP',
    dpad_down = 'DOWN',
    dpad_left = 'LEFT',
    dpad_right = 'RIGHT',
}

local NAV_KEY = {
    confirm = 'ENTER',
    back = 'ESC',
    tab_prev = 'SHIFT+TAB',
    tab_next = 'TAB',
    page_up = 'PGUP',
    page_down = 'PGDWN',
    search = '/',
    context = 'TAB',
}

local NAV_OPTIONS = {
    confirm = 'nav_confirm',
    back = 'nav_back',
    tab_prev = 'nav_tab_prev',
    tab_next = 'nav_tab_next',
    page_up = 'nav_page_up',
    page_down = 'nav_page_down',
    search = 'nav_search',
    context = 'nav_context',
}

local BY_ID, BY_KEY, ACTION_LABEL, BUTTON_LABEL = {}, {}, {}, {}
for _, button in ipairs(M.BUTTONS) do
    BY_ID[button.id] = button
    BY_KEY[button.key] = button
    BUTTON_LABEL[button.id] = button.label
end
for _, action in ipairs(M.PLAYER_ACTIONS) do
    ACTION_LABEL['player.' .. action.id] = action.label
end
for _, action in ipairs(M.NAV_ACTIONS) do
    ACTION_LABEL['ui.' .. action.id] = action.label
end
M.BY_ID = BY_ID
M.BY_KEY = BY_KEY
M.BUTTON_LABEL = BUTTON_LABEL
M.ACTION_LABEL = ACTION_LABEL

local function parse_boolean(value, fallback)
    if type(value) == 'boolean' then
        return value
    end
    if type(value) == 'number' then
        return value ~= 0
    end
    if type(value) ~= 'string' then
        return fallback
    end
    local normalized = value:lower():gsub('^%s+', ''):gsub('%s+$', '')
    if normalized == 'yes' or normalized == 'true' or normalized == 'on' or normalized == '1' then
        return true
    end
    if normalized == 'no' or normalized == 'false' or normalized == 'off' or normalized == '0' then
        return false
    end
    return fallback
end

local function normalize_button(group, value)
    if value == nil then
        return nil
    end
    local normalized = tostring(value):lower():gsub('^%s+', ''):gsub('%s+$', '')
    if normalized == '' or normalized == 'none' or normalized == 'off' or normalized == 'disabled' then
        return ''
    end
    local button = BY_ID[normalized]
    if not button or button.stick then
        return ''
    end
    if group == 'ui' and DIRECTION_KEY[normalized] then
        return ''
    end
    return normalized
end

function M.bindable(group, button_id)
    local button = BY_ID[button_id]
    if not button or button.stick then
        return false
    end
    if group == 'ui' then
        return DIRECTION_KEY[button_id] == nil
    end
    return group == 'player'
end

function M.defaults()
    local options = {
        enabled = true,
        enable_input_gamepad = true,
        require_focus = true,
    }
    for _, action in ipairs(M.PLAYER_ACTIONS) do
        options[action.id] = action.default
    end
    for _, action in ipairs(M.NAV_ACTIONS) do
        options[NAV_OPTIONS[action.id]] = action.default
    end
    return options
end

local function compile_group(raw, defaults, actions, group, option_for)
    local mapping, claimed, conflicts = {}, {}, {}
    for _, action in ipairs(actions) do
        local option_name = option_for and option_for(action.id) or action.id
        local value = raw[option_name]
        if value == nil then
            value = defaults[option_name]
        end
        local button_id = normalize_button(group, value)
        if not button_id then
            button_id = normalize_button(group, action.default)
        end
        if button_id ~= '' then
            if claimed[button_id] then
                conflicts[#conflicts + 1] = action.id .. '=' .. button_id
                button_id = ''
            else
                claimed[button_id] = action.id
            end
        end
        mapping[action.id] = button_id
    end
    return mapping, conflicts
end

function M.normalize(raw)
    raw = type(raw) == 'table' and raw or {}
    local defaults = M.defaults()
    local player, player_conflicts = compile_group(raw, defaults, M.PLAYER_ACTIONS, 'player')
    local nav, nav_conflicts = compile_group(raw, defaults, M.NAV_ACTIONS, 'ui', function(id)
        return NAV_OPTIONS[id]
    end)
    local conflicts = {}
    for _, item in ipairs(player_conflicts) do
        conflicts[#conflicts + 1] = 'player.' .. item
    end
    for _, item in ipairs(nav_conflicts) do
        conflicts[#conflicts + 1] = 'ui.' .. item
    end
    return {
        enabled = parse_boolean(raw.enabled, defaults.enabled),
        enable_input_gamepad = parse_boolean(raw.enable_input_gamepad, defaults.enable_input_gamepad),
        require_focus = parse_boolean(raw.require_focus, defaults.require_focus),
        player = player,
        nav = nav,
        conflicts = conflicts,
    }
end

function M.action_of(mapping, button_id)
    if type(mapping) ~= 'table' then
        return nil
    end
    for _, action in ipairs(M.PLAYER_ACTIONS) do
        if mapping[action.id] == button_id then
            return action.id
        end
    end
    for _, action in ipairs(M.NAV_ACTIONS) do
        if mapping[action.id] == button_id then
            return action.id
        end
    end
    return nil
end

function M.capability(input_gamepad_present, input_gamepad_value, enabled, enable_input_gamepad)
    local available = input_gamepad_present == true
    local option_enabled = input_gamepad_value == true
    local script_enabled = enabled == true
    local active = available and script_enabled and option_enabled
    local reason = 'ok'
    if not available then
        reason = 'core-unavailable'
    elseif not script_enabled then
        reason = 'script-disabled'
    elseif not option_enabled then
        reason = enable_input_gamepad and 'input-gamepad-enable-failed' or 'input-gamepad-disabled'
    end
    return {
        available = available,
        enabled = script_enabled,
        active = active,
        input_gamepad = option_enabled,
        reason = reason,
    }
end

local function result(scope, action, options)
    options = options or {}
    return {
        scope = scope,
        action = action,
        key = options.key or '',
        repeatable = options.repeatable == true,
    }
end

-- 解析物理键在当前上下文中的动作；held 表示 mpv 发送的 repeat 事件。
function M.resolve(cfg, button_id, ctx, held)
    if type(cfg) ~= 'table' or not cfg.enabled then
        return nil
    end
    ctx = type(ctx) == 'table' and ctx or {}
    if ctx.active == false then
        return nil
    end
    local button = BY_ID[button_id]
    if not button then
        return nil
    end
    local canonical = button.stick or button_id
    if ctx.mode == 'ui' then
        local direction_key = DIRECTION_KEY[canonical]
        if direction_key then
            return result('ui', 'direction_' .. canonical:sub(6), {
                key = direction_key,
                repeatable = true,
            })
        end
        local nav_action = M.action_of(cfg.nav, canonical)
        if nav_action then
            local key = NAV_KEY[nav_action]
            local rep = M.REPEAT_NAV[nav_action] == true
            if rep and held then
                return result('ui', nav_action, { key = key, repeatable = true })
            end
            if not held then
                return result('ui', nav_action, { key = key, repeatable = rep })
            end
            return nil
        end
        if M.action_of(cfg.player, canonical) == 'menu' then
            if ctx.context and ctx.context ~= 'play' then
                return result('ui', 'close_ui', { key = 'ESC' })
            end
            if not held then
                return result('ui', 'menu')
            end
        end
        return nil
    end
    local action = M.action_of(cfg.player, canonical)
    if not action then
        return nil
    end
    local repeatable = M.REPEAT_ACTIONS[action] == true
    if held and not repeatable then
        return nil
    end
    return result('player', action, { repeatable = repeatable })
end

function M.describe(cfg, property, value)
    if property == 'button' then
        return BUTTON_LABEL[value] or value or ''
    end
    if property == 'action' then
        return ACTION_LABEL[value] or value or ''
    end
    if cfg and property == 'player_action' then
        return M.action_of(cfg.player, value)
    end
    if cfg and property == 'nav_action' then
        return M.action_of(cfg.nav, value)
    end
    return nil
end

return M
