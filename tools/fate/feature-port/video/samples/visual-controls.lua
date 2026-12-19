-- 图像处理菜单 FATE 样例：预设保留、自定义输入协议、非预设值与默认档位。
local cfg=(arg and arg[1]) or 'tmp/vanta-av/app/portable_config'
local values={
    temperature=5600,detail=0.27,denoise=0.042,['scale-antiring']=0.75,
    ['deband-threshold']=100,['deband-iterations']=7,['deband-grain']=100,
}
local props={
    scale='ewa_lanczossharp',cscale='bilinear',dscale='catmull_rom',
    ['scale-antiring']=0.75,['sigmoid-upscaling']='yes',deband='no',
    ['deband-threshold']='100',['deband-iterations']='7',['deband-grain']='100',
    ['dither-depth']='auto',
}
local package_loaded_mp={
    get_property_native=function(name,default)
        if name=='user-data/video-visual' then return {values=values,effects={active=true}} end
        if name=='user-data/color-target' then return {custom={},actual_settings={['dither-depth']='auto'}} end
        if name=='video-params' then return {} end
        return default
    end,
    get_property=function(name,default) return props[name] or default end,
}
package.loaded.mp=package_loaded_mp
local factory=assert(loadfile(cfg..'/scripts/uosc/lib/visual_controls.lua'))()
local menu=factory()

local function row(title)
    for _,item in ipairs(menu.items) do if item.title==title then return item end end
end
local expected={
    {title='色温',key='temperature',current=5600,shown='5600 K'},
    {title='锐化',key='detail',current=0.27,shown='0.27'},
    {title='降噪',key='denoise',current=0.042,shown='0.042'},
    {title='缩放抗振铃',key='scale-antiring',current=0.75,shown='0.75'},
    {title='阈值',key='deband-threshold',current=100,shown='100'},
    {title='迭代次数',key='deband-iterations',current=7,shown='7 次'},
    {title='颗粒',key='deband-grain',current=100,shown='100'},
}
local protocol_ok,display_ok,presets_ok=true,true,true
for _,case in ipairs(expected) do
    local group=row(case.title)
    assert(group and group.items and #group.items>=3)
    local custom=group.items[#group.items]
    local value=custom.value or {}
    if not (#value==6 and value[1]=='script-message-to' and value[2]=='uosc'
        and value[3]=='edit-number' and value[4]=='visual' and value[5]==case.key
        and value[6]==tostring(case.current)) then protocol_ok=false end
    if not (custom.active==true and custom.icon=='radio_button_checked'
        and tostring(group.hint):find(case.shown,1,true)
        and tostring(custom.title):find(case.shown,1,true)) then display_ok=false end
    local preset_count=0
    for index=1,#group.items-1 do
        if group.items[index].icon=='radio_button_unchecked' then preset_count=preset_count+1 end
    end
    if preset_count<2 then presets_ok=false end
end
io.write('factory=function\n')
io.write('numeric_groups='..#expected..'\n')
io.write('custom_protocol='..tostring(protocol_ok)..'\n')
io.write('nonpreset_display='..tostring(display_ok)..'\n')
io.write('presets_kept='..tostring(presets_ok)..'\n')

-- 空覆盖时读实际属性，默认抗振铃 0.5 必须命中预设圆点。
values={}
props.scale,props.cscale,props.dscale='ewa_lanczossharp','bilinear','catmull_rom'
props['scale-antiring'],props['sigmoid-upscaling'],props.deband=0.5,'yes','no'
props['deband-threshold'],props['deband-iterations'],props['deband-grain']=48,1,16
menu=factory()
local antiring=row('缩放抗振铃')
local selected=false
for index,item in ipairs(antiring.items) do
    if tostring(item.title):find('0.5',1,true) and index<#antiring.items
        and item.icon=='radio_button_checked' then selected=true end
end
io.write('default_antiring='..tostring(antiring.hint)..'\n')
io.write('default_antiring_selected='..tostring(selected)..'\n')
io.write('default_scale='..row('放大算法').hint..'\n')
