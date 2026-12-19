-- 播放列表侧边缩略图预览。
-- 默认关闭，由 uosc 脚本消息开关；缩略图使用随包 FFmpeg/FFprobe，
-- 覆盖层编号避开 thumbfast(42)、启动页(49-52) 和其他现有脚本。
local mp = require 'mp'
local utils = require 'mp.utils'
local msg = require 'mp.msg'

local o = {enabled = false, side = 'right'}
require('mp.options').read_options(o, 'playlist_preview')
local Preview = {
	enabled = o.enabled,
	side = o.side == 'left' and 'left' or 'right',
	active = false,
	menu = nil,
	source = nil,
	pending_source = nil,
	panel_rect = nil,
	slide_offset = 0,
	desired_images = {},
	shown_images = {},
	overlay_base = 24,
	overlay_slots = 12,
}

local initialized = false
local shutting_down = false
local hover_timer = nil
local close_timer = nil
local slide_timer = nil
local slide_started = 0
local slide_from = 0
local suppress_reopen = false
local published = {}

local runtime_loaded = false
local ffmpeg = nil
local ffprobe = nil
local safe_file = nil
local cache_root = nil
local overlay_move_supported = nil
local sequence = 0

local metadata = {}
local probe_queue = {}
local probe_running = 0
local thumbnails = {}
local thumb_queue = {}
local thumb_running = 0
local progress = {}
local progress_loaded_at = -100

local function round(value)
	return math.floor(value + 0.5)
end

local function even(value)
	return math.max(2, round(value / 2) * 2)
end

local function clamp(low, value, high)
	if value < low then return low end
	if value > high then return high end
	return value
end

local function clock_text(seconds)
	if type(seconds) ~= 'number' or seconds < 0 then return '--:--' end
	local total = math.floor(seconds + 0.5)
	local hours = math.floor(total / 3600)
	local minutes = math.floor(total % 3600 / 60)
	local secs = total % 60
	if hours > 0 then return string.format('%d:%02d:%02d', hours, minutes, secs) end
	return string.format('%d:%02d', minutes, secs)
end

local function strip_file_scheme(path)
	if type(path) ~= 'string' then return '' end
	if path:sub(1, 7):lower() == 'file://' then
		local value = path:sub(8)
		if value:match('^/[%a]:[/\\]') then value = value:sub(2) end
		return value
	end
	return path
end

local function normalize_key(path)
	local value = strip_file_scheme(path)
	if value:find('://', 1, true) then return value end
	if package.config:sub(1, 1) == '\\' then
		value = value:gsub('/', '\\'):lower()
	end
	return value
end

local function media_kind(path)
	local value = strip_file_scheme(path)
	local scheme = value:match('^(%a[%w+.-]*)://')
	if scheme then
		scheme = scheme:lower()
		if scheme == 'file' then return 'file' end
		if scheme == 'bd' or scheme == 'br' or scheme == 'bluray'
			or scheme == 'dvd' or scheme == 'dvdnav' then return 'disc' end
		return 'stream'
	end
	if value:match('^%a[%w+.-]*:') and not value:match('^%a:[/\\]') then return 'stream' end
	return 'file'
end

local function hash_string(value)
	local first, second = 5381, 7
	for index = 1, #value do
		local byte = value:byte(index)
		first = (first * 33 + byte) % 4294967296
		second = (second * 131 + byte) % 2147483647
	end
	return string.format('%08x%08x', first, second)
end

local function script_module_path(name)
	local config_dir = mp.get_property('config-dir', '')
	if type(config_dir) == 'string' and config_dir ~= '' then
		local path = utils.join_path(config_dir, utils.join_path('script-modules', name))
		local info = utils.file_info(path)
		if info and info.is_file then return path end
	end
	local found = mp.find_config_file and mp.find_config_file('script-modules/' .. name)
	if found and found ~= '' then return found end
	return utils.join_path(mp.get_script_directory(), '../../script-modules/' .. name)
end

local function resolve_config_path(value)
	if type(value) ~= 'string' or value == '' then return nil end
	local relative = value:match('^~~/(.+)$')
	if not relative then return mp.command_native({'expand-path', value}) end
	local config_dir = mp.get_property('config-dir', '')
	if type(config_dir) == 'string' and config_dir ~= '' then
		return utils.join_path(config_dir, relative)
	end
	return mp.command_native({'expand-path', value})
end

local function load_runtime()
	if runtime_loaded then return ffmpeg, ffprobe, safe_file end
	runtime_loaded = true

	local runtime_ok, runtime = pcall(dofile, script_module_path('ffmpeg-runtime.lua'))
	if runtime_ok and type(runtime) == 'table' and runtime.tool then
		ffmpeg = runtime.tool('ffmpeg')
		ffprobe = runtime.tool('ffprobe')
	else
		msg.warn('播放列表预览：无法加载 FFmpeg 运行库模块')
	end

	local safe_ok, loaded_safe = pcall(dofile, script_module_path('safe-file.lua'))
	if safe_ok and type(loaded_safe) == 'table' then safe_file = loaded_safe end
	return ffmpeg, ffprobe, safe_file
end

local function save_settings()
	load_runtime()
	if not safe_file then return end
	local ok, err = safe_file.update_options(resolve_config_path('~~/script-opts/playlist_preview.conf'),
		{enabled = Preview.enabled, side = Preview.side})
	if not ok then msg.error('播放列表预览设置保存失败：' .. tostring(err)) end
end

-- 退出时只清理本模块命名的旧缩略图，保留最近生成的 256 张。
local function trim_cache()
	if not cache_root then return end
	local files = {}
	for _, name in ipairs(utils.readdir(cache_root, 'files') or {}) do
		if #name == 24 and name:match('^pl_%x+%.bgra$') then
			local path = utils.join_path(cache_root, name)
			local info = utils.file_info(path)
			if info then files[#files + 1] = {path = path, mtime = info.mtime} end
		end
	end
	if #files <= 256 then return end
	table.sort(files, function(a,b) return a.mtime > b.mtime end)
	for i = 257, #files do
		local ok, err = os.remove(files[i].path)
		if not ok and utils.file_info(files[i].path) then msg.warn(tostring(err)) end
	end
end

local function ensure_cache_root()
	load_runtime()
	if cache_root then return cache_root end
	cache_root = resolve_config_path('~~/cache/playlist-preview')
	if type(cache_root) == 'string' and not cache_root:match('^%a:[/\\]')
		and not cache_root:match('^[/\\][/\\]') then
		local cwd = mp.get_property('working-directory')
		if type(cwd) == 'string' and cwd ~= '' then cache_root = utils.join_path(cwd, cache_root) end
	end
	if safe_file and safe_file.ensure_directory then
		local ok, err = safe_file.ensure_directory(cache_root)
		if not ok then
			msg.warn('播放列表预览：无法创建缓存目录：' .. tostring(err or cache_root))
			cache_root = nil
			return nil
		end
	else
		msg.warn('播放列表预览：缺少可靠目录创建模块')
		cache_root = nil
		return nil
	end
	return cache_root
end

local function image_file(path)
	if type(path) ~= 'string' or path == '' then return nil end
	local info = utils.file_info(path)
	if info and info.is_file and info.size > 0 then return path, info end
	return nil
end

local function build_candidates(path, meta)
	local candidates, seen = {}, {}
	local function add(src, ss, hdr, label)
		local resolved, info = image_file(src)
		if not resolved then return end
		local id = resolved .. '|' .. tostring(info.size) .. '|' .. tostring(info.mtime)
			.. '|' .. tostring(ss or '') .. '|' .. tostring(hdr or '')
		if seen[id] then return end
		seen[id] = true
		candidates[#candidates + 1] = {
			src = resolved,
			ss = ss,
			hdr = hdr,
			id = id,
			label = label,
		}
	end

	local value = strip_file_scheme(path)
	local base = value:gsub('%.[^./\\]+$', '')
	local directory = value:match('^(.*)[/\\]') or '.'
	for _, suffix in ipairs({'-thumb.jpg', '-thumb.png', '-landscape.jpg', '-fanart.jpg'}) do
		add(base .. suffix, nil, nil, 'sidecar')
	end

	if meta then
		if meta.video and not meta.dv5 then
			if meta.still then
				add(value, nil, nil, 'still')
			else
				local sample = 3
				if meta.duration then
					sample = meta.duration <= 2 and 0
						or math.max(2, math.min(900, meta.duration * 0.15))
				end
				if sample > 0 then
					if meta.hdr then add(value, sample, true, 'frame-hdr') end
					add(value, sample, false, 'frame')
					add(value, 0, false, 'frame-zero')
				else
					add(value, 0, false, 'frame-zero')
				end
			end
		end
		if not meta.video or meta.dv5 then
			for _, name in ipairs({'cover.jpg', 'folder.jpg', 'landscape.jpg', 'fanart.jpg', 'backdrop.jpg', 'poster.jpg'}) do
				add(utils.join_path(directory, name), nil, nil, 'cover')
			end
		end
	end

	return candidates
end

local function mark_thumbnail_done(state, file)
	state.status = 'done'
	state.file = file
	if Preview.active and type(request_render) == 'function' then request_render() end
end

local pump_thumbnail_jobs

local function queue_candidate(state, index)
	if not state.candidates then return end
	local candidate = state.candidates[index]
	if not candidate then
		state.status = 'failed'
		return
	end
	local root = ensure_cache_root()
	if not root then
		state.status = 'failed'
		return
	end

	local source_info = utils.file_info(state.path)
	local stamp = source_info and (tostring(source_info.size) .. '/' .. tostring(source_info.mtime)) or 'missing'
	local cache_key = 'pl_' .. hash_string(state.path .. '|' .. stamp .. '|' .. candidate.id
		.. '|' .. state.width .. 'x' .. state.height)
	local out = utils.join_path(root, cache_key .. '.bgra')
	local have = utils.file_info(out)
	local expected = state.width * state.height * 4
	if have and have.size == expected then return mark_thumbnail_done(state, out) end

	state.status = 'queued'
	state.index = index
	state.output = out
	state.candidate = candidate
	thumb_queue[#thumb_queue + 1] = state
	pump_thumbnail_jobs()
end

local function prepare_thumbnail(state)
	if state.status ~= 'waiting_meta' then return end
	local meta = metadata[state.path]
	if not meta then return end
	if meta.status == 'failed' then
		state.status = 'failed'
		return
	end
	if meta.status ~= 'ready' then return end

	local candidates = build_candidates(state.path, meta)
	if #candidates == 0 then
		state.status = 'failed'
		return
	end
	state.candidates = candidates
	queue_candidate(state, 1)
end

local pump_metadata_jobs

local function finish_metadata(path, ok, result)
	local state = metadata[path]
	if not state then return end
	state.status = 'failed'
	if ok and result then
		local parsed_ok, data = pcall(utils.parse_json, result.stdout or '')
		if parsed_ok and type(data) == 'table' and data.format then
			state.status = 'ready'
			state.duration = tonumber(data.format.duration)
			local stream = data.streams and data.streams[1]
			if stream then
				state.video = stream.codec_type == 'video'
				local disposition = stream.disposition or {}
				local attached = disposition.attached_pic
				if type(attached) == 'table' then attached = attached[1] end
				state.still = tonumber(attached) == 1
				local transfer = stream.color_transfer
				state.hdr = (transfer == 'smpte2084' or transfer == 'arib-std-b67') and transfer or nil
				for _, side_data in ipairs(stream.side_data_list or {}) do
					if side_data.dv_profile and side_data.dv_bl_signal_compatibility_id == 0 then
						state.dv5 = true
					end
				end
			end
		end
	end

	for _, thumbnail in pairs(thumbnails) do
		if thumbnail.path == path and thumbnail.status == 'waiting_meta' then prepare_thumbnail(thumbnail) end
	end
	if Preview.active and type(request_render) == 'function' then request_render() end
end

local function start_probe(path)
	probe_running = probe_running + 1
	local finished = false
	local command_id, timeout
	local function done(ok, result)
		if finished then return end
		finished = true
		if timeout then timeout:kill() end
		probe_running = math.max(0, probe_running - 1)
		finish_metadata(path, ok, result)
		pump_metadata_jobs()
	end

	local args = {
		ffprobe, '-v', 'error', '-select_streams', 'v:0', '-show_entries',
		'format=duration:stream=codec_type,color_transfer:stream_disposition=attached_pic:'
			.. 'stream_side_data=dv_profile,dv_bl_signal_compatibility_id',
		'-of', 'json', '-i', path,
	}
	command_id = mp.command_native_async({
		name = 'subprocess', playback_only = false, capture_stdout = true,
		capture_stderr = true, args = args,
	}, function(ok, result) done(ok, result) end)
	timeout = mp.add_timeout(8, function()
		if not finished and mp.abort_async_command and command_id then
			mp.abort_async_command(command_id)
		end
		done(false, nil)
	end)
end

pump_metadata_jobs = function()
	while probe_running < 2 and #probe_queue > 0 do
		local path = table.remove(probe_queue, 1)
		local state = metadata[path]
		if state and state.status == 'queued' then
			state.status = 'running'
			start_probe(path)
		end
	end
end

local function ensure_metadata(path)
	local state = metadata[path]
	if state then
		pump_metadata_jobs()
		return state
	end
	if not ffprobe then return nil end
	state = {path = path, status = 'queued'}
	metadata[path] = state
	probe_queue[#probe_queue + 1] = path
	pump_metadata_jobs()
	return state
end

local function build_filter(width, height, radius, hdr)
	local scale_filter = string.format(
		'scale=%d:%d:force_original_aspect_ratio=increase:flags=bicubic,crop=%d:%d,',
		width, height, width, height
	)
	local tone_filter = ''
	if hdr then
		tone_filter = 'zscale=tin=' .. tostring(hdr)
			.. ':min=bt2020nc:pin=bt2020:rin=tv:t=linear:npl=100,format=gbrpf32le,'
			.. 'zscale=p=bt709,tonemap=tonemap=hable:desat=0,zscale=t=bt709:m=bt709:r=tv,'
	end
	local corner = string.format(
		"'255*clip(%d.5-hypot(max(max(%d-X,X-%d+%d),0),max(max(%d-Y,Y-%d+%d),0)),0,1)'",
		radius, radius, width, radius + 1, radius, height, radius + 1
	)
	return tone_filter .. scale_filter
		.. 'format=gbrap,geq=r=\'r(X,Y)\':g=\'g(X,Y)\':b=\'b(X,Y)\':a='
		.. corner .. ',premultiply=inplace=1,format=bgra'
end

local function finish_thumbnail(state, succeeded)
	thumb_running = math.max(0, thumb_running - 1)
	if succeeded then
		state.status = 'done'
		state.file = state.output
		if Preview.active and type(request_render) == 'function' then request_render() end
	else
		local next_index = (state.index or 0) + 1
		if state.candidates and state.candidates[next_index] then
			queue_candidate(state, next_index)
		else
			state.status = 'failed'
		end
	end
	pump_thumbnail_jobs()
end

local function start_grab(state)
	thumb_running = thumb_running + 1
	local candidate = state.candidate
	local width, height = state.width, state.height
	local radius = state.radius
	local expected = width * height * 4
	local temporary = state.output .. '.' .. tostring(mp.get_property_number('pid') or 0)
		.. '.' .. tostring(sequence) .. '.tmp'
	sequence = sequence + 1

	local args = {
		ffmpeg, '-v', 'error', '-nostdin', '-threads', '2', '-filter_threads', '1',
	}
	if candidate.ss then
		for _, value in ipairs({
			'-skip_frame', 'nokey', '-noaccurate_seek', '-ss', string.format('%.3f', candidate.ss),
		}) do args[#args + 1] = value end
	end
	for _, value in ipairs({
		'-i', candidate.src, '-map', '0:v:0', '-frames:v', '1', '-an', '-sn', '-dn',
		'-vf', build_filter(width, height, radius, candidate.hdr),
		'-f', 'rawvideo', '-y', temporary,
	}) do args[#args + 1] = value end

	local finished = false
	local command_id, timeout
	local function done(ok, result)
		if finished then return end
		finished = true
		if timeout then timeout:kill() end
		local succeeded = false
		local info = utils.file_info(temporary)
		if ok and result and result.status == 0 and info and info.size == expected then
			os.remove(state.output)
			succeeded = os.rename(temporary, state.output) and true or false
			if not succeeded then
				local have = utils.file_info(state.output)
				succeeded = have and have.size == expected or false
			end
		end
		os.remove(temporary)
		finish_thumbnail(state, succeeded)
	end

	command_id = mp.command_native_async({
		name = 'subprocess', playback_only = false, capture_stdout = true,
		capture_stderr = true, args = args,
	}, function(ok, result) done(ok, result) end)
	timeout = mp.add_timeout(30, function()
		if not finished and mp.abort_async_command and command_id then
			mp.abort_async_command(command_id)
		end
		done(false, nil)
	end)
end

pump_thumbnail_jobs = function()
	while thumb_running < 2 and #thumb_queue > 0 do
		local state = table.remove(thumb_queue, 1)
		if state.status == 'queued' then
			state.status = 'running'
			start_grab(state)
		end
	end
end

local function request_thumbnail(path, width, height)
	load_runtime()
	if not ffmpeg or not ffprobe or media_kind(path) ~= 'file' then return nil end
	local key = path .. '#' .. width .. 'x' .. height
	local state = thumbnails[key]
	if not state then
		local meta = metadata[path]
		state = {
			path = path,
			width = width,
			height = height,
			radius = math.max(4, round(math.min(width, height) * 0.09)),
			status = 'waiting_meta',
		}
		thumbnails[key] = state
		if not meta then ensure_metadata(path) end
		prepare_thumbnail(state)
	end
	if state.status == 'done' then return state.file end
	return nil
end

local function load_progress(force)
	local current_time = mp.get_time()
	if not force and current_time - progress_loaded_at < 1 then return end
	progress_loaded_at = current_time
	progress = {}
	local option = mp.get_property('options/watch-later-dir')
		or mp.get_property('watch-later-dir') or '~~/cache/watch_later'
	if type(option) ~= 'string' or option == '' then option = '~~/cache/watch_later' end
	local directory = resolve_config_path(option)
	if type(directory) ~= 'string' or directory == '' then return end
	local names = utils.readdir(directory, 'files')
	if type(names) ~= 'table' then return end
	for _, name in ipairs(names) do
		local file = utils.join_path(directory, name)
		local info = utils.file_info(file)
		if info and info.is_file and info.size <= 1048576 then
			local handle = io.open(file, 'rb')
			if handle then
				local data = handle:read(65536) or ''
				handle:close()
				local source = data:match('^#%s*([^\r\n]+)')
				local start = tonumber(data:match('[\r\n]start=([^\r\n]+)'))
				if source and start and start > 0 then
					progress[normalize_key(source)] = {pos = start, file = file}
				end
			end
		end
	end
end

local function publish_value(key, value, native)
	if published[key] == value then return end
	published[key] = value
	local prop = 'user-data/uosc/playlist-preview/' .. key
	if native then
		mp.set_property_native(prop, value)
	else
		mp.set_property(prop, value)
	end
end

function Preview:publish()
	local count = mp.get_property_number('playlist-count', 0) or 0
	local shown = 0
	for _ in pairs(self.shown_images) do shown = shown + 1 end
	local durations, watched = 0, 0
	local playlist = mp.get_property_native('playlist') or {}
	for index = 1, count do
		local entry = playlist[index]
		if entry then
			local path = strip_file_scheme(entry.filename or '')
			local meta = metadata[path]
			if meta and meta.status == 'ready' and meta.duration and meta.duration > 0 then
				durations = durations + 1
			end
			local record = progress[normalize_key(path)]
			if not entry.current and record and record.pos and record.pos > 0 then
				watched = watched + 1
			end
		end
	end
	local rows = 0
	if self.active and self.menu then
		local height = self.menu.current and self.menu.current.height or 0
		local step = self.menu.scroll_step and self.menu.scroll_step > 0 and self.menu.scroll_step or 1
		rows = math.max(1, math.floor((height + (self.menu.item_spacing or 1)) / step))
	end
	local summary = utils.format_json({
		enabled = self.enabled,
		open = self.active,
		side = self.side,
		count = count,
		thumbs = shown,
		durations = durations,
		watched = watched,
		rows = rows,
	})
	publish_value('enabled', self.enabled and 'yes' or 'no')
	publish_value('open', self.active and 'yes' or 'no')
	publish_value('side', self.side)
	publish_value('count', count)
	publish_value('thumbs', shown)
	publish_value('durations', durations)
	publish_value('watched', watched)
	publish_value('rows', rows)
	publish_value('summary', summary)
	publish_value('panel', self.panel_rect or {}, true)
end

function Preview:metrics()
	if not display or not display.width or display.width <= 0 or not display.height or display.height <= 0 then
		return nil
	end
	local width, height = display.width, display.height
	local ui_scale = state and tonumber(state.scale) or 1
	if ui_scale <= 0 then ui_scale = 1 end

	local thumb_width = even(clamp(72 * ui_scale, width * 0.085, 126 * ui_scale))
	local thumb_height = even(math.max(32, thumb_width * 9 / 16))
	local row_height = math.max(thumb_height + round(10 * ui_scale), round(58 * ui_scale))
	local panel_width = round(clamp(300 * ui_scale, width * 0.31, 460 * ui_scale))
	panel_width = math.min(panel_width, width - 24)
	local margin = round(clamp(8, width * 0.012, 18))
	local safe_top = round(clamp(44, height * 0.078, 96))
	local safe_bottom = round(clamp(58, height * 0.12, 132))
	if safe_top + safe_bottom + row_height + 36 > height then
		safe_top = math.max(8, round(safe_top * 0.5))
		safe_bottom = math.max(8, round(safe_bottom * 0.55))
	end
	local font_size = round(clamp(13, height / 42, 20) * math.min(ui_scale, 1.5))
	local meta_size = math.max(11, round(font_size * 0.76))
	return {
		width = panel_width,
		row_height = row_height,
		thumb_width = thumb_width,
		thumb_height = thumb_height,
		font_size = font_size,
		meta_size = meta_size,
		padding = math.max(8, round(10 * ui_scale)),
		margin = margin,
		safe_top = safe_top,
		safe_bottom = safe_bottom,
	}
end

function Preview:is_active(menu)
	return self.active and menu ~= nil and self.menu == menu and menu.type == 'playlist'
end

function Preview:offset(menu)
	if not self:is_active(menu) then return 0 end
	return self.slide_offset
end

function Preview:stop_slide()
	if slide_timer then
		slide_timer:kill()
		slide_timer = nil
	end
	self.slide_offset = 0
end

function Preview:start_slide()
	self:stop_slide()
	local sign = self.side == 'left' and -1 or 1
	local amplitude = math.min(84, math.max(32, (display and display.width or 640) * 0.07))
	slide_from = sign * amplitude
	self.slide_offset = slide_from
	slide_started = mp.get_time()
	slide_timer = mp.add_periodic_timer(1 / 60, function()
		if shutting_down or not self.active then
			self:stop_slide()
			return
		end
		local progress_value = clamp(0, (mp.get_time() - slide_started) / 0.18, 1)
		local eased = 1 - (1 - progress_value) ^ 3
		self.slide_offset = slide_from * (1 - eased)
		if progress_value >= 1 then self:stop_slide() end
		if type(request_render) == 'function' then request_render() end
	end)
	slide_timer:resume()
end

function Preview:attach(menu)
	if not menu or menu.type ~= 'playlist' then return end
	local pending = self.pending_source
	self.pending_source = nil
	if not self.enabled and not pending then return end
	if pending == 'hover' and not self.enabled then return end

	self.menu = menu
	self.active = true
	self.source = pending or 'manual'
	suppress_reopen = false
	load_progress(true)
	if menu.root then
		menu.root.footnote = nil
		menu:update_content_dimensions()
	end
	self:start_slide()
	self:publish()
	if type(request_render) == 'function' then request_render() end
end

function Preview:detach(menu)
	if self.menu ~= menu then return end
	self:stop_slide()
	if close_timer then close_timer:kill(); close_timer = nil end
	self:sync_images(nil, false)
	self.menu = nil
	self.active = false
	self.source = nil
	self.panel_rect = nil
	self.desired_images = {}
	self:publish()
	if not shutting_down and type(request_render) == 'function' then request_render() end
end

function Preview:layout(menu, current)
	if not self:is_active(menu) or not current then return end
	local metrics = self:metrics()
	if not metrics then return end
	local outer_width = menu:outer_width(current)
	local title_height = menu:title_height(current)
	local background_height = title_height + current.height + menu.padding * 2
	local available_width = math.max(1, display.width - metrics.margin * 2)
	outer_width = math.min(outer_width, available_width)

	local x = self.side == 'left' and metrics.margin
		or display.width - metrics.margin - outer_width
	x = clamp(metrics.margin, x, math.max(metrics.margin, display.width - metrics.margin - outer_width))

	local minimum_y = metrics.safe_top
	local maximum_y = display.height - metrics.safe_bottom - background_height
	local y
	if maximum_y < minimum_y then
		y = math.max(0, math.min(minimum_y, display.height - background_height))
	else
		y = clamp(minimum_y, (display.height - background_height) / 2, maximum_y)
	end
	y = round(y)
	current.x = round(x)
	current.top = round(y + menu.padding + title_height)
	current.dir = self.side == 'left' and 1 or -1

	local rect = {
		x = current.x,
		y = y,
		width = round(outer_width),
		height = round(background_height),
	}
	if not self.panel_rect or self.panel_rect.x ~= rect.x or self.panel_rect.y ~= rect.y
		or self.panel_rect.width ~= rect.width or self.panel_rect.height ~= rect.height then
		self.panel_rect = rect
		self:publish()
	end
end

function Preview:begin_frame(menu)
	self.desired_images = {}
	self.frame_playlist = nil
	if self:is_active(menu) then
		self.frame_playlist = mp.get_property_native('playlist') or {}
	end
end

function Preview:draw_thumbnail(menu, ass, index, item, x, item_y, item_height, opacity, fg, bg, clip)
	if not self:is_active(menu) or type(item.value) ~= 'number' then return nil end
	local playlist = self.frame_playlist or {}
	local entry = playlist[item.value]
	if not entry then return nil end
	local metrics = self:metrics()
	if not metrics then return nil end

	local width, height = metrics.thumb_width, metrics.thumb_height
	local y = round(item_y + (item_height - height) / 2)
	local rect = {ax = x, ay = y, bx = x + width, by = y + height}
	ass:rect(rect.ax, rect.ay, rect.bx, rect.by, {
		color = fg,
		opacity = 0.08 * opacity,
		radius = math.max(4, round(10 * (state.scale or 1))),
		border = math.max(1, round(1 * (state.scale or 1))),
		border_color = fg,
		clip = clip,
	})
	local path = strip_file_scheme(entry.filename or '')
	local kind = media_kind(path)
	local icon = kind == 'disc' and 'album' or kind == 'stream' and 'cloud' or 'movie'
	local meta = metadata[path]
	if meta and meta.video == false then icon = 'music_note' end
	ass:icon(rect.ax + width / 2, rect.ay + height / 2, math.min(width, height) * 0.38, icon, {
		color = fg,
		opacity = 0.42 * opacity,
		clip = clip,
	})

	local file = request_thumbnail(path, width, height)
	if file then
		local slot = index - math.max(1, math.floor((menu.current and menu.current.scroll_y or 0)
			/ math.max(1, menu.scroll_step)) + 1)
		local overlay_id = self.overlay_base + clamp(0, slot, self.overlay_slots - 1)
		self.desired_images[#self.desired_images + 1] = {
			id = overlay_id,
			file = file,
			x = round(rect.ax + self.slide_offset),
			y = rect.ay,
			w = width,
			h = height,
		}
	end
	return rect
end

function Preview:item_status(index)
	local playlist = self.frame_playlist or mp.get_property_native('playlist') or {}
	local entry = playlist[index]
	if not entry then return {} end
	local path = strip_file_scheme(entry.filename or '')
	local meta = metadata[path]
	local duration = meta and meta.duration or nil
	local position = mp.get_property_number('playlist-pos')
	local is_current = entry.current or (position ~= nil and position == index - 1)
	if is_current then
		local live_duration = mp.get_property_number('duration') or duration
		local time_pos = mp.get_property_number('time-pos') or 0
		if live_duration and live_duration > 0 then
			return {
				text = clock_text(time_pos) .. ' / ' .. clock_text(live_duration),
				ratio = clamp(0, time_pos / live_duration, 1),
			}
		end
		return {text = '正在播放'}
	end

	local record = progress[normalize_key(path)]
	local ratio = nil
	local suffix = nil
	if record and record.pos and record.pos > 0 then
		if duration and duration > 0 then
			ratio = clamp(0, record.pos / duration, 1)
			suffix = round(ratio * 100) .. '%'
		else
			suffix = '已看 ' .. clock_text(record.pos)
		end
	end
	local text
	if duration and duration > 0 then
		text = clock_text(duration)
		if suffix then text = text .. '  ·  ' .. suffix end
	elseif suffix then
		text = suffix
	end
	return {text = text, ratio = ratio}
end

function Preview:draw_meta(menu, ass, index, item, x, right, item_y, item_by, item_height, opacity, fg, bgt, clip)
	if not self:is_active(menu) or not item then return end
	local status = self:item_status(item.value)
	if type(status.text) == 'string' and status.text ~= '' and right > x + 8 then
		local metrics = self:metrics()
		local font_size = metrics and metrics.meta_size or 12
		ass:txt(x, item_y + item_height * 0.69, 4, ass_escape(status.text), {
			font = options.menu_font ~= '' and options.menu_font or config.font,
			size = font_size,
			color = bgt,
			opacity = 0.66 * opacity,
			clip = clip,
		})
	end
	if status.ratio and right > x + 20 then
		local height = math.max(2, round(2 * (state.scale or 1)))
		local y = item_by - height - round(6 * (state.scale or 1))
		local width = right - x
		ass:rect(x, y, right, y + height, {
			color = bgt,
			opacity = 0.16 * opacity,
			radius = height / 2,
			clip = clip,
		})
		local filled = math.max(height, width * status.ratio)
		ass:rect(x, y, math.min(right, x + filled), y + height, {
			color = fg,
			opacity = 0.88 * opacity,
			radius = height / 2,
			clip = clip,
		})
	end
end

local function detect_overlay_commands()
	if overlay_move_supported ~= nil then return end
	overlay_move_supported = false
	local commands = mp.get_property_native('command-list') or {}
	for _, command in ipairs(commands) do
		if command.name == 'overlay-move' then
			overlay_move_supported = true
			break
		end
	end
end

function Preview:sync_images(images, visible)
	detect_overlay_commands()
	if not visible or not images then images = {} end
	local wanted = {}
	for _, image in ipairs(images) do wanted[image.id] = image end

	local function add_overlay(image)
		local args = {'overlay-add', image.id, image.x, image.y, image.file, 0, 'bgra',
			image.w, image.h, image.w * 4}
		local ok = pcall(mp.command_native, args)
		if ok then
			self.shown_images[image.id] = image
			return true
		end
		return false
	end

	for id, image in pairs(wanted) do
		local old = self.shown_images[id]
		if not old or old.file ~= image.file or old.w ~= image.w or old.h ~= image.h then
			self.shown_images[id] = nil
			add_overlay(image)
		elseif old.x ~= image.x or old.y ~= image.y then
			local moved = false
			if overlay_move_supported then
				moved = pcall(mp.command_native, {'overlay-move', id, image.x, image.y})
			end
			if moved then
				self.shown_images[id] = image
			else
				self.shown_images[id] = nil
				add_overlay(image)
			end
		end
	end

	for id in pairs(self.shown_images) do
		if not wanted[id] then
			pcall(mp.command_native, {'overlay-remove', id})
			self.shown_images[id] = nil
		end
	end
end

function Preview:end_frame(menu, opacity)
	if not self:is_active(menu) then return end
	local visible = not menu.is_closing and opacity >= 0.98 and math.abs(self.slide_offset) < 0.5
	self:sync_images(self.desired_images, visible)
	self:publish()
end

local function cancel_hover_timer()
	if hover_timer then
		hover_timer:kill()
		hover_timer = nil
	end
end

local function cancel_close_timer()
	if close_timer then
		close_timer:kill()
		close_timer = nil
	end
end

local function pointer_position()
	if not cursor or cursor.hidden then return nil end
	local x, y = cursor.x, cursor.y
	if type(x) ~= 'number' or type(y) ~= 'number' or x == math.huge or y == math.huge then return nil end
	return x, y
end

local function edge_target()
	local x, y = pointer_position()
	if not x or not y then return false end
	local width, height = display.width, display.height
	local metrics = Preview:metrics()
	if not metrics then return false end
	local zone = math.max(8, round(10 * (state.scale or 1)))
	local on_side = Preview.side == 'left' and x <= zone or Preview.side == 'right' and x >= width - zone
	local clear_of_bars = y >= metrics.safe_top + 12 and y <= height - metrics.safe_bottom - 12
	return on_side and clear_of_bars
end

local function inside_panel()
	local rect = Preview.panel_rect
	if not rect then return false end
	local x, y = pointer_position()
	if not x or not y then return false end
	local padding = math.max(18, round(24 * (state.scale or 1)))
	return x >= rect.x - padding and x <= rect.x + rect.width + padding
		and y >= rect.y - padding and y <= rect.y + rect.height + padding
end

function Preview:open(source)
	source = source or 'manual'
	if self.active then return end
	local open_playlist = Menu and Menu.is_open and Menu:is_open('playlist')
	if open_playlist then
		self.pending_source = source
		self:attach(open_playlist)
		return
	end
	if Menu and Menu.is_open and Menu:is_open() and source == 'hover' then return end
	self.pending_source = source
	mp.commandv('script-binding', 'uosc/playlist')
end

function Preview:close()
	cancel_hover_timer()
	cancel_close_timer()
	if self.active and self.menu and not self.menu.is_closing then
		suppress_reopen = true
		self.menu:close()
	end
end

function Preview:set_enabled(value, requested_side)
	if requested_side == 'left' or requested_side == 'right' then self.side = requested_side end
	if value == true then
		self.enabled = true
		suppress_reopen = false
		if Menu and Menu.is_open then
			local open = Menu:is_open('playlist')
			if open and not self.active then self:attach(open) end
		end
	else
		self.enabled = false
		cancel_hover_timer()
		if self.active then self:close() end
	end
	save_settings()
	self:publish()
	if type(request_render) == 'function' then request_render() end
end

function Preview:on_cursor_move()
	if not self.enabled and not self.active then
		cancel_hover_timer()
		return
	end
	if self.active then
		if self.source ~= 'hover' then return end
		if inside_panel() then
			cancel_close_timer()
		elseif not close_timer then
			close_timer = mp.add_timeout(0.28, function()
				close_timer = nil
				if self.active and self.source == 'hover' and not inside_panel() then self:close() end
			end)
		end
		return
	end

	if not self.enabled then
		cancel_hover_timer()
		return
	end
	if pointer_position() then
		if not edge_target() then suppress_reopen = false end
	else
		suppress_reopen = false
	end
	if suppress_reopen or Menu and Menu.is_open and Menu:is_open() then
		cancel_hover_timer()
		return
	end
	if mp.get_property_native('idle-active') or not mp.get_property('path')
		or (mp.get_property_number('playlist-count', 0) or 0) < 1 then
		cancel_hover_timer()
		return
	end
	if not edge_target() then
		cancel_hover_timer()
		return
	end
	if not hover_timer then
		hover_timer = mp.add_timeout(0.45, function()
			hover_timer = nil
			if not Preview.enabled or suppress_reopen or not edge_target() then return end
			if Menu and Menu.is_open and Menu:is_open() then return end
			Preview:open('hover')
		end)
	end
end

function Preview:initialize()
	if initialized then return end
	initialized = true
	if cursor and cursor.on then
		cursor:on('move', function()
			if not shutting_down then Preview:on_cursor_move() end
		end)
	end
	mp.observe_property('osd-dimensions', 'native', function()
		if Preview.active and type(request_render) == 'function' then request_render() end
	end)
	self:publish()
end

mp.register_script_message('playlist-preview-enable', function(value)
	Preview:initialize()
	Preview:set_enabled(true, value)
end)
mp.register_script_message('playlist-preview-disable', function()
	Preview:initialize()
	Preview:set_enabled(false)
end)
mp.register_script_message('playlist-preview-toggle', function(value)
	Preview:initialize()
	if Preview.enabled then Preview:set_enabled(false) else Preview:set_enabled(true, value) end
end)
mp.register_script_message('playlist-preview-open', function()
	Preview:initialize()
	Preview:open('manual')
end)
mp.register_script_message('playlist-preview-close', function()
	Preview:initialize()
	Preview:close()
end)
mp.register_script_message('playlist-preview-side', function(value)
	Preview:initialize()
	if value == 'left' or value == 'right' then
		Preview.side = value
		save_settings()
		Preview:publish()
		if Preview.active then
			Preview:start_slide()
			if type(request_render) == 'function' then request_render() end
		end
	end
end)
mp.register_script_message('playlist-preview-status', function()
	Preview:initialize()
	published = {}
	Preview:publish()
end)

mp.add_timeout(0, function() Preview:initialize() end)
mp.register_event('shutdown', function()
	shutting_down = true
	cancel_hover_timer()
	cancel_close_timer()
	if slide_timer then slide_timer:kill(); slide_timer = nil end
	Preview:sync_images(nil, false)
	trim_cache()
end)

return Preview
