-- 刷新率枚举与临时切换。只处理当前分辨率下同位深的逐行模式。
local ffi=require 'ffi'
local bit=require 'bit'
ffi.cdef[[
typedef struct {
 uint16_t name[32],spec,driver,size,extra;
 uint32_t fields;
 int32_t x,y;
 uint32_t rotation,fixed;
 int16_t misc[5];
 uint16_t form[32],logpixels;
 uint32_t bits,w,h,flags,hz,icm,method,media,dither,reserved[2],panw,panh;
} vanta_rate_mode;
int __stdcall EnumDisplaySettingsW(const uint16_t*,uint32_t,vanta_rate_mode*);
int32_t __stdcall ChangeDisplaySettingsExW(const uint16_t*,vanta_rate_mode*,void*,uint32_t,void*);
]]
local win=ffi.load('user32')
assert(ffi.sizeof('vanta_rate_mode')==220)
local M={}
local function device(name)
    if type(name)~='string' or not name:match([[^\\%.\DISPLAY%d+$]]) then return end
    local buf=ffi.new('uint16_t[?]',#name+1)
    for i=1,#name do buf[i-1]=name:byte(i) end
    return buf
end
local function get(dev,i)
    local mode=ffi.new('vanta_rate_mode')
    mode.size=ffi.sizeof(mode)
    if win.EnumDisplaySettingsW(dev,i,mode)~=0 then return mode end
end
function M.query(name)
    local dev=device(name)
    if not dev then return end
    local current=get(dev,0xffffffff)
    if not current then return end
    local rates={}
    local i=0
    while true do
        local mode=get(dev,i)
        if not mode then break end
        if mode.w==current.w and mode.h==current.h and mode.bits==current.bits and
           mode.rotation==current.rotation and mode.hz>1 and bit.band(mode.flags,2)==0 then
            rates[tonumber(mode.hz)]=true
        end
        i=i+1
    end
    return {device=name,w=tonumber(current.w),h=tonumber(current.h),hz=tonumber(current.hz),
        bits=tonumber(current.bits),rotation=tonumber(current.rotation),rates=rates}
end
function M.apply(base,hz,test_only)
    local dev=device(base.device)
    local mode=dev and get(dev,0xffffffff)
    if not mode or mode.w~=base.w or mode.h~=base.h or mode.bits~=base.bits or mode.rotation~=base.rotation or mode.hz~=base.hz then
        return false,'显示模式已改变'
    end
    if not base.rates[hz] then return false,'不支持此刷新率' end
    -- DM_DISPLAYFREQUENCY，先使用 CDS_TEST，不写注册表。
    mode.fields=0x400000
    mode.hz=hz
    local result=win.ChangeDisplaySettingsExW(dev,mode,nil,2,nil)
    if result~=0 then return false,'模式测试失败 '..result end
    if test_only or hz==base.hz then return true end
    result=win.ChangeDisplaySettingsExW(dev,mode,nil,0,nil)
    if result~=0 then return false,'切换失败 '..result end
    local actual=get(dev,0xffffffff)
    if actual and actual.hz==hz and actual.w==base.w and actual.h==base.h then return true end
    mode.hz=base.hz
    local restored=win.ChangeDisplaySettingsExW(dev,mode,nil,0,nil)
    return false,restored==0 and '刷新率回读不符，已撤回' or '刷新率回读与恢复失败'
end
return M
