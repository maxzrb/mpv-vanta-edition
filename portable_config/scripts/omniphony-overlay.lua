--[[
  声场对象视图（Omniphony 空间对象叠加层）。

  Omniphony 0.7.0 把对象视图的渲染放进 orender.dll：这些 orender_overlay_* 接口是
  进程级单例、无会话句柄，ad_orender 解码器已经 LoadLibrary 了这份 DLL。本脚本用
  LuaJIT ffi 载入同一份 orender.dll，按帧取回 ASS 事件串，交给 mpv 的 osd-overlay
  画出来（解码线程不能自己发 osd-overlay）。这就是官方 ABI 注释里说的“Lua shim”。

  统一消息接口：script-message omniphony-overlay <cmd>，兼容 VisionMPV / Yaoplayer：
    enable / disable / toggle
    labels / objects / trails / heatmap     翻转对应显示，返回新状态
    cycle-colormap / bands <±n>             热图配色与深度层数
    clear                                    清空场景（不改总开关）
    rendering <on|off>                       保留引擎、暂停/恢复整层绘制
    mode-classic / mode-soundscape           样式（本运行时无 set_style，接受但忽略）
  状态同时写到 user-data/spatial/overlay 及 user-data/spatial/overlay-*，并广播
  script-message spatial-overlay-state，供菜单/OSC 刷新。
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'
local options = require 'mp.options'

local o = {
    enabled = false,   -- 默认关；由 spatial.conf / 菜单开启
    fps = 30,          -- 重绘频率
}
options.read_options(o, 'omniphony_overlay')

local MAX_ASS = 1024 * 1024      -- ASS 载荷上限（实际几 KiB）
local MAX_FIELD = 256 * 256 * 4  -- 热图 BGRA 上限（引擎常量 FIELD_BITMAP_MAX）
local HEATMAP_ID = 47

local ffi_ok, ffi = pcall(require, 'ffi')
local lib = nil
local ov = mp.create_osd_overlay('ass-events')
local enabled = o.enabled == true
local labels, objects, trails, heatmap = true, true, true, false
local timer = nil
local bitmap
local heatmap_shown = false

-- 与核心使用同一份 DLL，共享当前渲染会话。
local function resolve_dll()
    local p=mp.command_native({'expand-path','~~exe_dir/runtimes/omniphony/orender.dll'})
    if p and p:match('^%a:') then return p end
end

local function load_library()
    if not ffi_ok then
        msg.warn('声场对象视图：当前 Lua 不是 LuaJIT，无法用 ffi 加载 orender')
        return false
    end
    local path = resolve_dll()
    if not path then
        msg.warn('声场对象视图：未找到 runtimes/omniphony/orender.dll')
        return false
    end
    local ok, res = pcall(function()
        ffi.cdef [[
            uintptr_t orender_overlay_ass(uint32_t res_x, uint32_t res_y, uint8_t *out, uintptr_t cap);
            void      orender_overlay_set_enabled(int enabled);
            void      orender_overlay_clear(void);
            void      orender_overlay_set_rendering(int rendering);
            int       orender_overlay_toggle_labels(void);
            int       orender_overlay_toggle_objects(void);
            int       orender_overlay_toggle_trails(void);
            int       orender_overlay_toggle_heatmap(void);
            uint32_t  orender_overlay_cycle_heatmap_colormap(void);
            uint32_t  orender_overlay_adjust_heatmap_bands(int32_t delta);
            uintptr_t orender_overlay_heatmap_bgra(uint32_t res_x, uint32_t res_y, uint8_t *out,
                                                   uintptr_t cap, int32_t *geom);
        ]]
        return ffi.load(path)
    end)
    if not ok or not res then
        msg.warn('声场对象视图：加载 orender.dll 失败：' .. tostring(res))
        return false
    end
    lib = res
    msg.verbose('声场对象视图：已加载 ' .. path)
    return true
end

local function publish()
    mp.set_property_native('user-data/spatial/overlay', enabled)
    mp.set_property_native('user-data/spatial/overlay-labels', labels)
    mp.set_property_native('user-data/spatial/overlay-objects', objects)
    mp.set_property_native('user-data/spatial/overlay-trails', trails)
    mp.set_property_native('user-data/spatial/overlay-heatmap', heatmap)
    mp.commandv('script-message', 'spatial-overlay-state',
        enabled and 'on' or 'off')
end

local function remove_heatmap()
    if heatmap_shown then
        mp.command_native({ 'overlay-remove', HEATMAP_ID })
        heatmap_shown = false
    end
end

-- 每帧：取 ASS 事件串刷到 osd-overlay；需要时再叠热图。
local function tick()
    if not lib or not enabled then return end
    local dim = mp.get_property_native('osd-dimensions')
    local w = dim and math.floor(dim.w or 0) or 0
    local h = dim and math.floor(dim.h or 0) or 0
    if w <= 0 or h <= 0 then return end

    local need = tonumber(lib.orender_overlay_ass(w, h, nil, 0)) or 0
    if need <= 0 then
        -- 没有活动会话或没有可画内容：清掉上一帧
        if ov.data and ov.data ~= '' then ov.data = ''; ov:update() end
        remove_heatmap()
        return
    end
    local cap = math.max(need, 4096)
    local buf = ffi.new('uint8_t[?]', cap)
    local got = tonumber(lib.orender_overlay_ass(w, h, buf, cap)) or 0
    if got > 0 and got <= cap then
        ov.res_x, ov.res_y = w, h
        ov.data = ffi.string(buf, got)
        ov:update()
    end

    if heatmap then
        local gcap = MAX_FIELD
        bitmap=bitmap or ffi.new('uint8_t[?]',gcap)
        local fbuf=bitmap
        local geom = ffi.new('int32_t[6]')
        local n = tonumber(lib.orender_overlay_heatmap_bgra(w, h, fbuf, gcap, geom)) or 0
        if n > 0 then
            -- mpv 在 overlay-add 返回前同步复制本进程内的 BGRA 像素。
            if n==tonumber(geom[2])*tonumber(geom[3])*4 and n<=gcap then
                local addr=string.format('&%.0f',tonumber(ffi.cast('uintptr_t',fbuf)))
                local _,err=mp.command_native({'overlay-add', HEATMAP_ID, tonumber(geom[0]), tonumber(geom[1]),
                    addr, 0, 'bgra', tonumber(geom[2]), tonumber(geom[3]), tonumber(geom[2])*4,
                    tonumber(geom[4]), tonumber(geom[5])})
                if err then msg.error(tostring(err));heatmap=false else heatmap_shown=true end
            end
        else
            remove_heatmap()
        end
    else
        remove_heatmap()
    end
end

local function start()
    if timer then return end
    timer = mp.add_periodic_timer(1 / math.max(1, o.fps), tick)
end

local function stop()
    if timer then timer:kill() timer = nil end
    if ov.data and ov.data ~= '' then ov.data = ''; ov:update() end
    remove_heatmap()
end

local function set_enabled(on)
    enabled = on and true or false
    if lib then lib.orender_overlay_set_enabled(enabled and 1 or 0) end
    if enabled then start() else stop() end
    publish()
end

-- 统一命令处理：任何 UI 都发 omniphony-overlay <cmd>
local handlers = {
    enable = function() set_enabled(true) end,
    disable = function() set_enabled(false) end,
    toggle = function() set_enabled(not enabled) end,
    clear = function() if lib then lib.orender_overlay_clear() end
        if ov.data and ov.data ~= '' then ov.data = ''; ov:update() end remove_heatmap() end,
    rendering = function(v)
        if lib then lib.orender_overlay_set_rendering((v ~= 'off' and v ~= '0') and 1 or 0) end
    end,
    labels = function() if lib then labels = lib.orender_overlay_toggle_labels() ~= 0 end publish() end,
    objects = function() if lib then objects = lib.orender_overlay_toggle_objects() ~= 0 end publish() end,
    trails = function() if lib then trails = lib.orender_overlay_toggle_trails() ~= 0 end publish() end,
    heatmap = function() if lib then heatmap = lib.orender_overlay_toggle_heatmap() ~= 0 end publish() end,
    ['cycle-colormap'] = function() if lib then lib.orender_overlay_cycle_heatmap_colormap() end end,
    bands = function(v) if lib then lib.orender_overlay_adjust_heatmap_bands(tonumber(v) or 0) end end,
    -- 兼容别家的样式消息：本运行时的 orender 0.7.0 没有 set_style，接受但忽略。
    ['mode-classic'] = function() msg.verbose('声场对象视图：本运行时无经典/声景样式切换') end,
    ['mode-soundscape'] = function() msg.verbose('声场对象视图：本运行时无经典/声景样式切换') end,
}

mp.register_script_message('omniphony-overlay', function(cmd, arg)
    local fn = handlers[cmd]
    if fn then
        if not lib and not load_library() then return end
        fn(arg)
    else
        msg.verbose('声场对象视图：忽略未知命令 ' .. tostring(cmd))
    end
end)

mp.register_event('file-loaded',function() if enabled and lib then start() end end)
mp.register_event('end-file', function() stop() end)
mp.register_event('shutdown', function() stop() end)

if enabled and load_library() then set_enabled(true)
else enabled = false; publish() end
