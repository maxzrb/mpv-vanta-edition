-- 视界 1.38.14 的选择组与说明条协议。父项显示已选偏好，子项焦点独立。
local mp=require 'mp'
local utils=require 'mp.utils'
local visual_controls=require 'lib/visual_controls'
local numeric=require 'lib/number_editor'
local presets=dofile(mp.get_script_directory()..'/../../script-modules/vision-monitor-presets.lua')
local function state(name) return mp.get_property_native('user-data/'..name,{}) or {} end
local function header(title) return {title=title,selectable=false,bold=true,muted=true,separator=true} end
local function group(title,current,choices,command)
    local g={title=title,items={}}
    for _,c in ipairs(choices) do
        local on=tostring(current)==tostring(c[1]) or (tonumber(current) and tonumber(c[1]) and math.abs(tonumber(current)-tonumber(c[1]))<1e-6) or false
        if on then g.hint=c[2];g.description=c[3] and '当前 · '..c[3] or nil end
        local args={}
        for _,v in ipairs(command) do args[#args+1]=v end
        args[#args+1]=tostring(c[1])
        g.items[#g.items+1]={title=c[2],active=on,bold=on,keep_open=true,description=c[3],
            icon=on and 'radio_button_checked' or 'radio_button_unchecked',value=args}
    end
    if command[2]=='startup-format-logos-set' then return numeric(g,'logo',command[3],current) end
    if command[2]=='color-custom' then return numeric(g,'color',command[3],current) end
    if command[3]=='menu-appearance-set' then return numeric(g,'appearance',command[4],current) end
    return g
end
local function grouped(title,hint,groups)
    local out={title=title,hint=hint,items={}}
    for _,g in ipairs(groups) do
        table.insert(out.items,header(g.title))
        for _,v in ipairs(g.items) do table.insert(out.items,v) end
    end
    return out
end
local function numbers(values,suffix)
    local out={}
    for _,v in ipairs(values) do out[#out+1]={v,tostring(v)..(suffix or '')} end
    return out
end
local function logos()
    local s=state('startup-format-logos/settings')
    local function setting(title,key,choices)
        local val=s[key]
        if type(val)=='boolean' then val=val and 'yes' or 'no' end
        return group(title,val,choices,{'script-message','startup-format-logos-set',key})
    end
    local toggle={{'yes','显示'},{'no','不显示'}}
    local hint=s.enabled and (s.video and s.audio and '画面 + 音频' or s.video and '只显示画面' or s.audio and '只显示音频') or '关闭'
    local first=grouped('开播时显示格式标志',hint,{
        setting('画面格式（杜比视界、HDR10+、HDR10…）','video',{{'yes','显示','开播时显示画面格式'},{'no','不显示'}}),
        setting('音频格式（全景声、DTS:X、TrueHD…）','audio',toggle),
        setting('什么时候显示','mouse',{{'yes','开播时，移动鼠标时再显示','移动鼠标 48 像素后再次显示'},{'no','只在开播时','切换音轨时可单独显示新格式'}}),
        group('样式',s.style,{{'color','彩色徽章'},{'white','透明白图标'}},{'script-message','startup-format-logos-set-style'}),
    })
    first.id='界面 > 起播标识'
    local more=grouped('格式标志设置',s.position and (s.hold..' 秒') or nil,{
        setting('格式标志总开关','enabled',{{'yes','开启'},{'no','关闭'}}),
        setting('普通 SDR','sdr',toggle),setting('常见音频（AAC、PCM、FLAC…）','common_audio',toggle),
        setting('切换音轨时','audio_change',toggle),
        setting('位置','position',{{'top-left','左上'},{'top-right','右上'},{'bottom-left','左下'},{'bottom-right','右下'}}),
        setting('缩放','scale',numbers({0.75,1,1.25,1.5,2},' 倍')),setting('停留时间','hold',numbers({1,2,3,4,5,8,10},' 秒')),
        group('黑边检测',s.mode,{{'current','后瞻单路'},{'parallel','后瞻双路'},{'yaozhi','杳知视觉'},{'none','直接显示'}},{'script-message','startup-format-logos-set-mode'}),
    })
    if s.enabled==false then table.insert(first.items,1,more.items[2]);first.items[1].title='开启格式标志' end
    return first,more
end
local mapping={{'色调映射算法','tone-mapping',{{'auto', '自动', 'mpv 默认（spline），均衡；CB1 引擎处理杜比片源时固定用 Spline'},
                {'bt.2390', 'BT.2390', '采用 ITU-R BT.2390 曲线'},
                {'spline', 'Spline', '使用样条曲线映射亮度'},
                {'st2094-40', 'ST 2094-40', '使用逐场景动态元数据'},
                {'hable', 'Hable', '偏暗、对比强'},
                {'mobius', 'Mobius', '保留中间调'},
                {'clip', '截断', '超出部分直接截掉，亮处丢细节'}}},
    {'动态峰值检测','hdr-compute-peak',{{'auto', '自动', 'HQ 的 3FP HDR 转 SDR 使用片源峰值，其他路线跟随 mpv'},
                {'yes', '开', '按每帧实际亮度动态调整映射'},
                {'no', '关', '使用片源峰值元数据'}}},
    {'输出色彩空间提示','target-colorspace-hint-mode',{{'target', '按显示器能力 · 默认', '按显示器上报的峰值、黑位与原色构建输出目标，由播放器做色调和色域映射'},
                {'source', '按片源静态元数据', '按片源静态 HDR 元数据与原色输出，避免显示器 EDID 触发二次色域压缩'},
                {'source-dynamic', '按片源动态元数据', '按片源逐帧动态元数据输出，适合由支持动态元数据的电视处理'}}},
    {'色域映射算法','gamut-mapping-mode',{{'auto', '自动 · 感知映射', 'mpv 默认（感知映射），在目标色域内保留高饱和色彩层次'},
                {'clip', '截断 · 无色域压缩', '不做 3D 色域压缩，超出目标色域直接截断'},
                {'perceptual', '感知', '按人眼感知平滑压缩超出色域的饱和度'},
                {'relative', '相对色度', '保持目标色域内色彩不变，色域外按色度映射'},
                {'saturation', '饱和度', '优先保持相对饱和度关系'},
                {'desaturate', '去饱和', '超出色域的高饱和颜色向灰轴柔和退饱和'},
                {'darken', '压暗', '超出色域时先压暗亮度以保住饱和度'},
                {'linear', '线性', '按线性比例将源色域整体缩放到目标色域'}}},}
local function color_menu()
    local c,d=state('color-target'),state('dv-map')
    local custom=c.custom or {}
    local function setting(label,key,choices,default)
        return group(label,custom[key] or default or mp.get_property(key,'auto'),choices,{'script-message','color-custom',key})
    end
    local rows={header('HDR 与杜比视界输出'),
        setting('杜比视界输出','dv',{{'auto','自动','跟随当前色彩模式与桌面状态'},{'hdr','播放器映射 → HDR','在 HDR 桌面输出 HDR'},{'sdr','播放器映射 → SDR','在播放器内映射成 SDR'},{'tv-led','电视映射 · TV-led','NVIDIA HDMI · D3D11 全屏直出，字幕和菜单随画面合成'}},'auto'),
        setting('HDR 输出','hdr',{{'auto','自动','跟随当前显示器和桌面状态'},{'hdr','HDR 输出','由播放器按显示器亮度映射'},{'source','按片源输出 HDR10','使用片源亮度信息，关闭色调与色域压缩'},{'sdr','mpv 映射 → SDR'}},'auto'),
        setting('SDR 输出','sdr',{{'auto','自动'},{'sdr','保持 SDR'},{'hdr','mpv 原生转 HDR','在 HDR 桌面启用逆色调映射'}},'auto'),
        group('元数据优先级',d.preference or 'dynamic',{{'dynamic','杜比视界优先','保留杜比动态元数据'},{'static','HDR 优先','Profile 7、8 使用基础层，Profile 5 和 CB1 保留动态元数据'}},{'script-message-to','dv_map'}),
        setting('杜比视界映射引擎','dvmap',{{'auto','跟随色彩模式'},{'mpv','mpv','使用 libplacebo 映射'},{'cb1','CB1','按显示目标转 SDR 或 HDR10，保留杜比动态重建'}},'auto'),
        group('FEL 增强层合成',d.fel==false and 'no' or 'yes',{{'yes','合成','双层杜比视界使用基础层、增强层与 RPU'},{'no','不合成','保留基础层和 RPU'}},{'script-message-to','dv_map','compose-fel'}),
        header('显示器 · 独立配置')}
    if custom.dv=='tv-led' then
        table.insert(rows,3,setting('字幕与菜单亮度','dovi-tunnel-gui-peak',numbers({80,100,150,200,250,300,400},' nit'),200))
        rows[2].hint='TV-led · '..(c.tunnel or '待机')
    end
    local function add(row) rows[#rows+1]=row end
    if c.monitor_key then
        local profiles={}
        for _,p in ipairs(presets.list) do
            local hint,desc=presets.summary(p)
            profiles[#profiles+1]={p.id,p.label,desc}
        end
        add(group('显示器预设',c.preset,profiles,{'script-message','monitor-set','preset'}))
        local t=c.tune or {}
        local labels={gray='灰阶指数',warm='白平衡 · 冷暖',tint='白平衡 · 绿 / 品红',shadow='暗部提升',highlight='高光白点'}
        local groups={}
        for _,field in ipairs(presets.fields) do
            if not field.sdr or not presets.mode(c.tuning_mode).pq then
                local n=t[field.id] or field.neutral
                local row={title=string.format('%s · %.2f',labels[field.id],n),items={}}
                for _,step in ipairs({-1,1,0}) do
                    local value=step==0 and field.neutral or n+step/100
                    local disabled=value<field.low-1e-6 or value>field.high+1e-6
                    table.insert(row.items,{title=step==0 and '还原' or string.format('%+d',step),
                        hint=disabled and (step<0 and '已达下限' or '已达上限') or string.format('%.2f',value),
                        selectable=not disabled,muted=disabled,keep_open=true,
                        value={'script-message','monitor-set',field.id,step==0 and 'neutral' or step<0 and 'dec' or 'inc'}})
                end
                groups[#groups+1]=row
            end
        end
        local tune_menu=grouped('画面校准',presets.mode(c.tuning_mode).label,groups)
        table.insert(tune_menu.items,{title='还原本组校准',value='script-message monitor-set reset',keep_open=true})
        add(tune_menu)
    end
    add(setting('HDR 桌面 SDR 校正','desktop',{{'auto','自动校正','Windows 开启 HDR 时校正 SDR 暗部，SDR 桌面保持不变'},{'no','不校正','保留 SDR 片源码值'}},'auto'))
    add(header('HDR 色调映射'))
    for _,m in ipairs(mapping) do add(setting(m[1],m[2],m[3])) end
    add(header('全局调色'))
    local adjust={}
    for _,pair in ipairs({{'亮度','brightness'},{'对比度','contrast'},{'伽马','gamma'},{'饱和度','saturation'},{'色相','hue'}}) do
        local k=pair[2];local n=mp.get_property_number(k,0)
        local row={title=pair[1]..' · '..n,items={}}
        for _,delta in ipairs({-1,1,0}) do
            table.insert(row.items,{title=delta==0 and '还原' or string.format('%+d',delta),keep_open=true,
                value={'script-message','color-custom',k,delta==0 and '0' or delta<0 and 'dec' or 'inc'}})
        end
        table.insert(adjust,row)
    end
    local global=grouped('图像调校',nil,adjust)
    table.insert(global.items,{title='全部还原',value='script-message color-custom reset-adjust',keep_open=true})
    add(global)
    local dir=mp.command_native({'expand-path','~~/icc'})
    local icc={{'','关闭'},{'auto','系统 ICC'}};local lut={{'','关闭'}}
    for _,name in ipairs(utils.readdir(dir,'files') or {}) do
        local ext=name:lower():match('%.(%w+)$')
        local list=ext=='cube' and lut or (ext=='icc' or ext=='icm') and icc
        if list then table.insert(list,{utils.join_path(dir,name),name}) end
    end
    add(grouped('ICC / 3D LUT 校色',nil,{
        group('显示器 ICC',c.icc==true and 'auto' or c.icc or '',icc,{'script-message','color-icc'}),
        setting('片源 3D LUT','image-lut',lut),setting('输出 3D LUT','target-lut',lut),
        {title='校色文件',items={{title='打开校色目录',value={'script-message-to','uosc','open-color-dir'}}}},
    }))
    return {title='色彩管理',items=rows,leading_icon='palette',icon_color='FBBF24'}
end
local function policy_menu()
    local adaptive=state('adaptive-quality')
    local ai=state('ai-interpolation')
    local function switch(title,on,route,key)
        return group(title,on and 'on' or 'off',{{'off','关闭'},{'on','开启'}},{'script-message',route,key})
    end
    local gpu='quality-adaptive'
    local auto=switch('自适应画质',adaptive.enabled,gpu,'state')
    local motion=switch('自动补帧',ai.auto,'quality-ai','state')
    local groups={auto,
        group('显卡档位',adaptive.tier_requested or 'auto',{{'auto','自动'},{'low','低'},{'balanced','均衡'},{'medium','中'},{'high','高'}},
            {'script-message',gpu,'tier'}),
        switch('过载降档',adaptive.guard_enabled,gpu,'guard'),
        motion,switch('补帧过载保护',ai.guard_enabled,'quality-ai','guard'),
        group('补帧回退',ai.fallback or 'native',{{'native','原始帧率'},{'mvt','MVTools 二倍帧'}},{'script-message','quality-ai','fallback'})}
    local row=grouped('自适应画质与补帧',nil,groups)
    row.description=table.concat({(adaptive.gpu or ''):match('%S.*') or '自动检测',(ai.backend or ''):match('%S.*') or '自动选择后端'},' · ')
    table.insert(row.items,{title='重新检测显卡与模型',value='script-message quality-adaptive refresh; script-message quality-ai refresh'})
    table.insert(row.items,{title='重试补帧',value='script-message quality-ai retry'})
    return row
end
local function side_playlist()
    local preview=state('uosc/playlist-preview')
    local side=preview.enabled=='yes' and preview.side or 'off'
    local row=group('侧边播放列表',side,{{'off','关闭'},{'left','左侧悬停'},{'right','右侧悬停'}},
        {'script-message-to','uosc','playlist-preview-enable'})
    row.items[1].value={'script-message-to','uosc','playlist-preview-disable'}
    table.insert(row.items,{title='打开缩略图列表',value='script-message-to uosc playlist-preview-open'})
    return row
end
local function upscale_rules()
    local r=state('quality/rules')
    local function entry(title,key,values)
        return group(title,r[key] or 'default',values,{'script-message','upscale-rule',key})
    end
    local mode=entry('超分规则','mode',{{'same','统一预设'},{'resolution','按分辨率'},{'fps','按帧率'},{'folder','按文件夹'}})
    local options={{'off','关闭'},{'nscale','CB1 NScale'},{'nscale-fast','CB1 NScale Fast'},{'artcnn','ArtCNN'},{'fsrcnnx','FSRCNNX'}}
    local items={mode,entry('默认超分','base',options)}
    table.insert(options,1,{'default','跟随默认'})
    if r.mode=='resolution' then
        items[3]=entry('1080p 以下','sd',options);items[4]=entry('1080p 及以上','hd',options)
    elseif r.mode=='fps' then
        items[3]=entry('30 帧及以下','slow',options);items[4]=entry('30 帧以上','fast',options)
    elseif r.mode=='folder' then
        items[3]={title='使用当前文件夹',description=r.path or '包含子文件夹',value='script-message upscale-rule path current',keep_open=true}
        items[4]=entry('这个文件夹用','folder',options)
    end
    table.insert(items,1,group('自动超分',r.enabled and 'yes' or 'no',{{'no','关闭'},{'yes','开启'}},
        {'script-message','upscale-rule','enabled'}))
    if r.enabled then
        local adaptive=state('adaptive-quality')
        local gpu=group('按显卡档位选择模型',adaptive.superres_requested and 'on' or 'off',
            {{'off','关闭'},{'on','开启','开启自适应画质后按显卡档位选择'}},{'script-message','quality-adaptive','superres'})
        table.insert(items,gpu)
    end
    return {title='自动超分',hint=r.enabled and mode.hint or '关闭',items=items}
end
local rate=dofile(mp.get_script_directory()..'/../../script-modules/vision-refresh.lua')
local function rate_menu()
    local info=state('display-rate')
    if not info.hz then return end
    local prefs=info.settings
    local function setting(title,key,current,choices)
        return group(title,current,choices,{'script-message-to','display_rate','set',key})
    end
    local choices={{'keep','保持桌面刷新率'},{'follow','跟随影片帧率','优先匹配片源，缺少对应模式时选择整数倍'}}
    local skip,seen={},{}
    for _,hz in ipairs(info.modes) do
        choices[#choices+1]={tostring(hz),rate.label(hz)..' Hz'}
        local family=tostring(rate.family(hz))
        if not seen[family] then
            seen[family]=true
            local on=prefs.exclude and prefs.exclude[family] or false
            skip[#skip+1]={title=rate.family_label(hz)..' Hz',active=on,bold=on,keep_open=true,
                icon=on and 'radio_button_checked' or 'radio_button_unchecked',
                value={'script-message-to','display_rate','set','exclude',tostring(hz)}}
        end
    end
    local mode=setting('刷新率','mode',prefs.mode,choices)
    mode.description='当前 '..rate.label(info.hz)..' Hz · 首次切换后按 Enter 保留，Esc 还原'
    mode.items[#mode.items+1]=setting('切换时机','scope',prefs.scope,{{'fullscreen','仅全屏'},{'always','窗口与全屏'}})
    mode.items[#mode.items+1]=setting('兼容模式','compat',prefs.compat and 'yes' or 'no',{{'yes','开启','跳过低刷新率，优先使用当前整数倍模式'},{'no','关闭'}})
    mode.items[#mode.items+1]={title='自动切换时排除',items=skip}
    mode.items[#mode.items+1]={title='清除兼容记录',value='script-message-to display_rate set reset yes'}
    return mode
end
local function decoders(row)
    local policy=mp.get_property_native('user-data/decode-performance/hwdec-policy',mp.get_property('hwdec','no'))
    local notes={['auto-safe']='按驱动和编码选择硬件解码器',['auto-copy-safe']='自动选择硬解后端，解码后复制回内存',
        d3d11va='在显卡上直接解码和渲染，减少内存复制',nvdec='使用 NVIDIA 视频解码器',vulkan='使用 Vulkan Video 解码',
        no='由 CPU 解码，支持需要系统内存的滤镜'}
    local function walk(items)
        for _,item in ipairs(items) do
            if item.items then walk(item.items) else
                local name=tostring(item.value):match('decode%-performance%-hwdec%s+"?([%w%-]+)')
                if name then
                    local on=name==policy
                    item.checked=nil;item.bold=on;item.active=on;item.keep_open=true
                    item.icon=on and 'radio_button_checked' or 'radio_button_unchecked'
                    item.description=notes[name] or (name:find('copy') and '显卡解码后复制回内存，供软件滤镜处理' or '使用 '..item.title..' 解码')
                    if on then row.hint=item.title end
                end
            end
        end
    end
    walk(row.items)
    -- 常用后端放在首屏，其余选项保留在单独分组，避免软解落到滚动区外。
    local primary,extra={},{}
    local common={['auto-safe']=true,d3d11va=true,['d3d11va-copy']=true,nvdec=true,no=true}
    for _,item in ipairs(row.items) do
        local name=tostring(item.value):match('decode%-performance%-hwdec%s+"?([%w%-]+)')
        if item.items then
            for _,child in ipairs(item.items) do extra[#extra+1]=child end
        else
            local dest=common[name] and primary or extra
            item.separator=nil;dest[#dest+1]=item
        end
    end
    row.items=primary
    return {title='其他解码后端',items=extra}
end
local function copy(items,depth)
    local result={}
    for _,item in ipairs(items) do
        local r={}
        for k,v in pairs(item) do r[k]=v end
        if item.items and depth>0 then r.items=copy(item.items,depth-1) end
        result[#result+1]=r
    end
    return result
end
local function apply_managed_shortcut_hints(items, commands)
	if not commands then
		local state = mp.get_property_native('user-data/keybinding-manager/applied')
		if type(state) ~= 'table' or state.version ~= 1 or type(state.commands) ~= 'table' then return end
		commands = state.commands
	end
	for _, item in ipairs(items or {}) do
		local keys = type(item.value) == 'string' and commands[item.value]
		if type(keys) == 'table' then
			local hints = {}
			for _, key in ipairs(keys) do
				if type(key) == 'string' then hints[#hints + 1] = keybind_to_human(key) end
			end
			item.hint = #hints > 0 and table.concat(hints, ', ') or nil
		end
		if item.items then apply_managed_shortcut_hints(item.items, commands) end
	end
end
return function(original,appearance)
    local result={}
    local managed=mp.get_property_native('user-data/keybinding-manager/applied/commands')
    local tree=copy(original,managed and next(managed) and 12 or 0)
    if managed and next(managed) then apply_managed_shortcut_hints(tree,managed) end
    for _,row in ipairs(tree) do
        if row.title=='视频滤镜' then
            row.items=copy(row.items,0)
            for _,item in ipairs(row.items) do
                if item.title=='超分' and item.items then
                    item.items=copy(item.items,0)
                    local active=mp.get_property_native('user-data/quality/active/shader','off')
                    if active~='nscale' and active~='nscale-fast' then active='off' end
                    local ns=group('CB1 NScale',active,{{'nscale','NScale','真人片超分，按画面尺寸选择模型'},{'nscale-fast','NScale Fast','轻量模型，降低显卡负载'},{'off','关闭'}},{'script-message','quality-select'})
                    ns.items[3].value={'script-message','quality-disable','shader-upscale'}
                    ns.separator=true
                    table.insert(item.items,1,ns)
                    table.insert(item.items,1,upscale_rules())
                end
            end
        end
        if row.title=='导航' then
            row.items=copy(row.items,0)
            table.insert(row.items,side_playlist())
            table.insert(row.items,{title='片头片尾编辑',items={
                {title='编辑时间轴',value='script-message-to episode_preferences editor-edit',description='拖动起止点，Enter 保存，Esc 取消'},
                {title='撤销本次跳过',value='script-message-to episode_preferences editor-undo',
                    selectable=mp.get_property_native('user-data/skip-editor/can-undo',false)},
                {title='重新读取章节',value='script-message-to episode_preferences editor-refresh'}}})
            local episode=state('episode-preferences/state')
            table.insert(row.items,{title='追剧与选轨',hint=episode.tracks_enabled and '同季记忆' or nil,
                description='音轨和字幕语言顺序、同季选轨、片头片尾',icon='subscriptions',value='script-message-to episode_preferences menu'})
        end
        if row.title=='字幕' then
            row.items=copy(row.items,0)
            local memory=state('subtitle-memory/ref')
            if memory.path or memory.relative then
                table.insert(row.items,{title='外部字幕记忆',items={
                    {title='恢复已记忆字幕',description=memory.relative or memory.path,value='script-message-to episode_preferences restore-external'},
                    {title='清除本季记忆',value='script-message-to episode_preferences forget-subtitle-memory'}}})
            end
            table.insert(row.items,3,{title='智能匹配与双字幕',value='script-message-to subtitle_matcher menu'})
            table.insert(row.items,4,{title='字幕时间轴微调',value='script-message-to vision_sub_delay open',icon='schedule',separator=true})
        end
        if row.title=='视频' or row.title=='界面' or row.title=='画面' or row.title=='音频' then
            row.items=copy(row.items,0)
            for i,item in ipairs(row.items) do
                if item.title=='解码方式' then item.items=copy(item.items,1);table.insert(row.items,i+1,decoders(item))
                elseif item.title=='起播标识' then
                    local first,more=logos();row.items[i]=first;table.insert(row.items,i+1,more)
                elseif item.title=='右键菜单外观…' then
                    local groups={}
                    for _,a in ipairs(appearance) do
                        table.insert(groups,group(a[1],options[a[2]],a[3],{'script-message-to','uosc','menu-appearance-set',a[2]}))
                    end
                    row.items[i]=grouped('右键菜单外观',groups[3].hint,groups)
                end
            end
            if row.title=='音频' then
                table.insert(row.items,group('音乐播放模式',mp.get_property_native('user-data/music-mode/mode','off'),
                    {{'off','关闭'},{'loop','列表循环'},{'random','随机播放'},{'single','单曲循环'}},{'script-message-to','music_mode','set'}))
                local controls=state('audio-controls')
                table.insert(row.items,1,{title='升混与响度',hint=controls.upmix_label,icon='equalizer',
                    description='立体声升混、响度预设与逐声道测试',value='script-message-to audio_controls menu'})
                local vivid=state('av3a')
                if vivid.av3a then
                    table.insert(row.items,1,{title='AV3A 渲染与内容',hint=vivid.applied and ('内容 '..vivid.selected) or '全部',
                        description='原生 PCM、双耳 HRTF、7.1.4 扬声器与节目内容',value='script-message av3a-menu'})
                end
                table.insert(row.items,1,{title='空间升混与声场视图',hint=mp.get_property_native('user-data/spatial/generator-name'),value='script-message spatial-menu',icon='spatial_audio',description='音箱空间渲染 · PAD、DirAC 与声场对象视图'})
                local device={title='输出设备',hint=mp.get_property_native('user-data/audio-devices/device_label'),icon='speaker',
                    description='切换设备、重新连接和声道设置',value='script-message-to audio_devices menu'}
                local replaced=false
                for i,item in ipairs(row.items) do
                    if item.title=='输出设备' then row.items[i]=device;replaced=true;break end
                end
                if not replaced then table.insert(row.items,1,device) end
                table.insert(row.items,1,{title='BEQ 低频均衡',hint=mp.get_property_native('user-data/beq/label','关闭'),value='script-message-to beq menu',icon='graphic_eq'})
                table.insert(row.items,2,{title='VST3 音频插件',hint=mp.get_property_native('user-data/vst3/label','关闭'),value='script-message-to vst3 menu',icon='tune',separator=true})
            end
            if row.title=='界面' then
                table.insert(row.items,2,{title='底部控制栏按钮',value='script-binding uosc/controls-menu',icon='tune'})
                table.insert(row.items,3,{title='自定义快捷键',value='script-message-to keybinding_manager open',icon='keyboard',separator=true})
                table.insert(row.items,4,group('起播时的窗口',mp.get_property_native('user-data/auto-fullscreen/enabled','no'),
                    {{'no','保留窗口状态'},{'yes','全屏','播放视频时自动进入全屏'}},{'script-message-to','auto_fullscreen','set'}))
                table.insert(row.items,5,group('最小化时',mp.get_property_native('user-data/minimize-pause-resume/mode','continue'),
                    {{'continue','继续播放'},{'pause','暂停播放'},{'stop','停止播放'}},{'script-message-to','minimize_pause_resume','set-minimize-action'}))
                if mp.get_property_native('user-data/gamepad/available') then
                    table.insert(row.items,4,{title='手柄导航',icon='sports_esports',value='script-message-to gamepad_navigation menu'})
                end
            end
            if row.title=='视频' then
                table.insert(row.items,group('片源读取',mp.get_property_native('user-data/source-reading/mode','auto'),
                    {{'auto','自动','本地沿用播放器缓存，网络盘使用大缓存'},{'local','本地硬盘','预读上限 150 MiB'},{'net','网络盘','预读 60 秒，上限 1 GiB'}},{'script-message-to','source_reading','set'}))
                local stereo=state('mvc-3d/state')
                if stereo.mode then
                    local mode=group('输出格式',stereo.mode,{
                        {'auto','自动','跟随影片的双视图格式'},{'off','原始画面','关闭立体转换'},
                        {'2d_left','单眼 2D','只显示左眼画面'},{'sbs_full','全宽左右'},{'sbs_half','半宽左右'},
                        {'tab_full','全高上下'},{'tab_half','半高上下'},{'anaglyph','红青眼镜'},{'row_interleaved','行交错'}},
                        {'script-message','mvc-3d-set'})
                    local input=group('片源格式',stereo.manual_input or 'auto',{
                        {'auto','自动识别'},{'sbs2l','左右 · 左眼在左'},{'sbs2r','左右 · 右眼在左'},
                        {'ab2l','上下 · 左眼在上'},{'ab2r','上下 · 右眼在上'}},{'script-message','mvc-3d-input'})
                    local swap=group('左右眼',stereo.swap and 'yes' or 'no',{{'no','正常'},{'yes','交换'}},{'script-message','mvc-3d-swap'})
                    table.insert(row.items,{title='3D 立体播放',hint=mode.hint,items={mode,input,swap},
                        description=stereo.is_mvc and '蓝光 MVC 双视图' or '设置左右、上下或眼镜显示格式'})
                end
                local refresh=rate_menu()
                if refresh then table.insert(row.items,refresh) end
                table.insert(row.items,{title='光盘',value='script-message-to bluray_titles_menu menu',icon='album',description='标题、版本、蓝光导航和区码'})
            end
            if row.title=='画面' then
                for _,item in ipairs(row.items) do
                    if item.title=='窗口' and item.items then
                        item.items=copy(item.items,0)
                        for i,opt in ipairs(item.items) do
                            if opt.title=='置顶' then
                                item.items[i]=group('置顶',mp.get_property_native('user-data/window-controls/ontop-mode','off'),
                                    {{'off','关闭'},{'playing','播放时置顶'},{'always','始终置顶'}},{'script-message-to','window_controls','set-ontop-mode'})
                                item.items[i].description='Alt+T 切换置顶模式'
                            end
                        end
                    end
                end
                table.insert(row.items,1,policy_menu())
                table.insert(row.items,1,visual_controls())
                row.leading_icon='tune';row.icon_color='9CB8FF'
            end
        end
        if row.title=='导航' or row.title=='字幕' or row.title=='工具' then row.separator=true end
        result[#result+1]=row
        if row.title=='画面' then table.insert(result,color_menu()) end
    end
    return result
end
