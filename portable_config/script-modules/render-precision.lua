-- 格式与交接只描述可观察属性，不从最终输出推断整条管线精度。
-- License: MIT
local M = {}
local hardware_formats = {d3d11=true, cuda=true, vaapi=true, vulkan=true,
    videotoolbox=true, dxva2_vld=true, vdpau=true}
local known_bits = {nv12=8, nv21=8, nv16=8, nv24=8, nv42=8,
    p010=10, p010le=10, p010be=10, p012=12, p012le=12, p012be=12,
    nv20=10, nv20le=10, nv20be=10,
    p210=10, p210le=10, p210be=10, p212=12, p212le=12, p212be=12,
    p216=16, p216le=16, p216be=16,
    p410=10, p410le=10, p410be=10, p412=12, p412le=12, p412be=12,
    p416=16, p416le=16, p416be=16,
    rgb10a2=10, rgb10_a2=10, x2rgb10le=10, x2rgb10be=10,
    x2bgr10le=10, x2bgr10be=10, v30xle=10, xv30le=10,
    xv36le=12, xv36be=12, xv48le=16, xv48be=16,
    y210le=10, y212le=12, y216le=16,
    rgba16hf=16, rgb16hf=16, r16hf=16, rg16hf=16,
    rgba16f=16, rgba32f=32, rgb32f=32, rgba8=8, rgb8=8,
    bgra=8, rgba=8, rgb24=8, bgr24=8, rgb0=8, bgr0=8}

local function component_depth(value)
    if type(value) == 'number' and value > 0 then return value end
    -- 部分滤镜会返回逐分量数组。当前格式的主分量通常同位深，
    -- 取首项即可保持既有单值显示，并避免把表直接交给 string.format。
    if type(value) == 'table' and type(value[1]) == 'number' and value[1] > 0 then
        return value[1]
    end
end

local function format_depth(format)
    local bits = known_bits[format]
    if bits then return bits end
    -- 平面格式把位深放在末尾，部分格式带 Alpha 或字节序后缀。
    return tonumber(format:match('^yuv[ja]?%d+p(%d+)'))
        or tonumber(format:match('^gbra?p(%d+)'))
        or tonumber(format:match('^gray(%d+)'))
        or tonumber(format:match('f(%d+)'))
end

function M.format(params)
    if type(params) ~= 'table' then return '未知格式' end
    local format = params['hw-pixelformat'] or params.pixelformat or ''
    local bits = component_depth(params['component-depth'])
        or component_depth(params['component-bits']) or format_depth(format)
    if not bits and (format:match('^yuv[ja]?%d+p$') or format:match('^gbra?p$')
        or format:match('^gray$')) then bits=8 end
    local floating = format:find('hf',1,true) or format:match('f%d+') or format:match('%df$')
    local precision = bits and string.format('%s %dbit',floating and '浮点存储' or '整数',bits)
        or '位深未知'
    return precision .. ' [' .. (format ~= '' and format or '未知') .. ']'
end

function M.decode_mode(hwdec, decoder)
    if not hwdec or hwdec == '' then return '未知（解码器尚未初始化）' end
    if hwdec ~= 'no' then return '硬件解码（' .. hwdec .. '）' end
    if not decoder or decoder == '' then return '软件解码' end
    -- 只简写当前轨道的实际解码器名，例如 libdav1d 显示为 dav1d。
    return '软件解码（' .. decoder:gsub('^lib', '') .. '）'
end

function M.handoff(hwdec, output, filters, decoder)
    if not hwdec or hwdec == '' then return M.decode_mode(hwdec, decoder) end
    if hwdec == 'no' then return M.decode_mode(hwdec, decoder) .. '，图像在系统内存' end
    if hwdec:match('%-copy$') then return hwdec .. '：硬解后复制到系统内存' end
    local format = type(output)=='table' and output.pixelformat or nil
    if hardware_formats[format] then return hwdec .. '：主输出保持 GPU 表面' end
    for _,filter in ipairs(filters or {}) do
        if filter.enabled ~= false and filter.name == 'vapoursynth' and format then
            return hwdec .. '：硬解后下载帧供 VS 处理，再上传渲染'
        end
    end
    return hwdec .. '：输出格式 ' .. (format or '未知')
end

return M
