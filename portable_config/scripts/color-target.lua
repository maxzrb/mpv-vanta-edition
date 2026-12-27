-- 自动匹配显示目标；手动覆盖在本次会话有效，恢复失败保留重试基线。
-- License: MIT
local mp = require 'mp'
local msg = require 'mp.msg'
local has_store, safe_file = pcall(dofile, mp.find_config_file('script-modules/safe-file.lua')
    or mp.command_native({'expand-path','~~/script-modules/safe-file.lua'}))
local utils = require 'mp.utils'
local options = require 'mp.options'
local o = {verify_timeout=3, hdr_backend='scrgb', hdr_peak=0, hdr_contrast='auto', pipeline='standard', native_3fp_sdr=true}
options.read_options(o,'color-target')
local keys={'icc-profile','icc-profile-auto','icc-intent','target-prim','target-trc','target-gamut',
    'target-peak','target-contrast','target-colorspace-hint','target-colorspace-hint-mode',
    'target-colorspace-hint-strict','d3d11-output-format','d3d11-output-csp',
    'hdr-reference-white','hdr-compute-peak','inverse-tone-mapping','hdr-contrast-recovery','treat-srgb-as-power22','libplacebo-opts'}
local can_preserve_sdr=mp.get_property_native('sdr-adjust-gamma')~=nil
if can_preserve_sdr then keys[#keys+1]='sdr-adjust-gamma' end
local has_3fp_sdr=mp.get_property_native('hq-3fp-sdr-peak')~=nil
if has_3fp_sdr then keys[#keys+1]='hq-3fp-sdr-peak' end
local has_3fp_color=mp.get_property_native('hq-3fp-color')~=nil
if has_3fp_color then keys[#keys+1]='hq-3fp-color' end
local has_tunnel=mp.get_property_native('dovi-tunnel')~=nil
if has_tunnel then keys[#keys+1]='dovi-tunnel';keys[#keys+1]='dovi-tunnel-gui-peak' end
local has_cb1=mp.get_property_native('cb1-hdr10')~=nil and mp.get_property_native('cb1-sdr')~=nil
if has_cb1 then keys[#keys+1]='cb1-hdr10';keys[#keys+1]='cb1-sdr' end
local has_cb1_white=has_cb1 and mp.get_property_native('cb1-sdr-white')~=nil
if has_cb1_white then keys[#keys+1]='cb1-sdr-white' end
local presets=dofile(mp.find_config_file('script-modules/vision-monitor-presets.lua') or
    utils.join_path(utils.split_path(debug.getinfo(1,'S').source:gsub('^@','')),'../script-modules/vision-monitor-presets.lua'))
local custom, source_kind, tuning_mode = {}, 'sdr', 'sdr'
local global_keys={'tone-mapping','gamut-mapping-mode','image-lut','target-lut','brightness','contrast','gamma','saturation','hue','dither-depth'}
for _,key in ipairs(global_keys) do keys[#keys+1]=key end
keys[#keys+1]='hdr-peak-percentile'
local baseline, owned, drift, observed = {},{},{},{}
local dynamic_hdr_tracks = {}
local playback_retry
local mode, requested, reason, status_text = '配置目标','auto','','可用'
local manual, writing, generation, timer = false,false,0,nil
local stopping = false
local output_rebuilding = false
local function OutputRebuilding(active)
    if output_rebuilding == active then return end
    output_rebuilding = active
    mp.set_property_native('user-data/color-output-rebuilding', active)
end
local Select, Publish
local preferences, legacy_peak_display = {},nil
local preference_path=mp.command_native({'expand-path','~~/files/color-target-preferences.json'})
local pipeline_path=mp.command_native({'expand-path','~~/files/color-pipeline-preferences.json'})
local pipeline_names={standard='标准',cb1='CB1 杜比视界',hq='HQ 高色准'}
local pipeline=pipeline_names[o.pipeline] and o.pipeline or 'standard'
local initial_stability=mp.get_property_native('cb1-stability')
local has_stability=has_cb1 and initial_stability~=nil
local stability_override=mp.get_property_bool('option-info/cb1-stability/set-from-commandline',false)
-- 启动参数只覆盖本次播放，保存其他调色项时仍沿用原来的防跳变偏好。
local saved_stability
if has_stability and not stability_override then saved_stability=initial_stability end
local cb1_target
local cb1 = {output='auto', white=100, peak=0, black=-1}
local function valid_cb1(key, value)
    if key == 'output' then return value == 'auto' or value == 'sdr' or value == 'hdr' end
    if type(value) ~= 'number' then return false end
    if key == 'white' then return value == 100 or value == 200 end
    if key == 'peak' then return value == 0 or value >= 100 and value <= 10000 and value % 1 == 0 end
    if key == 'black' then return value == -1 or value == 0 or value >= .001 and value <= 1 end
end
local function cb1_contrast(peak, automatic)
    if cb1.black == -1 then return automatic end
    if cb1.black == 0 then return 'inf' end
    return tostring(math.floor(peak / cb1.black + .5))
end
-- 启动时显式指定的表尺寸属于用户覆盖；保留诊断／高级命令行的可重复性。
local hq_sizes={}
local sdr_contrast=mp.get_property('target-contrast','auto')
local initial_gamut=mp.get_property_native('libplacebo-opts',{}) or {}
for _,key in ipairs({'lut3d_size_I','lut3d_size_C','lut3d_size_h'}) do hq_sizes[key]=initial_gamut[key] end
local pipeline_file=io.open(pipeline_path,'r')
if pipeline_file then
    local saved=utils.parse_json(pipeline_file:read('*a'));pipeline_file:close()
    if type(saved)=='table' then
        if pipeline_names[saved.pipeline] then pipeline=saved.pipeline
        else msg.error('色彩模式偏好格式错误，使用配置默认模式') end
        if type(saved.custom)=='table' and next(saved.custom) then custom=saved.custom end
        if type(saved.cb1) == 'table' then
            for key, value in pairs(saved.cb1) do
                if valid_cb1(key, value) then cb1[key] = value end
            end
        end
        if type(saved.stability)=='boolean' then saved_stability=saved.stability end
    else msg.error('色彩模式偏好格式错误，使用配置默认模式') end
end
if pipeline=='cb1' and not has_cb1 then pipeline='standard' end
if has_stability and not stability_override and saved_stability~=initial_stability then
    local ok,err=mp.set_property_native('cb1-stability',saved_stability)
    if not ok then msg.error('设置杜比视界防跳变失败，'..tostring(err)) end
end
local function SavePipeline()
    if not has_store then return false,tostring(safe_file) end
    return safe_file.write(pipeline_path,utils.format_json({
        pipeline=pipeline,stability=saved_stability,cb1=cb1,custom=custom}))
end
local f=io.open(preference_path,'r')
if f then
    local saved=utils.parse_json(f:read('*a'));f:close()
    if type(saved)=='table' and next(saved) then preferences=saved elseif type(saved)=='table' then preferences={} else msg.error('显示器偏好文件格式错误，使用当前会话基线') end
end
local function Display()
    local d=mp.get_property_native('user-data/display-info',{}) or {}
    return d,d['hdr-status']=='on',d['hdr-supported']==true or d['hdr-supported']=='true'
end
local startup_reader, startup_attempted, startup_color, startup_signature
local function SystemColor()
    local current=mp.get_property_native('user-data/display-color',{}) or {}
    local window_id=mp.get_property_number('window-id',0)
    if current.identity and (window_id==0 or not current.window_id or current.window_id==window_id) then return current end
    -- HQ 不能先按未知显示器创建 sRGB 窗口，等 ACM 信息到达又撤轨重建。
    -- 只在窗口尚未创建时预查，建立后仍使用窗口对应的实际显示状态。
    if not startup_attempted then
        startup_attempted=true
        local path=mp.find_config_file('script-modules/display-color-native.lua')
        if path then
            local ok,reader=pcall(dofile,path)
            if ok then startup_reader=reader else msg.warn('起播显示预查不可用：'..tostring(reader)) end
        end
    end
    if startup_reader then
        local fullscreen=mp.get_property_bool('fullscreen',false)
        local geometry=fullscreen and '' or mp.get_property('geometry','')
        local screen=mp.get_property_number(fullscreen and 'fs-screen' or 'screen',-1)
        local signature=window_id>0 and 'window|'..tostring(window_id) or geometry..'|'..tostring(screen)
        if signature~=startup_signature then
            -- window-id 可能先于显示检测脚本通知到达，不能把这段空档误判为 ACM 关闭。
            local ok,value
            if window_id>0 then ok,value=pcall(startup_reader.read,window_id)
            else ok,value=pcall(startup_reader.startup,geometry,screen) end
            startup_color=ok and value or nil
            startup_signature=startup_color and signature or nil
            if not ok then msg.warn('起播显示预查失败：'..tostring(value)) end
        end
    end
    return startup_color or current
end
local function IccContext()
    local c=SystemColor()
    if not c.identity then return nil end
    return c.identity..'|'..tostring(c.mode)..'|'..tostring(c.system_icc or '')
end
local function SystemSdrWhite()
    local white=tonumber(SystemColor().sdr_white_nits)
    -- EDID／驱动的最大亮度不是当前 SDR 参考白，不能在此互相替代。
    if white and white==white and white>=10 and white<=10000 then return white end
end
local function SdrWhiteForOutput()
    return math.floor((SystemSdrWhite() or 80)+.5)
end
-- 上游 3FP 的 HDR→SDR 映射目标默认采用 BT.2408 的 203 nit，与设备回报分离。
local default_sdr_mapping=203
-- SDR ACM 的 scRGB 输出按显示最大白 1.0 归一化。着色器按 sdr_white/80 输出，
-- 这里传 80 表示不附加整图增益，不代表面板物理白点只有 80 nit。
local scrgb_white=80
local sdr_mapping_min,sdr_mapping_max=1,500
local function ValidReferenceValue(value,low,high)
    if value=='auto' then return true end
    value=tonumber(value)
    low=low or 10;high=high or 10000
    return value~=nil and value>=low and value<=high
end
---返回当前实际输出方向。scRGB 既能承载 HDR，也能承载 SDR ACM。
---@param values table|nil
---@return 'hdr'|'sdr'
local function ReferenceKind(values)
    local v=values or {}
    if v.__reference_kind then return v.__reference_kind end
    local state=mp.get_property_native('user-data/color-target',{}) or {}
    local actual=state.actual_settings or {}
    local target=mp.get_property_native('video-target-params',{}) or {}
    local trc=v['target-trc'] or actual['target-trc'] or mp.get_property('target-trc')
    if trc=='auto' or trc==nil then trc=target.gamma end
    if v['cb1-sdr'] or (v['cb1-sdr']==nil and actual['cb1-sdr']) then return 'sdr' end
    if trc=='pq' then return 'hdr' end
    if trc=='scrgb' then
        if mode=='sdr-acm' or state.mode=='sdr-acm' then return 'sdr' end
        if mode=='hdr-scrgb' or state.mode=='hdr-scrgb' then return 'hdr' end
        -- 候选值优先：换片时实际目标仍可能是上一条 SDR/HDR 路线。
        local sdr_peak=v['hq-3fp-sdr-peak']
        if sdr_peak==nil then sdr_peak=actual['hq-3fp-sdr-peak'] end
        if sdr_peak~=nil then return tonumber(sdr_peak)>0 and 'sdr' or 'hdr' end
        -- 旧核心没有 SDR 标记时，用已发布会话模式区分同一 scRGB 传输。
        return SystemColor().mode=='hdr' and 'hdr' or 'sdr'
    end
    return 'sdr'
end
local function ReferenceProperty(kind,settings)
    if kind=='hdr' then return 'target-peak' end
    if settings['cb1-sdr'] and tonumber(settings['cb1-sdr-white']) then return 'cb1-sdr-white' end
    -- 3FP 的非零 SDR 目标只驱动 HDR→SDR 映射曲线。写进 hdr-reference-white
    -- 会在 scRGB 输出端再乘一次手动白位 / 80，造成整幅画面过曝。
    if (tonumber(settings['hq-3fp-sdr-peak']) or 0)>0 then
        return 'hq-3fp-sdr-peak'
    end
    return 'hdr-reference-white'
end
local function ReferenceLabel(kind,property)
    if kind=='hdr' then return 'HDR 输出峰值' end
    if property=='cb1-sdr-white' then return 'CB1 SDR 参考白' end
    if property=='hq-3fp-sdr-peak' then return 'HDR→SDR 映射白' end
    return 'SDR 参考白'
end
local function ReferenceRange(kind,property)
    if kind=='sdr' and property=='hq-3fp-sdr-peak' then
        return sdr_mapping_min,sdr_mapping_max
    end
    return 10,10000
end
local function ReferenceTargets(kind,settings,value)
    local property=ReferenceProperty(kind,settings)
    local marker='hq-3fp-sdr-peak'
    local targets={}
    if property~=marker then targets[1]={property=property,value=value} end
    if kind=='sdr' and (tonumber(settings[marker]) or 0)>0 then
        local fallback=property==marker and default_sdr_mapping or SdrWhiteForOutput()
        targets[#targets+1]={property=marker,value=value=='auto' and fallback or value}
    end
    return targets
end
local function ReferenceValue(kind,actual,target)
    local property=kind=='hdr' and 'target-peak' or 'hdr-reference-white'
    local current=tonumber(actual and actual[property]) or tonumber(mp.get_property_native(property))
    if kind=='hdr' then return current or tonumber(target and target['max-luma']) end
    if actual and actual['cb1-sdr'] and tonumber(actual['cb1-sdr-white']) then
        return tonumber(actual['cb1-sdr-white'])
    end
    local sdr_peak=tonumber(actual and actual['hq-3fp-sdr-peak'])
        or tonumber(mp.get_property_native('hq-3fp-sdr-peak'))
    if sdr_peak and sdr_peak>0 then return sdr_peak end
    return current or tonumber(target and target['max-luma'])
end
local function DisplayKey()
    local d=Display()
    if not d.uid or d.uid=='' then return nil end
    local suffix=SystemColor().mode=='wcg' and '|wcg' or ''
    return tostring(d.uid)..'|'..tostring(d['hdr-status'] or 'unknown')..suffix
end
local function Preference()
    local p=preferences[DisplayKey()]
    return type(p)=='table' and p or {}
end
local function SavePreference(key,value)
    if not has_store then return false,tostring(safe_file) end
    local id=DisplayKey()
    if not id then return false,'显示器身份未知，不能保存此显示器偏好' end
    local previous=preferences[id]
    local updated={}
    for k,v in pairs(Preference()) do updated[k]=v end
    updated[key]=value;preferences[id]=updated
    if key=='icc' then updated.icc_context=value and IccContext() or nil end
    local ok,err=safe_file.write(preference_path,utils.format_json(preferences))
    if not ok then preferences[id]=previous end
    return ok,err
end
-- 预设按屏幕，原有 ICC 与手动峰值仍按屏幕和系统模式分别保存。
local function Monitor()
    local d=Display()
    local id=SystemColor().identity or d.uid
    local key=id and id~='' and 'monitor|'..id or nil
    local entry=preferences[key] or {}
    return entry,key,presets.resolve(entry,{max=tonumber(d['max-luminance']),fall=tonumber(d['max-full-frame-luminance'])})
end
local function Peak()
    local d=Display(); local p=Preference()
    if tonumber(p.peak) and tonumber(p.peak)>0 then return tonumber(p.peak),'手动设置（当前显示模式）' end
    local id=DisplayKey()
    if not legacy_peak_display and id and tonumber(o.hdr_peak)>0 then legacy_peak_display=id end
    if id and id==legacy_peak_display and tonumber(o.hdr_peak)>0 then return tonumber(o.hdr_peak),'配置指定（仅绑定首次识别的显示器及模式）' end
    local _,_,profile=Monitor()
    if tonumber(profile.peak) then return tonumber(profile.peak),'显示器预设' end
    return tonumber(d['max-luminance']),'驱动／系统'
end
local function Cancel()
    generation=generation+1
    if timer then timer:kill();timer=nil end
end
local has_ffi,ffi=pcall(require,'ffi')
local SameNative
local function Same(a,b)
    if type(a)=='table' or type(b)=='table' then return SameNative(a,b) end
    if a==b then return true end
    if (a==false and b=='no') or (a=='no' and b==false)
        or (a==true and b=='yes') or (a=='yes' and b==true) then return true end
    -- mpv 数字选项有时以字符串返回。
    return tonumber(a)~=nil and tonumber(a)==tonumber(b)
end
SameNative=function(a,b)
    -- 未知像素比例等字段可能为 NaN；两个未知值相同，不应每帧重复发布状态。
    if type(a)=='number' and type(b)=='number' and a~=a and b~=b then return true end
    if type(a)~='table' or type(b)~='table' then return a==b end
    for key,value in pairs(a) do if not SameNative(value,b[key]) then return false end end
    for key in pairs(b) do if a[key]==nil then return false end end
    return true
end
local function Write(key,value)
    writing=true
    local ok,err=mp.set_property_native(key,value)
    writing=false
    return ok,err
end
local function Read(key)
    local value=mp.get_property_native(key)
    -- 自定义色域未指定时核心返回空串；空串不能写回该选项，auto 才是等价基线。
    if key=='target-gamut' and value=='' then return 'auto' end
    return value
end
local function OutputProfile(format,csp)
    local names={['auto|auto']='Color-Output-Auto',['auto|srgb']='Color-Output-SDR',['rgba16f|linear']='Color-Output-scRGB',
        ['rgb10_a2|pq']='Color-Output-PQ'}
    local name=names[tostring(format)..'|'..tostring(csp)]
    if not name then return nil end
    for _,profile in ipairs(mp.get_property_native('profile-list',{}) or {}) do
        if profile.name==name then return name end
    end
end
local function WriteOutput(format,csp)
    local profile=OutputProfile(format,csp)
    if not profile then return nil end
    writing=true
    local _,err=mp.command_native({'apply-profile',profile})
    writing=false
    local accepted=err==nil and Same(Read('d3d11-output-format'),format) and Same(Read('d3d11-output-csp'),csp)
    return accepted,err or (not accepted and '输出配置组未应用完整配对' or nil)
end
local function RestorePlayback(snapshot)
    local errors={}
    local ok,err=Write('vid',snapshot.vid)
    if not ok then errors[#errors+1]='恢复视频轨：'..tostring(err) end
    if snapshot.position and mp.get_property_native('seekable')~=false then
        local _,seek_err=mp.command_native({'seek',snapshot.position,'absolute+exact'})
        if seek_err then errors[#errors+1]='恢复播放位置：'..tostring(seek_err) end
    end
    ok,err=Write('pause',snapshot.paused)
    if not ok then errors[#errors+1]='恢复暂停：'..tostring(err) end
    return #errors==0,table.concat(errors,'\n')
end
local calibrate=dofile(utils.join_path(utils.split_path(debug.getinfo(1,'S').source:gsub('^@','')),'../script-modules/output-calibration.lua'))
local function Customize(v)
    local entry,_,profile=Monitor()
    if has_tunnel then v['dovi-tunnel-gui-peak']=custom['dovi-tunnel-gui-peak'] end
    if has_tunnel and custom.dv then
        v['dovi-tunnel']=custom.dv=='tv-led' and source_kind=='dv' and requested=='auto'
        if v['dovi-tunnel'] and mp.get_property('gpu-api')=='d3d11' then
            v['d3d11-output-format'],v['d3d11-output-csp']='rgba8','srgb'
            v['target-colorspace-hint']=false
        end
    end
    local desktop=SystemColor().mode=='hdr' or select(2,Display())
    local hdr=v.__reference_kind=='hdr'
    if v.__reference_kind==nil then
        hdr=v['target-trc']=='pq'
            or (v['target-trc']=='scrgb' and (tonumber(v['hq-3fp-sdr-peak']) or 0)<=0)
    end
    tuning_mode=hdr and (source_kind=='dv' and 'dv' or 'hdr') or (desktop and 'sdr_hdr' or 'sdr')
    if not hdr and source_kind~='sdr' and profile.percentile then
        v['hdr-peak-percentile'],v['hdr-contrast-recovery']=profile.percentile,profile.recovery
    end
    if hdr and profile.black=='0' and not v['cb1-hdr10'] then v['target-contrast']='inf' end
    if desktop and source_kind=='sdr' and not hdr and v['target-trc']~='scrgb' and not v['icc-profile-auto'] and v['icc-profile']=='' then
        -- Windows 在 HDR 桌面按 sRGB 解读 SDR 窗口。启用时明确编码为 sRGB，关闭时保留片源码值。
        v['target-trc']='srgb';v['target-prim']='bt.709';v['target-colorspace-hint']=false
        v['treat-srgb-as-power22']='no';v['hq-3fp-color']=nil
        v['sdr-adjust-gamma']=custom.desktop=='no' and 'no' or 'yes'
        if custom.desktop~='no' then v['target-contrast']=profile.contrast end
    end
    for _,key in ipairs(global_keys) do if custom[key]~=nil then v[key]=custom[key] end end
    -- HQ 直接读取源峰值或 RPU 亮度。自动档继承当前路线，避免再用直方图覆盖场景元数据。
    local peak_mode=custom['hdr-compute-peak']
    -- ACM 在首帧到来前就确定输出，片源类型这时仍可能显示为 SDR。
    local mapped_sdr=pipeline=='hq' and (tonumber(v['hq-3fp-sdr-peak']) or 0)>0
        and (v['image-lut'] or '')=='' and (v['target-lut'] or '')==''
    if peak_mode and not (mapped_sdr and peak_mode=='auto') then
        v['hdr-compute-peak']=peak_mode
    end
    if custom['target-colorspace-hint-mode'] then v['target-colorspace-hint-mode']=custom['target-colorspace-hint-mode'] end
    if hdr and source_kind=='sdr' and custom.sdr=='hdr' then v['inverse-tone-mapping']=true end
    if hdr and source_kind=='hdr' and custom.hdr=='source' then
        v['target-colorspace-hint-mode']='source';v['tone-mapping']='clip';v['gamut-mapping-mode']='clip'
        v['hdr-compute-peak']='no';v['target-peak']='auto'
    end
    local values=presets.values(entry,tuning_mode)
    local reference_kind=ReferenceKind(v)
    local reference_property=ReferenceProperty(reference_kind,v)
    local reference_min,reference_max=ReferenceRange(reference_kind,reference_property)
    local override=custom[reference_kind=='hdr' and 'hdr_peak' or 'sdr_white']
    -- CB1 的两档白位分别配对固定的伽马。通用映射白与 HDR 峰值留给原路线。
    if v['cb1-sdr'] then
        -- 有系统色彩管理时，CB1 参考档与窗口白位分别设置，不能覆盖 80 nit 交接基准。
        if not v['cb1-sdr-white'] then v['hdr-reference-white']=cb1.white end
    elseif not v['cb1-hdr10'] and ValidReferenceValue(override,reference_min,reference_max) then
        for _,target in ipairs(ReferenceTargets(reference_kind,v,override)) do
            v[target.property]=target.value
        end
    end
    return values
end
local function SameSetting(key,current,wanted)
    if Same(current,wanted) then return true end
    -- 这两个 OPT_FLOAT 选项在核心内只存单精度。按相同格式比较，
    -- 避免把 0.30 与其单精度回读值判为变化，同时保留相邻值之间的区别。
    if has_ffi and (key=='hdr-contrast-recovery' or key=='hdr-peak-percentile')
        and type(current)=='number' and type(wanted)=='number' then
        return current==tonumber(ffi.cast('float',wanted))
    end
    return false
end
local function Update(values)
    local tune=values and Customize(values)
    if playback_retry then
        local resumed,resume_err=RestorePlayback(playback_retry)
        if not resumed then return false,resume_err end
        playback_retry=nil
    end
    local changes,previous,restored={},{},{}
    for _,key in ipairs(keys) do
        local current=Read(key)
        if values and values[key]~=nil then
            if not SameSetting(key,current,values[key]) then changes[key]=values[key]; previous[key]=current end
        elseif owned[key]~=nil then
            if Same(current,owned[key]) then
                if not Same(current,baseline[key]) then changes[key]=baseline[key];previous[key]=current end
                restored[key]=true
            else baseline[key],owned[key]=nil,nil end
        end
    end
    local rebuild=changes['d3d11-output-format']~=nil or changes['d3d11-output-csp']~=nil
    local vid=rebuild and mp.get_property_native('vid')
    local suspend=vid and vid~='no' and mp.get_property_native('video-params')
    local paused,position
    if suspend and mp.get_property_native('seekable')==false then return false,'不可定位流无法安全重建输出；保留当前有效目标' end
    if suspend then
        paused=mp.get_property_native('pause')
        position=mp.get_property_native('time-pos')
        OutputRebuilding(true)
        local ok,err=Write('pause',true)
        if not ok then OutputRebuilding(false);return false,'保留暂停状态失败：'..tostring(err) end
        ok,err=Write('vid','no')
        if not ok then OutputRebuilding(false);Write('pause',paused);return false,'暂存视频轨失败：'..tostring(err) end
    end
    local applied,errors={},{}
    local paired=changes['d3d11-output-format']~=nil and changes['d3d11-output-csp']~=nil
        and OutputProfile(changes['d3d11-output-format'],changes['d3d11-output-csp'])~=nil
    if paired then
        -- 一个原生命令内设置完整配对，核心只重建一次 VO。
        local ok,err=WriteOutput(changes['d3d11-output-format'],changes['d3d11-output-csp'])
        if not ok then
            -- 配置组也可能部分应用失败，先回滚输出再恢复播放，不能丢掉恢复基线。
            local reverted=WriteOutput(previous['d3d11-output-format'],previous['d3d11-output-csp'])
            if not reverted then
                for _,key in ipairs({'d3d11-output-format','d3d11-output-csp'}) do
                    local restored,restore_err=Write(key,previous[key])
                    if not restored then
                        if baseline[key]==nil then baseline[key]=previous[key] end
                        owned[key]=Read(key)
                        err=tostring(err)..'\n回滚 '..key..'：'..tostring(restore_err)
                    end
                end
            end
            if suspend then
                playback_retry={vid=vid,paused=paused,position=position}
                local resumed,resume_err=RestorePlayback(playback_retry)
                if resumed then playback_retry=nil else err=tostring(err)..'\n'..resume_err end
            end
            return false,'输出过渡失败：'..tostring(err)
        end
        applied[#applied+1]='d3d11-output-format';applied[#applied+1]='d3d11-output-csp'
        if not values then
            for _,key in ipairs({'d3d11-output-format','d3d11-output-csp'}) do
                baseline[key],owned[key],restored[key]=nil,nil,nil
            end
        end
    end
    local function Rollback()
        local output_changed=false
        for _,item in ipairs(applied) do
            if item=='d3d11-output-format' or item=='d3d11-output-csp' then output_changed=true end
        end
        local restored_pair
        if output_changed and previous['d3d11-output-format'] and previous['d3d11-output-csp'] then
            restored_pair=WriteOutput(previous['d3d11-output-format'],previous['d3d11-output-csp'])
        end
        local function Revert(item)
            local reverted,revert_err=Write(item,previous[item])
            if not reverted then
                if baseline[item]==nil then baseline[item]=previous[item] end
                owned[item]=Read(item)
                errors[#errors+1]='回滚 '..item..'：'..tostring(revert_err)
            end
        end
        local defer_csp=false
        for index=#applied,1,-1 do
            local item=applied[index]
            if restored_pair and (item=='d3d11-output-format' or item=='d3d11-output-csp') then
                -- 完整配对已恢复。
            elseif item=='d3d11-output-csp' then defer_csp=true else Revert(item) end
        end
        if defer_csp then Revert('d3d11-output-csp') end
    end
    for _,key in ipairs(keys) do
        if changes[key]~=nil and not (paired and (key=='d3d11-output-format' or key=='d3d11-output-csp')) then
            local ok,err=Write(key,changes[key])
            if not ok then
                errors[#errors+1]=key..'：'..tostring(err)
                if values then
                    -- 应用是事务；恢复失败的字段仍保留原始基线，允许之后重试。
                    Rollback()
                    break
                end
            else
                applied[#applied+1]=key
                if not values then baseline[key],owned[key],restored[key]=nil,nil,nil end
            end
        end
    end
    if not values then
        for key in pairs(restored) do
            if changes[key]==nil then baseline[key],owned[key]=nil,nil end
        end
    end
    if suspend then
        local apply_failed=#errors>0
        playback_retry={vid=vid,paused=paused,position=position}
        local snapshot=playback_retry
        local function Resume()
            local ok,err=RestorePlayback(snapshot)
            if ok then playback_retry=nil else errors[#errors+1]=err end
        end
        Resume()
        if values and not apply_failed and #errors>0 then
            -- 重建、定位或暂停恢复失败都回滚整次目标切换，再恢复原播放链。
            Rollback()
            Resume()
        end
    end
    if values and #errors==0 then
        for key in pairs(restored) do baseline[key],owned[key]=nil,nil end
        for _,key in ipairs(keys) do
            if values[key]~=nil then
                if baseline[key]==nil then
                    if previous[key]~=nil then baseline[key]=previous[key] else baseline[key]=Read(key) end
                end
                owned[key]=Read(key); drift[key]=nil
            end
        end
    end
    if #errors==0 then calibrate(tune,values and values['target-trc'],tuning_mode) end
    return #errors==0,table.concat(errors,'\n')
end
local last_published
Publish=function(status)
    if status then status_text=status end
    local d,active,supported=Display();local peak,source=Peak()
    local actual,pending={},{}
    for _,key in ipairs(keys) do
        actual[key]=Read(key)
        if owned[key]~=nil then
            pending[#pending+1]=key
            if not Same(actual[key],owned[key]) then drift[key]=actual[key] end
        end
    end
    if playback_retry then pending[#pending+1]='视频轨／播放位置／暂停' end
    local target=mp.get_property_native('video-target-params',{}) or {}
    local cb1_mapping=cb1_target and target['cb1-mapping']==cb1_target
        and actual['cb1-'..cb1_target]==true and cb1_target or nil
    local stability_state
    if has_stability then stability_state=mp.get_property_native('cb1-stability') end
    local entry,key,profile=Monitor()
    local tunnel=actual['dovi-tunnel'] and (target['cb1-mapping']=='tv-led' and '直出中' or source_kind=='dv' and '播放器映射' or '待机') or '关闭'
    local reference_kind=ReferenceKind(actual)
    local reference_property=ReferenceProperty(reference_kind,actual)
    local reference_value=ReferenceValue(reference_kind,actual,target) or tonumber(peak) or 0
    local reference_min,reference_max=ReferenceRange(reference_kind,reference_property)
    local reference_override=custom[reference_kind=='hdr' and 'hdr_peak' or 'sdr_white'] or 'auto'
    if cb1_target=='sdr' then
        reference_override=cb1.white
        reference_min,reference_max=100,200
    elseif cb1_target=='hdr10' then
        reference_override=cb1.peak>0 and cb1.peak or 'auto'
        reference_min=100
    end
    if not ValidReferenceValue(reference_override,reference_min,reference_max) then reference_override='auto' end
    local payload={tunnel=tunnel,custom=custom,preset=profile.preset,monitor_key=key,signal=source_kind,tuning_mode=tuning_mode,
        tune=presets.values(entry,tuning_mode),icc=Preference().icc,
        pipeline=pipeline,pipeline_name=pipeline_names[pipeline],
        cb1_available=has_cb1,cb1_target=cb1_target,cb1_mapping=cb1_mapping,
        cb1_stability=stability_state,cb1_options={output=cb1.output,white=cb1.white,peak=cb1.peak,black=cb1.black},
        mode=mode,requested=requested,status=status_text,reason=reason,manual=manual,
        display=d.name or '未知',display_id=d.uid or '未知',hdr_active=active,hdr_supported=supported,
        hdr_status=d['hdr-status'] or '未知',reported_bits=d['bit-depth'] or '未知',
        peak=peak,peak_source=peak and source or '未知',reference_white=actual['hdr-reference-white'],
        system_color=SystemColor(),
        sdr_reference_source=SystemSdrWhite() and '系统 SDR 参考白' or '系统 SDR 参考白未知，回退 80 nits',
        display_color_owner=mode=='standard' and '继承的自动输出' or SystemColor().mode=='wcg' and 'Windows ACM' or '播放器目标／显式 ICC',
        actual_settings=actual,external_overrides=drift,restore_pending=pending,
        actual_target=target,
        reference_control={kind=reference_kind,property=reference_property,cb1=cb1_target,
            value=reference_value,override=reference_override,
            minimum=reference_min,maximum=reference_max,
            label=ReferenceLabel(reference_kind,reference_property)},
        swapchain=target.pixelformat or '未知',
        intermediate='gpu-next 自动选择；实际纹理格式见日志',
    }
    -- user-data 写入会通知父节点观察者；相同状态不再次广播，避免反馈循环。
    if SameNative(payload,last_published) then return end
    local ok,err=mp.set_property_native('user-data/color-target',payload)
    if ok then last_published=payload else msg.error('发布色彩状态失败：'..tostring(err)) end
end
local function GamutOptions(dense)
    -- 保留用户的其他 libplacebo 选项；仅切换本模式负责的三个采样维度。
    local values={}
    for key,value in pairs(mp.get_property_native('libplacebo-opts',{}) or {}) do values[key]=value end
    dense=dense or pipeline=='hq'
    values.lut3d_size_I=dense and (hq_sizes.lut3d_size_I or '96') or '48'
    values.lut3d_size_C=dense and (hq_sizes.lut3d_size_C or '64') or '32'
    values.lut3d_size_h=dense and (hq_sizes.lut3d_size_h or '256') or '256'
    return values
end
local function BackendValues(v)
    if has_cb1 then v['cb1-hdr10'],v['cb1-sdr']=false,false end
    if mp.get_property('gpu-api')~='d3d11' then
        -- D3D11 输出选项在 Vulkan 无效，写入仍可能重建 VO／设备，不能参与其事务。
        v['d3d11-output-format'],v['d3d11-output-csp']=nil,nil
    end
    return v
end
local function Native3fpColor()
    local api=mp.get_property('gpu-api')
    return has_3fp_color and o.native_3fp_sdr and mp.get_property('vo')=='gpu-next'
        and (api=='d3d11' or api=='vulkan')
end
local function VideoColor()
    return mp.get_property_native('video-params',{}) or {}
end
local dolby_profile_key='current-tracks/video/dolby-vision-profile'
local function DolbyProfile()
    return mp.get_property_number(dolby_profile_key)
end
local function WideGamut(source)
    return source.primaries=='bt.2020' or source.primaries=='display-p3' or source.primaries=='dci-p3'
end
local function HdrTransfer(source)
    return source.gamma=='pq' or source.gamma=='hlg' or source.gamma=='scrgb'
        or source.colormatrix=='dolbyvision'
end
local function WantsScRgb(source)
    return HdrTransfer(source) or WideGamut(source) or (source['component-depth'] or 0)>8
end
local function StandardValues()
    -- 原整合包的 gamma2.2 是注释项；有效目标是 auto，不能误恢复为强制 2.2。
    return BackendValues({['icc-profile']='',['icc-profile-auto']=false,['icc-intent']=1,
        ['target-prim']='auto',['target-trc']='auto',['target-gamut']='auto',['target-peak']='auto',['target-contrast']='auto',
        ['target-colorspace-hint']='auto',['target-colorspace-hint-mode']='target',['target-colorspace-hint-strict']=true,
        ['d3d11-output-format']='auto',['d3d11-output-csp']='auto',['hdr-reference-white']='auto',
        ['hdr-compute-peak']='auto',
        ['inverse-tone-mapping']=false,['hdr-contrast-recovery']=.30,['treat-srgb-as-power22']='auto',
        ['dither-depth']='auto',['libplacebo-opts']=GamutOptions()})
end
local function SdrValues(icc,dense)
    local v=BackendValues({['icc-profile']='',['icc-profile-auto']=icc==true,['icc-intent']=1,
        ['target-prim']='bt.709',['target-trc']='srgb',['target-gamut']='auto',['target-peak']='auto',['target-contrast']='auto',
        ['target-colorspace-hint']=false,['target-colorspace-hint-mode']='target',['target-colorspace-hint-strict']=true,
        ['d3d11-output-format']='auto',['d3d11-output-csp']='srgb',['hdr-reference-white']='auto',
        -- HQ 使用片源元数据，不从逐帧统计额外推导全图曝光。
        ['hdr-compute-peak']='no',
        ['inverse-tone-mapping']=false,['hdr-contrast-recovery']=0,['treat-srgb-as-power22']='no',
        ['dither-depth']='auto',['libplacebo-opts']=GamutOptions(dense)})
    -- 0 明确标记真实 HDR 目标；SDR ACM 路线会再写入非零参考白。
    if has_3fp_sdr then v['hq-3fp-sdr-peak']=0 end
    return v
end
local function HdrValues(backend,peak,contrast,dense)
    local v=SdrValues(false,dense)
    v.__reference_kind='hdr'
    v['target-prim']=backend=='scrgb' and 'bt.709' or 'bt.2020'
    v['target-trc']=backend=='scrgb' and 'scrgb' or 'pq'
    v['target-peak'],v['target-contrast']=peak,contrast
    v['target-colorspace-hint']=true
    v['d3d11-output-format']=backend=='scrgb' and 'rgba16f' or 'rgb10_a2'
    v['d3d11-output-csp']=backend=='scrgb' and 'linear' or 'pq'
    if backend=='scrgb' then
        -- 浮点输出不提前量化到物理连接位深；最终量化由 Windows／驱动处理。
        v['dither-depth']='no'
        local source=VideoColor()
        if Native3fpColor() then
            v['hq-3fp-color']=DolbyProfile()~=5
            v['hdr-reference-white']=SdrWhiteForOutput()
            v['d3d11-output-format'],v['d3d11-output-csp']='auto','auto'
        end
        if source.primaries=='bt.709' or source.primaries=='bt.2020' or source.primaries=='display-p3' or source.primaries=='dci-p3' then
            -- HDR scRGB 同样交给系统做终端色域映射，保留 709 源色域。
            v['target-gamut']=source.primaries
        end
    end
    return BackendValues(v)
end
local function PreserveSdrCodes(icc)
    if icc or (SystemColor().mode=='hdr' and not Native3fpColor()) then return false end
    local source=VideoColor()
    -- 核心将 BT.709 传递标记以 BT.1886 表示。普通 709 SDR 沿用 3FP 的码值直通约定。
    return source.gamma=='bt.1886' and source.primaries=='bt.709' and source.colormatrix=='bt.709'
end
local function HasDynamicHdr(source)
    return source['scene-max-r']~=nil or source['scene-max-g']~=nil or source['scene-max-b']~=nil
        or source['scene-avg']~=nil or source['max-pq-y']~=nil or source['avg-pq-y']~=nil
end
local function UseSdrMappingWhite(icc)
    local native=Native3fpColor()
    if not has_3fp_sdr or not o.native_3fp_sdr or icc or (not native and SystemColor().mode=='hdr')
        or mp.get_property('vo')~='gpu-next' then return false end
    local source=VideoColor()
    if source.gamma~='pq' and source.gamma~='hlg' then return false end
    if not native and (source.primaries~='bt.2020' or source.colormatrix=='dolbyvision'
        or HasDynamicHdr(source) or dynamic_hdr_tracks[mp.get_property_number('vid',0)]) then return false end
    local profile=DolbyProfile()
    -- P5 不能当普通 HDR 基层走 3FP。仅已带有重建矩阵的帧可把映射白交给杜比渲染。
    if profile and (not native or (profile==5 and source.colormatrix~='dolbyvision')) then return false end
    return true
end
local function Sdr(failure,icc,use_mapping_white)
    local v=SdrValues(icc==true)
    v.__reference_kind='sdr'
    local preserve=PreserveSdrCodes(icc)
    local native=not icc and Native3fpColor()
    local native_sdr=native and DolbyProfile()~=5 and (not preserve or SystemColor().mode=='hdr'
        or (VideoColor()['component-depth'] or 0)>8)
    if not icc and (native or SystemColor().mode~='hdr') and v['d3d11-output-csp'] then
        -- SDR 桌面由交换链自动协商位深；颜色目标仍由各自的路线指定。
        v['d3d11-output-csp']='auto'
    end
    if preserve and not native_sdr then
        if SystemColor().mode~='hdr' then v['target-trc']='auto' end
        if can_preserve_sdr then v['sdr-adjust-gamma']='no' end
        -- 普通 SDR 与标准模式使用同一交换链协商，让核心按桌面能力选 8／10 位。
        v['target-colorspace-hint']='auto'
    end
    if native_sdr then
        v['hq-3fp-color']=true
        v['hdr-reference-white']=SdrWhiteForOutput()
        v['dither-depth']='no'
        v['target-colorspace-hint']=true
        -- 首帧及滤镜重建时容器可能只报告尺寸。预置映射白，让核心从真实帧决定是否使用，
        -- 避免同一条 PQ／HLG 轨道先走普通映射，再切到 3FP。普通 SDR 不使用这个峰值。
        local gamma=VideoColor().gamma
        if pipeline=='hq' and has_3fp_sdr and (not gamma or gamma=='unknown' or gamma=='auto')
            and SystemColor().mode~='hdr' and not select(2,Display()) then
            v['hq-3fp-sdr-peak']=default_sdr_mapping
        end
    end
    if use_mapping_white then
        v['hq-3fp-sdr-peak']=default_sdr_mapping
        v['hdr-reference-white']=SdrWhiteForOutput()
        if source_kind=='dv' and VideoColor().colormatrix=='dolbyvision' then
            v['target-contrast']=sdr_contrast=='auto' and 'inf' or sdr_contrast
        end
        v['target-colorspace-hint']=true
        -- 3FP 在 SDR 链尾按交换链精度直接量化。
        v['dither-depth']='no'
    end
    if type(icc)=='string' then v['icc-profile']=icc end
    local ok,err=Update(v)
    reason=failure or ''
    if preserve and reason=='' then
        -- HDR 桌面可能已在 Customize 中改用 sRGB 校正，提示跟随最终设置。
        reason=v['sdr-adjust-gamma']=='yes' and 'HDR 桌面，按 sRGB 校正 SDR 暗部' or '普通 Rec.709 SDR，保留视频码值'
    end
    if use_mapping_white and reason=='' then
        if VideoColor().colormatrix=='dolbyvision' then
            reason='杜比视界转 SDR，保留 RPU 重建并按映射白输出'
        else
            reason=native and '3FP HDR→SDR，按片源曲线与峰值映射' or '3FP 静态 HDR→SDR，按 SDR 峰值映射'
        end
    end
    if ok then mode=icc and 'icc' or 'sdr';Publish('可用')
    else reason=(reason~='' and reason..'\n' or '')..err;Publish('失败');msg.error(reason) end
    return ok
end
local function VerifySdrAcm(fallback)
    mode='准备 SDR ACM 输出';Publish('准备中')
    local token,started=generation,mp.get_time()
    local refreshed=false
    local function Check()
        if token~=generation then return end
        if SystemColor().mode~='wcg' then timer=nil;fallback('SDR ACM 状态已改变，恢复 SDR 基线');return end
        -- 网络续播定位、缓存期间仍可能读到启动页或上一帧的交换链，等新帧可用再验证。
        if mp.get_property_bool('seeking',false) or mp.get_property_bool('paused-for-cache',false) then
            started=nil
            timer=mp.add_timeout(.2,Check)
            return
        end
        started=started or mp.get_time()
        local p=mp.get_property_native('video-target-params',{}) or {}
        if p.gamma=='scrgb' and p.pixelformat=='rgba16hf' and p.primaries=='bt.709' then
            timer=nil;mode='sdr-acm';Publish('可用')
        elseif not refreshed and mp.get_property_native('pause') and mp.get_property_native('seekable') then
            -- 暂停换片可能只呈现过旧目标的首帧；按当前 PTS 重画一次再判断协商结果。
            refreshed=true
            local pos=mp.get_property_number('time-pos')
            if pos then mp.command_native({'seek',pos,'absolute+exact'}) end
            timer=mp.add_timeout(.2,Check)
        elseif mp.get_time()-started>=math.max(1,tonumber(o.verify_timeout) or 3) then
            timer=nil;fallback('SDR ACM 浮点输出未协商成功，使用 SDR sRGB 兼容输出')
        else timer=mp.add_timeout(.2,Check) end
    end
    timer=mp.add_timeout(.2,Check)
    return true
end
local function SdrManaged(failure,icc)
    local api=mp.get_property('gpu-api')
    -- ACM 始终由系统执行显示校色。保留用户选择，不能让未使用的 ICC 禁用 HQ 映射，
    -- 即使浮点协商失败退回 sRGB 窗口，也不能叠加播放器的显示配置文件。
    local managed=SystemColor().mode=='wcg'
    local system_icc=managed and icc
    if managed then icc=nil end
    local use_mapping_white=UseSdrMappingWhite(icc)
    local native=not icc and Native3fpColor()
    local preserve=PreserveSdrCodes(icc)
    local source=VideoColor()
    local use_acm=managed and (api=='d3d11' or api=='vulkan')
        and (not preserve or (native and (source['component-depth'] or 0)>8))
    if not use_acm or (use_mapping_white and not native) then
        return Sdr(failure,icc,use_mapping_white)
    end
    -- SDR ACM 的线性 1.0 是显示参考白；亮度元数据交由核心与系统协商。
    -- 不能将驱动报告的面板标称峰值直接填入 scRGB，否则会改变白色的编码幅度。
    local v=SdrValues(false)
    v.__reference_kind='sdr'
    v['target-prim'],v['target-trc']='bt.709','scrgb'
    -- 系统白位保留为旧核心的参考白，原生 3FP 的 SDR ACM 输出则按显示最大白归一化。
    -- 固定按 scRGB 的 80 基准交接，不能把接口回报直接变成整幅画面的放大倍数。
    local reference_white=SdrWhiteForOutput()
    v['target-peak'],v['hdr-reference-white']=reference_white,reference_white
    if native and (DolbyProfile()~=5 or source.colormatrix=='dolbyvision') then
        v['hq-3fp-color']=DolbyProfile()~=5
        v['target-peak']=scrgb_white
        v['hdr-reference-white']=scrgb_white
        -- 映射目标采用上游 3FP 默认值；输出仍归一化到显示最大白 1.0。
        v['hq-3fp-sdr-peak']=default_sdr_mapping
    end
    -- 此处是交给系统的标准工作色彩空间，不再次做物理面板黑位补偿。
    v['target-contrast']='inf'
    if api=='d3d11' then
        -- gpu-next 通过色彩提示协商 scRGB，换片时复用现有窗口与视频轨。
        v['d3d11-output-format'],v['d3d11-output-csp']='auto','auto'
    else
        -- Vulkan 通过色彩提示协商 FP16/scRGB；不写无效的 D3D11 选项，避免重建 VO。
        v['d3d11-output-format'],v['d3d11-output-csp']=nil,nil
    end
    v['target-colorspace-hint']=true
    v['dither-depth']='no'
    local primaries=source.primaries
    if primaries=='bt.709' or primaries=='bt.2020' or primaries=='display-p3' or primaries=='dci-p3' then
        -- scRGB 保留源色域，终端校色交给 Windows；709 也不能先按显示器色域重复映射。
        v['target-gamut']=primaries
    end
    local ok,err=Update(v)
    reason=failure or ''
    if system_icc then reason='Windows ACM 已启用，显示 ICC 由系统管理' end
    if not ok then reason=err;Publish('失败');msg.error(err);return false end
    return VerifySdrAcm(function(why) Sdr(why,icc,use_mapping_white) end)
end
local function TrustedICC()
    local p=Preference()
    if p.icc_context and p.icc_context~=IccContext() then
        return nil,'显示模式或配置文件已更改，请重新选择 ICC'
    end
    return p.icc
end
local function Cb1Sdr(failure,force_srgb)
    local v=SdrValues(false,true)
    local desktop=SystemColor().mode
    local tunnel=has_tunnel and custom.dv=='tv-led' and requested=='auto'
    local managed=has_cb1_white and not tunnel and (desktop=='wcg' or desktop=='hdr')
    local acm=managed and desktop=='wcg' and not force_srgb
    v.__reference_kind='sdr'
    v['cb1-hdr10'],v['cb1-sdr']=false,true
    v['target-contrast']=cb1_contrast(cb1.white,sdr_contrast)
    if managed then
        -- 参考档决定曲线和 L2 伽马。系统按交换链标签解释像素，不能直接把 Gamma 2.4 当作 sRGB。
        v['cb1-sdr-white']=tostring(cb1.white)
        v['hdr-reference-white']=acm and scrgb_white or SdrWhiteForOutput()
        if acm then
            v['target-trc'],v['target-peak']='scrgb',scrgb_white
            v['target-colorspace-hint'],v['d3d11-output-csp']=true,'auto'
            v['dither-depth']='no'
        end
    else
        v['target-trc'],v['target-peak']=cb1.white==200 and 'gamma2.2' or 'gamma2.4',cb1.white
        if desktop~='hdr' then v['d3d11-output-csp']='auto' end
    end
    local ok,err=Update(v)
    reason=failure or ''
    if not ok then reason=err;Publish('失败');msg.error(err);return false end
    cb1_target='sdr'
    if acm then return VerifySdrAcm(function(why) Cb1Sdr(why,true) end) end
    mode='sdr';Publish('可用')
    return true
end
local function Verify(backend,peak,contrast)
    local token,started=generation,mp.get_time()
    local function FallBack(why)
        timer=nil
        if cb1_target=='hdr10' then Cb1Sdr(why) else SdrManaged(why) end
    end
    local function Check()
        if token~=generation then return end
        local _,active,supported=Display()
        if not active or not supported then FallBack('HDR 能力或桌面状态已改变，使用 SDR 输出');return end
        local p=mp.get_property_native('video-target-params',{}) or {}
        local accepted=backend=='scrgb' and p.gamma=='scrgb' and p.pixelformat=='rgba16hf' and p.primaries=='bt.709'
            or backend=='pq' and p.gamma=='pq' and p.pixelformat=='rgb10a2' and p.primaries=='bt.2020'
        if accepted then timer=nil;mode='hdr-'..backend;Publish('HDR 输出已启用')
        elseif mp.get_time()-started>=math.max(1,tonumber(o.verify_timeout) or 3) then
            if Native3fpColor() and backend=='scrgb' then
                timer=nil;SdrManaged('FP16 未协商成功，回落 SDR 输出')
            elseif backend=='scrgb' then
                reason='FP16 未协商成功，尝试 PQ 兼容输出'
                local ok,err=Update(HdrValues('pq',peak,contrast))
                if ok then Verify('pq',peak,contrast) else timer=nil;Sdr('PQ 应用失败：'..err) end
            else FallBack('HDR 输出验证超时，使用 SDR 输出') end
        else timer=mp.add_timeout(.2,Check) end
    end
    timer=mp.add_timeout(.2,Check)
end
local function SelectCb1(choice)
    if choice=='auto' then choice=cb1.output end
    local eligible=mp.get_property('vo')=='gpu-next' and mp.get_property('gpu-api')=='d3d11'
    if not eligible or not (DolbyProfile() or VideoColor().colormatrix=='dolbyvision') then
        local ok,err=Update(StandardValues())
        if ok then
            cb1_target=nil;mode='standard'
            reason=eligible and '等待杜比视界片源' or 'CB1 当前需要 gpu-next 和 D3D11'
            Publish('待机')
        else reason=err;Publish('失败');msg.error(err) end
        return ok
    end

    local d,active,supported=Display()
    if choice=='sdr' or not active or not supported then
        return Cb1Sdr(choice=='hdr' and 'Windows HDR 未启用或显示能力未知，使用 SDR 输出' or nil)
    end
    local peak=cb1.peak>0 and cb1.peak or Peak()
    if not peak or not (peak>=80 and peak<=10000) then
        peak=1000
        reason='显示器峰值未知，CB1 HDR10 使用 1000 nit 参考目标'
    end
    local contrast=o.hdr_contrast
    local minimum=tonumber(d['min-luminance'])
    local ratio=minimum and minimum>0 and peak/minimum
    if contrast=='auto' then contrast=tostring(ratio and ratio>=10 and ratio<=1000000 and ratio or peak/.005) end
    contrast=cb1_contrast(peak,contrast)
    local v=HdrValues('pq',peak,contrast,true)
    v['cb1-hdr10'],v['cb1-sdr']=true,false
    local ok,err=Update(v)
    if not ok then reason=err;Publish('失败');msg.error(err);return false end
    cb1_target='hdr10';mode='准备 HDR 输出';Publish('准备中');Verify('pq',peak,contrast)
    return true
end
Select=function(choice,origin)
    if stopping then return false end
    if choice~='auto' and choice~='sdr' and choice~='icc' and choice~='hdr' and choice~='restore' then return end
    if (origin=='internal' or origin=='legacy') and manual or origin=='display' and next(drift) then Publish();return end
    if origin~='internal' and origin~='legacy' and origin~='display' then
        manual=choice~='auto';requested=choice;drift={}
    end
    Cancel();reason=''
    if choice=='restore' then
        local ok,err=Update()
        if ok then mode='原目标';drift={};cb1_target=nil else reason=err;msg.error(err) end
        Publish(ok and '可用' or '失败');return ok
    end
    local video=VideoColor()
    source_kind=(DolbyProfile() or video.colormatrix=='dolbyvision') and 'dv' or HdrTransfer(video) and 'hdr' or 'sdr'
    local route=choice=='auto' and custom[source_kind] or 'auto'
    local tunnel=route=='tv-led' and has_tunnel
    if tunnel then route='sdr' end
    if route~='auto' then choice=route=='source' and 'hdr' or route end
    local engine=source_kind=='dv' and custom.dvmap or 'auto'
    local use_cb1=choice~='icc' and (engine=='cb1' or (engine=='auto' and pipeline=='cb1'))
    -- HQ 独立指定 CB1 时，当前后端若不能用 CB1，仍应保留 HQ 的映射白和输出精度。
    if use_cb1 and pipeline=='hq' and (not has_cb1 or mp.get_property('vo')~='gpu-next'
        or mp.get_property('gpu-api')~='d3d11') then
        use_cb1=false
        reason='当前后端无法使用 CB1，保留 HQ 映射'
    end
    if tunnel then
        if use_cb1 then return Cb1Sdr('') end
        cb1_target=nil
        return Sdr('')
    end
    if use_cb1 and (source_kind=='dv' or route=='auto') then return SelectCb1(choice) end
    cb1_target=nil
    if pipeline=='standard' and route=='auto' and engine=='auto' and not Monitor().preset and not (source_kind=='sdr' and select(2,Display())) then
        local ok,err=Update(StandardValues())
        if ok then mode='standard';Publish('可用')
        else reason=err;Publish('失败');msg.error(err) end
        return ok
    end
    local d,active,supported=Display();local peak=Peak()
    local native=Native3fpColor()
    local display_depth=tonumber(d['bit-depth']) or tonumber(SystemColor().bits)
    if native and (not display_depth or display_depth<10) then supported=false end
    local wanted_hdr=route=='hdr' or not native or o.hdr_backend=='pq' or WantsScRgb(VideoColor())
    if choice=='auto' then
        if source_kind=='sdr' and active then choice='sdr'
        elseif active and supported and wanted_hdr then choice='hdr'
        else
            choice='sdr'
            if not d.uid or d['hdr-status']==nil or d['hdr-supported']==nil then reason='显示器身份／HDR 能力或状态未知，使用 SDR sRGB 基线' end
        end
    end
    if choice=='hdr' then
        if native then
            if not peak or peak<=0 then peak=tonumber(d['max-full-frame-luminance']) or 0 end
            peak=math.max(80,math.min(10000,peak>0 and peak or 1000))
        end
        if not active or not supported or not wanted_hdr or (not native and
            (not peak or peak<=203 or mp.get_property('gpu-api')~='d3d11')) then
            local why=not active and 'Windows HDR 未开启或状态未知' or not supported and '显示器 HDR 能力未知'
                or not wanted_hdr and '普通 8 位 SDR 使用 SDR 输出'
                or (not peak or peak<=203) and '未取得可用的 HDR 峰值，可在此显示器的设置中输入实测值'
                or '当前 HDR 输出路线需要 D3D11'
            return SdrManaged(why..'，使用 SDR 基线')
        end
        local backend=(route=='source' or o.hdr_backend=='pq') and 'pq' or 'scrgb'
        local contrast=o.hdr_contrast;local minimum=tonumber(d['min-luminance'])
        if contrast=='auto' and backend=='scrgb' then
            -- scRGB 是交给系统的工作空间；保留绝对亮度，不按未实测面板黑位抬黑。
            contrast='inf'
        elseif contrast=='auto' and minimum and minimum>0 then
            local ratio=peak/minimum
            if ratio>=10 and ratio<=1000000 then contrast=tostring(ratio) end
        end
        -- 同一有效目标只更新发生变化的选项，不撤轨重建。
        if mode=='hdr-pq' and origin=='internal' then backend='pq' end
        local ok,err=Update(HdrValues(backend,peak,contrast))
        if not ok then reason='应用失败：'..err;Publish('失败');msg.error(reason);return false end
        mode='准备 HDR 输出';Publish('准备中');Verify(backend,peak,contrast)
        return true
    else
        local icc
        if choice=='icc' or requested=='auto' then
            local why
            icc,why=TrustedICC()
            reason=why or (choice=='icc' and not icc and '当前显示器未选择 ICC，使用 SDR 输出' or reason)
        end
        return SdrManaged(reason,icc)
    end
end
local function CopyCustom()
    local copy={}
    for key,value in pairs(custom) do copy[key]=value end
    return copy
end
local function SetPipeline(value,explicit)
    if not pipeline_names[value] then return end
    if value=='cb1' and not has_cb1 then
        mp.osd_message('CB1 不可用',4)
        return false
    end
    local previous,previous_manual,previous_requested,previous_drift,previous_cb1=
        pipeline,manual,requested,drift,cb1_target
    local previous_custom=custom
    -- 显式重选主模式时，冲突的杜比引擎改为跟随模式。显示器变化和自动选路保留固定引擎。
    if explicit and ((value=='cb1' and custom.dvmap=='mpv') or (value~='cb1' and custom.dvmap=='cb1')) then
        custom=CopyCustom()
        custom.dvmap='auto'
    end
    pipeline=value
    -- 主模式切换是主动重选；清除本次会话目标覆盖，交给统一事务重建输出。
    if not Select('auto') then
        pipeline,manual,requested,drift,cb1_target=previous,previous_manual,previous_requested,previous_drift,previous_cb1
        custom=previous_custom
        Publish()
        mp.osd_message('色彩模式切换失败：'..reason,4)
        return false
    end
    local ok,err=SavePipeline()
    if not ok then
        msg.error(tostring(err))
        mp.osd_message('色彩模式已切换，保存失败：'..tostring(err),4)
    else
        local detail=status_text=='待机' and '（'..reason..'）' or ''
        if custom~=previous_custom then detail=detail..'\n杜比视界映射引擎已改为跟随色彩模式' end
        mp.osd_message('色彩模式：'..pipeline_names[pipeline]..detail,3)
    end
    return true
end
local function SetCb1Option(key,raw)
    local value = key == 'output' and raw or tonumber(raw)
    if not has_cb1 or not valid_cb1(key, value) then return end
    local previous = cb1[key]
    cb1[key] = value
    if not cb1_target then
        if not SetPipeline('cb1',true) then cb1[key] = previous; Publish();return false end
        return true
    end
    -- 单独指定 CB1 引擎时保留主模式。黑位对应的对比度必须和新峰值一起重算。
    local choice=key=='output' and 'auto' or requested
    local saved_choice=requested
    if Select(choice) then
        local ok,err=SavePipeline()
        if ok then return true end
        msg.error(tostring(err))
        mp.osd_message('保存 CB1 设置失败',3)
    end
    cb1[key]=previous
    Select(saved_choice)
    return false
end
mp.register_script_message('cb1-option',SetCb1Option)
local function SetStability(value)
    if not has_stability then
        mp.osd_message('此核心不支持杜比视界防跳变开关',3)
        return false
    end
    local current=mp.get_property_native('cb1-stability')
    if value=='toggle' then value=not current
    elseif value=='on' or value=='yes' then value=true
    elseif value=='off' or value=='no' then value=false
    else return false end
    local ok,err=mp.set_property_native('cb1-stability',value)
    if not ok then
        msg.error('设置杜比视界防跳变失败，'..tostring(err))
        mp.osd_message('设置杜比视界防跳变失败',3)
        return false
    end
    local previous=saved_stability
    saved_stability=value
    ok,err=SavePipeline()
    if not ok then
        saved_stability=previous
        local restored,why=mp.set_property_native('cb1-stability',current)
        if not restored then msg.error('恢复杜比视界防跳变失败，'..tostring(why)) end
        Publish()
        msg.error(tostring(err))
        mp.osd_message('杜比视界防跳变保存失败',3)
        return false
    end
    Publish()
    mp.osd_message('杜比视界防跳变'..(value and '已开启' or '已关闭'),3)
    return true
end
mp.register_script_message('toggle-cb1',function()
    SetPipeline(pipeline=='cb1' and 'standard' or 'cb1',true)
end)
if has_stability then
    mp.observe_property('cb1-stability','bool',function() Publish() end)
end
mp.register_script_message('cb1-stability',SetStability)
mp.register_script_message('toggle-cb1-stability',function() SetStability('toggle') end)
mp.register_script_message('color-pipeline',function(value) SetPipeline(value,true) end)
mp.register_script_message('cycle-color-pipeline',function()
    local next_pipeline={standard=has_cb1 and 'cb1' or 'hq',cb1='hq',hq='standard'}
    SetPipeline(next_pipeline[pipeline],true)
end)
mp.register_script_message('color-select',function(choice,origin)
    -- 显式选择显示目标属于 HQ 管线；旧脚本通知不改变用户的主模式。
    local explicit=origin~='internal' and origin~='legacy' and origin~='display'
    if explicit and ((pipeline~='hq' and choice=='icc')
            or (pipeline=='standard' and (choice=='sdr' or choice=='hdr'))) then
        if not SetPipeline('hq') then return end
    end
    -- 只有用户明确选择才建立信任。重选视频轨、换片和显示状态回调都只读取偏好。
    if explicit and choice=='icc' then
        local ok,err=SavePreference('icc',TrustedICC() or true)
        if not ok then
            msg.error(tostring(err))
            mp.osd_message('保存 ICC 设置失败：'..tostring(err),4)
        end
    end
    Select(choice,origin)
end)
mp.register_script_message('color-status',function() Publish();mp.commandv('script-message','show-color-status') end)
local choices={dv={'auto','sdr','hdr','tv-led'},hdr={'auto','sdr','hdr','source'},sdr={'auto','sdr','hdr'},
    dvmap={'auto','mpv','cb1'},desktop={'auto','no'}}
local adjust_labels={brightness='明度',contrast='对比度',gamma='伽马',saturation='饱和度',hue='色相'}
mp.register_script_message('color-custom',function(key,value,feedback)
    if adjust_labels[key] or key=='reset-adjust' then
        local values={}
        if key=='reset-adjust' then
            for name in pairs(adjust_labels) do values[name]=0 end
        else
            if value=='inc' or value=='dec' then
                value=math.max(-100,math.min(100,mp.get_property_number(key,0)+(value=='inc' and 1 or -1)))
            end
            local n=tonumber(value)
            if not n or n~=math.floor(n) or math.abs(n)>100 then return end
            values[key]=n
        end
        -- 不直接修改已发布的偏好表。多项还原和单项调色共用同一回滚路径。
        local previous, candidate, applied = custom, CopyCustom(), {}
        local function rollback(err)
            custom = previous
            for name, n in pairs(applied) do
                local restored, why = mp.set_property_number(name, n)
                if not restored then msg.error('恢复调色失败：' .. tostring(why)) end
            end
            Publish()
            msg.error(tostring(err))
            mp.osd_message('调色保存失败', 3)
        end
        for name, n in pairs(values) do
            local before = mp.get_property_number(name)
            if before == nil then return rollback('无法读取调色参数：' .. name) end
            local ok, err = mp.set_property_number(name, n)
            if not ok then return rollback(err) end
            applied[name], candidate[name] = before, n
        end
        custom = candidate
        local ok, err = SavePipeline()
        if not ok then return rollback(err) end
        Publish()
        if feedback=='osd' then mp.osd_message(adjust_labels[key]..' '..values[key])
        elseif key=='reset-adjust' then mp.osd_message('调色已还原') end
        return
    end
    if value=='tv-led' and not has_tunnel then return end
    if choices[key] then
        local found=false
        for _,id in ipairs(choices[key]) do if id==value then found=true end end
        if not found then return end
    elseif key=='image-lut' or key=='target-lut' then
        if value~='' and (not value:lower():match('%.cube$') or not utils.file_info(value)) then return end
    elseif key=='dovi-tunnel-gui-peak' then
        value=tonumber(value);if not value or value<10 or value>10000 then return end
    elseif key=='dither-depth' then
        value=tostring(value)
        if not ({auto=true,no=true,['8']=true,['10']=true,['12']=true})[value] then return end
    elseif key~='tone-mapping' and key~='gamut-mapping-mode' and key~='hdr-compute-peak' and key~='target-colorspace-hint-mode' then return end
    -- 已发布的状态保留旧表，否则只改变引擎偏好时会漏掉菜单刷新。
    local previous,previous_choice=custom,requested
    custom=CopyCustom()
    custom[key]=value
    if Select('auto') then
        local ok,err=SavePipeline()
        if ok then return end
        msg.error(tostring(err))
        mp.osd_message('保存色彩设置失败：'..tostring(err),3)
    end
    -- 引擎、曲线、LUT 等设置共用同一份偏好。写入失败不能让下次无关保存带上本次选择。
    custom=previous
    if not Select(previous_choice) then msg.error('恢复色彩设置失败：'..tostring(reason)) end
end)
local function ReferenceState()
    local kind=ReferenceKind()
    local key=kind=='hdr' and 'hdr_peak' or 'sdr_white'
    local state=mp.get_property_native('user-data/color-target',{}) or {}
    local actual=state.actual_settings or {}
    local target=mp.get_property_native('video-target-params',{}) or {}
    local value=ReferenceValue(kind,actual,target) or tonumber(Peak()) or 80
    local property=ReferenceProperty(kind,actual)
    local low,high=ReferenceRange(kind,property)
    return kind,actual,key,math.max(low,math.min(high,math.floor(value+.5))),low,high,property
end
local function SetReferenceOverride(value)
    if cb1_target then
        local sdr=cb1_target=='sdr'
        local key=sdr and 'white' or 'peak'
        local n=value=='auto' and (sdr and 100 or 0) or tonumber(value)
        if not valid_cb1(key,n) then
            mp.osd_message(sdr and 'CB1 SDR 仅支持 100 nit 或 200 nit，请在 CB1 设置中选择'
                or 'CB1 HDR 峰值必须是 auto 或 100～10000 nit',4)
            return false
        end
        if not SetCb1Option(key,n) then return false end
        mp.osd_message('CB1 '..(sdr and 'SDR 参考白' or 'HDR 输出峰值')..' '..(n==0 and '自动' or n..' nit'),3)
        mp.commandv('script-message-to','uosc','reference-white-refresh')
        return true
    end
    local kind,actual,key,_,low,high,property=ReferenceState()
    if not ValidReferenceValue(value,low,high) then
        mp.osd_message(ReferenceLabel(kind,property)..'必须是 auto 或 '..low..'～'..high..' nit',4)
        return false
    end
    local normalized=value=='auto' and 'auto' or math.floor(tonumber(value)+.5)
    local targets=ReferenceTargets(kind,actual,normalized)
    local previous_custom=custom
    local updated=CopyCustom()
    updated[key]=normalized
    custom=updated
    local snapshots={}
    -- 先登记整组所有权，并在一个写入区间内完成，观察器不会把本脚本的调整当成外部覆盖。
    for _,target in ipairs(targets) do
        snapshots[target.property]={value=Read(target.property),
            owned=owned[target.property],baseline=baseline[target.property]}
        owned[target.property]=target.value
    end
    local applied,err={},nil
    writing=true
    for _,target in ipairs(targets) do
        local ok,write_err=mp.set_property_native(target.property,target.value)
        if not ok then
            err=write_err
            break
        end
        applied[#applied+1]=target.property
    end
    if not err then
        for _,target in ipairs(targets) do
            if baseline[target.property]==nil then baseline[target.property]=snapshots[target.property].value end
            drift[target.property]=nil
        end
    end
    writing=false
    if err then
        writing=true
        for index=#applied,1,-1 do
            local name=applied[index]
            mp.set_property_native(name,snapshots[name].value)
        end
        writing=false
        for name,snapshot in pairs(snapshots) do
            owned[name],baseline[name]=snapshot.owned,snapshot.baseline
        end
        custom=previous_custom
        Publish()
        mp.osd_message('应用失败：'..tostring(err),4)
        return false
    end
    local saved,save_err=SavePipeline()
    if not saved then
        custom=previous_custom
        writing=true
        for index=#applied,1,-1 do
            local name=applied[index]
            mp.set_property_native(name,snapshots[name].value)
        end
        writing=false
        for name,snapshot in pairs(snapshots) do
            owned[name],baseline[name]=snapshot.owned,snapshot.baseline
        end
        Publish()
        msg.error(tostring(save_err))
        mp.osd_message('参考白／峰值保存失败',4)
        return false
    end
    Publish('可用')
    local shown=normalized=='auto' and '自动' or (tostring(normalized)..' nit')
    mp.osd_message(ReferenceLabel(kind,property)..'：'..shown,3)
    mp.commandv('script-message-to','uosc','reference-white-refresh')
    return true
end
mp.register_script_message('reference-white-step',function(delta)
    delta=tonumber(delta)
    if not delta or delta==0 or delta~=math.floor(delta) or math.abs(delta)>1000 then return end
    if cb1_target=='sdr' then
        mp.commandv('script-message-to','uosc','cb1-settings')
        return
    end
    local _,_,_,current,low,high=ReferenceState()
    if cb1_target=='hdr10' then low=100 end
    SetReferenceOverride(math.max(low,math.min(high,current+delta)))
end)
mp.register_script_message('reference-white-set',function(value)
    SetReferenceOverride(value)
end)
mp.register_script_message('reference-white-auto',function()
    SetReferenceOverride('auto')
end)
mp.register_script_message('monitor-set',function(key,value)
    local entry,id=Monitor()
    if not id then mp.osd_message('未识别显示器',3);return end
    local updated=next(entry) and utils.parse_json(utils.format_json(entry)) or {}
    if key=='preset' then
        if presets.find(value).id~=value then return end
        updated.preset=value
        if value=='auto' then updated.preset=nil end
    elseif key=='reset' then presets.reset(updated,tuning_mode)
    else
        local n=tonumber(value);local valid=false
        for _,field in ipairs(presets.fields) do
            if key==field.id then
                -- 点击时读取当前显示器的实际值，连续操作不依赖菜单刷新时机。
                if value=='neutral' then n=field.neutral
                elseif value=='inc' or value=='dec' then
                    local current=presets.values(entry,tuning_mode)[key]
                    n=tonumber(string.format('%.3f',current+(value=='inc' and .01 or -.01)))
                end
                valid=n and n>=field.low and n<=field.high
                break
            end
        end
        if not valid or not presets.set(updated,tuning_mode,key,n) then return end
    end
    preferences[id]=updated
    local ok,err=safe_file.write(preference_path,utils.format_json(preferences))
    if not ok then preferences[id]=entry;msg.error(err);return end
    Select(requested);Publish()
end)
mp.register_script_message('color-peak',function(value)
    local peak=tonumber(value)
    if not peak or peak<0 or peak>10000 then mp.osd_message('输入显示器峰值（1～10000 nit），输入 0 使用系统值',4);return end
    local ok,err=SavePreference('peak',peak>0 and peak or nil)
    if not ok then msg.error(err);mp.osd_message(err,4);return end
    if pipeline=='standard' and not SetPipeline('hq') then return end
    Select(requested=='auto' and 'auto' or 'hdr');Publish()
end)
mp.register_script_message('color-icc',function(path)
    if not path then return end
    local file
    if path=='auto' then file=true elseif path~='' then file=mp.command_native({'expand-path',path}) end
    local ok,err=SavePreference('icc',file)
    if not ok then msg.error(err);mp.osd_message(err,4);return end
    if pipeline~='hq' and not SetPipeline('hq') then return end
    Select(file and 'icc' or 'auto')
end)
for _,key in ipairs(keys) do
    mp.observe_property(key,'native',function()
        -- 属性通知异步送达；切换完成后只比较当前值，忽略事务中途排队的旧值。
        local value=Read(key)
        if writing then observed[key]=value;return end
        if observed[key]==nil then observed[key]=value;return end
        observed[key]=value
        if owned[key]~=nil and not Same(value,owned[key]) then
            Cancel();drift[key]=value;manual=true;reason='用户或其他脚本覆盖了 '..key..'；自动匹配暂缓'
            Publish('外部覆盖')
        end
    end)
end
local last_display_info
local function DisplayChanged()
    if stopping then return end
    local d=Display()
    -- JSON 对象键序不具有语义，不能用序列化顺序判断同一显示器信息变化。
    local signature={display=d,system=SystemColor()}
    if SameNative(signature,last_display_info) then return end
    last_display_info=signature
    if pipeline=='standard' then
        if not manual and requested=='auto' then Select('auto','internal') else Publish() end
    elseif not manual and requested=='auto' then Select('auto','internal')
    elseif (requested=='hdr' or requested=='sdr' or requested=='icc') and not next(drift) then
        -- 显示状态和换片复用相同的选择逻辑，手动 ICC 也要重新检查当前屏幕和系统关联。
        Select(requested,'display')
    else Publish() end
end
mp.observe_property('user-data/display-info','native',DisplayChanged)
mp.observe_property('user-data/display-color','native',DisplayChanged)
for _,key in ipairs({'vo','gpu-api'}) do
    mp.observe_property(key,'string',function()
        if (pipeline=='cb1' or custom.dvmap=='cb1') and requested~='restore' and not next(drift) then
            Select(requested,'display')
        end
    end)
end
mp.observe_property('geometry','string',function()
    -- 窗口记忆脚本可能稍晚写入启动位置；在 VO 创建前重新匹配最终目标屏。
    if mp.get_property_number('window-id',0)==0 and not manual and requested=='auto' then Select('auto','internal') end
end)
mp.add_hook('on_preloaded',90,function()
    -- 此时初始化脚本已全部运行，且核心尚未创建第一条视频输出。
    if mp.get_property_number('window-id',0)==0 and not manual and requested=='auto' then Select('auto','internal') end
end)
local last_source_color,source_vid,source_profile
local function SourceChanged(_,value)
    if not value then return end
    if not source_vid then source_vid=mp.get_property_number('vid',0);source_profile=DolbyProfile() end
    -- 发现动态元数据后，本轨道缺少个别帧的元数据也不重新启用静态路线。
    if HasDynamicHdr(value) then dynamic_hdr_tracks[source_vid]=true end
    local source={value.primaries,value.gamma,value.colormatrix,dynamic_hdr_tracks[source_vid],value['component-depth'],source_vid,source_profile}
    if SameNative(source,last_source_color) then return end
    last_source_color=source
    -- 同原色换片也可能改变传递函数；撤轨重建时不把暂缺的视频参数当成新片源。
    if not next(drift) and requested~='restore' then
        Select(requested,requested=='auto' and 'internal' or 'display')
    end
end
mp.observe_property('video-params','native',SourceChanged)
-- 轨道标记可能在首帧之后到达。只在换轨或标记改变时重查，不按逐帧亮度读取整张轨道表。
local function TrackChanged()
    if writing or stopping then return end
    source_vid=mp.get_property_number('vid',0)
    source_profile=DolbyProfile()
    if source_vid>0 then SourceChanged(nil,mp.get_property_native('video-params')) end
end
mp.observe_property('vid','native',TrackChanged)
mp.observe_property(dolby_profile_key,'native',TrackChanged)
local last_target_params
-- 这些是渲染器的逐帧报告，不参与目标协商、白位、回退或用户设置。
-- 单独更新实际输出子节点，保留每帧诊断的同时避免重读全部选项和显示资料。
local frame_fields={
    ['hq-source-peak']=true,['hq-peak-origin']=true,['dovi-stability']=true,
    ['cb1-l8-present']=true,['cb1-l8-applied']=true,['cb1-sdr-l2-applied']=true,
    ['cb1-rpu-source']=true,
}
local function UpdateFrameReport(value)
    local previous=last_published and last_published.actual_target
    if type(value)~='table' or type(previous)~='table' then return false end
    for k,v in pairs(value) do
        if not frame_fields[k] and not SameNative(v,previous[k]) then return false end
    end
    for k in pairs(previous) do
        if not frame_fields[k] and value[k]==nil then return false end
    end
    if SameNative(previous,value) then return true end
    local ok,err=mp.set_property_native('user-data/color-target/actual_target',value)
    if not ok then
        msg.error('更新逐帧色彩报告失败：'..tostring(err))
        return false
    end
    last_published.actual_target=value
    return true
end
mp.observe_property('video-target-params','native',function(_,value)
    -- 核心可能每帧通知同一目标；只在实际内容变化时重读选项并发布状态。
    if SameNative(value,last_target_params) then return end
    last_target_params=value
    if not UpdateFrameReport(value) then Publish() end
end)
mp.register_event('playback-restart',function() OutputRebuilding(false) end)
mp.register_event('start-file',function()
    OutputRebuilding(false);Cancel();playback_retry=nil;last_source_color=nil;source_vid=nil;dynamic_hdr_tracks={};cb1_target=nil
end)
mp.register_event('file-loaded',function()
    if not manual and requested=='auto' then Select('auto','internal')
    elseif manual and not next(drift) then Select(requested,'display')
    elseif pipeline=='cb1' and requested=='hdr' then Select('hdr','display')
    elseif requested=='hdr' and mode=='准备 HDR 输出' then
        local peak=Peak();if peak then Verify(o.hdr_backend=='pq' and 'pq' or 'scrgb',peak,o.hdr_contrast) end
    else Publish() end
end)
mp.register_event('end-file',function(event)
    OutputRebuilding(false)
    if event.reason=='quit' then stopping=true end
    Cancel()
    if cb1_target then cb1_target=nil;Publish('待机') end
end)
mp.register_event('shutdown',function()
    OutputRebuilding(false)
    stopping=true
    Cancel()
    -- 渲染选项属于当前进程，退出时无需恢复；写回输出格式会重新创建已经关闭的窗口。
    playback_retry=nil
end)
-- 首次使用标准模式；已有主模式偏好在打开第一帧前恢复。
Select('auto','internal')
