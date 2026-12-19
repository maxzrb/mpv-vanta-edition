--[[
  * dv-map.lua v1.0.0
  * 杜比视界映射：动态（RPU，默认） / 静态（忽略 RPU 动态亮度）
]]

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'

local LABEL = 'dv-static'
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

local function SavePreference()
    local directory = utils.split_path(preference_path)
    if directory and directory ~= '' then pcall(utils.mkdir, directory) end
    local file, err = io.open(preference_path, 'w')
    if not file then
        msg.error('保存杜比视界映射偏好失败：' .. tostring(err))
        return false
    end
    local ok, write_err = file:write(utils.format_json({mode = preference,fel=fel}))
    file:close()
    if not ok then
        msg.error('保存杜比视界映射偏好失败：' .. tostring(write_err))
        return false
    end
    return true
end

local function Video()
    local params = mp.get_property_native('video-params', {}) or {}
    local output = mp.get_property_native('video-out-params', {}) or {}
    local profile = tonumber(params['dolby-vision-profile'] or output['dolby-vision-profile'])
    if not profile then
        for _, track in ipairs(mp.get_property_native('track-list', {}) or {}) do
            if track.type == 'video' and track.selected then
                profile = tonumber(track['dolby-vision-profile'])
                if profile then break end
            end
        end
    end
    local is_dv = profile ~= nil or output.colormatrix == 'dolbyvision'
        or params['dolby-vision-profile'] ~= nil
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

local function Apply(mode, announce, save)
    if mode ~= 'dynamic' and mode ~= 'static' then return end
    preference = mode
    if save ~= false then SavePreference() end
    local is_dv, profile = Video()
    local cb1 = mp.get_property_native('user-data/color-target/cb1_target')
    local installed=false
    for _,filter in ipairs(mp.get_property_native('vf',{})) do if filter.label=='dv-base' then installed=true end end
    if not fel and is_dv and not installed then
        local ok,err=mp.commandv('vf','add','@dv-base:format=enhancement-layer=no')
        if not ok then msg.error(tostring(err)) end
    elseif (fel or not is_dv) and installed then mp.commandv('vf','remove','@dv-base') end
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
        mp.osd_message('杜比视界映射：静态', 4)
    elseif mode == 'static' and profile == 5 then
        mp.osd_message('杜比视界 P5 不支持静态映射，保持动态', 4)
    else
        mp.osd_message('杜比视界映射：动态', 3)
    end
end

ReadPreference()
Publish()
mp.register_script_message('compose-fel',function(value)
    fel=value~='no'
    Apply(preference,false,true)
end)
mp.observe_property('vid','native',function() Apply(preference,false,false) end)

mp.register_script_message('toggle', function()
    if mp.get_property_native('user-data/color-target/cb1_target') then
        Apply(preference == 'static' and 'dynamic' or 'static', true)
        return
    end
    Apply(HasStaticFilter() and 'dynamic' or 'static', true)
end)
mp.register_script_message('dynamic', function() Apply('dynamic', true) end)
mp.register_script_message('static', function() Apply('static', true) end)

mp.observe_property('vf', 'native', Publish)
mp.observe_property('user-data/color-target/cb1_target', 'string', function()
    Apply(preference, false, false)
end)
mp.register_event('file-loaded', function()
    -- vf 会在换片时重置；等视频参数就绪后恢复已保存的映射偏好。
    mp.add_timeout(0.15, function()
        Apply(preference, false, false)
    end)
end)
