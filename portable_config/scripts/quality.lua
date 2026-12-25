-- 一次选择直接启用；只处理实际加载错误，不扫描组件、不模拟试跑。
-- License: MIT
local mp = require 'mp'
local utils = require 'mp.utils'
local msg = require 'mp.msg'
local options_loaded, options_module = pcall(require, 'mp.options')
local o = {
    adaptive_enabled = false,
    adaptive_tier = 'auto',
    adaptive_superres = false,
    adaptive_guard = false,
    adaptive_protect_4k = true,
    adaptive_protect_hdr = false,
    adaptive_recover = false,
    adaptive_guard_interval = 2,
    adaptive_guard_start_delay = 8,
    adaptive_guard_change_cooldown = 8,
    adaptive_guard_bad_samples = 2,
    adaptive_guard_good_samples = 15,
    adaptive_guard_drop_delta = 2,
    adaptive_guard_mistimed_delta = 3,
    adaptive_guard_avsync = 0.25,
    adaptive_guard_progress_ratio = 0.85,
    ai_auto = false,
    ai_backend = 'auto',
    ai_warmup = false,
    ai_guard = false,
    ai_protect_4k = true,
    ai_allow_hdr = false,
    ai_fallback = 'native',
    ai_verify_timeout = 12,
    ai_guard_interval = 2,
    ai_guard_start_delay = 8,
    ai_guard_change_cooldown = 8,
    ai_guard_bad_samples = 2,
    ai_guard_drop_only_samples = 5,
    ai_guard_drop_delta = 3,
    ai_guard_mistimed_delta = 5,
    ai_guard_avsync = 0.20,
    ai_guard_progress_ratio = 0.82,
}
if options_loaded and options_module and options_module.read_options then
    local ok, err = pcall(options_module.read_options, o, 'quality')
    if not ok and msg.warn then msg.warn('读取 quality.conf 失败：' .. tostring(err)) end
end
local nscale_status
local rules={enabled=false,mode='same',base='off'}
local automatic,manual=false,false
local presets = {
    {id='nscale',group='upscale',title='CB1 NScale',shader=true},
    {id='nscale-fast',group='upscale',title='CB1 NScale Fast',shader=true},
    {id='fsrcnnx', group='upscale', title='通用 Shader · FSRCNNX', shader='FSRCNNX/FSRCNNX_x2_8_0_4_1.glsl'},
    {id='artcnn', group='upscale', title='动画 Shader · ArtCNN C4F16', shader='ArtCNN/ArtCNN_C4F16.glsl'},
    {id='uai-dml', group='upscale', title='AI 超分 · DirectML', script='MIX_UAI_DML.vpy'},
    {id='uai-migx', group='upscale', title='AI 超分 · AMD MIGraphX', script='MIX_UAI_MIGX.vpy'},
    {id='uai-trt', group='upscale', title='AI 超分 · NVIDIA TensorRT', script='MIX_UAI_NV_TRT.vpy'},
    {id='artcnn-nv', group='upscale', title='ArtCNN · NVIDIA TensorRT', script='SR_ARTCNN_NV.vpy'},
    {id='mvt', group='memc', title='MVTools 二倍帧', script='MEMC_MVT_LQ.vpy'},
    {id='rife-dml', group='memc', title='RIFE 4.25 Lite · DirectML 二倍帧', script='MEMC_RIFE_DML.vpy'},
    {id='rife-dml-426', group='memc', title='RIFE 4.26 · DirectML 二倍帧', script='MEMC_RIFE_DML_426.vpy'},
    {id='rife-dml-heavy', group='memc', title='RIFE 4.26 Heavy · DirectML 二倍帧', script='MEMC_RIFE_DML_426_HEAVY.vpy'},
    {id='rife-dml-720', group='memc', title='RIFE DirectML · 720p 性能模式', script='MEMC_RIFE_DML_PERF_720.vpy'},
    {id='rife-std', group='memc', title='RIFE-STD · NCNN（独立后端）', script='MEMC_RIFE_STD.vpy'},
    {id='rife-trt', group='memc', title='RIFE 4.25 Lite · NVIDIA TensorRT', script='MEMC_RIFE_NV.vpy'},
    {id='rife-trt-426', group='memc', title='RIFE 4.26 · NVIDIA TensorRT', script='MEMC_RIFE_NV_426.vpy'},
    {id='rife-trt-heavy', group='memc', title='RIFE 4.26 Heavy · NVIDIA TensorRT', script='MEMC_RIFE_NV_426_HEAVY.vpy'},
    {id='drba-dml', group='memc', title='DRBA · DirectML', script='MEMC_DRBA_DML.vpy'},
    {id='drba-nv', group='memc', title='DRBA · NVIDIA TensorRT', script='MEMC_DRBA_NV.vpy'},
    {id='svp', group='memc', title='SVP', script='MEMC_SVP_PRO.vpy'},
    {id='ccd', group='denoise', title='CCD 彩噪降低', script='NR_CCD_STD.vpy'},
    {id='bm3d', group='denoise', title='BM3D · NVIDIA CUDA', script='NR_BM3D_NV.vpy'},
}
local by_id = {}
for _,p in ipairs(presets) do by_id[p.id]=p end
local active, stable_active, owned_shaders, baseline, written = {}, {}, {}, {}, {}
local nscale_files = {}
local clear_specializations
local labels = {['quality-denoise']=true,['quality-upscale']=true,['quality-memc']=true}
local function managed(filter)
    return labels[filter.label]
end
local state, last_error, warning, generation, attempt = '未启用','','',0,nil
local blocked_script_upscale
local performance = 'balanced'
local adaptive_selecting, ai_selecting = false, false
local adaptive_owned_id, ai_owned_id
local ai_blocked = false
local gpu_adapters_module, gpu_capability_core, adaptive_core, ai_core
local capability
local capabilities = {}
local capability_ready_at = 0
local refresh_adaptive, refresh_ai
local adaptive_runtime = {
    state = 'disabled', reason = '默认关闭', detail = '自适应画质默认关闭',
    enabled = false, superres_requested = false, superres_enabled = false,
    tier_requested = 'auto',
    tier = 'auto', gpu = 'unknown', gpu_index = -1,
    gpu_class = 'balanced', gpu_memory = 0, vendor = 'unknown', profile = 'off',
    suggested = 'off', level = 0, ladder = {}, pixel_rate = 0,
    guard_enabled = false, guard_state = 'idle', guard_level = 0, owned = false,
    recommendations = {chroma = 'keep', smooth = 'keep', deband = 'keep'},
}
local ai_runtime = {
    state = 'disabled', reason = 'default-off', detail = 'AI 补帧自动管理默认关闭',
    auto = false, backend = '', backend_requested = 'auto', preset = '', label = '',
    available = false, available_backends = '', warmup_phase = 'idle', warmup_seconds = 0,
    guard_enabled = false, guard_state = 'idle', fallback = 'native', owned = false,
    blocked = false, missing = {},
}
local function expand(path)
    local result=mp.command_native({'expand-path',path})
    -- 隔离脚本测试也使用脚本所在配置根；不依赖进程的工作目录。
    if path:sub(1,3)=='~~/' and result==path:sub(4) then
        local directory=mp.get_script_directory() or utils.split_path(debug.getinfo(1,'S').source:gsub('^@',''))
        return utils.join_path(directory,'../'..path:sub(4))
    end
    return result
end
do
    local function load_module(path)
        local ok, module = pcall(dofile, expand(path))
        return ok and type(module) == 'table' and module or nil
    end
    gpu_adapters_module = load_module('~~/script-modules/gpu-adapters.lua')
    gpu_capability_core = load_module('~~/script-modules/gpu-capability.lua')
    adaptive_core = load_module('~~/script-modules/adaptive-quality-core.lua')
    ai_core = load_module('~~/script-modules/ai-interpolation-core.lua')
end
local performance_profiles={balanced='Performance-Balanced',['high-quality']='Performance-HighQuality'}
local performance_names={balanced='默认',['high-quality']='精细色度'}
local preferences_path=expand('~~/files/quality-preferences.json')
local preferences_file=io.open(preferences_path,'r')
if preferences_file then
    local preferences=utils.parse_json(preferences_file:read('*a')) or {};preferences_file:close()
    if type(preferences)=='table' and performance_profiles[preferences.performance] then performance=preferences.performance end
end
local store_loaded,store=pcall(dofile,expand('~~/script-modules/safe-file.lua'))
if not store_loaded or type(store)~='table' then
    store={
        read=function(path)
            local file,err=io.open(path,'rb')
            if not file then return nil,err end
            local text=file:read('*a');file:close()
            return text
        end,
        write=function(path,text)
            local file,err=io.open(path,'wb')
            if not file then return false,err end
            file:write(text);file:close()
            return true
        end,
        ensure_directory=function() return true end,
    }
end
local rule_path=expand('~~/files/upscale-rules.json')
local saved=store.read(rule_path)
if saved and saved~='' then
    local data=utils.parse_json(saved)
    if type(data)=='table' then
        local valid_mode={same=true,resolution=true,fps=true,folder=true}
        local valid_value={off=true,default=true}
        for _,preset in ipairs(presets) do
            if preset.shader then valid_value[preset.id]=true end
        end
        local function valid_rule_value(value,allow_default)
            return type(value)=='string' and (value~='default' or allow_default) and valid_value[value]==true
        end
        if valid_mode[data.mode] and valid_rule_value(data.base,false) then
            -- 旧版规则只记录模型。未明确启用时保留规则，启动时不自动加载。
            local clean={enabled=data.enabled==true,mode=data.mode,base=data.base}
            for _,key in ipairs({'sd','hd','fast','slow','folder'}) do
                if valid_rule_value(data[key],true) then clean[key]=data[key] end
            end
            if type(data.path)=='string' and #data.path>0 and #data.path<=4096
                and not data.path:find('[%z\r\n]') then
                clean.path=data.path
            end
            rules=clean
        else
            msg.warn('忽略无效的自动超分规则，恢复默认关闭状态')
        end
    end
end
local function list(name) return mp.get_property_native(name,{}) or {} end
local function copy(t) local r={}; for k,v in pairs(t) do r[k]=v end; return r end
local function opt_bool(value, fallback)
    if value == nil then return fallback end
    if type(value) == 'boolean' then return value end
    local text = tostring(value):lower()
    if text == 'yes' or text == 'true' or text == 'on' or text == '1' then return true end
    if text == 'no' or text == 'false' or text == 'off' or text == '0' then return false end
    return fallback
end
local function is_ai_preset(id)
    return ai_core ~= nil and ai_core.is_ai_preset(id)
end
local publish
local visual_order={'temperature','detail','denoise','scale','cscale','dscale','scale-antiring',
    'sigmoid-upscaling','deband-threshold','deband-iterations','deband-grain','deband'}
local visual_core={'scale','cscale','dscale','scale-antiring','sigmoid-upscaling',
    'deband-threshold','deband-iterations','deband-grain','deband'}
local visual_core_set={}
for _,key in ipairs(visual_core) do visual_core_set[key]=true end
local visual_choices={
    scale={'bilinear','spline36','ewa_lanczos','ewa_lanczossharp','lanczos','ewa_hanning'},
    cscale={'bilinear','spline36','ewa_lanczos','lanczos'},
    dscale={'bilinear','mitchell','spline36','catmull_rom','hermite','ewa_hanning'},
    temperature={0,4500,5500,6500,7500,9300},
    detail={0,.15,.3,.5},
    denoise={0,.015,.03,.06},
    ['scale-antiring']={0,.3,.5,.6,.8,1},
    ['sigmoid-upscaling']={'no','yes'},
    ['deband-threshold']={16,32,48,64,80},
    ['deband-iterations']={1,2,3,4},
    ['deband-grain']={0,8,16,32,48},
}
local visual_path=expand('~~/files/video-visual.json')
local visual_baseline,visual_written,visual={},{},{}
local visual_loaded=false
for _,key in ipairs(visual_core) do
    local value=mp.get_property_native(key)
    if value~=nil then visual_baseline[key]=value end
end
local function visual_same(a,b)
    if type(a)=='boolean' then a=a and 'yes' or 'no' end
    if type(b)=='boolean' then b=b and 'yes' or 'no' end
    if type(a)=='number' or type(b)=='number' then
        a,b=tonumber(a),tonumber(b)
        return a~=nil and b~=nil and math.abs(a-b)<1e-9
    end
    return tostring(a)==tostring(b)
end
local function visual_valid(key,value)
    local function in_choices()
        for _,item in ipairs(visual_choices[key] or {}) do
            if visual_same(item,value) then return true end
        end
        return false
    end
    if key=='temperature' then
        local n=tonumber(value)
        return n~=nil and (n==0 or (n>=3000 and n<=10000 and n%1==0))
    elseif key=='detail' then
        local n=tonumber(value);return n~=nil and n>=0 and n<=1
    elseif key=='denoise' then
        local n=tonumber(value);return n~=nil and n>=0 and n<=.1
    elseif key=='scale-antiring' then
        local n=tonumber(value);return n~=nil and n>=0 and n<=1
    elseif key=='deband-threshold' or key=='deband-grain' then
        local n=tonumber(value);return n~=nil and n>=0 and n<=4096 and n%1==0
    elseif key=='deband-iterations' then
        local n=tonumber(value);return n~=nil and n>=1 and n<=16 and n%1==0
    elseif key=='sigmoid-upscaling' or key=='deband' then
        return value==true or value==false or value=='yes' or value=='no'
    else
        return in_choices()
    end
end
local function visual_native(key,value)
    if key=='sigmoid-upscaling' or key=='deband' then return value==true or value=='yes' end
    if key=='scale' or key=='cscale' or key=='dscale' then return tostring(value) end
    return tonumber(value)
end
local saved_visual=store.read(visual_path)
if saved_visual and saved_visual~='' then
    visual_loaded=true
    local ok,data=pcall(utils.parse_json,saved_visual)
    if ok and type(data)=='table' then
        for key,value in pairs(data) do
            if visual_valid(key,value) then visual[key]=value end
        end
    end
end
local save_visual
local function apply_saved_visual()
    local failed=false
    for key,value in pairs(visual) do
        if visual_core_set[key] then
            local ok,err=mp.set_property_native(key,visual_native(key,value))
            if ok then
                visual_written[key]=mp.get_property_native(key)
            else
                visual[key]=nil
                failed=true
                msg.error('恢复视觉选项失败：'..key..' '..tostring(err))
            end
        end
    end
    if failed then save_visual() end
end
local function reapply_owned_visual()
    for key,value in pairs(visual) do
        if visual_core_set[key] then
            if mp.set_property_native(key,visual_native(key,value)) then
                visual_written[key]=mp.get_property_native(key)
            end
        end
    end
end
save_visual=function()
    local ok,err=store.write(visual_path,utils.format_json(visual))
    if not ok then msg.error('保存视觉选项失败：'..tostring(err)) end
    return ok,err
end
local visual_shader,visual_shader_key,visual_exports=nil,nil,{}
local function source_is_hdr(source)
    local gamma=tostring(source.gamma or ''):lower()
    if gamma=='pq' or gamma=='hlg' or gamma=='scrgb' then return true end
    local track=mp.get_property_native('current-tracks/video',{}) or {}
    local profile=tonumber(source['dolby-vision-profile'] or track['dolby-vision-profile'])
    return (profile and profile>0) or source['dolby-vision-paired']==true
        or track['dolby-vision-paired']==true or source.colormatrix=='dolbyvision'
end
local function target_is_hdr(target,source)
    local gamma=tostring(target.gamma or ''):lower()
    if gamma=='pq' or gamma=='hlg' then return true end
    if gamma~='scrgb' then return false end
    -- scRGB 既可用于 HDR，也可作为 Windows SDR ACM 的线性工作空间。
    if mp.get_property_bool('inverse-tone-mapping',false) then return true end
    local peak=tonumber(target['max-luma'])
    if peak and peak>203.5 then return true end
    return source_is_hdr(source)
end
local function visual_target()
    local source=mp.get_property_native('video-params')
    if not source then return 'no-video' end
    if mp.get_property_bool('dovi-tunnel',false) then return 'tv-led' end
    local target=mp.get_property_native('video-target-params')
        or mp.get_property_native('video-out-params') or {}
    if target_is_hdr(target,source) then return 'hdr' end
end
local function rgb_gains(kelvin)
    local function rgb(value)
        local t=value/100
        return {t<=66 and 255 or 329.698727446*((t-60)^-.1332047592),
                t<=66 and 99.4708025861*math.log(t)-161.1195681661 or 288.1221695283*((t-60)^-.0755148492),
                t>=66 and 255 or t<=19 and 0 or 138.5177312231*math.log(t-10)-305.0447927307}
    end
    local neutral,chosen=rgb(6500),rgb(kelvin)
    local gains,maximum={},0
    for index=1,3 do
        local base=math.min(255,neutral[index])
        local value=base>0 and math.max(0,math.min(255,chosen[index]))/base or 1
        gains[index],maximum=value,math.max(maximum,value)
    end
    for index=1,3 do gains[index]=maximum>0 and gains[index]/maximum or 1 end
    return gains
end
local function make_visual_shader()
    local temperature=tonumber(visual.temperature) or 0
    local detail=tonumber(visual.detail) or 0
    local denoise=tonumber(visual.denoise) or 0
    if temperature<=0 and detail<=0 and denoise<=0 then return nil end
    local key=string.format('%g:%g:%g',temperature,detail,denoise)
    if key==visual_shader_key and visual_shader and utils.file_info(visual_shader) then
        return visual_shader
    end
    local cache=expand('~~/cache')
    local ok_dir,dir_err=store.ensure_directory(cache)
    if not ok_dir then msg.error('创建视觉着色器缓存失败：'..tostring(dir_err));return nil end
    local path=utils.join_path(cache,string.format('video-visual-%s-%s.glsl',
        tostring(mp.get_property('pid','0')):gsub('[^%w]','_'),key:gsub('[:.]','_')))
    local gains=rgb_gains(temperature>0 and temperature or 6500)
    local content=string.format([[
//!HOOK OUTPUT
//!BIND HOOKED
//!DESC Vanta SDR detail and white balance
vec4 hook() {
    vec4 center=HOOKED_tex(HOOKED_pos);
    vec3 soft=vec3(0.0); float weight=0.0;
    for(int y=-1;y<=1;y++) for(int x=-1;x<=1;x++) {
        vec3 p=HOOKED_texOff(vec2(x,y)).rgb;
        vec3 d=p-center.rgb;
        float w=exp(-dot(d,d)/max(0.000001,%.9f));
        soft+=p*w; weight+=w;
    }
    vec3 filtered=soft/max(weight,0.000001);
    vec3 average=(HOOKED_texOff(vec2(-1,0)).rgb+HOOKED_texOff(vec2(1,0)).rgb+
        HOOKED_texOff(vec2(0,-1)).rgb+HOOKED_texOff(vec2(0,1)).rgb)*0.25;
    vec3 color=mix(center.rgb,filtered,%.8f)+%.8f*(center.rgb-average);
    return vec4(clamp(color*vec3(%.8f,%.8f,%.8f),0.0,1.0),center.a);
}
]],denoise*denoise,denoise>0 and 1 or 0,detail,gains[1],gains[2],gains[3])
    local file,write_err=io.open(path,'wb')
    if not file then msg.error('写入视觉着色器失败：'..tostring(write_err));return nil end
    file:write(content);file:close()
    visual_shader_key=key
    return path
end
local function is_calibration_shader(path)
    return tostring(path or ''):find('display%-tune%.glsl$')~=nil
end
local function shader_with_visual(paths,wanted)
    local result={}
    local calibration={}
    for _,path in ipairs(paths or {}) do
        if path==visual_shader then
            -- 视觉着色器统一在 OUTPUT 校准之前重建。
        elseif is_calibration_shader(path) then
            calibration[#calibration+1]=path
        else
            result[#result+1]=path
        end
    end
    if wanted then result[#result+1]=wanted end
    for _,path in ipairs(calibration) do result[#result+1]=path end
    return result
end
local function same_shader_paths(left,right)
    if #left~=#right then return false end
    for index,path in ipairs(left) do if path~=right[index] then return false end end
    return true
end
local function sync_visual_shader(settings_changed)
    local reason=visual_target()
    local current=mp.get_property_native('glsl-shaders',{}) or {}
    local wanted=not reason and make_visual_shader() or nil
    local desired=current
    if wanted or #current>0 then desired=shader_with_visual(current,wanted) end
    if not same_shader_paths(current,desired) then
        local ok,err=mp.set_property_native('glsl-shaders',desired)
        if not ok then msg.error('应用视觉着色器失败：'..tostring(err));wanted=nil;reason='error'
        elseif visual_shader and visual_shader~=wanted then os.remove(visual_shader) end
    end
    visual_shader=wanted
    -- 输出参数可能逐帧通知。仍校正着色器顺序，只在效果或手动设置变化时广播状态。
    if not settings_changed and visual_exports.active==(wanted~=nil) and visual_exports.waiting==reason then return end
    visual_exports={active=wanted~=nil,waiting=reason,temperature=tonumber(visual.temperature) or 0,
        detail=tonumber(visual.detail) or 0,denoise=tonumber(visual.denoise) or 0}
    if publish then publish() end
end
local function set_visual(key,value)
    if not visual_valid(key,value) then return false,'参数超出范围' end
    local previous=visual[key]
    local previous_core=visual_written[key]
    if visual_core_set[key] then
        local ok,err=mp.set_property_native(key,visual_native(key,value))
        if not ok then return false,err or '播放器拒绝该选项' end
        visual_written[key]=mp.get_property_native(key)
    end
    visual[key]=value
    visual_loaded=true
    local saved,save_err=save_visual()
    if not saved then
        visual[key]=previous
        if visual_core_set[key] then
            if previous_core~=nil then mp.set_property_native(key,previous_core) end
            visual_written[key]=previous_core
        end
        return false,save_err
    end
    sync_visual_shader(true)
    return true
end
local function reset_visual(key)
    local keys=key and {key} or visual_order
    local errors={}
    local had_visual=visual_loaded or next(visual)~=nil
    for _,name in ipairs(keys) do
        if visual_core_set[name] then
            local current=mp.get_property_native(name)
            if visual_written[name]~=nil and visual_same(current,visual_written[name]) then
                local ok,err=mp.set_property_native(name,visual_baseline[name])
                if not ok then errors[#errors+1]=name..'：'..tostring(err) end
            end
            visual_written[name]=nil
        end
        visual[name]=nil
    end
    if had_visual then save_visual() end
    visual_loaded=next(visual)~=nil
    sync_visual_shader(true)
    return #errors==0,table.concat(errors,'；')
end
local function svp_passthrough(selection)
    -- 用户确认固定 59.94 目标；约 60fps 的计时偏差不值得重算整幅运动场。
    local value=mp.get_property_native('container-fps')
    local fps=tonumber(value)
    if selection.memc~='svp' or not fps or fps<60000/1001*0.999 then return false end
    -- 外部帧率改写／VS 的实际输入须由 vpy 判断，不能用容器帧率跳过真实补帧。
    for _,filter in ipairs(list('vf')) do
        if not managed(filter) and filter.enabled~=false then
            local graph=tostring(type(filter.params)=='table' and filter.params.graph or '')
            if filter.name=='fps' or filter.name=='framerate' or filter.name=='vapoursynth'
                or graph:find('%f[%a]fps%f[%A]') or graph:find('framerate')
                or graph:find('minterpolate') or graph:find('setpts') then return false end
        end
    end
    return true
end
publish=function()
    local chain={}
    local pending={}
    local note=svp_passthrough(active) and 'SVP：原片已达到 59.94fps 目标，保留原帧；未运行运动估计' or ''
    for key in pairs(written) do pending[#pending+1]=key end
    for _,group in ipairs({'denoise','upscale','memc'}) do
        local p=by_id[active[group]]
        if p then chain[#chain+1]={group=group,id=p.id,title=p.title} end
    end
    mp.set_property_native('user-data/quality',{rules=rules,active=copy(active),nscale=(active.shader=='nscale' or active.shader=='nscale-fast') and nscale_status or nil,state=state,error=last_error,chain=chain,
        warning=warning,note=note,performance=performance,restore_pending=pending,preparing='',capabilities=capabilities,visual=copy(visual),visual_effects=copy(visual_exports),
        adaptive=copy(adaptive_runtime),ai=copy(ai_runtime)})
    mp.set_property_native('user-data/video-visual',{values=copy(visual),effects=copy(visual_exports)})
    mp.set_property_native('user-data/adaptive-quality',copy(adaptive_runtime))
    mp.set_property_native('user-data/ai-interpolation',copy(ai_runtime))
end
local function warn_color()
    local p=mp.get_property_native('video-params',{}) or {}
    warning=(p.gamma=='pq' or p.gamma=='hlg' or p['dolby-vision-profile']~=nil
        or p.primaries and p.primaries~='bt.709' and p.primaries~='bt.601-525' and p.primaries~='bt.601-625')
        and '本增强的 HDR／广色域色彩保真尚未验证' or ''
end
local function write_option(key,value)
    local current=mp.get_property_native(key)
    -- 用户在两次主动切换之间修改过选项时，恢复到用户最新选择。
    if written[key]==nil or written[key]~=current then baseline[key]=current end
    local ok,err=mp.set_property_native(key,value)
    if ok then written[key]=mp.get_property_native(key) end
    return ok,err
end
local function restore_options(keys)
    local errors={}
    for _,key in ipairs(keys) do
        if written[key]~=nil then
            if mp.get_property_native(key)==written[key] then
                local ok,err=mp.set_property_native(key,baseline[key])
                if not ok then
                    errors[#errors+1]='恢复增强选项失败：'..key..' '..tostring(err)
                    msg.error(errors[#errors])
                else baseline[key],written[key]=nil,nil end
            else baseline[key],written[key]=nil,nil end
        end
    end
    return #errors==0,table.concat(errors,'\n')
end
-- 新核心的插值可以是布尔值或字符串 motion，不能用布尔接口读取三态。
local function interpolation_mode()
    return mp.get_property_native('interpolation',false)
end
local function set_interpolation(mode)
    local sync=mp.get_property_native('video-sync','audio')
    local changed_sync=false
    if mode and not sync:match('^display%-') then
        local ok,err=write_option('video-sync','display-resample')
        if not ok then return false,'启用显示同步失败：'..tostring(err) end
        changed_sync=true
    end
    if interpolation_mode()~=mode then
        local ok,err=write_option('interpolation',mode)
        if not ok then
            local reason='设置播放器插值失败：'..tostring(err)
            if changed_sync then
                local restored,why=restore_options({'video-sync'})
                if not restored then reason=reason..'\n'..why end
            end
            return false,reason
        end
    end
    if not mode then return restore_options({'video-sync'}) end
    return true,''
end
-- VS 会异步初始化。连续切换时复用首个未完成操作的原值和选项归属，
-- 不用重新启用内置补帧来推算原状态，以免改掉用户原有的同步方式。
local function switch_filter_interpolation(op,mode)
    local saved=op.previous_options or {}
    for _,key in ipairs({'interpolation','video-sync'}) do
        local current=mp.get_property_native(key)
        if not saved[key] or saved[key].applied~=current then
            saved[key]={value=current,baseline=baseline[key],written=written[key]}
        end
    end
    op.previous_options=saved
    local ok,err=set_interpolation(mode)
    for key,old in pairs(saved) do old.applied=mp.get_property_native(key) end
    return ok,err
end
local function rollback_interpolation(saved)
    if not saved then return '' end
    local errors={}
    for _,key in ipairs({'video-sync','interpolation'}) do
        local old=saved[key]
        -- 失败回调到达前，用户可能已经手动改过其中一项。
        if mp.get_property_native(key)==old.applied then
            local ok,err=true
            if old.applied~=old.value then ok,err=mp.set_property_native(key,old.value) end
            if ok then
                baseline[key],written[key]=old.baseline,old.written
            else
                errors[#errors+1]='恢复补帧选项失败：'..key..' '..tostring(err)
            end
        end
    end
    return table.concat(errors,'\n')
end
local function interpolation_error(reason)
    state,last_error='失败',reason
    msg.error(reason)
    mp.osd_message(reason,4)
    publish()
end
local function shaders_without_owned()
    local r={}
    for _,path in ipairs(list('glsl-shaders')) do
        if not owned_shaders[path] and path~=visual_shader and not is_calibration_shader(path) then
            r[#r+1]=path
        end
    end
    return r
end
local function add_ordered_output_tail(chain,wanted_visual)
    if wanted_visual then chain[#chain+1]=wanted_visual end
    for _,path in ipairs(list('glsl-shaders')) do
        if is_calibration_shader(path) then chain[#chain+1]=path end
    end
    return chain
end
local function owned_shader_paths()
    local result={}
    for path in pairs(owned_shaders) do
        if owned_shaders[path] then result[#result+1]=path end
    end
    return result
end
local function filters_for(selection,before)
    local r={}
    for _,f in ipairs(before or list('vf')) do if not managed(f) then r[#r+1]=f end end
    for _,group in ipairs({'denoise','upscale','memc'}) do
        local p=by_id[selection[group]]
        if p and p.script and not (group=='memc' and svp_passthrough(selection)) then
            r[#r+1]={name='vapoursynth',label='quality-'..group,
                params={file=expand('~~/vs/'..p.script),['concurrent-frames']='4'}}
        end
    end
    return r
end
local complete_attempt
local function stop_attempt_timer(op)
    if op and op.verify_timer then
        op.verify_timer:kill()
        op.verify_timer=nil
    end
end
local function ai_verify_enabled()
    return opt_bool(o.ai_warmup,false) or opt_bool(o.ai_auto,false)
end
local function playback_pause_sample()
    return {
        paused=mp.get_property_bool('pause',false),
        seeking=mp.get_property_bool('seeking',false),
        paused_for_cache=mp.get_property_bool('paused-for-cache',false),
    }
end
local function cancel_attempt()
    stop_attempt_timer(attempt)
    generation=generation+1
    attempt=nil
    mp.enable_messages('error')
end
local function ai_failure_record(op,error_text)
    if not op or not op.ai then return end
    ai_runtime.state='failed'
    ai_runtime.reason='warmup-failed'
    ai_runtime.detail='AI 补帧失败，已恢复此前处理链：'..tostring(error_text)
    ai_runtime.preset=op.ai.preset
    ai_runtime.warmup_phase='failed'
    ai_runtime.warmup_seconds=op.ai.warmup and tonumber(op.ai.warmup.duration) or 0
    ai_runtime.owned=false
    if opt_bool(o.ai_auto,false) then ai_blocked=true end
    ai_owned_id=nil
end
local function fail_attempt(error_text)
    local op=attempt
    if not op or op.generation~=generation then return end
    stop_attempt_timer(op)
    attempt=nil; mp.enable_messages('error')
    ai_failure_record(op,error_text)
    -- 只替换本管理链，保留当前外部滤镜。
    local ok,err=mp.set_property_native('vf',filters_for(op.before_active))
    local shader=active.shader
    active=copy(op.before_active);active.shader=shader;stable_active=copy(active)
    local restore_error=rollback_interpolation(op.previous_options)
    state,last_error='失败',op.title..'：'..tostring(error_text)
    if not ok then last_error=last_error..'\n原链恢复失败：'..tostring(err) end
    if restore_error~='' then last_error=last_error..'\n'..restore_error end
    msg.error(last_error); publish(); mp.osd_message(last_error,6)
end
local function arm_ai_warmup_timer(op)
    stop_attempt_timer(op)
    local timeout=math.max(1,tonumber(o.ai_verify_timeout) or 12)
    local interval=math.max(0.1,math.min(0.5,timeout/6))
    local function tick()
        if attempt~=op or not op.ai then return end
        local warmup=op.ai.warmup
        local measured=mp.get_property_number('estimated-vf-fps',0) or 0
        local result=warmup:step(mp.get_time(),measured,playback_pause_sample())
        ai_runtime.warmup_phase=warmup.phase
        ai_runtime.warmup_seconds=tonumber(warmup.duration) or 0
        if result.action=='fallback' then
            fail_attempt('AI 补帧预热失败：'..tostring(result.reason))
            return
        elseif result.action=='commit' then
            complete_attempt()
            return
        end
        op.verify_timer=mp.add_timeout(interval,tick)
    end
    op.verify_timer=mp.add_timeout(interval,tick)
end
local function apply_filters(selection,title,next_mode)
    local previous=attempt and not attempt.completed and attempt.previous_options
    cancel_attempt()
    local filters=filters_for(selection)
    local expected=0
    for _,filter in ipairs(filters) do if managed(filter) then expected=expected+1 end end
    attempt={generation=generation,before_active=copy(stable_active),title=title,
        expected=expected,initialized=0,previous_options=previous}
    if is_ai_preset(selection.memc) and ai_verify_enabled() and ai_core then
        local started=mp.get_time()
        local warmup=ai_core.new_warmup({timeout=tonumber(o.ai_verify_timeout) or 12})
        local source_fps=mp.get_property_number('container-fps',0) or 0
        if source_fps<=0 then source_fps=mp.get_property_number('estimated-vf-fps',0) or 0 end
        warmup:start(started,source_fps,selection.memc)
        attempt.ai={preset=selection.memc,warmup=warmup,started_at=started}
        ai_runtime.warmup_phase='warming'
        ai_runtime.warmup_seconds=0
    end
    mp.enable_messages('debug')
    state,last_error='启用中',''; publish()
    mp.osd_message('正在启用：'..title..'\n首次模型／引擎初始化请等待',4)
    local had_managed=false
    for _,filter in ipairs(list('vf')) do if managed(filter) then had_managed=true;break end end
    local paused=mp.get_property_native('pause')
    if had_managed then
        -- 明确销毁旧管理链，避免上游尺寸／顺序变化时复用带旧时间戳的 VS 实例。
        mp.set_property_native('pause',true)
        local cleared,clear_err=mp.set_property_native('vf',filters_for({}))
        if not cleared then mp.set_property_native('pause',paused);fail_attempt(clear_err);return false end
    end
    local ok,err=mp.set_property_native('vf',filters)
    if had_managed then mp.set_property_native('pause',paused) end
    if not ok then fail_attempt(err or '实际滤镜加载失败'); return false end
    active=selection
    if active.memc then next_mode=false end
    if next_mode~=nil then
        local changed,change_err=switch_filter_interpolation(attempt,next_mode)
        if not changed then fail_attempt(change_err);return false end
    elseif attempt.before_active.memc and ai_selecting then
        local restored,restore_err=restore_options({'interpolation'})
        if not restored then attempt.restore_error=restore_err end
    end
    publish()
    if attempt and attempt.ai then arm_ai_warmup_timer(attempt) end
    if expected==0 then
        stable_active=copy(active);last_error=attempt.restore_error or ''
        state=last_error=='' and '已添加' or '失败'
        attempt=nil;mp.enable_messages('error');publish()
        if svp_passthrough(active) then mp.osd_message('SVP：已达到 59.94fps 目标，保留原帧，无需运动估计',4) end
    end
    return true
end
local function reset(keep_visual)
    cancel_attempt()
    mp.set_property_native('vf',filters_for({}))
    local kept=shaders_without_owned()
    add_ordered_output_tail(kept,keep_visual and visual_shader or nil)
    mp.set_property_native('glsl-shaders',kept)
    active,stable_active,owned_shaders={},{},{}
    blocked_script_upscale=nil
    adaptive_owned_id,ai_owned_id,ai_blocked=nil,nil,false
    adaptive_runtime.owned=false
    ai_runtime.owned=false
    ai_runtime.blocked=false
    if clear_specializations then clear_specializations() end
    local restored,restore_err=restore_options({'interpolation','video-sync'})
    if not keep_visual then
        local visual_ok,visual_err=reset_visual()
        if not visual_ok then
            restored=false
            restore_err=restore_err~='' and restore_err..'\n'..visual_err or visual_err
        end
    else sync_visual_shader(false) end
    state,last_error,warning=restored and '未启用' or '失败',restore_err,''; publish()
end
-- 视界 vision_video.lua 的几何路由；仅替换本脚本拥有的着色器。
local nscale_loaded,nscale=pcall(dofile,expand('~~/script-modules/vision-nscale.lua'))
if not nscale_loaded or type(nscale)~='table' then
    nscale={route=function() return nil,'module-missing' end}
end
local function nscale_input(profile)
    local vp=mp.get_property_native('video-params') or {}
    local dec=mp.get_property_native('video-dec-params') or {}
    local track=mp.get_property_native('current-tracks/video',{}) or {}
    local stereo=mp.get_property_native('user-data/mvc-3d/state',{}) or {}
    local dovi_profile=tonumber(track['dolby-vision-profile'] or vp['dolby-vision-profile'])
    if dovi_profile and dovi_profile<=0 then dovi_profile=nil end
    return {profile=profile,w=vp.w,h=vp.h,rotate=vp.rotate,gamma=dec.gamma or vp.gamma,
        matrix=dec.colormatrix or vp.colormatrix,levels=vp.colorlevels,osd=mp.get_property_native('osd-dimensions'),
        dovi_profile=dovi_profile,
        dovi_paired=track['dolby-vision-paired']==true or vp['dolby-vision-paired']==true,
        stereo3d=stereo.active==true,tunnel=mp.get_property_bool('dovi-tunnel',false)}
end
local function nscale_plan_key(plan,why)
    return plan and ('%s>%s>%dx%d>%dx%d'):format(plan.profile,plan.signal,plan.source[1],plan.source[2],
        plan.target[1],plan.target[2]) or '-'..tostring(why)
end
local function nscale_shader(profile)
    local plan,why=nscale.route(nscale_input(profile))
    if not plan then
        nscale_status={state='waiting',reason=why,profile=profile,key=nscale_plan_key(nil,why)}
        return nil
    end
    local path=expand('~~/shaders/CB1_NScale/'..plan.model)
    if not plan.exact then
        local cache=expand('~~/cache')
        local target=utils.join_path(cache,mp.get_property('pid')..'-'..nscale.cache_name(plan))
        if not nscale_files[target] or not utils.file_info(target) then
            local ok,err=pcall(function()
                local text=assert(store.read(path))
                assert(store.ensure_directory(cache))
                assert(store.write(target,nscale.specialize(plan,text)))
            end)
            if not ok then
                mp.msg.warn('CB1 NScale: '..tostring(err))
                nscale_status={state='waiting',reason='error',profile=profile,key=nscale_plan_key(plan)}
                return nil
            end
            nscale_files[target]=true
            mp.msg.info(('CB1 NScale: %s %s %dx%d -> %dx%d, specialized %s'):format(profile,plan.signal,
                plan.source[1],plan.source[2],plan.target[1],plan.target[2],target))
        end
        path=target
    end
    nscale_status={state='running',profile=profile,signal=plan.signal,exact=plan.exact,tier=plan.tier,
        source=plan.source[1]..'x'..plan.source[2],output=plan.target[1]..'x'..plan.target[2],
        shader=path:match('[^/\\]+$'),key=nscale_plan_key(plan)}
    return path
end
clear_specializations=function()
    for file in pairs(nscale_files) do
        if not owned_shaders[file] and os.remove(file) then nscale_files[file]=nil end
    end
end
mp.register_event('shutdown',function() owned_shaders={};clear_specializations() end)
local function upscale_block_reason()
    local stereo=mp.get_property_native('user-data/mvc-3d/state',{}) or {}
    if stereo.active==true then return '3d' end
    if mp.get_property_bool('dovi-tunnel',false) then return 'tv-led' end
    local vp=mp.get_property_native('video-params',{}) or {}
    local track=mp.get_property_native('current-tracks/video',{}) or {}
    local profile=tonumber(track['dolby-vision-profile'] or vp['dolby-vision-profile'])
    if vp.colormatrix=='dolbyvision' or (profile and profile>0)
        or vp['dolby-vision-paired']==true
        or track['dolby-vision-paired']==true then return 'dv' end
end
local function remove_script_upscale_filter()
    local kept={}
    local changed=false
    for _,filter in ipairs(list('vf')) do
        if filter.label=='quality-upscale' then changed=true else kept[#kept+1]=filter end
    end
    if not changed then return true end
    return mp.set_property_native('vf',kept)
end
local function rebuild_without_owned_shaders()
    local chain=shaders_without_owned()
    add_ordered_output_tail(chain,visual_shader)
    return mp.set_property_native('glsl-shaders',chain)
end
local function select_preset(id,from_rule)
    if id=='rife' then id='rife-dml' end
    local p=by_id[id]
    if not p then return end
    if not mp.get_property_native('video-params') then mp.osd_message('请先打开视频',3); return end
    if p.group=='memc' and is_ai_preset(id) and ai_core and capability then
        local check=ai_core.validate_preset(id,capability,{})
        if not check.ok then
            ai_runtime.state,ai_runtime.reason,ai_runtime.detail='fallback',check.reason,check.detail
            ai_runtime.preset,ai_runtime.backend=id,check.backend or ''
            ai_runtime.missing=check.missing or {}
            ai_runtime.owned=ai_owned_id~=nil
            publish()
            mp.osd_message('AI 补帧不可用：'..tostring(check.detail or check.reason)..'\n保持当前处理链',4)
            return false
        end
    end
    warn_color()
    if p.shader then
        if not from_rule then manual,automatic=true,false end
        cancel_attempt()
        local blocked=upscale_block_reason()
        blocked_script_upscale=nil
        local path
        if blocked then
            if p.shader==true then
                nscale_status={state='waiting',reason=blocked,profile=id,key=nscale_plan_key(nil,blocked)}
            end
        elseif p.shader==true then path=nscale_shader(id)
        else path=expand('~~/shaders/'..p.shader) end
        local r,present=shaders_without_owned(),false
        for _,item in ipairs(r) do if item==path then present=true end end
        if path and not present then r[#r+1]=path end
        add_ordered_output_tail(r,visual_shader)
        local previous_chain=list('glsl-shaders')
        local ok,err=mp.set_property_native('glsl-shaders',r)
        if not ok then state,last_error='失败',tostring(err); publish(); return end
        if active.upscale then
            local filter_ok,filter_err=remove_script_upscale_filter()
            if not filter_ok then
                mp.set_property_native('glsl-shaders',previous_chain)
                state,last_error='失败','切换着色器超分时无法移除脚本超分：'..tostring(filter_err)
                publish();return
            end
            active.upscale,stable_active.upscale=nil,nil
        end
        owned_shaders,active.shader=path and {[path]=not present} or {},id
        clear_specializations()
        stable_active.shader=id
        state,last_error=path and '已添加' or '待机',''; publish()
        if blocked then
            mp.osd_message('超分待机：'..(blocked=='3d' and '3D 转换中' or blocked=='tv-led' and 'TV-led 直通中' or '杜比视界片源'),3)
        end
        if p.shader==true then return end
        if not blocked then mp.osd_message('已添加：'..p.title..(warning~='' and '\n'..warning or ''),4) end
        return
    end
    if p.group=='upscale' and upscale_block_reason() then
        cancel_attempt()
        local filter_ok,filter_err=remove_script_upscale_filter()
        if not filter_ok then state,last_error='失败',tostring(filter_err);publish();return false end
        if next(owned_shaders) then rebuild_without_owned_shaders() end
        owned_shaders={}
        active.upscale,stable_active.upscale=nil,nil
        active.shader,stable_active.shader=nil,nil
        blocked_script_upscale=id
        if not from_rule then manual,automatic=true,false end
        state,last_error='待机','';publish()
        mp.osd_message('超分待机：'..(upscale_block_reason()=='3d' and '3D 转换中' or upscale_block_reason()=='tv-led' and 'TV-led 直通中' or '杜比视界片源'),3)
        return true
    end
    -- 同一方案保持幂等；上游变化时保留补帧并一次重建管理链。
    if active[p.group]==id and not (p.group=='upscale' and active.shader)
        and not (id=='svp' and svp_passthrough(active)) then
        for _,f in ipairs(list('vf')) do
            if f.enabled~=false and f.label=='quality-'..p.group then publish();return end
        end
    end
    local selection=copy(active); selection[p.group]=id
    if p.group=='upscale' then selection.shader=nil end
    local previous_shader=active.shader
    if not apply_filters(selection,p.title) then return end
    if p.group=='upscale' then stable_active.shader=nil end
    if p.group=='upscale' and not from_rule then manual,automatic=true,false end
    if p.group=='upscale' and next(owned_shaders) then
        local ok,err=rebuild_without_owned_shaders()
        if ok then
            owned_shaders,active.shader,stable_active.shader={},nil,nil
        else
            msg.error('移除旧着色器超分失败：'..tostring(err))
            -- 保留单一后端，移除刚启用的脚本超分并恢复原着色器选择。
            remove_script_upscale_filter()
            active.upscale,stable_active.upscale=nil,nil
            state,last_error='失败','无法切换到脚本超分，已恢复着色器超分'
            if previous_shader and by_id[previous_shader] then select_preset(previous_shader,true) end
            publish()
        end
    end
end
local function disable_group(group,next_mode)
    if group:match('^shader%-') then
        if not adaptive_selecting then manual,automatic=true,false end
        blocked_script_upscale=nil
        cancel_attempt()
        local ok,err=rebuild_without_owned_shaders()
        if not ok then state,last_error='失败',tostring(err); publish(); return end
        owned_shaders={}; active.shader=nil;stable_active.shader=nil
        if not adaptive_selecting then
            adaptive_owned_id=nil;adaptive_runtime.owned=false
        end
        clear_specializations()
        sync_visual_shader(false); publish(); return
    end
    group=group:gsub('^vs%-',''):gsub('^nv%-','')
    if group=='upscale' then blocked_script_upscale=nil end
    if group=='memc' and not active.memc then
        -- 关闭内置补帧不应重建正在运行的其他视频滤镜。
        local ok,err=set_interpolation(false)
        if not ok then interpolation_error(err);return false end
        if not ai_selecting and opt_bool(o.ai_auto,false) then ai_blocked=true end
        if not attempt and not (active.upscale or active.denoise or active.shader) then
            state,last_error='未启用',''
        end
        publish()
        return true
    end
    local selection=copy(active); selection[group]=nil
    local ok=apply_filters(selection,'关闭此类增强',next_mode)
    if ok and group=='memc' and not ai_selecting then
        ai_owned_id=nil;ai_runtime.owned=false
        if opt_bool(o.ai_auto,false) then ai_blocked=true end
        publish()
    end
    return ok
end
mp.register_script_message('quality-select',function(id,from_rule)
    if id=='rife' then id='rife-dml' end
    local p=by_id[id]
    local ok=select_preset(id,from_rule)
    local owner_changed=false
    if not from_rule and p then
        if p.group=='memc' and active.memc==id then
            ai_owned_id=nil;ai_runtime.owned=false;owner_changed=true
        elseif p.group=='upscale'
            and ((p.shader and active.shader==id) or (p.script and active.upscale==id)) then
            adaptive_owned_id=nil;adaptive_runtime.owned=false;owner_changed=true
        end
    end
    if owner_changed then publish() end
    return ok
end)
mp.register_script_message('quality-menu',function(group)
    group=group or 'upscale'
    local category=group:gsub('^nv%-',''):gsub('^vs%-',''):gsub('^shader%-','')
    local close_group=group
    if group=='upscale' then close_group=active.upscale and 'vs-upscale' or 'shader-upscale' end
    local items={{title='关闭此类增强',value={'script-message','quality-disable',close_group}}}
    if category=='memc' then
        items[#items+1]={title='mpv 轻量插值',value={'script-message','quality-interpolation'},selectable=true,
            active=interpolation_mode()==true}
        if mp.get_property_native('option-info/motion-algo') then
            items[#items+1]={title='mpv 运动补偿',value={'script-message','quality-interpolation','motion'},
                selectable=true,active=interpolation_mode()=='motion'}
        end
    elseif category=='denoise' then
        items[#items+1]={title='去色带',value={'script-message','quality-deband'},selectable=true,
            active=mp.get_property_bool('deband',false)}
    end
    for _,p in ipairs(presets) do
        local belongs=p.group==category
        if group:match('^nv%-') then belongs=belongs and p.title:find('NVIDIA',1,true)~=nil end
        if group:match('^vs%-') then belongs=belongs and p.script~=nil end
        if group:match('^shader%-') or group=='upscale' then belongs=belongs and p.shader~=nil end
        if belongs then items[#items+1]={title=p.title,value={'script-message','quality-select',p.id},
            hint='点击直接启用',selectable=true,active=active[p.shader and 'shader' or category]==p.id} end
    end
    mp.commandv('script-message-to','uosc','open-menu',utils.format_json({type='quality-'..group,title='画质处理',items=items}))
end)
mp.register_script_message('quality-shader-preset',function(profile)
    if not profile or not (profile:match('^Preset%-') or profile:match('^Anime4K%-')) then return end
    if not mp.get_property_native('video-params') then mp.osd_message('请先打开视频',3); return end
    warn_color()
    local _,err=mp.command_native({'apply-profile',profile})
    if err then state,last_error='失败',tostring(err); publish(); return end
    reapply_owned_visual()
    manual,automatic=true,false
    adaptive_owned_id=nil;adaptive_runtime.owned=false
    owned_shaders={}; for _,path in ipairs(list('glsl-shaders')) do
        if path~=visual_shader and not path:find('display-tune.glsl',1,true) then owned_shaders[path]=true end
    end
    sync_visual_shader(false)
    active.shader=profile;stable_active.shader=profile; state,last_error='已添加',''; publish()
    mp.osd_message('已添加：'..profile..(warning~='' and '\n'..warning or ''),4)
end)
mp.register_script_message('quality-shader-command',function(command)
    if type(command)~='string' then return end
    warn_color()
    manual,automatic=true,false
    adaptive_owned_id=nil;adaptive_runtime.owned=false
    local external={};for _,path in ipairs(shaders_without_owned()) do external[path]=true end
    local ok,result,err=pcall(mp.command,command)
    if not ok or err then state,last_error='失败',tostring(err or result);msg.error(last_error)
    else
        owned_shaders={}
        for _,path in ipairs(list('glsl-shaders')) do
            if path~=visual_shader and not is_calibration_shader(path) and not external[path] then owned_shaders[path]=true end
        end
        active.shader=next(owned_shaders) and (command:match('apply%-profile%s+([^;%s]+)') or '手动 Shader') or nil
        stable_active.shader=active.shader
        if state~='启用中' then state,last_error='已添加','' end
    end
    sync_visual_shader(false)
    publish(); if warning~='' then mp.osd_message(warning,4) end
end)
mp.register_script_message('quality-clear-shaders',function()
    manual,automatic=true,false
    local keep={}
    if visual_shader then keep[#keep+1]=visual_shader end
    for _,path in ipairs(list('glsl-shaders')) do if is_calibration_shader(path) then keep[#keep+1]=path end end
    mp.set_property_native('glsl-shaders',keep)
    owned_shaders={}; active.shader=nil;stable_active.shader=nil
    adaptive_owned_id=nil;adaptive_runtime.owned=false
    clear_specializations()
    sync_visual_shader(false); publish()
end)
mp.register_script_message('quality-clear-filters',function()
    cancel_attempt()
    local keep={}
    for _,filter in ipairs(list('vf')) do
        if filter.label=='dv-static' or filter.label=='dv-base' then keep[#keep+1]=filter end
    end
    mp.set_property_native('vf',keep)
    active.denoise,active.upscale,active.memc=nil,nil,nil
    stable_active=copy(active)
    ai_owned_id,adaptive_owned_id=nil,nil
    ai_runtime.owned,adaptive_runtime.owned=false,false
    local restored,restore_err=restore_options({'interpolation','video-sync'})
    state,last_error=restored and '未启用' or '失败',restore_err;publish()
end)
mp.register_script_message('quality-disable',function(group) disable_group(group) end)
mp.register_script_message('quality-reset',function()
    manual,automatic=true,false
    reset(false)
    if opt_bool(o.ai_auto,false) then ai_blocked=true end
    if refresh_ai then refresh_ai() end
    if refresh_adaptive then refresh_adaptive() end
    publish()
end)
mp.register_script_message('quality-cancel',function() if attempt then fail_attempt('用户取消启用') end; cancel_attempt() end)
mp.register_script_message('quality-interpolation',function(request)
    local target=true
    if request=='motion' then
        target='motion'
    elseif request and request~='' and request~='yes' then
        interpolation_error('未知的播放器插值模式：'..request)
        return
    end
    if not active.memc and interpolation_mode()==target then target=false end
    if target=='motion' then
        if not mp.get_property_native('option-info/motion-algo') then
            interpolation_error('当前核心不支持运动补偿，请同时更新基础包和配置包')
            return
        end
        local vo=mp.get_property_native('current-vo')
        if vo and vo~='gpu-next' then
            interpolation_error('运动补偿需要 gpu-next 渲染器')
            return
        end
    end
    if active.memc then
        -- 卸下 VS 与启用内置补帧必须共同成功，写入失败时一并恢复。
        if not disable_group('memc',target) then return end
    else
        local ok,err=set_interpolation(target)
        if not ok then interpolation_error(err);return end
    end
    if opt_bool(o.ai_auto,false) then ai_blocked=true end
    if not attempt then
        last_error=''
        state=(target or active.upscale or active.denoise or active.shader) and '已添加' or '未启用'
    end
    local label=target=='motion' and 'mpv 运动补偿' or target and 'mpv 轻量插值' or '已关闭补帧'
    if target and (mp.get_property_native('video-target-params/cb1-mapping')
        or (mp.get_property_bool('dovi-tunnel',false)
            and mp.get_property_native('video-params/colormatrix')=='dolbyvision')) then
        label=label..'已选择，当前杜比视界映射保留原帧'
    end
    mp.osd_message(label,1.5)
    publish()
end)
mp.register_script_message('quality-deband',function()
    local _,err=set_visual('deband',not mp.get_property_bool('deband',false))
    if err then msg.error('切换去色带失败：'..tostring(err)) end
    publish()
end)
mp.register_script_message('visual-set',function(key,value)
    local ok,err=set_visual(tostring(key or ''),value)
    if not ok then msg.warn('视觉选项设置失败：'..tostring(err));mp.osd_message('视觉选项无效：'..tostring(key),3);return end
    local label=key=='temperature' and '色温 '..tostring(value)..'K' or tostring(key)..' = '..tostring(value)
    mp.osd_message((visual_exports.active and '已应用：' or '已保存（当前路线不启用 SDR 效果）：')..label,3)
end)
mp.register_script_message('visual-reset',function(key)
    if key and key~='' then
        local known=false
        for _,name in ipairs(visual_order) do if name==key then known=true;break end end
        if not known then return end
    else key=nil end
    local ok,err=reset_visual(key)
    if not ok then msg.error('恢复视觉选项失败：'..err);mp.osd_message('恢复视觉选项失败：'..err,4)
    else mp.osd_message(key and ('已恢复默认：'..key) or '已恢复全部视觉选项',3) end
end)
mp.register_script_message('visual-cycle',function(key)
    local choices=visual_choices[key];if not choices then return end
    local current=key=='sigmoid-upscaling' and ((mp.get_property_native('sigmoid-upscaling')==true or mp.get_property_native('sigmoid-upscaling')=='yes') and 'yes' or 'no')
        or key=='deband' and (mp.get_property_bool('deband',false) and 'yes' or 'no') or visual[key]
    local index=0
    for position,item in ipairs(choices) do if visual_same(item,current) then index=position;break end end
    set_visual(key,choices[index%#choices+1])
end)
mp.register_script_message('visual-status',function()
    local reason={['no-video']='未打开视频',hdr='HDR 输出由色管处理',['tv-led']='TV-led 直通，保持原样'}
    local note=reason[visual_exports.waiting] or (visual_exports.active and 'SDR 输出生效' or '无效果')
    mp.osd_message(string.format('视觉：色温 %gK · 锐化 %.2f · 降噪 %.3f · %s',
        visual_exports.temperature or 0,visual_exports.detail or 0,visual_exports.denoise or 0,note),4)
end)
mp.register_script_message('quality-performance',function(value)
    if not performance_profiles[value] then return end
    local _,err=mp.command_native({'apply-profile',performance_profiles[value]})
    if err then msg.error('色度重建应用失败：'..tostring(err)); return end
    performance=value
    reapply_owned_visual()
    local file,save_err=io.open(preferences_path,'w')
    if file then file:write(utils.format_json({performance=value}));file:close()
    else msg.error('保存色度重建偏好失败：'..tostring(save_err)) end
    publish();mp.osd_message('色度重建：'..performance_names[value],3)
end)
-- 只订阅实际加载错误；不会为菜单启动子进程。
mp.enable_messages('error')
mp.register_event('log-message',function(event)
    if not attempt or attempt.generation~=generation then return end
    local prefix=event.prefix or ''
    if prefix:find('vapoursynth',1,true) and (event.text or ''):match('^initialized%.%s*$') then
        attempt.initialized=attempt.initialized+1
        if attempt.initialized>=attempt.expected and not attempt.errors then
            attempt.ready=true
            if attempt.ai and attempt.ai.warmup then
                attempt.ai.warmup:mark_initialized(mp.get_time())
                ai_runtime.warmup_phase=attempt.ai.warmup.phase
            end
        end
        return
    end
    if event.level~='error' and event.level~='fatal' then return end
    if prefix:find('vapoursynth',1,true) or prefix:find('ffmpeg',1,true) and (event.text or ''):find('vapoursynth',1,true) then
        local op=attempt
        op.errors=op.errors or {}
        op.errors[#op.errors+1]=(event.text or '实际滤镜加载失败'):gsub('%s+$','')
        if not op.error_timer then
            -- 收齐实际初始化的 traceback，避免只显示通用的第一行。
            op.error_timer=mp.add_timeout(0.05,function()
                if attempt==op then fail_attempt(table.concat(op.errors,'\n')) end
            end)
        end
    end
end)
complete_attempt=function()
    if attempt and attempt.ready and not attempt.errors and not attempt.completed then
        if attempt.ai and attempt.ai.warmup then
            local measured=mp.get_property_number('estimated-vf-fps',0) or 0
            local result=attempt.ai.warmup:step(mp.get_time(),measured,playback_pause_sample())
            ai_runtime.warmup_phase=attempt.ai.warmup.phase
            ai_runtime.warmup_seconds=tonumber(attempt.ai.warmup.duration) or 0
            if result.action=='fallback' then
                fail_attempt('AI 补帧预热失败：'..tostring(result.reason))
                return
            elseif result.phase~='ready' then
                return
            end
        end
        stop_attempt_timer(attempt)
        attempt.completed=true
        stable_active=copy(active);last_error=attempt.restore_error or ''
        state=last_error=='' and '已添加' or '失败'
        if attempt.ai then
            ai_runtime.state=last_error=='' and 'active' or 'failed'
            ai_runtime.reason=last_error=='' and 'cadence-confirmed' or 'restore-failed'
            ai_runtime.detail=last_error=='' and '已确认 AI 补帧输出帧率' or last_error
            ai_runtime.preset=attempt.ai.preset
            ai_runtime.warmup_phase=attempt.ai.warmup.phase
            ai_runtime.warmup_seconds=tonumber(attempt.ai.warmup.duration) or 0
            ai_runtime.owned=ai_owned_id~=nil
        end
        publish();mp.enable_messages('error')
        mp.osd_message('已添加：'..attempt.title..(warning~='' and '\n'..warning or ''),4)
    end
end
mp.register_event('playback-restart',complete_attempt)
-- 同帧率滤镜可能只重配置输出，不触发帧率变化或再次播放启动。
mp.register_event('video-reconfig',complete_attempt)
mp.observe_property('estimated-vf-fps','number',function(_,value)
    if value and value>0 and state=='启用中' then complete_attempt() end
end)
mp.register_event('start-file',function() reset(true) end)
mp.register_event('end-file',function() reset(true) end)
mp.register_event('shutdown',function()
    cancel_attempt()
    if visual_shader then os.remove(visual_shader);visual_shader=nil end
end)
-- 默认明确应用 HQ；退役低功耗偏好自动回到默认档。
do
    local _,err
    for _,profile in ipairs(mp.get_property_native('profile-list',{})) do
        if profile.name==performance_profiles[performance] then
            _,err=mp.command_native({'apply-profile',profile.name});break
        end
    end
    if err then msg.error('恢复色度重建失败：'..tostring(err)) end
end
apply_saved_visual()
sync_visual_shader(true)
-- 完整参数包含会逐帧变化的场景元数据，甚至可能带 NaN。仅比较上面
-- visual_target 使用的字段，变化时再读取当前完整状态，避免依赖通知顺序。
for _,name in ipairs({'video-params','video-target-params','video-out-params','current-tracks/video'}) do
    local present,gamma,matrix,profile,paired,bright
    mp.observe_property(name,'native',function(_,value)
        local p=value or {}
        local high=(tonumber(p['max-luma']) or 0)>203.5
        if present==(value~=nil) and gamma==p.gamma and matrix==p.colormatrix and
           profile==p['dolby-vision-profile'] and paired==p['dolby-vision-paired'] and bright==high then return end
        present,gamma,matrix=value~=nil,p.gamma,p.colormatrix
        profile,paired,bright=p['dolby-vision-profile'],p['dolby-vision-paired'],high
        sync_visual_shader(false)
    end)
end
for _,name in ipairs({'dovi-tunnel','inverse-tone-mapping','glsl-shaders'}) do
    mp.observe_property(name,'native',function() sync_visual_shader(false) end)
end

-- 视界 vision_video.lua 的三个分流条件。手动选择只覆盖当前片，切片恢复规则。
local function folder()
    local path=mp.get_property('path',''):gsub('^file://','')
    if path=='' then return end
    if path:match('^%a[%w+.-]*://') then
        local base=path:gsub('[?#].*$',''):gsub('\\','/'):gsub('/+$','')
        local directory=base:match('^(.*)/[^/]+$') or base
        return directory~='' and directory:lower() or nil
    end
    if not path:match('^%a:') and not path:match('^[/\\]') then path=utils.join_path(mp.get_property('working-directory',''),path) end
    return (utils.split_path(path):gsub('\\','/'):lower():gsub('/+$',''))
end
local function choose(t)
    local id
    if rules.mode=='resolution' and t.w and t.h then id=(t.w>=1920 or t.h>=1080) and 'hd' or 'sd'
    elseif rules.mode=='fps' then
        local fps=mp.get_property_number('container-fps',0)
        if fps>0 then id=fps>30.01 and 'fast' or 'slow' end
    elseif rules.mode=='folder' and rules.path then
        local dir=folder()
        if dir and (dir..'/'):sub(1,#rules.path+1)==rules.path..'/' then id='folder' end
    end
    return id and rules[id] and rules[id]~='default' and rules[id] or rules.base
end
local function follow()
    local blocked=upscale_block_reason()
    local id=active.shader
    local active_preset=id and by_id[id] or nil
    if blocked then
        if active.upscale then
            cancel_attempt()
            blocked_script_upscale=active.upscale
            local filter_ok,filter_err=remove_script_upscale_filter()
            if filter_ok then
                active.upscale,stable_active.upscale=nil,nil
                state,last_error='待机',''
                publish()
            else
                msg.error('暂停脚本超分失败：'..tostring(filter_err))
            end
        end
        if active.shader and next(owned_shaders) then
            local ok,err=rebuild_without_owned_shaders()
            if ok then
                owned_shaders={}
                clear_specializations()
                if (id=='nscale' or id=='nscale-fast') then
                    nscale_status={state='waiting',reason=blocked,profile=id,key=nscale_plan_key(nil,blocked)}
                end
                state,last_error='待机',''
                publish()
            else
                msg.error('暂停超分着色器失败：'..tostring(err))
            end
        end
        return
    end
    if blocked_script_upscale and not active.upscale then
        local wanted=blocked_script_upscale
        blocked_script_upscale=nil
        local p=by_id[wanted]
        if p then
            local selection=copy(active)
            selection.upscale=wanted
            apply_filters(selection,p.title)
            return
        end
    end
    -- 脚本超分由自身提供互斥选择，自动规则不得在其上覆盖着色器超分。
    if not manual and active.upscale then return end
    if not manual and rules.enabled
        and not (opt_bool(o.adaptive_enabled,false) and opt_bool(o.adaptive_superres,false)) then
        local t=nscale_input('nscale')
        if not t.w or not t.h then return end
        local wanted=choose(t)
        if wanted=='artcnn' or wanted=='fsrcnnx' then
            local o=t.osd or {}
            if not o.w or (o.w-(o.ml or 0)-(o.mr or 0)<=t.w and o.h-(o.mt or 0)-(o.mb or 0)<=t.h) then wanted='off' end
        end
        if wanted=='off' then
            if automatic then disable_group('shader-upscale');manual=false end
            return
        end
        if wanted~=id then automatic=true;select_preset(wanted,true);return end
    end
    if not active_preset or not active_preset.shader then return end
    local owned_by_adaptive=adaptive_owned_id~=nil and active.shader==adaptive_owned_id
    local automatic_reapply=automatic or owned_by_adaptive
    if id=='nscale' or id=='nscale-fast' then
        local key=nscale_plan_key(nscale.route(nscale_input(id)))
        if not nscale_status or nscale_status.key~=key then select_preset(id,automatic_reapply) end
    elseif not next(owned_shaders) then
        select_preset(id,automatic_reapply)
    end
end
mp.register_script_message('upscale-rule',function(key,value)
    if key=='enabled' then
        if value~='yes' and value~='no' then return end
        value=value=='yes'
    elseif key=='mode' then
        if not ({same=true,resolution=true,fps=true,folder=true})[value] then return end
    elseif key=='path' then
        value=folder()
        if not value then mp.osd_message('当前媒体没有可用的文件夹路径');return end
    elseif not ({base=true,sd=true,hd=true,fast=true,slow=true,folder=true})[key] or
        not (value=='off' or (value=='default' and key~='base') or by_id[value] and by_id[value].shader) then return end
    local old=rules[key]
    rules[key]=value
    local ok,err=store.write(rule_path,utils.format_json(rules))
    if not ok then rules[key]=old;msg.error(tostring(err));return end
    if rules.enabled then manual=false end
    if refresh_adaptive then refresh_adaptive() end
    local adaptive_mode=rules.enabled
        and opt_bool(o.adaptive_enabled,false) and opt_bool(o.adaptive_superres,false)
    if rules.enabled then
        if not adaptive_mode then follow() end
    elseif automatic and active.shader then
        disable_group('shader-upscale')
    end
    publish()
end)
local resize
local function schedule()
    if resize then resize:kill() end
    resize=mp.add_timeout(.25,function()
        resize=nil
        if refresh_ai then refresh_ai() end
        if refresh_adaptive then refresh_adaptive() end
        follow()
    end)
end
mp.register_event('start-file',function() manual,automatic=false,false end)
mp.register_event('file-loaded',schedule)
local guard_timer
local function guard_changed()
    if guard_timer then guard_timer:kill() end
    guard_timer=mp.add_timeout(0,function()
        guard_timer=nil
        if refresh_ai then refresh_ai() end
        if refresh_adaptive then refresh_adaptive() end
        follow()
    end)
end
for _,name in ipairs({'container-fps','osd-dimensions','video-params/w','video-params/h','video-params/rotate',
        'video-params/gamma','video-params/colormatrix','video-params/colorlevels',
        'video-params/dolby-vision-profile','video-dec-params/gamma','video-dec-params/colormatrix',
        'current-tracks/video'}) do
    mp.observe_property(name,'native',schedule)
end
for _,name in ipairs({'user-data/mvc-3d/state','dovi-tunnel'}) do
    mp.observe_property(name,'native',guard_changed)
end

-- G8 / G12 运行时：默认关闭全部自动策略，只在本脚本拥有的对象上降级。
local VALID_TIER_REQUEST = {
    auto=true, low=true, balanced=true, medium=true, high=true,
}
local adaptive_guard_obj, adaptive_guard_level, adaptive_source_key = nil, 1, ''
local ai_guard_obj = nil

local function normalize_tier_request(value)
    local requested=tostring(value or ''):lower()
    return VALID_TIER_REQUEST[requested] and requested or 'auto'
end

local function path_exists(path)
    if type(utils.file_info)~='function' then return false end
    local ok,info=pcall(utils.file_info,path)
    return ok and type(info)=='table' and (info.is_file==true or info.is_dir==true)
end

local function refresh_capabilities()
    if not gpu_capability_core then
        capability={
            detected=false,gpu='unknown',gpu_index=-1,gpu_memory=0,
            tier='balanced',class='balanced',vendor='unknown',
            backends={},presets={},available_backends={},
            fallback={mvt={ready=false,state='missing',reason='探测模块缺失',missing={}}},
        }
        capabilities=capability
        return false
    end
    local adapters={}
    if gpu_adapters_module and type(gpu_adapters_module.read)=='function' then
        local ok,result=pcall(gpu_adapters_module.read)
        if ok and type(result)=='table' then adapters=result end
    end
    local configured=mp.get_property('d3d11-adapter','') or ''
    local ok,result=pcall(gpu_capability_core.inspect,{
        root=expand('~~exe_dir/'),
        config_root=expand('~~/'),
        exists=path_exists,
        adapters=adapters,
        configured_adapter=configured,
        unknown_tier='balanced',
    })
    if ok and type(result)=='table' then
        capability=result
    else
        capability={
            detected=false,gpu='unknown',gpu_index=-1,gpu_memory=0,
            tier='balanced',class='balanced',vendor='unknown',
            backends={},presets={},available_backends={},
            fallback={mvt={ready=false,state='missing',reason='能力探测失败',missing={}}},
        }
    end
    capabilities=capability
    capability_ready_at=mp.get_time()
    return true
end

local function pass_cost(passes)
    local ns=0
    if type(passes)=='table' then
        for _,pass in ipairs(passes) do
            ns=ns+(tonumber(pass.avg) or tonumber(pass.last) or 0)
        end
    end
    return ns
end
local function render_ratio()
    local fps=mp.get_property_number('estimated-vf-fps',0) or 0
    if fps<=0 then fps=mp.get_property_number('container-fps',0) or 0 end
    fps=fps*math.max(0.01,mp.get_property_number('speed',1) or 1)
    local passes=mp.get_property_native('vo-passes')
    if type(passes)~='table' then return nil end
    local fresh=pass_cost(passes.fresh)
    if fresh<=0 then return nil end
    local mode=interpolation_mode()
    if mode or active.memc then
        local display=mp.get_property_number('display-fps',0) or 0
        if display<=0 then display=mp.get_property_number('estimated-display-fps',0) or 0 end
        if mode=='motion' then
            -- 每个源帧只处理一次，运动补偿的合成与输出才按屏幕刷新率执行。
            if fps>0 and display>0 and mp.get_property_bool('display-sync-active',false) then
                local blend=pass_cost(passes.redraw)
                local motion=pass_cost(passes.motion)
                return ((fresh+motion)*fps+blend*display)/1e9
            end
        elseif display>0 then fps=display end
    end
    if fps<=0 then return nil end
    return fresh*fps/1e9
end

local function playback_sample()
    return {
        paused=mp.get_property_bool('pause',false),
        seeking=mp.get_property_bool('seeking',false),
        core_idle=mp.get_property_bool('core-idle',false),
        paused_for_cache=mp.get_property_bool('paused-for-cache',false),
        drops=mp.get_property_number('frame-drop-count',0) or 0,
        mistimed=mp.get_property_number('mistimed-frame-count',0) or 0,
        vo_delayed=mp.get_property_number('vo-delayed-frame-count',0) or 0,
        ratio=render_ratio(),
        avsync=mp.get_property_number('avsync',0) or 0,
        time_pos=mp.get_property_number('time-pos',nil),
        speed=mp.get_property_number('speed',1) or 1,
    }
end

local function video_snapshot()
    local vp=mp.get_property_native('video-params')
    if type(vp)~='table' or not vp.w or not vp.h then return {exists=false} end
    local video_id=mp.get_property_native('vid')
    if video_id==0 or video_id=='no' then return {exists=false} end
    local track=mp.get_property_native('current-tracks/video',{}) or {}
    local dec=mp.get_property_native('video-dec-params',{}) or {}
    local stereo=mp.get_property_native('user-data/mvc-3d/state',{}) or {}
    local gamma=tostring(vp.gamma or dec.gamma or ''):lower()
    local profile=tonumber(track['dolby-vision-profile'] or vp['dolby-vision-profile'])
    if profile and profile<=0 then profile=nil end
    local container_fps=mp.get_property_number('container-fps',0) or 0
    local estimated_fps=mp.get_property_number('estimated-vf-fps',0) or 0
    local width=tonumber(vp.w) or 0
    local height=tonumber(vp.h) or 0
    local target_w,target_h=width,height
    local osd=mp.get_property_native('osd-dimensions')
    if type(osd)=='table' and osd.w and osd.h and osd.ml and osd.mr and osd.mt and osd.mb then
        local visible_w=osd.w-osd.ml-osd.mr
        local visible_h=osd.h-osd.mt-osd.mb
        if visible_w>0 and visible_h>0 then
            target_w,target_h=visible_w,visible_h
            if (tonumber(vp.rotate) or 0)%180==90 then target_w,target_h=target_h,target_w end
        end
    end
    local bitrate=mp.get_property_number('video-bitrate',0) or 0
    local bpppf=0
    if bitrate>0 and width>0 and height>0 and container_fps>0 then
        bpppf=bitrate/(width*height*container_fps)
    end
    return {
        exists=true,
        w=width,h=height,
        target_w=target_w,target_h=target_h,
        fps=container_fps>0 and container_fps or estimated_fps,
        container_fps=container_fps,
        estimated_fps=estimated_fps,
        gamma=gamma,hdr=gamma=='pq' or gamma=='hlg',
        primaries=tostring(vp.primaries or ''):lower(),
        colormatrix=tostring(vp.colormatrix or ''):lower(),
        dolby_vision=vp.colormatrix=='dolbyvision' or (profile~=nil and profile>0)
            or vp['dolby-vision-paired']==true or track['dolby-vision-paired']==true,
        stereo=stereo.active==true,
        tv_led=mp.get_property_bool('dovi-tunnel',false),
        interlaced=mp.get_property_bool('video-frame-info/interlaced',false),
        image=track.image==true or track.albumart==true,
        speed=mp.get_property_number('speed',1) or 1,
        backward=mp.get_property('play-direction','forward')=='backward',
        bitrate_bpppf=bpppf,
    }
end

local function available_backend_text()
    if not capability or type(capability.available_backends)~='table' then return '' end
    return table.concat(capability.available_backends,',')
end

local function apply_adaptive_profile(id)
    adaptive_selecting=true
    automatic=true
    if id=='off' then
        disable_group('shader-upscale')
        adaptive_owned_id=nil
    else
        select_preset(id,true)
        if active.shader==id then adaptive_owned_id=id end
    end
    adaptive_selecting=false
    manual=false
    automatic=true
end

refresh_adaptive=function()
    local enabled=opt_bool(o.adaptive_enabled,false)
    local requested=normalize_tier_request(o.adaptive_tier)
    local superres_requested=opt_bool(o.adaptive_superres,false)
    local guard_enabled=opt_bool(o.adaptive_guard,false)
    local superres_enabled=enabled and superres_requested and rules.enabled==true
    adaptive_runtime.enabled=enabled
    adaptive_runtime.superres_requested=superres_requested
    adaptive_runtime.superres_enabled=superres_enabled
    adaptive_runtime.tier_requested=requested
    adaptive_runtime.guard_enabled=guard_enabled
    if not adaptive_core or not capability then
        adaptive_runtime.state='disabled'
        adaptive_runtime.reason='module-missing'
        adaptive_runtime.detail='自适应策略模块不可用，保持原有画质'
        adaptive_runtime.profile='off'
        adaptive_runtime.owned=false
        publish()
        return
    end

    local video=video_snapshot()
    local manual_active=manual
    local plan=adaptive_core.plan({
        capability=capability,
        video=video.exists and video or nil,
        manual=manual_active,
        rules_active=rules.enabled,
        ai_active=is_ai_preset(active.memc),
    },{
        enabled=enabled,
        tier=requested,
        superres=superres_enabled,
        guard=guard_enabled,
        protect_4k=opt_bool(o.adaptive_protect_4k,true),
        protect_hdr=opt_bool(o.adaptive_protect_hdr,false),
        recover=opt_bool(o.adaptive_recover,false),
    })

    local source_key=video.exists and (video.w..'x'..video.h..'@'..string.format('%.3f',video.fps or 0)) or ''
    if source_key~=adaptive_source_key then
        adaptive_source_key=source_key
        adaptive_guard_level=1
    end
    if plan.state=='active' and plan.level and plan.level>0 then
        adaptive_guard_level=math.max(plan.level,adaptive_guard_level)
        if adaptive_guard_level>#plan.ladder then adaptive_guard_level=#plan.ladder end
    end

    local owned_active=adaptive_owned_id~=nil and active.shader==adaptive_owned_id
    local can_manage=plan.state=='active' and superres_enabled and not manual_active
    local release_state=plan.state=='disabled' or plan.state=='standby' or plan.state=='protected'
    if plan.state=='manual' and adaptive_owned_id then
        -- 用户显式接管后只解除所有权，不反向删除用户刚选择的着色器。
        adaptive_owned_id=nil
        owned_active=false
    end

    if can_manage then
        local entry=plan.ladder and plan.ladder[adaptive_guard_level] or nil
        local desired=entry and entry.id or plan.profile
        if desired=='off' then
            if adaptive_owned_id then apply_adaptive_profile('off') end
            plan.state,plan.reason,plan.detail='standby','guard-off','性能保护已关闭自适应超分'
        elseif active.shader~=desired then
            apply_adaptive_profile(desired)
        elseif adaptive_owned_id==nil then
            adaptive_owned_id=desired
        end
    elseif owned_active and not manual_active and release_state then
        apply_adaptive_profile('off')
    end

    adaptive_runtime.gpu=capability.gpu or 'unknown'
    adaptive_runtime.gpu_index=tonumber(capability.gpu_index) or -1
    adaptive_runtime.gpu_memory=tonumber(capability.gpu_memory) or 0
    adaptive_runtime.vendor=capability.vendor or 'unknown'
    adaptive_runtime.gpu_class=plan.gpu_class or capability.class or 'balanced'
    adaptive_runtime.tier=plan.tier or capability.tier or 'balanced'
    adaptive_runtime.tier_requested=requested
    adaptive_runtime.superres_requested=superres_requested
    adaptive_runtime.superres_enabled=superres_enabled
    adaptive_runtime.state=plan.state
    adaptive_runtime.reason=plan.reason or ''
    adaptive_runtime.detail=plan.detail or ''
    adaptive_runtime.profile=(adaptive_owned_id and active.shader==adaptive_owned_id)
        and active.shader or 'off'
    adaptive_runtime.suggested=plan.suggested or 'off'
    adaptive_runtime.ladder=plan.ladder or {}
    adaptive_runtime.level=plan.state=='active' and adaptive_guard_level or (plan.level or 0)
    adaptive_runtime.guard_level=plan.state=='active'
        and math.max(0,adaptive_guard_level-(plan.level or 1)) or 0
    adaptive_runtime.guard_state=guard_enabled and adaptive_guard_obj
        and adaptive_guard_obj.state or 'idle'
    adaptive_runtime.owned=adaptive_owned_id~=nil and active.shader==adaptive_owned_id
    adaptive_runtime.pixel_rate=plan.pixel_rate or 0
    adaptive_runtime.recommendations=plan.recommendations or adaptive_runtime.recommendations
    publish()
end

local function copy_array(source)
    local result={}
    for index,value in ipairs(source or {}) do result[index]=value end
    return result
end

local function ai_missing_details(plan,capability_value)
    local missing={}
    local preset=plan.preset and capability_value.presets
        and capability_value.presets[plan.preset] or nil
    local backend=plan.backend and capability_value.backends
        and capability_value.backends[plan.backend] or nil
    if preset and preset.missing then missing=copy_array(preset.missing)
    elseif backend and backend.missing then missing=copy_array(backend.missing) end
    return missing
end

local normalize_ai_backend, normalize_ai_fallback
local function set_ai_from_plan(plan,active_matches)
    local state=plan.state or 'disabled'
    if active_matches and state=='ready' then state='active' end
    ai_runtime.state=state
    ai_runtime.reason=plan.reason or ''
    ai_runtime.detail=plan.detail or ''
    ai_runtime.backend=plan.backend or ''
    ai_runtime.backend_requested=plan.backend_requested or normalize_ai_backend(o.ai_backend)
    ai_runtime.preset=plan.preset or ''
    ai_runtime.label=plan.label or ''
    ai_runtime.fallback=plan.fallback or normalize_ai_fallback(o.ai_fallback)
    ai_runtime.available=capability and #(capability.available_backends or {})>0 or false
    ai_runtime.available_backends=available_backend_text()
    ai_runtime.missing=ai_missing_details(plan,capability or {})
    ai_runtime.blocked=ai_blocked
    ai_runtime.owned=ai_owned_id~=nil and active.memc==ai_owned_id
end

normalize_ai_backend=function(value)
    if ai_core then return ai_core.normalize_backend(value) end
    local text=tostring(value or ''):lower()
    return ({auto=true,directml=true,tensorrt=true,ncnn=true})[text] and text or 'auto'
end

normalize_ai_fallback=function(value)
    if ai_core then return ai_core.normalize_fallback(value) end
    local text=tostring(value or ''):lower()
    if text=='mvt' then return 'mvt' end
    return 'native'
end

local function stop_ai_owned(reason)
    if not ai_owned_id then return end
    ai_selecting=true
    if active.memc==ai_owned_id then
        disable_group('memc')
    end
    ai_selecting=false
    ai_owned_id=nil
    ai_runtime.owned=false
    if not opt_bool(o.ai_auto,false) then manual=false end
end

refresh_ai=function()
    local auto=opt_bool(o.ai_auto,false)
    local backend_requested=normalize_ai_backend(o.ai_backend)
    local fallback=normalize_ai_fallback(o.ai_fallback)
    ai_runtime.auto=auto
    ai_runtime.backend_requested=backend_requested
    ai_runtime.fallback=fallback
    ai_runtime.guard_enabled=opt_bool(o.ai_guard,false)
    ai_runtime.available=capability and #(capability.available_backends or {})>0 or false
    ai_runtime.available_backends=available_backend_text()
    ai_runtime.blocked=ai_blocked
    if not ai_core or not capability then
        ai_runtime.state='disabled'
        ai_runtime.reason='module-missing'
        ai_runtime.detail='AI 补帧管理模块不可用，保持现有滤镜'
        ai_runtime.owned=false
        publish()
        return
    end

    local owned_active=ai_owned_id~=nil and active.memc==ai_owned_id
    if not auto and owned_active then
        stop_ai_owned('auto-off')
        owned_active=false
    end
    local manual_active=(active.memc~=nil or interpolation_mode()~=false) and not owned_active
    local active_preset=manual_active and active.memc or nil
    local preset_cap=active_preset and capability.presets and capability.presets[active_preset] or nil
    local video=video_snapshot()
    local plan_video=copy(video)
    if plan_video.exists and not (active.memc and is_ai_preset(active.memc)) then
        if (plan_video.estimated_fps or 0)>0 then plan_video.fps=plan_video.estimated_fps end
    end
    local plan=ai_core.plan({
        capability=capability,
        video=plan_video.exists and plan_video or nil,
        video_ready=plan_video.exists==true,
        manual_active=manual_active,
        manual_preset=active_preset or '',
        manual_backend=preset_cap and preset_cap.backend or (active_preset=='mvt' and 'mvt' or ''),
        manual_label=active_preset and by_id[active_preset] and by_id[active_preset].title or '',
        blocked=ai_blocked,
    },{
        auto=auto,
        backend=backend_requested,
        fallback=fallback,
        protect_4k=opt_bool(o.ai_protect_4k,true),
        allow_hdr=opt_bool(o.ai_allow_hdr,false),
    })

    if plan.state=='ready' and auto and not manual_active and not ai_blocked then
        if active.memc~=plan.preset then
            ai_selecting=true
            select_preset(plan.preset,true)
            ai_selecting=false
        end
        if active.memc==plan.preset then
            ai_owned_id=plan.preset
            manual=false
        end
    elseif plan.state=='fallback' and auto and not manual_active then
        if owned_active and active.memc~=nil and not (plan.managed and plan.preset=='mvt' and active.memc=='mvt') then
            stop_ai_owned('plan-fallback')
        end
        if plan.managed and plan.preset=='mvt' and active.memc~=nil and active.memc~='mvt' and not ai_blocked then
            stop_ai_owned('switch-fallback')
        end
        if plan.managed and plan.preset=='mvt' and active.memc==nil and not ai_blocked then
            select_preset('mvt',true)
            if active.memc=='mvt' then ai_owned_id='mvt' end
        end
    elseif plan.state=='disabled' and owned_active then
        stop_ai_owned('disabled')
    end

    local active_matches=ai_owned_id~=nil and active.memc==ai_owned_id
    set_ai_from_plan(plan,active_matches)
    if active_matches and plan.state=='ready' then
        if attempt and attempt.ai and attempt.ai.preset==active.memc and not attempt.completed then
            ai_runtime.state='warmup'
            ai_runtime.warmup_phase=attempt.ai.warmup.phase
        elseif ai_runtime.warmup_phase~='failed' then
            ai_runtime.state='active'
            ai_runtime.owned=true
        end
    elseif plan.state=='manual' then
        ai_runtime.state='manual'
        ai_runtime.preset=active.memc or ''
        ai_runtime.backend=preset_cap and preset_cap.backend or (active.memc=='mvt' and 'mvt' or '')
        ai_runtime.label=active.memc and by_id[active.memc] and by_id[active.memc].title or ''
        if active.memc and not is_ai_preset(active.memc) then ai_runtime.warmup_phase='idle' end
    elseif ai_blocked then
        ai_runtime.blocked=true
        ai_runtime.state=ai_runtime.state=='disabled' and 'disabled' or 'fallback'
    end
    publish()
end

local function adaptive_guard_tick()
    if not adaptive_guard_obj or not opt_bool(o.adaptive_enabled,false)
        or not opt_bool(o.adaptive_guard,false) or not rules.enabled
        or not opt_bool(o.adaptive_superres,false) then return end
    if not adaptive_owned_id or active.shader~=adaptive_owned_id then return end
    local action=adaptive_guard_obj:step(playback_sample(),mp.get_time())
    local state=adaptive_guard_obj.state or 'stable'
    if adaptive_runtime.guard_state~=state then
        adaptive_runtime.guard_state=state
        publish()
    end
    if not action then return end
    if action.action=='downgrade' then
        local next_level,next_id=adaptive_core.next_level(adaptive_runtime.ladder,adaptive_guard_level,1)
        adaptive_guard_level=next_level
        apply_adaptive_profile(next_id)
        adaptive_runtime.state='guard'
        adaptive_runtime.reason=action.reason or 'overload'
        adaptive_runtime.detail='连续过载，已降低自适应画质'
        adaptive_runtime.guard_state='cooldown'
        adaptive_runtime.guard_level=math.max(0,next_level-1)
    elseif action.action=='recover' and opt_bool(o.adaptive_recover,false) and adaptive_guard_level>1 then
        local previous_level,previous_id=adaptive_core.next_level(adaptive_runtime.ladder,adaptive_guard_level,-1)
        adaptive_guard_level=previous_level
        apply_adaptive_profile(previous_id)
        adaptive_runtime.state='active'
        adaptive_runtime.reason='recovered'
        adaptive_runtime.detail='负载回落，已恢复一级自适应画质'
        adaptive_runtime.guard_level=math.max(0,previous_level-1)
    end
    adaptive_runtime.profile=(adaptive_owned_id and active.shader==adaptive_owned_id)
        and active.shader or 'off'
    adaptive_runtime.level=adaptive_guard_level
    adaptive_runtime.owned=adaptive_owned_id~=nil and active.shader==adaptive_owned_id
    publish()
    if refresh_adaptive then refresh_adaptive() end
end

local function ai_fallback_after_guard(action)
    local attempted=active.memc
    local fallback=normalize_ai_fallback(o.ai_fallback)
    ai_blocked=true
    ai_runtime.blocked=true
    ai_runtime.reason='runtime-overload'
    ai_runtime.detail='连续实时过载，已结束本文件 AI 补帧'
    ai_runtime.warmup_phase='idle'
    stop_ai_owned('overload')
    if active.memc then
        ai_selecting=true
        disable_group('memc')
        ai_selecting=false
    end
    local selected='native'
    if fallback=='mvt' and capability and capability.fallback and capability.fallback.mvt
        and capability.fallback.mvt.ready==true then
        select_preset('mvt',true)
        if active.memc=='mvt' then
            ai_owned_id='mvt'
            selected='mvt'
        end
    end
    ai_runtime.state='fallback'
    ai_runtime.preset=attempted or ''
    ai_runtime.fallback=selected
    ai_runtime.owned=selected~='native'
    ai_runtime.guard_state='cooldown'
    publish()
    mp.osd_message('AI 补帧已回退：'..(action.reason or 'runtime-overload')..'，保持原帧率播放',4)
    if refresh_adaptive then refresh_adaptive() end
    return true
end

local function ai_guard_tick()
    if not ai_guard_obj or not opt_bool(o.ai_guard,false) then return end
    if not active.memc or not is_ai_preset(active.memc) or ai_blocked then return end
    local action=ai_guard_obj:step(playback_sample(),mp.get_time())
    local state=ai_guard_obj.state or 'stable'
    if ai_runtime.guard_state~=state then
        ai_runtime.guard_state=state
        publish()
    end
    if action and action.action=='fallback' then ai_fallback_after_guard(action) end
end

if adaptive_core and mp.add_periodic_timer then
    adaptive_guard_obj=adaptive_core.new_guard({
        interval=tonumber(o.adaptive_guard_interval) or 2,
        start_delay=tonumber(o.adaptive_guard_start_delay) or 8,
        change_cooldown=tonumber(o.adaptive_guard_change_cooldown) or 8,
        bad_samples=tonumber(o.adaptive_guard_bad_samples) or 2,
        good_samples=tonumber(o.adaptive_guard_good_samples) or 15,
        recover=opt_bool(o.adaptive_recover,false),
        drop_delta=tonumber(o.adaptive_guard_drop_delta) or 2,
        mistimed_delta=tonumber(o.adaptive_guard_mistimed_delta) or 3,
        avsync=tonumber(o.adaptive_guard_avsync) or 0.25,
        progress_ratio=tonumber(o.adaptive_guard_progress_ratio) or 0.85,
    })
    mp.add_periodic_timer(math.max(0.5,tonumber(o.adaptive_guard_interval) or 2),adaptive_guard_tick)
end
if ai_core and mp.add_periodic_timer then
    ai_guard_obj=ai_core.new_guard({
        interval=tonumber(o.ai_guard_interval) or 2,
        start_delay=tonumber(o.ai_guard_start_delay) or 8,
        change_cooldown=tonumber(o.ai_guard_change_cooldown) or 8,
        bad_samples=tonumber(o.ai_guard_bad_samples) or 2,
        drop_only_samples=tonumber(o.ai_guard_drop_only_samples) or 5,
        drop_delta=tonumber(o.ai_guard_drop_delta) or 3,
        mistimed_delta=tonumber(o.ai_guard_mistimed_delta) or 5,
        avsync=tonumber(o.ai_guard_avsync) or 0.20,
        progress_ratio=tonumber(o.ai_guard_progress_ratio) or 0.82,
    })
    mp.add_periodic_timer(math.max(0.5,tonumber(o.ai_guard_interval) or 2),ai_guard_tick)
end

local function switch_value(value,current)
    local text=tostring(value or ''):lower()
    if text=='' or text=='toggle' then return not current end
    if text=='on' or text=='yes' or text=='true' or text=='1' then return true end
    if text=='off' or text=='no' or text=='false' or text=='0' then return false end
    return nil
end

-- 仅保存用户在菜单中修改的字段，探测和保护回退不覆盖偏好。
local function save_policy(key)
    if not key or not store.update_options then return end
    local ok,err=store.update_options(expand('~~/script-opts/quality.conf'),{[key]=o[key]})
    if not ok then msg.error('画质偏好保存失败：'..tostring(err)) end
end

mp.register_script_message('quality-adaptive',function(action,value)
    if not action or action=='' then return end
    local changed=false
    if action=='state' then
        local next_value=switch_value(value,opt_bool(o.adaptive_enabled,false))
        if next_value~=nil then o.adaptive_enabled=next_value;changed=true end
    elseif action=='tier' then
        if VALID_TIER_REQUEST[tostring(value or ''):lower()] then
            o.adaptive_tier=tostring(value):lower();changed=true
        end
    elseif action=='superres' then
        local next_value=switch_value(value,opt_bool(o.adaptive_superres,false))
        if next_value~=nil then o.adaptive_superres=next_value;changed=true end
    elseif action=='guard' then
        local next_value=switch_value(value,opt_bool(o.adaptive_guard,false))
        if next_value~=nil then o.adaptive_guard=next_value;changed=true end
    elseif action=='refresh' then
        refresh_capabilities();changed=true
    end
    if not changed then return end
    save_policy(({state='adaptive_enabled',tier='adaptive_tier',superres='adaptive_superres',guard='adaptive_guard'})[action])
    refresh_adaptive()
    follow()
    publish()
    if action=='state' then
        mp.osd_message('自适应画质：'..(opt_bool(o.adaptive_enabled,false) and '开启' or '关闭'),2)
    elseif action=='superres' then
        mp.osd_message('自适应超分：'..(opt_bool(o.adaptive_superres,false) and '允许' or '关闭'),2)
    elseif action=='guard' then
        mp.osd_message('自适应性能保护：'..(opt_bool(o.adaptive_guard,false) and '开启' or '关闭'),2)
    end
end)

mp.register_script_message('quality-ai',function(action,value)
    if not action or action=='' then return end
    local changed=false
    if action=='state' then
        local text=tostring(value or ''):lower()
        local next_value
        if text=='off' or text=='no' or text=='false' or text=='0' then next_value=false
        elseif text=='auto' or text=='on' or text=='yes' or text=='true' or text=='1' then next_value=true
        elseif text=='toggle' or text=='' then next_value=not opt_bool(o.ai_auto,false) end
        if next_value~=nil then o.ai_auto=next_value;changed=true end
    elseif action=='guard' then
        local next_value=switch_value(value,opt_bool(o.ai_guard,false))
        if next_value~=nil then o.ai_guard=next_value;changed=true end
    elseif action=='fallback' then
        local text=tostring(value or ''):lower()
        if text=='native' or text=='off' or text=='mvt' then o.ai_fallback=text;changed=true end
    elseif action=='retry' then
        ai_blocked=false;ai_runtime.blocked=false;changed=true
    elseif action=='refresh' then
        refresh_capabilities();changed=true
    end
    if not changed then return end
    save_policy(({state='ai_auto',guard='ai_guard',fallback='ai_fallback'})[action])
    refresh_ai()
    refresh_adaptive()
    publish()
    if action=='state' then
        mp.osd_message('AI 补帧自动管理：'..(opt_bool(o.ai_auto,false) and '自动' or '关闭'),2)
    elseif action=='guard' then
        mp.osd_message('AI 补帧保护回退：'..(opt_bool(o.ai_guard,false) and '开启' or '关闭'),2)
    elseif action=='fallback' then
        mp.osd_message('AI 补帧回退目标：'..normalize_ai_fallback(o.ai_fallback),2)
    end
end)

local function reset_file_guards()
    ai_blocked=false
    adaptive_guard_level=1
    adaptive_source_key=''
    ai_runtime.blocked=false
    ai_runtime.guard_state='idle'
    adaptive_runtime.guard_state='idle'
    if adaptive_guard_obj then
        adaptive_guard_obj:reset(mp.get_time(),tonumber(o.adaptive_guard_start_delay) or 8)
    end
    if ai_guard_obj then
        ai_guard_obj:reset(mp.get_time(),tonumber(o.ai_guard_start_delay) or 8)
    end
end
mp.register_event('start-file',reset_file_guards)
mp.register_event('end-file',reset_file_guards)
mp.register_event('playback-restart',function()
    if not attempt then schedule() end
end)
mp.observe_property('estimated-vf-fps','number',function(_,value)
    if value and value>0 and not attempt then schedule() end
end)

refresh_capabilities()
refresh_ai()
refresh_adaptive()
publish()
