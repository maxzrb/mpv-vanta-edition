--[[
  音频处理统一控制：立体声 tv/film/music 升混、响度预设、逐声道测试音。

  入口：
    script-message-to audio_controls menu
    script-message-to audio_controls upmix off|tv|film|music
    script-message-to audio_controls cycle-upmix
    script-message-to audio_controls loudness off|dialogue|r128
    script-message-to audio_controls cycle-loudness
    script-message-to audio_controls speaker-test <路号|next|stop>
    script-message-to audio_controls stop-test

  滤镜链固定为：升混 → BEQ → VST3 → 响度 → 物理接线 → 逐路测试。
  本脚本只替换自己拥有标签的滤镜，不修改 BEQ、VST3 或设备映射。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'
local options = require 'mp.options'

local function module_path(name)
    return mp.find_config_file('script-modules/' .. name)
        or mp.command_native({ 'expand-path', '~~/script-modules/' .. name })
end

local upmix = dofile(module_path('audio-upmix-core.lua'))
local chain_core = dofile(module_path('audio-chain-core.lua'))
local control_core = dofile(module_path('audio-controls-core.lua'))
local store = dofile(module_path('safe-file.lua'))

local o = {
    upmix = 'off',
    loudness = 'off',
    test_seconds = 2.5,
    test_frequency = 1000,
}
options.read_options(o, 'audio_controls')

local PROCESS_PATH = mp.command_native({ 'expand-path', '~~/files/audio-processing.json' })
local BUILTIN_YAML = mp.command_native({ 'expand-path', '~~exe_dir/runtimes/omniphony/speakers.yaml' })
local SCRIPT = mp.get_script_name()
local applying, menu_open, scheduled = false, false, nil
local test_slot, test_count, test_timer = nil, nil, nil

local function read_text(path)
    if not path or path == '' then return nil end
    local file = io.open(path, 'rb')
    if not file then return nil end
    local text = file:read('*a')
    file:close()
    return text
end

local function read_settings()
    local parsed = utils.parse_json(store.read(PROCESS_PATH) or '')
    if type(parsed) == 'table' then return control_core.normalize(parsed) end
    return control_core.normalize({ upmix = o.upmix, loudness = o.loudness })
end

local settings = read_settings()

local function persist()
    local ok, err = store.write(PROCESS_PATH, utils.format_json(settings))
    if not ok then msg.error('音频处理设置保存失败：' .. tostring(err)) end
end

if (store.read(PROCESS_PATH) or '') == '' then persist() end

local function filter(label, graph)
    return { name = 'lavfi', label = label, enabled = true, params = { graph = graph } }
end

local function current_track()
    return mp.get_property_native('current-tracks/audio')
end

local function passthrough_active()
    return mp.get_property_native('user-data/audio-passthrough/enabled') == 'yes'
        or tostring(mp.get_property('audio-params/format', '')):lower():find('spdif', 1, true) ~= nil
end

local function layout_names()
    local own = mp.get_property('ad-orender-config', '')
    local text = own ~= '' and read_text(own) or nil
    if not text then text = read_text(BUILTIN_YAML) end
    return upmix.layout_names(text)
end

local function output_channel_count()
    local count = mp.get_property_number('audio-out-params/channel-count', 0)
    if count and count > 0 then return math.floor(count) end
    return #layout_names()
end

local function slot_labels(count)
    local names = layout_names()
    local labels = {}
    for index = 1, count or 0 do
        if names[index] then
            labels[index] = upmix.slot_label(index, names)
        else
            labels[index] = string.format('第 %d 路', index)
        end
    end
    return labels
end

local function track_kind_label(track)
    if type(track) ~= 'table' then return '未加载音轨' end
    local codec = tostring(track.codec or '音频')
    local channels = track['audio-channels'] or track['demux-channel-count']
    return codec .. (channels and (' · ' .. tostring(channels) .. ' 声道') or '')
end

local function guard_label()
    local state = mp.get_property_native('user-data/audio-switch-guard')
    local phase = type(state) == 'table' and tostring(state.phase or '') or ''
    if phase == 'retrying' then return '网络换轨中断，正在恢复当前条目' end
    if phase == 'completed' then return '上次换轨已自动恢复' end
    if phase == 'failed' then return '换轨恢复失败，已阻止自动跳集' end
    if phase == 'armed' then return '正在监视网络音轨切换' end
    return '等待播放'
end

local function menu_context()
    local track = current_track()
    local count = output_channel_count()
    return {
        script = SCRIPT,
        track = track_kind_label(track),
        mode_label = (mp.get_property_native('user-data/audio-passthrough/label') or '自动解码'),
        passthrough = passthrough_active(),
        upmix_active = mp.get_property_native('user-data/audio-controls/upmix_active') == true,
        loudness_active = mp.get_property_native('user-data/audio-controls/loudness_active') == true,
        test_slot = test_slot,
        channel_count = count,
        slot_labels = slot_labels(count),
        upmix_schemes = upmix.SCHEMES,
        guard_label = guard_label(),
    }
end

local function refresh_menu()
    if not menu_open then return end
    local model = control_core.menu(settings, menu_context())
    mp.commandv('script-message-to', 'uosc', 'update-menu', utils.format_json(model))
end

local function publish(upmix_active, loudness_active, error_text)
    mp.set_property_native('user-data/audio-controls', {
        upmix = settings.upmix,
        upmix_label = upmix.NAME[settings.upmix] or '原声',
        upmix_active = upmix_active == true,
        loudness = settings.loudness,
        loudness_label = control_core.LOUDNESS_NAME[settings.loudness] or '关闭',
        loudness_active = loudness_active == true,
        test_slot = test_slot,
        test_channels = test_count,
        error = error_text or '',
        guard = mp.get_property_native('user-data/audio-switch-guard'),
    })
    refresh_menu()
end

local function desired_filters()
    local track = current_track()
    local kind = upmix.kind(track)
    local blocked = passthrough_active()
    local wanted = { upmix = {} }

    if not blocked and kind == 'stereo' and settings.upmix ~= 'off'
        and mp.get_property_native('user-data/audio-passthrough/mode') ~= 'binaural' then
        local graph = upmix.stereo_graph(settings.upmix, layout_names())
        if graph then wanted.upmix[#wanted.upmix + 1] = filter('audio-upmix', graph) end
    end

    local track_exists = type(track) == 'table' and not mp.get_property_bool('idle-active', true)
    local loud_graph = control_core.loudness_graph(settings.loudness)
    if not blocked and track_exists and loud_graph then
        wanted.loudness = filter('audio-loudness', loud_graph)
    end

    if test_slot and not mp.get_property_bool('idle-active', true) then
        local graph = upmix.tone_graph(test_count, test_slot, o.test_frequency)
        if graph then wanted.test = filter('audio-speaker-test', graph) end
    end
    return wanted
end

local function apply(reason)
    if applying then return false end
    local chain = mp.get_property_native('af') or {}
    local wanted = desired_filters()
    local desired = chain_core.build(chain, wanted)
    local upmix_active = #wanted.upmix > 0
    local loudness_active = wanted.loudness ~= nil
    if chain_core.signature(chain) == chain_core.signature(desired) then
        publish(upmix_active, loudness_active)
        return true
    end

    applying = true
    local ok, err = mp.set_property_native('af', desired)
    applying = false
    if not ok then
        msg.error(string.format('音频处理滤镜应用失败（%s）：%s', tostring(reason or ''), tostring(err)))
        publish(false, false, tostring(err))
        return false
    end
    msg.verbose(string.format('audio controls: upmix=%s loudness=%s test=%s',
        tostring(upmix_active), tostring(loudness_active), tostring(test_slot or 'off')))
    publish(upmix_active, loudness_active)
    return true
end

local function schedule(delay)
    if scheduled then return end
    scheduled = mp.add_timeout(delay or 0.04, function()
        scheduled = nil
        apply('event')
    end)
end

local function stop_test(show_osd)
    if test_timer then
        test_timer:kill()
        test_timer = nil
    end
    if not test_slot then return end
    test_slot, test_count = nil, nil
    apply('stop-test')
    if show_osd then mp.osd_message('逐声道测试：停止', 1.5) end
end

local function start_test(slot)
    if mp.get_property_bool('idle-active', true) then
        mp.osd_message('逐声道测试需要先打开并播放音频', 3)
        return
    end
    local count = output_channel_count()
    if tostring(slot):lower() == 'next' then
        slot = (test_slot or 0) % math.max(count, 1) + 1
    else
        slot = tonumber(slot)
    end
    slot = slot and math.floor(slot) or 0
    if slot < 1 or slot > count then
        mp.osd_message(string.format('逐声道测试：当前输出只有 %d 路', count), 3)
        return
    end
    if test_timer then test_timer:kill() end
    test_slot, test_count = slot, count
    if not apply('start-test') then
        test_slot, test_count = nil, nil
        mp.osd_message('逐声道测试滤镜加载失败，请查看日志', 4)
        return
    end
    test_timer = mp.add_timeout(o.test_seconds, function()
        test_timer = nil
        stop_test(true)
    end)
    local label = slot_labels(count)[slot] or ('第 ' .. slot .. ' 路')
    mp.osd_message(string.format('逐声道测试：%s（%.1f 秒）', label, o.test_seconds), 2.5)
end

local function request_speakers()
    mp.commandv('script-message-to', 'audio_passthrough', 'speaker-request', 'upmix',
        settings.upmix ~= 'off' and 'yes' or 'no')
end

local function set_upmix(id)
    id = upmix.normalize_scheme(id)
    settings = control_core.normalize({ upmix = id, loudness = settings.loudness })
    persist()
    stop_test(false)
    apply('set-upmix')
    request_speakers()
    mp.osd_message('立体声升混：' .. (upmix.NAME[id] or id), 2)
end

local function set_loudness(id)
    settings = control_core.normalize({ upmix = settings.upmix, loudness = id })
    persist()
    apply('set-loudness')
    mp.osd_message('响度预设：' .. (control_core.LOUDNESS_NAME[settings.loudness] or '关闭'), 2)
end

local function open_menu()
    menu_open = true
    local model = control_core.menu(settings, menu_context())
    mp.commandv('script-message-to', 'uosc', 'open-menu', utils.format_json(model))
end

mp.register_script_message('menu', open_menu)
mp.register_script_message('upmix', set_upmix)
mp.register_script_message('cycle-upmix', function()
    set_upmix(upmix.next_scheme(settings.upmix))
end)
mp.register_script_message('loudness', set_loudness)
mp.register_script_message('cycle-loudness', function()
    set_loudness(control_core.next_loudness(settings.loudness))
end)
-- 快捷键使用同一条受管响度滤镜，保留用户额外添加的均衡器。
mp.register_script_message('switch-loudness', function()
    set_loudness(settings.loudness == 'dialogue' and 'r128' or 'dialogue')
end)
mp.register_script_message('clear-filters', function()
    stop_test(false)
    local had_upmix = settings.upmix ~= 'off'
    settings = control_core.normalize({upmix = 'off', loudness = 'off'})
    persist()
    local ok, err = mp.commandv('af', 'clr', '')
    if not ok then msg.error('清除音频滤镜失败：' .. tostring(err)) end
    if had_upmix then request_speakers() end
    apply('clear-filters')
end)
mp.register_script_message('speaker-test', function(slot)
    if slot == 'stop' then stop_test(true) else start_test(slot) end
end)
mp.register_script_message('stop-test', function() stop_test(true) end)
mp.register_script_message('reload', function()
    settings = read_settings()
    apply('reload')
end)
mp.register_script_message('status', function()
    apply('status')
    mp.osd_message(string.format('升混：%s｜响度：%s｜测试：%s',
        upmix.NAME[settings.upmix] or settings.upmix,
        control_core.LOUDNESS_NAME[settings.loudness] or settings.loudness,
        test_slot and ('第 ' .. test_slot .. ' 路') or '关'), 2.5)
end)

for _, property in ipairs({
    'current-tracks/audio', 'audio-params', 'af', 'audio-out-params',
    'user-data/audio-passthrough/mode', 'user-data/audio-passthrough/enabled',
    'user-data/audio-switch-guard',
}) do
    mp.observe_property(property, 'native', function()
        if applying then return end
        schedule()
    end)
end

mp.observe_property('user-data/uosc/menu/type', 'native', function(_, value)
    if value ~= 'audio_processing' then menu_open = false end
end)

mp.register_event('file-loaded', function() schedule(0.08) end)
mp.register_event('start-file', function()
    if test_slot then stop_test(false) end
end)
mp.register_event('end-file', function()
    if test_slot then stop_test(false) end
    if test_timer then test_timer:kill() test_timer = nil end
    menu_open = false
end)

apply('startup')
