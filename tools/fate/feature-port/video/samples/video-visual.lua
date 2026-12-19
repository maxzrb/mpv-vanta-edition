-- 视觉选项 FATE 样例：固定输入驱动真实脚本，输出供参考文件逐行比对。
local cfg=(arg and arg[1]) or 'tmp/vanta-av/app/portable_config'
local work=(arg and arg[2]) or 'tmp/av10/video/fate/video-visual'
os.remove(work..'/files/video-visual.json')
os.remove(work..'/files/upscale-rules.json')
os.remove(work..'/files/quality-preferences.json')
local props={
    scale='ewa_lanczossharp',cscale='bilinear',dscale='catmull_rom',['scale-antiring']=0.5,
    ['sigmoid-upscaling']=true,deband=false,['deband-threshold']=48,
    ['deband-iterations']=1,['deband-grain']=16,interpolation=false,
    ['video-sync']='audio',vf={},['glsl-shaders']={
        '~~/shaders/color/display-tune.glsl','~~/shaders/custom.glsl'},
    ['video-params']={w=1920,h=1080,gamma='bt.1886'},['video-target-params']={gamma='gamma2.4'},
    ['dovi-tunnel']=false,['inverse-tone-mapping']=false,['osd-dimensions']=
        {w=3840,h=2160,ml=0,mr=0,mt=0,mb=0},
    ['profile-list']={{name='Performance-Balanced'},{name='Performance-HighQuality'}},
    ['user-data/video-visual']={},['user-data/quality']={},
}
local messages,events,observers,osd={},{},{},{}
local mp={}
local function actual(path)
    if path:sub(1,3)~='~~/' then return path end
    local rest=path:sub(4)
    if rest:sub(1,6)=='files/' or rest:sub(1,6)=='cache/' then return work..'/'..rest end
    return cfg..'/'..rest
end
local function json(value)
    if type(value)=='table' then
        local keys={}
        for key in pairs(value) do keys[#keys+1]=key end
        table.sort(keys,function(a,b) return tostring(a)<tostring(b) end)
        local array=#keys>0 and keys[#keys]==#keys
        local out={}
        for _,key in ipairs(keys) do
            out[#out+1]=array and json(value[key]) or json(tostring(key))..':'..json(value[key])
        end
        return (array and '[' or '{')..table.concat(out,',')..(array and ']' or '}')
    elseif type(value)=='string' then return '"'..value:gsub('\\','\\\\'):gsub('"','\\"')..'"'
    elseif type(value)=='number' then return string.format('%.12g',value)
    elseif type(value)=='boolean' then return value and 'true' or 'false'
    else return 'null' end
end
local function parse(text)
    local result={}
    for key,value in text:gmatch('"([^"]+)"%s*:%s*([^,}]+)') do
        if value=='true' then result[key]=true
        elseif value=='false' then result[key]=false
        elseif value:sub(1,1)=='"' then result[key]=value:sub(2,-2):gsub('\\"','"')
        else result[key]=tonumber(value) or value end
    end
    return result
end
function mp.get_property_native(key,default) if props[key]==nil then return default end;return props[key] end
function mp.get_property_number(key,default) return tonumber(props[key]) or default end
function mp.get_property_bool(key,default)
    local value=props[key]
    if value==nil then return default end
    return value==true or value=='yes'
end
function mp.get_property(key,default)
    local value=props[key]
    return value==nil and default or tostring(value)
end
function mp.set_property_native(key,value) props[key]=value;return true end
function mp.command_native(command)
    if command[1]=='expand-path' then return actual(command[2]) end
    if command[1]=='apply-profile' then
        if command[2]=='Performance-Balanced' then
            props.scale,props.cscale,props.dscale='ewa_lanczossharp','bilinear','catmull_rom'
            props['scale-antiring'],props['sigmoid-upscaling']=0.5,true
        elseif command[2]=='Performance-HighQuality' then
            props.scale,props.cscale,props.dscale='ewa_lanczossharp','spline36','catmull_rom'
            props['scale-antiring'],props['sigmoid-upscaling']=0.5,true
        end
    end
    return nil
end
function mp.commandv() end
function mp.command() return true end
function mp.osd_message(text) osd[#osd+1]=text end
function mp.enable_messages() end
function mp.add_timeout(_,callback) local timer={kill=function() end};timer.callback=callback;return timer end
function mp.register_script_message(name,callback) messages[name]=callback end
function mp.register_event(name,callback) events[name]=callback end
function mp.observe_property(name,_,callback)
    observers[name]=observers[name] or {}
    observers[name][#observers[name]+1]=callback
end
function mp.get_script_directory() return cfg..'/scripts' end
function mp.get_time() return 0 end
function mp.find_config_file(name) return cfg..'/'..name end
package.loaded.mp=mp
package.loaded['mp.msg']={error=function() end,warn=function() end,info=function() end,debug=function() end}
package.loaded['mp.utils']={
    format_json=json,parse_json=parse,
    join_path=function(a,b) return a..'/'..b:gsub('^/+','') end,
    split_path=function(path) return path:match('^(.*)[/\\][^/\\]+$') or '.',path:match('([^/\\]+)$') or path end,
    file_info=function(path) local file=io.open(path,'rb');if file then file:close();return {is_file=true} end end,
}
local function trigger(name)
    for _,callback in ipairs(observers[name] or {}) do callback(name,props[name]) end
end
local function has_visual()
    for _,path in ipairs(props['glsl-shaders'] or {}) do
        if tostring(path):find('video%vis[-_]') or tostring(path):find('video%-visual%-') then return true end
    end
    return false
end
local function line(key,...)
    local values={...}
    io.write(key..'='..table.concat(values,' ')..'\n')
end
dofile(cfg..'/scripts/quality.lua')
messages['visual-set']('temperature','5500')
messages['visual-set']('detail','0.3')
messages['visual-set']('denoise','0.03')
messages['visual-set']('scale','spline36')
messages['visual-set']('cscale','ewa_lanczos')
messages['visual-set']('scale-antiring','0.6')
messages['visual-set']('sigmoid-upscaling','yes')
messages['visual-set']('deband','yes')
messages['visual-set']('deband-threshold','64')
messages['visual-set']('deband-iterations','2')
messages['visual-set']('deband-grain','16')
trigger('video-target-params')
local effect=props['user-data/video-visual'].effects or {}
line('sdr',tostring(effect.active),tostring(effect.waiting or 'nil'),
    string.format('%g',effect.temperature or -1),string.format('%.2f',effect.detail or -1),
    string.format('%.2f',effect.denoise or -1))
line('shader',tostring(has_visual()))
line('core',tostring(props.scale),tostring(props.cscale),tostring(props.dscale),
    string.format('%g',props['scale-antiring']),tostring(props['sigmoid-upscaling']),
    tostring(props.deband),string.format('%g',props['deband-threshold']),
    string.format('%g',props['deband-iterations']),string.format('%g',props['deband-grain']))
messages['quality-clear-shaders']()
local display_tune,external=false,false
for _,path in ipairs(props['glsl-shaders']) do
    if tostring(path):find('display%-tune%.glsl$') then display_tune=true end
    if tostring(path):find('custom%.glsl$') then external=true end
end
line('ownership',tostring(external),tostring(display_tune),tostring(has_visual()))
-- 重载脚本，验证保存的视觉偏好会重新应用。
props.scale,props.cscale,props.dscale='ewa_lanczossharp','bilinear','catmull_rom'
props['scale-antiring'],props['sigmoid-upscaling'],props.deband=0.5,true,false
props['deband-threshold'],props['deband-iterations'],props['deband-grain']=48,1,16
props['glsl-shaders']={'~~/shaders/color/display-tune.glsl'}
dofile(cfg..'/scripts/quality.lua')
line('reload',string.format('%g',tonumber(props['user-data/video-visual'].values.temperature) or -1),
    string.format('%.2f',tonumber(props['user-data/video-visual'].values.detail) or -1),
    string.format('%.2f',tonumber(props['user-data/video-visual'].values.denoise) or -1),
    tostring(props.cscale),tostring(props.deband),string.format('%g',props['deband-threshold']))
line('reload_profile',tostring(props.scale),tostring(props.cscale),tostring(props.dscale),
    string.format('%g',props['scale-antiring']),tostring(props['sigmoid-upscaling']))
messages['quality-performance']('high-quality')
line('performance_preserves',tostring(props.scale),tostring(props.cscale),tostring(props.dscale),
    string.format('%g',props['scale-antiring']),tostring(props['sigmoid-upscaling']))
props['video-target-params']={gamma='scrgb',['max-luma']=80}
trigger('video-target-params')
effect=props['user-data/video-visual'].effects or {}
line('sdr_acm',tostring(effect.active),tostring(effect.waiting or 'nil'),tostring(has_visual()))
props['video-params']={w=1920,h=1080,gamma='pq'}
props['video-target-params']={gamma='scrgb',['max-luma']=1000}
trigger('video-target-params')
effect=props['user-data/video-visual'].effects or {}
line('hdr_scrgb',tostring(effect.active),tostring(effect.waiting or 'nil'),tostring(has_visual()))
props['video-params']={w=1920,h=1080,gamma='bt.1886'}
props['video-target-params']={gamma='pq'}
trigger('video-target-params')
effect=props['user-data/video-visual'].effects or {}
line('hdr',tostring(effect.active),tostring(effect.waiting or 'nil'),tostring(has_visual()))
props['video-target-params']={gamma='gamma2.4'}
props['dovi-tunnel']=true
trigger('dovi-tunnel')
effect=props['user-data/video-visual'].effects or {}
line('tvled',tostring(effect.active),tostring(effect.waiting or 'nil'),tostring(has_visual()))
props['dovi-tunnel']=false
trigger('dovi-tunnel')
effect=props['user-data/video-visual'].effects or {}
line('tvled_restored',tostring(effect.active),tostring(effect.waiting or 'nil'),tostring(has_visual()))
local visual_before,calibration_last=false,false
for index,path in ipairs(props['glsl-shaders']) do
    if tostring(path):find('video%-visual%-') then visual_before=true end
    if tostring(path):find('display%-tune%.glsl$') and index==#props['glsl-shaders'] then calibration_last=true end
end
line('stage_order',tostring(visual_before),tostring(calibration_last))
messages['quality-select']('nscale')
messages['quality-disable']('shader-upscale')
local kept_visual=false
for _,path in ipairs(props['glsl-shaders']) do
    if tostring(path):find('video%-visual%-') then kept_visual=true end
end
line('disable_preserves',tostring(kept_visual),tostring(has_visual()))
messages['visual-set']('temperature','5600')
messages['visual-set']('detail','0.27')
messages['visual-set']('denoise','0.042')
messages['visual-set']('scale-antiring','0.75')
messages['visual-set']('deband-threshold','100')
messages['visual-set']('deband-iterations','7')
messages['visual-set']('deband-grain','100')
local custom_values=props['user-data/video-visual'].values
line('custom_values',
    string.format('%g',tonumber(custom_values.temperature) or -1),
    string.format('%.2f',tonumber(custom_values.detail) or -1),
    string.format('%.3f',tonumber(custom_values.denoise) or -1),
    string.format('%.2f',props['scale-antiring']),
    string.format('%g',props['deband-threshold']),
    string.format('%g',props['deband-iterations']),
    string.format('%g',props['deband-grain']))
messages['visual-reset']()
line('reset',string.format('%g',tonumber(props['user-data/video-visual'].values.temperature) or 0),
    tostring(props.deband),tostring(props.scale),tostring(props.cscale),
    string.format('%g',props['deband-threshold']),tostring(has_visual()))
messages['visual-set']('temperature','1200')
effect=props['user-data/video-visual'].effects or {}
line('invalid',string.format('%g',effect.temperature or 0),tostring(effect.active))
if events.shutdown then events.shutdown() end
