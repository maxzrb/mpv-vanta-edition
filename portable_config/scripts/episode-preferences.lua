--[[
  * episode-preferences.lua v.1.0.0
  * 同季音轨/字幕记忆、语言顺序与片头片尾跳过。
  * 默认全部关闭；开启后由本脚本独占对应控制权。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local options = require 'mp.options'
local utils = require 'mp.utils'
local ass_ok, assdraw = pcall(require, 'mp.assdraw')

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

local memory_core = dofile(module_path('subtitle-memory-core.lua'))

local o = {
    -- 首次运行保持现有 trackselect/chapterskip 行为。
    tracks_enabled = false,
    skip_enabled = false,
    data_path = '~~/files/episode-preferences.json',
}
options.read_options(o, 'episode-preferences')

local DATA_PATH = mp.command_native({'expand-path', o.data_path})
local SCRIPT = mp.get_script_name()
local CONTROL = 'user-data/episode-preferences/control'
local STATE = 'user-data/episode-preferences/state'
local MENU = 'user-data/episode-preferences/menu'
local MEMORY_REF = 'user-data/subtitle-memory/ref'
local EDITOR_STATE = 'user-data/skip-editor/state'
local ALIASES = {
    eng = 'en', english = 'en', jpn = 'ja', jap = 'ja', japanese = 'ja',
    chi = 'zh', zho = 'zh', chs = 'zh', cht = 'zh', chinese = 'zh',
    kor = 'ko', korean = 'ko', fre = 'fr', fra = 'fr', french = 'fr',
    ger = 'de', deu = 'de', german = 'de', spa = 'es', spanish = 'es',
}
local DEFAULT_AUDIO_ORDER =
    'jpn,japanese,jap,ja,jp,eng,english,en,zho,chi,chs,cht,zh'
local DEFAULT_SUB_ORDER =
    'chs,sc,zh-Hans,zh-CN,chi,zho,zh,cht,tc,zh-Hant,zh-HK,zh-TW,eng,english,en'

local data = {
    version = 2,
    tracks_enabled = o.tracks_enabled == true,
    skip_enabled = o.skip_enabled == true,
    audio_order = DEFAULT_AUDIO_ORDER,
    subtitle_order = DEFAULT_SUB_ORDER,
    groups = {},
}
local group_key, group_info
local loaded, restoring, armed = false, false, false
local generation, arm_timer = 0, nil
local record_timers = {}
local initial = {}
local manual_pending = {}
local ranges, inferred = {}, false
local self_seek = false
local last_sub_pos
local closed = false
local track_matches_reference
local source_reference, resolve_external_reference, local_file_exists
local publish
local publish_editor
local memory_phase, memory_available, memory_restored = 'idle', false, false
local memory_timer
local editor, dragging = nil, false
local editor_bindings = {}
local last_skip
local overlay = mp.create_osd_overlay and mp.create_osd_overlay('ass-events') or nil
local EDITOR_MIN_RANGE = 1
local EDITOR_KEYS = {
    'TAB', '1', '2', '3', '4', 'I', 'O', 'P', 'ENTER', 'KP_ENTER',
    'ESC', 'LEFT', 'RIGHT', 'Shift+LEFT', 'Shift+RIGHT',
    'MBTN_LEFT', 'MBTN_RIGHT',
}

if overlay then overlay.z = 1900 end

local function trim(value)
    return tostring(value or ''):match('^%s*(.-)%s*$')
end

local function lower(value)
    return trim(value):lower():gsub('%s+', ' ')
end

local function read_data()
    local file = io.open(DATA_PATH, 'r')
    if not file then return end
    local ok, value = pcall(function() return utils.parse_json(file:read('*a')) end)
    file:close()
    if not ok or type(value) ~= 'table' then return end
    data.tracks_enabled = value.tracks_enabled == true
    data.skip_enabled = value.skip_enabled == true
    data.audio_order = type(value.audio_order) == 'string' and value.audio_order
        or DEFAULT_AUDIO_ORDER
    data.subtitle_order = type(value.subtitle_order) == 'string' and value.subtitle_order
        or DEFAULT_SUB_ORDER
    data.groups = type(value.groups) == 'table' and value.groups or {}
end

local function persist()
    local folder = DATA_PATH:match('^(.*)[\\/][^\\/]+$')
    if folder then os.execute('mkdir "' .. folder:gsub('"', '""') .. '" >nul 2>nul') end
    local file = io.open(DATA_PATH .. '.tmp', 'w')
    if not file then
        msg.warn('无法写入同季偏好：' .. DATA_PATH)
        return false
    end
    file:write(utils.format_json(data))
    file:close()
    os.remove(DATA_PATH)
    local ok, err = os.rename(DATA_PATH .. '.tmp', DATA_PATH)
    if not ok then msg.warn('无法提交同季偏好：' .. tostring(err)) end
    return ok ~= nil
end

local function canonical_lang(value)
    local lang = lower(value):gsub('_', '-')
    if lang == '' or lang == 'und' then return '' end
    if lang:match('^zh') or lang == 'chi' or lang == 'zho' or lang == 'chs'
        or lang == 'cht' then return 'zh' end
    local base = lang:match('^[^-]+') or lang
    return ALIASES[base] or base
end

local function subtitle_kind(track)
    local lang = lower(track.lang):gsub('_', '-')
    local title = lower(track.title) .. ' '
        .. lower(track['external-filename']):gsub('^.*[\\/]', '')
    local hans = lang == 'chs' or lang == 'sc' or lang:find('hans', 1, true)
        or lang == 'zh-cn' or lang == 'zh-sg' or title:find('简', 1, true)
        or title:find('簡', 1, true) or title:find('simplified', 1, true)
        or title:find('chs', 1, true) or title:find('sc', 1, true)
    local hant = lang == 'cht' or lang == 'tc' or lang:find('hant', 1, true)
        or lang == 'zh-tw' or lang == 'zh-hk' or lang == 'zh-mo'
        or title:find('繁', 1, true) or title:find('traditional', 1, true)
        or title:find('cht', 1, true) or title:find('tc', 1, true)
    return hans and not hant and 'hans' or hant and not hans and 'hant' or ''
end

local function track_title(track)
    local title = lower(track.title)
    local filename = lower(mp.get_property('filename/no-ext', ''))
    if title ~= '' and filename ~= '' then
        local first, last = title:find(filename, 1, true)
        if first then
            title = lower(title:sub(1, first - 1) .. ' ' .. title:sub(last + 1))
        end
    end
    return title
end

local function describe(track)
    local title = track_title(track)
    local hints = title .. ' ' .. lower(track.lang) .. ' '
        .. lower(track['external-filename'])
    local role = ''
    if hints:find('特效', 1, true) or hints:find('歌词', 1, true)
        or hints:find('歌詞', 1, true) or hints:find('sign', 1, true)
        or hints:find('song', 1, true) or hints:find('karaoke', 1, true) then
        role = 'signs'
    elseif hints:find('sdh', 1, true) or hints:find('听障', 1, true)
        or hints:find('聽障', 1, true) then
        role = 'sdh'
    end
    return {
        lang = canonical_lang(track.lang),
        title = title,
        kind = track.type == 'sub' and subtitle_kind(track) or '',
        role = role,
        codec = lower(track.codec),
        channels = tonumber(track['demux-channel-count']),
        external = track.external == true,
        forced = track.forced == true,
        commentary = hints:find('commentary', 1, true) ~= nil
            or hints:find('评论', 1, true) ~= nil
            or hints:find('評論', 1, true) ~= nil,
    }
end

local function tracks(type)
    local list = {}
    for _, track in ipairs(mp.get_property_native('track-list') or {}) do
        if track.type == type and track.codec ~= 'null' then list[#list + 1] = track end
    end
    return list
end

local function token_variant(token)
    local t = lower(token):gsub('_', '-')
    if t == 'chs' or t == 'sc' or t == 'zh-hans' or t == 'zh-cn'
        or t == 'zh-sg' then return 'hans' end
    if t == 'cht' or t == 'tc' or t == 'zh-hant' or t == 'zh-tw'
        or t == 'zh-hk' or t == 'zh-mo' then return 'hant' end
end

local function language_rank(track, type)
    local lang = canonical_lang(track.lang)
    local spec = type == 'audio' and data.audio_order or data.subtitle_order
    local hints = lower(track.lang) .. ' ' .. track_title(track)
    local kind = type == 'sub' and subtitle_kind(track) or ''
    local rank = 0
    for token in spec:gmatch('[^,/+]+') do
        rank = rank + 1
        token = trim(token)
        local want = token_variant(token)
        if want then
            -- 简体/繁体等字幕变体只在轨道变体一致时计入顺序位。
            if type == 'sub' and kind == want then return rank end
        else
            local mapped = canonical_lang(token)
            if mapped ~= '' and (lang == mapped
                or hints:find(lower(token), 1, true)) then
                return rank
            end
        end
    end
    return math.huge
end

local function match_saved(saved, kind)
    if type(saved) ~= 'table' then return nil end
    if saved.off then return 'no' end
    local best, best_score = nil, -math.huge
    local ordinal = 0
    for _, track in ipairs(tracks(kind)) do
        ordinal = ordinal + 1
        local value = describe(track)
        if kind == 'sub' and saved.external == true
            and track_matches_reference(track, saved.external_ref) then
            return tostring(track.id)
        end
        local compatible = value.external == saved.external
            and value.forced == saved.forced
            and value.commentary == saved.commentary
            and (saved.lang == '' or value.lang == saved.lang)
            and (kind ~= 'sub' or saved.kind == '' or value.kind == saved.kind)
            and (kind ~= 'sub' or (saved.role or '') == value.role)
        local evidence = saved.lang ~= '' or (saved.title ~= '' and value.title == saved.title)
        if compatible and evidence then
            local score = (saved.title ~= '' and value.title == saved.title and 100 or 0)
                + (value.codec == saved.codec and 12 or 0)
                + (value.external == saved.external and 4 or 0)
                + (value.channels == saved.channels and 2 or 0)
                + (ordinal == saved.ordinal and 1 or 0)
            if score > best_score then best, best_score = tostring(track.id), score end
        end
    end
    return best
end

local function select_by_language(type)
    local best, best_rank = nil, math.huge
    for _, track in ipairs(tracks(type)) do
        local value = describe(track)
        local eligible = not value.commentary
            and (type ~= 'sub' or (not value.forced and value.role == ''))
        if eligible then
            local rank = language_rank(track, type)
            if rank < best_rank then best, best_rank = tostring(track.id), rank end
        end
    end
    return best
end

local function select_track(type, preference)
    if mp.get_property_native('option-info/' .. (type == 'audio' and 'aid' or 'sid')
        .. '/set-from-commandline') then
        return nil
    end
    return match_saved(preference, type) or select_by_language(type)
end

local function loaded_track_for_reference(reference)
    for _, track in ipairs(tracks('sub')) do
        if track.external and track_matches_reference(track, reference) then
            return track
        end
    end
end

local function reset_memory_state(preference)
    memory_restored = false
    memory_available = false
    local saved = type(preference) == 'table' and preference.external_ref or nil
    if type(preference) == 'table' and preference.external == true
        and type(saved) == 'table' then
        if saved.kind == 'local' then
            local path = resolve_external_reference(saved)
            memory_available = local_file_exists(path)
            memory_phase = memory_available and 'saved' or 'missing'
        else
            memory_phase = 'saved'
        end
    else
        memory_phase = 'idle'
    end
end

local function restore_saved_external(preference, force)
    if not loaded or (not data.tracks_enabled and not force) or not group_key then
        return false
    end
    if type(preference) ~= 'table' or preference.off
        or preference.external ~= true or type(preference.external_ref) ~= 'table' then
        return false
    end
    if mp.get_property_native('option-info/sid/set-from-commandline') then
        return false
    end
    local reference = preference.external_ref
    if reference.kind ~= 'local' then
        -- 网络引用只保留身份，不在本地脚本内触发下载或外部服务访问。
        memory_phase = 'saved'
        memory_available = false
        publish()
        return false
    end
    local path = resolve_external_reference(reference)
    if not local_file_exists(path) then
        memory_phase = 'missing'
        memory_available = false
        memory_restored = false
        publish()
        return false
    end
    memory_available = true
    local track = loaded_track_for_reference(reference)
    if not track then
        memory_phase = 'pending'
        publish()
        local expected = generation
        local ok, err = pcall(mp.command_native, {'sub-add', path, 'auto'})
        if not ok then
            msg.warn('恢复外部字幕失败：' .. tostring(err or path))
            memory_phase = 'missing'
            publish()
            return false
        end
        track = loaded_track_for_reference(reference)
        if not track and expected == generation then
            mp.add_timeout(.05, function()
                if expected ~= generation or not loaded then return end
                local late = loaded_track_for_reference(reference)
                if late then
                    restoring = true
                    pcall(mp.set_property, 'file-local-options/sid', tostring(late.id))
                    pcall(mp.set_property_bool, 'file-local-options/sub-visibility',
                        preference.visible ~= false)
                    memory_phase = 'restored'
                    memory_restored = true
                    restoring = false
                    publish()
                else
                    memory_phase = 'missing'
                    publish()
                end
            end)
            return false
        end
    end
    if not track then
        memory_phase = 'missing'
        memory_restored = false
        publish()
        return false
    end
    pcall(mp.set_property, 'file-local-options/sid', tostring(track.id))
    pcall(mp.set_property_bool, 'file-local-options/sub-visibility',
        preference.visible ~= false)
    memory_phase = 'restored'
    memory_restored = true
    initial.sid = track.id
    publish()
    return true
end

local function snapshot(type)
    local property = type == 'audio' and 'aid' or 'sid'
    local id = mp.get_property_native(property)
    if id == nil or id == false or id == 'no' then
        -- 手动禁用轨道时 options/aid 可能仍为 auto，必须直接记住关闭状态。
        return {off = true}
    end
    local ordinal = 0
    for _, track in ipairs(tracks(type)) do
        ordinal = ordinal + 1
        if tostring(track.id) == tostring(id) then
            local value = describe(track)
            value.ordinal = ordinal
            if type == 'sub' then
                value.visible = mp.get_property_native('sub-visibility') ~= false
                if value.external then
                    value.external_ref = source_reference(track)
                end
            end
            return value
        end
    end
end

local function canonical_path(value)
    local path = trim(value):gsub('\\', '/'):gsub('/+$', '')
    if path:match('^%a:/') or path:match('^//') then path = path:lower() end
    return path ~= '' and path or nil
end

local function parent_key(value)
    local path = canonical_path(value)
    if not path then return nil end
    local parent = path:match('^(.*)/[^/]+$')
    if not parent or parent == '' or parent:match('^%a:$') then return nil end
    return parent
end

source_reference = function(track)
    local filename = track and track['external-filename']
    if not filename or filename == '' then return nil end
    return memory_core.source_reference(
        mp.get_property('path', ''),
        filename,
        mp.get_property('working-directory', ''))
end

resolve_external_reference = function(reference)
    if type(reference) ~= 'table' or reference.kind ~= 'local' then return nil end
    return memory_core.resolve_reference(
        mp.get_property('path', ''),
        reference,
        mp.get_property('working-directory', ''))
end

local_file_exists = function(path)
    if not path then return false end
    local info = utils.file_info(path)
    return info ~= nil and info.is_file == true
end

track_matches_reference = function(track, reference)
    if type(track) ~= 'table' or type(reference) ~= 'table' then return false end
    if reference.kind == 'local' then
        local filename = track['external-filename']
        local target = resolve_external_reference(reference)
        return filename ~= nil and target ~= nil
            and memory_core.same_local(filename, target,
                mp.get_property('working-directory', ''))
    elseif reference.kind == 'remote' then
        return reference.uri ~= nil
            and tostring(track['external-filename'] or '') == reference.uri
    end
    return false
end

-- 混合目录播放列表无法靠父目录稳定归组；签名忽略顺序但保留绝对路径。
local function playlist_signature()
    local count = tonumber(mp.get_property_native('playlist-count')) or 0
    if count <= 1 then return nil end
    local paths = {}
    for index = 0, count - 1 do
        local path = canonical_path(mp.get_property('playlist/' .. index .. '/filename', ''))
        if not path then return nil end
        paths[#paths + 1] = path
    end
    table.sort(paths)
    return table.concat(paths, '\n')
end

local function current_group()
    local path = mp.get_property('path', '')
    if path == '' or path:find('://', 1, true) then return nil end
    local name = lower(mp.get_property('filename/no-ext', ''))
    local parent = parent_key(path)
    if not parent then return nil end
    local season = name:match('s(%d+)[%s._-]*e%d+')
        or name:match('第(%d+)季.-第%d+集')
    local series = name:match('^(.-)[%s._-]+s%d+[%s._-]*e%d+')
        or name:match('^(.-)第%d+季.-第%d+集')
        or name:match('^(.-)[%s._-]+ep?%d+')
        or name:match('^(.-)[%s._-]+%d+$')
        or name
    series = lower(series):gsub('%b[]', ' '):gsub('【.-】', ' ')
        :gsub('%(.-%)', ' '):gsub('[%s._%-]+', ' ')
    if series == '' then return nil end
    local value = parent .. '|' .. series .. (season and ('|s' .. tonumber(season)) or '')
    return value, {
        parent = parent,
        series = series,
        season = season and tonumber(season) or nil,
        playlist = playlist_signature(),
    }
end

local function group_data(create)
    if not group_key or not data.groups then return nil end
    local value = data.groups[group_key]
    if not value and group_info and group_info.playlist then
        -- 播放列表签名仅用于跨目录查找同一剧集同一季，不能把相邻季合并成同组。
        for key, candidate in pairs(data.groups) do
            local meta = type(candidate) == 'table' and candidate.meta
            if type(meta) == 'table' and meta.playlist == group_info.playlist
                and meta.series == group_info.series
                and meta.season == group_info.season then
                group_key, value = key, candidate
                break
            end
        end
    end
    if value and group_info and group_info.playlist then
        value.meta = type(value.meta) == 'table' and value.meta or {}
        if value.meta.playlist ~= group_info.playlist then
            value.meta.parent = group_info.parent
            value.meta.series = group_info.series
            value.meta.season = group_info.season
            value.meta.playlist = group_info.playlist
            persist()
        end
    end
    if not value and create then
        value = {}
        if group_info then
            value.meta = {
                parent = group_info.parent,
                series = group_info.series,
                season = group_info.season,
                playlist = group_info.playlist,
            }
        end
        data.groups[group_key] = value
    end
    return value
end

local function set_controls()
    mp.set_property_native(CONTROL, {
        trackselect = data.tracks_enabled == true,
        chapterskip = data.skip_enabled == true,
    })
end

publish = function()
    local pref = group_data(false) or {}
    local saved = type(pref.subtitle) == 'table' and pref.subtitle.external_ref or nil
    local current_sub = mp.get_property_native('current-tracks/sub')
    local current_ref = type(current_sub) == 'table' and current_sub.external
        and source_reference(current_sub) or nil
    local reference = saved or current_ref or {}
    local memory = {
        group = group_key or '',
        phase = memory_phase or 'idle',
        kind = reference.kind or '',
        path = reference.path or '',
        relative = reference.relative or '',
        uri = reference.uri or '',
        name = reference.name or '',
        available = memory_available == true,
        title = type(pref.subtitle) == 'table' and pref.subtitle.title or '',
        lang = type(pref.subtitle) == 'table' and pref.subtitle.lang or '',
        restored = memory_restored == true,
    }
    mp.set_property_native(MEMORY_REF, memory)
    mp.set_property_native(STATE, {
        epoch = generation,
        group = group_key or '',
        tracks_enabled = data.tracks_enabled == true,
        skip_enabled = data.skip_enabled == true,
        -- 供外部等待“已恢复稳定、可接收手动选择”的时刻，避免在恢复窗口内切轨。
        ready = loaded == true and armed == true and restoring ~= true,
        audio = pref.audio,
        subtitle = pref.subtitle,
        ranges = ranges,
        menu = MENU,
        memory = memory,
    })
    set_controls()
    if publish_editor then publish_editor() end
end

local function schedule_record(kind)
    local expected = generation
    if record_timers[kind] then record_timers[kind]:kill() end
    record_timers[kind] = mp.add_timeout(.20, function()
        record_timers[kind] = nil
        if closed or expected ~= generation or not armed or restoring
            or not data.tracks_enabled or not group_key then return end
        local value = snapshot(kind)
        if not value then return end
        local group = group_data(true)
        group[kind == 'audio' and 'audio' or 'subtitle'] = value
        if kind == 'sub' then
            memory_restored = false
            if value.external and type(value.external_ref) == 'table' then
                memory_phase = 'saved'
                memory_available = value.external_ref.kind == 'local'
                    and local_file_exists(resolve_external_reference(value.external_ref))
            else
                memory_phase = 'idle'
                memory_available = false
            end
        end
        persist()
        publish()
    end)
end

local function arm()
    if not loaded or not data.tracks_enabled then return end
    local expected = generation
    if arm_timer then arm_timer:kill() end
    arm_timer = mp.add_timeout(.50, function()
        arm_timer = nil
        if closed or expected ~= generation or not loaded then return end
        armed = true
        initial.aid = mp.get_property_native('aid')
        initial.sid = mp.get_property_native('sid')
        last_sub_pos = mp.get_property_number('sub-pos')
        publish()
        if manual_pending.audio then schedule_record('audio') end
        if manual_pending.sub then schedule_record('sub') end
    end)
end

local function apply_tracks()
    if not loaded or not data.tracks_enabled or not group_key then return end
    local pref = group_data(false) or {}
    restoring = true
    reset_memory_state(pref.subtitle)
    local aid = select_track('audio', pref.audio)
    local sid = select_track('sub', pref.subtitle)
    if aid and tostring(aid) ~= tostring(mp.get_property_native('aid')) then
        mp.set_property('file-local-options/aid', tostring(aid))
    end
    if sid then
        mp.set_property('file-local-options/sid', tostring(sid))
        mp.set_property_native('file-local-options/sub-visibility',
            pref.subtitle and pref.subtitle.visible ~= false)
    end
    if type(pref.subtitle) == 'table' and pref.subtitle.external == true
        and type(pref.subtitle.external_ref) == 'table' then
        local matched = loaded_track_for_reference(pref.subtitle.external_ref)
        if matched then
            memory_phase = 'restored'
            memory_restored = true
            memory_available = pref.subtitle.external_ref.kind == 'local'
        end
    end
    if type(pref.sub_pos) == 'number' then
        mp.set_property('file-local-options/sub-pos', tostring(pref.sub_pos))
    end
    initial.aid = mp.get_property_native('aid')
    initial.sid = mp.get_property_native('sid')
    last_sub_pos = mp.get_property_number('sub-pos')
    local expected = generation
    mp.add_timeout(.10, function()
        if expected ~= generation or not loaded then return end
        restore_saved_external(pref.subtitle)
        restoring = false
        arm()
        publish()
    end)
end

local function segment_kind(title)
    title = lower(title)
    if title:match('^op%d*$') or title:match('^opening') or title == 'intro'
        or title == '片头' or title == '片頭' or title == 'オープニング' then
        return 'intro'
    end
    if title:match('^ed%d*$') or title:match('^ending') or title:match('^credits')
        or title == 'outro' or title == '片尾' or title == 'エンディング' then
        return 'outro'
    end
end

local function infer_ranges()
    local chapters = mp.get_property_native('chapter-list') or {}
    local duration = mp.get_property_number('duration', 0)
    local result = {}
    if #chapters > 0 then
        mp.msg.verbose(string.format('章节推断：%d 个章节，时长 %.3f',
            #chapters, duration))
    end
    for index, chapter in ipairs(chapters) do
        local stop = chapters[index + 1] and chapters[index + 1].time or duration
        local kind = segment_kind(chapter.title)
        mp.msg.verbose(string.format('章节 %d：title=%q %.3f-%.3f',
            index, tostring(chapter.title), chapter.time, stop))
        if kind and stop - chapter.time >= 5 and stop - chapter.time <= 360
            and (kind == 'intro' and chapter.time <= 480 or kind == 'outro'
                and stop >= duration - 600) then
            result[#result + 1] = {kind = kind, start = chapter.time, stop = stop}
            mp.msg.verbose(string.format('章节匹配：%s %.3f-%.3f',
                kind, chapter.time, stop))
        end
    end
    return result
end

local function rebuild_ranges()
    local previous = ranges
    ranges = {}
    inferred = false
    if not loaded or not data.skip_enabled or not group_key then publish(); return end
    local group = group_data(false) or {}
    local selected = group.ranges
    if not group.ranges_explicit
        and (type(selected) ~= 'table' or #selected == 0) then
        -- 时长未知时先不推断，等 duration 就绪后再重建，避免片尾止点被算成 0。
        if mp.get_property_number('duration', 0) <= 0 then publish(); return end
        selected = infer_ranges()
        inferred = #selected > 0
        if inferred then
            group_data(true).ranges = selected
            persist()
        end
    end
    local duration = mp.get_property_number('duration', 0)
    for _, range in ipairs(selected or {}) do
        if type(range.start) == 'number' and type(range.stop) == 'number'
            and range.start >= 0 and range.stop > range.start
            and (duration <= 0 or range.stop <= duration + .01) then
            local value = {
                kind = range.kind, start = range.start, stop = range.stop,
                done = false,
            }
            -- 重建时保留同一区间的已跳过状态，避免 duration 变化导致重复跳过。
            for _, old in ipairs(previous) do
                if old.kind == value.kind and math.abs(old.start - value.start) < 1
                    and old.done then value.done = true end
            end
            ranges[#ranges + 1] = value
        end
    end
    publish()
end

local function skip_range(range, automatic)
    if not range then return false end
    local position = mp.get_property_number('time-pos', range.start) or range.start
    range.done = true
    last_skip = {
        path = mp.get_property('path', ''),
        position = position,
        kind = range.kind,
        generation = generation,
        automatic = automatic == true,
    }
    self_seek = true
    mp.commandv('seek', tostring(range.stop + .05), 'absolute+exact')
    mp.osd_message((range.kind == 'intro' and '已跳过片头' or '已跳过片尾')
        .. ' · 可撤销', 2.5)
    publish()
    return true
end

local function on_time_pos(_, position)
    if not loaded or not data.skip_enabled or not position or editor then return end
    for _, range in ipairs(ranges) do
        if not range.done and position >= range.start and position < range.stop - .05 then
            skip_range(range, true)
            return
        end
    end
end

local render_editor, bind_editor, unbind_editor
local cancel_editor, begin_editor, confirm_editor
local move_handle, on_editor_mouse
local editor_mouse_observed = false
local editor_message = ''

local function format_clock(value)
    value = math.max(0, math.floor((tonumber(value) or 0) + .5))
    local hours = math.floor(value / 3600)
    local minutes = math.floor(value % 3600 / 60)
    local seconds = value % 60
    if hours > 0 then
        return string.format('%02d:%02d:%02d', hours, minutes, seconds)
    end
    return string.format('%02d:%02d', minutes, seconds)
end

local function editor_kind()
    if not editor then return '' end
    return editor.selected <= 2 and 'intro' or 'outro'
end

publish_editor = function()
    local active = editor ~= nil
    local current_path = mp.get_property('path', '')
    local can_undo = last_skip ~= nil and last_skip.path == current_path
        and last_skip.generation == generation
    local selected = active and editor.selected or 0
    local kind = active and editor_kind() or ''
    local start_time = active and editor.values[selected] or 0
    local stop_time = active and editor.values[selected] or 0
    local state = {
        active = active,
        editing = active,
        selected = selected,
        kind = kind,
        start = start_time,
        stop = stop_time,
        values = active and editor.values or {0, 0, 0, 0},
        intro = active and editor.intro or false,
        outro = active and editor.outro or false,
        duration = active and editor.duration or mp.get_property_number('duration', 0) or 0,
        dragging = active and dragging or false,
        can_undo = can_undo,
        undo_kind = can_undo and last_skip.kind or '',
        auto_skip = data.skip_enabled == true,
        message = editor_message,
    }
    mp.set_property_native(EDITOR_STATE, state)
    mp.set_property_bool('user-data/skip-editor/active', active)
    mp.set_property_bool('user-data/skip-editor/editing', active)
    mp.set_property_number('user-data/skip-editor/selected', selected)
    mp.set_property('user-data/skip-editor/kind', kind)
    if active then
        mp.set_property_number('user-data/skip-editor/start', editor.values[1])
        mp.set_property_number('user-data/skip-editor/stop', editor.values[2])
    else
        mp.set_property_number('user-data/skip-editor/start', 0)
        mp.set_property_number('user-data/skip-editor/stop', 0)
    end
    mp.set_property_bool('user-data/skip-editor/can-undo', can_undo)
    mp.set_property('user-data/skip-editor/undo-kind',
        can_undo and last_skip.kind or '')
    mp.set_property_bool('user-data/skip-editor/auto-skip', data.skip_enabled == true)
    mp.set_property('user-data/skip-editor/message', editor_message)
end

local function editor_geometry()
    local width, height = mp.get_osd_size()
    if not width or width <= 0 or height <= 0 then
        local dimensions = mp.get_property_native('osd-dimensions') or {}
        width, height = dimensions.w, dimensions.h
    end
    if not width or not height or width <= 0 or height <= 0 then return nil end
    return {
        width = width,
        height = height,
        x1 = 48,
        x2 = math.max(96, width - 48),
        y = math.max(90, height - 112),
    }
end

move_handle = function(index, value, keep_selection)
    if not editor then return false end
    index, value = tonumber(index), tonumber(value)
    if not index or index < 1 or index > 4 or not value or value ~= value then
        return false
    end
    local duration = editor.duration or 0
    value = math.max(0, math.min(duration, value))
    if index % 2 == 1 then
        value = math.min(value, editor.values[index + 1] - EDITOR_MIN_RANGE)
    else
        value = math.max(value, editor.values[index - 1] + EDITOR_MIN_RANGE)
    end
    value = math.max(0, math.min(duration, value))
    editor.values[index] = value
    if index <= 2 then editor.intro = true else editor.outro = true end
    if not keep_selection then editor.selected = index end
    render_editor()
    publish()
    return true
end

render_editor = function()
    publish_editor()
    if not editor then
        if overlay then
            overlay.data = ''
            overlay:update()
        end
        return
    end
    if not overlay or not ass_ok or not assdraw then return end
    local geometry = editor_geometry()
    if not geometry then return end
    local width, height = geometry.width, geometry.height
    local x1, x2, y = geometry.x1, geometry.x2, geometry.y
    local scale = math.max(.8, math.min(width / 1280, height / 720))
    local duration = math.max(.001, editor.duration or 0)
    local draw = assdraw.ass_new()
    local font = mp.get_property('osd-font', 'HarmonyOS Sans SC') or 'HarmonyOS Sans SC'

    draw:new_event()
    draw:append(string.format(
        '{\\an7\\pos(0,0)\\p1\\bord0\\shad0\\1c&H141414&\\1a&H18&}m %d %d l %d %d l %d %d l %d %d{\\p0}',
        0, math.max(0, y - 72), width, math.max(0, y - 72),
        width, math.min(height, y + 58), 0, math.min(height, y + 58)))
    draw:new_event()
    draw:pos(width / 2, 28 * scale)
    draw:append(string.format(
        '{\\an8\\fn%s\\fs%.0f\\bord1.5\\shad0\\1c&HFFFFFF&\\1a&H08&}编辑片头片尾 · 拖动进度条手柄 · Enter 保存 / Esc 取消',
        font, 20 * scale))
    draw:new_event()
    draw:pos(width / 2, 58 * scale)
    draw:append(string.format(
        '{\\an8\\fn%s\\fs%.0f\\bord1.2\\shad0\\1c&HDADADA&\\1a&H18&}Tab / 1-4 选择 · ← → 微调 · Shift 5 秒 · I/O 启用 · P 预览',
        font, 15 * scale))

    local function xpos(value)
        return x1 + (value / duration) * (x2 - x1)
    end

    local function bar(start_time, stop_time, color)
        local left, right = xpos(start_time), xpos(stop_time)
        if right - left < 3 then right = math.min(x2, left + 3) end
        draw:new_event()
        draw:append(string.format(
            '{\\an7\\pos(0,0)\\p1\\bord0\\shad0\\1c&H%s&\\1a&H38&}m %.1f %.1f l %.1f %.1f l %.1f %.1f l %.1f %.1f{\\p0}',
            color, left, y - 4, right, y - 4, right, y + 4, left, y + 4))
    end

    draw:new_event()
    draw:append(string.format(
        '{\\an7\\pos(0,0)\\p1\\bord0\\shad0\\1c&H505050&\\1a&H20&}m %d %d l %d %d l %d %d l %d %d{\\p0}',
        x1, y - 2, x2, y - 2, x2, y + 2, x1, y + 2))
    if editor.intro then bar(editor.values[1], editor.values[2], 'FFB866') end
    if editor.outro then bar(editor.values[3], editor.values[4], '66CCFF') end

    for index = 1, 4 do
        local position = xpos(editor.values[index])
        local selected = index == editor.selected
        local color = selected and '66E0FF' or (index <= 2 and 'FFB866' or '66CCFF')
        local half = selected and 5 or 3
        draw:new_event()
        draw:append(string.format(
            '{\\an7\\pos(0,0)\\p1\\bord0\\shad0\\1c&H%s&\\1a&H00&}m %.1f %d l %.1f %d l %.1f %d l %.1f %d{\\p0}',
            color, position - half, y - 20, position + half, y - 20,
            position + half, y + 20, position - half, y + 20))
    end
    draw:new_event()
    draw:pos(x1, y + 31)
    draw:append(string.format(
        '{\\an7\\fn%s\\fs%.0f\\bord1.2\\shad0\\1c&HFFB866&\\1a&H08&}%s片头 %s – %s',
        font, 15 * scale, editor.intro and '● ' or '○ ',
        format_clock(editor.values[1]), format_clock(editor.values[2])))
    draw:new_event()
    draw:pos(x2, y + 31)
    draw:append(string.format(
        '{\\an9\\fn%s\\fs%.0f\\bord1.2\\shad0\\1c&H66CCFF&\\1a&H08&}%s片尾 %s – %s',
        font, 15 * scale, editor.outro and '● ' or '○ ',
        format_clock(editor.values[3]), format_clock(editor.values[4])))
    local selected_text = editor_kind() == 'intro'
        and (editor.selected == 1 and '片头开始' or '片头结束')
        or (editor.selected == 3 and '片尾开始' or '片尾结束')
    draw:new_event()
    draw:pos(width / 2, y + 55)
    draw:append(string.format(
        '{\\an8\\fn%s\\fs%.0f\\bord1.2\\shad0\\1c&HFFFFFF&\\1a&H08&}%s：%s',
        font, 15 * scale, selected_text, format_clock(editor.values[editor.selected])))
    overlay.res_x = width
    overlay.res_y = height
    overlay.data = draw.text
    overlay:update()
end

on_editor_mouse = function(_, position)
    if not editor or not dragging then return end
    local geometry = editor_geometry()
    if not geometry then return end
    local width = geometry.x2 - geometry.x1
    local mouse_x = position and position.x or 0
    local value = (mouse_x - geometry.x1) / width * editor.duration
    move_handle(editor.selected, value, true)
end

unbind_editor = function()
    for _, name in ipairs(editor_bindings) do
        pcall(mp.remove_key_binding, name)
    end
    editor_bindings = {}
    mp.flush_keybindings()
    if editor_mouse_observed then
        mp.unobserve_property(on_editor_mouse)
        editor_mouse_observed = false
    end
    dragging = false
end

bind_editor = function()
    unbind_editor()
    local function add(key, callback, options)
        local name = 'episode-skip-editor-' .. key:gsub('[^%w]', '_')
        mp.add_forced_key_binding(key, name, callback, options)
        editor_bindings[#editor_bindings + 1] = name
    end
    add('TAB', function()
        if editor then editor.selected = editor.selected % 4 + 1; render_editor() end
    end, {repeatable = true})
    for index = 1, 4 do
        local handle = index
        add(tostring(index), function()
            if editor then editor.selected = handle; render_editor() end
        end)
    end
    add('I', function()
        if not editor then return end
        editor.intro = not editor.intro
        editor.selected = 2
        render_editor()
    end)
    add('O', function()
        if not editor then return end
        editor.outro = not editor.outro
        editor.selected = 4
        render_editor()
    end)
    add('P', function()
        if not editor then return end
        self_seek = true
        mp.commandv('seek', tostring(editor.values[editor.selected]), 'absolute+exact')
    end)
    add('ENTER', function() confirm_editor() end)
    add('KP_ENTER', function() confirm_editor() end)
    add('ESC', function() cancel_editor(true) end)
    add('LEFT', function()
        if editor then move_handle(editor.selected,
            editor.values[editor.selected] - 1, true) end
    end, {repeatable = true})
    add('RIGHT', function()
        if editor then move_handle(editor.selected,
            editor.values[editor.selected] + 1, true) end
    end, {repeatable = true})
    add('Shift+LEFT', function()
        if editor then move_handle(editor.selected,
            editor.values[editor.selected] - 5, true) end
    end, {repeatable = true})
    add('Shift+RIGHT', function()
        if editor then move_handle(editor.selected,
            editor.values[editor.selected] + 5, true) end
    end, {repeatable = true})
    add('MBTN_LEFT', function(event)
        if not editor then return end
        if event.event == 'up' or event.event == 'release' then
            dragging = false
            publish()
            return
        end
        if event.event ~= 'down' and event.event ~= 'press' then return end
        local geometry = editor_geometry()
        if not geometry then return end
        local mouse = mp.get_property_native('mouse-pos') or {}
        local mouse_x, mouse_y = mouse.x or 0, mouse.y or 0
        if math.abs(mouse_y - geometry.y) > 50 then return end
        local nearest, distance = nil, 28
        local width = geometry.x2 - geometry.x1
        for index = 1, 4 do
            local handle_x = geometry.x1 + editor.values[index] / editor.duration * width
            local delta = math.abs(mouse_x - handle_x)
            if delta < distance then nearest, distance = index, delta end
        end
        if nearest then
            editor.selected = nearest
            dragging = true
            render_editor()
            on_editor_mouse(nil, mouse)
        end
    end, {complex = true})
    add('MBTN_RIGHT', function(event)
        if event.event == 'down' or event.event == 'press' then cancel_editor(true) end
    end, {complex = true})
    mp.observe_property('mouse-pos', 'native', on_editor_mouse)
    editor_mouse_observed = true
end

cancel_editor = function(show_feedback)
    if not editor then
        if show_feedback then editor_message = '当前没有进行中的片头片尾编辑'; publish() end
        return false
    end
    local restore_pause = editor.was_paused
    editor, dragging = nil, false
    unbind_editor()
    if restore_pause ~= nil then mp.set_property_bool('pause', restore_pause) end
    editor_message = show_feedback and '已取消片头片尾编辑' or ''
    if show_feedback then mp.osd_message(editor_message, 2) end
    render_editor()
    publish()
    return true
end

begin_editor = function()
    if editor then return true end
    local duration = mp.get_property_number('duration', 0) or 0
    if duration < EDITOR_MIN_RANGE * 2 then
        editor_message = '当前视频时长不足，无法编辑片头片尾'
        mp.osd_message(editor_message, 2.5)
        publish()
        return false
    end
    if not group_key then
        editor_message = '当前文件无法识别同季分组'
        mp.osd_message(editor_message, 2.5)
        publish()
        return false
    end
    local group = group_data(false) or {}
    local source = type(group.ranges) == 'table' and group.ranges or ranges
    local values = {
        0,
        math.min(90, duration),
        math.max(0, duration - 120),
        duration,
    }
    if values[2] - values[1] < EDITOR_MIN_RANGE then values[2] = duration end
    if values[4] - values[3] < EDITOR_MIN_RANGE then values[3] = 0 end
    local intro, outro = #source == 0, false
    for _, range in ipairs(source or {}) do
        if range.kind == 'intro' then
            values[1], values[2] = tonumber(range.start) or 0, tonumber(range.stop) or values[2]
            intro = true
        elseif range.kind == 'outro' then
            values[3], values[4] = tonumber(range.start) or values[3], tonumber(range.stop) or duration
            outro = true
        end
    end
    editor = {
        values = values,
        intro = intro,
        outro = outro,
        selected = intro and 2 or 4,
        duration = duration,
        was_paused = mp.get_property_bool('pause', false),
    }
    mp.set_property_bool('pause', true)
    editor_message = '拖动时间轴手柄或使用方向键调整，Enter 保存，Esc 取消'
    bind_editor()
    -- 编辑状态发布前即接管 Esc、方向键和鼠标。
    mp.flush_keybindings()
    render_editor()
    publish()
    return true
end

confirm_editor = function()
    if not editor then return begin_editor() end
    local result = {}
    if editor.intro then
        if editor.values[2] - editor.values[1] < EDITOR_MIN_RANGE then
            editor_message = '片头结束必须晚于开始至少 ' .. EDITOR_MIN_RANGE .. ' 秒'
            mp.osd_message(editor_message, 3)
            publish()
            return false
        end
        result[#result + 1] = {
            kind = 'intro', start = editor.values[1], stop = editor.values[2],
        }
    end
    if editor.outro then
        if editor.values[4] - editor.values[3] < EDITOR_MIN_RANGE then
            editor_message = '片尾结束必须晚于开始至少 ' .. EDITOR_MIN_RANGE .. ' 秒'
            mp.osd_message(editor_message, 3)
            publish()
            return false
        end
        result[#result + 1] = {
            kind = 'outro', start = editor.values[3], stop = editor.values[4],
        }
    end
    if #result == 0 then
        editor_message = '至少启用片头或片尾中的一个区间'
        mp.osd_message(editor_message, 3)
        publish()
        return false
    end
    local group = group_data(true)
    group.ranges = result
    group.ranges_explicit = true
    persist()
    local position = mp.get_property_number('time-pos', 0) or 0
    editor_message = ''
    cancel_editor(false)
    rebuild_ranges()
    for _, range in ipairs(ranges) do
        if position >= range.start and position <= range.stop then range.done = true end
    end
    editor_message = string.format('已保存本季片头片尾：%s / %s',
        #result >= 1 and (format_clock(result[1].start) .. '–' .. format_clock(result[1].stop)) or '未设置',
        #result >= 2 and (format_clock(result[2].start) .. '–' .. format_clock(result[2].stop)) or '未设置')
    mp.osd_message(editor_message, 2.5)
    publish()
    return true
end

local function undo_skip()
    local current_path = mp.get_property('path', '')
    if not last_skip or last_skip.path ~= current_path
        or last_skip.generation ~= generation then
        editor_message = '当前没有可撤销的本次跳过'
        mp.osd_message(editor_message, 2)
        publish()
        return false
    end
    local record = last_skip
    last_skip = nil
    for _, range in ipairs(ranges) do
        if range.kind == record.kind or (record.position >= range.start
            and record.position <= range.stop) then
            range.done = true
        end
    end
    self_seek = true
    mp.commandv('seek', tostring(record.position), 'absolute+exact')
    editor_message = '已撤销本次跳过，并回到跳过前位置'
    mp.osd_message(editor_message, 2.5)
    publish()
    return true
end

local function skip_now()
    if editor then
        editor_message = '编辑期间不执行片段跳过'
        mp.osd_message(editor_message, 2)
        publish()
        return false
    end
    local position = mp.get_property_number('time-pos', 0) or 0
    for _, range in ipairs(ranges) do
        if position >= range.start - .5 and position < range.stop then
            return skip_range(range, false)
        end
    end
    editor_message = '当前位置不在片头或片尾区间内'
    mp.osd_message(editor_message, 2)
    publish()
    return false
end

local function remove_range(kind)
    kind = tostring(kind or ''):lower()
    if kind ~= 'intro' and kind ~= 'outro' then return false end
    if not group_key then
        editor_message = '当前文件无法识别同季分组'
        mp.osd_message(editor_message, 2.5)
        publish()
        return false
    end
    local group = group_data(true)
    local source = type(group.ranges) == 'table' and group.ranges or ranges
    local result, removed = {}, false
    for _, range in ipairs(source or {}) do
        if range.kind == kind then
            removed = true
        else
            result[#result + 1] = {
                kind = range.kind, start = range.start, stop = range.stop,
            }
        end
    end
    if not removed then
        editor_message = kind == 'intro' and '本季没有片头区间' or '本季没有片尾区间'
        mp.osd_message(editor_message, 2)
        publish()
        return false
    end
    group.ranges = result
    group.ranges_explicit = true
    persist()
    if editor and ((kind == 'intro' and editor.intro) or (kind == 'outro' and editor.outro)) then
        if kind == 'intro' then editor.intro = false else editor.outro = false end
        render_editor()
    end
    rebuild_ranges()
    editor_message = kind == 'intro' and '已删除本季片头区间' or '已删除本季片尾区间'
    mp.osd_message(editor_message, 2)
    publish()
    return true
end

local function reset_file()
    generation = generation + 1
    loaded, restoring, armed = false, false, false
    if arm_timer then arm_timer:kill(); arm_timer = nil end
    if memory_timer then memory_timer:kill(); memory_timer = nil end
    for _, timer in pairs(record_timers) do timer:kill() end
    record_timers = {}
    ranges, inferred, self_seek = {}, false, false
    group_key, group_info = nil, nil
    initial = {}
    manual_pending = {}
    last_sub_pos = nil
    last_skip = nil
    memory_phase, memory_available, memory_restored = 'idle', false, false
    if editor then
        editor, dragging = nil, false
        unbind_editor()
        if overlay then
            overlay.data = ''
            overlay:update()
        end
    end
    editor_message = ''
end

local function activate_file()
    if closed then return end
    loaded = true
    group_key, group_info = current_group()
    initial.aid = mp.get_property_native('aid')
    initial.sid = mp.get_property_native('sid')
    if data.tracks_enabled then apply_tracks() else arm() end
    rebuild_ranges()
    publish()
    mp.add_timeout(0, function()
        if loaded then on_time_pos(nil, mp.get_property_number('time-pos', 0)) end
    end)
    mp.add_timeout(.10, function()
        if loaded then rebuild_ranges();
            on_time_pos(nil, mp.get_property_number('time-pos', 0))
        end
    end)
    mp.add_timeout(.35, function()
        if loaded then rebuild_ranges();
            on_time_pos(nil, mp.get_property_number('time-pos', 0))
        end
    end)
end

local function set_tracks(value)
    data.tracks_enabled = value == true
    persist()
    publish()
    armed = false
    if data.tracks_enabled then apply_tracks() end
end

local function set_skip(value)
    data.skip_enabled = value == true
    persist()
    publish()
    rebuild_ranges()
end

local function save_range(kind)
    if not group_key then return mp.osd_message('当前文件无法识别同季分组', 3) end
    local position = mp.get_property_number('time-pos', 0)
    local duration = mp.get_property_number('duration', 0)
    if not position or duration <= 0 then return end
    local range = kind == 'intro'
        and {kind = 'intro', start = 0, stop = position}
        or {kind = 'outro', start = position, stop = duration}
    if range.stop - range.start < 1 then return end
    local value = group_data(true)
    value.ranges = value.ranges or {}
    for index = #value.ranges, 1, -1 do
        if value.ranges[index].kind == kind then table.remove(value.ranges, index) end
    end
    value.ranges[#value.ranges + 1] = range
    value.ranges_explicit = true
    persist()
    rebuild_ranges()
    mp.osd_message(kind == 'intro' and '已记忆本季片头' or '已记忆本季片尾', 2)
end

local function clear_ranges()
    local value = group_data(true)
    value.ranges = {}
    -- 明确清除后不再按章节自动推断，否则有章节的影片会立刻恢复旧区间。
    value.ranges_explicit = true
    persist()
    rebuild_ranges()
    mp.osd_message('已清除本季片头片尾记忆', 2)
end

local function forget_subtitle_memory()
    if not group_key then
        editor_message = '当前文件无法识别同季分组'
        mp.osd_message(editor_message, 2.5)
        publish()
        return false
    end
    local group = group_data(true)
    local forgot = false
    if type(group.subtitle) == 'table' and type(group.subtitle.external_ref) == 'table' then
        group.subtitle.external_ref = nil
        forgot = true
    end
    if not forgot then
        editor_message = '本季没有保存外部字幕身份'
        mp.osd_message(editor_message, 2)
        publish()
        return false
    end
    persist()
    memory_phase = 'cleared'
    memory_available = false
    memory_restored = false
    editor_message = '已清除本季外部字幕身份记忆'
    mp.osd_message(editor_message, 2)
    publish()
    return true
end

local function restore_subtitle_memory()
    if not loaded or not group_key then
        editor_message = '当前文件尚未完成加载'
        mp.osd_message(editor_message, 2)
        publish()
        return false
    end
    local preference = group_data(false)
    preference = type(preference) == 'table' and preference.subtitle or nil
    local restored = restore_saved_external(preference, true)
    if not restored then
        editor_message = '没有可恢复的本地外部字幕'
        mp.osd_message(editor_message, 2.5)
        publish()
    else
        editor_message = '已按保存身份恢复外部字幕'
        mp.osd_message(editor_message, 2)
    end
    return restored
end

local function open_menu()
    local function item(title, action, hint)
        return {
            title = title,
            hint = hint,
            value = {'script-message-to', SCRIPT, 'menu-action', action},
            keep_open = true,
        }
    end
    local value = {
        type = 'episode_preferences',
        title = '本季选轨与片头片尾',
        items = {
            item('同季音轨和字幕记忆', 'toggle-tracks',
                data.tracks_enabled and '已开启' or '已关闭'),
            item('自动跳过片头片尾', 'toggle-skip',
                data.skip_enabled and '已开启' or '已关闭'),
            {title = '音轨语言顺序', hint = data.audio_order, selectable = false},
            {title = '字幕语言顺序', hint = data.subtitle_order, selectable = false},
            item('将当前位置设为本季片头结束', 'mark-intro',
                ranges[1] and ranges[1].kind == 'intro' and '覆盖现有片头' or ''),
            item('将当前位置设为本季片尾开始', 'mark-outro',
                ranges[#ranges] and ranges[#ranges].kind == 'outro' and '覆盖现有片尾' or ''),
            item('清除本季片头片尾记忆', 'clear-ranges'),
        },
    }
    mp.set_property_native(MENU, value)
    mp.commandv('script-message-to', 'uosc', 'open-menu',
        utils.format_json(value))
end

local function menu_action(command)
    if command == 'toggle-tracks' then set_tracks(not data.tracks_enabled)
    elseif command == 'toggle-skip' then set_skip(not data.skip_enabled)
    elseif command == 'mark-intro' then save_range('intro')
    elseif command == 'mark-outro' then save_range('outro')
    elseif command == 'clear-ranges' then clear_ranges()
    else return end
    if mp.get_property_native('user-data/uosc/menu/type') == 'episode_preferences' then
        open_menu()
    end
end

read_data()
set_controls()
publish()

mp.register_script_message('menu', open_menu)
mp.register_script_message('menu-action', menu_action)
mp.register_script_message('enable-tracks', function() set_tracks(true) end)
mp.register_script_message('disable-tracks', function() set_tracks(false) end)
mp.register_script_message('enable-skip', function() set_skip(true) end)
mp.register_script_message('disable-skip', function() set_skip(false) end)
mp.register_script_message('set-audio-order', function(value)
    if type(value) == 'string' and trim(value) ~= '' then
        data.audio_order = trim(value)
        persist()
        apply_tracks()
        publish()
    end
end)
mp.register_script_message('set-subtitle-order', function(value)
    if type(value) == 'string' and trim(value) ~= '' then
        data.subtitle_order = trim(value)
        persist()
        apply_tracks()
        publish()
    end
end)
mp.register_script_message('forget-subtitle-memory', forget_subtitle_memory)
mp.register_script_message('restore-external', restore_subtitle_memory)
mp.register_script_message('refresh-subtitle-memory', function()
    publish()
end)

local function select_editor_handle(index)
    index = tonumber(index)
    if not editor or not index or index < 1 or index > 4 then return false end
    editor.selected = index
    render_editor()
    publish()
    return true
end

local function editor_toggle_auto()
    set_skip(not data.skip_enabled)
    editor_message = data.skip_enabled and '自动跳过片头片尾：开' or '自动跳过片头片尾：关'
    mp.osd_message(editor_message, 2)
    publish()
end

local function editor_refresh()
    rebuild_ranges()
    editor_message = '已刷新本季片头片尾区间'
    mp.osd_message(editor_message, 2)
    publish()
end

mp.register_script_message('editor-edit', begin_editor)
mp.register_script_message('editor-confirm', confirm_editor)
mp.register_script_message('editor-cancel', function() cancel_editor(true) end)
mp.register_script_message('editor-undo', undo_skip)
mp.register_script_message('editor-remove-range', remove_range)
mp.register_script_message('editor-clear', clear_ranges)
mp.register_script_message('editor-toggle-auto', editor_toggle_auto)
mp.register_script_message('editor-refresh', editor_refresh)
mp.register_script_message('editor-select-handle', select_editor_handle)
mp.register_script_message('editor-move-handle', function(index, value)
    return move_handle(index, value, false)
end)
mp.register_script_message('editor-skip-now', skip_now)

mp.register_script_message('edit', begin_editor)
mp.register_script_message('confirm', confirm_editor)
mp.register_script_message('cancel', function() cancel_editor(true) end)
mp.register_script_message('undo', undo_skip)
mp.register_script_message('remove-range', remove_range)
mp.register_script_message('clear-ranges', clear_ranges)
mp.register_script_message('toggle-auto', editor_toggle_auto)
mp.register_script_message('refresh', editor_refresh)
mp.register_script_message('select-handle', select_editor_handle)
mp.register_script_message('move-handle', function(index, value)
    return move_handle(index, value, false)
end)
mp.register_script_message('skip-now', skip_now)
mp.add_key_binding(nil, 'menu', open_menu)

mp.register_event('start-file', reset_file)
mp.register_event('file-loaded', activate_file)
mp.register_event('seek', function()
    if self_seek then self_seek = false; return end
    if last_skip then
        last_skip = nil
        publish()
    end
    local position = mp.get_property_number('time-pos', 0)
    for _, range in ipairs(ranges) do
        if position >= range.start and position < range.stop then range.done = true end
    end
end)
mp.observe_property('time-pos', 'number', on_time_pos)
mp.observe_property('chapter-list', 'native', function()
    if loaded and data.skip_enabled then
        rebuild_ranges()
        on_time_pos(nil, mp.get_property_number('time-pos', 0))
    end
end)
mp.observe_property('duration', 'number', function()
    if loaded and data.skip_enabled then
        rebuild_ranges()
        on_time_pos(nil, mp.get_property_number('time-pos', 0))
    end
end)
mp.observe_property('aid', 'native', function(_, value)
    if restoring or not loaded then return end
    if not armed then
        if initial.aid ~= nil and tostring(value) ~= tostring(initial.aid) then
            manual_pending.audio = true
        end
        return
    end
    if tostring(value) ~= tostring(initial.aid) then schedule_record('audio') end
end)
mp.observe_property('sid', 'native', function(_, value)
    if restoring or not loaded then return end
    if not armed then
        if initial.sid ~= nil and tostring(value) ~= tostring(initial.sid) then
            manual_pending.sub = true
        end
        return
    end
    if tostring(value) ~= tostring(initial.sid) then schedule_record('sub') end
end)
mp.observe_property('sub-pos', 'number', function(_, value)
    if not loaded or restoring or not data.tracks_enabled or not group_key
        or type(value) ~= 'number' then return end
    if last_sub_pos == nil then last_sub_pos = value; return end
    if math.abs(value - last_sub_pos) < .01 then return end
    last_sub_pos = value
    if record_timers.sub_pos then record_timers.sub_pos:kill() end
    local expected = generation
    record_timers.sub_pos = mp.add_timeout(.20, function()
        record_timers.sub_pos = nil
        if closed or expected ~= generation or not loaded or restoring
            or not data.tracks_enabled then return end
        local group = group_data(true)
        group.sub_pos = value
        persist()
        publish()
    end)
end)
mp.register_event('shutdown', function()
    closed = true
    reset_file()
end)
