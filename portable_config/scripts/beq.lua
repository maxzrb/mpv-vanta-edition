--[[
  * beq.lua - 视界/杳知 mpv 的 BEQ 低频均衡移植版（纯本地）
  *
  * 和原版 VisionMPV 的 vision_beq.lua 不同，这里不需要家庭影院后台服务：
  * 直接读取本地 BEQ 目录 JSON，自己做匹配、作者选择、曲线计算与防削波，
  * 再把结果作为一个原生 af lavfi 滤镜插入播放链。滤镜放在解码之后、
  * 任何 @vst3-*（房间校准/效果）之前，其余滤镜原样保留。
  *
  * 交互约定：
  *   - 不抢占任何按键，只注册命名脚本绑定（menu / toggle / panel / search）。
  *   - uosc 发 script-message-to beq menu 打开交互菜单；选择作者会回传 beq-manual。
  *   - 状态写到 user-data/beq/label（简短文本）与 user-data/beq/info（结构）。
  *   - 曲线面板用 user-data/beq/panel 报告，不绑定按键。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'
local options = require 'mp.options'
local chain_core = dofile(mp.find_config_file('script-modules/audio-chain-core.lua')
    or mp.command_native({'expand-path','~~/script-modules/audio-chain-core.lua'}))

local o = {
    enabled = false,
    catalogue_path = '~~/beq/catalogue.json',
    source_path = '~~/beq/database.json',
    module_dir = '',
    cache_index = true,
    fs_fallback = 48000,
    max_boost_db = 0.0,
    hpf_hz = 0,
    channels = 'all',
    preferred_author = '',
    author_priority = 'aron7awol,mobe1969,t1g8rsfan',
}
options.read_options(o, 'beq')

-- 模块目录：显式选项 > 脚本自身所在目录 > ~~/script-modules
local MOD_DIR
do
    local explicit = (o.module_dir ~= '' and o.module_dir) or mp.get_opt('beq_module_dir')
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
    local path = utils.join_path(MOD_DIR, name)
    local ok, mod = pcall(dofile, path)
    if not ok then error('无法加载模块 ' .. name .. ': ' .. tostring(mod)) end
    return mod
end

local curve = load_module('beq-curve.lua')
local match = load_module('beq-match.lua')
local catalogue = load_module('beq-catalogue.lua')
local panel = load_module('beq-panel.lua')

local function opt_priority()
    local out = {}
    for part in tostring(o.author_priority or ''):gmatch('[^,;]+') do
        out[#out + 1] = part:gsub('^%s+', ''):gsub('%s+$', '')
    end
    if #out == 0 then out = { 'aron7awol', 'mobe1969', 't1g8rsfan' } end
    return out
end

local SCRIPT = mp.get_script_name()
local LABEL = 'beq'

-- 每次播放的临时状态
local st = {
    override = nil,       -- 'on' / 'off'
    manual_key = nil,     -- 手动选择的片库分组键
    pick_author = nil,    -- 手动选择的作者
    pick_audio = nil,     -- 手动选择的音轨
    resolved = nil,       -- match.resolve 的结果
    chosen = nil,
    applied_graph = nil,
    fs = tonumber(o.fs_fallback) or 48000,
    media = nil,
    epoch = 0,
    applying = false,
}

local cat_index, cat_error, cat_loaded = nil, nil, false
local timer = nil
local draw_panel

local function now_ts()
    return os.date('%Y-%m-%d %H:%M:%S')
end

local function expand(p)
    if not p or p == '' then return '' end
    return mp.command_native({ 'expand-path', p })
end

local function file_exists(p)
    if not p or p == '' then return false end
    local info = utils.file_info(p)
    return info ~= nil and not info.is_dir
end

---------------------------------------------------------------- 目录加载

local function ensure_catalogue()
    if cat_loaded then return cat_index, cat_error end
    cat_loaded = true
    local cpath = expand(o.catalogue_path)
    local spath = expand(o.source_path)
    local ok, cat, err
    if file_exists(cpath) then
        ok, cat, err = pcall(catalogue.load_file, cpath)
        if not ok then cat, err = nil, tostring(cat) end
    end
    if not cat and file_exists(spath) then
        local ok2, c2, e2 = pcall(catalogue.load_file, spath)
        if ok2 then
            cat, err = c2, e2
            if cat and o.cache_index and cpath ~= '' and cpath ~= spath then
                local saved,err=catalogue.save_file(cat,cpath)
                if not saved then msg.warn('BEQ 缓存写入失败：'..tostring(err)) end
            end
        else
            err = tostring(c2)
        end
    end
    if not cat then
        cat_error = 'BEQ 目录不可用：' .. tostring(err or ('找不到 ' .. cpath))
        msg.warn(cat_error)
        return nil, cat_error
    end
    cat_index = catalogue.index(cat)
    if cat_index.count == 0 then
        cat_error = 'BEQ 目录为空或格式不对'
        msg.warn(cat_error)
        return nil, cat_error
    end
    msg.info(string.format('BEQ 目录就绪：%d 条', cat_index.count))
    return cat_index, nil
end

---------------------------------------------------------------- 状态发布

local function status_text()
    if st.override == 'off' then return '旁路（本次播放）' end
    if not o.enabled and st.override~='on' then return '关闭' end
    if st.applied_graph then return '已加载' end
    if st.resolved and #(st.resolved.candidates or {}) > 0 then return '找到候选' end
    if st.resolved then return '无匹配' end
    if cat_error then return '目录不可用' end
    return '读取中'
end

local function publish()
    local label
    if st.override == 'off' then
        label = 'BEQ · 旁路'
    elseif not o.enabled and st.override ~= 'on' then
        label = 'BEQ · 关'
    elseif cat_error then
        label = 'BEQ · 无目录'
    elseif st.applied_graph and st.chosen then
        label = string.format('BEQ · %s · %s', tostring(st.chosen.entry.a), tostring(st.chosen.audio))
    elseif st.resolved == nil then
        label = 'BEQ · 读取中'
    elseif #(st.resolved.candidates or {}) == 0 then
        label = 'BEQ · 无匹配'
    else
        label = 'BEQ · 待选'
    end
    local info = {
        label = label, status = status_text(), enabled = st.override~='off' and (o.enabled or st.override == 'on'),
        active = st.applied_graph ~= nil, bypass = (st.override == 'off'),
        message = (st.resolved and st.resolved.message) or cat_error or '',
        media = st.media, author = st.chosen and st.chosen.entry.a or '',
        audio = st.chosen and st.chosen.audio or '',
        title = st.chosen and st.chosen.entry.t or '',
        year = st.chosen and st.chosen.entry.y or '',
        match = st.chosen and st.chosen.match or '',
        how = (st.manual_key and '手动选用') or (st.chosen and st.chosen.basis) or '',
        graph = st.applied_graph or '', time = now_ts(),
    }
    pcall(mp.set_property, 'user-data/beq/label', label)
    pcall(mp.set_property_native, 'user-data/beq/info', info)
end

---------------------------------------------------------------- af 链操作

local function is_vst3(f)
    local lb = type(f) == 'table' and f.label
    if type(lb) ~= 'string' then return false end
    return lb=='vchmap' or lb=='vchmap-ch' or lb:sub(1,4)=='vst3'
end

local function beq_spec(graph)
    return { name = 'lavfi', label = LABEL, params = { graph = graph }, enabled = true }
end

-- BEQ 位于升混之后、VST3/响度/接线/测试之前；其余滤镜完全保留。
local function set_chain_with_beq(graph)
    local chain = mp.get_property_native('af') or {}
    local spec = beq_spec(graph)
    local out, inserted = {}, false
    for _, f in ipairs(chain) do
        if f.label ~= LABEL then
            if not inserted and chain_core.is_after_beq(f) then
                out[#out + 1] = spec
                inserted = true
            end
            out[#out + 1] = f
        end
    end
    if not inserted then out[#out + 1] = spec end
    st.applying = true
    local ok, err = mp.set_property_native('af', out)
    st.applying = false
    if not ok then msg.error('BEQ 设置 af 失败：' .. tostring(err)) return false end
    return true
end

local function remove_beq()
    local chain = mp.get_property_native('af') or {}
    local out, found = {}, false
    for _, f in ipairs(chain) do
        if f.label == LABEL then found = true else out[#out + 1] = f end
    end
    if found then
        st.applying = true
        local ok,err=mp.set_property_native('af',out)
        if not ok then msg.error(tostring(err)) end
        st.applying = false
    end
    st.applied_graph = nil
end

local function beq_placed_ok()
    local chain = mp.get_property_native('af') or {}
    local idx, after_idx = nil, nil
    for i, f in ipairs(chain) do
        if f.label == LABEL and not idx then idx = i end
        if not after_idx and chain_core.is_after_beq(f) then after_idx = i end
    end
    if not idx then return false end
    if after_idx then return idx == after_idx - 1 end
    return idx == #chain
end

---------------------------------------------------------------- 匹配与加载

local function current_track()
    return mp.get_property_native('current-tracks/audio')
end

local function current_fs(track)
    local fs = tonumber(mp.get_property_number('audio-params/samplerate'))
        or tonumber(mp.get_property_number('audio-params/sample-rate'))
    if not fs or fs <= 0 then fs = tonumber(track and track['demux-samplerate']) end
    if not fs or fs <= 0 then fs = tonumber(o.fs_fallback) or 48000 end
    return fs
end

local function skip_reason()
    local t = current_track()
    if not t then return 'no-audio' end
    local v = mp.get_property_native('current-tracks/video')
    if v and v.image then return 'image' end
    local fmt = (mp.get_property('audio-params/format') or '') .. ' ' .. (mp.get_property('audio-out-params/format') or '')
    if mp.get_property_native('user-data/audio-passthrough/enabled')=='yes' or fmt:lower():find('spdif', 1, true) then return 'spdif' end
    return nil
end

local function apply_chosen()
    local ch = st.chosen
    if not ch then remove_beq(); publish(); return end
    local fs = current_fs(current_track())
    st.fs = fs
    local g = curve.graph(ch.entry.f, {
        fs = fs,
        max_boost_db = tonumber(o.max_boost_db) or 0,
        hpf_hz = tonumber(o.hpf_hz) or 0,
    })
    if not g.graph or g.graph == '' then
        -- 没有可用滤镜：直接旁路
        remove_beq(); publish(); return
    end
    if set_chain_with_beq(g.graph) then
        st.applied_graph = g.graph
        st.plan = { peak = g.peak, trim = g.trim, hpf = g.hpf, channels = o.channels }
    else
        st.applied_graph = nil
    end
    publish()
end

local function refresh(quiet)
    if timer then timer:kill(); timer = nil end
    st.epoch = st.epoch + 1
    st.resolved, st.chosen = nil, nil

    if not o.enabled and st.override ~= 'on' then
        remove_beq(); publish()
        if panel.is_open() then draw_panel() end
        return
    end
    if st.override == 'off' then
        remove_beq(); publish()
        if panel.is_open() then draw_panel() end
        return
    end

    local idx, cerr = ensure_catalogue()
    if not idx then
        publish()
        if not quiet then mp.osd_message('BEQ：' .. tostring(cerr), 5) end
        if panel.is_open() then draw_panel() end
        return
    end

    local reason = skip_reason()
    if reason == 'no-audio' then
        remove_beq(); publish()
        return
    end
    if reason == 'image' then
        st.resolved = { candidates = {}, media = {} }
        remove_beq(); publish()
        return
    end
    if reason == 'spdif' then
        st.resolved = { candidates = {}, media = {}, message = '源码直通时 BEQ 不能用：请改用 mpv 原生解码。' }
        remove_beq(); publish()
        if not quiet then mp.osd_message('BEQ：' .. st.resolved.message, 6) end
        if panel.is_open() then draw_panel() end
        return
    end

    local track = current_track()
    local media = match.media_from_path(mp.get_property('path') or '', mp.get_property('media-title') or '')
    local tdesc = match.track_desc(track, mp.get_property_native('audio-params'))
    st.media = {
        title = media.title, year = media.year, tmdb = media.tmdb, edition = media.edition,
        audio = (track and track.codec or '') .. (tdesc.channel and (' ' .. tdesc.channel) or ''),
    }

    -- 手动选片：用分组键取全部条目
    local entries = idx.entries
    if st.manual_key then
        entries = match.entries_for_key(idx.entries, st.manual_key)
    end
    local res = match.resolve(entries, media, tdesc, {
        author_priority = opt_priority(),
        preferred_author = o.preferred_author ~= '' and o.preferred_author or nil,
        manual = (st.manual_key ~= nil),
    })
    -- 手动指定作者/音轨
    if st.pick_author then
        for _, c in ipairs(res.candidates) do
            if c.entry.a == st.pick_author and (not st.pick_audio or c.audio == st.pick_audio) then
                res.chosen = c; break
            end
        end
    end
    st.resolved = res
    st.chosen = res.chosen

    if st.chosen then
        apply_chosen()
        if not quiet then
            local c = st.chosen
            local note = (c.match ~= 'exact') and '（音轨不完全一致）' or ''
            mp.osd_message(string.format('BEQ：%s · %s%s', c.entry.a, tostring(c.audio or ''), note), 4)
        end
    else
        remove_beq(); publish()
    end
    if panel.is_open() then draw_panel() end
end

local function schedule(delay, quiet)
    if timer then timer:kill() end
    timer = mp.add_timeout(delay or 0.4, function() timer = nil; refresh(quiet) end)
end

---------------------------------------------------------------- 曲线面板视图

local function hp_approx(f, fc)
    if not fc or fc <= 0 then return 0 end
    local x = f / fc
    local x4 = x * x * x * x
    return 10 * math.log10(x4 / (1 + x4))
end

draw_panel = function()
    local view = { active = st.applied_graph ~= nil, status = status_text() }
    view.status_text = status_text()
    view.status_color = st.applied_graph and '84DC3D' or (st.override == 'off' and '6060FF' or 'B4B4B4')
    if st.media then
        view.playing = { title = st.media.title, year = st.media.year or '', tmdb = st.media.tmdb or '',
            audio = st.media.audio or '', edition = st.media.edition or '' }
    end
    if st.chosen then
        local e = st.chosen.entry
        view.entry = { title = e.t, year = e.y, author = e.a, audio = st.chosen.audio, mv = e.mv,
            edition = e.ed, how = (st.manual_key and '手动选用' or '自动匹配'), match = st.chosen.match,
            differs = st.chosen.differs, warning = e.w }
    end
    if st.resolved then
        local display = curve.logspace(3, 200, 120)
        view.freqs = display
        local opts, any = {}, false
        for _, c in ipairs(st.resolved.candidates or {}) do
            any = true
            local nf = curve.normalize_filters(c.entry.f)
            opts[#opts + 1] = {
                author = c.entry.a, audio = c.audio, mv = c.entry.mv, peak = curve.analyze(nf, { fs = st.fs }).peak,
                chosen = (c == st.chosen), match = c.match, edition_ok = c.edition_ok, differs = c.differs,
                curve = curve.cascade_db(nf, display, st.fs), filters = c.entry.f, warning = c.entry.w,
                title = c.entry.t, year = c.entry.y, source = c.entry.src,
            }
        end
        view.options = opts
        if st.chosen then
            local nf = curve.normalize_filters(st.chosen.entry.f)
            local an = curve.analyze(nf, { fs = st.fs, max_boost_db = tonumber(o.max_boost_db) or 0,
                hpf_hz = tonumber(o.hpf_hz) or 0 })
            local base = curve.cascade_db(nf, display, st.fs)
            local applied = {}
            for i = 1, #display do
                applied[i] = base[i] + an.preamp + ((an.hpf > 0) and hp_approx(display[i], an.hpf) or 0)
            end
            view.applied_curve = applied
            view.limit = tonumber(o.max_boost_db) or 0
            view.hpf = an.hpf
            view.plan = { peak = an.peak, trim = an.trim, hpf = an.hpf, channels = o.channels }
        end
        view.message = not any and '本地 BEQ 目录里没有匹配到这部片子。' or view.message
        view.hint = '在 uosc 菜单里可按片名或 TMDB 编号手动搜索。'
    else
        view.message = cat_error or '尚未匹配。'
    end
    view.count_text = st.resolved and string.format('候选 %d 条', #(st.resolved.candidates or {})) or ''
    panel.show(view)
end

---------------------------------------------------------------- uosc 菜单

local function push_menu(menu)
    local json = utils.format_json(menu)
    if mp.get_property('user-data/uosc/menu/type')==menu.type then
        mp.commandv('script-message-to', 'uosc', 'update-menu', json)
    else
        mp.commandv('script-message-to', 'uosc', 'open-menu', json)
    end
end

local function status_line()
    if cat_error then return '目录不可用：' .. cat_error end
    if st.override == 'off' then return '本片已旁路' end
    if not o.enabled and st.override ~= 'on' then return '已关闭' end
    if st.applied_graph and st.chosen then
        return string.format('已加载：%s · %s', st.chosen.entry.a, tostring(st.chosen.audio or ''))
    end
    if st.resolved and #(st.resolved.candidates or {}) == 0 then return '没有匹配到这部片子的 BEQ' end
    if st.resolved then return '找到候选，尚未加载' end
    return '等待音轨信息…'
end

local function build_main_menu()
    local items = {}
    items[#items + 1] = { title = status_line(), icon = 'info', muted = true, selectable = false }
    if st.media and st.media.title and st.media.title ~= '' then
        items[#items + 1] = { title = '正在播放：' .. st.media.title .. (st.media.year and (' (' .. st.media.year .. ')') or ''),
            muted = true, selectable = false }
    end
    local active = st.applied_graph ~= nil
    items[#items + 1] = {
        title = active and '旁路 BEQ（本次播放）' or '启用 BEQ（本次播放）',
        icon = 'power_settings_new',
        value = { 'script-message-to', SCRIPT, 'beq-set', active and 'off' or 'on' },
        separator = true,
    }
    if st.resolved and #(st.resolved.candidates or {}) > 0 then
        items[#items + 1] = { title = '作者与音轨', muted = true, selectable = false }
        for i, c in ipairs(st.resolved.candidates) do
            local e = c.entry
            items[#items + 1] = {
                title = string.format('%d  %s · %s', i, e.a, tostring(c.audio or '')),
                hint = string.format('峰值 %+.1f dB%s', curve.analyze(curve.normalize_filters(e.f), { fs = st.fs }).peak,
                    (e.mv and e.mv ~= 0) and string.format(' · MV %+g', e.mv) or ''),
                active = (c == st.chosen),
                value = { 'script-message-to', SCRIPT, 'beq-manual', st.manual_key or '', e.a, c.audio or '' },
            }
        end
        items[#items].separator = true
    end
    items[#items + 1] = { title = panel.is_open() and '关闭曲线面板' or '打开曲线面板', icon = 'show_chart',
        value = { 'script-message-to', SCRIPT, 'beq-panel', 'toggle' } }
    items[#items + 1] = { title = '按片名 / TMDB 搜索…', icon = 'search',
        value = { 'script-message-to', SCRIPT, 'beq-search-prompt' } }
    if st.manual_key then
        items[#items + 1] = { title = '恢复自动匹配', icon = 'restart_alt',
            value = { 'script-message-to', SCRIPT, 'beq-clear-manual' } }
    end
    items[#items + 1] = { title = '重新匹配', icon = 'refresh',
        value = { 'script-message-to', SCRIPT, 'beq-reload' } }
    items[#items+1]={title='导入 BEQ 目录…',icon='folder_open',value={'script-message-to','open_dialog','select_files',SCRIPT,'BEQ JSON|*.json'}}
    return { type = 'beq-menu', title = 'BEQ 低频均衡', items = items }
end

local function open_menu()
    ensure_catalogue()
    push_menu(build_main_menu())
end

local function open_search_results(query)
    local idx = ensure_catalogue()
    if not idx then mp.osd_message('BEQ：' .. tostring(cat_error), 5); return end
    local res = match.search(idx.entries, query, 25)
    local items = {}
    if #res.items == 0 then
        items[#items + 1] = { title = '未找到与「' .. tostring(query) .. '」匹配的 BEQ 曲线', muted = true, selectable = false }
        if res.online_error then items[#items + 1] = { title = res.online_error, muted = true, selectable = false } end
    else
        for _, it in ipairs(res.items) do
            local hint = string.format('%s · %d 条', (it.kind == 'TV') and '剧集' or '电影', it.count)
            if it.tmdb and it.tmdb ~= '' then hint = 'TMDB ' .. it.tmdb .. ' · ' .. hint end
            items[#items + 1] = {
                title = string.format('%s%s', it.title, (it.year and it.year ~= '') and (' (' .. it.year .. ')') or ''),
                hint = hint,
                value = { 'script-message-to', SCRIPT, 'beq-manual-key', it.key },
            }
        end
        if res.total > #res.items then
            items[#items + 1] = { title = string.format('共 %d 部，仅显示前 %d 部，可输入更完整的片名或年份', res.total, #res.items), muted = true, selectable = false, separator = true }
        end
    end
    push_menu({ type = 'beq-search-menu', title = '搜索 BEQ：' .. tostring(query), items = items })
end

local function prompt_search()
    local ok, input = pcall(require, 'mp.input')
    if ok and input and input.get then
        input.get({
            prompt = '搜索 BEQ（片名 / TMDB 编号或链接）: ',
            submit = function(text)
                text = tostring(text or ''):gsub('^%s+', ''):gsub('%s+$', '')
                if text ~= '' then open_search_results(text) end
            end,
        })
    else
        mp.osd_message('当前核心不支持文字输入，可在 uosc 菜单里重试或直接放好目录文件', 6)
    end
end

---------------------------------------------------------------- 事件与消息

mp.register_event('file-loaded', function()
    st.override, st.manual_key, st.pick_author, st.pick_audio = nil, nil, nil, nil
    st.resolved, st.chosen, st.applied_graph, st.plan = nil, nil, nil, nil
    st.epoch = st.epoch + 1
    schedule(0.6, false)
    publish()
end)

mp.register_event('end-file', function()
    st.epoch = st.epoch + 1
    st.override, st.manual_key, st.pick_author, st.pick_audio = nil, nil, nil, nil
    st.resolved, st.chosen = nil, nil
    if timer then timer:kill(); timer = nil end
    remove_beq()
    publish()
    if panel.is_open() then panel.hide() end
end)

mp.observe_property('current-tracks/audio', 'native', function()
    if mp.get_property('path') then schedule(0.5, true) end
end)
mp.observe_property('user-data/audio-passthrough/enabled','string',function()
    if mp.get_property('path') then refresh(true) end
end)
mp.observe_property('audio-params', 'native', function()
    if st.applied_graph then schedule(0.4, true) end
end)
mp.observe_property('af', 'native', function()
    if st.applying then return end
    if not st.applied_graph then return end
    mp.add_timeout(0.05, function()
        if st.applied_graph and not st.applying and not beq_placed_ok() then
            set_chain_with_beq(st.applied_graph)
        end
    end)
end)

mp.register_script_message('menu', open_menu)
mp.register_script_message('beq-menu', open_menu)

mp.register_script_message('beq-set', function(v)
    if v ~= 'on' and v ~= 'off' then return end
    st.override = v
    if v == 'off' then remove_beq(); publish(); if panel.is_open() then draw_panel() end
    else refresh(false) end
end)

mp.register_script_message('beq-manual', function(key, author, audio)
    st.manual_key = (key ~= nil and key ~= '') and tostring(key) or nil
    st.pick_author = (author ~= nil and author ~= '') and tostring(author) or nil
    st.pick_audio = (audio ~= nil and audio ~= '') and tostring(audio) or nil
    st.override = 'on'
    refresh(false)
end)

mp.register_script_message('beq-manual-key', function(key)
    st.manual_key = (key ~= nil and key ~= '') and tostring(key) or nil
    st.pick_author, st.pick_audio = nil, nil
    st.override = 'on'
    refresh(false)
end)

mp.register_script_message('beq-clear-manual', function()
    st.manual_key, st.pick_author, st.pick_audio = nil, nil, nil
    refresh(false)
end)

mp.register_script_message('beq-search', function(q) open_search_results(q) end)
mp.register_script_message('beq-search-prompt', prompt_search)

mp.register_script_message('beq-panel', function(v)
    local want = (v == 'on') or (v ~= 'off' and not panel.is_open())
    if want then draw_panel() else panel.hide() end
end)

mp.register_script_message('beq-reload', function()
    cat_loaded, cat_index, cat_error = false, nil, nil
    refresh(false)
end)

mp.register_script_message('select_files_reply',function(json)
    local paths=utils.parse_json(json)
    if paths and paths[1] then mp.commandv('script-message-to',SCRIPT,'beq-import',paths[1]) end
end)
mp.register_script_message('beq-import', function(path)
    local p = expand(path)
    local ok, cat, err = pcall(catalogue.load_file, p)
    if not ok or not cat then
        mp.osd_message('BEQ 导入失败：' .. tostring(err or cat), 6); return
    end
    local index=catalogue.index(cat)
    if index.count==0 then mp.osd_message('导入的目录为空',4);return end
    cat_index,cat_loaded,cat_error=index,true,nil
    local cpath = expand(o.catalogue_path)
    if cpath ~= '' and cpath ~= p then
        local saved, serr = catalogue.save_file(cat, cpath)
        if not saved then msg.warn('BEQ 导入成功但缓存写入失败：' .. tostring(serr)) end
    end
    mp.osd_message(string.format('BEQ 目录已导入：%d 条', (cat_index and cat_index.count) or 0), 4)
    if mp.get_property('path') then refresh(false) end
end)

-- 命名脚本绑定：不指定按键，避免抢占快捷键；需要时可在 input.conf 里绑定
mp.add_key_binding(nil, 'menu', open_menu)
mp.add_key_binding(nil, 'toggle', function()
    mp.commandv('script-message-to', SCRIPT, 'beq-set', st.applied_graph and 'off' or 'on')
end)
mp.add_key_binding(nil, 'panel', function()
    mp.commandv('script-message-to', SCRIPT, 'beq-panel', panel.is_open() and 'off' or 'on')
end)
mp.add_key_binding(nil, 'search', prompt_search)

mp.observe_property('osd-dimensions', 'native', function()
    if panel.is_open() then panel.redraw() end
end)

publish()
