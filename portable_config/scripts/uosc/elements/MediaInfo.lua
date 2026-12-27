local Element = require('elements/Element')
local mp_utils = require('mp.utils')

local function load_media_format_info()
	local candidates = {
		mp.command_native({'expand-path', '~~/script-modules/media-format-info.lua'}),
	}
	local source = debug.getinfo(1, 'S').source:gsub('^@', '')
	local script_dir = select(1, mp_utils.split_path(source))
	local parent = ''
	for _ = 1, 4 do
		parent = parent .. '../'
		candidates[#candidates + 1] = mp_utils.join_path(
			script_dir, parent .. 'script-modules/media-format-info.lua'
		)
	end
	for _, path in ipairs(candidates) do
		local ok, result = pcall(dofile, path)
		if ok and type(result) == 'table' then return result end
	end
	error('无法加载 media-format-info.lua')
end

local MediaFormatInfo = load_media_format_info()

---@class MediaInfo : Element
local MediaInfo = class(Element)

-- 与参考版一致的胶囊几何参数（逻辑像素，随底栏 DPI/窄窗口比例统一缩放）
local MEDIA_INFO_FONT_SIZE = 14
local MEDIA_INFO_CAPSULE_HEIGHT = 27
local MEDIA_INFO_TIMELINE_OFFSET = 30
local MEDIA_INFO_LETTER_SPACING = 0.2

local function format_rate(bits_per_second)
	local value = tonumber(bits_per_second) or 0
	if value <= 0 then return '' end
	if value >= 100000000 then return string.format('%d Mbps', math.floor(value / 1000000 + 0.5)) end
	if value >= 1000000 then return string.format('%.1f Mbps', value / 1000000) end
	return string.format('%d Kbps', math.floor(value / 1000 + 0.5))
end

-- 实时码率：视频 + 音频（mpv 实时属性）
local function read_live_bitrate(rates)
	local bitrate = (rates['video-bitrate'] or 0) + (rates['audio-bitrate'] or 0)
	if bitrate > 0 then return bitrate end
	-- 兜底：当前视频/音频轨道 demux 码率求和
	return (rates['current-tracks/video'] or 0) + (rates['current-tracks/audio'] or 0)
end

-- 平均码率：文件总大小 / 时长（含音频及全部封装数据）
local function read_average_bitrate(rates)
	local size, duration = rates['file-size'] or 0, rates.duration or 0
	if size > 0 and duration > 0 then return size * 8 / duration end
	return 0
end

-- 实时码率平滑：视频/音频属性的刷新频率不同，直接求和会时快时慢地跳。
-- 用按时间常数的指数移动平均，让显示值以均匀速度逼近目标值。
local function smooth_bitrate(filter, target)
	local tau = options.media_info_bitrate_smoothing or 0
	if tau <= 0 then
		-- 平滑关闭：直接显示目标值
		filter.value, filter.time, filter.display, filter.mean = target, mp.get_time(), target, target
		return target
	end
	local now = mp.get_time()
	if filter.time <= 0 then
		-- 首个样本直接采用，避免文件开头从 0 缓慢爬升
		filter.value, filter.time, filter.display, filter.mean = target, now, target, target
		return target
	end
	local dt = math.max(0, now - filter.time)
	filter.time = now

	-- 一级滤波：短期平均，抹掉帧级高频抖动（如 VBR 场景切换时的码率横跳）
	local short_tau = math.max(0.2, tau / 5)
	local alpha1 = dt > 0 and (1 - math.exp(-dt / short_tau)) or 1
	filter.mean = filter.mean + (target - filter.mean) * alpha1

	-- 二级滤波：基于短期平均做平滑，波动越大时间常数越大，抑制剧烈抖动
	local deviation = math.abs(filter.mean - filter.display) / math.max(math.abs(filter.display), 1)
	local smooth_tau = tau
	if deviation >= 0.5 then
		smooth_tau = tau * 3
	elseif deviation >= 0.25 then
		smooth_tau = tau * 2
	end

	-- 严格按时间常数的 EMA。不设下限（高频刷新时自然平滑），
	-- 仅限制单次最大步长，防止低频刷新或突变时数字瞬跳
	local alpha2 = dt > 0 and (1 - math.exp(-dt / smooth_tau)) or 1
	alpha2 = math.min(alpha2, 0.3)
	filter.value = filter.value + (filter.mean - filter.value) * alpha2

	-- 滞回阈值：与当前显示值偏差不足该比例时不更新显示，避免数字来回跳
	local threshold = options.media_info_bitrate_deadband or 0.02
	if math.abs(filter.value - filter.display) / math.max(math.abs(filter.display), 1) >= threshold then
		filter.display = filter.value
	end
	return filter.display
end

local function read_bitrate(mode, filter, rates)
	-- 返回格式化字符串与是否为平均值，标签随实际数据源显示
	local live, avg = read_live_bitrate(rates), read_average_bitrate(rates)
	local bitrate, is_avg
	if mode == 'avg' and avg > 0 then
		bitrate, is_avg = avg, true
	elseif mode == 'live' and live > 0 then
		bitrate, is_avg = live, false
	elseif avg > 0 then
		bitrate, is_avg = avg, true
	elseif live > 0 then
		bitrate, is_avg = live, false
	end
	if bitrate and bitrate > 0 then
		-- 仅实时码率需要平滑；平均码率是常量，直接显示
		if not is_avg and filter then bitrate = smooth_bitrate(filter, bitrate) end
		return format_rate(bitrate), is_avg
	end
	return '', false
end

local function read_network_speed(rates)
	-- 使用 mpv 的解复用状态，而非从路径文本推断网络媒体。
	if not rates['demuxer-via-network'] then return '' end
	local bytes = rates['cache-speed'] or 0
	if bytes <= 0 then return '' end
	if bytes >= 1024 * 1024 then return string.format('↓ %.1f MB/s', bytes / 1024 / 1024) end
	return string.format('↓ %d KB/s', math.floor(bytes / 1024 + 0.5))
end

local function append(parts, text, tone, group, compact_before)
	if text and text ~= '' then
		parts[#parts + 1] = {
			text = tostring(text),
			tone = tone or 'base',
			group = group or 'base',
			compact_before = compact_before == true,
		}
	end
end

local function media_segments(info, passthrough)
	local parts = {}
	-- 硬解/软解放在最前，一眼确认当前解码状态
	if info.hwdec == 'HW' then
		append(parts, '硬解', 'muted', 'decode')
	elseif info.hwdec == 'SW' then
		append(parts, '软解', 'muted', 'decode')
	else
		append(parts, '解码未知', 'muted', 'decode')
	end
	append(parts, info.resolution_long, 'primary', 'picture')
	if info.dynamic_range ~= '' then
		append(parts, info.dynamic_range, 'hero', 'picture')
	end
	append(parts, info.video_codec, 'primary', 'video')
	append(parts, info.fps_label, 'muted', 'video')
	if info.audio_present then
		append(parts, info.audio_codec, 'primary', 'audio')
		append(parts, info.audio_layout, 'muted', 'audio')
	end
	if passthrough then
		append(parts, '源码直通', 'hero', 'audio', true)
	end
	return parts
end

local function rate_segments(bitrate, is_avg, network)
	local parts = {}
	if bitrate ~= '' then
		append(parts, is_avg and '平均码率' or '实时码率', 'muted', 'throughput')
		append(parts, bitrate, 'primary', 'throughput', true)
		-- 标记可点击：点击后在实时码率 / 平均码率之间循环切换
		parts[#parts - 1].click_target = 'bitrate'
		parts[#parts].click_target = 'bitrate'
	end
	if network ~= '' then
		append(parts, '网络', 'muted', 'throughput')
		append(parts, network, 'primary', 'throughput', true)
	end
	return parts
end

-- 只沿用上一轮同位置、同文字和字重的测量。数字持续变化时也不会积累历史记录。
local function prepare_item(segment, scale, base_opts, previous)
	if previous and previous.text == segment.text and previous.tone == segment.tone then return previous end
	local opts, opacity = table_assign({}, base_opts), 0.98
	if segment.tone == 'hero' then
		opts.color = config.color.match or config.color.accent or fg
		opts.bold, opacity = true, 0.92
	elseif segment.tone == 'primary' then
		opts.bold, opacity = true, 1
	elseif segment.tone == 'muted' then
		opts.color = config.color.time_current or bgt
		opacity = 0.90
	end
	if segment.text:match('^[%w%s%./%-]+$') then
		opts.spacing = MEDIA_INFO_LETTER_SPACING * scale
	end
	local width = text_width(segment.text, opts)
	if opts.spacing then width = width + math.max(0, #segment.text - 1) * opts.spacing end
	return {text = segment.text, tone = segment.tone, opts = opts, width = width, opacity = opacity}
end

-- 胶囊分组、字号和文字宽度只依赖内容与样式，移动和渐隐仅需重画。
local function prepare_groups(segments, scale, previous)
	local item_gap, compact_gap = round(12 * scale), round(5 * scale)
	local base_opts = {
		size = round(MEDIA_INFO_FONT_SIZE * scale),
		color = config.color.menu_text or config.color.time_current or bgt,
		-- 描边保持与底栏按钮相同的 DPI 线宽，不叠加窄窗口压缩。
		border = math.max(1, options.text_border * state.scale),
		border_color = bg,
		shadow = 0,
		bold = false,
	}
	local groups = {}
	for _, segment in ipairs(segments) do
		local key = segment.group == 'decode' and 'picture' or segment.group
		local group = groups[#groups]
		if not group or group.key ~= key then
			group = {key = key, width = 0, items = {}}
			groups[#groups + 1] = group
		end
		if segment.tone == 'hero' then group.hero = true end
		local prior = previous and previous[#groups]
		local index = #group.items + 1
		local item = prepare_item(segment, scale, base_opts, prior and prior.items[index])
		item.gap = index == 1 and 0 or (segment.compact_before and compact_gap or item_gap)
		item.click_target = segment.click_target
		group.items[index] = item
		group.width = group.width + item.gap + item.width
	end
	return groups
end

local function render_groups(ass, x, y, groups, visibility, max_x, scale, start_x)
	local capsule_gap = round(7 * scale)
	local capsule_padding = round(9 * scale)
	local capsule_height = round(MEDIA_INFO_CAPSULE_HEIGHT * scale)
	local capsule_radius = round(5 * scale)
	local cursor_x, click_hits = start_x or x, {}
	local hero_accent = config.color.match or config.color.accent or fg
	for _, group in ipairs(groups) do
		local capsule_width = group.width + capsule_padding * 2
		local leading_gap = cursor_x > x and capsule_gap or 0
		if cursor_x + leading_gap + capsule_width > max_x then return cursor_x, click_hits, false end
		cursor_x = cursor_x + leading_gap

		ass:rect(cursor_x, y - capsule_height / 2, cursor_x + capsule_width, y + capsule_height / 2, {
			color = config.color.menu_background or bg,
			border = math.max(0.75, 0.85 * scale),
			border_color = group.hero and hero_accent
				or config.color.menu_foreground or config.color.timeline_track or fg,
			opacity = {
				main = visibility * 0.38,
				border = visibility * (group.hero and 0.54 or 0.44),
			},
			radius = capsule_radius,
		})

		local text_x = cursor_x + capsule_padding
		for _, item in ipairs(group.items) do
			text_x = text_x + item.gap
			item.opts.opacity = visibility * item.opacity
			local item_x0 = text_x
			ass:txt(text_x, y, 4, item.text, item.opts)
			text_x = text_x + item.width
			-- 同一 click_target 的连续文本合并为一个命中区（码率标签 + 数值）
			if item.click_target then
				local target = item.click_target
				local hit = click_hits[target]
				if not hit then
					hit = {
						ax = item_x0,
						ay = y - capsule_height / 2,
						bx = text_x,
						by = y + capsule_height / 2,
					}
					click_hits[target] = hit
				else
					hit.bx = text_x
				end
			end
		end

		cursor_x = cursor_x + capsule_width
	end
	return cursor_x, click_hits, true
end

function MediaInfo:new() return Class.new(self) --[[@as MediaInfo]] end

function MediaInfo:init()
	-- MediaInfo 由 Controls 锚点驱动，不使用自身坐标参与 proximity，避免默认原点误触发。
	Element.init(self, 'media_info', {
		render_order = 5.5, anchor_id = 'controls', proximity_axis = 'none',
	})
	-- 码率显示模式：'live' 实时码率 / 'avg' 平均码率，点击胶囊文本循环切换
	self.bitrate_mode = 'live'
	self.toggle_bitrate = function()
		self.bitrate_mode = self.bitrate_mode == 'avg' and 'live' or 'avg'
		request_render()
	end
	-- 记录本帧实际绘制的胶囊范围，供速度滑块做碰撞检测
	self.layout_x, self.layout_y, self.layout_width = 0, 0, 0
	-- 实时码率平滑滤波器状态：value=内部跟踪值，display=实际显示值，mean=短期平均
	self.bitrate_filter = { value = 0, time = 0, display = 0, mean = 0 }
	-- 参考 Yaozhi 时间轴的失效缓存；静态格式不随每次动画重绘重复读取。
	self.media_info, self.media_info_dirty = nil, true
	-- 控件隐藏时只记失效，下次显示会重新采集。仍占有布局时须请求清屏。
	local function refresh_visible()
		if self.enabled and (self.layout_width > 0 or
			(state.is_video and not state.is_idle and self:get_visibility() > 0)) then
			request_render()
		end
	end
	local function refresh()
		self.media_info_dirty = true
		refresh_visible()
	end
	local last_params
	self:observe_mp_property('video-params', 'native', function(_, params)
		local previous = last_params
		last_params = params
		if not MediaFormatInfo.same_video_labels(previous, params) then refresh() end
	end)
	for _, property in ipairs({
		'hwdec-current', 'video-frame-info/interlaced', 'video-codec',
		'audio-codec', 'audio-params', 'audio-channels', 'track-list', 'vid', 'aid',
	}) do
		self:observe_mp_property(property, 'native', refresh)
	end
	-- 观察器提供初值和后续变化。动画逐帧做平滑，不必反复跨脚本读取相同数值。
	local rates = {network = ''}
	self.rates = rates
	-- 帧率单独刷新。可变帧率的微小波动不影响格式、色域或音频轨道。
	local function update_fps(name, value)
		rates[name] = value
		local info = self.media_info
		if self.media_info_dirty or not info then return end
		local fps, label = MediaFormatInfo.frame_rate(rates['estimated-vf-fps'], rates['container-fps'])
		info.fps = fps
		if label ~= info.fps_label then
			info.fps_label = label
			self.render_cache = nil
			refresh_visible()
		end
	end
	self:observe_mp_property('estimated-vf-fps', 'native', update_fps)
	self:observe_mp_property('container-fps', 'native', update_fps)
	for _, property in ipairs({'current-tracks/video', 'current-tracks/audio'}) do
		self:observe_mp_property(property, 'native', function(name, track)
			rates[name] = type(track) == 'table' and tonumber(track['demux-bitrate']) or nil
			refresh()
		end)
	end
	self:observe_mp_property('audio-out-params/format', 'string', function(_, format)
		rates.passthrough = (format or ''):lower():find('spdif-', 1, true) == 1
		refresh_visible()
	end)
	for _, property in ipairs({'video-bitrate', 'audio-bitrate', 'cache-speed', 'demuxer-via-network',
		'file-size', 'duration'}) do
		self:observe_mp_property(property, 'native', function(name, value)
			rates[name] = value
			-- 始终保存最新值。只在可能影响当前显示内容时才唤醒渲染器。
			if name == 'cache-speed' or name == 'demuxer-via-network' then
				local network = read_network_speed(rates)
				if network == rates.network then return end
				rates.network = network
			elseif name == 'file-size' or name == 'duration' then
				if self.bitrate_mode == 'live' and read_live_bitrate(rates) > 0 then return end
			elseif self.bitrate_mode == 'avg' and read_average_bitrate(rates) > 0 then
				return
			end
			refresh_visible()
		end)
	end
	self:register_mp_event('file-loaded', function()
		last_params = nil
		-- 切换文件后重置平滑状态，避免沿用上一文件的码率
		self.bitrate_filter.value = 0
		self.bitrate_filter.time = 0
		self.bitrate_filter.display = 0
		self.bitrate_filter.mean = 0
		refresh()
	end)
	self:register_mp_event('video-reconfig', refresh)
end

function MediaInfo:on_display()
	self.render_cache = nil
	request_render()
end

function MediaInfo:on_options()
	self.render_cache = nil
	request_render()
end

-- 鼠标 Y 轴靠近进度条时与速度滑块同步渐隐（避免遮挡悬停信息），
-- 鼠标位于胶囊或双行后的速度滑块区域内保持可见，不影响交互
function MediaInfo:get_visibility()
	local base = Element.get_visibility(self)
	local timeline = Elements.timeline
	if not (timeline and timeline.enabled and timeline.size > 0) then return base end
	local center_y = self:get_center_y()
	local height = self:get_height()
	local top, bottom = nil, nil
	if center_y and height and height > 0 then
		local pad = round(2 * get_controls_scale())
		top = center_y - height / 2 - pad
		bottom = center_y + height / 2 + pad
	end
	local speed = Elements.speed
	local mouse_in_speed = speed and speed.enabled
		and cursor.y >= speed.ay and cursor.y <= speed.by
	if mouse_in_speed then return base end
	local fade, mouse_in_element = get_timeline_hover_fade(timeline, top, bottom)
	if mouse_in_element then return base end
	if fade <= 0 then return base end
	if fade >= 1 then return 0 end
	return base * (1 - fade)
end

-- 供速度滑块等元素对齐胶囊高度
function MediaInfo:get_height()
	return round(MEDIA_INFO_CAPSULE_HEIGHT * get_controls_scale())
end

-- 返回本帧媒体信息胶囊的实际布局范围；未绘制时返回 nil
function MediaInfo:get_layout_rect()
	if not self.layout_width or self.layout_width <= 0 then return nil end
	local height = self:get_height()
	return {
		ax = self.layout_x,
		ay = self.layout_y - height / 2,
		bx = self.layout_x + self.layout_width,
		by = self.layout_y + height / 2,
	}
end

-- 供速度滑块等元素对齐胶囊字号
function MediaInfo:get_font_size()
	return round(MEDIA_INFO_FONT_SIZE * get_controls_scale())
end

-- 绘制、点击和速度滑块共用时间轴坐标，黑边不改变底栏间距。
function MediaInfo:get_center_y()
	local timeline = Elements.timeline
	if not (timeline and timeline.enabled and timeline.size > 0) then return nil end
	local scale = get_controls_scale()
	-- 时间轴厚度本身不做 compact，必须与 Timeline 的实际绘制公式一致。
	local bar_height = math.max(3, round(4 * state.scale))
	local hit_bay = timeline.by - timeline.size - timeline.top_border
	local bay = hit_bay + (timeline.size - bar_height) / 2
	return bay - round(MEDIA_INFO_TIMELINE_OFFSET * scale)
end

function MediaInfo:render()
	if not state.is_video or state.is_idle then
		self.layout_width = 0
		return
	end
	local visibility = self:get_visibility()
	if visibility <= 0 then
		self.layout_width = 0
		return
	end
	if self.media_info_dirty or not self.media_info then
		self.media_info = MediaFormatInfo.collect()
		self.media_info_dirty = false
	end
	local mi_y = self:get_center_y()
	if not self.media_info.video_present or not mi_y then
		self.layout_width = 0
		return
	end

	-- 仍按时间更新平滑值。可见文字或样式变化时才重新排版，渐隐和移动仍逐帧更新。
	local bitrate, is_avg = read_bitrate(self.bitrate_mode, self.bitrate_filter, self.rates)
	local network = self.rates.network
	local scale = get_controls_scale()
	local timeline = Elements.timeline
	local cache = self.render_cache
	if not cache or cache.info ~= self.media_info or cache.passthrough ~= self.rates.passthrough
		or cache.scale ~= scale or cache.dpi ~= state.scale or cache.colors ~= config.color then
		cache = {
			info = self.media_info, passthrough = self.rates.passthrough, colors = config.color,
			scale = scale, dpi = state.scale,
			groups = prepare_groups(media_segments(self.media_info, self.rates.passthrough), scale),
		}
		self.render_cache = cache
	end
	-- 码率和网络速度总在最后一组。数字变化只重排这一组，沿用前面胶囊的绘制结果。
	if not cache.prefix or cache.x ~= timeline.ax or cache.right ~= timeline.bx or cache.y ~= mi_y
		or cache.visibility ~= visibility then
		cache.x, cache.right, cache.y, cache.visibility = timeline.ax, timeline.bx, mi_y, visibility
		cache.prefix = assdraw.ass_new()
		local edge, _, complete = render_groups(cache.prefix, cache.x, mi_y, cache.groups, visibility, cache.right, scale)
		cache.edge, cache.complete, cache.ass = edge, complete, nil
	end
	if cache.bitrate ~= bitrate or cache.is_avg ~= is_avg or cache.network ~= network then
		cache.bitrate, cache.is_avg, cache.network = bitrate, is_avg, network
		cache.rates = prepare_groups(rate_segments(bitrate, is_avg, network), scale, cache.rates)
		cache.ass = nil
	end
	if not cache.ass then
		cache.ass, cache.width, cache.bitrate_hit = cache.prefix, cache.edge - cache.x, nil
		-- 窄窗口一旦省略了媒体信息，其后的组也必须隐藏，不能留下上次的点击区。
		if cache.complete and #cache.rates > 0 then
			local tail = assdraw.ass_new()
			local edge, hits = render_groups(tail, cache.x, mi_y, cache.rates, visibility, cache.right, scale, cache.edge)
			if tail.text ~= '' then
				tail.text = cache.prefix.text .. '\n' .. tail.text
				cache.ass, cache.width, cache.bitrate_hit = tail, edge - cache.x, hits.bitrate
			end
		end
	end
	self.layout_x, self.layout_y, self.layout_width = cache.x, cache.y, cache.width
	-- 鼠标命中区由 uosc 每帧重建，即使复用 ASS 也得注册。
	if cache.bitrate_hit then cursor:zone('primary_click', cache.bitrate_hit, self.toggle_bitrate) end
	return cache.ass
end

return MediaInfo
