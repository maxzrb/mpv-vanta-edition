-- 当前启用项使用简短、可滚动列表；详细色彩与故障信息独立显示。

local mp = require 'mp'
local msg = require 'mp.msg'
local utils = require 'mp.utils'
-- mpv 不会自动把 script-modules 加入 require 路径；兼容活动配置及独立脚本测试。
local precision_directory=mp.get_script_directory() or utils.split_path(debug.getinfo(1,'S').source:gsub('^@',''))
local precision_path=mp.find_config_file('script-modules/render-precision.lua')
    or utils.join_path(precision_directory,'../script-modules/render-precision.lua')
local precision_loaded, precision = pcall(dofile, precision_path)
if not precision_loaded then msg.error('加载精度说明模块失败：'..tostring(precision)) end

local VS_LABELS = {
    ['quality-memc'] = '补帧',
    ['quality-upscale'] = '超分',
    ['quality-denoise'] = '降噪',
    ['quality-deblock'] = '去色块',
}

local function basename(file)
    if not file or file == '' then
        return nil
    end
    return file:gsub('\\', '/'):match('([^/]+)$') or file
end

local function native_list(name)
    local value = mp.get_property_native(name)
    if type(value) == 'table' then
        return value
    end
    return {}
end

local function format_shader(shader)
    return basename(shader) or tostring(shader)
end

local function format_filter(filter)
    if type(filter) ~= 'table' then
        return tostring(filter)
    end

    local label = filter.label
    local name = filter.name or '未知滤镜'
    local params = type(filter.params) == 'table' and filter.params or {}
    local purpose = label and VS_LABELS[label]

    if purpose then
        local file = basename(params.file)
        return file and string.format('[%s] %s', purpose, file)
            or string.format('[%s] %s', purpose, name)
    end

    if label and label ~= '' then
        return string.format('%s [%s]', name, label)
    end
    return name
end

local function append_section(lines, title, items, formatter)
    table.insert(lines, string.format('%s（%d）', title, #items))
    if #items == 0 then
        table.insert(lines, '  无')
    else
        for index, item in ipairs(items) do
            table.insert(lines, string.format('  %d. %s', index, formatter(item)))
        end
    end
end

local fallback_timer, fallback_page, fallback_lines
local function ClearFallback()
    if fallback_timer then fallback_timer:kill();fallback_timer=nil end
    mp.remove_key_binding('quality-status-prev')
    mp.remove_key_binding('quality-status-next')
    fallback_lines=nil
end
local function Present(lines,title,kind,details)
    ClearFallback()
    local items={}
    for _,line in ipairs(lines) do
        if line~='' and line~=title then
            -- 只读项目仍允许键盘选中以滚动到屏外；点击不执行处理、不关闭页面。
            items[#items+1]={title=line,value={'ignore'},keep_open=true}
        end
    end
    if not details then
        items[#items+1]={title='查看详细色彩与播放状态',value={'script-message','show-color-status'}}
    end
    mp.set_property_native('user-data/quality-status',{view=kind,items=items})
    if type(mp.get_property_native('user-data/uosc'))=='table' then
        mp.commandv('script-message-to','uosc','open-menu',utils.format_json({
            type=kind,title=title,items=items,mouse_nav=true,search_style='disabled'}))
        return
    end
    -- 独立脚本环境没有 uosc 时分页显示，避免长列表超出窗口。
    fallback_lines,fallback_page=lines,1
    local size=math.max(5,math.min(12,math.floor(mp.get_property_number('osd-height',720)/45)-2))
    local function Draw()
        if not fallback_lines then return end
        local pages=math.max(1,math.ceil(#fallback_lines/size))
        fallback_page=math.max(1,math.min(fallback_page,pages))
        local text={}
        for i=(fallback_page-1)*size+1,math.min(#fallback_lines,fallback_page*size) do text[#text+1]=fallback_lines[i] end
        text[#text+1]=string.format('第 %d/%d 页 · PgUp/PgDn 翻页',fallback_page,pages)
        mp.osd_message(table.concat(text,'\n'),10)
    end
    mp.add_forced_key_binding('PGUP','quality-status-prev',function() fallback_page=fallback_page-1;Draw() end)
    mp.add_forced_key_binding('PGDWN','quality-status-next',function() fallback_page=fallback_page+1;Draw() end)
    fallback_timer=mp.add_timeout(10,ClearFallback)
    Draw()
end
local function show_color_status()
    local shaders = native_list('glsl-shaders')
    local filters = native_list('vf')
    local interpolation = mp.get_property_bool('interpolation', false)
    local lines = {'色彩与播放详情', ''}

    local function describe(params)
        if type(params) ~= 'table' then return '未知' end
        local function known(value, fallback)
            if not value or value == '' or value == 'auto' or value == 'unknown' then return fallback end
            return value
        end
        local format = params['hw-pixelformat'] or params.pixelformat or '未知'
        local storage = precision_loaded and precision.format(params) or '精度未知 [' .. format .. ']'
        return string.format('%s / %s / %s / %s / %s',
            known(params.primaries, '未知色域'), known(params.gamma, '未知传递函数'),
            known(params.colormatrix, '未知矩阵'), known(params['colorlevels'], '未知范围'),
            storage)
    end
    table.insert(lines, '解码源：' .. describe(mp.get_property_native('video-dec-params')))
    table.insert(lines, '有效输入：' .. describe(mp.get_property_native('video-params')))
    local decode = mp.get_property_native('user-data/decode-performance', {}) or {}
    table.insert(lines, '过载追赶：' .. (decode['catchup-enabled'] and '开启' or '关闭')
        .. ' / ' .. tostring(decode['catchup-state'] or '完整解码'))
    if decode['catchup-reason'] then table.insert(lines, '追赶状态：' .. decode['catchup-reason']) end
    if decode['catchup-enabled'] then
        table.insert(lines, ('追赶模式切换：%d 次 / 模式内重新同步：%d 次')
            :format(decode['catchup-switches'] or 0, decode['catchup-resyncs'] or 0))
    end
    table.insert(lines, '滤镜输出：' .. describe(mp.get_property_native('video-out-params')))
    local video=mp.get_property_native('current-tracks/video',{}) or {}
    table.insert(lines, '解码与滤镜交接：' .. (precision_loaded and precision.handoff(
        mp.get_property('hwdec-current'),mp.get_property_native('video-out-params'),filters,video.decoder) or '未知'))
    table.insert(lines, '渲染目标：' .. describe(mp.get_property_native('video-target-params')))
    local swap = mp.get_property_native('display-swapchain')
    if swap then
        table.insert(lines, '交换链：' .. (type(swap) == 'table' and utils.format_json(swap) or tostring(swap)))
    end
    local renderer = mp.get_property('current-vo','未知')
    table.insert(lines, '渲染器：' .. renderer)
    local target = mp.get_property_native('video-target-params', {}) or {}
    if tonumber(video['dolby-vision-profile'])==7 then
        local passes=mp.get_property_native('vo-passes',{}) or {}
        local layer='等待渲染报告'
        if passes.fresh and #passes.fresh>0 then
            layer='最近一次渲染未报告增强层重建'
            for _,pass in ipairs(passes.fresh) do
                if (pass.desc or ''):find('enhancement layer',1,true) then
                    layer='最近一次渲染已执行增强层重建';break
                end
            end
        end
        table.insert(lines,'杜比视界 P7：'..layer)
    end
    if target['max-luma'] then table.insert(lines, '渲染目标亮度元数据：' .. tostring(target['max-luma']) .. ' nits') end
    local icc = mp.get_property('icc-profile', '')
    table.insert(lines, 'ICC：' .. (icc ~= '' and icc or mp.get_property_bool('icc-profile-auto', false) and '使用系统描述文件' or '未启用'))
    local color = mp.get_property_native('user-data/color-target', {}) or {}
    table.insert(lines, '色彩模式：' .. tostring(color.pipeline_name or '配置目标') .. ' / ' .. tostring(color.mode or '未知') .. ' / ' .. tostring(color.status or '未知'))
    if color.pipeline=='cb1' then
        local output={hdr10='HDR10',sdr='SDR'}
        local rendered=mp.get_property_native('video-target-params', {}) or {}
        local cb1=output[rendered['cb1-mapping']]
        local layer=({base='基础层', enhancement='配对增强层'})[rendered['cb1-rpu-source']]
        local target=output[color.cb1_target]
        local reasons={mix='帧混合', ['no-dovi']='本帧无杜比映射', ['blend-subs']='字幕已混入视频', lut='LUT 已接管', icc='ICC 已接管', metadata='元数据不适用于当前目标', ['no-rpu']='本帧缺少 RPU'}
        local why=reasons[rendered['cb1-fallback']]
        local stability=mp.get_property_native('cb1-stability')
        if stability~=nil then table.insert(lines, 'CB1 防跳变：'..(stability and '开' or '关')) end
        table.insert(lines, 'CB1 映射：' .. (cb1 and cb1 .. ' 已应用' or why and '标准映射（' .. why .. '）' or target and '等待输出帧' or '待机'))
        if cb1 and layer then table.insert(lines, '杜比动态元数据来自' .. layer) end
        if rendered['cb1-mapping']=='hdr10' and rendered['cb1-l8-present'] then
            table.insert(lines, rendered['cb1-l8-applied'] and 'L8 创作微调：本帧已应用' or 'L8 创作微调：片源含有，本帧未应用')
        end
    end
    table.insert(lines, '输出选择：' .. tostring(color.requested or '未知') .. (color.manual and '（本次会话手动覆盖）' or '（自动匹配）'))
    local content_peak = mp.get_property_native('user-data/hdr-content-peak', {}) or {}
    local input = mp.get_property_native('video-params', {}) or {}
    if color.pipeline == 'hq' and (input.gamma == 'pq' or input.gamma == 'hlg') then
        -- 管理器只能说明请求了哪条路线，实际转换以最近一次新帧的渲染报告为准。
        local passes = mp.get_property_native('vo-passes', {}) or {}
        local mapping = '等待渲染报告'
        for _, pass in ipairs(passes.fresh or {}) do
            local desc = pass.desc or ''
            if desc:find('3FP reference color conversion', 1, true) then
                mapping = '已执行 3FP 色彩转换'
                break
            elseif desc:find('tone map', 1, true) then
                mapping = desc
            elseif mapping == '等待渲染报告' then
                mapping = '未报告 3FP 色彩转换'
            end
        end
        table.insert(lines, '最近新帧：' .. mapping)
        table.insert(lines, ('输入 MaxCLL / 母版峰值：%s / %s nit'):format(
            input['max-cll'] or '未知', input['max-luma'] or '未知'))
        local peak = mp.get_property_number('hq-3fp-sdr-peak', 0)
        if peak > 0 then table.insert(lines, '3FP SDR 映射目标设置：' .. peak .. ' nit') end
    end
    if color.pipeline=='hq' and target['hq-source-peak'] then
        local origins={maxcll='MaxCLL',mastering='母版峰值',default='默认值',vivid='HDR Vivid 场景',hdr10plus='HDR10+ 场景'}
        table.insert(lines,string.format('HDR 映射源峰值：%.1f nit（%s）',target['hq-source-peak'],origins[target['hq-peak-origin']] or '片源'))
    elseif content_peak.active and content_peak.selected_peak then
        table.insert(lines, 'HDR 映射源峰值：' .. tostring(content_peak.selected_peak) .. ' nits（MaxCLL）')
    end
    local actual = color.actual_settings or {}
    table.insert(lines, '实际设置：' .. tostring(actual['target-prim'] or '未知') .. ' / ' .. tostring(actual['target-trc'] or '未知')
        .. ' / ' .. tostring(actual['d3d11-output-format'] or '未知') .. ' / ' .. tostring(actual['d3d11-output-csp'] or '未知'))
    for key, value in pairs(color.external_overrides or {}) do
        table.insert(lines, '外部覆盖：' .. key .. '=' .. tostring(value))
    end
    if color.reason and color.reason ~= '' then table.insert(lines, '色彩提示：' .. color.reason) end
    table.insert(lines, 'Windows HDR：' .. tostring(color.hdr_status or '未知') .. ' / 显示器：' .. tostring(color.display or '未知'))
    local system_color=color.system_color or {}
    local mode_names={sdr='经典 SDR',wcg='SDR ACM',hdr='HDR',['advanced-unknown']='高级色彩（类型未知）'}
    table.insert(lines, 'Windows 显示模式：' .. tostring(mode_names[system_color.mode] or system_color.mode or '未知')
        .. ' / 色彩管理：' .. tostring(color.display_color_owner or '未知'))
    if system_color.sdr_white_nits then
        table.insert(lines, '系统 SDR 参考白：' .. tostring(system_color.sdr_white_nits) .. ' nits（系统参考值）')
    end
    if color.reported_bits then table.insert(lines, '显示链路位深：' .. tostring(color.reported_bits) .. ' bit') end
    table.insert(lines, '显示器峰值：' .. tostring(color.peak or '未知') .. ' nits / ' .. tostring(color.peak_source or '未知'))
    if system_color.mode=='wcg' and color.pipeline=='hq' then
        table.insert(lines, 'SDR ACM 工作白：1.0（线性）；物理亮度由系统与显示器决定')
        table.insert(lines, 'SDR 参考白策略：' .. tostring(color.reference_white or 'auto') .. '（非面板实测峰值）')
        table.insert(lines, 'SDR 参考白来源：' .. tostring(color.sdr_reference_source or '未知'))
    else
        table.insert(lines, 'HDR 参考白：' .. tostring(color.reference_white or 'auto'))
    end
    table.insert(lines, '场景峰值分析：' .. tostring(mp.get_property_native('hdr-compute-peak') or '未知'))
    table.insert(lines, '输出色彩空间标记：' .. tostring(mp.get_property_native('target-colorspace-hint')))
    local quality = mp.get_property_native('user-data/quality', {}) or {}
    table.insert(lines, '滤镜状态：' .. tostring(quality.state or '未启用'))
    local performance_names={balanced='默认',['high-quality']='精细色度'}
    table.insert(lines, '色度重建：' .. tostring(performance_names[quality.performance] or quality.performance or '默认'))
    for _, stage in ipairs(quality.chain or {}) do table.insert(lines, '处理步骤：' .. tostring(stage.title)) end
    if quality.note and quality.note ~= '' then table.insert(lines, quality.note) end
    if quality.warning and quality.warning ~= '' then table.insert(lines, '增强提示：' .. quality.warning) end
    if quality.error and quality.error ~= '' then table.insert(lines, '滤镜错误：' .. quality.error) end
    if quality.state=='失败' and #(quality.restore_pending or {})>0 then
        table.insert(lines,'增强选项恢复待重试：'..table.concat(quality.restore_pending,', '))
    end
    table.insert(lines, '')

    append_section(lines, '着色器', shaders, format_shader)
    table.insert(lines, '')
    append_section(lines, '视频滤镜', filters, format_filter)
    table.insert(lines, '')
    table.insert(lines, 'mpv 轻量插值')
    table.insert(lines, interpolation and '  已启用' or '  未启用')

    Present(lines,'色彩与播放详情','quality-details',true)
end

local function show_quality_status()
    local q=mp.get_property_native('user-data/quality',{}) or {}
    local names={balanced='默认',['high-quality']='精细色度'}
    local lines={'当前启用项','状态：'..tostring(q.state or '未启用'),
        '色度重建：'..tostring(names[q.performance] or q.performance or '默认'),
        '解码：'..(precision_loaded and precision.decode_mode(
            mp.get_property('hwdec-current'),mp.get_property('current-tracks/video/decoder')) or '未知')}
    local source=mp.get_property_number('container-fps')
    local output=mp.get_property_number('estimated-vf-fps')
    -- 清空滤镜后估计值会滞留数帧；没有滤镜时显示原始帧率。
    if #native_list('vf')==0 then output=source end
    if source and output then lines[#lines+1]=string.format('帧率：%.3f → %.3f fps',source,output) end
    append_section(lines,'视频滤镜',native_list('vf'),format_filter)
    append_section(lines,'着色器',native_list('glsl-shaders'),format_shader)
    if mp.get_property_bool('interpolation',false) then lines[#lines+1]='mpv 轻量插值：已启用' end
    if q.note and q.note~='' then lines[#lines+1]=q.note end
    if q.warning and q.warning~='' then lines[#lines+1]='提示：'..q.warning end
    if q.error and q.error~='' then
        lines[#lines+1]='失败详情请查看控制台或详细状态'
    end
    Present(lines,'当前启用项','quality-active',false)
end
mp.register_script_message('show-quality-status',show_quality_status)
mp.register_script_message('show-color-status',show_color_status)
mp.register_event('start-file',ClearFallback)
mp.register_event('shutdown',ClearFallback)
