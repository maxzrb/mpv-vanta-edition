---@alias OpenCommandMenuOptions {submenu?: string; mouse_nav?: boolean; on_close?: string | string[]}
---@param data MenuData
---@param opts? OpenCommandMenuOptions
function open_command_menu(data, opts)
	opts = opts or {}
	local menu

	local function run_command(command)
		if type(command) == 'table' then
			---@diagnostic disable-next-line: deprecated
			mp.commandv(unpack(command))
		else
			mp.command(tostring(command))
		end
	end

	local function callback(event)
		if type(menu.root.callback) == 'table' then
			---@diagnostic disable-next-line: deprecated
			mp.commandv(unpack(itable_join({'script-message-to'}, menu.root.callback, {utils.format_json(event)})))
		elseif event.type == 'activate' then
			-- Modifiers and actions are not available on basic non-callback mode menus.
			-- `alt` modifier should activate without closing the menu.
			if (event.modifiers == 'alt' or not event.modifiers) and not event.action then
				run_command(event.value)
			end
			-- Convention: Only pure item activations should close the menu.
			-- Using modifiers or triggering item actions should not.
			if not event.keep_open and not event.modifiers and not event.action then
				menu:close()
			end
		end
	end

	---@type MenuOptions
	local menu_opts = table_assign_props({}, opts, {'mouse_nav'})
	menu = Menu:open(data, callback, menu_opts)
	if opts.submenu then
        menu:activate_menu(opts.submenu)
        if not menu.opts.reopened then menu:set_anchor_menu(opts.submenu) end
    end
	return menu
end

-- 输出模式由同一个音频控制器切换。
mp.register_script_message('open-audio-passthrough-menu', function()
	local current = mp.get_property_native('user-data/audio-passthrough/mode') or 'off'
	local device = mp.get_property_native('user-data/audio-passthrough/device') or 'Windows 默认'
	local audio = mp.get_property_native('user-data/audio-passthrough/audio') or '未加载音轨'
	local choices = {
		{value = 'off', title = '自动解码', hint = 'PCM'},
		{value = 'home', title = 'Dolby + DTS 全部直通', hint = 'HDMI/eARC'},
		{value = 'dolby', title = '仅 Dolby 直通', hint = 'AC-3 / E-AC-3 / TrueHD'},
		{value = 'dts', title = '仅 DTS 直通', hint = 'DTS / DTS-HD'},
	}
	local items = {
		{title = '处理模式', hint = mp.get_property_native('user-data/audio-passthrough/label', '自动解码'), selectable = false, muted = true},
		{title = '实际输出', hint = mp.get_property_native('user-data/audio-passthrough/output') or '等待音频输出', selectable = false, muted = true},
		{title = '输出设备', hint = device, selectable = false, muted = true},
		{title = '当前音轨', hint = audio, selectable = false, muted = true},
	}
    if mp.get_property_native('option-info/ad-orender-output') then
        table.insert(choices, 2, {value = 'speakers', title = '音箱空间渲染', hint = '7.1.4'})
        table.insert(choices, 3, {value = 'binaural', title = '耳机双耳渲染', hint = 'HRTF'})
    end
    for _, choice in ipairs(choices) do
		items[#items + 1] = {
			title = choice.title,
			hint = choice.hint,
			active = current == choice.value,
			value = {'script-message-to', 'audio_passthrough', 'set', choice.value},
		}
	end
	open_command_menu({
		type = 'audio_passthrough',
		title = '空间音频与源码直通',
		items = items,
	})
end)

---@param opts? OpenCommandMenuOptions
local category_icons = {
    ['打开']={'folder_open','65D9F0'}, ['文件']={'insert_drive_file','93C5FD'},
    ['导航']={'explore','6EE7B7'}, ['视频']={'movie','9CB8FF'},
    ['画面']={'palette','FBBF24'}, ['音频']={'volume_up','34D399'},
    ['字幕']={'subtitles','C4B5FD'}, ['界面']={'desktop_windows','F9A8D4'},
    ['工具']={'build','94D6F8'}, ['着色器']={'auto_awesome','FCA5A5'},
    ['视频滤镜']={'tune','FDBA74'}, ['最小化']={'remove','CBD5E1'}, ['退出程序']={'logout','F87171'},
}
local numeric=require 'lib/number_editor'
local Theme=require 'lib/theme'
local input_available, input = pcall(require, 'mp.input')
local appearance
local settings=require 'lib/playback_settings'
local function playback_items()
    local items = get_menu_items()
    for _, item in ipairs(items) do
        local style = category_icons[item.title]
        if style then
            item.leading_icon, item.icon_color = style[1], style[2]
        end
        if item.items and item.title == '画面' then item.hint = mp.get_property_native('user-data/color-target/pipeline_name') end
        if item.items and item.title == '音频' then item.hint = mp.get_property_native('user-data/audio-passthrough/label') end
    end
    return settings(items,appearance)
end

local refresh
local function changed()
    if refresh or not Menu:is_open('menu') then return end
    refresh=mp.add_timeout(0,function()
        refresh=nil
        local menu=Menu:is_open('menu')
        if menu and not menu.current.search then menu:update_items(playback_items());request_render() end
    end)
end
for _,key in ipairs({'color-target/custom','color-target/tune','color-target/preset','color-target/icc','color-target/tuning_mode','color-target/pipeline',
        'dv-map','video-visual','audio-controls/upmix_label','startup-format-logos/settings','quality/active/shader','quality/rules','audio-devices/device_label','episode-preferences/state/tracks_enabled','color-target/tunnel','decode-performance/hwdec-policy','audio-passthrough/mode','beq/label','vst3/label','auto-fullscreen/enabled','minimize-pause-resume/mode','window-controls/ontop-mode','music-mode/mode','gamepad/available',
        'skip-editor/can-undo','subtitle-memory/ref','uosc/playlist-preview/enabled','uosc/playlist-preview/side','adaptive-quality/enabled','adaptive-quality/tier_requested',
        'adaptive-quality/superres_requested','adaptive-quality/superres_enabled','adaptive-quality/guard_enabled','ai-interpolation/auto','ai-interpolation/guard_enabled','ai-interpolation/fallback','keybinding-manager/applied','display-rate','source-reading/mode','spatial/generator-name','av3a','mvc-3d/state'}) do
    mp.observe_property('user-data/'..key,'native',changed)
end
-- 旧设置仍由 dyn_menu 计算状态，鼠标、键盘和快捷键都刷新同一个菜单。
for _,key in ipairs({'brightness','contrast','gamma','saturation','hue'}) do
    mp.observe_property(key,'number',changed)
end
mp.observe_property('menu-data','native',changed)
mp.observe_property('user-data/menu/items','native',changed)
mp.register_script_message('open-color-dir',function()
    local path=mp.command_native({'expand-path','~~/icc'})
    local store=dofile(mp.get_script_directory()..'/../../script-modules/safe-file.lua')
    local ok,err=store.ensure_directory(path)
    if ok then mp.commandv('run','explorer.exe',(path:gsub('/','\\'))) else msg.error(err) end
end)
appearance = {
    {'菜单位置', 'menu_position', {{'cursor','跟随鼠标'},{'left','左侧贴边'},{'right','右侧贴边'}}},
    {'贴边子菜单', 'menu_submenu_mode', {{'drill','单栏下钻'},{'cascade','级联展开'}}},
    {'菜单主题', 'menu_theme', {{'obsidian','黑曜石'},{'amber','琥珀'},{'aurora','极光'},{'violet','紫罗兰'},{'emerald','翡翠'},{'crimson','绯红'}}},
    {'分类图标', 'menu_icon_style', {{'color','彩色'},{'mono','单色'},{'none','隐藏'}}},
    {'按钮文字提示','button_tooltips',{{true,'开启'},{false,'关闭'}}},
    {'底栏按钮大小','controls_size',{{28,'28'},{32,'32'},{36,'36'},{40,'40'},{48,'48'}}},
    {'底栏按钮间距','controls_spacing',{{2,'2'},{6,'6'},{10,'10'},{14,'14'}}},
    {'菜单大小','menu_size',{{'adaptive','跟随窗口'},{'compact','紧凑'},{'normal','标准'},{'large','大号'}}},
    {'菜单底色','menu_frosted',{{true,'磨砂'},{false,'纯色'}}},
    {'输入即搜索','menu_type_to_search',{{true,'开启'},{false,'关闭'}}},
    {'子菜单展开延迟','menu_submenu_delay',{{0,'立即'},{0.05,'50 毫秒'},{0.15,'150 毫秒'},{0.3,'300 毫秒'}}},
}
mp.register_script_message('menu-appearance', function()
    local items = {}
    for _, group in ipairs(appearance) do
        local key, row = group[2], {title=group[1], items={}}
        for _, choice in ipairs(group[3]) do
            local active = options[key] == choice[1]
            if active then row.hint = choice[2] end
            row.items[#row.items+1] = {title=choice[2], active=active,
                value={'script-message-to','uosc','menu-appearance-set',key,tostring(choice[1])}}
        end
        items[#items+1] = numeric(row,'appearance',key,options[key])
    end
    open_command_menu({type='menu-appearance', title='右键菜单外观', items=items})
end)
mp.register_script_message('menu-appearance-set', function(key, value)
    for _, group in ipairs(appearance) do
        if group[2] == key then
            for _, choice in ipairs(group[3]) do
                if value == tostring(choice[1]) then
                    if persist_uosc_option(key,choice[1]) then
                        options[key]=choice[1];handle_options({[key]=true});changed()
                    end
                    return
                end
            end
        end
    end
end)

local function normalize_ui_color(value)
	value = trim(tostring(value or ''))
	local hex = value:gsub('^#', ''):upper()
	if hex:match('^[0-9A-F][0-9A-F][0-9A-F]$') then
		return hex:sub(1, 1):rep(2) .. hex:sub(2, 2):rep(2) .. hex:sub(3, 3):rep(2)
	end
	local normalized = Theme.normalize_hex(hex)
	if normalized then return normalized end
	local r, g, b = value:match('^%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*$')
	r, g, b = tonumber(r), tonumber(g), tonumber(b)
	if r and g and b and r <= 255 and g <= 255 and b <= 255 then
		return string.format('%02X%02X%02X', r, g, b)
	end
end

local function apply_ui_custom_color(value, announce)
	local normalized = normalize_ui_color(value)
	if not normalized then
		mp.osd_message('颜色格式无效，请输入 #RRGGBB、RRGGBB 或 R,G,B', 4)
		return false
	end
	if not persist_uosc_option('ui_color', normalized) then return false end
	options.ui_color = normalized
	handle_options({ui_color = true})
	if announce then
		mp.osd_message('界面配色：#' .. normalized, 3)
	end
	return true
end

local function apply_ui_theme(theme_id, announce)
	local matched
	local palettes = Theme.list()
	for _, palette in ipairs(palettes) do
		if palette.id == theme_id then
			matched = palette
			break
		end
	end
	if not matched then
		mp.osd_message('未知界面配色：' .. tostring(theme_id), 3)
		return false
	end
	if not persist_uosc_options({theme = matched.id, ui_color = 'theme'}) then return false end
	options.theme = matched.id
	options.ui_color = 'theme'
	handle_options({theme = true, ui_color = true})
	if announce then
		mp.osd_message('界面配色：' .. matched.display_name .. ' #' .. matched.accent, 3)
	end
	return true
end

local function open_ui_appearance()
	local current_theme = options.theme or ''
	local custom_color = options.ui_color or 'theme'
	local custom_active = custom_color ~= 'theme'
	local items = {
		{title='Vanta 预设配色', hint='菜单主题独立', selectable=false, muted=true, bold=true, separator=true},
	}
	local palettes = Theme.list()
	for _, palette in ipairs(palettes) do
		local active = not custom_active and palette.id == current_theme
		items[#items + 1] = {
			title=palette.display_name,
			hint='#' .. palette.accent .. (active and ' · 当前' or ''),
			active=active,
			bold=active,
			keep_open=true,
			icon=active and 'radio_button_checked' or 'radio_button_unchecked',
			value={'script-message-to', 'uosc', 'ui-appearance-theme', palette.id},
		}
	end
	items[#items + 1] = {title='自定义颜色', selectable=false, muted=true, bold=true, separator=true}
	items[#items + 1] = {
		title='自定义 RGB / HEX…',
		hint=custom_active and ('#' .. custom_color) or nil,
		active=custom_active,
		icon=custom_active and 'radio_button_checked' or 'edit',
		value={'script-message-to', 'uosc', 'ui-appearance-custom'},
	}
	open_command_menu({type='ui-appearance', title='界面配色（菜单除外）', items=items})
end

mp.register_script_message('ui-appearance', open_ui_appearance)

mp.register_script_message('ui-appearance-theme', function(theme_id)
	if apply_ui_theme(theme_id, true) and Menu:is_open('ui-appearance') then
		open_ui_appearance()
	end
end)

mp.register_script_message('ui-appearance-custom', function()
	if not input_available then
		mp.osd_message('当前核心不支持文本输入', 3)
		return
	end
	local current = options.ui_color or 'theme'
	local default = current == 'theme' and '' or '#' .. current
	input.get({
		prompt='输入界面强调色（RGB：255,128,0；HEX：#FF8000）',
		default_text=default,
		submit=function(text)
			apply_ui_custom_color(text, true)
		end,
	})
end)

-- 兼容上一版临时入口，已有外部快捷键无需改配置。
mp.register_script_message('progress-appearance', open_ui_appearance)
mp.register_script_message('progress-appearance-set', function(value)
	if value == 'theme' then
		if apply_ui_theme(options.theme or '', true) and Menu:is_open('ui-appearance') then
			open_ui_appearance()
		end
		return
	end
	if apply_ui_custom_color(value, true) and Menu:is_open('ui-appearance') then
		open_ui_appearance()
	end
end)
mp.register_script_message('progress-appearance-custom', function()
	mp.commandv('script-message-to', 'uosc', 'ui-appearance-custom')
end)

local reference_white_refresh_timer
local function open_reference_white_menu()
	local control = mp.get_property_native('user-data/color-target/reference_control', {}) or {}
	if control.cb1 == 'sdr' then
		-- CB1 的参考白与伽马成对切换，不能按 1 nit 修改通用映射白。
		mp.commandv('script-message-to', 'uosc', 'cb1-settings')
		return
	end
	local kind = control.kind == 'hdr' and 'hdr' or 'sdr'
	local value = tonumber(control.value)
	local override = control.override or 'auto'
	local label = control.label or (kind == 'hdr' and 'HDR 输出峰值' or 'SDR 参考白')
	local mode_label = kind == 'hdr' and 'HDR 输出' or 'SDR 输出'
	local items = {
		{title=mode_label, hint=label, selectable=false, muted=true, bold=true, separator=true},
		{title='当前值', hint=value and (tostring(value) .. ' nit') or '读取中', selectable=false},
		{title='+1 nit', hint='Ctrl+Up', keep_open=true, value={'script-message', 'reference-white-step', '1'}},
		{title='-1 nit', hint='Ctrl+Down', keep_open=true, value={'script-message', 'reference-white-step', '-1'}},
		{title='+5 nit', keep_open=true, value={'script-message', 'reference-white-step', '5'}},
		{title='-5 nit', keep_open=true, value={'script-message', 'reference-white-step', '-5'}},
		{title='+10 nit', keep_open=true, value={'script-message', 'reference-white-step', '10'}},
		{title='-10 nit', keep_open=true, value={'script-message', 'reference-white-step', '-10'}},
		{title='自动', active=override == 'auto', keep_open=true,
			icon=override == 'auto' and 'radio_button_checked' or 'radio_button_unchecked',
			value={'script-message', 'reference-white-auto'}},
		{title='自定义…', value={'script-message-to', 'uosc', 'reference-white-custom'}},
	}
	open_command_menu({
		type='reference-white',
		title='输出峰值／参考白',
		items=items,
	})
end

mp.register_script_message('reference-white-menu', open_reference_white_menu)
mp.register_script_message('reference-white-refresh', function()
	if reference_white_refresh_timer then reference_white_refresh_timer:kill() end
	reference_white_refresh_timer = mp.add_timeout(.03, function()
		reference_white_refresh_timer = nil
		if Menu:is_open('reference-white') then open_reference_white_menu() end
	end)
end)
mp.register_script_message('reference-white-custom', function()
	if not input_available then
		mp.osd_message('当前核心不支持文本输入', 3)
		return
	end
	local control = mp.get_property_native('user-data/color-target/reference_control', {}) or {}
	local current = tonumber(control.value) and tostring(math.floor(control.value + .5)) or ''
	local label = control.label or '输出峰值或 SDR 参考白'
	local minimum = tonumber(control.minimum) or 10
	local maximum = tonumber(control.maximum) or 10000
	mp.commandv('script-message-to', 'uosc', 'close-menu')
	input.get({
		prompt='输入' .. label .. '（' .. minimum .. '～' .. maximum .. ' nit）',
		default_text=current,
		submit=function(text)
			mp.commandv('script-message', 'reference-white-set', text)
		end,
	})
end)

mp.register_script_message('playback-diagnostics', function()
    local state = mp.get_property_native('user-data/color-target', {})
    local target = mp.get_property_native('video-target-params', {})
    local audio = mp.get_property_native('current-tracks/audio', {})
    local video = mp.get_property_native('current-tracks/video', {})
    local rows = {}
    local function add(title, value)
        if value == nil or value == '' then return end
        rows[#rows+1] = {title=title, hint=tostring(value), selectable=false}
    end
    add('视频解码器',video.decoder)
    local hw = mp.get_property('hwdec-current')
    if video.decoder then add('解码方式',hw and hw ~= 'no' and hw or '软件解码') end
    add('色彩管线',state.pipeline_name)
    add('实际映射',({sdr='CB1 · SDR',hdr10='CB1 · HDR10'})[target['cb1-mapping']])
    if state.signal=='dv' then
        local route = ({hq='HQ 转 SDR',cb1='CB1'})[target['dovi-stability']]
        add('杜比视界防跳变',route or (state.cb1_stability and '待机' or '关闭'))
    end
    if state.custom and state.custom.dv=='tv-led' then add('TV-led',state.tunnel) end
    add('交换链格式',target.pixelformat)
    add('RPU 来源',target['cb1-rpu-source'])
    if target['cb1-sdr-l2-applied'] ~= nil then
        add('SDR L2 调色',target['cb1-sdr-l2-applied'] and '已应用' or '未应用')
    end
    if target['cb1-l8-present'] then add('L8 元数据',target['cb1-l8-applied'] and '已应用' or '未应用') end
    add('映射回退',target['cb1-fallback'])
    add('输出色域',target.primaries)
    add('传递函数',target.gamma)
    add('音频格式',audio['codec-profile'] or audio.codec)
    add('音频解码器',audio.decoder)
    if audio.codec then add('音频输出',mp.get_property_native('user-data/audio-passthrough/output')) end
    add('输出设备',mp.get_property_native('user-data/audio-passthrough/device'))
    add('显示器',state.display)
    add('FFmpeg',mp.get_property('ffmpeg-version'))
    open_command_menu({type='playback-diagnostics',title='影音诊断',items=rows})
end)

mp.register_script_message('cb1-settings', function()
    local state = mp.get_property_native('user-data/color-target', {})
    local prefs = state.cb1_options or {}
    local items = {{title='实际映射', selectable=false, muted=true,
        hint=({sdr='SDR', hdr10='HDR10'})[state.cb1_mapping] or '未启用'}}
    local function group(title, key, values)
        local submenu = {title=title, items={}}
        for _, pair in ipairs(values) do
            local active = pair[1] == prefs[key]
            if active then submenu.hint = pair[2] end
            submenu.items[#submenu.items+1] = {title=pair[2], active=active,
                value={'script-message','cb1-option',key,tostring(pair[1])}}
        end
        items[#items+1] = numeric(submenu,'cb1',key,prefs[key])
    end
    group('输出模式','output',{{'auto','自动分流'},{'sdr','强制 SDR'},{'hdr','强制 HDR10'}})
    group('SDR 参考亮度','white',{{100,'100 nit · Gamma 2.4'},{200,'200 nit · Gamma 2.2'}})
    local peaks = {{0,'跟随显示器'}}
    for _,peak in ipairs({400,600,800,1000,1500,2000,2500,3000,4000}) do
        peaks[#peaks+1] = {peak,peak..' nit'}
    end
    group('HDR 目标峰值亮度','peak',peaks)
    group('目标黑位','black',{{-1,'自动'},{0,'纯黑'},{0.001,'0.001 nit'},{0.005,'0.005 nit'},{0.01,'0.01 nit'},{0.05,'0.05 nit'},{0.1,'0.1 nit'}})
    items[#items+1] = {title='杜比视界防跳变',hint='与 HQ 转 SDR 共用',active=state.cb1_stability == true,value='script-message cb1-stability toggle'}
    open_command_menu({type='cb1-settings',title='CB1 杜比视界',items=items})
end)

function toggle_menu_with_items(opts)
	if Menu:is_open('menu') then
		Menu:close()
	else
		open_command_menu({
			type = 'menu',
			items = playback_items(),
			search_submenus = true,
			defer_submenu_widths = true,
		}, opts)
	end
end

---@alias TrackEventRemove {type: 'remove' | 'delete', index: number; value: any;}
---@alias TrackEventReload {type: 'reload', index: number; value: any;}
---@param opts {type: string; title: string; list_prop: string; active_prop?: string; footnote?: string; serializer: fun(list: any, active: any): MenuDataItem[]; actions?: MenuAction[]; actions_place?: 'inside'|'outside'; on_paste: fun(event: MenuEventPaste); on_move?: fun(event: MenuEventMove); on_activate?: fun(event: MenuEventActivate); on_remove?: fun(event: TrackEventRemove); on_delete?: fun(event: TrackEventRemove); on_reload?: fun(event: TrackEventReload); on_key?: fun(event: MenuEventKey, close: fun())}
function create_self_updating_menu_opener(opts)
	return function()
		if Menu:is_open(opts.type) then
			Menu:close()
			return
		end
		local list = mp.get_property_native(opts.list_prop)
		local active = opts.active_prop and mp.get_property_native(opts.active_prop) or nil
		local menu

		local function update() menu:update_items(opts.serializer(list, active)) end

		local ignore_initial_list = true
		local function handle_list_prop_change(name, value)
			if ignore_initial_list then
				ignore_initial_list = false
			else
				list = value
				update()
			end
		end

		local ignore_initial_active = true
		local function handle_active_prop_change(name, value)
			if ignore_initial_active then
				ignore_initial_active = false
			else
				active = value
				update()
			end
		end

		local function cleanup_and_close()
			mp.unobserve_property(handle_list_prop_change)
			mp.unobserve_property(handle_active_prop_change)
			menu:close()
		end

		local initial_items, selected_index = opts.serializer(list, active)

		---@type MenuAction[]
		local actions = opts.actions or {}
		if opts.on_move then
			actions[#actions + 1] = {
				name = 'move_up',
				icon = 'arrow_upward',
				label = t('Move up') .. ' (ctrl+up/pgup/home)',
				filter_hidden = true,
			}
			actions[#actions + 1] = {
				name = 'move_down',
				icon = 'arrow_downward',
				label = t('Move down') .. ' (ctrl+down/pgdwn/end)',
				filter_hidden = true,
			}
		end
		if opts.on_reload then
			actions[#actions + 1] = {name = 'reload', icon = 'refresh', label = t('Reload') .. ' (f5)'}
		end
		if opts.on_remove or opts.on_delete then
			local label = (opts.on_remove and t('Remove') or t('Delete')) .. ' (del)'
			if opts.on_remove and opts.on_delete then
				label = t('Remove') .. ' (' .. t('%s to delete', 'del, ctrl+del') .. ')'
			end
			actions[#actions + 1] = {name = 'remove', icon = 'delete', label = label}
		end

		function remove_or_delete(index, value, menu_id, modifiers)
			if opts.on_remove and opts.on_delete then
				local method = modifiers == 'ctrl' and 'delete' or 'remove'
				local handler = method == 'delete' and opts.on_delete or opts.on_remove
				if handler then
					handler({type = method, value = value, index = index})
				end
			elseif opts.on_remove or opts.on_delete then
				local method = opts.on_delete and 'delete' or 'remove'
				local handler = opts.on_delete or opts.on_remove
				if handler then
					handler({type = method, value = value, index = index})
				end
			end
		end

		-- Items and active_index are set in the handle_prop_change callback, since adding
		-- a property observer triggers its handler immediately, we just let that initialize the items.
		menu = Menu:open({
			type = opts.type,
			title = opts.title,
			footnote = opts.footnote,
			items = initial_items,
			item_actions = actions,
			item_actions_place = opts.actions_place,
			selected_index = selected_index,
			on_move = opts.on_move and 'callback' or nil,
			on_paste = opts.on_paste and 'callback' or nil,
		}, function(event)
			if event.type == 'activate' then
				if (event.action == 'move_up' or event.action == 'move_down') and opts.on_move then
					local to_index = event.index + (event.action == 'move_up' and -1 or 1)
					if to_index >= 1 and to_index <= #menu.current.items then
						opts.on_move({
							type = 'move',
							from_index = event.index,
							to_index = to_index,
							menu_id = menu.current.id,
						})
						menu:select_index(to_index)
						if not event.is_pointer then
							menu:scroll_to_index(to_index, nil, true)
						end
					end
				elseif event.action == 'reload' and opts.on_reload then
					opts.on_reload({type = 'reload', index = event.index, value = event.value})
				elseif event.action == 'remove' and (opts.on_remove or opts.on_delete) then
					remove_or_delete(event.index, event.value, event.menu_id, event.modifiers)
				else
					opts.on_activate(event --[[@as MenuEventActivate]])
					if event.keep_open then
						-- 开关类菜单项在原菜单中立即刷新勾选状态，不打断连续操作。
						list = mp.get_property_native(opts.list_prop)
						active = opts.active_prop and mp.get_property_native(opts.active_prop) or nil
						update()
					elseif not event.modifiers and not event.action then
						cleanup_and_close()
					end
				end
			elseif event.type == 'key' then
				local item = event.selected_item
				if event.id == 'enter' then
					-- We get here when there's no selectable item in menu and user presses enter.
					cleanup_and_close()
				elseif event.key == 'f5' and opts.on_reload and item then
					opts.on_reload({type = 'reload', index = item.index, value = item.value})
				elseif event.key == 'del' and (opts.on_remove or opts.on_delete) and item then
					if itable_has({nil, 'ctrl'}, event.modifiers) then
						remove_or_delete(item.index, item.value, event.menu_id, event.modifiers)
					end
				elseif opts.on_key then
					opts.on_key(event --[[@as MenuEventKey]], cleanup_and_close)
				end
			elseif event.type == 'paste' and opts.on_paste then
				opts.on_paste(event --[[@as MenuEventPaste]])
			elseif event.type == 'close' then
				cleanup_and_close()
			elseif event.type == 'move' and opts.on_move then
				opts.on_move(event --[[@as MenuEventMove]])
			elseif event.type == 'remove' and opts.on_move then
			end
		end)

		mp.observe_property(opts.list_prop, 'native', handle_list_prop_change)
		if opts.active_prop then
			mp.observe_property(opts.active_prop, 'native', handle_active_prop_change)
		end
	end
end

---@param opts {title: string; type: string; prop: string; enable_prop?: string; secondary?: {prop: string; icon: string; enable_prop?: string}; load_command: string}
function create_select_tracklist_type_menu_opener(opts)
	local snd = opts.secondary
	local function get_props()
		return tonumber(mp.get_property(opts.prop)), snd and tonumber(mp.get_property(snd.prop)) or nil
	end

	local function escape_codec(str)
		if not str or str == '' then return '' end
	
		local codec_map = {
			mpeg2 = "mpeg2",
			dvvideo = "dv",
			pcm = "pcm",
			pgs = "pgs",
			subrip = "srt",
			vtt = "vtt",
			dvd_sub = "vob",
			dvb_sub = "dvb",
			dvb_tele = "teletext",
			arib = "arib"
		}
	
		for key, value in pairs(codec_map) do
			if str:find(key) then
				return value
			end
		end
	
		return str
	end

	local function serialize_tracklist(tracklist)
		local items = {}

		if opts.load_command then
			items[#items + 1] = {
				title = t('Load'),
				bold = true,
				italic = true,
				hint = t('open file'),
				value = '{load}',
			}
		end
		if #items > 0 then
			items[#items].separator = true
		end

		local track_prop_index, snd_prop_index = get_props()
		local filename = mp.get_property_native('filename/no-ext')
		local escaped_filename = filename and regexp_escape(filename)
		local first_item_index = #items + 1
		local active_index = nil
		local disabled_item = nil
		local track_actions = nil
		local track_external_actions = {}

		if snd then
			local action = {
				name = 'as_secondary', icon = snd.icon, label = t('Use as secondary') .. ' (shift+enter/click)',
			}
			track_actions = {action}
			table.insert(track_external_actions, action)
		end
		table.insert(track_external_actions, {name = 'reload', icon = 'refresh', label = t('Reload') .. ' (f5)'})
		table.insert(track_external_actions, {name = 'remove', icon = 'delete', label = t('Remove') .. ' (del)'})

		for _, track in ipairs(tracklist) do
			if track.type == opts.type then
				local hint_values = {}
				local track_selected = track.selected and track.id == track_prop_index
				local snd_selected = snd and track.id == snd_prop_index
				local function h(value)
					value = trim(value)
					if #value > 0 then hint_values[#hint_values + 1] = value end
				end

				if track.lang then h(track.lang) end
				if track['demux-h'] then
					h(track['demux-w'] and (track['demux-w'] .. 'x' .. track['demux-h']) or (track['demux-h'] .. 'p'))
				end
				if track['demux-fps'] then h(string.format('%.5g fps', track['demux-fps'])) end
				if track['codec'] then h(escape_codec(track.codec)) end
				if track['audio-channels'] then
					h(track['audio-channels'] == 1
						and t('%s channel', track['audio-channels'])
						or t('%s channels', track['audio-channels']))
				end
				if track['demux-samplerate'] then h(string.format('%.3g kHz', track['demux-samplerate'] / 1000)) end
				if track['demux-bitrate'] then h(string.format('%.0f kbps', track['demux-bitrate'] / 1000)) end
				if track.forced then h(t('forced')) end
				if track.default then h(t('default')) end
				if track.external then
					local extension = track.title:match('%.([^%.]+)$')
					if track.title and escaped_filename and extension then
						track.title = trim(track.title:gsub(escaped_filename .. '%.?', ''):gsub('%.?([^%.]+)$', ''))
						if track.title == '' or track.lang and track.title:lower() == track.lang:lower() then
							track.title = nil
						end
					end
					h(t('external'))
				end

				items[#items + 1] = {
					title = (track.title and track.title or t('Track %s', track.id)),
					hint = table.concat(hint_values, ', '),
					value = track.id,
					active = track_selected or snd_selected,
					italic = snd_selected,
					icon = snd and snd_selected and snd.icon or nil,
					actions = track.external and track_external_actions or track_actions,
				}

				if track_selected then
					if disabled_item then disabled_item.active = false end
					active_index = #items
				end
			end
		end

		return items, active_index or first_item_index
	end

	local function reload(id)
		if id then mp.commandv(opts.type .. '-reload', id) end
	end
	local function remove(id)
		if id then mp.commandv(opts.type .. '-remove', id) end
	end

	---@param event MenuEventActivate
	local function handle_activate(event)
		if event.value == '{load}' then
			mp.command(opts.load_command)
		else
			if snd and (event.action == 'as_secondary' or event.modifiers == 'shift') then
				local _, snd_track_index = get_props()
				mp.commandv('set', snd.prop, event.value == snd_track_index and 'no' or event.value)
				if snd.enable_prop then
					mp.commandv('set', snd.enable_prop, 'yes')
				end
			elseif event.action == 'reload' then
				reload(event.value)
			elseif event.action == 'remove' then
				remove(event.value)
			elseif not event.modifiers or event.modifiers == 'alt' then
				mp.commandv('set', opts.prop, event.value == get_props() and 'no' or event.value)
				if opts.enable_prop then
					mp.commandv('set', opts.enable_prop, 'yes')
				end
			end
		end
	end

	---@param event MenuEventKey
	local function handle_key(event)
		if event.selected_item then
			if event.id == 'f5' then
				reload(event.selected_item.value)
			elseif event.id == 'del' then
				remove(event.selected_item.value)
			end
		end
	end

	return create_self_updating_menu_opener({
		title = opts.title,
		footnote = t('Toggle to disable.') .. ' ' .. t('Paste path or url to add.'),
		type = opts.type,
		list_prop = 'track-list',
		serializer = serialize_tracklist,
		on_activate = handle_activate,
		on_key = handle_key,
		actions_place = 'outside',
		on_paste = function(event) load_track(opts.type, event.value) end,
	})
end

-- 轨道总览：把视频/音频/字幕轨合并到一个 uosc 菜单，组间用分隔线
function create_tracks_menu_opener()
	local function build_title(track, prefix)
		local type = track.type
		local title = track.title or ''
		if title == '' then
			title = string.format('%s %02.f', type:sub(1, 1):upper() .. type:sub(2), track.id)
		end
		local hints = {}
		if track.codec and track.codec ~= '' then hints[#hints + 1] = track.codec end
		if track['demux-w'] and track['demux-h'] then
			hints[#hints + 1] = track['demux-w'] .. 'x' .. track['demux-h']
		elseif track['demux-h'] then
			hints[#hints + 1] = track['demux-h'] .. 'p'
		end
		if track['demux-fps'] then hints[#hints + 1] = string.format('%.5g fps', track['demux-fps']) end
		if track['audio-channels'] then hints[#hints + 1] = track['audio-channels'] .. ' ch' end
		if track['demux-samplerate'] then
			hints[#hints + 1] = string.format('%.3g kHz', track['demux-samplerate'] / 1000)
		end
		if #hints > 0 then title = string.format('%s [%s]', title, table.concat(hints, ', ')) end
		if track.forced then title = title .. ' (强制)' end
		if track.external then title = title .. ' (外挂)' end
		if track.default then title = title .. ' (*)' end
		if prefix then title = string.format('%s: %s', type:sub(1, 1):upper(), title) end
		return title
	end

	local function serializer(track_list)
		local items = {}
		local active_index = nil
		local function add_group(type, prop, prefix)
			local group_start = #items + 1
			for _, track in ipairs(track_list) do
				if track.type == type then
					local id = tonumber(mp.get_property(prop))
					local active = track.selected and track.id == id
					items[#items + 1] = {
						title = build_title(track, prefix),
						hint = track.lang or '',
						value = {'set', prop, track.id},
						active = active,
					}
					if active then active_index = #items end
				end
			end
			if #items >= group_start then items[#items].separator = true end
		end
		add_group('video', 'vid', true)
		add_group('audio', 'aid', true)
		add_group('sub', 'sid', true)
		if #items > 0 then items[#items].separator = nil end
		return items, active_index
	end

	return create_self_updating_menu_opener({
		title = '轨道',
		type = 'tracks',
		list_prop = 'track-list',
		serializer = serializer,
		on_activate = function(event)
			if type(event.value) == 'table' then
				local prop = event.value[2]
				local id = event.value[3]
				if tonumber(mp.get_property(prop)) == id then
					mp.commandv('set', prop, 'no')
				else
					mp.commandv(unpack(event.value))
				end
			else
				mp.command(tostring(event.value))
			end
		end,
	})
end

---@alias NavigationMenuOptions {type: string, title?: string, allowed_types?: string[], file_actions?: MenuAction[], directory_actions?: MenuAction[], active_path?: string, selected_path?: string; on_close?: fun()}

-- Opens a file navigation menu with items inside `directory_path`.
---@param directory_path string
---@param handle_activate fun(event: MenuEventActivate)
---@param opts NavigationMenuOptions
function open_file_navigation_menu(directory_path, handle_activate, opts)
	if directory_path == '{drives}' then
		if state.platform ~= 'windows' then directory_path = '/' end
	else
		directory_path = normalize_path(mp.command_native({'expand-path', directory_path}))
	end

	opts = opts or {}
	---@type string|nil
	local current_directory = nil
	---@type Menu
	local menu
	---@type string | nil
	local back_path
	local separator = path_separator(directory_path)

	---@param path string Can be path to a directory, or special string `'{drives}'` to get windows drives items.
	---@param selected_path? string Marks item with this path as active.
	---@return MenuStackChild[] menu_items
	---@return number selected_index
	---@return string|nil error
	local function serialize_items(path, selected_path)
		if path == '{drives}' then
			local process = mp.command_native({
				name = 'subprocess',
				capture_stdout = true,
				playback_only = false,
				args = {'fsutil', 'fsinfo', 'drives'},
			})
			local items, selected_index = {}, 1

			if process.status == 0 then
				for drive in process.stdout:gmatch('(%a:)\\') do
					if drive then
						local drive_path = normalize_path(drive)
						items[#items + 1] = {
							title = drive, hint = t('drive'), value = drive_path, active = opts.active_path == drive_path,
						}
						if selected_path == drive_path then selected_index = #items end
					end
				end
			else
				return {}, 1, 'Couldn\'t open drives. Error: ' .. utils.to_string(process.stderr)
			end
			return items, selected_index
		end

		local serialized = serialize_path(path)
		if not serialized then
			return {}, 0, 'Couldn\'t serialize path "' .. path .. '.'
		end
		local files, directories, error = read_directory(serialized.path, {
			types = opts.allowed_types,
			hidden = options.show_hidden_files,
		})
		if error then
			return {}, 1, error
		end
		local is_root = not serialized.dirname

		if not files or not directories then return {}, 0 end

		sort_strings(directories)
		sort_strings(files)

		-- Pre-populate items with parent directory selector if not at root
		-- Each item value is a serialized path table it points to.
		local items = {}

		if is_root then
			if state.platform == 'windows' then
				items[#items + 1] = {title = '..', hint = t('Drives'), value = '{drives}', separator = true, is_to_parent = true}
			end
		else
			items[#items + 1] = {title = '..', hint = t('parent dir'), value = serialized.dirname, separator = true, is_to_parent = true}
		end

		back_path = items[#items] and items[#items].value

		-- 打开方式单选（仅打开文件菜单）：replace=替换当前实例，new=启动新实例，
		-- 点击直接选中对应模式（当前模式高亮），避免 toggle 误切换
		if opts.type == 'open-file' then
			local new_mode = options.menu_open_file_mode == 'new'
			items[#items + 1] = {
				title = '打开方式：替换当前实例',
				value = '{open-mode-replace}',
				icon = 'autorenew',
				active = not new_mode,
				separator = true,
			}
			items[#items + 1] = {
				title = '打开方式：新实例',
				value = '{open-mode-new}',
				icon = 'open_in_new',
				active = new_mode,
				separator = true,
			}
		end

		local selected_index = #items + 1

		for _, dir in ipairs(directories) do
			items[#items + 1] = {
				title = dir .. ' ' .. separator,
				value = join_path(path, dir),
				bold = true,
				actions = opts
					.directory_actions,
			}
		end

		for _, file in ipairs(files) do
			items[#items + 1] = {title = file, value = join_path(path, file), actions = opts.file_actions}
		end

		for index, item in ipairs(items) do
			if not item.is_to_parent then
				if opts.active_path == item.value then
					item.active = true
					if not selected_path then selected_index = index end
				end

				if selected_path == item.value then selected_index = index end
			end
		end

		return items, selected_index
	end

	local menu_data = {
		type = opts.type,
		title = opts.title or '',
		footnote = t('%s to go up in tree.', 'alt+up') .. ' ' .. t('Paste path or url to open.'),
		items = {},
		on_paste = 'callback',
	}

	---@param path string
	local function open_directory(path)
		local items, selected_index, error = serialize_items(path, current_directory)
		if error then
			msg.error(error)
			items = {{title = 'Something went wrong. See console for errors.', selectable = false, muted = true}}
		end

		local title = opts.title
		if not title then
			if path == '{drives}' then
				title = 'Drives'
			else
				local serialized = serialize_path(path)
				title = serialized and serialized.basename .. separator or '??'
			end
		end

		current_directory = path
		menu_data.title = title
		menu_data.items = items
		menu:search_cancel()
		menu:update(menu_data)
		menu:select_index(selected_index)
		menu:scroll_to_index(selected_index, nil, true)
	end

	local function close()
		menu:close()
		if opts.on_close then opts.on_close() end
	end

	---@param event MenuEventActivate
	---@param only_if_dir? boolean Activate item only if it's a directory.
	local function activate(event, only_if_dir)
		local path = event.value
		-- 打开方式单选：点击直接选中对应模式并持久化，刷新菜单显示新状态
		if path == '{open-mode-replace}' or path == '{open-mode-new}' then
			options.menu_open_file_mode = path == '{open-mode-new}' and 'new' or 'replace'
			persist_uosc_option('menu_open_file_mode', options.menu_open_file_mode)
			mp.osd_message(
				options.menu_open_file_mode == 'new' and '打开视频：新 mpv 实例' or '打开视频：替换当前实例',
				2
			)
			open_directory(current_directory)
			return
		end
		local is_drives = path == '{drives}'

		if is_drives then
			open_directory(path)
			return
		end

		local info, error = utils.file_info(path)

		if not info then
			msg.error('Can\'t retrieve path info for "' .. path .. '". Error: ' .. (error or ''))
			return
		end

		if info.is_dir and not event.modifiers and not event.action then
			open_directory(path)
		elseif not only_if_dir then
			handle_activate(event)
		end
	end

	menu = Menu:open(menu_data, function(event)
		if event.type == 'activate' then
			activate(event --[[@as MenuEventActivate]])
		elseif event.type == 'back' or event.type == 'key' and itable_has({'alt+up', 'left'}, event.id) then
			if back_path then open_directory(back_path) end
		elseif event.type == 'paste' then
			handle_activate({type = 'activate', value = event.value})
		elseif event.type == 'key' then
			if event.id == 'right' then
				local selected_item = event.selected_item
				if selected_item then
					activate(table_assign({}, selected_item, {type = 'activate'}), true)
				end
			elseif event.id == 'ctrl+c' and event.selected_item then
				set_clipboard(event.selected_item.value)
			end
		elseif event.type == 'close' then
			close()
		end
	end)

	open_directory(directory_path)

	return menu
end

-- On demand menu items loading
do
	---@type {key: string; cmd: string; comment: string; is_menu_item: boolean}[]|nil
	local all_user_bindings = nil
	---@type MenuStackItem[]|nil
	local menu_items = nil

	local function is_uosc_menu_comment(v) return v:match('^!') or v:match('^menu:') end

	-- Returns all relevant bindings from `input.conf`, even if they are overwritten
	-- (same key bound to something else later) or have no keys (uosc menu items).
	function get_all_user_bindings()
		if all_user_bindings then return all_user_bindings end
		all_user_bindings = {}

		local input_conf_property = mp.get_property_native('input-conf')
		local input_conf_iterator
		if input_conf_property:sub(1, 9) == 'memory://' then
			-- mpv.net v7
			local input_conf_lines = split(input_conf_property:sub(10), '\n')
			local i = 0
			input_conf_iterator = function()
				i = i + 1
				return input_conf_lines[i]
			end
		else
			local input_conf = input_conf_property == '' and '~~/input.conf' or input_conf_property
			local input_conf_path = mp.command_native({'expand-path', input_conf})
			local input_conf_meta, meta_error = utils.file_info(input_conf_path)

			-- File doesn't exist
			if not input_conf_meta or not input_conf_meta.is_file then
				menu_items = create_default_menu_items()
				return menu_items, all_user_bindings
			end

			input_conf_iterator = io.lines(input_conf_path)
		end

		for line in input_conf_iterator do
			local key, command, comment = string.match(line, '%s*([%S]+)%s+([^#]*)%s*(.-)%s*$')
			local is_commented_out = key and key:sub(1, 1) == '#'

			if comment and #comment > 0 then comment = comment:sub(2) end
			if command then command = trim(command) end

			local is_menu_item = comment and is_uosc_menu_comment(comment)

			if key
				-- Filter out stuff like `#F2`, which is clearly intended to be disabled
				and not (is_commented_out and #key > 1)
				-- Filter out comments that are not uosc menu items
				and (not is_commented_out or is_menu_item) then
				all_user_bindings[#all_user_bindings + 1] = {
					key = key,
					cmd = command,
					comment = comment or '',
					is_menu_item = is_menu_item,
				}
			end
		end

		return all_user_bindings
	end

	-- 共用动态菜单已经求值的勾选状态，避免两套菜单各自解释配置表达式。
	local function sync_menu_checked_state(items)
		local native = mp.get_property_native('menu-data') or mp.get_property_native('user-data/menu/items')
		if type(native) ~= 'table' then return items end
		local states = {}
		local function collect(list, parents)
			for _, item in ipairs(list) do
				local title = trim(item.title or '')
				local path = parents .. '/' .. title
				if type(item.state) == 'table' then
					states[path] = false
					for _, state in ipairs(item.state) do
						if state == 'checked' then states[path] = true; break end
					end
				end
				if type(item.submenu) == 'table' then collect(item.submenu, path) end
			end
		end
		local function apply(list, parents)
			for _, item in ipairs(list) do
				local title = trim(item.title or '')
				local path = parents .. '/' .. (item.state_title or title)
				-- 只对视频滤镜下的补帧组同步勾选，不改变点击后收起菜单的行为。
				if path ~= '/着色器' and (parents ~= '/视频滤镜' or title == '补帧') then
					if states[path] ~= nil then
						item.checked = states[path]
						item.active = item.checked
						if parents ~= '/视频滤镜/补帧' then item.keep_open = true end
					end
					if item.items then apply(item.items, path) end
				end
			end
		end
		collect(native, '')
		apply(items, '')
		return items
	end

	function get_menu_items()
		if menu_items then
			return sync_menu_checked_state(menu_items)
		end

		local all_user_bindings = get_all_user_bindings()
		local main_menu = {items = {}, items_by_command = {}}
		local by_id = {}

		for _, bind in ipairs(all_user_bindings) do
			local key, command, comment = bind.key, bind.cmd, bind.comment
			local title = ''

			if comment then
				-- 只扫描到第一个菜单标注，避免匹配普通长注释的每个起点。
				for part in (comment .. '#'):gmatch('([^#]*)#') do
					local label = part:match('^!%s*(.*)%s*') or part:match('^menu:%s*(.*)%s*')
					if label then
						title = label
						break
					end
				end
			end

			if title ~= '' then
				local is_dummy = key:sub(1, 1) == '#'
				local submenu_id = ''
				local target_menu = main_menu
				local title_parts = split(title or '', ' *> *')

				for index, title_part in ipairs(#title_parts > 0 and title_parts or {''}) do
					if index < #title_parts then
						submenu_id = submenu_id .. title_part

						if not by_id[submenu_id] then
							local items = {}
							by_id[submenu_id] = {items = items, items_by_command = {}}
							target_menu.items[#target_menu.items + 1] = {title = title_part, items = items}
						end

						target_menu = by_id[submenu_id]
					else
						-- If command is already in menu, just append the key to it
						if key ~= '#' and command ~= '' and target_menu.items_by_command[command] then
							local hint = target_menu.items_by_command[command].hint
							local key_human = keybind_to_human(key)
							target_menu.items_by_command[command].hint = hint and hint .. ', ' .. key_human or key_human
						else
							-- Separator
							if title_part:sub(1, 3) == '---' then
								local last_item = target_menu.items[#target_menu.items]
								if last_item then last_item.separator = true end
							elseif command ~= 'ignore' then
								local shortcut = not is_dummy and keybind_to_human(key) or nil
								local state_title = trim(title_part)
								title_part = state_title
								local label, suffix = title_part:match('^(.-) · ([^ ]+)$')
								if shortcut and suffix and shortcut:lower() == suffix:lower() then title_part = label end
								local item = {
									title = title_part, state_title = state_title,
									hint = shortcut,
									value = command,
								}
								if command == '' then
									item.selectable = false
									item.muted = true
									item.italic = true
								else
									target_menu.items_by_command[command] = item
								end
								target_menu.items[#target_menu.items + 1] = item
							end
						end
					end
				end
			end
		end

		menu_items = #main_menu.items > 0 and main_menu.items or create_default_menu_items()
		return sync_menu_checked_state(menu_items)
	end
end

-- Adapted from `stats.lua`
function get_keybinds_items()
	local items = {}
	-- uosc and mpv-menu-plugin binds with no keys
	local no_key_menu_binds = itable_filter(
		get_all_user_bindings(),
		function(b) return b.is_menu_item and b.cmd and b.cmd ~= '' and (b.key == '#' or b.key == '_') end
	)
	local binds_dump = itable_join(find_active_keybindings(), no_key_menu_binds)
	local ids = {}

	-- Convert to menu items
	for _, bind in pairs(binds_dump) do
		local id = bind.key .. '<>' .. bind.cmd
		if not ids[id] then
			ids[id] = true
			items[#items + 1] = {title = bind.cmd, hint = keybind_to_human(bind.key) or bind.key, value = bind.cmd}
		end
	end

	-- Sort
	table.sort(items, function(a, b) return a.title < b.title end)

	return #items > 0 and items or {
		{
			title = t('%s are empty', '`input-bindings`'),
			selectable = false,
			align = 'center',
			italic = true,
			muted = true,
		},
	}
end

function open_stream_quality_menu()
	if Menu:is_open('stream-quality') then
		Menu:close()
		return
	end

	local ytdl_format = mp.get_property_native('ytdl-format')
	local items = {}
	---@type Menu
	local menu

	for _, height in ipairs(config.stream_quality_options) do
		local format = 'bestvideo[height<=?' .. height .. ']+bestaudio/best[height<=?' .. height .. ']'
		items[#items + 1] = {title = height .. 'p', value = format, active = format == ytdl_format}
	end

	menu = Menu:open({type = 'stream-quality', title = t('Stream quality'), items = items}, function(event)
		if event.type == 'activate' then
			mp.set_property('ytdl-format', event.value)

			-- Reload the video to apply new format
			-- This is taken from https://github.com/jgreco/mpv-youtube-quality
			-- which is in turn taken from https://github.com/4e6/mpv-reload/
			local duration = mp.get_property_native('duration')
			local time_pos = mp.get_property('time-pos')

			mp.command('playlist-play-index current')

			-- Tries to determine live stream vs. pre-recorded VOD. VOD has non-zero
			-- duration property. When reloading VOD, to keep the current time position
			-- we should provide offset from the start. Stream doesn't have fixed start.
			-- Decent choice would be to reload stream from it's current 'live' position.
			-- That's the reason we don't pass the offset when reloading streams.
			if duration and duration > 0 then
				local function seeker()
					mp.commandv('seek', time_pos, 'absolute')
					mp.unregister_event(seeker)
				end
				mp.register_event('file-loaded', seeker)
			end

			if not event.alt then menu:close() end
		end
	end)
end

-- Windows 新窗口使用当前核心，独立配置目录不能用来推断安装路径。
local function find_mpv_executable()
	if state.platform == 'windows' then
		local path = mp.command_native({'expand-path', '~~exe_dir/mpv.exe'})
		local info = path and utils.file_info(path)
		if info and info.is_file then return path end
		mp.msg.error('无法定位当前 mpv.exe')
		return nil
	end
	local config_dir = mp.command_native({'expand-path', '~~/'})
	if config_dir and config_dir ~= '' then
		local parent = select(1, utils.split_path(config_dir))
		if parent and parent ~= '' then
			local candidate = utils.join_path(
				parent,
				'mpv'
			)
			local info = utils.file_info(candidate)
			if info and info.is_file then return candidate end
		end
	end
	return 'mpv'
end

-- 启动新 mpv 实例播放指定路径（保持当前实例不变）
local function open_in_new_instance(path)
	local executable = find_mpv_executable()
	if not executable then return end
	local args = {executable, path}
	if state.platform == 'windows' then
		utils.subprocess_detached({args = args, cancellable = false})
	else
		utils.subprocess({args = args, cancellable = false})
	end
end

function open_open_file_menu()
	if Menu:is_open('open-file') then
		Menu:close()
		return
	end

	---@type Menu | nil
	local menu
	local directory
	local active_file

	if state.path == nil or is_protocol(state.path) then
		directory = options.default_directory
		active_file = nil
	else
		local serialized = serialize_path(state.path)
		if serialized then
			directory = serialized.dirname
			active_file = serialized.path
		end
	end

	if not directory then
		msg.error('Couldn\'t serialize path "' .. state.path .. '".')
		return
	end

	-- Update active file in directory navigation menu
	local function handle_file_loaded()
		if menu and menu:is_alive() then
			menu:activate_one_value(normalize_path(mp.get_property_native('path')))
		end
	end

	menu = open_file_navigation_menu(
		directory,
		function(event)
			if not menu then return end
			local command = has_any_extension(event.value, config.types.playlist) and 'loadlist' or 'loadfile'
			if event.modifiers == 'shift' or event.action == 'add_to_playlist' then
				mp.commandv(command, event.value, 'append')
				local serialized = serialize_path(event.value)
				local filename = serialized and serialized.basename or event.value
				mp.commandv('show-text', t('Added to playlist') .. ': ' .. filename, 3000)
			elseif itable_has({nil, 'ctrl', 'alt', 'alt+ctrl'}, event.modifiers) and itable_has({nil, 'force_open'}, event.action) then
				-- 打开方式：new=启动新实例；replace=替换当前实例。
				-- Ctrl+点击（force_open）始终在当前实例打开，作为显式覆盖
				local is_force_open = event.action == 'force_open' or event.modifiers == 'ctrl'
				if options.menu_open_file_mode == 'new' and not is_force_open then
					open_in_new_instance(event.value)
					menu:close()
				else
					mp.commandv(command, event.value)
					if not event.alt then menu:close() end
				end
			end
		end,
		{
			type = 'open-file',
			allowed_types = config.types.media,
			active_path = active_file,
			directory_actions = {
				{name = 'add_to_playlist', icon = 'playlist_add', label = t('Add to playlist') .. ' (shift+enter/click)'},
				{name = 'force_open', icon = 'play_circle_outline', label = t('Open in mpv') .. ' (ctrl+enter/click)'},
			},
			file_actions = {
				{name = 'add_to_playlist', icon = 'playlist_add', label = t('Add to playlist') .. ' (shift+enter/click)'},
			},
			keep_open = true,
			on_close = function() mp.unregister_event(handle_file_loaded) end,
		}
	)
	if menu then mp.register_event('file-loaded', handle_file_loaded) end
end

---@param opts {prop: 'sub'|'audio'|'video'; title: string; loaded_message: string; allowed_types: string[]}
function create_track_loader_menu_opener(opts)
	local menu_type = 'load-' .. opts.prop
	return function()
		if Menu:is_open(menu_type) then
			Menu:close()
			return
		end

		---@type Menu
		local menu
		local path = state.path
		if path then
			if is_protocol(path) then
				path = false
			else
				local serialized_path = serialize_path(path)
				path = serialized_path ~= nil and serialized_path.dirname or false
			end
		end
		if not path then
			path = options.default_directory
		end

		local function handle_activate(event)
			load_track(opts.prop, event.value)
			local serialized = serialize_path(event.value)
			local filename = serialized and serialized.basename or event.value
			mp.commandv('show-text', opts.loaded_message .. ': ' .. filename, 3000)
			if not event.alt then menu:close() end
		end

		menu = open_file_navigation_menu(path, handle_activate, {
			type = menu_type, title = opts.title, allowed_types = opts.allowed_types,
		})
	end
end
