--[[
  单核心 MVC 3D 候选脚本。

  只对真实 MVC、容器立体标记或明确的 3D 文件名生效。普通 2D 视频不添加
  着色器、不修改显示比例、不插入元数据滤镜。脚本只管理自己的着色器路径、
  glsl-shader-opts 键、video-aspect-override 和一个带专用 label 的格式滤镜，
  保留 quality.lua 及其他脚本管理的滤镜与着色器。

  script-message：
    mvc-3d-status                 显示当前状态
    mvc-3d-cycle                  在常用输出模式间循环
    mvc-3d-set <mode>             auto/off/2d_left/sbs_full/sbs_half/
                                  tab_full/tab_half/anaglyph/row_interleaved
    mvc-3d-swap [yes|no|toggle]   交换左右眼
    mvc-3d-input [auto|sbs2l|sbs2r|ab2l|ab2r]
                                  当前文件手动指定输入包装，切文件恢复 auto
    mvc-3d-refresh                重新探测当前视频

  user-data/mvc-3d/state 保存可供菜单和总集成读取的完整状态。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'
local options = require 'mp.options'

local o = {
    mode = 'auto',
    swap = false,
    detect_filename = true,
    manage_stereo_metadata = true,
}
options.read_options(o, 'mvc-3d')

local VALID_MODES = {
    auto = true, off = true, ['2d_left'] = true,
    sbs_full = true, sbs_half = true,
    tab_full = true, tab_half = true,
    anaglyph = true, row_interleaved = true,
}
local CYCLE_MODES = { 'auto', '2d_left', 'sbs_half', 'tab_half', 'anaglyph' }
local OUT_CODE = {
    ['2d_left'] = 1, sbs_full = 2, sbs_half = 3,
    tab_full = 4, tab_half = 5, anaglyph = 6, row_interleaved = 7,
}
local INPUT_PACK = {
    sbs2l = { code = 0, packing = 'sbs2l', tab = false },
    sbsl = { code = 0, packing = 'sbs2l', tab = false },
    side_by_side_left = { code = 0, packing = 'sbs2l', tab = false },
    sbs = { code = 0, packing = 'sbs2l', tab = false },
    sbs2r = { code = 1, packing = 'sbs2r', tab = false },
    sbsr = { code = 1, packing = 'sbs2r', tab = false },
    side_by_side_right = { code = 1, packing = 'sbs2r', tab = false },
    ab2l = { code = 2, packing = 'ab2l', tab = true },
    abl = { code = 2, packing = 'ab2l', tab = true },
    tabl = { code = 2, packing = 'ab2l', tab = true },
    top_bottom_left = { code = 2, packing = 'ab2l', tab = true },
    ab2r = { code = 3, packing = 'ab2r', tab = true },
    abr = { code = 3, packing = 'ab2r', tab = true },
    tabr = { code = 3, packing = 'ab2r', tab = true },
    top_bottom_right = { code = 3, packing = 'ab2r', tab = true },
}
local MANUAL_INPUTS = {
    sbs2l = INPUT_PACK.sbs2l, sbsl = INPUT_PACK.sbs2l,
    sbs2r = INPUT_PACK.sbs2r, sbsr = INPUT_PACK.sbs2r,
    ab2l = INPUT_PACK.ab2l, abl = INPUT_PACK.ab2l,
    ab2r = INPUT_PACK.ab2r, abr = INPUT_PACK.ab2r,
}
local META_LABEL = 'mvc-3d-meta'

local function expand(path)
    local result = mp.command_native({ 'expand-path', path })
    if path:sub(1, 3) == '~~/' and result == path:sub(4) then
        local directory = mp.get_script_directory()
            or utils.split_path(debug.getinfo(1, 'S').source:gsub('^@', ''))
        return utils.join_path(directory, '../' .. path:sub(4))
    end
    return result
end

local SHADER_PATH = expand('~~/shaders/vision-3d-output.glsl')
local manual_input = 'auto'
local source_cache = nil
local source_cache_key = nil
local aspect_base = nil
local aspect_to = nil
local meta_filter_owned = false
local shader_attached = false
local update_scheduled = false
local pending_refresh = false
local last_state_json = nil

local function list_prop(name)
    local value = mp.get_property_native(name, {})
    return type(value) == 'table' and value or {}
end

local function canon_path(path)
    return tostring(path or ''):gsub('/', '\\'):lower()
end

local function is_own_shader(path)
    local p = tostring(path or '')
    if canon_path(p) == canon_path(SHADER_PATH) then
        return true
    end
    if p:sub(1, 3) == '~~/' then
        return canon_path(expand(p)) == canon_path(SHADER_PATH)
    end
    return false
end

local function detect_mvc_decoder()
    local decs = mp.get_property_native('decoder-list')
    if type(decs) ~= 'table' then
        return false
    end
    for _, entry in ipairs(decs) do
        if type(entry) == 'table' then
            local text = (tostring(entry.driver or entry.decoder or '') .. ' '
                .. tostring(entry.desc or entry.description or '')):lower()
            if text:find('edge264', 1, true)
                or text:find('edge264mvc', 1, true) then
                return true
            end
        end
    end
    return false
end

local mvc_available = detect_mvc_decoder()

local function normalize_input(value)
    local key = tostring(value or ''):lower():gsub('[%s%-]', '_')
    return INPUT_PACK[key] and key or nil
end

local function same_number(a, b)
    local na, nb = tonumber(a), tonumber(b)
    return a == b or (na ~= nil and nb ~= nil and math.abs(na - nb) < 1e-3)
end

local function release_aspect()
    if aspect_base == nil then
        return
    end
    local current = mp.get_property('video-aspect-override', '-2')
    if same_number(current, aspect_to) then
        mp.set_property('video-aspect-override', aspect_base ~= '' and aspect_base or '-2')
    end
    aspect_base, aspect_to = nil, nil
end

local function apply_aspect(target)
    if target == nil then
        release_aspect()
        return nil
    end
    local text = string.format('%.4f', target)
    if aspect_base == nil then
        aspect_base = mp.get_property('video-aspect-override', '-2')
    end
    local current = mp.get_property('video-aspect-override', '-2')
    if not same_number(current, text) then
        mp.set_property('video-aspect-override', text)
    end
    aspect_to = text
    return text
end

local function set_metadata_filter(want)
    if not o.manage_stereo_metadata then
        want = nil
    end
    local current = list_prop('vf')
    local kept, have = {}, nil
    for _, filter in ipairs(current) do
        if type(filter) == 'table' and filter.label == META_LABEL then
            have = filter
        else
            kept[#kept + 1] = filter
        end
    end
    local same = (want == nil and have == nil)
        or (want ~= nil and have ~= nil and type(have.params) == 'table'
            and tostring(have.params['stereo-in'] or '') == want)
    if same then
        meta_filter_owned = want ~= nil
        return
    end
    if want ~= nil then
        kept[#kept + 1] = {
            name = 'format',
            label = META_LABEL,
            params = { ['stereo-in'] = want },
        }
    end
    local ok, err = mp.set_property_native('vf', kept)
    if not ok then
        msg.warn('mvc-3d：同步立体元数据失败：' .. tostring(err))
    end
    meta_filter_owned = want ~= nil
end

local function set_shader_list(enable)
    local current = list_prop('glsl-shaders')
    local want = {}
    if enable then
        want[#want + 1] = SHADER_PATH
    end
    for _, path in ipairs(current) do
        if not is_own_shader(path) then
            want[#want + 1] = path
        end
    end
    if utils.format_json(current) ~= utils.format_json(want) then
        local ok, err = mp.set_property_native('glsl-shaders', want)
        if not ok then
            msg.warn('mvc-3d：更新着色器链失败：' .. tostring(err))
            return false
        end
    end
    shader_attached = enable
    return true
end

local function set_shader_opt(key, value)
    local current = mp.get_property_native('glsl-shader-opts') or {}
    local now = current[key]
    if value == nil then
        if now ~= nil then
            mp.commandv('change-list', 'glsl-shader-opts', 'remove', key)
        end
    else
        local text = tostring(value)
        if now == nil or tostring(now) ~= text then
            mp.commandv('change-list', 'glsl-shader-opts', 'append', key .. '=' .. text)
        end
    end
end

local function clear_shader_options()
    for _, key in ipairs({
        'vision-3d-output/vision_3d_in',
        'vision-3d-output/vision_3d_out',
        'vision-3d-output/vision_3d_swap',
        'vision-3d-output/vision_3d_hdr',
        'vision-3d-output/vision_3d_row_phase',
    }) do
        set_shader_opt(key, nil)
    end
end

local function detect_filename(filename)
    if not o.detect_filename then
        return nil
    end
    local base = tostring(filename or ''):lower():match('([^/\\]+)$') or ''
    local text = base:gsub('[%._%[%]%(%)%-]', ' '):gsub('%s+', ' ')
    text = ' ' .. text .. ' '
    local function has(...)
        for _, pattern in ipairs({ ... }) do
            if text:find(pattern, 1, true) then
                return true
            end
        end
        return false
    end

    if has(' fsbsr ', ' hsbsr ', ' sbsr ', ' sbs2r ') then
        return INPUT_PACK.sbs2r, has(' fsbsr ', ' full sbs r ') and true or nil
    end
    if has(' fsbs ', ' full sbs ', ' hsbs ', ' half sbs ',
        ' sbs ', ' sbs2l ', ' 3d sbs ', ' sbs 3d ', ' lr3d ') then
        local full = has(' fsbs ', ' full sbs ') and true
            or (has(' hsbs ', ' half sbs ') and false or nil)
        return INPUT_PACK.sbs2l, full
    end
    if has(' ftabr ', ' htabr ', ' tabr ', ' ab2r ',
        ' full tab r ', ' half tab r ') then
        return INPUT_PACK.ab2r, has(' ftabr ', ' full tab r ') and true or nil
    end
    if has(' ftab ', ' fou ', ' htab ', ' hou ', ' full tab ', ' full ou ',
        ' half tab ', ' half ou ', ' 3d tab ', ' tab 3d ', ' 3d ou ',
        ' ou 3d ', ' tb3d ') then
        local full = has(' ftab ', ' fou ', ' full tab ', ' full ou ') and true
            or (has(' htab ', ' hou ', ' half tab ', ' half ou ') and false or nil)
        return INPUT_PACK.ab2l, full
    end
    return nil
end

local function parse_ratio(value)
    if type(value) == 'number' then
        return value
    end
    local text = tostring(value or '')
    local num, den = text:match('^(%d+)[:/](%d+)$')
    if num and den and tonumber(den) ~= 0 then
        return tonumber(num) / tonumber(den)
    end
    return 1
end

local function effective_dimensions(vp)
    local w, h = tonumber(vp.w) or 0, tonumber(vp.h) or 0
    local cw, ch = tostring(mp.get_property('video-crop', '')):match('^(%d+)x(%d+)')
    w = tonumber(cw) or w
    h = tonumber(ch) or h
    return w, h
end

local function hdr_source(vp)
    local gamma = tostring(vp.gamma or ''):lower()
    return gamma == 'pq' or gamma == 'hlg' or vp['dolby-vision-profile'] ~= nil
end

local function track_key(track)
    return table.concat({
        tostring(mp.get_property('path', '')),
        tostring(track.id or ''),
        tostring(track.ff_index or ''),
        tostring(track.decoder or ''),
        tostring(track['decoder-desc'] or ''),
    }, '|')
end

local function detect_source()
    local vp = mp.get_property_native('video-params')
    local track = mp.get_property_native('current-tracks/video')
    if type(vp) ~= 'table' or type(track) ~= 'table' or track.image or track.albumart then
        return { video = false, has_3d = false, is_mvc = false }
    end
    local eff_w, eff_h = effective_dimensions(vp)
    if eff_w <= 0 or eff_h <= 0 then
        return { video = false, has_3d = false, is_mvc = false }
    end

    local decoder_text = (tostring(track.decoder or '') .. ' '
        .. tostring(track['decoder-desc'] or '')):lower()
    local is_mvc = decoder_text:find('edge264', 1, true) ~= nil
        or decoder_text:find('edge264mvc', 1, true) ~= nil
    local key = track_key(track)
    local cached = source_cache and source_cache_key == key and source_cache or nil

    local raw_stereo = tostring(vp['stereo-in'] or vp.stereo3d
        or track['stereo-in'] or track.stereo3d or ''):lower()
    local container_input = normalize_input(raw_stereo)
    local manual = manual_input ~= 'auto' and MANUAL_INPUTS[manual_input] or nil
    local filename_input, filename_full = detect_filename(mp.get_property('filename', ''))

    local mvc_opt = tostring(mp.get_property('options/mvc-3d', 'auto')):lower()
    local frame_is_mono = is_mvc and not meta_filter_owned and not cached
        and (raw_stereo == 'mono' or mvc_opt == '2d' or mvc_opt == 'off')
    local par = parse_ratio(vp.par)
    if par <= 0 then
        par = 1
    end
    local frame_ar = eff_w * par / eff_h
    local input, full_hint, source_kind, is_full, eye_ar

    if cached then
        input, full_hint, source_kind = cached.input, cached.full_hint, cached.source_kind
        is_full, frame_ar, eye_ar = cached.is_full, cached.frame_ar, cached.eye_ar
    else
        if manual then
            input, source_kind = manual, 'manual'
            full_hint = nil
        elseif container_input then
            input, source_kind = INPUT_PACK[container_input], (is_mvc and 'mvc' or 'container')
        elseif filename_input then
            input, full_hint, source_kind = filename_input, filename_full, 'filename'
        end
        local has_3d = input ~= nil and not frame_is_mono
        is_full = false
        if has_3d then
            if is_mvc then
                is_full = true
            elseif full_hint ~= nil then
                is_full = full_hint
            elseif input.tab then
                is_full = eff_h >= 1400 or frame_ar <= 1.25
            else
                is_full = eff_w >= 2560 or frame_ar >= 2.55
            end
        end
        eye_ar = frame_ar
        if has_3d and is_full then
            eye_ar = input.tab and (frame_ar * 2) or (frame_ar / 2)
        end
    end

    local has_3d = input ~= nil and not frame_is_mono
    if has_3d then
        if not cached then
            source_cache = {
                input = input,
                full_hint = full_hint,
                source_kind = source_kind,
                is_full = is_full,
                frame_ar = frame_ar,
                eye_ar = eye_ar,
            }
            source_cache_key = key
        end
    elseif not meta_filter_owned then
        source_cache, source_cache_key = nil, nil
    end

    return {
        video = true,
        has_3d = has_3d,
        is_mvc = is_mvc,
        frame_is_mono = frame_is_mono,
        input = input,
        source_kind = source_kind or '',
        is_full = is_full,
        frame_ar = frame_ar,
        eye_ar = eye_ar,
        hdr = hdr_source(vp),
    }
end

local function publish(state)
    local json = utils.format_json(state)
    if json ~= last_state_json then
        last_state_json = json
        mp.set_property_native('user-data/mvc-3d/state', state)
    end
end

local function update()
    update_scheduled = false
    pending_refresh = false

    local mode = tostring(o.mode or 'auto'):lower()
    if not VALID_MODES[mode] then
        mode = 'auto'
    end
    local state = {
        available = mvc_available,
        active = false,
        shader = false,
        is_3d = false,
        is_mvc = false,
        frame_is_mono = false,
        source = '',
        input = '',
        input_code = 0,
        is_full = false,
        frame_aspect = 1,
        eye_aspect = 1,
        mode = mode,
        manual_input = manual_input,
        output = 'off',
        out_code = 0,
        swap = o.swap == true,
        aspect_override = nil,
        waiting = '',
    }

    local d = detect_source()
    if not d.video then
        if shader_attached then set_shader_list(false) end
        clear_shader_options()
        set_metadata_filter(nil)
        release_aspect()
        publish(state)
        return
    end

    state.is_3d = d.has_3d
    state.is_mvc = d.is_mvc
    state.frame_is_mono = d.frame_is_mono
    state.source = d.source_kind or ''
    state.input = d.input and d.input.packing or ''
    state.input_code = d.input and d.input.code or 0
    state.is_full = d.is_full
    state.frame_aspect = d.frame_ar
    state.eye_aspect = d.eye_ar

    local active, shader_needed, out_code, test_ar = false, false, 0, nil
    local output, waiting = 'off', ''
    if mode ~= 'off' and d.has_3d then
        active = true
        if mode == 'auto' then
            output = d.input.tab and (d.is_full and 'tab_full' or 'tab_half')
                or (d.is_full and 'sbs_full' or 'sbs_half')
            if o.swap == true then
                shader_needed = true
                out_code = d.input.tab and 4 or 2
            end
        else
            out_code = OUT_CODE[mode] or 0
            shader_needed = out_code > 0
            output = mode
            if mode == 'sbs_full' then
                test_ar = d.eye_ar * 2
            elseif mode == 'tab_full' then
                test_ar = d.eye_ar / 2
            elseif mode == '2d_left' or mode == 'sbs_half'
                or mode == 'tab_half' or mode == 'anaglyph' or mode == 'row_interleaved' then
                test_ar = d.eye_ar
            end
        end
    elseif d.is_mvc and d.frame_is_mono and (mode == 'auto' or mode == '2d_left') then
        active = true
        output = '2d_left'
        waiting = 'core-2d'
    end

    local shader_on = active and shader_needed
    if shader_needed and not shader_on then
        shader_needed = false
    end

    if shader_attached and not shader_on then
        set_shader_list(false)
    end
    if shader_on then
        set_shader_opt('vision-3d-output/vision_3d_in', d.input.code)
        set_shader_opt('vision-3d-output/vision_3d_out', out_code)
        set_shader_opt('vision-3d-output/vision_3d_swap', o.swap == true and 1 or 0)
        set_shader_opt('vision-3d-output/vision_3d_hdr', d.hdr and 1 or 0)
        local phase = nil
        if out_code == 7 then
            local osd = mp.get_property_native('osd-dimensions') or {}
            phase = math.floor(tonumber(osd.mt) or 0) % 2
        end
        set_shader_opt('vision-3d-output/vision_3d_row_phase', phase)
        set_shader_list(true)
    else
        clear_shader_options()
    end

    local meta
    if shader_on then
        if out_code == 2 or out_code == 3 then
            meta = o.swap == true and 'sbs2r' or 'sbs2l'
        elseif out_code == 4 or out_code == 5 then
            meta = o.swap == true and 'ab2r' or 'ab2l'
        elseif out_code == 7 then
            meta = o.swap == true and 'irr' or 'irl'
        else
            meta = 'mono'
        end
    end
    set_metadata_filter(meta)

    local target_ar = nil
    if shader_on and mode ~= 'auto' and test_ar ~= nil
        and math.abs(test_ar - d.frame_ar) > 0.02 then
        target_ar = test_ar
    end
    state.aspect_override = apply_aspect(target_ar)

    state.active = active
    state.shader = shader_on
    state.output = output
    state.out_code = out_code
    state.waiting = waiting
    publish(state)
end

local function schedule_update(force)
    if force then
        pending_refresh = true
    end
    if update_scheduled then
        return
    end
    update_scheduled = true
    mp.add_timeout(0, function()
        if pending_refresh then
            source_cache, source_cache_key = nil, nil
        end
        update()
    end)
end

local function cleanup_runtime()
    if shader_attached then
        set_shader_list(false)
    end
    clear_shader_options()
    set_metadata_filter(nil)
    release_aspect()
    source_cache, source_cache_key = nil, nil
end

local function set_mode(value)
    local mode = tostring(value or ''):lower()
    if not VALID_MODES[mode] then
        msg.warn('mvc-3d：未知模式 ' .. mode)
        return false
    end
    o.mode = mode
    schedule_update(false)
    return true
end

local function mode_label(mode)
    local labels = {
        auto = '自动', off = '关闭', ['2d_left'] = '单眼 2D',
        sbs_full = '全宽 SBS', sbs_half = '半宽 SBS',
        tab_full = '全高 TAB', tab_half = '半高 TAB',
        anaglyph = 'Dubois 红蓝', row_interleaved = '行交错',
    }
    return labels[mode] or mode
end

local function status_text()
    local state = mp.get_property_native('user-data/mvc-3d/state') or {}
    if not state.is_3d then
        if state.waiting == 'core-2d' then
            return 'MVC 3D：核心当前输出 2D（mvc-3d=2d/off）'
        end
        return 'MVC 3D：当前视频为普通 2D，未介入'
    end
    return string.format('MVC 3D：%s · 输入 %s · 输出 %s%s',
        mode_label(state.mode or o.mode),
        state.input ~= '' and state.input or '未知',
        state.input ~= '' and (state.output ~= '' and state.output or '原始')
            or '原始',
        state.swap and ' · 已交换左右眼' or '')
end

local function parse_swap(value)
    local text = tostring(value or 'toggle'):lower()
    if text == 'toggle' or text == '' then
        o.swap = not (o.swap == true)
    elseif text == 'yes' or text == 'on' or text == '1' or text == 'true' then
        o.swap = true
    elseif text == 'no' or text == 'off' or text == '0' or text == 'false' then
        o.swap = false
    end
end

mp.register_script_message('mvc-3d-status', function()
    update()
    mp.osd_message(status_text(), 3)
end)

mp.register_script_message('mvc-3d-cycle', function()
    local current = tostring(o.mode or 'auto'):lower()
    local next_mode = CYCLE_MODES[1]
    for index, mode in ipairs(CYCLE_MODES) do
        if mode == current then
            next_mode = CYCLE_MODES[index % #CYCLE_MODES + 1]
            break
        end
    end
    if set_mode(next_mode) then
        mp.osd_message('MVC 3D：' .. mode_label(o.mode), 2)
    end
end)

mp.register_script_message('mvc-3d-set', function(value)
    if set_mode(value) then
        mp.osd_message('MVC 3D：' .. mode_label(o.mode), 2)
    end
end)

mp.register_script_message('mvc-3d-auto', function()
    set_mode('auto')
end)

mp.register_script_message('mvc-3d-off', function()
    set_mode('off')
end)

mp.register_script_message('mvc-3d-swap', function(value)
    parse_swap(value)
    schedule_update(false)
    mp.osd_message(o.swap and 'MVC 3D：已交换左右眼' or 'MVC 3D：恢复左右眼', 2)
end)

mp.register_script_message('mvc-3d-input', function(value)
    local mode = tostring(value or 'auto'):lower():gsub('[%s%-]', '_')
    if mode == '' or mode == 'auto' then
        manual_input = 'auto'
    elseif MANUAL_INPUTS[mode] then
        manual_input = mode
    else
        msg.warn('mvc-3d：未知输入包装 ' .. mode)
        return
    end
    source_cache, source_cache_key = nil, nil
    schedule_update(false)
end)

mp.register_script_message('mvc-3d-refresh', function()
    set_metadata_filter(nil)
    release_aspect()
    source_cache, source_cache_key = nil, nil
    schedule_update(true)
end)

local last_video
mp.register_event('start-file', function()
    last_video = nil
    manual_input = 'auto'
    cleanup_runtime()
    last_state_json = nil
end)

mp.register_event('file-loaded', function()
    source_cache, source_cache_key = nil, nil
    update()
end)

mp.register_event('end-file', function()
    cleanup_runtime()
    publish({
        available = mvc_available,
        active = false,
        shader = false,
        is_3d = false,
        is_mvc = false,
        frame_is_mono = false,
        source = '',
        input = '',
        input_code = 0,
        is_full = false,
        frame_aspect = 1,
        eye_aspect = 1,
        mode = o.mode,
        output = 'off',
        out_code = 0,
        swap = o.swap == true,
        waiting = '',
    })
end)

mp.register_event('shutdown', cleanup_runtime)
mp.observe_property('video-params', 'native', function(_, vp)
    -- 动态亮度不改变左右眼包装和 HDR 分支。保留尺寸、比例、立体标记和撤轨通知。
    local prev = last_video
    if vp and prev and vp.w == prev.w and vp.h == prev.h
        and (vp.par == prev.par or (vp.par ~= vp.par and prev.par ~= prev.par))
        and vp['stereo-in'] == prev['stereo-in'] and vp.stereo3d == prev.stereo3d
        and vp.gamma == prev.gamma and vp['dolby-vision-profile'] == prev['dolby-vision-profile'] then
        return
    end
    last_video = vp
    schedule_update(false)
end)
mp.observe_property('current-tracks/video', 'native', function(_, track)
    if source_cache_key and type(track) == 'table' then
        local key = track_key(track)
        if key ~= source_cache_key then
            if shader_attached then
                set_shader_list(false)
            end
            clear_shader_options()
            set_metadata_filter(nil)
            release_aspect()
            source_cache, source_cache_key = nil, nil
        end
    end
    schedule_update(false)
end)
mp.observe_property('video-crop', 'string', function() schedule_update(false) end)
mp.observe_property('options/mvc-3d', 'string', function() schedule_update(false) end)
mp.observe_property('osd-dimensions', 'native', function()
    -- 仅行交错输出需要按窗口上边距计算左右眼的奇偶行。
    if o.mode:lower() == 'row_interleaved' then schedule_update(false) end
end)

publish({
    available = mvc_available,
    active = false,
    shader = false,
    is_3d = false,
    is_mvc = false,
    frame_is_mono = false,
    source = '',
    input = '',
    input_code = 0,
    is_full = false,
    frame_aspect = 1,
    eye_aspect = 1,
    mode = o.mode,
    output = 'off',
    out_code = 0,
    swap = o.swap == true,
    waiting = '',
})
