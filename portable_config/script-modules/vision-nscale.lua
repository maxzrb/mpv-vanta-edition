-- CB1 NScale / CB1 NScale Fast (Developed by CroqueMr; CC BY-ND 4.0 with the technical porting
-- permission of its PORTING.md, see package/licenses/shaders/). The twelve frozen v1.0 inference
-- shaders ship unmodified in script-assets/shaders (scripts/shaders.lock.json) and are used as
-- they are for their exact routes: 480p / 720p / 1080p luma to a 3840x2160 output, SDR or HDR10.
--
-- Any other source / output geometry follows the upstream host contract of UNIVERSAL.md: the
-- geometry-only specialization of nscale_geometry.py (v1.0, e83e03aa), done here once per
-- geometry and cached by the caller. Only the geometry numbers (WHEN sizes, extents, storage
-- buffer lengths, atlas offsets, the cubic pass's tile) change; no learned coefficient or
-- rendering operation is touched. tests/regression/test-nscale.py holds the SHA-256 of the
-- upstream tool's output for a matrix of geometries and checks this file against it.
--
-- Pure Lua (LuaJIT, no mp): loaded by vision_video.lua and by the tests on their own.
local M = {}

-- models/manifest.json: profile, tier (input height) -> input size; output is always 3840x2160.
M.REFERENCE = {[480]={854,480},[720]={1280,720},[1080]={1920,1080}}
M.OUTPUT = {3840,2160}

-- script-assets/shaders file of a frozen model (the upstream models/<profile>/<tier>p/<signal>.glsl).
function M.model_file(profile, tier, signal)
    return (profile=='nscale-fast' and 'CB1_NScale_Fast_' or 'CB1_NScale_')..tier..'p_'..signal..'.glsl'
end

-- Conservative GPU limits (mpv does not tell scripts the adapter's): every D3D11 feature level
-- 11 card, Metal and Vulkan desktop drivers allow 16384 texels per side and storage buffers of
-- 128 MiB (D3D11's guaranteed minimum resource size).
M.MAX_TEXTURE = 16384
M.MAX_STORAGE_BUFFER = 128*1024*1024

local function positive(n) return type(n)=='number' and n>0 and n==math.floor(n) end

-- nscale_geometry.select(): source = the actual luma texture, target = the renderer's video
-- output (OUTPUT, not the window with its bars). Returns nil, reason when no shader applies:
-- 'native' (native or downscale only), 'limits' (over the GPU limits above), 'input'. ew / eh:
-- the source pixels actually shown when the window shows a crop (select()'s crop), else sw / sh.
function M.select(profile, signal, sw, sh, tw, th, ew, eh)
    if profile~='nscale' and profile~='nscale-fast' then return nil,'input' end
    if signal~='SDR' and signal~='HDR10' then return nil,'input' end
    if not (positive(sw) and positive(sh) and positive(tw) and positive(th)) then return nil,'input' end
    if tw<=(ew or sw) and th<=(eh or sh) then return nil,'native' end
    -- long-side pixel density as well as height (scope / portrait / DVD)
    local w,h=math.max(sw,sh),math.min(sw,sh)
    local density=math.max(w*9/16,h)
    local tier=density<math.sqrt(480*720) and 480 or density<math.sqrt(720*1080) and 720 or 1080
    local phase=profile=='nscale-fast' and ({[480]=4,[720]=3,[1080]=2})[tier] or 2
    local ref=M.REFERENCE[tier]
    local plan={profile=profile,signal=signal,source={sw,sh},target={tw,th},reference={ref[1],ref[2]},
        tier=tier,phase=phase,native={sw*phase,sh*phase},model=M.model_file(profile,tier,signal)}
    plan.exact=sw==ref[1] and sh==ref[2] and tw==M.OUTPUT[1] and th==M.OUTPUT[2]
    plan.cubic=profile=='nscale' and tier~=1080 and tw>=plan.native[1] and th>=plan.native[2]
        and not (tw==plan.native[1] and th==plan.native[2])
    -- requirements(): storage buffers and the largest texture side
    local buffers,extent={},0
    local function tex(x,y) extent=math.max(extent,x,y) end
    if profile=='nscale' then
        local groups=({[480]=5,[720]=3,[1080]=2})[tier]
        buffers={sw*sh*groups*8,sw*sh*groups*8}
        if plan.cubic then buffers[3]=plan.native[1]*plan.native[2]*4 end
        tex(sw,sh);tex(plan.native[1],plan.native[2]);tex(tw,th)
    else
        local groups=tier==1080 and 3 or 5
        tex(sw,sh);tex(sw,sh*groups);tex(plan.native[1],plan.native[2]);tex(tw,th)
    end
    plan.buffers,plan.extent=buffers,extent
    if extent>M.MAX_TEXTURE then return nil,'limits' end
    for _,n in ipairs(buffers) do if n>M.MAX_STORAGE_BUFFER then return nil,'limits' end end
    return plan
end

-- Plain-text helpers (the shader text is ASCII; nothing here is a Lua pattern).
local function count(text, old)
    local n,at=0,1
    while true do
        local s,e=text:find(old,at,true)
        if not s then return n end
        n,at=n+1,e+1
    end
end
local function replace(text, old, new, expected)
    local n=count(text,old)
    if n==0 or (expected and n~=expected) then
        error(('unexpected frozen shader geometry field: %q (%d)'):format(old,n),0)
    end
    local out,at={},1
    while true do
        local s,e=text:find(old,at,true)
        if not s then break end
        out[#out+1]=text:sub(at,s-1);out[#out+1]=new;at=e+1
    end
    out[#out+1]=text:sub(at)
    return table.concat(out)
end
local function rfind(text, needle)
    local last,at=nil,1
    while true do
        local s=text:find(needle,at,true)
        if not s then return last end
        last,at=s,s+1
    end
end

-- _normal_native_output(): the low tiers of NScale at or below their own 2x grid write their
-- four phases straight to the output instead of through storage and the cubic pass. The
-- normalization is taken verbatim from that model's cubic pass.
local function normal_native_output(text, width)
    local final=rfind(text,'//!HOOK LUMA')
    local body,cubic=text:sub(1,final-1),text:sub(final)
    local lead='imageStore(out_image,p,vec4('
    local s=cubic:find(lead..'clamp(y*',1,true)
    if not s then error('missing final code normalization',0) end
    local ns=s+#lead -- start of "clamp(y*"
    local e=cubic:find('),0,0,1));',ns+9,true)
    if not e or cubic:sub(ns,e):find('\n',1,true) then error('missing final code normalization',0) end
    local norm=cubic:sub(ns,e)
    local n=0
    body=body:gsub('xx%[%(p%.y%*2%+([01])%)%*'..width..'%+p%.x%*2%+([01])%]=([^\n][^\n]-);',
        function(row,col,value)
            n=n+1
            local a,b=norm:find('y*',1,true)
            local v=norm:sub(1,a-1)..'('..value..')*'..norm:sub(b+1)
            return 'imageStore(out_image,p*2+ivec2('..col..','..row..'),vec4('..v..',0,0,1));'
        end)
    if n~=4 then error('unexpected neural phase count',0) end
    body,n=body:gsub('//!BUFFER CB1_X\r?\n//!STORAGE\r?\n//!VAR float xx%[%d+%]\r?\n\r?\n','')
    if n~=1 then error('missing intermediate storage',0) end
    local nl=body:find('\r\n',1,true) and '\r\n' or '\n'
    body=replace(body,'//!BIND CB1_X'..nl,'',1)
    local hook=rfind(body,'//!HOOK LUMA')
    return body:sub(1,hook-1)..replace(body:sub(hook),'//!SAVE CB1_DISPATCH'..nl,'',1)
end

-- specialize(): the libplacebo shader for one geometry from the frozen v1.0 text (the exact
-- routes return it unchanged unless force, which the tests use for parity).
function M.specialize(plan, text, force)
    if plan.exact and not force then return text end
    local rw,rh=plan.reference[1],plan.reference[2]
    local w,h=plan.source[1],plan.source[2]
    local ow,oh=plan.target[1],plan.target[2]
    local k=plan.phase
    local nw,nh=plan.native[1],plan.native[2]
    local old_nw,old_nh=rw*k,rh*k
    local hooks=count(text,'//!HOOK LUMA')
    text=replace(text,('//!WHEN LUMA.w %d = LUMA.h %d = * OUTPUT.w 3840 = * OUTPUT.h 2160 = *'):format(rw,rh),
        ('//!WHEN LUMA.w %d = LUMA.h %d = * OUTPUT.w %d = * OUTPUT.h %d = *'):format(w,h,ow,oh),hooks)
    text=replace(text,('const ivec2 extent=ivec2(%d,%d);'):format(rw,rh),('const ivec2 extent=ivec2(%d,%d);'):format(w,h))
    text=replace(text,'//!WIDTH '..old_nw,'//!WIDTH '..nw,1)
    text=replace(text,'//!HEIGHT '..old_nh,'//!HEIGHT '..nh,1)
    if plan.profile=='nscale-fast' then
        -- one vertical atlas slice per packed feature group, all offsets at once (no cascading)
        local groups=rh==1080 and 3 or 5
        local offsets={}
        for i=1,groups-1 do offsets[tostring(rh*i)]=i end
        local n=0
        text=text:gsub('p%.y%+(%d+)([),])',function(num,after)
            local i=offsets[num]
            if i then n=n+1;return 'p.y+'..(i*h)..after end
        end)
        if n~=2*(groups-1) then error('unexpected feature atlas layout',0) end
        if k~=2 then
            text=replace(text,('lessThan(p0,ivec2(%d,%d))'):format(old_nw,old_nh),('lessThan(p0,ivec2(%d,%d))'):format(nw,nh),1)
        end
    else
        local groups=({[480]=5,[720]=3,[1080]=2})[rh]
        for _,name in ipairs({'a','b'}) do
            text=replace(text,('//!VAR uvec2 %s[%d]'):format(name,rw*rh*groups),('//!VAR uvec2 %s[%d]'):format(name,w*h*groups),1)
        end
        if rh~=1080 then
            if not plan.cubic then
                text=normal_native_output(text,old_nw)
            else
                text=replace(text,('//!VAR float xx[%d]'):format(old_nw*old_nh),('//!VAR float xx[%d]'):format(nw*nh),1)
                text=replace(text,(')*%d+p.x*2+'):format(old_nw),(')*%d+p.x*2+'):format(nw),4)
                text=replace(text,('ivec2(%d,%d)'):format(old_nw-1,old_nh-1),('ivec2(%d,%d)'):format(nw-1,nh-1),1)
                text=replace(text,('xx[q.y*%d+q.x]'):format(old_nw),('xx[q.y*%d+q.x]'):format(nw),1)
                text=replace(text,'greaterThanEqual(p,ivec2(3840,2160))',('greaterThanEqual(p,ivec2(%d,%d))'):format(ow,oh),1)
                text=replace(text,('vec2(%d.0/3840.0,%d.0/2160.0)'):format(old_nw,old_nh),
                    ('vec2(%d.0/%d.0,%d.0/%d.0)'):format(nw,ow,nh,oh),plan.signal=='HDR10' and 2 or 1)
                if plan.signal=='HDR10' and not plan.exact then
                    -- the HDR cubic pass's shared-memory tile must cover all 16 output lanes at
                    -- this geometry; one extra texel covers float rounding
                    local old_tile=rh==480 and 11 or 14
                    local tw=math.floor((15*nw+ow-1)/ow)+5
                    local th=math.floor((15*nh+oh-1)/oh)+5
                    text=replace(text,('shared float tile[%d];'):format(old_tile*old_tile),('shared float tile[%d];'):format(tw*th),1)
                    text=replace(text,('index<%d;'):format(old_tile*old_tile),('index<%d;'):format(tw*th),1)
                    text=replace(text,('index%%%d,index/%d'):format(old_tile,old_tile),('index%%%d,index/%d'):format(tw,tw),1)
                    text=replace(text,('(a.y+j)*%d+a.x'):format(old_tile),('(a.y+j)*%d+a.x'):format(tw),1)
                end
            end
        end
    end
    return text
end

-- Cache file name of a specialization: one per model version, geometry, profile and signal.
M.VERSION = '1.0'
function M.cache_name(plan)
    return ('vision-nscale-v%s-%s-%s-%dx%d-%dx%d.glsl'):format(M.VERSION,plan.profile,plan.signal:lower(),
        plan.source[1],plan.source[2],plan.target[1],plan.target[2])
end

-- The player's choice for this picture. t: profile ('nscale' / 'nscale-fast'), w / h (the
-- decoded picture = the luma texture), rotate, gamma / matrix (the decoder's: video-dec-params),
-- levels (video-params/colorlevels), osd (osd-dimensions: window and the unclipped video margins).
-- Returns plan, or nil and why: 'wait' (no picture yet), 'dv' (Dolby Vision: its reshaping and
-- FEL run after the luma hook, on another signal than the models'), 'format' (HLG, RGB,
-- full-range or rotated pictures: outside the models' input domain), 'native', 'minor' (under 1%
-- larger on both axes: overscan or aspect rounding stay on mpv's scaler, as CB1 R1.4.0 does in
-- Kodi 532e2831; select() keeps the upstream tool's rule), 'limits'.
function M.route(t)
    local w,h,osd=tonumber(t.w),tonumber(t.h),t.osd or {}
    local ow,oh=tonumber(osd.w),tonumber(osd.h)
    if not (w and h and ow and oh) or w<=0 or h<=0 or ow<=0 or oh<=0 then return nil,'wait' end
    if t.stereo3d then return nil,'3d' end
    if t.tunnel then return nil,'tv-led' end
    if t.matrix=='dolbyvision' or t.dovi_profile~=nil or t.dovi_paired then return nil,'dv' end
    if t.gamma=='hlg' or t.matrix=='rgb' or t.matrix=='xyz' or t.levels=='full'
        or (tonumber(t.rotate) or 0)%180~=0 then return nil,'format' end
    local signal=t.gamma=='pq' and 'HDR10' or 'SDR'
    -- libplacebo's OUTPUT is the video rectangle clipped to the window (zoom / pan beyond the
    -- window show a crop of the picture); the crop decides whether anything is upscaled.
    local ml,mr,mt,mb=tonumber(osd.ml) or 0,tonumber(osd.mr) or 0,tonumber(osd.mt) or 0,tonumber(osd.mb) or 0
    local vw,vh=ow-ml-mr,oh-mt-mb
    local x0,x1=math.max(0,ml),math.min(ow,ow-mr)
    local y0,y1=math.max(0,mt),math.min(oh,oh-mb)
    local tw,th=x1-x0,y1-y0
    if vw<=0 or vh<=0 or tw<=0 or th<=0 then return nil,'wait' end
    local ew,eh=w*tw/vw,h*th/vh
    if (tw>ew or th>eh) and tw-ew<ew*0.01 and th-eh<eh*0.01 then
        return nil,'minor'
    end
    return M.select(t.profile,signal,w,h,tw,th,ew,eh)
end

return M
