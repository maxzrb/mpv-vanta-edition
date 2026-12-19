-- 播放刷新率。沿用视界的候选顺序、模式家族与逐屏确认，退出时只还原本实例改过的屏幕。
local mp=require 'mp'
local msg=require 'mp.msg'
local utils=require 'mp.utils'
local function expand(path) return mp.command_native({'expand-path',path}) end
local function module(name) return dofile(expand('~~/script-modules/'..name..'.lua')) end
local rate=module('vision-refresh')
local win=module('display-rate')
local files=module('safe-file')
local path=expand('~~/files/display-rate.json')
local saved=files.read(path)
local all=saved and saved~='' and utils.parse_json(saved) or {}
if type(all)~='table' then all={} end
local owner,prompt,delay
local blocked={}
local loaded=false
local function save()
    local ok,err=files.write(path,utils.format_json(all))
    if not ok then msg.error(tostring(err));mp.osd_message('刷新率设置保存失败') end
end
local function current()
    local display=mp.get_property_native('user-data/display-color',{})
    if not display.identity or display.window_id~=mp.get_property_number('window-id') then return end
    local info=win.query(display.device)
    if not info then return end
    local key=display.identity
    if not all[key] then all[key]={mode='keep',scope='fullscreen'} end
    return info,key,all[key]
end
local function publish(info,prefs,reason)
    local modes={}
    if info then
        for hz in pairs(info.rates) do modes[#modes+1]=hz end
        table.sort(modes)
    end
    mp.set_property_native('user-data/display-rate',{hz=info and info.hz,modes=modes,
        settings=prefs or {},pending=prompt~=nil,reason=reason,owned=owner~=nil})
end
local function cancel()
    if not prompt then return end
    prompt.timer:kill();prompt=nil
    mp.remove_key_binding('rate-keep');mp.remove_key_binding('rate-revert')
    mp.osd_message('',0)
end
local function restore()
    cancel()
    if not owner then return true end
    local b=owner.before
    local now=win.query(b.device)
    if not now then return false end
    if now.hz==owner.hz and now.w==b.w and now.h==b.h and now.rotation==b.rotation and now.bits==b.bits then
        local ok,err=win.apply(now,b.hz)
        if not ok then msg.error('恢复刷新率失败 '..tostring(err));return false end
    end
    owner=nil
    return true
end
local function answer(keep)
    if not prompt then return end
    local p=prompt
    cancel()
    local info,key,prefs=current()
    if key~=p.key or not info or info.hz~=p.hz then restore();return end
    if keep then
        prefs.good=prefs.good or {};prefs.good[p.mode]=true
    else
        prefs.bad=prefs.bad or {};prefs.bad[p.mode]=true
        restore();info=win.query(info.device)
    end
    save();publish(info,prefs)
end
local function confirm(key,mode,hz)
    local until_time=mp.get_time()+12
    local function tick()
        local n=math.ceil(until_time-mp.get_time())
        if n<=0 then answer(false);return end
        mp.osd_message(rate.label(hz)..' Hz   确认画面正常？   Enter 保留   Esc 还原（'..n..' 秒）',1.2)
    end
    prompt={key=key,mode=mode,hz=hz,timer=mp.add_periodic_timer(1,tick)}
    mp.add_forced_key_binding('ENTER','rate-keep',function() answer(true) end)
    mp.add_forced_key_binding('ESC','rate-revert',function() answer(false) end)
    tick()
end
local function follow()
    local info,key,prefs=current()
    if not info then restore();publish(nil,nil);return end
    if owner and (owner.key~=key or owner.before.device~=info.device) then
        if not restore() then return end
    end
    if owner and (info.hz~=owner.hz or info.w~=owner.before.w or info.h~=owner.before.h) then
        cancel();owner=nil;blocked[key]=true
    end
    if not loaded or prefs.mode=='keep' or blocked[key] or mp.get_property_bool('window-minimized') or
        (prefs.scope~='always' and not mp.get_property_bool('fullscreen')) or
        not mp.get_property_native('video-params') or mp.get_property_bool('current-tracks/video/image') then
        if owner then restore();info=win.query(info.device) end
        publish(info,prefs);return
    end
    if prompt then return end
    local fps=mp.get_property_number('container-fps')
    if fps and fps>10 and fps<=30.5 and mp.get_property('deinterlace')~='no' and
        (mp.get_property_bool('video-frame-info/interlaced') or mp.get_property_bool('deinterlace-active')) then fps=fps*2 end
    local hz=tonumber(prefs.mode)
    if prefs.mode=='follow' then
        if not fps or fps<=0 then return end
        local direct,multiple=rate.candidates(fps,info.hz,prefs.compat)
        for _,list in ipairs({direct,multiple}) do
            for _,v in ipairs(list) do
                if info.rates[v] and rate.usable(prefs,nil,info.w,info.h,v) then hz=v;break end
            end
            if hz then break end
        end
    end
    if not hz or not info.rates[hz] or not info.rates[info.hz] then
        restore();publish(win.query(info.device),prefs,'无匹配模式');return
    end
    if hz~=info.hz then
        local ok,err=win.apply(info,hz)
        if not ok then blocked[key]=true;msg.warn(err);publish(info,prefs,err);return end
        local base=owner and owner.before or info
        owner={before=base,key=key,hz=hz}
        local mode=rate.key(info.w,info.h,hz)
        if hz==base.hz then owner=nil
        elseif not (prefs.good and prefs.good[mode]) then confirm(key,mode,hz) end
        info=win.query(info.device)
    end
    publish(info,prefs)
end
local function schedule()
    if delay then delay:kill() end
    delay=mp.add_timeout(.25,follow)
end
mp.register_script_message('set',function(field,value)
    local info,key,prefs=current()
    if not info then return end
    if prompt then answer(false) end
    if field=='mode' and (value=='keep' or value=='follow' or info.rates[tonumber(value)]) then prefs.mode=value
    elseif field=='scope' and (value=='always' or value=='fullscreen') then prefs.scope=value
    elseif field=='compat' then prefs.compat=value=='yes'
    elseif field=='exclude' and info.rates[tonumber(value)] then
        local which=tostring(rate.family(tonumber(value)))
        prefs.exclude=prefs.exclude or {};prefs.exclude[which]=not prefs.exclude[which]
    elseif field=='reset' then prefs.exclude=nil;prefs.bad=nil;prefs.good=nil
    else return end
    blocked[key]=nil;save();follow()
end)
mp.register_script_message('confirm',function(v) answer(v=='yes') end)
for _,name in ipairs({'user-data/display-color','fullscreen','window-minimized','container-fps','deinterlace','video-params/w'}) do
    mp.observe_property(name,'native',schedule)
end
mp.register_event('file-loaded',function() loaded=true;blocked={};schedule() end)
mp.register_event('playback-restart',schedule)
mp.register_event('end-file',function() loaded=false;restore();schedule() end)
mp.register_event('shutdown',restore)
