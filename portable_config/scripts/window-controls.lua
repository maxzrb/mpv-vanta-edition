--[[
  * window-controls.lua v.1.0.0
  * 三态置顶、右上角悬停窗口按钮，以及退出全屏后的最大化状态恢复。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local options = require 'mp.options'
local utils = require 'mp.utils'

local o = {
    ontop_mode = 'auto',
    show_controls = true,
    show_in_fullscreen = true,
    preview_duration = 2.5,
    hide_delay = 2.5,
    hot_zone_width = 210,
    hot_zone_height = 56,
    reserve_extra = 8,
}
options.read_options(o, 'window_controls')

local function resolve_config_path(relative)
    local directory = mp.get_property('config-dir', '')
    if directory and directory ~= '' then
        directory = directory:gsub('[/\\]+$', '')
        local separator = package.config:sub(1, 1)
        return directory .. separator .. relative:gsub('/', separator)
    end
    return mp.command_native({ 'expand-path', '~~/' .. relative })
end

local config_path = resolve_config_path('script-opts/window_controls.conf')

local FS_EXIT_MAX_PROP = 'user-data/window-controls/fs-exit-maximized'

local ONTOP_LABEL = {
    off = '取消置顶',
    playing = '播放时置顶',
    always = '始终置顶',
}

local ONTOP_CYCLE = { off = 'playing', playing = 'always', always = 'off' }
local ONTOP_VALID = { off = true, playing = true, always = true }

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

local function normalize_bool(value, default)
    if type(value) == 'boolean' then return value end
    local text = tostring(value or ''):lower()
    if text == 'yes' or text == 'true' or text == '1' or text == 'on' then return true end
    if text == 'no' or text == 'false' or text == '0' or text == 'off' then return false end
    return default
end

local function normalize_number(value, default, minimum)
    value = tonumber(value)
    if not value or value < minimum then return default end
    return value
end

o.show_controls = normalize_bool(o.show_controls, true)
o.show_in_fullscreen = normalize_bool(o.show_in_fullscreen, true)
o.preview_duration = normalize_number(o.preview_duration, 2.5, 0.2)
o.hide_delay = normalize_number(o.hide_delay, 2.5, 0.2)
o.hot_zone_width = normalize_number(o.hot_zone_width, 210, 80)
o.hot_zone_height = normalize_number(o.hot_zone_height, 56, 24)
o.reserve_extra = normalize_number(o.reserve_extra, 8, 0)

local store_ok, store = pcall(load_module, 'safe-file.lua')
if not store_ok then store = nil end

local function prop_bool(name, default)
    local ok, value = pcall(mp.get_property_bool, name, default)
    return ok and value == true or false
end

local function modal_open()
    local menu_type = mp.get_property_native('user-data/uosc/menu/type')
    return menu_type ~= nil and menu_type ~= ''
end

local function system_title_bar()
    return not prop_bool('fullscreen', false)
        and prop_bool('border', true)
        and prop_bool('title-bar', true)
end

local function normalize_ontop_mode(value)
    value = tostring(value or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
    if ONTOP_VALID[value] then return value, true end
    return nil, false
end

local function legacy_ontop_mode(value)
    value = tostring(value or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
    if value == '' then return nil end
    local mode = normalize_ontop_mode(value)
    if mode then return mode end
    if value == 'yes' or value == 'true' or value == '1' or value == 'on' then
        return 'always'
    end
    if value == 'no' or value == 'false' or value == '0' or value == 'off' then
        return 'off'
    end
    return nil
end

local initial_ontop_raw = tostring(o.ontop_mode or 'auto'):lower()
local initial_ontop_mode = normalize_ontop_mode(initial_ontop_raw)
local legacy_migrated = false
if not initial_ontop_mode then
    -- 兼容旧 window_size_position.conf；声明全部旧键，避免未知键警告。
    local legacy = {
        size = '',
        position = '',
        remember_size = '',
        remember_position = '',
        ontop = '',
    }
    options.read_options(legacy, 'window_size_position')
    local legacy_mode = legacy_ontop_mode(legacy.ontop)
    if legacy_mode then
        initial_ontop_mode = legacy_mode
        legacy_migrated = true
    end
end
if not initial_ontop_mode then
    initial_ontop_mode = prop_bool('ontop', false) and 'always' or 'off'
end
local ontop_mode = initial_ontop_mode
local expected_ontop = nil
local file_loaded = not mp.get_property_bool('idle-active', true)

local function publish_ontop(effective)
    effective = effective == nil and prop_bool('ontop', false) or effective == true
    mp.set_property('user-data/window-controls/ontop-mode', ontop_mode)
    mp.set_property('user-data/window-controls/ontop-label', ONTOP_LABEL[ontop_mode])
    mp.set_property('user-data/window-controls/ontop-effective', effective and 'yes' or 'no')
end

local function persist_ontop()
    o.ontop_mode = ontop_mode
    if not store then return false end
    local ok, err = store.update_options(config_path, { ontop_mode = ontop_mode })
    if not ok then msg.error('无法保存置顶模式：' .. tostring(err)) end
    return ok
end

local function desired_ontop()
    if ontop_mode == 'always' then return true end
    if ontop_mode == 'off' then return false end
    local paused = prop_bool('pause', false)
    local idle = prop_bool('idle-active', true)
    return file_loaded and not paused and not idle
end

local function apply_ontop()
    local target = desired_ontop()
    expected_ontop = target
    if prop_bool('ontop', false) ~= target then
        mp.set_property_bool('ontop', target)
    end
    publish_ontop(target)
end

local function set_ontop_mode(value, show_osd)
    local next_mode = normalize_ontop_mode(value)
    if not next_mode then
        msg.warn('忽略无效的置顶模式：' .. tostring(value))
        return false
    end
    ontop_mode = next_mode
    persist_ontop()
    apply_ontop()
    publish_ontop()
    if show_osd then mp.osd_message('置顶模式：' .. ONTOP_LABEL[ontop_mode], 1.4) end
    return true
end

-- 退出全屏时恢复进入前的最大化状态，不接管窗口大小记忆。
local initial_fullscreen = prop_bool('fullscreen', false)
local initial_maximized = prop_bool('window-maximized', false)
local is_fullscreen = initial_fullscreen
local last_windowed_maximized = initial_maximized
local pre_fs_maximized = initial_maximized
local restore_timer = nil
local restore_target = nil

local function cancel_fs_restore()
    if restore_timer then
        restore_timer:kill()
        restore_timer = nil
    end
    restore_target = nil
end

local function apply_windowed_maximized(target)
    cancel_fs_restore()
    target = target == true
    last_windowed_maximized = target
    restore_target = target
    if prop_bool('window-maximized', false) ~= target then
        mp.set_property_bool('window-maximized', target)
    end
    restore_timer = mp.add_timeout(0.08, function()
        local expected = restore_target
        restore_timer = nil
        restore_target = nil
        if expected ~= nil
            and not is_fullscreen
            and not prop_bool('fullscreen', false)
            and prop_bool('window-maximized', false) ~= expected then
            mp.set_property_bool('window-maximized', expected)
        end
    end)
end

local overlay = nil
local overlay_ok = pcall(function()
    overlay = mp.create_osd_overlay('ass-events')
    overlay.z = 4000
end)
if not overlay_ok then overlay = nil end

local overlay_signature = nil
local overlay_data = nil
local overlay_width = nil
local overlay_height = nil
local hits = {}
local visible = false
local available = false
-- uosc 接管顶部悬停按钮时停用自绘层，三态置顶与全屏恢复继续工作。
local uosc_controls_active = mp.get_property_native('user-data/uosc/window-buttons') == true
local last_mouse_x, last_mouse_y, last_mouse_hover = nil, nil, nil
local last_mouse_move = -math.huge
local preview_until = 0
local preview_timer = nil
local mouse_bound = false
local pressed_id = nil

local function osd_size()
    local width, height = mp.get_osd_size()
    if not width or width <= 0 or not height or height <= 0 then
        local dimensions = mp.get_property_native('osd-dimensions') or {}
        width = dimensions.w or dimensions.width or 0
        height = dimensions.h or dimensions.height or 0
    end
    return width or 0, height or 0
end

local function mouse_position()
    return mp.get_property_native('mouse-pos') or {}
end

local function hit_at(list, x, y)
    for _, hit in ipairs(list or {}) do
        if x >= hit.x and x <= hit.x + hit.w and y >= hit.y and y <= hit.y + hit.h then
            return hit
        end
    end
    return nil
end

local function current_mouse_hit()
    local mouse = mouse_position()
    return hit_at(hits, tonumber(mouse.x) or -1, tonumber(mouse.y) or -1)
end

local function build_geometry()
    local width, height = osd_size()
    local scale = width > 0 and height > 0 and math.min(width / 1920, height / 1080) or 1
    scale = math.max(0.65, scale)
    local button_width = math.max(42, math.floor(46 * scale + 0.5))
    local close_width = math.max(44, math.floor(48 * scale + 0.5))
    local button_height = math.max(30, math.floor(34 * scale + 0.5))
    local total_width = button_width * 2 + close_width
    local left = width - total_width
    local buttons = {
        {
            id = 'minimize',
            label = '最小化',
            x = left,
            y = 0,
            w = button_width,
            h = button_height,
            fn = function() mp.set_property_bool('window-minimized', true) end,
        },
        {
            id = 'maximize',
            label = prop_bool('fullscreen', false) and '退出全屏'
                or (prop_bool('window-maximized', false) and '还原窗口' or '最大化'),
            x = left + button_width,
            y = 0,
            w = button_width,
            h = button_height,
            fn = function()
                if prop_bool('fullscreen', false) then
                    mp.set_property_native(FS_EXIT_MAX_PROP, nil)
                    mp.set_property_bool('fullscreen', false)
                else
                    cancel_fs_restore()
                    mp.set_property_bool('window-maximized', not prop_bool('window-maximized', false))
                end
            end,
        },
        {
            id = 'close',
            label = '退出播放器',
            x = left + button_width * 2,
            y = 0,
            w = close_width,
            h = button_height,
            fn = function() mp.commandv('quit') end,
        },
    }
    local reserve = available and math.ceil(total_width + o.reserve_extra * scale) or 0
    local bounds = available and {
        ax = math.floor(left),
        ay = 0,
        bx = math.ceil(width),
        by = math.ceil(button_height),
    } or nil
    return width, height, scale, buttons, total_width, button_height, reserve, bounds
end

local function publish_overlay_state(width, height, buttons, reserve, bounds)
    local diagnostic_hits = {}
    if available then
        for _, hit in ipairs(buttons) do
            diagnostic_hits[#diagnostic_hits + 1] = {
                id = hit.id,
                label = hit.label,
                x = hit.x,
                y = hit.y,
                w = hit.w,
                h = hit.h,
            }
        end
    end
    local state = {
        available = available,
        visible = visible,
        rect = bounds,
        hits = diagnostic_hits,
        reserve = reserve,
        width = width,
        height = height,
    }
    local signature = utils.format_json(state)
    if signature == overlay_signature then return end
    overlay_signature = signature
    mp.set_property_native('user-data/window-controls/overlay', state)
    mp.set_property('user-data/window-controls/visible', visible and 'yes' or 'no')
    mp.set_property('user-data/window-controls/available', available and 'yes' or 'no')
    mp.set_property_number('user-data/window-controls/reserve', reserve)
end

local function clear_overlay()
    if overlay and overlay_data ~= '' then
        overlay_data = ''
        overlay.data = ''
        overlay:update()
    end
end

local function render_overlay()
    local width, height, scale, buttons, total_width, button_height, reserve, bounds =
        build_geometry()
    local now = mp.get_time()
    local mouse = mouse_position()
    local mouse_x = tonumber(mouse.x) or -1
    local mouse_y = tonumber(mouse.y) or -1
    local in_hot_zone = mouse.hover ~= false
        and mouse_x >= width - o.hot_zone_width * scale
        and mouse_y >= 0
        and mouse_y <= o.hot_zone_height * scale
    local over_button = hit_at(buttons, mouse_x, mouse_y) ~= nil

    available = o.show_controls
        and not uosc_controls_active
        and width > 0
        and height > 0
        and not prop_bool('window-minimized', false)
        and not system_title_bar()
        and (o.show_in_fullscreen or not prop_bool('fullscreen', false))

    visible = available
        and not modal_open()
        and (now < preview_until
            or over_button
            or (in_hot_zone and now - last_mouse_move < o.hide_delay))
    hits = available and buttons or {}
    publish_overlay_state(width, height, buttons, reserve, bounds)

    local need_binding = visible and hit_at(buttons, mouse_x, mouse_y) ~= nil
    if need_binding and not mouse_bound then
        mp.add_forced_key_binding('MBTN_LEFT', 'window-controls-click', function(event)
            if not event or event.canceled then
                pressed_id = nil
                return
            end
            local hit = current_mouse_hit()
            if event.event == 'down' then
                pressed_id = hit and hit.id or nil
            elseif event.event == 'up' then
                local id = pressed_id
                pressed_id = nil
                if hit and hit.id == id then hit.fn() end
            elseif event.event == 'press' and hit then
                hit.fn()
            end
        end, { complex = true })
        mp.add_forced_key_binding('MBTN_LEFT_DBL', 'window-controls-double-click', function() end)
        mouse_bound = true
    elseif not need_binding and mouse_bound then
        mp.remove_key_binding('window-controls-click')
        mp.remove_key_binding('window-controls-double-click')
        mouse_bound = false
        pressed_id = nil
    end

    if not visible or not overlay then
        clear_overlay()
        return
    end

    local fs = prop_bool('fullscreen', false)
    local maximized = prop_bool('window-maximized', false)
    local icon_size = math.max(15, math.floor(17 * scale + 0.5))
    local font_size = math.max(14, math.floor(18 * scale + 0.5))
    local events = {}
    events[#events + 1] = string.format(
        '{\\an7\\pos(%d,0)\\bord0\\shad0\\1c&H1E120C&\\1a&H48&\\p1}m 0 0 l %d 0 %d %d 0 %d{\\p0}',
        math.floor(width - total_width),
        total_width,
        total_width,
        button_height,
        button_height
    )

    for _, hit in ipairs(buttons) do
        local hovered = mouse_x >= hit.x and mouse_x <= hit.x + hit.w
            and mouse_y >= hit.y and mouse_y <= hit.y + hit.h
        if hovered then
            local color = hit.id == 'close' and '&H2311E8&' or '&HF2F0F4&'
            events[#events + 1] = string.format(
                '{\\an7\\pos(%d,0)\\bord0\\shad0\\1c%s\\1a&H00&\\p1}m 0 0 l %d 0 %d %d 0 %d{\\p0}',
                hit.x,
                color,
                hit.w,
                hit.w,
                hit.h,
                hit.h
            )
        end
        local glyph
        if hit.id == 'minimize' then
            glyph = '−'
        elseif hit.id == 'close' then
            glyph = '×'
        elseif fs or maximized then
            glyph = '❐'
        else
            glyph = '□'
        end
        local color = hovered and '&H202020&' or '&HFAF3ED&'
        events[#events + 1] = string.format(
            '{\\an5\\pos(%d,%d)\\fnSegoe UI Symbol\\fs%d\\b1\\bord0\\shad0\\1c%s}%s',
            math.floor(hit.x + hit.w / 2),
            math.floor(button_height / 2),
            font_size,
            color,
            glyph
        )
    end

    local data = table.concat(events, '\n')
    local render_width = math.max(1, math.floor(width))
    local render_height = math.max(1, math.floor(height))
    if data ~= overlay_data
        or render_width ~= overlay_width
        or render_height ~= overlay_height then
        overlay_data = data
        overlay_width = render_width
        overlay_height = render_height
        overlay.res_x = render_width
        overlay.res_y = render_height
        overlay.data = data
        overlay:update()
    end
end

local function preview_controls()
    if uosc_controls_active then
        render_overlay()
        return
    end
    preview_until = mp.get_time() + o.preview_duration
    if preview_timer then
        preview_timer:kill()
        preview_timer = nil
    end
    preview_timer = mp.add_timeout(o.preview_duration, function()
        preview_timer = nil
        preview_until = 0
        render_overlay()
    end)
    render_overlay()
end

local function hide_controls()
    preview_until = 0
    if preview_timer then
        preview_timer:kill()
        preview_timer = nil
    end
    render_overlay()
end

local function toggle_maximize()
    if prop_bool('fullscreen', false) then
        mp.set_property_native(FS_EXIT_MAX_PROP, nil)
        mp.set_property_bool('fullscreen', false)
    else
        cancel_fs_restore()
        mp.set_property_bool('window-maximized', not prop_bool('window-maximized', false))
    end
end

mp.register_script_message('set-ontop-mode', function(value)
    set_ontop_mode(value, true)
end)

mp.register_script_message('cycle-ontop', function()
    set_ontop_mode(ONTOP_CYCLE[ontop_mode] or 'off', true)
end)

mp.register_script_message('set-minimize-action', function(value)
    mp.commandv('script-message-to', 'minimize_pause_resume', 'set-minimize-action', tostring(value or ''))
end)

mp.register_script_message('cycle-minimize-action', function()
    mp.commandv('script-message-to', 'minimize_pause_resume', 'cycle-minimize-action')
end)

mp.register_script_message('minimize', function()
    mp.set_property_bool('window-minimized', true)
end)

mp.register_script_message('toggle-maximize', toggle_maximize)
mp.register_script_message('cancel-fs-restore', cancel_fs_restore)
mp.register_script_message('show', preview_controls)
mp.register_script_message('preview', preview_controls)
mp.register_script_message('hide', hide_controls)

mp.observe_property('ontop', 'bool', function(_, value)
    if expected_ontop ~= nil and value == expected_ontop then
        publish_ontop(value)
        return
    end
    ontop_mode = value and 'always' or 'off'
    expected_ontop = value
    persist_ontop()
    publish_ontop(value)
    render_overlay()
end)

mp.observe_property('pause', 'bool', function()
    apply_ontop()
    render_overlay()
end)

mp.observe_property('idle-active', 'bool', function()
    apply_ontop()
    render_overlay()
end)

mp.observe_property('fullscreen', 'bool', function(_, value)
    if value == nil then return end
    local next_fullscreen = value == true
    if next_fullscreen == is_fullscreen then
        render_overlay()
        return
    end
    is_fullscreen = next_fullscreen
    if is_fullscreen then
        cancel_fs_restore()
        pre_fs_maximized = last_windowed_maximized
    else
        local override = mp.get_property_native(FS_EXIT_MAX_PROP)
        if override ~= nil then mp.set_property_native(FS_EXIT_MAX_PROP, nil) end
        local target
        if override ~= nil then
            target = override == true
        else
            target = pre_fs_maximized
        end
        apply_windowed_maximized(target)
    end
    render_overlay()
end)

mp.observe_property('window-maximized', 'bool', function(_, value)
    if value == nil or is_fullscreen then
        render_overlay()
        return
    end
    value = value == true
    if restore_timer and value ~= restore_target then
        render_overlay()
        return
    end
    last_windowed_maximized = value
    render_overlay()
end)

mp.observe_property('mouse-pos', 'native', function(_, position)
    if not position then return end
    local x, y, hover = position.x, position.y, position.hover
    if x == last_mouse_x and y == last_mouse_y and hover == last_mouse_hover then return end
    last_mouse_x, last_mouse_y, last_mouse_hover = x, y, hover
    local width, height = osd_size()
    local scale = width > 0 and height > 0 and math.max(0.65, math.min(width / 1920, height / 1080)) or 1
    local in_hot_zone = width > 0 and height > 0
        and hover ~= false
        and (tonumber(x) or -1) >= width - o.hot_zone_width * scale
        and (tonumber(y) or -1) >= 0
        and (tonumber(y) or math.huge) <= o.hot_zone_height * scale
    if not visible and not in_hot_zone and mp.get_time() >= preview_until then return end
    last_mouse_move = mp.get_time()
    render_overlay()
end)

mp.observe_property('user-data/uosc/window-buttons', 'native', function(_, value)
    local active = value == true
    if active and not uosc_controls_active then
        preview_until = 0
        if preview_timer then
            preview_timer:kill()
            preview_timer = nil
        end
    end
    uosc_controls_active = active
    render_overlay()
end)

for _, property in ipairs({
    'osd-dimensions',
    'window-minimized',
    'border',
    'title-bar',
    'user-data/uosc/menu/type',
}) do
    mp.observe_property(property, 'native', function()
        render_overlay()
    end)
end

mp.register_event('file-loaded', function()
    file_loaded = true
    apply_ontop()
    render_overlay()
end)

mp.register_event('end-file', function()
    file_loaded = false
    apply_ontop()
    render_overlay()
end)

mp.register_event('video-reconfig', render_overlay)

mp.register_event('shutdown', function()
    if preview_timer then
        preview_timer:kill()
        preview_timer = nil
    end
    if restore_timer then
        restore_timer:kill()
        restore_timer = nil
    end
    if mouse_bound then
        mp.remove_key_binding('window-controls-click')
        mp.remove_key_binding('window-controls-double-click')
        mouse_bound = false
    end
    clear_overlay()
end)

if legacy_migrated then persist_ontop() end
apply_ontop()
render_overlay()
