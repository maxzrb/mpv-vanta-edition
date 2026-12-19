-- 各设置沿用原处理脚本的保存和生效路径。界面仅校验输入范围与单位。
local mp=require 'mp'
local input=require 'mp.input'
local specs={
    visual={temperature={'色温',3000,10000,' K',true,0},detail={'锐化',0,1},denoise={'降噪',0,.1},
        ['scale-antiring']={'抗振铃',0,1},['deband-threshold']={'去色带阈值',0,4096,'',true},
        ['deband-grain']={'去色带颗粒',0,4096,'',true},['deband-iterations']={'迭代次数',1,16,'',true}},
    logo={scale={'格式标志缩放',.25,3,' 倍'},hold={'格式标志停留时间',.25,30,' 秒'}},
    cb1={peak={'HDR 目标峰值亮度',100,10000,' nit',true},black={'目标黑位',.001,1,' nit',false,0}},
    color={['dovi-tunnel-gui-peak']={'字幕与菜单亮度',10,10000,' nit'}},
    property={['sub-hdr-peak']={'文本字幕亮度',10,10000,' nit',true},
        ['image-subs-hdr-peak']={'图形字幕亮度',10,10000,' nit',true},speed={'播放速度',.01,100,' 倍'}},
    appearance={controls_size={'底栏按钮大小',12,96,' px',true},controls_spacing={'底栏按钮间距',0,64,' px',true},
        menu_submenu_delay={'子菜单展开延迟',0,3000,' 毫秒',true}},
}
local routes={visual='visual-set',logo='startup-format-logos-set',cb1='cb1-option',color='color-custom'}
local function validate(spec,n)
    return n and (n==spec[6] or (n>=spec[2] and n<=spec[3] and (not spec[5] or n%1==0)))
end
local function edit(domain,key,current)
    local spec=specs[domain] and specs[domain][key]
    if not spec then return end
    if domain=='property' then current=mp.get_property(key) end
    local prompt=string.format('%s（%s%s–%s%s%s）',spec[1],spec[6] and '0 或 ' or '',spec[2],spec[3],spec[4] or '',spec[5] and '，整数' or '')
    mp.commandv('script-message-to','uosc','close-menu')
    input.get({prompt=prompt,default_text=validate(spec,tonumber(current)) and tostring(current) or '',submit=function(text)
        local n=tonumber(text)
        if not validate(spec,n) then mp.osd_message(prompt,3);return end
        if domain=='property' then
            local ok,err=mp.set_property(key,tostring(n))
            if not ok then mp.msg.error(err);return end
        elseif domain=='appearance' then
            local value=key=='menu_submenu_delay' and n/1000 or n
            if not persist_uosc_option(key,value) then return end
            options[key]=value
            handle_options({[key]=true})
        else
            mp.commandv('script-message',routes[domain],key,tostring(n))
        end
    end})
end
mp.register_script_message('edit-number',edit)
return function(row,domain,key,current)
    local spec=specs[domain] and specs[domain][key]
    if not spec then return row end
    if key=='menu_submenu_delay' then current=math.floor(current*1000+.5) end
    local hint=tostring(current)..(spec[4] or '')
    local active=not row.hint and validate(spec,tonumber(current)) or false
    if active then row.hint=hint end
    row.items[#row.items+1]={title='自定义…',hint=active and hint or nil,active=active,bold=active,
        icon=active and 'radio_button_checked' or 'edit',value={'script-message-to','uosc','edit-number',domain,key,tostring(current)}}
    return row
end
