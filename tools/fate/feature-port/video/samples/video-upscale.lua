-- 自动超分、后端互斥、3D/TV-led/杜比保护与规则恢复 FATE 样例。
local cfg=(arg and arg[1]) or 'tmp/vanta-av/app/portable_config'
local work=(arg and arg[2]) or 'tmp/av10/video/fate/video-upscale'
os.remove(work..'/files/video-visual.json')
os.remove(work..'/files/upscale-rules.json')

local props={
    scale='ewa_lanczossharp',cscale='bilinear',dscale='catmull_rom',['scale-antiring']=0.5,
    ['sigmoid-upscaling']=true,deband=false,['deband-threshold']=48,
    ['deband-iterations']=1,['deband-grain']=16,interpolation=false,
    ['video-sync']='audio',vf={},['glsl-shaders']={},
    ['video-params']={w=1920,h=1080,gamma='bt.1886',colormatrix='bt.709',colorlevels='limited'},
    ['video-dec-params']={gamma='bt.1886',colormatrix='bt.709'},
    ['video-target-params']={gamma='gamma2.4'},['osd-dimensions']={w=3840,h=2160,ml=0,mr=0,mt=0,mb=0},
    ['current-tracks/video']={id=1,type='video'},['user-data/mvc-3d/state']={active=false},
    ['dovi-tunnel']=false,['inverse-tone-mapping']=false,['path']='',
    ['working-directory']='C:/media',['container-fps']=24,
    ['profile-list']={{name='Performance-Balanced'},{name='Performance-HighQuality'}},
    ['user-data/video-visual']={},['user-data/quality']={},
}
local messages,events,observers,timers,osd={},{},{},{},{}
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
function mp.get_property_bool(key,default)
    local value=props[key]
    if value==nil then return default end
    return value==true or value=='yes'
end
function mp.get_property_number(key,default)
    local value=props[key]
    return tonumber(value) or default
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
function mp.add_timeout(_,callback)
    local timer={kill=function() timer.cancelled=true end,callback=callback}
    timers[#timers+1]=timer
    return timer
end
function mp.register_script_message(name,callback) messages[name]=callback end
function mp.register_event(name,callback)
    events[name]=events[name] or {}
    events[name][#events[name]+1]=callback
end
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
local function fire_events(name)
    for _,callback in ipairs(events[name] or {}) do callback() end
end
local function run_timers()
    local pending=timers
    timers={}
    for _,timer in ipairs(pending) do if not timer.cancelled then timer.callback() end end
end
local function glsl_has(fragment)
    for _,path in ipairs(props['glsl-shaders'] or {}) do
        if tostring(path):find(fragment,1,true) then return true end
    end
    return false
end
local function vf_has(label)
    for _,filter in ipairs(props.vf or {}) do
        if filter.label==label and filter.enabled~=false then return true end
    end
    return false
end
local function quality_state() return props['user-data/quality'] or {} end
local function line(key,...)
    local values={...}
    io.write(key..'='..table.concat(values,' ')..'\n')
end

dofile(cfg..'/scripts/quality.lua')
local s=quality_state()
line('default_rules',tostring(s.rules.enabled),tostring(s.rules.mode),tostring(s.rules.base),
    tostring(glsl_has('CB1_NScale_')),tostring(vf_has('quality-upscale')))

messages['quality-select']('uai-dml')
messages['quality-select']('nscale')
s=quality_state()
line('script_to_shader',tostring(vf_has('quality-upscale')),tostring(glsl_has('CB1_NScale_')),
    tostring(s.active.upscale or 'nil'),tostring(s.active.shader or 'nil'))

messages['quality-select']('uai-dml')
s=quality_state()
line('shader_to_script',tostring(vf_has('quality-upscale')),tostring(glsl_has('CB1_NScale_')),
    tostring(s.active.upscale or 'nil'),tostring(s.active.shader or 'nil'))

props['user-data/mvc-3d/state']={active=true}
trigger('user-data/mvc-3d/state');run_timers()
line('script_three_d_pause',tostring(vf_has('quality-upscale')),tostring(quality_state().state))
props['user-data/mvc-3d/state']={active=false}
trigger('user-data/mvc-3d/state');run_timers()
line('script_three_d_resume',tostring(vf_has('quality-upscale')),
    tostring(quality_state().active.upscale or 'nil'))

messages['upscale-rule']('enabled','yes')
messages['upscale-rule']('mode','resolution')
messages['upscale-rule']('base','off')
messages['upscale-rule']('hd','nscale')
s=quality_state()
line('rule_respects_script',tostring(vf_has('quality-upscale')),tostring(glsl_has('CB1_NScale_')),
    tostring(s.active.shader or 'nil'))

messages['quality-select']('nscale')
props['user-data/mvc-3d/state']={active=true}
trigger('user-data/mvc-3d/state');run_timers()
line('three_d_pause',tostring(glsl_has('CB1_NScale_')),tostring(quality_state().state))
props['user-data/mvc-3d/state']={active=false}
trigger('user-data/mvc-3d/state');run_timers()
line('three_d_resume',tostring(glsl_has('CB1_NScale_')),tostring(quality_state().state))

props['dovi-tunnel']=true
trigger('dovi-tunnel');run_timers()
line('tunnel_pause',tostring(glsl_has('CB1_NScale_')),tostring(quality_state().state))
props['dovi-tunnel']=false
trigger('dovi-tunnel');run_timers()
line('tunnel_resume',tostring(glsl_has('CB1_NScale_')),tostring(quality_state().state))

props['current-tracks/video']={id=1,type='video',['dolby-vision-profile']=8}
trigger('current-tracks/video');run_timers()
line('profile_only_dv',tostring(glsl_has('CB1_NScale_')),tostring(quality_state().state))
props['current-tracks/video']={id=1,type='video'}
trigger('current-tracks/video');run_timers()
line('profile_cleared',tostring(glsl_has('CB1_NScale_')),tostring(quality_state().state))

messages['quality-reset']()
fire_events('start-file')
props.path='smb://server/share/anime/ep01.mkv'
messages['upscale-rule']('mode','folder')
messages['upscale-rule']('path','current')
messages['upscale-rule']('folder','nscale-fast')
s=quality_state()
line('network_folder',tostring(s.rules.path),tostring(glsl_has('CB1_NScale_Fast_1080p_SDR.glsl')),
    tostring(s.active.shader or 'nil'))

local f=assert(io.open(work..'/files/upscale-rules.json','wb'))
f:write('{"mode":"bad","base":"nscale"}');f:close()
dofile(cfg..'/scripts/quality.lua')
s=quality_state()
line('invalid_rules_sanitized',tostring(s.rules.mode),tostring(s.rules.base))
if events.shutdown then
    for _,callback in ipairs(events.shutdown) do callback() end
end
