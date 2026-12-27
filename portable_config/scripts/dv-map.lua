--[[
  * dv-map.lua v1.0.0
  * 杜比视界映射：动态（RPU，默认） / 静态（忽略 RPU 动态亮度）
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'
local has_store, safe_file = pcall(dofile, mp.find_config_file('script-modules/safe-file.lua')
    or utils.join_path(utils.split_path(debug.getinfo(1,'S').source:gsub('^@','')), '../script-modules/safe-file.lua'))

local LABEL = 'dv-static'
local PROFILE = 'current-tracks/video/dolby-vision-profile'
local preference_path = mp.command_native({'expand-path', '~~/files/dv-map-preferences.json'})
local preference = 'dynamic'
local last_mode, last_preference, last_fel
local fel=true

local function ReadPreference()
    local file = io.open(preference_path, 'r')
    if not file then return end
    local data = utils.parse_json(file:read('*a'))
    file:close()
    if type(data) == 'table' and (data.mode == 'dynamic' or data.mode == 'static') then
        preference = data.mode
        fel=data.fel~=false
    elseif data ~= nil then
        msg.error('杜比视界映射偏好格式错误，使用动态映射')
    end
end

local function SavePreference(mode, compose)
    local directory = utils.split_path(preference_path)
    local ok,err
    if has_store then
        ok,err=safe_file.ensure_directory(directory or '')
        if ok then ok,err=safe_file.write(preference_path,utils.format_json({mode=mode,fel=compose})) end
    else
        err=safe_file
    end
    if not ok then
        msg.error('保存杜比视界映射偏好失败：' .. tostring(err))
        mp.osd_message('保存杜比视界映射偏好失败',3)
        return false
    end
    return true
end

local function Video()
    -- 静态滤镜会移除输出矩阵的 DV 标记。优先依据当前轨道和滤镜之前的输入。
    local profile = mp.get_property_number(PROFILE) or mp.get_property_number('video-params/dolby-vision-profile')
        or mp.get_property_number('video-out-params/dolby-vision-profile')
    local is_dv = profile ~= nil or mp.get_property('video-params/colormatrix') == 'dolbyvision'
        or mp.get_property('video-out-params/colormatrix') == 'dolbyvision'
    return is_dv, profile
end

local function HasStaticFilter()
    for _, filter in ipairs(mp.get_property_native('vf', {}) or {}) do
        if filter.label == LABEL then return true end
    end
    return false
end

local function RemoveStaticFilter()
    local chain = mp.get_property_native('vf', {}) or {}
    local kept, removed = {}, false
    for _, filter in ipairs(chain) do
        if filter.label == LABEL then
            removed = true
        else
            kept[#kept + 1] = filter
        end
    end
    if removed then
        local ok, err = mp.set_property_native('vf', kept)
        if not ok then msg.error('移除杜比视界静态映射失败：' .. tostring(err)) end
    end
end

local function AddStaticFilter()
    if HasStaticFilter() then return end
    local ok, err = mp.commandv('vf', 'add', '@' .. LABEL .. ':format=dolbyvision=no')
    if not ok then msg.error('添加杜比视界静态映射失败：' .. tostring(err)) end
end

local function Publish()
    local payload = {
        mode = HasStaticFilter() and 'static' or 'dynamic',
        preference = preference,fel=fel,
    }
    if fel==last_fel and payload.mode == last_mode and payload.preference == last_preference then return end
    last_fel=fel
    last_mode, last_preference = payload.mode, payload.preference
    mp.set_property_native('user-data/dv-map', payload)
end

local function Apply(mode, announce, save, compose)
    if mode ~= 'dynamic' and mode ~= 'static' then return end
    if compose == nil then compose=fel end
    if save ~= false and not SavePreference(mode,compose) then return end
    preference,fel = mode,compose
    local is_dv, profile = Video()
    local cb1 = mp.get_property_native('user-data/color-target/cb1_target')
    local installed=false
    for _,filter in ipairs(mp.get_property_native('vf',{})) do if filter.label=='dv-base' then installed=true end end
    if not fel and is_dv and not installed then
        local ok,err=mp.commandv('vf','add','@dv-base:format=enhancement-layer=no')
        if not ok then msg.error(tostring(err)) end
    elseif (fel or not is_dv) and installed then
        local ok,err=mp.commandv('vf','remove','@dv-base')
        if not ok then msg.error('恢复增强层失败：'..tostring(err)) end
    end
    if mode=='static' and (profile==7 or profile==8) and not cb1 then
        AddStaticFilter()
    else
        RemoveStaticFilter()
    end
    Publish()
    if not announce then return end
    if cb1 and mode == 'static' then
        mp.osd_message('静态映射偏好已保存，CB1 模式使用动态元数据',4)
    elseif HasStaticFilter() then
        mp.osd_message('杜比视界映射：静态', 3)
    elseif mode == 'static' and not is_dv then
        mp.osd_message('已保存杜比视界静态映射偏好', 4)
    elseif mode == 'static' and profile == 5 then
        mp.osd_message('已保存静态偏好，杜比视界 P5 保持动态映射', 4)
    else
        mp.osd_message('杜比视界映射：动态', 3)
    end
end

ReadPreference()
Publish()
mp.register_script_message('compose-fel',function(value)
    Apply(preference,false,true,value~='no')
end)

mp.register_script_message('toggle', function()
    -- 菜单勾选的是已保存的偏好。P5、CB1 和普通 SDR 都可能临时没有静态滤镜。
    Apply(preference == 'static' and 'dynamic' or 'static', true)
end)
mp.register_script_message('dynamic', function() Apply('dynamic', true) end)
mp.register_script_message('static', function() Apply('static', true) end)

mp.observe_property('vf', 'native', Publish)
-- 换片会重置 vf。合并同轮通知，迟到的轨道标记由实际属性变化触发，不靠固定延时。
local timer
local function Schedule()
    if timer then return end
    timer=mp.add_timeout(0,function()
        timer=nil
        if not mp.get_property_native('user-data/color-output-rebuilding') then
            Apply(preference,false,false)
        end
    end)
end
for _,key in ipairs({'vid',PROFILE,'video-params/colormatrix','video-params/dolby-vision-profile',
    'user-data/color-target/cb1_target','user-data/color-output-rebuilding'}) do
    mp.observe_property(key,'native',Schedule)
end
mp.register_event('file-loaded',Schedule)
mp.register_event('end-file',function()
    if timer then timer:kill();timer=nil end
end)
