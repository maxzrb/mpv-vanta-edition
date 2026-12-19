--[[
  * subtitle-matcher.lua v.1.0.0
  * 本地字幕发现、角色分类后的互补副字幕配对、主副互换和外挂字幕重载。
  * 不访问在线字幕服务，也不覆盖已有主字幕。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local options = require 'mp.options'
local utils = require 'mp.utils'

local function module_path(name)
    local path = mp.find_config_file('script-modules/' .. name)
        or mp.command_native({'expand-path', '~~/script-modules/' .. name})
    local file = path and io.open(path, 'r')
    if file then
        file:close()
        return path
    end
    local source = (debug.getinfo(1, 'S').source or ''):gsub('^@', '')
    local root = source:match('^(.*)[\\/]scripts[\\/][^\\/]+$')
    if root then
        local relative = root .. '/script-modules/' .. name
        file = io.open(relative, 'r')
        if file then
            file:close()
            return relative
        end
    end
    return path
end

local core = dofile(module_path('subtitle-match-core.lua'))

local o = {
    enabled = true,
    smart_match = false,
    auto_dual = false,
    layout = 'custom',
    style = 'native',
    data_path = '~~/files/subtitle-matcher.json',
}
options.read_options(o, 'subtitle-matcher')

local DATA_PATH = mp.command_native({'expand-path', o.data_path})
local SCRIPT = mp.get_script_name()
local STATE = 'user-data/subtitle-matcher/state'
local MENU = 'user-data/subtitle-matcher/menu'

local LAYOUTS = {
    ['custom'] = {label = '保持当前布局'},
    ['split'] = {
        label = '上下分区（主下 · 副顶）',
        primary_pos = 100,
        secondary_pos = 8,
        primary_scale = 1.0,
        secondary_scale = .80,
    },
    ['bottom-above'] = {
        label = '底部双行（主下 · 副紧贴上方）',
        primary_pos = 100,
        secondary_pos = 88,
        primary_scale = 1.0,
        secondary_scale = .78,
    },
    ['bottom-below'] = {
        label = '底部双行（主上 · 副在最底）',
        primary_pos = 90,
        secondary_pos = 100,
        primary_scale = 1.0,
        secondary_scale = .78,
    },
}

local STYLES = {
    ['native'] = {label = '原生渲染（兼容图形字幕）'},
    ['soft-gray'] = {label = '柔和浅灰（推荐）', color = 'D8E2EC'},
    ['warm-yellow'] = {label = '柔和淡黄', color = 'FFE98A'},
    ['sky-blue'] = {label = '清透浅蓝', color = 'BCEBFF'},
    ['pure-white'] = {label = '纯白', color = 'FFFFFF'},
}

local function normalize_layout(value)
    value = tostring(value or ''):lower():gsub('_', '-')
    if LAYOUTS[value] then return value end
    return nil
end

local function normalize_style(value)
    value = tostring(value or ''):lower():gsub('_', '-')
    if STYLES[value] then return value end
    return nil
end

local function normalize_bool(value, fallback)
    if type(value) == 'boolean' then return value end
    if type(value) == 'number' then return value ~= 0 end
    local text = tostring(value or ''):lower()
    if text == 'yes' or text == 'on' or text == 'true' or text == '1' then return true end
    if text == 'no' or text == 'off' or text == 'false' or text == '0' then return false end
    return fallback
end

local enabled = normalize_bool(o.enabled, true)
local settings = {
    smart_match = normalize_bool(o.smart_match, false),
    auto_dual = normalize_bool(o.auto_dual, false),
    layout = normalize_layout(o.layout) or 'custom',
    style = normalize_style(o.style) or 'native',
}

local function read_settings()
    local file = io.open(DATA_PATH, 'r')
    if not file then return end
    local ok, value = pcall(function() return utils.parse_json(file:read('*a')) end)
    file:close()
    if not ok or type(value) ~= 'table' then return end
    settings.smart_match = normalize_bool(value.smart_match, settings.smart_match)
    settings.auto_dual = normalize_bool(value.auto_dual, settings.auto_dual)
    settings.layout = normalize_layout(value.layout) or settings.layout
    settings.style = normalize_style(value.style) or settings.style
end

local function persist()
    local folder = DATA_PATH:match('^(.*)[\\/][^\\/]+$')
    if folder then
        os.execute('mkdir "' .. folder:gsub('"', '""') .. '" >nul 2>nul')
    end
    local file = io.open(DATA_PATH .. '.tmp', 'w')
    if not file then
        msg.warn('无法写入字幕匹配设置：' .. DATA_PATH)
        return false
    end
    file:write(utils.format_json({
        version = 1,
        smart_match = settings.smart_match,
        auto_dual = settings.auto_dual,
        layout = settings.layout,
        style = settings.style,
    }))
    file:close()
    os.remove(DATA_PATH)
    local ok, err = os.rename(DATA_PATH .. '.tmp', DATA_PATH)
    if not ok then msg.warn('无法提交字幕匹配设置：' .. tostring(err)) end
    return ok ~= nil
end

read_settings()

local attached_paths = {}
local guessed_paths = {}
local attempted_paths = {}
local last_reason = ''
local last_message = ''
local loaded = false
local seen_file = false
local generation = 0
local mutating = false
local last_auto_secondary
-- 本片内手动关掉副字幕后，刷新和重扫不能重新启用它。
local secondary_suppressed = false
local refresh_timer
local pair_timer
local overlay = mp.create_osd_overlay and mp.create_osd_overlay('ass-events') or nil
local overlay_hiding = false

if overlay then
    overlay.z = 100
    overlay.above_images = false
end

local function all_tracks()
    return mp.get_property_native('track-list') or {}
end

local function subtitle_tracks()
    local result = {}
    for _, track in ipairs(all_tracks()) do
        if track.type == 'sub' and track.codec ~= 'null' then result[#result + 1] = track end
    end
    return result
end

local function primary_track()
    return mp.get_property_native('current-tracks/sub')
end

local function secondary_track()
    return mp.get_property_native('current-tracks/sub2')
end

local function video_stem()
    return mp.get_property('filename/no-ext', '') or ''
end

local function basename(path)
    return tostring(path or ''):match('([^/\\]+)$') or tostring(path or '')
end

local function track_label(track)
    if type(track) ~= 'table' then return '' end
    local title = tostring(track.title or '')
    if title == '' then title = basename(track['external-filename']) end
    local parts = {}
    if title ~= '' then parts[#parts + 1] = title end
    if track.lang and track.lang ~= '' then parts[#parts + 1] = string.upper(tostring(track.lang)) end
    if track.external then parts[#parts + 1] = '外挂' end
    if track.codec and track.codec ~= '' then parts[#parts + 1] = string.upper(tostring(track.codec)) end
    if #parts == 0 then parts[1] = '轨道 ' .. tostring(track.id or '') end
    return string.format('[%s] %s', tostring(track.id or ''), table.concat(parts, ' · '))
end

local function normalized_path(path)
    return core.normalize_path(path)
end

local function find_track_by_path(path)
    local key = normalized_path(path)
    for _, track in ipairs(subtitle_tracks()) do
        if track.external and track['external-filename']
            and normalized_path(track['external-filename']) == key then
            return track
        end
    end
end

local function selected_secondary_id()
    local value = mp.get_property_native('secondary-sid')
    if type(value) == 'number' and value > 0 then return value end
    local track = secondary_track()
    return track and tonumber(track.id) or nil
end

local function publish()
    local primary = primary_track()
    local secondary = secondary_track()
    local primary_info = primary and core.classify(primary, video_stem()) or {}
    local secondary_info = secondary and core.classify(secondary, video_stem()) or {}
    local list = {}
    for _, path in ipairs(attached_paths) do list[#list + 1] = path end
    local guessed_count = 0
    for _ in pairs(guessed_paths) do guessed_count = guessed_count + 1 end
    mp.set_property_native(STATE, {
        path = mp.get_property('path', ''),
        generation = generation,
        loaded = loaded == true,
        enabled = enabled == true,
        smart_match = enabled == true and settings.smart_match == true,
        auto_dual = enabled == true and settings.auto_dual == true,
        active = secondary ~= nil,
        primary_sid = primary and tonumber(primary.id) or 0,
        secondary_sid = secondary and tonumber(secondary.id) or 0,
        primary_lang = primary and tostring(primary.lang or '') or '',
        primary_kind = primary_info.kind or '',
        primary_role = primary_info.role or '',
        primary_label = track_label(primary),
        secondary_lang = secondary and tostring(secondary.lang or '') or '',
        secondary_kind = secondary_info.kind or '',
        secondary_role = secondary_info.role or '',
        secondary_label = track_label(secondary),
        layout = settings.layout,
        style = settings.style,
        attached = #attached_paths,
        guessed = guessed_count,
        attached_paths = list,
        last_reason = last_reason,
        message = last_message,
    })
end

local function osd(text, duration)
    last_message = text
    mp.osd_message(text, duration or 2)
    publish()
end

local function local_media_path()
    local path = mp.get_property('path', '') or ''
    if path == '' then return nil end
    if path:find('://', 1, true) then
        local playlist = mp.get_property('playlist-path', '') or ''
        if playlist ~= '' and not playlist:find('://', 1, true)
            and playlist:lower():match('%.strm$') then
            return playlist
        end
        return nil
    end
    return path
end

local function list_dir(path)
    local names = utils.readdir(path, 'all')
    if not names then return {} end
    local result = {}
    for _, name in ipairs(names) do
        if name ~= '.' and name ~= '..' then result[#result + 1] = name end
    end
    return result
end

local function scan_candidates()
    local media = local_media_path()
    if not media then return nil end
    local directory, filename = utils.split_path(media)
    if not directory or not filename or filename == '' then return nil end
    local stem = core.split_extension(filename):lower()
    local subtitles, videos, subtitle_dirs = {}, {}, {}
    for _, name in ipairs(list_dir(directory)) do
        if core.is_subtitle(name) then
            subtitles[#subtitles + 1] = {
                path = utils.join_path(directory, name),
                name = name,
                where = 'main',
            }
        elseif core.is_video(name) then
            videos[#videos + 1] = name
        elseif core.is_subtitle_dir(name) and #subtitle_dirs < 4 then
            subtitle_dirs[#subtitle_dirs + 1] = name
        end
    end
    for _, folder in ipairs(subtitle_dirs) do
        local full = utils.join_path(directory, folder)
        for _, name in ipairs(list_dir(full)) do
            if core.is_subtitle(name) then
                subtitles[#subtitles + 1] = {
                    path = utils.join_path(full, name),
                    name = name,
                    where = 'dir',
                }
            elseif name:lower() == stem then
                local episode_dir = utils.join_path(full, name)
                for _, nested in ipairs(list_dir(episode_dir)) do
                    if core.is_subtitle(nested) then
                        subtitles[#subtitles + 1] = {
                            path = utils.join_path(episode_dir, nested),
                            name = nested,
                            where = 'episode',
                        }
                    end
                end
            end
        end
    end
    local loaded_paths, has_external = {}, false
    for _, track in ipairs(subtitle_tracks()) do
        if track.external and track['external-filename'] then
            loaded_paths[normalized_path(track['external-filename'])] = true
            has_external = true
        end
    end
    return core.plan({
        video = filename,
        videos = videos,
        subs = subtitles,
        loaded = loaded_paths,
        has_external = has_external,
        smart = settings.smart_match == true,
    })
end

local function rank_attached(track)
    local info = core.classify(track, video_stem())
    if info.role ~= 'plain' then return nil end
    local language_rank = {
        hans = 1, hant = 2, zh = 3, bilingual_hans = 4,
        bilingual_hant = 5, eng = 6, other = 9,
    }
    return {
        language_rank[info.kind] or 9,
        info.bitmap and 1 or 0,
        info.external and 0 or 1,
        (info.codec == 'ass' or info.codec == 'ssa') and 0 or 1,
        tonumber(track.id) or 0,
    }
end

local function better_key(left, right)
    if not right then return true end
    for index = 1, #left do
        if left[index] ~= right[index] then return left[index] < right[index] end
    end
    return false
end

local function choose_from_paths(paths)
    if mp.get_property('options/sid', 'auto') == 'no' then return false end
    local by_path = {}
    for _, path in ipairs(paths) do by_path[normalized_path(path)] = true end
    local best, best_key
    for _, track in ipairs(subtitle_tracks()) do
        if track.external and track['external-filename']
            and by_path[normalized_path(track['external-filename'])] then
            local key = rank_attached(track)
            if key and better_key(key, best_key) then best, best_key = track, key end
        end
    end
    if not best then return false end
    mutating = true
    mp.set_property_number('sid', best.id)
    mp.set_property_bool('sub-visibility', true)
    mutating = false
    return true
end

local function announce_guess()
    local current = primary_track()
    local path = current and current.external and current['external-filename']
    if path and guessed_paths[normalized_path(path)] then
        mp.osd_message('已自动匹配字幕：' .. basename(path), 4)
    end
end

local function apply_layout_properties()
    local preset = LAYOUTS[settings.layout]
    if not preset or not preset.primary_pos then return end
    pcall(mp.set_property_number, 'sub-pos', preset.primary_pos)
    pcall(mp.set_property_number, 'secondary-sub-pos', preset.secondary_pos)
    pcall(mp.set_property_number, 'sub-scale', preset.primary_scale or 1)
    pcall(mp.set_property_number, 'secondary-sub-scale', preset.secondary_scale or .8)
end

local function bgr(color)
    color = tostring(color or 'FFFFFF')
    if #color ~= 6 then return 'FFFFFF' end
    return color:sub(5, 6) .. color:sub(3, 4) .. color:sub(1, 2)
end

local function ass_escape(value)
    local text = tostring(value or ''):gsub('\r\n', '\n'):gsub('\r', '\n')
    text = text:gsub('\\', '\\\226\129\160'):gsub('{', '\\{'):gsub('}', '\\}')
    return text:gsub('\n', '\\N')
end

local function clear_overlay()
    if overlay and overlay.data ~= '' then
        overlay.data = ''
        overlay:update()
    end
end

local function render_overlay()
    if not overlay then return end
    local style = STYLES[settings.style]
    local secondary = secondary_track()
    local active = enabled and style and style.color and secondary
        and not core.is_bitmap(secondary)
    if not active then
        clear_overlay()
        if overlay_hiding then
            overlay_hiding = false
            pcall(mp.set_property_bool, 'secondary-sub-visibility', true)
        end
        return
    end
    overlay_hiding = true
    pcall(mp.set_property_bool, 'secondary-sub-visibility', false)
    local text = mp.get_property('secondary-sub-text', '') or ''
    if text == '' then
        clear_overlay()
        return
    end
    local width, height = mp.get_osd_size()
    if not width or width <= 0 or height <= 0 then
        local dimensions = mp.get_property_native('osd-dimensions') or {}
        width, height = dimensions.w, dimensions.h
    end
    if not width or not height or width <= 0 or height <= 0 then return end
    local res_y = 1080
    local res_x = math.max(640, math.floor(res_y * width / height + .5))
    local position = math.max(0, math.min(150,
        mp.get_property_number('secondary-sub-pos', 8) or 8))
    local scale = math.max(.4, math.min(2,
        mp.get_property_number('secondary-sub-scale', .8) or .8))
    local base_font = mp.get_property_number('sub-font-size', 50) or 50
    local font_size = math.max(22, math.min(120,
        math.floor(base_font * 1.15 * scale + .5)))
    local anchor, y
    if position < 50 then
        anchor = 8
        y = math.max(14, math.min(res_y - 80, math.floor(res_y * position / 100 + .5)))
    else
        anchor = 2
        y = math.max(80, math.min(res_y - 18, math.floor(res_y * position / 100 + .5)))
    end
    local alpha = 30
    local border_alpha = 12
    local font = mp.get_property('sub-font', 'HarmonyOS Sans SC') or 'HarmonyOS Sans SC'
    overlay.res_x = res_x
    overlay.res_y = res_y
    overlay.data = string.format(
        '{\\an%d\\pos(%d,%d)\\fn%s\\fs%d\\q0\\bord2.2\\shad1.0\\1c&H%s&\\3c&H181410&\\4c&H000000&\\1a&H%02X&\\3a&H%02X&\\4a&H88&}%s',
        anchor, math.floor(res_x * .5 + .5), y, font, font_size,
        bgr(style.color), alpha, border_alpha, ass_escape(text))
    overlay:update()
end

local function pair_auto(force)
    if not enabled or not settings.auto_dual or not loaded then return false end
    if force then secondary_suppressed = false end
    if secondary_suppressed then return false end
    local primary = primary_track()
    if not primary then return false end
    local secondary = secondary_track()
    local secondary_is_auto = secondary ~= nil
        and tonumber(last_auto_secondary or -1) == tonumber(secondary.id)
    if secondary and not secondary_is_auto then
        -- 用户手动选的副字幕不自动替换。
        return false
    end
    local best = core.pick_complement(subtitle_tracks(), primary, video_stem())
    if not best then
        if secondary_is_auto then
            mutating = true
            pcall(mp.set_property, 'secondary-sid', 'no')
            mutating = false
            last_auto_secondary = nil
            publish()
        end
        return false
    end
    if secondary and tonumber(secondary.id) == tonumber(best.id) then
        last_auto_secondary = best.id
        return true
    end
    mutating = true
    mp.set_property_number('secondary-sid', best.id)
    mutating = false
    last_auto_secondary = best.id
    msg.info(string.format('双字幕自动配对：主轨 %s，副轨 %s',
        tostring(primary.id), tostring(best.id)))
    publish()
    return true
end

local function schedule_pair()
    if pair_timer then pair_timer:kill() end
    local expected = generation
    pair_timer = mp.add_timeout(.12, function()
        pair_timer = nil
        if expected ~= generation or not loaded then return end
        pair_auto(false)
        render_overlay()
        publish()
    end)
end

local function discover()
    if not enabled or not loaded then return 0 end
    if mutating then return 0 end
    local auto = tostring(mp.get_property('sub-auto', 'fuzzy')):lower()
    if auto ~= 'fuzzy' and auto ~= 'all' then return 0 end
    local video = mp.get_property_native('current-tracks/video')
    if not video or video.image or video.albumart then return 0 end
    local plan = scan_candidates()
    if not plan then return 0 end
    last_reason = plan.reason or ''
    local before_primary = primary_track()
    local before_id = before_primary and tonumber(before_primary.id) or nil
    local added_paths = {}

    local function add(candidate, guessed)
        local key = normalized_path(candidate.path)
        if attempted_paths[key] then return false end
        attempted_paths[key] = true
        mutating = true
        local ok, err = pcall(mp.command_native, {'sub-add', candidate.path, 'auto'})
        mutating = false
        if not ok then
            msg.warn('外挂字幕挂载失败：' .. tostring(err or candidate.path))
            return false
        end
        local track = find_track_by_path(candidate.path)
        if not track then
            msg.warn('外挂字幕已请求挂载但未进入轨道列表：' .. candidate.path)
            return false
        end
        attached_paths[#attached_paths + 1] = candidate.path
        added_paths[#added_paths + 1] = candidate.path
        if guessed then guessed_paths[key] = true end
        return true
    end

    for _, candidate in ipairs(plan.same or {}) do add(candidate, false) end
    for _, candidate in ipairs(plan.guess or {}) do add(candidate, true) end

    if before_id then
        local current = primary_track()
        if not current or tonumber(current.id) ~= before_id then
            mutating = true
            pcall(mp.set_property_number, 'sid', before_id)
            mutating = false
        end
    elseif #added_paths > 0 then
        choose_from_paths(added_paths)
    end
    if #added_paths > 0 then
        msg.info(string.format('本地字幕发现：同名字幕 %d 条，智能匹配 %d 条',
            #(plan.same or {}), #(plan.guess or {})))
        announce_guess()
    end
    apply_layout_properties()
    pair_auto(false)
    render_overlay()
    publish()
    return #added_paths
end

local function refresh()
    if refresh_timer then refresh_timer:kill() end
    local expected = generation
    refresh_timer = mp.add_timeout(.05, function()
        refresh_timer = nil
        if expected ~= generation or not loaded then return end
        discover()
        pair_auto(false)
        render_overlay()
        publish()
    end)
end

local function swap_primary_secondary()
    local primary = primary_track()
    local secondary = secondary_track()
    if not secondary then
        osd('请先选择一条副字幕轨后再互换', 2.5)
        return false
    end
    local primary_delay = mp.get_property_number('sub-delay', 0) or 0
    local secondary_delay = mp.get_property_number('secondary-sub-delay', 0) or 0
    local primary_id = primary and tonumber(primary.id) or nil
    local secondary_id = tonumber(secondary.id)
    mutating = true
    pcall(mp.set_property, 'secondary-sid', 'no')
    pcall(mp.set_property_number, 'sid', secondary_id)
    if primary_id then pcall(mp.set_property_number, 'secondary-sid', primary_id) end
    pcall(mp.set_property_number, 'sub-delay', secondary_delay)
    pcall(mp.set_property_number, 'secondary-sub-delay', primary_delay)
    pcall(mp.set_property_bool, 'sub-visibility', true)
    mutating = false
    last_auto_secondary = nil
    osd('已互换主 / 副字幕', 2)
    render_overlay()
    return true
end

local function reload_external()
    local current = primary_track()
    if not current then
        osd('当前没有启用主字幕', 2.5)
        return false
    end
    if current.external then
        local ok, err = pcall(mp.command_native, {'sub-reload', tostring(current.id)})
        if ok then
            osd('已重载外挂字幕：' .. basename(current['external-filename'] or ''), 2.5)
            return true
        end
        msg.warn('重载外挂字幕失败：' .. tostring(err))
        osd('重载外挂字幕失败', 3)
        return false
    end
    if mp.get_property('current-demuxer', '') == 'disc'
        and mp.get_property_bool('seekable', false) then
        mp.commandv('seek', '0', 'relative+exact')
        osd('正在刷新原盘字幕', 2.5)
        return true
    end
    osd('内封字幕会随播放自动更新', 2.5)
    return false
end

local function set_auto_dual(value)
    value = normalize_bool(value, not settings.auto_dual)
    settings.auto_dual = value
    persist()
    if value then
        pair_auto(true)
        osd('双字幕自动配对：开', 2)
    else
        osd('双字幕自动配对：关', 2)
    end
end

local function set_smart_match(value)
    value = normalize_bool(value, not settings.smart_match)
    settings.smart_match = value
    persist()
    osd(value and '字幕智能匹配：开' or '字幕智能匹配：关', 2)
    if value and loaded then discover() end
end

local function apply_layout(value)
    local layout = normalize_layout(value)
    if not layout then return false end
    settings.layout = layout
    persist()
    apply_layout_properties()
    osd('双字幕布局：' .. LAYOUTS[layout].label, 2)
    return true
end

local function apply_style(value)
    local style = normalize_style(value)
    if not style then return false end
    settings.style = style
    persist()
    render_overlay()
    osd('副字幕样式：' .. STYLES[style].label, 2)
    return true
end

local function open_menu()
    local function item(title, action, hint)
        return {
            title = title,
            hint = hint or '',
            value = {'script-message-to', SCRIPT, 'menu-action', action},
            keep_open = true,
        }
    end
    local primary = primary_track()
    local secondary = secondary_track()
    local layout_items, style_items = {}, {}
    for key, preset in pairs(LAYOUTS) do
        layout_items[#layout_items + 1] = item('布局：' .. preset.label,
            'apply-layout ' .. key, key == settings.layout and '当前' or '')
    end
    for key, preset in pairs(STYLES) do
        style_items[#style_items + 1] = item('样式：' .. preset.label,
            'apply-style ' .. key, key == settings.style and '当前' or '')
    end
    table.sort(layout_items, function(a, b) return a.title < b.title end)
    table.sort(style_items, function(a, b) return a.title < b.title end)
    local items = {
        item('双字幕互补语言自动配对', 'toggle-auto-dual',
            settings.auto_dual and '已开启' or '已关闭'),
        item('智能匹配片名与集号', 'toggle-smart-match',
            settings.smart_match and '已开启' or '已关闭'),
        item('主 / 副字幕互换', 'swap-primary-secondary',
            (primary and track_label(primary) or '无主字幕') .. ' ↔ '
                .. (secondary and track_label(secondary) or '无副字幕')),
        item('重载当前外挂字幕', 'reload-external',
            primary and track_label(primary) or '无主字幕'),
    }
    for _, value in ipairs(layout_items) do items[#items + 1] = value end
    for _, value in ipairs(style_items) do items[#items + 1] = value end
    local menu = {
        type = 'subtitle_matcher',
        title = '智能字幕与双字幕',
        items = items,
    }
    mp.set_property_native(MENU, menu)
    mp.commandv('script-message-to', 'uosc', 'open-menu', utils.format_json(menu))
end

local function menu_action(command)
    command = tostring(command or '')
    local name, argument = command:match('^(%S+)%s+(.+)$')
    name = name or command
    if name == 'toggle-auto-dual' then set_auto_dual(not settings.auto_dual)
    elseif name == 'set-auto-dual' then set_auto_dual(argument)
    elseif name == 'toggle-smart-match' then set_smart_match(not settings.smart_match)
    elseif name == 'set-smart-match' then set_smart_match(argument)
    elseif name == 'swap-primary-secondary' then swap_primary_secondary()
    elseif name == 'reload-external' then reload_external()
    elseif name == 'apply-layout' then apply_layout(argument)
    elseif name == 'apply-style' then apply_style(argument)
    elseif name == 'refresh' then refresh()
    else return end
    if mp.get_property_native('user-data/uosc/menu/type') == 'subtitle_matcher' then
        open_menu()
    end
end

local function reset_file()
    generation = generation + 1
    loaded = false
    attached_paths = {}
    guessed_paths = {}
    attempted_paths = {}
    last_reason = ''
    last_auto_secondary = nil
    secondary_suppressed = false
    if refresh_timer then refresh_timer:kill(); refresh_timer = nil end
    if pair_timer then pair_timer:kill(); pair_timer = nil end
    clear_overlay()
end

mp.register_event('start-file', function()
    if seen_file and mp.get_property_number('secondary-sid') then
        pcall(mp.set_property, 'secondary-sid', 'no')
    end
    seen_file = true
    reset_file()
    publish()
end)

mp.register_event('file-loaded', function()
    loaded = true
    last_message = ''
    apply_layout_properties()
    mp.add_timeout(.05, function()
        if not loaded then return end
        discover()
        render_overlay()
        publish()
    end)
end)

mp.observe_property('sid', 'native', function()
    if not loaded or mutating then return end
    schedule_pair()
    publish()
end)

mp.observe_property('secondary-sid', 'native', function()
    if not loaded or mutating then return end
    local id = selected_secondary_id()
    if id then
        secondary_suppressed = false
        if last_auto_secondary and tonumber(id) ~= tonumber(last_auto_secondary) then
            last_auto_secondary = nil
        end
    elseif last_auto_secondary then
        secondary_suppressed = true
        last_auto_secondary = nil
    end
    render_overlay()
    publish()
end)

mp.observe_property('track-list', 'native', function()
    if not loaded or mutating then return end
    schedule_pair()
    render_overlay()
    publish()
end)

mp.observe_property('secondary-sub-text', 'string', function()
    if loaded then render_overlay() end
end)

mp.observe_property('osd-dimensions', 'native', function()
    if loaded then render_overlay() end
end)

mp.register_script_message('menu', open_menu)
mp.register_script_message('menu-action', menu_action)
mp.register_script_message('toggle-auto-dual', function()
    set_auto_dual(not settings.auto_dual)
end)
mp.register_script_message('set-auto-dual', set_auto_dual)
mp.register_script_message('toggle-smart-match', function()
    set_smart_match(not settings.smart_match)
end)
mp.register_script_message('set-smart-match', set_smart_match)
mp.register_script_message('swap-primary-secondary', swap_primary_secondary)
mp.register_script_message('reload-external', reload_external)
mp.register_script_message('apply-layout', apply_layout)
mp.register_script_message('apply-style', apply_style)
mp.register_script_message('refresh', refresh)

mp.register_event('shutdown', function()
    reset_file()
    if overlay then overlay:remove() end
end)

publish()
