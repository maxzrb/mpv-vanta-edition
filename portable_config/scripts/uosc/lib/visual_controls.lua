-- 图像处理菜单行；由 playback_settings.lua 按需加载，只读取状态并发送脚本消息。
local mp=require 'mp'

local function state(name)
    local value=mp.get_property_native('user-data/'..name,{})
    return type(value)=='table' and value or {}
end

local function table_or_empty(value)
    return type(value)=='table' and value or {}
end

local function same_value(left,right)
    local a,b=tonumber(left),tonumber(right)
    if a and b then return math.abs(a-b)<1e-9 end
    return tostring(left)==tostring(right)
end

local function yes_no(value)
    if value==true or value=='yes' then return 'yes' end
    return 'no'
end

local function header(title,description)
    return {title=title,description=description,selectable=false,bold=true,muted=true,separator=true}
end

local function choice_group(title,current,choices,command,fallback_description,numeric)
    local row={title=title,items={},description=fallback_description}
    local matched=false
    for _,choice in ipairs(choices) do
        local value,label,description=choice[1],choice[2],choice[3]
        local active=same_value(current,value)
        if active then matched=true end
        local args={}
        for _,part in ipairs(command) do args[#args+1]=part end
        args[#args+1]=tostring(value)
        row.items[#row.items+1]={
            title=label,
            active=active,
            bold=active,
            keep_open=true,
            description=description,
            icon=active and 'radio_button_checked' or 'radio_button_unchecked',
            value=args,
        }
        if active then
            row.hint=label
            row.description=description and ('当前 · '..description) or fallback_description
        end
    end
    if numeric then
        local shown=numeric.format(tonumber(current) or current)
        if not matched then
            row.hint=shown
            row.description='当前 · 非预设值 '..shown..'；'..numeric.range
        end
        local custom_active=not matched
        row.items[#row.items+1]={
            title=custom_active and ('自定义数值…（当前 '..shown..'）') or '自定义数值…',
            active=custom_active,
            bold=custom_active,
            keep_open=true,
            description=custom_active and ('当前 '..shown..' · '..numeric.range)
                or (numeric.range..' · 打开数值输入'),
            icon=custom_active and 'radio_button_checked' or 'radio_button_unchecked',
            value={'script-message-to','uosc','edit-number','visual',numeric.key,tostring(current)},
        }
    end
    return row
end

local function visual_command(key)
    return {'script-message','visual-set',key}
end

local function color_command(key)
    return {'script-message','color-custom',key}
end

return function()
    local quality=state('quality')
    local visual_state=state('video-visual')
    local color_state=state('color-target')
    local values=next(table_or_empty(visual_state.values)) and visual_state.values or table_or_empty(quality.visual)
    local effects=next(table_or_empty(visual_state.effects)) and visual_state.effects or table_or_empty(quality.visual_effects)
    local custom=table_or_empty(color_state.custom)
    local actual=table_or_empty(color_state.actual_settings)

    local function actual_property(key,default)
        local value=mp.get_property(key)
        if value==nil then value=values[key] end
        if value==nil then value=default end
        return value
    end

    local temperature=tonumber(values.temperature) or tonumber(effects.temperature) or 0
    local detail=tonumber(values.detail) or tonumber(effects.detail) or 0
    local denoise=tonumber(values.denoise) or tonumber(effects.denoise) or 0
    local scale=tostring(actual_property('scale','ewa_lanczossharp'))
    local cscale=tostring(actual_property('cscale','bilinear'))
    local dscale=tostring(actual_property('dscale','catmull_rom'))
    local antiring=tonumber(actual_property('scale-antiring',0.5)) or 0.5
    local sigmoid=yes_no(actual_property('sigmoid-upscaling',true))
    local deband=yes_no(actual_property('deband',false))
    local threshold=tonumber(actual_property('deband-threshold',48)) or 48
    local iterations=tonumber(actual_property('deband-iterations',1)) or 1
    local grain=tonumber(actual_property('deband-grain',16)) or 16
    local dither=custom['dither-depth'] or actual['dither-depth'] or mp.get_property('dither-depth','auto')
    if type(dither)=='boolean' then dither=dither and 'auto' or 'no' end
    dither=tostring(dither)

    local status
    if effects.active then
        status=string.format('SDR 输出 · 色温 %s · 锐化 %.2f · 降噪 %.3f',
            temperature>0 and (temperature..' K') or '关闭',detail,denoise)
    elseif effects.waiting=='hdr' then
        status='HDR 输出 · SDR 视觉参数暂停应用'
    elseif effects.waiting=='tv-led' then
        status='TV-led 直通 · SDR 视觉参数暂停应用'
    elseif effects.waiting=='no-video' then
        status=(temperature>0 or detail>0 or denoise>0)
            and '未加载视频 · 参数已保存' or '未加载视频'
    elseif effects.waiting=='error' then
        status='视觉效果着色器应用失败 · 查看 mpv 日志'
    elseif temperature>0 or detail>0 or denoise>0 then
        status=(mp.get_property_native('video-params') and '当前输出条件未启用 · 参数已保存')
            or '未加载视频 · 参数已保存'
    else
        status='当前无附加 SDR 视觉效果'
    end

    local items={
        header('SDR 输出效果','色温、锐化与降噪由生成着色器处理，仅在 SDR 输出时生效'),
        choice_group('色温',temperature,{
            {0,'关闭','不计算色温增益'},
            {4500,'4500 K','按 6500 K 参考白计算 4500 K RGB 增益'},
            {5500,'5500 K','按 6500 K 参考白计算 5500 K RGB 增益'},
            {6500,'6500 K','D65 参考白点，不改变色温'},
            {7500,'7500 K','按 6500 K 参考白计算 7500 K RGB 增益'},
            {9300,'9300 K','按 6500 K 参考白计算 9300 K RGB 增益'},
        },visual_command('temperature'),'仅用于 SDR 输出',
            {key='temperature',range='输入 0 或 3000–10000 的整数',format=function(v)
                return string.format('%d K',math.floor((tonumber(v) or 0)+.5))
            end}),
        choice_group('锐化',detail,{
            {0,'0.00 · 关闭','不附加锐化'},
            {.15,'0.15','边缘增强系数 0.15'},
            {.3,'0.30','边缘增强系数 0.30'},
            {.5,'0.50','边缘增强系数 0.50'},
        },visual_command('detail'),'3×3 双边加权边缘增强',
            {key='detail',range='输入 0–1',format=function(v) return string.format('%.2f',tonumber(v) or 0) end}),
        choice_group('降噪',denoise,{
            {0,'0.000 · 关闭','不附加空间降噪'},
            {.015,'0.015','空间降噪系数 0.015'},
            {.03,'0.030','空间降噪系数 0.030'},
            {.06,'0.060','空间降噪系数 0.060'},
        },visual_command('denoise'),'3×3 双边加权空间降噪',
            {key='denoise',range='输入 0–0.1',format=function(v) return string.format('%.3f',tonumber(v) or 0) end}),

        header('缩放与采样','核心缩放器与抗振铃参数'),
        choice_group('放大算法',scale,{
            {'bilinear','Bilinear','双线性插值'},
            {'spline36','Spline36','Spline36 三次插值'},
            {'ewa_lanczos','EWA Lanczos','EWA Lanczos 采样'},
            {'ewa_lanczossharp','EWA LanczosSharp','EWA LanczosSharp 采样'},
            {'lanczos','Lanczos','Lanczos 采样'},
            {'ewa_hanning','EWA Hanning','EWA Hanning 采样'},
        },visual_command('scale'),'亮度放大算法'),
        choice_group('色度放大算法',cscale,{
            {'bilinear','Bilinear','双线性插值'},
            {'spline36','Spline36','Spline36 三次插值'},
            {'ewa_lanczos','EWA Lanczos','EWA Lanczos 采样'},
            {'lanczos','Lanczos','Lanczos 采样'},
        },visual_command('cscale'),'色度平面放大算法'),
        choice_group('缩小算法',dscale,{
            {'bilinear','Bilinear','双线性插值'},
            {'mitchell','Mitchell','Mitchell 三次插值'},
            {'spline36','Spline36','Spline36 三次插值'},
            {'catmull_rom','Catmull-Rom','Catmull-Rom 三次插值'},
            {'hermite','Hermite','Hermite 插值'},
            {'ewa_hanning','EWA Hanning','EWA Hanning 采样'},
        },visual_command('dscale'),'亮度缩小算法'),
        choice_group('缩放抗振铃',antiring,{
            {0,'0.0 · 关闭','不启用抗振铃'},
            {.3,'0.3','抗振铃系数 0.3'},
            {.5,'0.5','抗振铃系数 0.5'},
            {.6,'0.6','抗振铃系数 0.6'},
            {.8,'0.8','抗振铃系数 0.8'},
            {1,'1.0','抗振铃系数 1.0'},
        },visual_command('scale-antiring'),'降低缩放振铃，可能损失细微纹理',
            {key='scale-antiring',range='输入 0–1',format=function(v) return string.format('%.2f',tonumber(v) or 0) end}),
        choice_group('Sigmoid 缩放',sigmoid,{
            {'no','关闭','在线性光下执行缩放'},
            {'yes','开启','启用 Sigmoid 色调制缩放'},
        },visual_command('sigmoid-upscaling'),'降低高对比边缘的过冲'),

        header('去色带','mpv 内置去色带参数'),
        choice_group('去色带',deband,{
            {'no','关闭','关闭 mpv 去色带'},
            {'yes','开启','启用 mpv 去色带'},
        },visual_command('deband'),'抑制低色深渐变的色阶断层'),
        choice_group('阈值',threshold,{
            {16,'16','截止阈值 16'},
            {32,'32','截止阈值 32'},
            {48,'48','截止阈值 48'},
            {64,'64','截止阈值 64'},
            {80,'80','截止阈值 80'},
        },visual_command('deband-threshold'),'数值越高，处理范围越大',
            {key='deband-threshold',range='输入 0–4096 的整数',format=function(v)
                return string.format('%d',math.floor((tonumber(v) or 0)+.5))
            end}),
        choice_group('迭代次数',iterations,{
            {1,'1 次','最大迭代 1 次'},
            {2,'2 次','最大迭代 2 次'},
            {3,'3 次','最大迭代 3 次'},
            {4,'4 次','最大迭代 4 次'},
        },visual_command('deband-iterations'),'每次迭代继续处理残留色带',
            {key='deband-iterations',range='输入 1–16 的整数',format=function(v)
                return string.format('%d 次',math.floor((tonumber(v) or 1)+.5))
            end}),
        choice_group('颗粒',grain,{
            {0,'0 · 关闭','不添加颗粒'},
            {8,'8','颗粒幅度 8'},
            {16,'16','颗粒幅度 16'},
            {32,'32','颗粒幅度 32'},
            {48,'48','颗粒幅度 48'},
        },visual_command('deband-grain'),'以动态颗粒掩盖残留色带',
            {key='deband-grain',range='输入 0–4096 的整数',format=function(v)
                return string.format('%d',math.floor((tonumber(v) or 0)+.5))
            end}),

        header('输出量化','dither-depth 由色彩管理按显示器和系统模式保存'),
        choice_group('输出位深',dither,{
            {'auto','自动','按交换链位深选择'},
            {'8','8 bit','按 8 bit 输出量化'},
            {'10','10 bit','按 10 bit 输出量化'},
            {'12','12 bit','按 12 bit 输出量化'},
            {'no','关闭','关闭输出抖动'},
        },color_command('dither-depth'),'覆盖 color-target 的默认位深策略'),
        {
            title='恢复视觉参数',
            hint='清除保存的覆盖',
            description='重置色温、锐化、降噪、缩放与去色带参数，输出位深保持当前值',
            icon='restart_alt',
            keep_open=true,
            value={'script-message','visual-reset'},
        },
    }

    return {
        title='图像处理',
        hint=effects.active and 'SDR' or nil,
        description=status,
        leading_icon='tune',
        icon_color='9CB8FF',
        items=items,
    }
end
