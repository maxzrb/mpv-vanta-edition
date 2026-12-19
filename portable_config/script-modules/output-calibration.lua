-- 校准在输出端执行，只替换自己命名空间下的参数。
local mp=require 'mp'
local path=mp.command_native({'expand-path','~~/shaders/color/display-tune.glsl'})
local active=false
return function(t,trc,mode)
    local enabled=t and (t.gray~=1 or t.warm~=0 or t.tint~=0 or t.shadow~=0 or t.highlight~=1)
    if not enabled and not active then return end
    local opts=mp.get_property_native('glsl-shader-opts',{})
    local prefix='display-tune/'
    for k in pairs(opts) do if k:sub(1,#prefix)==prefix then opts[k]=nil end end
    local chain={}
    for _,shader in ipairs(mp.get_property_native('glsl-shaders',{})) do
        if shader~=path then chain[#chain+1]=shader end
    end
    if enabled then
        -- 视界实际输出按最强通道归一化，避免调白平衡时截断亮部。
        local r,g,b=1+t.warm,1-t.tint,1-t.warm
        local y=math.max(r,g,b)
        local limited=mp.get_property('video-output-levels')=='limited'
        local values={kind=trc=='scrgb' and 3 or trc=='pq' and 2 or mode=='sdr_hdr' and 1 or 0,
            red=r/y,green=g/y,blue=b/y,gray=t.gray,shadow=t.shadow,highlight=t.highlight,
            low=limited and 16/255 or 0,high=limited and 235/255 or 1}
        for k,v in pairs(values) do opts[prefix..'vt_'..k]=tostring(v) end
        chain[#chain+1]=path
    end
    local ok,err=mp.set_property_native('glsl-shader-opts',opts)
    if ok then ok,err=mp.set_property_native('glsl-shaders',chain) end
    if not ok then mp.msg.error('校准失败：'..tostring(err)) else active=enabled end
end
