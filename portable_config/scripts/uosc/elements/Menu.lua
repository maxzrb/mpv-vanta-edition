-- 基于 VisionMPV 1.38.14 的 uosc 菜单，保留 Vanta 遮挡处理和 HQ 磨砂校正。
local Element = require('elements/Element')
local limit_depth = require('lib/menu_depth')
local Frosted = require 'lib/frosted'
local PlaylistPreview = require 'lib/playlist_preview'
local VISION_PANEL_THEMES = {
	obsidian = {surface = '111723', accent = '38BDF8', text = 'F8FAFC'},
	amber    = {surface = '1A1512', accent = 'F59E0B', text = 'FAF5EE'},
	aurora   = {surface = '0D1925', accent = '2DD4BF', text = 'F0FDFA'},
	violet   = {surface = '151226', accent = 'A78BFA', text = 'F5F3FF'},
	emerald  = {surface = '0B1914', accent = '34D399', text = 'ECFDF5'},
	crimson  = {surface = '1C0E13', accent = 'F43F5E', text = 'FFF1F2'},
}
local VISION_ICON_STYLES = {color = true, mono = true, none = true}


---@alias MenuAction {name: string; icon: string; label?: string; filter_hidden?: boolean;}

-- Menu data structure accepted by `Menu:open(menu)`.
---@alias MenuData {id?: string; type?: string; title?: string; hint?: string; footnote: string; search_style?: 'on_demand' | 'palette' | 'disabled';  item_actions?: MenuAction[]; item_actions_place?: 'inside' | 'outside'; callback?: string[]; keep_open?: boolean; bold?: boolean; italic?: boolean; muted?: boolean; separator?: boolean; align?: 'left'|'center'|'right'; items?: MenuDataChild[]; selected_index?: integer; on_search?: string|string[]; on_paste?: string|string[]; on_move?: string|string[]; on_close?: string|string[]; search_debounce?: number|string; search_submenus?: boolean; search_suggestion?: string; search_submit?: boolean; bind_keys?: string[]}
---@alias MenuDataChild MenuDataItem|MenuData
---@alias MenuDataItem {title?: string; hint?: string; icon?: string; value: any; actions?: MenuAction[]; actions_place?: 'inside' | 'outside'; active?: boolean; keep_open?: boolean; selectable?: boolean; bold?: boolean; italic?: boolean; muted?: boolean; separator?: boolean; align?: 'left'|'center'|'right'}
---@alias MenuOptions {mouse_nav?: boolean;}

-- Internal data structure created from `MenuData`.
---@alias MenuStack {id?: string; type?: string; title?: string; hint?: string; footnote: string; search_style?: 'on_demand' | 'palette' | 'disabled';  item_actions?: MenuAction[]; item_actions_place?: 'inside' | 'outside'; callback?: string[]; selected_index?: number; action_index?: number; keep_open?: boolean; bold?: boolean; italic?: boolean; muted?: boolean; separator?: boolean; align?: 'left'|'center'|'right'; items: MenuStackChild[]; on_search?: string|string[]; on_paste?: string|string[]; on_move?: string|string[]; on_close?: string|string[]; search_debounce?: number|string; search_submenus?: boolean; search_suggestion?: string; search_submit?: boolean; bind_keys?: string[]; parent_menu?: MenuStack; submenu_path: integer[]; active?: boolean; width: number; height: number; top: number; scroll_y: number; scroll_height: number; title_width: number; hint_width: number; max_width: number; is_root?: boolean; fling?: Fling, search?: Search, ass_safe_title?: string}
---@alias MenuStackChild MenuStackItem|MenuStack
---@alias MenuStackItem {title?: string; hint?: string; icon?: string; value: any; actions?: MenuAction[]; actions_place?: 'inside' | 'outside'; active?: boolean; keep_open?: boolean; selectable?: boolean; bold?: boolean; italic?: boolean; muted?: boolean; separator?: boolean; align?: 'left'|'center'|'right'; title_width: number; hint_width: number; ass_safe_hint?: string}
---@alias Fling {y: number, distance: number, time: number, easing: fun(x: number), duration: number, update_cursor?: boolean}
---@alias Search {query: string; cursor: number; timeout: unknown; min_top: number; max_width: number; source: {width: number; top: number; scroll_y: number; selected_index?: integer; items?: MenuStackChild[]}}

---@alias MenuEventActivate {type: 'activate'; index: number; value: any; action?: string; modifiers?: string; alt: boolean; ctrl: boolean; shift: boolean; is_pointer: boolean; keep_open?: boolean; menu_id: string;}
---@alias MenuEventMove {type: 'move'; from_index: number; to_index: number; menu_id: string;}
---@alias MenuEventSearch {type: 'search'; query: string; menu_id: string;}
---@alias MenuEventKey {type: 'key'; id: string; key: string; modifiers?: string; alt: boolean; ctrl: boolean; shift: boolean; menu_id: string; selected_item?: {index: number; value: any; action?: string;}}
---@alias MenuEventPaste {type: 'paste'; value: string; menu_id: string; selected_item?: {index: number; value: any; action?: string;}}
---@alias MenuEventBack {type: 'back';}
---@alias MenuEventClose {type: 'close';}
---@alias MenuEvent MenuEventActivate | MenuEventMove | MenuEventSearch | MenuEventKey | MenuEventPaste | MenuEventBack | MenuEventClose
---@alias MenuCallback fun(data: MenuEvent)

---@class Menu : Element
local Menu = class(Element)

---@param data MenuData
---@param callback MenuCallback
---@param opts? MenuOptions
function Menu:open(data, callback, opts)

	local open_menu = Menu:is_open()
	opts = table_assign({}, opts or {})
	local remembered, current
	if open_menu then
		-- 视界: a menu re-opened in place (same type) keeps its position.
		if opts.anchor == nil and open_menu.type == data.type then
			opts.anchor = open_menu.anchor or false
			opts.anchor_menu_id = open_menu.anchor_menu_id
			opts.reopened = true
		end
		if open_menu.type == data.type then
			data.on_back = data.on_back or open_menu.root.on_back
			remembered, current = {}, open_menu.current.id
			for _,child in ipairs(open_menu.all) do
				remembered[child.id] = {selected_index=child.selected_index,scroll_y=child.scroll_y}
			end
		end
		open_menu.is_being_replaced = true
		open_menu:close(true)
	end
	local menu = Menu:new(data, callback, opts)
	if remembered and data.selected_index == nil then
		for id,values in pairs(remembered) do
			local child=menu.by_id[id]
			if child then child.selected_index=values.selected_index;child.scroll_y=values.scroll_y end
		end
		if menu.by_id[current] then menu:activate_menu(current) end
	end
	return menu
end

---@param menu_type? string
---@return Menu|nil
function Menu:is_open(menu_type)
	return Elements.menu and (not menu_type or Elements.menu.type == menu_type) and Elements.menu or nil
end

---@param immediate? boolean Close immediately without fadeout animation.
---@param callback? fun() Called after the animation (if any) ends and element is removed and destroyed.
---@overload fun(callback: fun())
function Menu:close(immediate, callback)
	if type(immediate) ~= 'boolean' then callback = immediate end

	local menu = self == Menu and Elements.menu or self

	if state.ime_active == false and mp.get_property_bool('input-ime') then
		mp.set_property_bool('input-ime', false)
	end

	if menu and not menu.destroyed then
		if menu.is_closing then
			menu:tween_stop()
			return
		end

		local function close()
			local on_close = menu.root.on_close -- removed in menu:destroy()
			Elements:remove('menu') -- calls menu:destroy() under the hood
			Elements:update_proximities()
			cursor:queue_autohide()

			-- Call :close() callback
			if callback then callback() end

			-- Call callbacks/events defined on menu config
			local close_event = {type = 'close'}
			if not on_close or menu:command_or_event(on_close, {}, close_event) ~= 'event' then
				menu.callback(close_event)
			end

			request_render()
		end

		menu.is_closing = true
		menu:remove_key_bindings()
		mp.flush_keybindings()

		if immediate then
			close()
		else
			menu:fadeout(close)
		end
	end
end

---@param data MenuData
---@param callback MenuCallback
---@param opts? MenuOptions
---@return Menu
function Menu:new(data, callback, opts) return Class.new(self, data, callback, opts) --[[@as Menu]] end
---@param data MenuData
---@param callback MenuCallback
---@param opts? MenuOptions
function Menu:init(data, callback, opts)
	Element.init(self, 'menu', {render_order = 1001})

	-----@type fun()
	self.callback = callback
	self.opts = opts or {}
	self.offset_x = 0 -- Used for submenu transition animation.
	self.mouse_nav = self.opts.mouse_nav -- Stops pre-selecting items
	self.mouse_hovered_index = nil -- Current menu's item being hovered by mouse, ignoring it's selectable or not.
	self.item_height = nil
	self.min_width = nil
	self.item_spacing = 1
	self.item_padding = nil
	self.separator_size = nil
	self.padding = nil
	self.gap = nil
	self.font_size = nil
	self.font_size_hint = nil
	self.scroll_step = nil -- Item height + item spacing.
	self.scroll_height = nil -- Items + spacings - container height.
	self.opacity = 0 -- Used to fade in/out.
	self.type = data.type
	self.panel = data.type ~= 'menu'
	self.single_line_tracks = data.type == 'audio' or data.type == 'sub'
	self.track_panel = self.single_line_tracks or data.type == 'video'
	---@type MenuStack Root MenuStack.
	self.root = nil
	---@type MenuStack Current MenuStack.
	self.current = nil
	---@type MenuStack[] All menus in a flat array.
	self.all = nil
	---@type table<string, MenuStack> Map of submenus by their ids, such as `'Tools > Aspect ratio'`.
	self.by_id = {}
	self.type_to_search = options.menu_type_to_search
	self.is_being_replaced = false
	self.is_closing = false
	if self.type == 'playlist' then PlaylistPreview:attach(self) end
    self.preview_timer = mp.add_timeout(0, function()
        self.hover_pending = nil
        request_render()
    end)
    self.preview_timer:kill()
    self.drag_last_y = nil
	self.is_dragging = false
	-- 视界: menus cascade like a desktop context menu. The first menu opens at the
	-- mouse (or centered when the cursor is hidden), submenus open beside their item.
	-- When fixed-edge docking (`left`/`right`) is enabled, ignore cursor position.
	---@type {x: number, y: number}|false
	self.anchor = self.opts.anchor
	if self:is_docked() then
		self.anchor = false
	elseif self.anchor == nil then
		local inside = not cursor.hidden and cursor.x >= 0 and cursor.y >= 0
			and cursor.x <= display.width and cursor.y <= display.height
		if inside and not self.mouse_nav then
			-- Shortcut / remote invocation: ignore a mouse cursor parked in an edge/corner.
			local edge_x = math.max(24, round(display.width * 0.02))
			local edge_y = math.max(24, round(display.height * 0.02))
			if cursor.x <= edge_x or cursor.x >= display.width - edge_x
				or cursor.y <= edge_y or cursor.y >= display.height - edge_y then
				inside = false
			end
		end
		self.anchor = inside and {x = cursor.x + 2, y = cursor.y + 2} or false
	end

	if self.panel then self.anchor = false end
	self.anchor_menu_id = self.opts.anchor_menu_id -- menu placed at the anchor; nil = root
	---@type table[] Rectangles of all menus drawn in the last render.
	self.drawn_rects = {}

	if utils.shared_script_property_set then
		utils.shared_script_property_set('uosc-menu-type', self.type or 'undefined')
	end
	self:update(data)
	Elements:maybe('timeline', 'clear_thumbnail')

	for _, menu in ipairs(self.all) do self:scroll_to_index(menu.selected_index, menu.id) end
	if self.mouse_nav then self.current.selected_index = nil end

	self:tween_property('opacity', 0, 1)
	self:enable_key_bindings()
	-- 菜单显示前立即提交按键，避免首个方向键落到播放器的快进行为。
	mp.flush_keybindings()
	mp.set_property_native('user-data/uosc/menu/type', self.type or 'undefined')
	Elements:maybe('curtain', 'register', self.id)

	if data.search_submit then
		-- We have to defer this so that menu callbacks don't fire before the menu
		-- instance we're constructing here is returned, as they might depend on it.
		mp.add_timeout(0.01, function()
			self:search_submit()
		end)
	end
end

function Menu:destroy()
    self.preview_timer:kill()
    PlaylistPreview:detach(self)
	Element.destroy(self)
	self.is_closing = false
	if not self.is_being_replaced then Elements:maybe('curtain', 'unregister', self.id) end
	if utils.shared_script_property_set then
		utils.shared_script_property_set('uosc-menu-type', nil)
	end
	mp.set_property_native('user-data/uosc/menu/context', nil)
	mp.set_property_native('user-data/uosc/menu/rects', nil)
	mp.set_property_native('user-data/uosc/menu/type', nil)
end

---@param data MenuData
function Menu:update(data)
	if data.on_back == nil and self.root then data.on_back=self.root.on_back end
	self.source_data = data
	if self.type == 'menu' and not data.callback then data = limit_depth(data, 3) end
	local new_root = {is_root = true, submenu_path = {}}
	local new_all = {}
	local new_menus = {} -- menus that didn't exist before this `update()`
	local new_by_id = {}
	local menus_to_serialize = {{new_root, data}}
	local old_current_id = self.current and self.current.id
	local menu_state_props = {'selected_index', 'action_index', 'scroll_y', 'fling', 'search'}
	local internal_props_set = create_set(itable_append({'is_root', 'submenu_path', 'id', 'items'}, menu_state_props))

	table_assign_exclude(new_root, data, internal_props_set)
	if self.type == 'playlist' and PlaylistPreview:is_active(self) then
		new_root.footnote = nil
	end

	local i = 0
	while i < #menus_to_serialize do
		i = i + 1
		local menu, menu_data = menus_to_serialize[i][1], menus_to_serialize[i][2]
		local parent_id = menu.parent_menu and not menu.parent_menu.is_root and menu.parent_menu.id
		if menu_data.id then
			menu.id = menu_data.id
		elseif not menu.is_root then
			menu.id = (parent_id and parent_id .. ' > ' or '') .. (menu_data.title or i)
		else
			menu.id = '{root}'
		end
		menu.icon = 'chevron_right'

		-- Normalize `search_debounce`
		if type(menu_data.search_debounce) == 'number' then
			menu.search_debounce = math.max(0, menu_data.search_debounce --[[@as number]])
		elseif menu_data.search_debounce == 'submit' then
			menu.search_debounce = 'submit'
		else
			menu.search_debounce = menu.on_search and 300 or 0
		end

		-- Update items
		local first_active_index = nil
		menu.items = {
			{title = t('Empty'), value = 'ignore', italic = 'true', muted = 'true', selectable = false, align = 'center'},
		}

		for i, item_data in ipairs(menu_data.items or {}) do
			if item_data.active and not first_active_index then first_active_index = i end

			local item = {}
			table_assign_exclude(item, item_data, internal_props_set)
			if item.keep_open == nil then item.keep_open = menu.keep_open end
            -- 设置的实际选择与指针焦点分别绘制，保留子菜单箭头和轨道专用图标。
            if not item.items and (item_data.checked ~= nil or item.icon == 'check_box'
                or item.icon == 'check_box_outline_blank' or item.icon == 'check'
                or (item.active ~= nil and not item.icon and not self.track_panel and
                    (self.type == 'cb1-settings' or self.type == 'audio_passthrough' or self.type == 'ui-appearance'
                    or self.type == 'reference-white'
                    or self.type == 'menu-appearance' or self.type == 'vst3' or self.type == 'spatial' or self.type == 'beq-menu' or self.type == 'audio-devices'))) then
                local on = item.active == true or item.icon == 'check_box' or item.icon == 'check'
                item.active, item.bold = on, on
                item.icon = on and 'radio_button_checked' or 'radio_button_unchecked'
            end

			-- Submenu
			if item_data.items then
				item.parent_menu = menu
				item.submenu_path = itable_join(menu.submenu_path, {i})
				menus_to_serialize[#menus_to_serialize + 1] = {item, item_data}
			end

			menu.items[i] = item
		end

		if menu.is_root then menu.selected_index = menu_data.selected_index or first_active_index end

		-- Retain old state
		local old_menu = self.by_id[menu.id]
		if old_menu then
			table_assign_props(menu, old_menu, menu_state_props)
		else
			new_menus[#new_menus + 1] = menu
		end

		new_all[#new_all + 1] = menu
		new_by_id[menu.id] = menu
	end

	self.root, self.all, self.by_id = new_root, new_all, new_by_id
	self.current = self.by_id[old_current_id] or self.root

	self:update_content_dimensions()
	self:reset_navigation()

	-- Ensure palette menus have active searches, and clean empty searches from menus that lost the `palette` flag
	local update_dimensions_again = false
	for _, menu in ipairs(self.all) do
		local is_palette = menu.search_style == 'palette'
		if not menu.search and (is_palette or (menu.search_suggestion and itable_index_of(new_menus, menu))) then
			update_dimensions_again = true
			self:search_init(menu.id)
		elseif not is_palette and menu.search and menu.search.query == '' then
			update_dimensions_again = true
			menu.search = nil
		end
	end
	-- We update before _and_ after because search_inits need the initial un-searched
	-- menu's position and scroll state to save on the `search.source` table.
	if update_dimensions_again then
		self:update_content_dimensions()
		self:reset_navigation()
	end
	-- Apply search suggestions
	for _, menu in ipairs(new_menus) do
		if menu.search_suggestion then
			menu.search.query = menu.search_suggestion
			menu.search.cursor = #menu.search_suggestion
		end
	end
	for _, menu in ipairs(self.all) do
		if menu.search then
			-- the menu items are new objects and the search needs to contain those
			menu.search.source.items = not menu.on_search and menu.items or nil
			-- Only internal searches are immediately submitted
			if not menu.on_search then self:search_internal(menu.id, true) end
		end

		if menu.selected_index then self:select_by_offset(0, menu) end
	end

	self:search_ensure_key_bindings()
end

---@param items MenuDataChild[]
function Menu:update_items(items)
	local data = table_assign({}, self.root)
	data.items = items
	self:update(data)
end

function Menu:update_content_dimensions()
	local context=self.type=='menu'
	local preview_metrics=self.type=='playlist' and PlaylistPreview:is_active(self)
		and PlaylistPreview:metrics() or nil
    local adaptive=math.min(1.4,math.max(1,display.height/770/state.scale))
    local factor=context and (({compact=.9,normal=1,large=1.4})[options.menu_size] or adaptive) or 1
    self.item_height = round(options.menu_item_height * state.scale * factor)
    self.min_width = round(options.menu_min_width * state.scale * factor)
	local unit = display.height / 1080
	if self.panel then
		local row_height = self.single_line_tracks and 52 or self.track_panel and 72 or 48
		if self.single_line_tracks and not state.fullormaxed then
			-- Keep enough rows visible in a small window on high DPI displays.
			self.item_height = math.min(self.item_height, round(math.max(38, 60 * unit)))
		end
		self.item_height = math.max(self.item_height, round(row_height * unit))
		self.min_width = math.max(self.min_width, round((self.track_panel and 660 or 520) * unit))
	end
	if preview_metrics then
		self.item_height = preview_metrics.row_height
		self.min_width = math.max(160, preview_metrics.width - preview_metrics.padding * 2)
	end
	self.separator_size = round(1 * state.scale)
	self.scrollbar_size = round(2 * state.scale)
	self.padding = math.max(round(options.menu_padding * state.scale), round((self.panel and 14 or 6) * unit))
	if preview_metrics then self.padding = preview_metrics.padding end
	self.gap = round(2 * state.scale)
	local font_size = self.track_panel and 24 * unit or self.item_height * 0.48
	if self.single_line_tracks then font_size = math.max(18, font_size) end
	self.font_size = preview_metrics and preview_metrics.font_size
		or round(font_size * (context and factor>1 and options.font_scale/1.1 or options.font_scale))
	self.font_size_hint = preview_metrics and preview_metrics.meta_size
		or self.track_panel and round(self.font_size * (self.single_line_tracks and .8 or .73))
		or self.font_size - 1
	self.item_padding = preview_metrics and math.max(4, round(preview_metrics.padding * 0.55))
		or round((self.item_height - self.font_size) * 0.6)
	self.scroll_step = self.item_height + self.item_spacing
	if preview_metrics then
		self.min_width = math.max(160, preview_metrics.width - self.padding * 2)
	end

	self.font = options.menu_font ~= '' and options.menu_font or config.font
    local title_opts = {font = self.font, size = self.font_size, italic = false, bold = false}
	local hint_opts = {font = self.font, size = self.font_size_hint}

	for _, menu in ipairs(self.all) do
		title_opts.bold, title_opts.italic = true, false
		local max_width = text_width(menu.title, title_opts) + 2 * self.item_padding
		if self:has_drill_back(menu) then
			local header_width = self:drill_back_width() + self.item_padding
				+ text_width(menu.title, title_opts) + self.item_padding
			if header_width > max_width then max_width = header_width end
		end

		-- Estimate width of a widest item
		local icon_style = VISION_ICON_STYLES[options.menu_icon_style] and options.menu_icon_style or 'color'
		local show_leading_icons = icon_style ~= 'none'
		menu.has_descriptions = false
		menu.has_leading_icons = false
		for _, item in ipairs(menu.items) do
			if item.description then menu.has_descriptions = true end
			if show_leading_icons and item.leading_icon then menu.has_leading_icons = true end
		end
		local leading_slot = menu.has_leading_icons and (self.font_size + round(self.item_padding * 0.7)) or 0
		for _, item in ipairs(menu.items) do
			local icon_width = (item.icon or self.single_line_tracks) and self.font_size or 0
			title_opts.bold, title_opts.italic = item.bold or false, item.italic or false
			item.title_width = text_width(item.title, title_opts)
			item.hint_width = text_width(item.hint, hint_opts)
			local spacings_in_item = 1 + (item.title_width > 0 and 1 or 0)
				+ (item.hint_width > 0 and 1 or 0) + (icon_width > 0 and 1 or 0)
			local label_width = self.track_panel and not self.single_line_tracks
				and math.max(item.title_width, item.hint_width) or item.title_width + item.hint_width
			local pair_cushion = (not self.track_panel or self.single_line_tracks)
				and item.title_width > 0 and item.hint_width > 0 and round(self.font_size * 0.5) or 0
			local estimated_width = leading_slot + label_width + icon_width + pair_cushion
				+ (self.item_padding * spacings_in_item)
			if estimated_width > max_width then max_width = estimated_width end
		end

		menu.max_width = max_width
	end

	self:update_dimensions()
end

function Menu:update_dimensions()
	-- Coordinates and sizes are of the scrollable area. Title is rendered
	-- above it, so we need to account for that in max_height and ay position.
	-- This is a debt from an era where we had different cursor event handling,
	-- and dumb titles with no search inputs. It could use a refactor.
	local preview_metrics=self.type=='playlist' and PlaylistPreview:is_active(self)
		and PlaylistPreview:metrics() or nil
	local margin = preview_metrics and preview_metrics.margin or round(self.item_height / 2)
	local external_buttons_reserve = not preview_metrics
		and display.width / self.item_height > 14 and self.scroll_step * 6 - margin * 2 or 0
	local width_available = display.width - margin * 2 - self.padding * 2 - external_buttons_reserve
	local height_available = preview_metrics
		and (display.height - preview_metrics.safe_top - preview_metrics.safe_bottom - self.padding * 2)
		or (display.height - margin * 2 - self.padding * 2)
	local min_width = math.min(self.min_width, width_available)

	for _, menu in ipairs(self.all) do
		local width = math.max(menu.search and menu.search.max_width or 0, menu.max_width)
		menu.width = round(clamp(min_width, width, width_available))
		if preview_metrics and menu.is_root then
			menu.width = math.min(menu.width, math.max(1, preview_metrics.width - self.padding * 2), width_available)
		end
		local title_height = self:title_height(menu)
		local footnote_height = (menu.footnote and self.font_size * 1.5 or 0) + self:footer_height(menu) + self:description_height(menu)
		local max_height = math.max(self.item_height, height_available - title_height - footnote_height)
		local content_height = self.scroll_step * #menu.items
		if content_height - self.item_spacing > max_height then
            max_height = math.floor((max_height + self.item_spacing) / self.scroll_step) * self.scroll_step - self.item_spacing
        end
        menu.height = math.min(content_height - self.item_spacing, max_height)
		menu.top = clamp(
			title_height + margin + self.padding,
			menu.search and math.min(menu.search.min_top, menu.search.source.top) or height_available,
			round((height_available - menu.height + title_height) / 2)
		)
		if menu.search then
			menu.search.min_top = math.min(menu.search.min_top, menu.top)
			menu.search.max_width = math.max(menu.search.max_width, menu.width)
		end
		menu.scroll_height = math.max(content_height - menu.height - self.item_spacing, 0)
		self:set_scroll_to(menu.scroll_y, menu.id) -- clamps scroll_y to scroll limits
	end

	self:update_coordinates()
end

-- Updates element coordinates to match padding box of currently open (sub)menu.
function Menu:update_coordinates()
	self:layout()
	local c = self.current
	local ax, ay = c.x + self.offset_x + PlaylistPreview:offset(self), c.top - self.padding
	local bx, by = ax + c.width + self.padding * 2, c.top + c.height + self.padding
	if ax ~= self.ax or ay ~= self.ay or bx ~= self.bx or by ~= self.by then
		self:set_coordinates(ax, ay, bx, by)
	end
end

-- 视界: fixed-edge docking & submenu expand modes ----------------------------

-- Returns 'left', 'right', or nil (default cursor mode). Only applies to context menus.
function Menu:dock_side()
	if self.panel then return nil end
	local pos = options.menu_position
	if pos == 'left' or pos == 'right' then return pos end
	return nil
end

function Menu:is_docked()
	return self:dock_side() ~= nil
end

-- Submenu mode under fixed-edge docking: 'drill' (single column) or 'cascade' (fixed direction).
function Menu:submenu_mode()
	if not self:is_docked() then return 'cascade' end
	local mode = options.menu_submenu_mode
	return mode == 'cascade' and 'cascade' or 'drill'
end

function Menu:is_drill()
    -- 两栏放不下时改用带返回栏的单栏菜单，避免预览完全盖住当前行。
    if not self.panel and display.width < 2 * (self.min_width + self.padding * 2 + self:screen_margin()) + self.gap then return true end
    return self:is_docked() and self:submenu_mode() == 'drill'
end

function Menu:has_drill_back(menu)
	return self:is_drill() and menu ~= nil and (menu.parent_menu ~= nil or self.root.on_back ~= nil)
end

function Menu:has_title(menu)
	if not menu then return false end
	if menu.search then return true end
	if (menu.is_root or self.panel) and menu.title then return true end
	if self:has_drill_back(menu) then return true end
	return false
end

function Menu:drill_back_label()
	return '返回'
end

function Menu:drill_back_width()
	local icon_sz = self.font_size * 1.15
	local label_w = text_width(self:drill_back_label(), {size = self.font_size_hint, bold = true})
	return round(self.item_padding + icon_sz + self.gap + label_w + self.item_padding * 0.5)
end

function Menu:dock_margin()
	return math.max(round(12 * state.scale), self:screen_margin())
end

-- 视界: cascade layout ------------------------------------------------------

function Menu:outer_width(menu) return menu.width + self.padding * 2 end
function Menu:title_height(menu)
	return self:has_title(menu) and (self.scroll_step + self.separator_size + 1) or 0
end
function Menu:screen_margin() return round(self.item_height / 4) end
-- 视界: items can carry a `description`; the selected item's one is shown in a panel under
-- the menu, so titles and hints stay short and the menu narrow.
function Menu:description_height(menu)
	return menu.has_descriptions and (round(self.item_height * 0.9) + self.gap * 3) or 0
end
-- 视界: a bar of quick buttons under a menu (`footer = {{icon, label, value, align, active, muted}}`).
function Menu:footer_height(menu)
	return (menu.is_root and type(menu.footer) == 'table' and #menu.footer > 0)
		and (self.item_height + self.padding * 2 + self.gap * 3) or 0
end

-- Keeps a menu's content top inside the screen.
function Menu:clamp_top(menu, top)
	local margin, th = self:screen_margin(), self:title_height(menu)
	local footnote = (menu.footnote and self.font_size * 1.5 or 0) + self:footer_height(menu)
		+ self:description_height(menu)
	return round(clamp(margin + self.padding + th, top,
		display.height - margin - self.padding - menu.height - footnote))
end

-- Places the anchor menu: at the mouse, flipped left/up when it would leave the screen,
-- or anchored to the fixed left/right viewport edge when docked.
function Menu:place_anchor(menu)
	local margin, ow, th = self:screen_margin(), self:outer_width(menu), self:title_height(menu)
	local bg_h = th + menu.height + self.padding * 2
	local dock = self:dock_side()
	local a, x, bg_ay = self.anchor, nil, nil
	if dock then
		local window_border = Elements:v('window_border', 'size', 0)
		local dm = self:dock_margin()
		if dock == 'left' then
			x = window_border + dm
		else
			x = display.width - window_border - dm - ow
		end
		bg_ay = (display.height - bg_h) / 2
		menu.x = round(clamp(margin, x, display.width - margin - ow))
		menu.dir = dock == 'left' and 1 or -1
	else
		if a then
			x = a.x
			if x + ow > display.width - margin and a.x - ow >= margin then x = a.x - ow end
			bg_ay = a.y
			if bg_ay + bg_h > display.height - margin and a.y - bg_h >= margin then bg_ay = a.y - bg_h end
		else
			x = (display.width - ow) / 2
			bg_ay = (display.height - bg_h) / 2
		end
		menu.x = round(clamp(margin, x, display.width - margin - ow))
		menu.dir = (a and x < a.x) and -1 or 1
	end
	local top = bg_ay + self.padding + th
	-- While searching, the list shrinks; keep its top still instead of re-centering.
	if menu.search then
		menu.search.cascade_top = menu.search.cascade_top or menu.top_placed or top
		top = menu.search.cascade_top
	end
	menu.top = self:clamp_top(menu, top)
	menu.top_placed = menu.top
end

-- Places `child` beside the item of `parent` that opens it.
function Menu:place_child(parent, child)
	local margin, ow = self:screen_margin(), self:outer_width(child)
	local right_x = parent.x + self:outer_width(parent) + self.gap
	local left_x = parent.x - self.gap - ow
	local dock = self:dock_side()
	if dock then
		-- 视界: fixed-direction cascade under edge docking:
		-- docked-left always expands rightward, docked-right always expands leftward.
		local dir = dock == 'left' and 1 or -1
		local x = dir > 0 and right_x or left_x
		child.x, child.dir = round(clamp(margin, x, display.width - margin - ow)), dir
		local index = itable_index_of(parent.items, child) or 1
		local item_ay = parent.top - parent.scroll_y + self.scroll_step * (index - 1)
		item_ay = clamp(parent.top, item_ay, parent.top + parent.height - self.item_height)
		child.top = self:clamp_top(child, item_ay)
		return
	end
	-- 视界: never land on top of an open ancestor (its click zone would take the clicks).
	local min_ax, max_bx = parent.x, parent.x + self:outer_width(parent)
	local a = parent.parent_menu
	while a do
		if a.x then
			min_ax = math.min(min_ax, a.x)
			max_bx = math.max(max_bx, a.x + self:outer_width(a))
		end
		a = a.parent_menu
	end
	local function free(cx)
		local m = parent.parent_menu
		while m do
			if m.x and cx < m.x + self:outer_width(m) and cx + ow > m.x then return false end
			m = m.parent_menu
		end
		return true
	end
	local fits_right = right_x + ow <= display.width - margin and free(right_x)
	local fits_left = left_x >= margin and free(left_x)
	local x, dir
	if (parent.dir or 1) > 0 then
		if fits_right then x, dir = right_x, 1 elseif fits_left then x, dir = left_x, -1 end
	else
		if fits_left then x, dir = left_x, -1 elseif fits_right then x, dir = right_x, 1 end
	end
	if not x then
		-- 视界: no room on its side. Slide the open chain (parent and ancestors) over so the
		-- child still sits right beside its parent; placing it past the other menus would make
		-- the mouse cross them on the way and select their items (the submenu then closes).
		local d = parent.dir or 1
		local shift
		if d < 0 then
			shift = margin - left_x                        -- move the chain right
			if shift <= 0 or max_bx + shift > display.width - margin then shift = nil end
		else
			shift = -(right_x + ow - (display.width - margin)) -- move the chain left
			if shift >= 0 or min_ax + shift < margin then shift = nil end
		end
		if shift then
			local m = parent
			while m do
				if m.x then m.x = round(m.x + shift) end
				m = m.parent_menu
			end
			x, dir = (d < 0 and left_x or right_x) + shift, d
		end
	end
	if not x then
		-- Beside the whole open chain, on whichever side has room.
		local far_right, far_left = max_bx + self.gap, min_ax - self.gap - ow
		if far_right + ow <= display.width - margin then x, dir = far_right, 1
		elseif far_left >= margin then x, dir = far_left, -1
		elseif (parent.dir or 1) > 0 then x, dir = right_x, 1
		else x, dir = left_x, -1 end
	end
	child.x, child.dir = round(clamp(margin, x, display.width - margin - ow)), dir
	local index = itable_index_of(parent.items, child) or 1
	local item_ay = parent.top - parent.scroll_y + self.scroll_step * (index - 1)
	item_ay = clamp(parent.top, item_ay, parent.top + parent.height - self.item_height)
	child.top = self:clamp_top(child, item_ay)
end

-- Places `parent` so that its item leading to `child` sits beside `child` (used when
-- a menu is opened straight into a submenu: the parents fold out to the left).
function Menu:place_parent(parent, child)
	local margin, ow = self:screen_margin(), self:outer_width(parent)
	local left_x = child.x - self.gap - ow
	local right_x = child.x + self:outer_width(child) + self.gap
	if left_x >= margin or right_x + ow > display.width - margin then
		parent.x, parent.dir = round(clamp(margin, left_x, display.width - margin - ow)), 1
	else
		parent.x, parent.dir = round(right_x), -1
	end
	local index = itable_index_of(parent.items, child) or 1
	parent.top = self:clamp_top(parent, child.top - (self.scroll_step * (index - 1) - parent.scroll_y))
end

-- Positions every menu from the root to the current one.
function Menu:layout()
	self.preview_visible = false
    if self.panel or self:is_drill() then
        self:place_anchor(self.current)
        if self.type == 'playlist' then PlaylistPreview:layout(self, self.current) end
		return
	end
	local anchor_menu = (not self:is_docked() and self.anchor_menu_id and self.by_id[self.anchor_menu_id]) or self.root
	local placed = {}
	self:place_anchor(anchor_menu)
	placed[anchor_menu] = true
	local child, parent = anchor_menu, anchor_menu.parent_menu
	while parent do
		self:place_parent(parent, child)
		placed[parent] = true
		child, parent = parent, parent.parent_menu
	end
	local chain, m = {}, self.current
	while m do
		table.insert(chain, 1, m)
		m = m.parent_menu
	end
	for _, menu in ipairs(chain) do
		if not placed[menu] and menu.parent_menu then
			self:place_child(menu.parent_menu, menu)
			placed[menu] = true
		end
	end
	-- 预览子菜单可能为了靠边展开而平移整条菜单链，必须在任何绘制和命中区域生成前完成。
	local selected = self.current.selected_index and self.current.items[self.current.selected_index]
	if selected and selected.items and self:outer_width(self.current) + self:outer_width(selected)
        + self.gap + 2 * self:screen_margin() <= display.width then
        self:place_child(self.current, selected)
        self.preview_visible = selected.x + self:outer_width(selected) <= self.current.x
            or self.current.x + self:outer_width(self.current) <= selected.x
    end
end

-- Makes `id` the menu that sits at the anchor (menus opened straight into a submenu).
function Menu:set_anchor_menu(id)
	if self.by_id[id] then
		self.anchor_menu_id = id
		self:update_coordinates()
	end
end

-- Whether the cursor is over any of the drawn menus.
function Menu:cursor_is_over()
	for _, rect in ipairs(self.drawn_rects) do
		if get_point_to_rectangle_proximity(cursor, rect) <= 0 then return true end
	end
	return false
end

function Menu:reset_navigation()
	local menu = self.current

	-- Reset indexes and scroll
	self:set_scroll_to(menu.scroll_y) -- clamps scroll_y to scroll limits
	if menu.items and #menu.items > 0 then
		-- Normalize existing selected_index always, and force it only in keyboard navigation
		if not self.mouse_nav then
			self:select_by_offset(0)
		end
	else
		self:select_index(nil)
	end

	-- Walk up the parent menu chain and activate items that lead to current menu
	local parent = menu.parent_menu
	while parent do
		parent.selected_index = itable_index_of(parent.items, menu)
		menu, parent = parent, parent.parent_menu
	end

	request_render()
end

function Menu:set_offset_x(offset)
	local delta = offset - self.offset_x
	self.offset_x = offset
	self:set_coordinates(self.ax + delta, self.ay, self.bx + delta, self.by)
end

function Menu:fadeout(callback) self:tween_property('opacity', 1, 0, callback) end

-- If `menu_id` is provided, will return menu with that id or `nil`. If `menu_id` is `nil`, will return current menu.
---@param menu_id? string
---@return MenuStack | nil
function Menu:get_menu(menu_id) return menu_id == nil and self.current or self.by_id[menu_id] end

function Menu:get_first_active_index(menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	for index, item in ipairs(menu.items) do
		if item.active then return index end
	end
end

---@param pos? number
---@param menu_id? string
function Menu:set_scroll_to(pos, menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	menu.scroll_y = clamp(0, pos or 0, menu.scroll_height)
	request_render()
end

---@param delta? number
---@param menu_id? string
function Menu:set_scroll_by(delta, menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	self:set_scroll_to(menu.scroll_y + delta, menu_id)
end

---@param pos? number
---@param menu_id? string
---@param fling_options? table
function Menu:scroll_to(pos, menu_id, fling_options)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	menu.fling = {
		y = menu.scroll_y,
		distance = clamp(-menu.scroll_y, pos - menu.scroll_y, menu.scroll_height - menu.scroll_y),
		time = mp.get_time(),
		duration = 0.1,
		easing = ease_out_sext,
	}
	if fling_options then table_assign(menu.fling, fling_options) end
	request_render()
end

---@param delta? number
---@param menu_id? string
---@param fling_options? Fling
function Menu:scroll_by(delta, menu_id, fling_options)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	self:scroll_to((menu.fling and (menu.fling.y + menu.fling.distance) or menu.scroll_y) + delta, menu_id, fling_options)
end

---@param index? integer
---@param menu_id? string
---@param immediate? boolean
function Menu:scroll_to_index(index, menu_id, immediate)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	if (index and index >= 1 and index <= #menu.items) then
		local position = round((self.scroll_step * (index - 1)) - ((menu.height - self.scroll_step) / 2))
		if immediate then
			self:set_scroll_to(position, menu_id)
		else
			self:scroll_to(position, menu_id)
		end
	end
end

---@param index? integer
---@param menu_id? string
function Menu:select_index(index, menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	menu.selected_index = (index and index >= 1 and index <= #menu.items) and index or nil
	self:select_action(menu.action_index, menu_id) -- normalize selected action index
	request_render()
end

---@param index? integer
---@param menu_id? string
function Menu:select_action(index, menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	local actions = menu.items[menu.selected_index] and menu.items[menu.selected_index].actions or menu.item_actions
	if not index or not actions or type(actions) ~= 'table' or index < 1 or index > #actions then
		menu.action_index = nil
		return
	end
	menu.action_index = index
	request_render()
end

---@param delta? integer
---@param menu_id? string
function Menu:navigate_action(delta, menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	local actions = menu.items[menu.selected_index] and menu.items[menu.selected_index].actions or menu.item_actions
	if actions and delta ~= 0 then
		-- Circular navigation where zero gets converted to nil
		local index = (menu.action_index or (delta > 0 and 0 or #actions + 1)) + delta
		self:select_action(index <= #actions and index > 0 and (index - 1) % #actions + 1 or nil, menu_id)
	else
		self:select_action(nil, menu_id)
	end
	request_render()
end

function Menu:next_action() self:navigate_action(1) end
function Menu:prev_action() self:navigate_action(-1) end

---@param value? any
---@param menu_id? string
function Menu:select_value(value, menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	local index = itable_find(menu.items, function(item) return item.value == value end)
	self:select_index(index)
end

---@param menu_id? string
function Menu:deactivate_items(menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	for _, item in ipairs(menu.items) do item.active = false end
	request_render()
end

---@param index? integer
---@param menu_id? string
function Menu:activate_index(index, menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	if index and index >= 1 and index <= #menu.items then menu.items[index].active = true end
	request_render()
end

---@param value? any
---@param menu_id? string
function Menu:activate_value(value, menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	local index = itable_find(menu.items, function(item) return item.value == value end)
	self:activate_index(index, menu_id)
end

---@param value? any
---@param menu_id? string
function Menu:activate_one_value(value, menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	local index = itable_find(menu.items, function(item) return item.value == value end)
	self:activate_index(index, menu_id)
end

---@param id string One of menus in `self.all`.
function Menu:activate_menu(id)
	local menu = self:get_menu(id)
	if menu then
		self.current = menu
        self.preview_timer:kill()
        self.hover_pending = nil
        self:reset_navigation()
		self:update_coordinates()
		self:search_ensure_key_bindings()
		local parent = menu.parent_menu
		while parent do
			parent.selected_index = itable_index_of(parent.items, menu)
			menu, parent = parent, parent.parent_menu
		end
		request_render()
	end
end

---@param index? integer
---@param menu_id? string
function Menu:delete_index(index, menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	if (index and index >= 1 and index <= #menu.items) then
		table.remove(menu.items, index)
		self:update_content_dimensions()
		self:scroll_to_index(menu.selected_index, menu_id)
	end
end

---@param value? any
---@param menu_id? string
function Menu:delete_value(value, menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	local index = itable_find(menu.items, function(item) return item.value == value end)
	self:delete_index(index)
end

---@param id string Menu id.
---@param x number `x` coordinate to slide from.
function Menu:slide_in_menu(id, x)
	local menu = self:get_menu(id)
	if not menu then return end
	-- 视界: menus stay where they are (cascade), so no slide animation.
	self:activate_menu(id)
end

function Menu:back()
	if not self:is_alive() then return end

	local current = self.current
	local parent = current.parent_menu

	if parent then
		self:activate_menu(parent.id)
	elseif self.root.on_back then
		local command = self.root.on_back
		self:close(true, function() self:command_or_event(command, {}, {type = 'back'}) end)
	else
		self.callback({type = 'back'})
	end
end

---@param shortcut? Shortcut
---@param is_pointer? boolean Whether this was called by a pointer.
function Menu:activate_selected_item(shortcut, is_pointer)
	local menu = self.current
	local item = menu.items[menu.selected_index]
	if item then
		-- Is submenu
		if item.items then
			if not self.mouse_nav then
				self:select_index(1, item.id)
			end
			self:activate_menu(item.id)
		else
			local actions = item.actions or menu.item_actions
			local action = actions and actions[menu.action_index]
			self.callback({
				type = 'activate',
				index = menu.selected_index,
				value = item.value,
				is_pointer = is_pointer == true,
				action = action and action.name,
				keep_open = item.keep_open or menu.keep_open,
				modifiers = shortcut and shortcut.modifiers or nil,
				alt = shortcut and shortcut.alt or false,
				ctrl = shortcut and shortcut.ctrl or false,
				shift = shortcut and shortcut.shift or false,
				menu_id = menu.id,
			})
		end
	end
end

---@param index integer
function Menu:move_selected_item_to(index)
	if self.current.search then return end -- Moving filtered items is an undefined behavior
	local callback = self.current.on_move
	local from, items_count = self.current.selected_index, self.current.items and #self.current.items or 0
	if callback and from and from ~= index and index >= 1 and index <= items_count then
		local event = {type = 'move', from_index = from, to_index = index, menu_id = self.current.id}
		self:command_or_event(callback, {from, index, self.current.id}, event)
		self:select_index(index, self.current.id)
		self:scroll_to_index(index, self.current.id, true)
	end
end

---@param delta number
function Menu:move_selected_item_by(delta)
	local current_index, items_count = self.current.selected_index, self.current.items and #self.current.items or 0
	if current_index and items_count > 1 then
		local new_index = clamp(1, current_index + delta, items_count)
		if current_index ~= new_index then
			self:move_selected_item_to(new_index)
		end
	end
end

function Menu:on_display()
	if self.single_line_tracks then self:update_content_dimensions() else self:update_dimensions() end
end
function Menu:on_prop_fullormaxed() self:update_content_dimensions() end
function Menu:on_options() self:update_content_dimensions() end

-- Resolve clicks from their actual position. Hover/action state belongs to
-- the last rendered frame and can still point at Delete after a quick move.
function Menu:pointer_target()
	local menu = self.current
	for index, hit in pairs(menu.pointer_items or {}) do
		if point_collides_with(cursor, hit.rect) then
			local action_index
			for i, rect in pairs(hit.actions) do
				if point_collides_with(cursor, rect) then action_index = i; break end
			end
			return index, action_index
		end
	end
end

function Menu:handle_cursor_down()
	-- 视界: a click anywhere outside the open menus (all levels) closes them.
	if self.proximity_raw <= 0 or self:cursor_is_over() then
		self.drag_last_y = cursor.y
		self.current.fling = nil
		self.pointer_down_menu = self.current.id
		self.pointer_down_index = self:pointer_target()
	else
		self:close()
	end
end

---@param shortcut? Shortcut
function Menu:handle_cursor_up(shortcut)
	local index, action_index = self:pointer_target()
	if self.proximity_raw <= -self.padding and self.drag_last_y and not self.is_dragging
	and self.pointer_down_menu == self.current.id and index and index == self.pointer_down_index then
		self.current.selected_index, self.current.action_index = index, action_index
		self:activate_selected_item(shortcut, true)
	end
	if self.is_dragging then
		local distance = cursor:get_velocity().y / -3
		if math.abs(distance) > 50 then
			self.current.fling = {
				y = self.current.scroll_y,
				distance = distance,
				time = cursor.history:head().time,
				easing = ease_out_quart,
				duration = 0.5,
				update_cursor = true,
			}
			request_render()
		end
	end
	self.is_dragging = false
	self.drag_last_y = nil
end

function Menu:on_global_mouse_move()
    -- 重排和窗口重绘也会通知鼠标位置。键盘接管后等指针真的移动再切换。
    if self.keyboard_x == cursor.x and self.keyboard_y == cursor.y and not self.drag_last_y then return end
    self.keyboard_x, self.keyboard_y = nil, nil
    self.mouse_nav = true
	if self.drag_last_y then
		self.is_dragging = self.is_dragging or math.abs(cursor.y - self.drag_last_y) >= 10
		if self.is_dragging then
			local distance = self.drag_last_y - cursor.y
			if distance ~= 0 then self:set_scroll_by(distance) end
			self.drag_last_y = cursor.y
		end
	end
	request_render()
end

function Menu:handle_wheel_up() self:scroll_by(self.scroll_step * -3, nil, {update_cursor = true}) end
function Menu:handle_wheel_down() self:scroll_by(self.scroll_step * 3, nil, {update_cursor = true}) end

---@param offset integer
---@param menu? MenuStack
function Menu:select_by_offset(offset, menu)
	menu = menu or self.current

	-- Blur selected_index when navigating off bounds and submittable search is active.
	-- Blurred selected_index is an implied focused input, so enter can submit it.
	if menu.search and menu.search_debounce == 'submit' and (
			(menu.selected_index == 1 and offset < 0) or (menu.selected_index == #menu.items and offset > 0)
		) then
		self:select_index(nil, menu.id)
	else
		local index = clamp(1, (menu.selected_index or offset >= 0 and 0 or #menu.items + 1) + offset, #menu.items)
		local prev_index = itable_find(menu.items, function(item) return item.selectable ~= false end, index, 1)
		local next_index = itable_find(menu.items, function(item) return item.selectable ~= false end, index)
		if prev_index and next_index then
			if offset == 0 then
				self:select_index(index - prev_index <= next_index - index and prev_index or next_index, menu.id)
			elseif offset > 0 then
				self:select_index(next_index, menu.id)
			else
				self:select_index(prev_index, menu.id)
			end
		else
			self:select_index(prev_index or next_index or nil, menu.id)
		end
	end

	request_render()
end

---@param offset integer
---@param immediate? boolean
function Menu:navigate_by_items(offset, immediate)
	self:select_by_offset(offset)
	if self.current.selected_index then
		self:scroll_to_index(self.current.selected_index, self.current.id, immediate)
	end
end

---@param offset integer
---@param immediate? boolean
function Menu:navigate_by_page(offset, immediate)
	local items_per_page = round((self.current.height / self.scroll_step) * 0.4)
	self:navigate_by_items(items_per_page * offset, immediate)
end

function Menu:paste()
	local menu = self.current
	local payload = get_clipboard()
	if not payload then return end
	if menu.search then
		self:search_query_insert(payload)
	elseif menu.on_paste then
		local selected_item = menu.items and menu.selected_index and menu.items[menu.selected_index]
		local actions = selected_item and selected_item.actions or menu.item_actions
		local selected_action = actions and menu.action_index and actions[menu.action_index]
		self:command_or_event(menu.on_paste, {payload, menu.id}, {
			type = 'paste',
			value = payload,
			menu_id = menu.id,
			selected_item = selected_item and {
				index = menu.selected_index, value = selected_item.value, action = selected_action,
			},
		})
	elseif menu.search_style ~= 'disabled' then
		self:search_start(menu.id)
		self:search_query_replace(payload, menu.id)
	end
end

---@param menu_id string
---@param no_select_first? boolean
function Menu:search_internal(menu_id, no_select_first)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	local query = menu.search.query:lower()
	if query == '' then
		-- Reset menu state to what it was before search
		for key, value in pairs(menu.search.source) do menu[key] = value end
	else
		-- Inherit `search_submenus` from parent menus
		local search_submenus, parent_menu = menu.search_submenus, menu.parent_menu
		while not search_submenus and parent_menu do
			search_submenus, parent_menu = parent_menu.search_submenus, parent_menu.parent_menu
		end
		menu.items = search_items(menu.search.source.items, query, search_submenus)
		-- Select 1st item in search results
		if not no_select_first then
			menu.scroll_y = 0
			self:select_index(1, menu_id)
		end
	end
	self:update_content_dimensions()
end

---@param items MenuStackChild[]
---@param query string
---@param recursive? boolean
---@param prefix? string
---@return MenuStackChild[]
function search_items(items, query, recursive, prefix)
	local result = {}
	local haystacks = {}
	local flat_items = {}
	local concat = table.concat
	local romanization = need_romanization()

	for _, item in ipairs(items) do
		if item.selectable ~= false then
			local prefixed_title = prefix and prefix .. ' / ' .. (item.title or '') or item.title
			haystacks[#haystacks + 1] = item.title
			flat_items[#flat_items + 1] = item

			if item.items and recursive then
				itable_append(result, search_items(item.items, query, recursive, prefixed_title))
			end
		end
	end

	local seen = {}

	local fuzzy = fzy.filter(query, haystacks, false)
	for _, match in ipairs(fuzzy) do
		local idx, positions, score = match[1], match[2], match[3]
		local matched_title = haystacks[idx]
		local item = flat_items[idx]
		local prefixed_title = prefix and prefix .. ' / ' .. (item.title or '') or item.title

		if item.selectable ~= false and not (item.items and recursive) and not seen[item] then
			local bold = item.bold or options.font_bold
			local font_color = item.active and fgt or bgt
			local ass_safe_title = highlight_match(matched_title, positions, font_color, bold) or nil
			local new_item = table_assign({}, item)
			new_item.title = prefixed_title
			new_item.ass_safe_title = prefix and prefix .. ' / ' .. (ass_safe_title or '') or ass_safe_title
			new_item.score = score
			result[#result + 1] = new_item
			seen[item] = true
		end
	end

	for _, item in ipairs(items) do
		local title = item.title and item.title:lower()
		local hint = item.hint and item.hint:lower()
		local bold = item.bold or options.font_bold
		local font_color = item.active and fgt or bgt
		local ass_safe_title = nil
		local prefixed_title = prefix and prefix .. ' / ' .. (item.title or '') or item.title
		if item.selectable ~= false and not (item.items and recursive) and not seen[item] then
			local score = 0
			local match = false

			if title and romanization then
				local ligature_conv_title, ligature_roman = char_conv(title, true)
				local initials_arr_conv, initials_roman = char_conv(title, false)
				local initials_conv_title = concat(initials(initials_arr_conv))
				if ligature_conv_title:find(query, 1, true) then
					match = true
					score = 1000
					local pos = get_roman_match_positions(title, query, 'ligature', ligature_roman)
					if pos then
						ass_safe_title = highlight_match(item.title, pos, font_color, bold)
					end
				elseif initials_conv_title:find(query, 1, true) then
					match = true
					score = 900
					local pos = get_roman_match_positions(title, query, 'initial', initials_roman)
					if pos then
						ass_safe_title = highlight_match(item.title, pos, font_color, bold)
					end
				end
			end

			if hint and not match then
				if hint:find(query, 1, true) then
					match = true
					score = 100
				elseif concat(initials(hint)):find(query, 1, true) then
					match = true
					score = 90
				end
			end
			if not match and prefix and prefix:lower():find(query, 1, true) then
				match = true
				score = 80
			end

			if match then
				local new_item = table_assign({}, item)
				new_item.title = prefixed_title
				new_item.ass_safe_title = ass_safe_title and (prefix and prefix .. ' / ' .. ass_safe_title or ass_safe_title)
				new_item.score = score
				result[#result + 1] = new_item
			end
		end
	end

	table.sort(result, function(a, b) return a.score > b.score end)

	return result
end

---@param menu_id? string
function Menu:search_submit(menu_id)
	local menu = self:get_menu(menu_id)
	if not menu or not menu.search then return end
	local callback, query = menu.on_search, menu.search.query
	if callback then
		self:command_or_event(callback, {query, menu.id}, {type = 'search', query = query, menu_id = menu.id})
	else
		self:search_internal(menu.id)
	end
end

-- Move search query cursor by an amount.
---@param amount number `<0` for left, `>0` for right.
---@param word_mode? boolean Move by words/segments. Overwrites amount, but respects its direction.
function Menu:search_cursor_move(amount, word_mode)
	local menu = self:get_menu()
	if not menu or not menu.search then return end
	local query, cursor = menu.search.query, menu.search.cursor
	if word_mode then
		menu.search.cursor = find_string_segment_bound(query, cursor, amount) + (amount < 0 and -1 or 0)
	else
		local move = amount > 0 and utf8_next or utf8_prev
		local step_count = 0
		local limit = math.abs(amount)

		while step_count < limit do
			local next_cursor = move(query, cursor)
			if next_cursor == cursor then break end
			cursor = next_cursor
			step_count = step_count + 1
		end

		menu.search.cursor = clamp(0, cursor, #query)
	end
	request_render()
end

---@param query string
---@param menu_id? string
---@param immediate? boolean
function Menu:search_query_replace(query, menu_id, immediate)
	local menu = self:get_menu(menu_id)
	if not menu or not menu.search then return end
	menu.search.query = query
	menu.search.cursor = #query
	self:search_trigger(menu_id, immediate)
end

-- Insert string into search query at cursor.
---@param str string
---@param menu_id? string
function Menu:search_query_insert(str, menu_id)
	local menu = self:get_menu(menu_id)
	if not menu or not menu.search then return end
	local query, cursor = menu.search.query, menu.search.cursor
	local head, tail = string.sub(query, 1, cursor), string.sub(query, cursor + 1)
	menu.search.query = head .. str .. tail
	menu.search.cursor = cursor + #str
	self:search_trigger(menu_id)
end

-- Trigger menu search callbacks, should be called after any query changes.
function Menu:search_trigger(menu_id, immediate)
	local menu = self:get_menu(menu_id)
	if not menu or not menu.search then return end
	if menu.search_debounce ~= 'submit' then
		if menu.search.timeout then menu.search.timeout:kill() end
		if menu.search.timeout and not immediate then
			menu.search.timeout:resume()
		else
			self:search_submit(menu_id)
		end
	else
		-- `search_debounce='submit'` behavior: We blur selected item when query
		-- changes to let [enter] key submit searches instead of activating items.
		self:select_index(nil, menu.id)
	end
	request_render()
end

---@param event? string
---@param word_mode? boolean Delete by words.
function Menu:search_query_backspace(event, word_mode)
	local search = self.current.search
	if not search then return end

	local cursor, old_query = search.cursor, search.query
	local head, tail = string.sub(old_query, 1, cursor), string.sub(old_query, cursor + 1)

	if word_mode then
		cursor = find_string_segment_bound(head, cursor, -1) - 1
	elseif cursor > 0 then
		-- The while loop is for skipping utf8 continuation bytes
		while cursor > 1 and old_query:byte(cursor) >= 0x80 and old_query:byte(cursor) <= 0xbf do
			cursor = cursor - 1
		end
		cursor = cursor - 1
	end

	local new_query = head:sub(1, cursor) .. tail
	if new_query ~= old_query then
		search.query = new_query
		search.cursor = math.max(0, cursor)
		self:search_trigger()
	end

	if #new_query == 0 then
		local is_palette = self.current.search_style == 'palette'
		if not is_palette and self.type_to_search then
			self:search_cancel()
		elseif is_palette and event ~= 'repeat' then
			self:back()
		end
	end
end

---@param event? string
---@param word_mode? boolean Delete by words.
function Menu:search_query_delete(event, word_mode)
	local search = self.current.search
	if not search then return end

	local cursor, old_query = search.cursor, search.query
	local head, tail = string.sub(old_query, 1, cursor), string.sub(old_query, cursor + 1)
	local tail_cursor = 1

	if word_mode then
		tail_cursor = find_string_segment_bound(tail, 0, 1) + 1
	else
		-- The while loop is for skipping utf8 continuation bytes
		while tail_cursor < #tail and tail:byte(tail_cursor) >= 0x80 and tail:byte(tail_cursor) <= 0xbf do
			tail_cursor = tail_cursor + 1
		end
		tail_cursor = tail_cursor + 1
	end

	local new_query = head .. tail:sub(tail_cursor)
	if new_query ~= old_query then
		search.query = new_query
		search.cursor = #head
		self:search_trigger()
	end

	if #new_query == 0 then
		local is_palette = self.current.search_style == 'palette'
		if not is_palette and self.type_to_search then
			self:search_cancel()
		elseif is_palette and event ~= 'repeat' then
			self:back()
		end
	end
end

function Menu:search_text_input(info)
	local menu = self.current
	if not menu.search and menu.search_style == 'disabled' then return end
	if info.event ~= 'up' then
		local key_text = info.key_text
		if not key_text then
			-- might be KP0 to KP9 or KP_DEC
			key_text = info.key_name:match('KP_?(.+)')
			if not key_text then return end
			if key_text == 'DEC' then key_text = '.' end
		end
		if not menu.search then self:search_start() end
		self:search_query_insert(key_text)
	end
end

---@param menu_id? string
function Menu:search_cancel(menu_id)
	local menu = self:get_menu(menu_id)
	if not menu or not menu.search or menu.search_style == 'palette' then
		self:search_query_replace('', menu_id)
		return
	end
	if state.ime_active == false then
		mp.set_property_bool('input-ime', false)
	end
	self:search_query_replace('', menu_id, true)
	menu.search = nil
	self:search_ensure_key_bindings()
	self:update_dimensions()
	self:reset_navigation()
end

---@param menu_id? string
function Menu:search_init(menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	if menu.search then return end
	if state.ime_active == false then
		mp.set_property_bool('input-ime', true)
	end
	local timeout
	if menu.search_debounce ~= 'submit' and menu.search_debounce > 0 then
		timeout = mp.add_timeout(menu.search_debounce / 1000, self:create_action(function()
			self:search_submit(menu.id)
		end))
		timeout:kill()
	end
	menu.search = {
		query = '',
		cursor = 0,
		timeout = timeout,
		min_top = menu.top,
		max_width = menu.width,
		source = {
			width = menu.width,
			top = menu.top,
			scroll_y = menu.scroll_y,
			selected_index = menu.selected_index,
			items = not menu.on_search and menu.items or nil,
		},
	}
end

---@param menu_id? string
function Menu:search_start(menu_id)
	local menu = self:get_menu(menu_id)
	if not menu or menu.search_style == 'disabled' then return end
	self:search_init(menu_id)
	self:search_ensure_key_bindings()
	self:update_dimensions()
end

---@param menu_id? string
function Menu:search_clear_query(menu_id)
	local menu = self:get_menu(menu_id)
	if not menu then return end
	if self.current.search_style ~= 'palette' and self.type_to_search then
		self:search_cancel(menu_id)
	else
		self:search_query_replace('', menu_id)
	end
end

function Menu:search_enable_key_bindings()
	if self:has_keybindings('search') then return end
	local flags = {repeatable = true, complex = true}
	self:add_key_binding('any_unicode', {self:create_key_handler('search_text_input'), flags}, 'search')
	-- KP0 to KP9 and KP_DEC are not included in any_unicode
	-- despite typically producing characters, they don't have a info.key_text
	self:add_key_binding('kp_dec', {self:create_key_handler('search_text_input'), flags}, 'search')
	for i = 0, 9 do
		self:add_key_binding('kp' .. i, {self:create_key_handler('search_text_input'), flags}, 'search')
	end
end

function Menu:search_ensure_key_bindings()
	if self.current.search or (self.type_to_search and self.current.search_style ~= 'disabled') then
		self:search_enable_key_bindings()
	else
		self:remove_key_bindings('search')
	end
end

function Menu:enable_key_bindings()
	local standalone_keys = {'/', 'kp_divide', 'mbtn_back', 'go_back', 'ctrl+f', 'ctrl+v', 'ctrl+c'}
	if type(self.root.bind_keys) == 'table' then itable_append(standalone_keys, self.root.bind_keys) end
	-- `+` at the end enables `repeatable` flag
	local modifiable_keys = {'up+', 'down+', 'left', 'right', 'enter', 'kp_enter', 'bs', 'tab', 'esc', 'pgup+',
		'pgdwn+', 'home', 'end', 'del'}
	-- Keep the unmodified entry in a dense array (nil makes # undefined).
	local modifiers = {false, 'alt', 'alt+ctrl', 'alt+shift', 'alt+ctrl+shift', 'ctrl', 'ctrl+shift', 'shift'}

	---@param shortcut Shortcut
	---@param flags table<string, boolean>
	local function bind(shortcut, flags)
		local handler = self:create_action(function(info) self:handle_shortcut(shortcut, info) end)
		self:add_key_binding(shortcut.id, {handler, flags})
	end

	for i, key in ipairs(standalone_keys) do
		bind(create_shortcut(key), {repeatable = false, complex = true})
	end

	for i, key in ipairs(modifiable_keys) do
		local flags = {repeatable = false, complex = true}

		if key:sub(-1) == '+' then
			key = key:sub(1, -2)
			flags.repeatable = true
		end

		for j = 1, #modifiers do
			bind(create_shortcut(key, modifiers[j]), flags)
		end
	end

	self:search_ensure_key_bindings()
end

-- Handles all key and mouse button shortcuts, except unicode inputs.
---@param shortcut Shortcut
---@param info ComplexBindingInfo
function Menu:handle_shortcut(shortcut, info)
	if not self:is_alive() then return end

	self.mouse_nav = info.is_mouse
    if not self.mouse_nav then self.keyboard_x, self.keyboard_y = cursor.x, cursor.y end
	local menu, id, key, modifiers = self.current, shortcut.id, shortcut.key, shortcut.modifiers
	local selected_index = menu.selected_index
	local selected_item = menu and selected_index and menu.items[selected_index]
	local is_submenu = selected_item and selected_item.items ~= nil
	local actions = selected_item and selected_item.actions or menu.item_actions
	local selected_action = actions and menu.action_index and actions[menu.action_index]

	if info.event == 'up' then return end

	function trigger_shortcut(shortcut)
		self.callback(table_assign({}, shortcut, {
			type = 'key',
			menu_id = menu.id,
			selected_item = selected_item and {
				index = selected_index, value = selected_item.value, action = selected_action,
			},
		}))
	end

	if (key == 'enter' and selected_item) or (id == 'right' and is_submenu and not menu.search) then
		self:activate_selected_item(shortcut)
	elseif id == 'enter' and menu.search and menu.search_debounce == 'submit' then
		self:search_submit()
	elseif id == 'up' or id == 'down' then
		self:navigate_by_items(id == 'up' and -1 or 1, true)
	elseif id == 'pgup' or id == 'pgdwn' then
		self:navigate_by_page(id == 'pgup' and -1 or 1)
	elseif menu.search and (id == 'left' or id == 'ctrl+left') then
		self:search_cursor_move(-1, modifiers == 'ctrl')
	elseif menu.search and (id == 'right' or id == 'ctrl+right') then
		self:search_cursor_move(1, modifiers == 'ctrl')
	elseif menu.search and id == 'home' then
		self:search_cursor_move(-math.huge)
	elseif menu.search and id == 'end' then
		self:search_cursor_move(math.huge)
	elseif id == 'home' or id == 'end' then
		self:navigate_by_items(id == 'home' and -math.huge or math.huge)
	elseif id == 'shift+tab' then
		self:prev_action()
	elseif id == 'tab' then
		self:next_action()
	elseif id == 'ctrl+up' then
		self:move_selected_item_by(-1)
	elseif id == 'ctrl+down' then
		self:move_selected_item_by(1)
	elseif id == 'ctrl+pgup' then
		self:move_selected_item_by(-round((menu.height / self.scroll_step) * 0.4))
	elseif id == 'ctrl+pgdwn' then
		self:move_selected_item_by(round((menu.height / self.scroll_step) * 0.4))
	elseif id == 'ctrl+home' then
		self:move_selected_item_by(-math.huge)
	elseif id == 'ctrl+end' then
		self:move_selected_item_by(math.huge)
	elseif id == '/' or id == 'kp_divide' or id == 'ctrl+f' then
		self:search_start()
	elseif key == 'esc' then
		if menu.search and menu.search_style ~= 'palette' then
			self:search_cancel()
		elseif menu.parent_menu or self.root.on_back then
			-- 视界: Esc goes up one level; the top level closes.
			self:back()
		else
			self:close()
		end
	elseif id == 'left' and (menu.parent_menu or self.root.on_back) and not menu.search then
		self:back()
	elseif key == 'bs' then
		if menu.search then
			if modifiers == 'shift' then
				self:search_clear_query()
			elseif not modifiers or modifiers == 'ctrl' then
				self:search_query_backspace(info.event, modifiers == 'ctrl')
			end
		elseif not modifiers and info.event ~= 'repeat' then
			if menu.parent_menu or self.root.on_back then self:back() else self:close() end
		end
	elseif menu.search and (id == 'del' or id == 'ctrl+del' or id == 'shift+del') then
		if id == 'shift+del' then
			-- During search `del` edits the string. We convert `shift+del` to
			-- `del` to have a way to trigger menu callbacks bound to `del`.
			trigger_shortcut(create_shortcut('del'))
		else
			self:search_query_delete(info.event, modifiers == 'ctrl')
		end
	elseif key == 'mbtn_back' or key == 'go_back' then
		if menu.parent_menu or self.root.on_back then self:back() else self:close() end
	elseif id == 'ctrl+v' then
		self:paste()
	else
		trigger_shortcut(shortcut)
	end
end

-- Check if menu is not closed or closing.
function Menu:is_alive() return not self.is_closing and not self.destroyed end

---@param name string
function Menu:create_key_handler(name)
	return self:create_action(function(...)
		self.mouse_nav = false
		self:maybe(name, ...)
	end)
end

-- Sends command with params, or triggers a callback event if `command == 'callback'`.
-- Intended to handle `on_{event}: 'callback' | string | string[]` events.
-- Returns what happened.
---@param command string|number|string[]|number[]
---@param params string[]|number[]
---@param event MenuEvent
---@return 'event' | 'command' | nil
function Menu:command_or_event(command, params, event)
	if command == 'callback' then
		self.callback(event)
		return 'event'
	elseif type(command) == 'table' then
		---@diagnostic disable-next-line: deprecated
		mp.command_native(itable_join(command, params))
		return 'command'
	elseif type(command) == 'string' then
		mp.command(command .. ' ' .. table.concat(params, ' '))
		return 'command'
	end
	return nil
end

local function fit_track_title(item, width, font_size)
	local opts = {size = font_size, bold = item.bold, italic = item.italic}
	if item.title_width <= width then return item.title end
	if item.fitted_width == width and item.fitted_font == font_size then return item.fitted_title end
	local ends = {}
	for index, char in utf8_iter(item.title) do ends[#ends + 1] = index + #char - 1 end
	local low, high, fitted = 1, #ends, '…'
	while low <= high do
		local mid = math.floor((low + high) / 2)
		local candidate = item.title:sub(1, ends[mid]):gsub('%s+$', '') .. '…'
		if text_width(candidate, opts) <= width then
			fitted, low = candidate, mid + 1
		else
			high = mid - 1
		end
	end
	item.fitted_width, item.fitted_font, item.fitted_title = width, font_size, fitted
	return fitted
end

function Menu:render()
	local active_theme = VISION_PANEL_THEMES[options.menu_theme] or VISION_PANEL_THEMES.obsidian
	local fg, bg = serialize_rgba(active_theme.accent).color, serialize_rgba(active_theme.surface).color
	local fgt, bgt = serialize_rgba(active_theme.text).color, serialize_rgba(active_theme.text).color
	for _, menu in ipairs(self.all) do
		if menu.fling then
			local time_delta = state.render_last_time - menu.fling.time
			local progress = menu.fling.easing(math.min(time_delta / menu.fling.duration, 1))
			self:set_scroll_to(round(menu.fling.y + menu.fling.distance * progress), menu.id)
			if progress < 1 then request_render() else menu.fling = nil end
		end
	end

	self:update_coordinates()
	PlaylistPreview:begin_frame(self)
	self.drawn_rects = {}
	self.header_buttons = {}
	---@type string|nil Menu to make current because the mouse moved into it.
	local hover_menu_id = nil

	cursor:zone('primary_down', display, self:create_action(function() self:handle_cursor_down() end))
	cursor:zone('primary_up', display, self:create_action(function(shortcut) self:handle_cursor_up(shortcut) end))
	cursor:zone('wheel_down', self, function() self:handle_wheel_down() end)
	cursor:zone('wheel_up', self, function() self:handle_wheel_up() end)

	local ass = assdraw.ass_new()
	local icon_size = self.font_size

	---@param menu MenuStack
	---@param x number
	---@param pos number Horizontal position index. 0 = current menu, <0 parent menus, >1 submenu.
	local function draw_menu(menu, x, pos)
		local is_current, is_parent, is_submenu = pos == 0, pos < 0, pos > 0
		local preview_enabled = self.type == 'playlist' and PlaylistPreview:is_active(self)
		menu.pointer_items = {}
		-- 视界: every open level is drawn fully, so both sides read and click the same.
		local menu_opacity = self.opacity
		-- Scrollable content area coordinates
		local content_rect = {
			ax = x + self.padding,
			ay = menu.top,
			bx = x + self.padding + menu.width,
			by = menu.top + menu.height,
		}
		-- local ax, ay, bx, by = x + self.padding, menu.top, x + menu.width + self.padding, menu.top + menu.height
		local draw_title = self:has_title(menu)
		local scroll_clip = '\\clip(0,' .. content_rect.ay .. ',' .. display.width .. ',' .. content_rect.by .. ')'
		local start_index = math.floor(menu.scroll_y / self.scroll_step) + 1
		local end_index = math.ceil((menu.scroll_y + menu.height) / self.scroll_step)
		local bg_rect = {
			ax = x,
			ay = content_rect.ay - self:title_height(menu) - self.padding,
			bx = content_rect.bx + self.padding,
			by = content_rect.by + self.padding,
		}
		local blur_action_index = self.mouse_nav and menu.action_index ~= nil

		-- 碰到已绘制的祖先面板时使用实色背景，避免透出下层文字。
        local menu_bg, force_opaque = bg, false
        for _, drawn in ipairs(self.drawn_rects) do
            if bg_rect.ax < drawn.bx and bg_rect.bx > drawn.ax and bg_rect.ay < drawn.by and bg_rect.by > drawn.ay then
                force_opaque = true
                break
            end
        end
        local edge_border = math.max(1, round(1 * state.scale))
		-- 毛玻璃（伪）：半透明背景 + 磨砂噪点 + 顶部高光。mpv ASS 无法真正模糊
		-- 背后画面，此为视觉近似；重叠兜底时关闭保持内容清晰可读
		local context=self.type=='menu'
		local frosted = options.menu_frosted and not force_opaque
		local bg_opacity = force_opaque and 1
			or (context and menu_opacity * (frosted and math.max(.94,config.opacity.menu) or 1))
            or (menu_opacity * config.opacity.menu * (frosted and 0.82 or 1))
		local draw_bg, draw_opacity = menu_bg, bg_opacity
		if frosted and not context and options.menu_frosted_match then
			local lower, upper = Frosted.curtain_range(config.color.curtain, config.opacity.curtain, state.menu_standard_target)
			draw_bg, draw_opacity = Frosted.background_style(menu_bg, bg_opacity, state.menu_target,
				state.menu_standard_target, lower, upper)
		end
		ass:rect(bg_rect.ax, bg_rect.ay, bg_rect.bx, bg_rect.by, {
			color = draw_bg,
			opacity = {
				main = draw_opacity,
				border = force_opaque and 1 or menu_opacity * (context and .12 or .25),
			},
			radius = state.radius > 0 and math.max(state.radius, round((self.panel and 20 or 12) * display.height / 1080)) or 0,
			border = edge_border,
			border_color = context and fg or force_opaque and 'FFFFFF' or (config.color.menu_foreground or fg),
		})
		if frosted and not context then
			-- 磨砂噪点：细颗粒铺满面板内部（内缩避开边缘条与圆角），模拟玻璃磨砂面
			local noise_inset = edge_border + round(state.radius * 0.5)
			local noise_strength = menu_opacity * clamp(0, tonumber(options.menu_frosted_noise) or 0.05, 1)
			local noise_color = fg
			if options.menu_frosted_match then
				noise_color, noise_strength = Frosted.noise_style(fg, menu_bg, bg_opacity, noise_strength,
					state.menu_target, state.menu_standard_target, draw_bg, draw_opacity)
			end
			ass:texture(
				bg_rect.ax + noise_inset, bg_rect.ay + noise_inset,
				bg_rect.bx - noise_inset, bg_rect.by - noise_inset,
				'n',
				{size = math.max(16, round(22 * state.scale)), color = noise_color, opacity = noise_strength}
			)
			-- 顶部高光条：模拟玻璃边缘反光
			local highlight_h = math.max(2, round(3 * state.scale))
			local highlight_color, highlight_opacity = 'FFFFFF', menu_opacity * 0.10
			if options.menu_frosted_match then
				highlight_color, highlight_opacity = Frosted.noise_style('FFFFFF', menu_bg, bg_opacity,
					highlight_opacity, state.menu_target, state.menu_standard_target, draw_bg, draw_opacity)
			end
			ass:rect(
				bg_rect.ax + edge_border + round(state.radius), bg_rect.ay + edge_border,
				bg_rect.bx - edge_border - round(state.radius), bg_rect.ay + edge_border + highlight_h,
				{color = highlight_color, opacity = highlight_opacity}
			)
		end
		self.drawn_rects[#self.drawn_rects + 1] = bg_rect
        -- 滚轮只影响指针所在的菜单。
        cursor:zone('wheel_down', bg_rect, self:create_action(function() self:scroll_by(self.scroll_step * 3, menu.id) end))
        cursor:zone('wheel_up', bg_rect, self:create_action(function() self:scroll_by(-self.scroll_step * 3, menu.id) end))

		-- 视界: the active menu takes its own clicks again here, after the parents' zones (they
		-- are drawn first): when it overlaps a parent on a narrow screen, that parent's "go back"
		-- zone would win otherwise. Its own buttons and search box are bound later and still win.
		if is_current then
			cursor:zone('primary_down', bg_rect, self:create_action(function() self:handle_cursor_down() end))
			cursor:zone('primary_up', bg_rect, self:create_action(function(shortcut) self:handle_cursor_up(shortcut) end))
		end

		if is_parent then
			cursor:zone('primary_down', bg_rect, self:create_action(function() self:slide_in_menu(menu.id, x) end))
			-- Mouse moved back into a parent: it becomes the active menu again.
			if self.mouse_nav and get_point_to_rectangle_proximity(cursor, bg_rect) <= 0
				and get_point_to_rectangle_proximity(cursor, self) > 0 then
				hover_menu_id = menu.id
			end
		end

		-- Scrollbar
		if menu.scroll_height > 0 then
			local groove_height = menu.height - 2
			local thumb_height = math.max((menu.height / (menu.scroll_height + menu.height)) * groove_height, 40)
			local thumb_y = content_rect.ay + 1 + ((menu.scroll_y / menu.scroll_height) * (groove_height - thumb_height))
			local sax = content_rect.bx - round(self.scrollbar_size / 2)
			local sbx = sax + self.scrollbar_size
			ass:rect(sax, thumb_y, sbx, thumb_y + thumb_height, {color = fg, opacity = menu_opacity * 0.8})
		end

		-- Draw submenu if selected
		local submenu_rect, current_item = nil, is_current and menu.selected_index and menu.items[menu.selected_index]
		local submenu_is_hovered = false
		-- 视界: on a narrow screen the submenu can overlap this menu. It is drawn into its own
		-- buffer and added after this menu's items (so it shows on top), and the mouse over it
		-- belongs to it: entering it never selects this menu's items underneath.
		local submenu_ass, over_submenu = nil, false
		if self.preview_visible and current_item and current_item.items and self.hover_pending ~= current_item then
			local own_ass = ass
			ass = assdraw.ass_new()
			submenu_rect = draw_menu(current_item --[[@as MenuStack]], current_item.x, 1)
			submenu_ass, ass = ass, own_ass
			over_submenu = get_point_to_rectangle_proximity(cursor, submenu_rect) <= 0
			-- Mouse moved into the submenu: it becomes the active menu (no click needed).
			if self.mouse_nav and over_submenu then
				hover_menu_id = current_item.id
			end
		end

		---@type MenuAction|nil
		local selected_action
		for index = start_index, end_index, 1 do
			local item = menu.items[index]

			if not item then break end

			local item_ay = content_rect.ay - menu.scroll_y + self.scroll_step * (index - 1)
			local item_by = item_ay + self.item_height
			local item_center_y = item_ay + (self.item_height / 2)
			local item_clip = (item_ay < content_rect.ay or item_by > content_rect.by) and scroll_clip or nil
			local content_ax, content_bx = content_rect.ax + self.item_padding,
				content_rect.bx - self.item_padding
			local is_selected = menu.selected_index == index
			local can_cascade = item.items and not self.panel and not self:is_drill()
			local bridge_right = can_cascade and (menu.dir or 1) > 0
			local bridge_left = can_cascade and (menu.dir or 1) < 0
			local item_rect_hitbox = {
				ax = bridge_left and (bg_rect.ax - self.gap) or content_rect.ax,
				ay = math.max(item_ay, bg_rect.ay),
				bx = bridge_right and (bg_rect.bx + self.gap) or content_rect.bx, -- to bridge the submenu gap with cursor
				by = math.min(item_ay + self.scroll_step, bg_rect.by),
			}
			local pointer_hit = {rect = item_rect_hitbox, actions = {}}
			if item.selectable ~= false then menu.pointer_items[index] = pointer_hit end

			-- Select hovered item
			if is_current and self.mouse_nav and not over_submenu
				and (submenu_is_hovered or get_point_to_rectangle_proximity(cursor, item_rect_hitbox) <= 0) then
				self.mouse_hovered_index = index
				-- Do not select items if cursor is moving towards a submenu
				if item.selectable ~= false and (not submenu_rect or not cursor:direction_to_rectangle_distance(submenu_rect)) then
					menu.selected_index = index
                    if not is_selected then
                        self.preview_timer:kill()
                        self.hover_pending = nil
                        if can_cascade and options.menu_submenu_delay > 0 then
                            self.hover_pending = item
                            self.preview_timer.timeout = options.menu_submenu_delay
                            self.preview_timer:resume()
                        end
						is_selected = true
						request_render()
					end
				end
			end

			local has_background = is_selected or item.active
			local next_item = menu.items[index + 1]
			local next_is_active = next_item and next_item.active
			local next_has_background = menu.selected_index == index + 1 or next_is_active
			local font_color = item.active and fg or bgt
			local actions = is_selected and (item.actions or menu.item_actions) -- not nil = actions are visible
			-- 侧边卡片宽度有限，行内动作按钮会盖住标题与进度；键盘动作仍保持可用。
			if preview_enabled then actions = nil end
			local action = actions and actions[menu.action_index] -- not nil = action is selected

			if action then selected_action = action end

			-- Separator: context menu (`type == 'menu'`) only draws explicit semantic zone dividers.
			local is_context_menu = self.type == 'menu'
			local draw_separator = item_by < content_rect.by and (
				(is_context_menu and item.separator)
				or (not is_context_menu and ((not has_background and not next_has_background) or item.separator))
			)
			if draw_separator then
				local ay, by = item_by, item_by + self.separator_size
				if has_background then
					ay, by = ay + self.separator_size, by + self.separator_size
				elseif next_has_background then
					ay, by = ay - self.separator_size, by - self.separator_size
				end
				local sep_opacity = is_context_menu and 0.14 or (item.separator and 0.13 or 0.04)
				ass:rect(
					content_rect.ax + self.item_padding, ay, content_rect.bx - self.item_padding, by,
					{color = fg, opacity = menu_opacity * sep_opacity}
				)
			end

			-- Background
			local highlight_opacity = (item.active and .13 or 0) + (is_selected and .16 or 0)
			if highlight_opacity > 0 then
				ass:rect(content_rect.ax, item_ay, content_rect.bx, item_by, {
					radius = state.radius,
					color = fg,
					opacity = highlight_opacity * menu_opacity,
					clip = item_clip,
				})
			end

			local title_clip_bx = content_bx

			-- Actions
			local actions_rect
			if is_selected and actions and #actions > 0 and not item.items then
				local place = item.actions_place or menu.item_actions_place
				local margin = self.gap * 2
				local size = item_by - item_ay - margin * 2
				local rect_width = size * #actions + margin * (#actions - 1)

				-- Place actions outside of menu when requested and there's enough space for it
				actions_rect = {
					ay = item_ay + margin,
					by = item_by - margin,
					is_outside = place == 'outside' and display.width - bg_rect.bx + margin * 2 > rect_width,
				}
				actions_rect.bx = actions_rect.is_outside and bg_rect.bx + margin + rect_width or
					content_rect.bx - margin
				actions_rect.ax = actions_rect.bx

				for i = 1, #actions, 1 do
					local action_index = #actions - (i - 1)
					local action = actions[action_index]

					-- Hide when the action shouldn't be displayed when the item is a result of a search/filter
					if not (action.filter_hidden and menu.search) then
						local is_active = action_index == menu.action_index
						local bx = actions_rect.ax - (i == 1 and 0 or margin)
						local rect = {
							ay = actions_rect.ay,
							by = actions_rect.by,
							ax = bx - size,
							bx = bx,
						}
						actions_rect.ax = rect.ax

						ass:rect(rect.ax, rect.ay, rect.bx, rect.by, {
							radius = state.radius > 2 and state.radius - 1 or state.radius,
							color = is_active and fg or bg,
							border = is_active and self.gap or nil,
							border_color = bg,
							opacity = menu_opacity,
							clip = item_clip,
						})
						ass:icon(rect.ax + size / 2, rect.ay + size / 2, size * 0.66, action.icon, {
							color = is_active and bg or fg, opacity = menu_opacity, clip = item_clip,
						})

						-- Re-use rect as a hitbox by growing it so it bridges gaps to prevent flickering
						rect.ay, rect.by, rect.bx = item_ay, item_ay + self.scroll_step, rect.bx + margin
						pointer_hit.actions[action_index] = rect

						-- Select action on cursor hover
						if self.mouse_nav and get_point_to_rectangle_proximity(cursor, rect) <= 0 then
							cursor:zone('primary_click', rect, self:create_action(function(shortcut)
								menu.selected_index, menu.action_index = index, action_index
								self:activate_selected_item(shortcut, true)
							end))
							blur_action_index = false
							if not is_active then
								menu.action_index = action_index
								selected_action = actions[action_index]
								request_render()
							end
						end
					end
				end

				title_clip_bx = actions_rect.ax - self.gap * 2
				if self.single_line_tracks then title_clip_bx = math.min(content_bx, title_clip_bx) end
			end

			-- 侧边预览：缩略图占据行首，标题与时长/进度仍在右侧同一行内。
			local preview_rect = nil
			if preview_enabled and type(item.value) == 'number' then
				preview_rect = PlaylistPreview:draw_thumbnail(self, ass, index, item, content_ax,
					item_ay, self.item_height, menu_opacity, fg, bg, item_clip)
				if preview_rect then
					content_ax = preview_rect.bx + math.max(self.gap * 2, round(8 * state.scale))
					title_clip_bx = math.min(title_clip_bx, content_rect.bx - self.item_padding)
				end
			end

			-- Selected item indicator line
			if is_selected and not selected_action then
				local size = round(2 * state.scale)
				local v_padding = math.min(state.radius, math.ceil(self.item_height / 3))
				ass:rect(
					content_rect.ax - size - 1, item_ay + v_padding,
					content_rect.ax - 1, item_by - v_padding,
					{radius = 1 * state.scale, color = fg, opacity = menu_opacity, clip = item_clip}
				)
			end

			-- Leading icon (left side, synced with context_menu_icon_style: color / mono / none)
			local icon_style = VISION_ICON_STYLES[options.menu_icon_style] and options.menu_icon_style or 'color'
			if icon_style ~= 'none' and menu.has_leading_icons then
				local leading_gap = round(self.item_padding * 0.7)
				if item.leading_icon then
					local lead_color = font_color
					if icon_style == 'color' and item.icon_color then
						lead_color = item.icon_color == 'accent' and fg or serialize_rgba(item.icon_color).color
					end
					ass:icon(round(content_ax + (icon_size / 2)), round(item_center_y), icon_size * 1.15, item.leading_icon, {
						color = lead_color, opacity = menu_opacity * (item.muted and 0.5 or 0.95), clip = item_clip,
					})
				end
				content_ax = content_ax + icon_size + leading_gap
			end

			-- Icon
			if item.icon then
				if not actions_rect or actions_rect.is_outside then
					local x = (not item.title and not item.hint and item.align == 'center')
						and bg_rect.ax + (bg_rect.bx - bg_rect.ax) / 2
						or content_bx - (icon_size / 2)
					if item.icon == 'spinner' then
						ass:spinner(x, item_center_y, icon_size * 1.5, {
							color = font_color, opacity = menu_opacity * 0.8, clip = item_clip,
						})
					else
						ass:icon(x, item_center_y, icon_size * 1.5, item.icon, {
							color = font_color, opacity = menu_opacity, clip = item_clip,
						})
					end
				end
			end
			if item.icon or self.single_line_tracks then
				-- Keep track numbers aligned when focus moves or a track is selected.
				if not self.single_line_tracks or not actions_rect or actions_rect.is_outside then
					content_bx = content_bx - icon_size - self.item_padding
				end
				title_clip_bx = math.min(content_bx, title_clip_bx)
			end

			local hint_clip_bx = title_clip_bx
			local two_lines = self.track_panel and not self.single_line_tracks and item.hint_width > 0
			if not preview_rect and self.single_line_tracks and item.hint_width > 0 then
				local width = math.max(0, hint_clip_bx - content_ax - self.item_padding)
				local hint_width = math.min(item.hint_width + self.gap, width * 0.55)
				title_clip_bx = math.max(content_ax, hint_clip_bx - self.item_padding - hint_width)
			elseif not preview_rect and item.hint_width > 0 and not two_lines then
				-- controls title & hint clipping proportional to the ratio of their widths
				-- both title and hint get at least 50% of the width, unless they are smaller then that
				local width = content_bx - content_ax - self.item_padding
				local title_min = math.min(item.title_width, width * 0.5)
				local hint_min = math.min(item.hint_width, width * 0.5)
				local title_ratio = item.title_width / (item.title_width + item.hint_width)
				title_clip_bx = math.min(
					title_clip_bx,
					round(content_ax + clamp(title_min, width * title_ratio, width - hint_min))
				)
			end

			-- Hint
			if item.hint and not preview_rect then
				item.ass_safe_hint = item.ass_safe_hint or ass_escape(item.hint)
				local clip = '\\clip(' .. (two_lines and content_ax or title_clip_bx + self.item_padding) .. ','
					.. math.max(item_ay, content_rect.ay) .. ',' .. hint_clip_bx .. ','
					.. math.min(item_by, content_rect.by) .. ')'
				ass:txt(two_lines and content_ax or self.single_line_tracks and hint_clip_bx or content_bx,
					item_center_y + (two_lines and self.font_size * .64 or 0),
					two_lines and 4 or 6, item.ass_safe_hint, {font = self.font,
					size = self.font_size_hint,
					color = font_color,
					wrap = 2,
					opacity = .66 * menu_opacity,
					clip = clip,
				})
			end

			-- Title
			if item.title then
				item.ass_safe_title = item.ass_safe_title or ass_escape(item.title)
				local title = self.single_line_tracks
					and ass_escape(fit_track_title(item, title_clip_bx - content_ax, self.font_size))
					or item.ass_safe_title
				local title_y = item_center_y
				local title_clip_by = item_by
				if preview_rect then
					title_y = item_ay + self.item_height * 0.34
					title_clip_by = item_ay + self.item_height * 0.56
				end
				local clip = '\\clip(' .. content_rect.ax .. ',' .. math.max(item_ay, content_rect.ay) .. ','
					.. title_clip_bx .. ',' .. math.min(title_clip_by, content_rect.by) .. ')'
				local title_x, align = content_ax, 4
				if item.align == 'right' then
					title_x, align = title_clip_bx, 6
				elseif item.align == 'center' then
					title_x, align = content_ax + (title_clip_bx - content_ax) / 2, 5
				end
				ass:txt(title_x, title_y - ((two_lines and not preview_rect) and self.font_size * .48 or 0), align, title, {font = self.font,
					size = self.font_size,
					color = font_color,
					italic = item.italic,
					bold = item.bold,
					wrap = 2,
					opacity = menu_opacity * (item.muted and 0.5 or 1),
					clip = clip,
				})
				if preview_rect then
					PlaylistPreview:draw_meta(self, ass, index, item, content_ax, title_clip_bx,
						item_ay, item_by, self.item_height, menu_opacity, fg, bgt, item_clip)
				end
			end
		end

		-- 视界: quick buttons bar under the menu
		local footer_h = self:footer_height(menu)
		if footer_h > 0 then
			local f_rect = {
				ax = bg_rect.ax, ay = bg_rect.by + self.gap * 3,
				bx = bg_rect.bx, by = bg_rect.by + footer_h,
			}
			ass:rect(f_rect.ax, f_rect.ay, f_rect.bx, f_rect.by, {
				color = bg,
				border = round(1 * state.scale),
				border_color = fg,
				opacity = {primary = menu_opacity * math.max(.94, config.opacity.menu), border = menu_opacity * 0.12},
				radius = state.radius > 0 and math.min(state.radius + self.padding, state.radius * 3) or 0,
			})
			self.drawn_rects[#self.drawn_rects + 1] = f_rect
			-- clicks between the buttons don't close the menu
			cursor:zone('primary_down', f_rect, function() end)

			local opts = {size = self.font_size_hint}
			local icon_w, pad = round(self.font_size * 1.25), round(self.item_padding * 0.8)
			local function button_width(b, with_label)
				local w = pad * 2 + (b.icon and icon_w or 0)
				if with_label and b.label then
					w = w + text_width(b.label, opts) + (b.icon and round(pad / 2) or 0)
				end
				return w
			end
			local available = f_rect.bx - f_rect.ax - self.padding * 2
			local total = 0
			for _, b in ipairs(menu.footer) do total = total + button_width(b, true) + self.gap end
			local with_labels = total <= available
			local left_x, right_x = f_rect.ax + self.padding, f_rect.bx - self.padding
			local ay, by = f_rect.ay + self.padding, f_rect.by - self.padding
			local cy = round((ay + by) / 2)
			local rights = {}
			for _, b in ipairs(menu.footer) do
				if b.align == 'right' then table.insert(rights, 1, b) end
			end
			local function draw_button(b, ax)
				local w = button_width(b, with_labels)
				local rect = {ax = ax, ay = ay, bx = ax + w, by = by}
				local hovered = not b.muted and get_point_to_rectangle_proximity(cursor, rect) <= 0
				if hovered or b.active then
					ass:rect(rect.ax, rect.ay, rect.bx, rect.by, {
						color = fg, radius = state.radius,
						opacity = menu_opacity * ((hovered and 0.2 or 0) + (b.active and 0.12 or 0)),
					})
				end
				local text_opacity = menu_opacity * (b.muted and 0.35 or 1)
				local x = rect.ax + pad
				if b.icon then
					ass:icon(x + icon_w / 2, cy, icon_w, b.icon, {color = bgt, opacity = text_opacity})
					x = x + icon_w + round(pad / 2)
				end
				if with_labels and b.label then
					ass:txt(x, cy, 4, ass_escape(b.label), {size = opts.size, color = bgt, opacity = text_opacity})
				end
				if not b.muted then
					cursor:zone('primary_click', rect, self:create_action(function()
						self.callback({type = 'footer', value = b.value, menu_id = menu.id})
					end))
				end
				-- Hovered label when only icons fit
				if hovered and not with_labels and b.label then
					ass:tooltip(rect, b.label, {size = opts.size, offset = self.gap * 2})
				end
				return w
			end
			for _, b in ipairs(menu.footer) do
				if b.align ~= 'right' then left_x = left_x + draw_button(b, left_x) + self.gap end
			end
			for _, b in ipairs(rights) do
				right_x = right_x - button_width(b, with_labels)
				draw_button(b, right_x)
				right_x = right_x - self.gap
			end
		end

		-- 视界: description of the selected item, deferred until after submenu_ass so an open
		-- submenu never covers the banner.
		local desc_h = (is_current and menu.has_descriptions) and self:description_height(menu) or 0
		local desc_text
		if desc_h > 0 then
			local sel = menu.selected_index and menu.items[menu.selected_index]
			if sel and sel.description and sel.description ~= '' then desc_text = sel.description end
		end

		-- Footnote / Selected action label
		if is_current and (menu.footnote or selected_action) then
			local height_half = self.font_size
			local icon_x, icon_y = content_rect.ax + self.font_size / 2, bg_rect.by + height_half + footer_h + desc_h
			local is_icon_hovered = false
			local icon_hitbox = {
				ax = icon_x - height_half,
				ay = icon_y - height_half,
				bx = icon_x + height_half,
				by = icon_y + height_half,
			}
			is_icon_hovered = get_point_to_rectangle_proximity(cursor, icon_hitbox) <= 0
			local text = selected_action and selected_action.label or is_icon_hovered and menu.footnote
			local opacity = (is_icon_hovered and 1 or 0.5) * menu_opacity
			ass:icon(icon_x, icon_y, self.font_size, is_icon_hovered and 'help' or 'help_outline', {
				color = fg, border = state.scale, border_color = bg, opacity = opacity,
			})
			if text then
				ass:txt(icon_x + self.font_size * 0.75, icon_y - self.font_size * 0.5, 7, ass_escape(text), {
					size = self.font_size,
					color = fg,
					border = state.scale,
					border_color = bg,
					opacity = menu_opacity,
					italic = true,
				})
			end
		end

		-- Menu title
		if draw_title then
			local requires_submit = menu.search_debounce == 'submit'
			local rect = {
				ax = content_rect.ax,
				ay = content_rect.ay - self.scroll_step - self.separator_size - 1,
				bx = content_rect.bx,
				by = content_rect.ay - self.separator_size - 1,
			}
			-- Centers
			rect.cx, rect.cy = round(rect.ax + (rect.bx - rect.ax) / 2), round(rect.ay + (rect.by - rect.ay) / 2)

			if menu.title and not menu.ass_safe_title then
				menu.ass_safe_title = ass_escape(menu.title)
			end

			-- Separator
			ass:rect(
				rect.ax, rect.by, rect.bx, rect.by + self.separator_size, {color = fg, opacity = menu_opacity * 0.2}
			)

			-- Blur selection (also activates search input) when user clicks title
			if is_current then
				cursor:zone('primary_down', rect, function()
					self:select_index(nil)
				end)
			end

			-- Title
			if menu.search then
				-- Icon
				local icon_size, icon_opacity = self.font_size * 1.3, menu_opacity * (requires_submit and 0.5 or 1)
				local icon_rect = {
					ax = rect.ax,
					ay = rect.ay,
					bx = content_rect.ax + icon_size + self.item_padding * 1.5,
					by = rect.by,
				}

				if is_current and requires_submit then
					cursor:zone('primary_down', icon_rect, function() self:search_submit() end)
					if get_point_to_rectangle_proximity(cursor, icon_rect) <= 0 then
						icon_opacity = menu_opacity
					end
				end

				ass:icon(rect.ax + icon_size / 2, rect.cy, icon_size, 'search', {
					color = fg,
					opacity = icon_opacity,
					clip = '\\clip(' ..
						icon_rect.ax .. ',' .. icon_rect.ay .. ',' .. icon_rect.bx .. ',' .. icon_rect.by .. ')',
				})

				-- Query/Placeholder
				local cursor_height_half, cursor_thickness = round(self.font_size * 0.6), round(self.font_size / 12)
				local cursor_ax = rect.bx + 1
				if menu.search.query ~= '' then
					local opts = {
						size = self.font_size,
						color = bgt,
						wrap = 2,
						opacity = menu_opacity,
						clip = '\\clip(' .. icon_rect.bx .. ',' .. rect.ay .. ',' .. rect.bx .. ',' .. rect.by .. ')',
					}
					local query, cursor = menu.search.query, menu.search.cursor
					-- Add a ZWNBSP suffix to prevent libass from trimming trailing spaces
					local head = ass_escape(string.sub(query, 1, cursor)) .. '\239\187\191'
					local tail_no_escape = string.sub(query, cursor + 1)
					local tail = ass_escape(tail_no_escape) .. '\239\187\191'
					cursor_ax = math.max(round(cursor_ax - text_width(tail_no_escape, opts)), rect.cx)
					ass:txt(cursor_ax, rect.cy, 6, head, opts)
					ass:txt(cursor_ax, rect.cy, 4, tail, opts)
				else
					local placeholder = (menu.search_style == 'palette' and menu.ass_safe_title)
						and menu.ass_safe_title
						or (requires_submit and t('type & ctrl+enter to search') or t('type to search'))
					ass:txt(rect.bx, rect.cy, 6, placeholder, {
						size = self.font_size,
						italic = true,
						color = bgt,
						wrap = 2,
						opacity = menu_opacity * 0.4,
						clip = '\\clip(' .. rect.ax .. ',' .. rect.ay .. ',' .. rect.bx .. ',' .. rect.by .. ')',
					})
				end

				-- Selected input indicator for submittable searches.
				-- (input is selected when `selected_index` is `nil`)
				if menu.search_debounce == 'submit' and not menu.selected_index then
					local size_half = round(1 * state.scale)
					ass:rect(
						content_rect.ax, rect.by - size_half, content_rect.bx, rect.by + size_half,
						{color = fg, opacity = menu_opacity}
					)
				end
				local input_is_blurred = menu.search_debounce == 'submit' and menu.selected_index

				-- Cursor
				local cursor_bx = cursor_ax + cursor_thickness
				ass:rect(cursor_ax, rect.cy - cursor_height_half, cursor_bx, rect.cy + cursor_height_half, {
					color = fg,
					opacity = menu_opacity * (input_is_blurred and 0.5 or 1),
					clip = '\\clip(' .. cursor_ax .. ',' .. rect.ay .. ',' .. cursor_bx .. ',' .. rect.by .. ')',
				})
			elseif self:has_drill_back(menu) then
				local back_label = self:drill_back_label()
				local back_w = self:drill_back_width()
				local back_rect = {ax = rect.ax, ay = rect.ay, bx = math.min(rect.bx, rect.ax + back_w), by = rect.by}
				if is_current then
					self.header_buttons['back'] = back_rect
					local hovered = not cursor.hidden and get_point_to_rectangle_proximity(cursor, back_rect) <= 0
					if hovered then
						ass:rect(back_rect.ax, back_rect.ay + self.gap, back_rect.bx, back_rect.by - self.gap, {
							color = fg, opacity = menu_opacity * 0.2, radius = state.radius,
						})
					end
					local icon_sz = self.font_size * 1.15
					local ix = back_rect.ax + self.item_padding * 0.5 + icon_sz / 2
					ass:icon(ix, rect.cy, icon_sz, 'chevron_left', {
						color = hovered and fg or bgt, opacity = menu_opacity * (hovered and 1 or 0.9),
					})
					ass:txt(ix + icon_sz / 2 + self.gap, rect.cy, 4, ass_escape(back_label), {
						size = self.font_size_hint, bold = true,
						color = hovered and fg or bgt, opacity = menu_opacity * (hovered and 1 or 0.9),
						clip = '\\clip(' .. back_rect.ax .. ',' .. back_rect.ay .. ',' .. back_rect.bx .. ',' .. back_rect.by .. ')',
					})
					cursor:zone('primary_down', back_rect, function() end)
					cursor:zone('primary_click', back_rect, self:create_action(function() self:back() end))
				end
				local title_ax = back_rect.bx + self.item_padding * 0.5
				local title_bx = rect.bx - self.item_padding * 0.5
				if menu.ass_safe_title and title_bx > title_ax then
					ass:txt(title_ax, rect.cy, 4, menu.ass_safe_title, {
						size = self.font_size,
						bold = true,
						color = bgt,
						wrap = 2,
						opacity = menu_opacity,
						clip = '\\clip(' .. title_ax .. ',' .. rect.ay .. ',' .. title_bx .. ',' .. rect.by .. ')',
					})
				end
			else
				local button_width = self.font_size * 1.9
				local title_x = self.panel and rect.ax + self.item_padding +
					((menu.parent_menu or self.root.on_back) and button_width or 0) or rect.cx
				ass:txt(title_x, rect.cy, self.panel and 4 or 5, menu.ass_safe_title, {
					size = self.font_size,
					bold = true,
					color = bgt,
					wrap = 2,
					opacity = menu_opacity,
					clip = '\\clip(' .. (self.panel and title_x or rect.ax) .. ',' .. rect.ay .. ',' ..
						(self.panel and rect.bx - button_width or rect.bx) .. ',' .. rect.by .. ')',
				})
				if self.panel and is_current then
					local function header_button(icon, ax, fn)
						local r = {ax = ax, ay = rect.ay, bx = ax + button_width, by = rect.by}
						self.header_buttons[icon] = r
						local hovered = not cursor.hidden and get_point_to_rectangle_proximity(cursor, r) <= 0
						ass:icon((r.ax + r.bx) / 2, rect.cy, self.font_size * 1.1, icon,
							{color = hovered and fg or bgt, opacity = menu_opacity * (hovered and 1 or .7)})
						cursor:zone('primary_down', r, function() end)
						cursor:zone('primary_click', r, self:create_action(fn))
					end
					if menu.parent_menu or self.root.on_back then
						header_button('arrow_back', rect.ax, function() self:back() end)
					end
					header_button('close', rect.bx - button_width, function() self:close() end)
				end
			end
		end

		if blur_action_index then
			menu.action_index = nil
			request_render()
		end

		-- 视界: the submenu last: drawn over this menu, and its clicks win (later zones win).
		if submenu_ass then
			if submenu_ass.text ~= '' then
				ass.text = ass.text .. (ass.text ~= '' and '\n' or '') .. submenu_ass.text:gsub('^\n', '')
			end
			cursor:zone('primary_down', submenu_rect, self:create_action(function(shortcut)
				self:activate_selected_item(shortcut, true)
			end))
		end

		-- 视界: render the selected item's description panel on top, shifting cleanly below
		-- an open submenu when their columns overlap so neither hides the other.
		if desc_text then
			local size = self.font_size_hint
			local icon_size = round(self.font_size * 1.1)
			local h = round(self.item_height * 0.9)
			local width = text_width(desc_text, {size = size}) + icon_size + self.item_padding * 3
			local margin = self:screen_margin()
			local ax = bg_rect.ax
			local bx = math.max(bg_rect.bx, ax + width)
			if bx > display.width - margin then
				ax = math.max(margin, display.width - margin - (bx - ax))
				bx = math.min(display.width - margin, ax + math.max(width, bg_rect.bx - bg_rect.ax))
			end
			local ay = bg_rect.by + footer_h + self.gap * 3
			if submenu_rect and bx > submenu_rect.ax and ax < submenu_rect.bx then
				local clear_ay = math.max(ay, submenu_rect.by + self.gap * 3)
				if clear_ay + h <= display.height - margin then ay = clear_ay end
			end
			-- 提示条不能盖住已经展开的祖先栏。边缘空间不足时对齐本栏。
            for _,r in ipairs(self.drawn_rects) do
                if r.by>ay and r.ay<ay+h and r.ax<bx and r.bx>ax then
                    if r.bx<=bg_rect.ax then ax=math.max(ax,r.bx+self.gap)
                    elseif r.ax>=bg_rect.bx then bx=math.min(bx,r.ax-self.gap) end
                end
            end
            -- 说明过长时按 UTF-8 字符换行，预留高度内同时保留两行。
            local room = math.max(1, bx - ax - icon_size - self.item_padding * 3)
            local first, second = desc_text, nil
            if text_width(first, {size=size}) > room then
                local available = h - 4 * state.scale
                size = math.min(size, math.floor(available / 2.25))
                local opts = {size = size}
                if text_width(first, opts) > room then
                    local cut = 0
                    for i, ch in utf8_iter(first) do
                        local last = i + #ch - 1
                        if text_width(first:sub(1, last), opts) > room then break end
                        cut = last
                    end
                    local tail = first:sub(cut + 1):gsub('^%s+', '')
                    first = first:sub(1, cut)
                    second = fit_track_title({title=tail, title_width=text_width(tail,opts)},room,size)
                end
            end
            local d_rect = {ax = ax, ay = ay, bx = bx, by = ay + h}
			ass:rect(d_rect.ax, d_rect.ay, d_rect.bx, d_rect.by, {
				color = bg,
				border = round(1 * state.scale),
				border_color = fg,
				opacity = {primary = menu_opacity * math.max(.94, config.opacity.menu), border = menu_opacity * 0.12},
				radius = state.radius > 0 and math.min(state.radius + self.padding, state.radius * 3) or 0,
			})
			self.drawn_rects[#self.drawn_rects + 1] = d_rect
			cursor:zone('primary_down', d_rect, function() end)
			local cy = round((d_rect.ay + d_rect.by) / 2)
			local ix = d_rect.ax + self.item_padding + icon_size / 2
			ass:icon(ix, cy, icon_size, 'info', {color = bgt, opacity = menu_opacity * 0.6})
			ass:txt(ix + icon_size / 2 + self.item_padding / 2, cy, 4, ass_escape(first) .. (second and '\\N' .. ass_escape(second) or ''), {
				size = size, color = bgt, opacity = menu_opacity * 0.85,
				clip = '\\clip(' .. d_rect.ax .. ',' .. d_rect.ay .. ',' .. (d_rect.bx - self.item_padding) .. ','
					.. d_rect.by .. ')',
			})
		end

		return bg_rect
	end

	-- 视界: parent menus first (root at the bottom), then the active menu and its
	-- submenu on top, each at its cascade position. In single-column drill mode,
	-- only the active level is drawn at the fixed edge.
	local parents, parent_menu = {}, self.current.parent_menu
	while parent_menu do
		table.insert(parents, 1, parent_menu)
		parent_menu = parent_menu.parent_menu
	end
	if not self.panel and not self:is_drill() then
		-- 只绘制能放下的连续祖先。被挤出的层级仍可用返回键访问。
        local first = #parents + 1
        local left, right = self.current.x, self.current.x + self:outer_width(self.current)
        local preview = self.current.items[self.current.selected_index]
        if self.preview_visible and preview and preview ~= self.hover_pending then
            left = math.min(left, preview.x)
            right = math.max(right, preview.x + self:outer_width(preview))
        end
        for i = #parents, 1, -1 do
            local m = parents[i]
            if m.x < right and m.x + self:outer_width(m) > left then break end
            left, right, first = math.min(left, m.x), math.max(right, m.x + self:outer_width(m)), i
        end
        for i = first, #parents do draw_menu(parents[i], parents[i].x, i - #parents - 1) end
	end
	draw_menu(self.current, self.current.x + self.offset_x + PlaylistPreview:offset(self), 0)
	PlaylistPreview:end_frame(self, self.opacity)

	-- The deepest hovered parent wins (they are drawn root first).
	if hover_menu_id and hover_menu_id ~= self.current.id then
		local id = hover_menu_id
		mp.add_timeout(0, function()
			if self:is_alive() and self.mouse_nav and self.by_id[id] then self:activate_menu(id) end
		end)
	end

	-- Bitmap artwork is a separate MPV plane. Publish the covered regions so
	-- native pages can keep the visible parts of their pictures while menus open.
	local rects = utils.format_json(self.drawn_rects)
	if rects ~= self.published_rects then
		self.published_rects = rects
		mp.set_property_native('user-data/uosc/menu/rects', self.drawn_rects)
	end
	local selected=self.current.items[self.current.selected_index or 1] or {}
    local context={type=self.type,path=self.current.id,index=self.current.selected_index or 1,on_back=self.root.on_back,
        title=selected.title,hint=selected.hint,active=selected.active,icon=selected.icon,description=selected.description,
		searching=self.current.search ~= nil, count=#self.current.items}
	local json=utils.format_json(context)
	if json~=self.published_context then
		self.published_context=json

		mp.set_property_native('user-data/uosc/menu/context',context)
	end
	return ass
end

return Menu
