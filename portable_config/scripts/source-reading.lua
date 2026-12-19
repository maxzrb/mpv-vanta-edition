-- 移植视界的映射盘与云盘判断。自动模式下本地文件沿用当前用户配置。
local mp=require 'mp'
local store=dofile(mp.find_config_file('script-modules/safe-file.lua') or mp.command_native({'expand-path','~~/script-modules/safe-file.lua'}))
local config=mp.command_native({'expand-path','~~/script-opts/source_reading.conf'})
local o={mode='auto'}
require('mp.options').read_options(o,'source_reading')
local drive_probe
do
    local DRIVE_REMOTE = 4
    local ffi_ok, ffi = pcall(require, 'ffi')
    local k32
    if ffi_ok and ffi and package.config:sub(1, 1) == '\\' and mp.get_property('platform') == 'windows' then
        local decl_ok = pcall(ffi.cdef, [[
            unsigned int __stdcall GetDriveTypeW(const uint16_t *lpRootPathName);
            int __stdcall GetVolumeInformationW(
                const uint16_t *lpRootPathName,
                uint16_t *lpVolumeNameBuffer,
                unsigned int nVolumeNameSize,
                unsigned int *lpVolumeSerialNumber,
                unsigned int *lpMaximumComponentLength,
                unsigned int *lpFileSystemFlags,
                uint16_t *lpFileSystemNameBuffer,
                unsigned int nFileSystemNameSize);
        ]])
        if decl_ok then
            local ok_lib, lib = pcall(ffi.load, 'kernel32')
            if ok_lib and lib then k32 = lib end
        end
    end
    local function ascii_to_utf16(str)
        local buf = ffi.new('uint16_t[?]', #str + 1)
        for i = 1, #str do buf[i - 1] = str:byte(i) end
        buf[#str] = 0
        return buf
    end
    local function utf16_to_utf8(buf, max_len)
        local out = {}
        for i = 0, max_len - 1 do
            local u = buf[i]
            if u == 0 then break end
            if u < 0x80 then
                out[#out + 1] = string.char(u)
            elseif u < 0x800 then
                out[#out + 1] = string.char(0xC0 + math.floor(u / 64), 0x80 + (u % 64))
            else
                out[#out + 1] = string.char(
                    0xE0 + math.floor(u / 4096),
                    0x80 + (math.floor(u / 64) % 64),
                    0x80 + (u % 64))
            end
        end
        return table.concat(out)
    end
    local function ffi_probe(letter)
        local root = ascii_to_utf16(letter .. ':\\')
        local dtype = tonumber(k32.GetDriveTypeW(root)) or 0
        if dtype == 0 or dtype == 1 then return false end
        if dtype == DRIVE_REMOTE then return {type = dtype, fs = '', label = ''} end
        local vol_buf = ffi.new('uint16_t[260]')
        local fs_buf = ffi.new('uint16_t[64]')
        local ok_vol = k32.GetVolumeInformationW(root, vol_buf, 260, nil, nil, nil, fs_buf, 64)
        local fs = ok_vol ~= 0 and utf16_to_utf8(fs_buf, 64) or ''
        local label = ok_vol ~= 0 and utf16_to_utf8(vol_buf, 260) or ''
        return {type = dtype, fs = fs, label = label}
    end
    drive_probe=function(letter)
        if k32 then return ffi_probe(letter) end
    end
end
local LOCAL_FS={NTFS=true,ReFS=true,exFAT=true,FAT32=true,FAT=true,UDF=true,CDFS=true}
local function is_network_path(path)
    if not path or path == '' then return false end
    if path:match('^%a[%w+.-]*://') then return not (path:match('^file://') or path:match('^bd://') or path:match('^dvd://') or path:match('^lavfi://')) end -- http(s), smb …
    if path:match('^\\\\') or path:match('^//') then return true end -- UNC share
    local letter = path:match('^(%a):')
    if not letter then return false end
    local d=drive_probe(letter:upper())
    if not d then return false end
    if tonumber(d.type) == 4 then return true end -- mapped network drive
    if d.fs and d.fs ~= '' and not LOCAL_FS[d.fs] then return true end -- WinFsp / FUSE mounts
    local label = (d.label or ''):lower()
    for _, k in ipairs({'clouddrive', 'cd2', 'rclone', 'alist', 'raidrive', 'webdav', '115', '139',
                        'aliyun', 'baidu', 'quark', 'onedrive', 'google', 'pikpak', '网盘', '云盘'}) do -- 卷标比对，不翻
        if label:find(k, 1, true) then return true end
    end
    return false
end


local defaults={}
local function apply()
    local path=mp.get_property('path','')
    local net=o.mode=='net' or (o.mode=='auto' and is_network_path(path))
    local stream=path:match('^https?://') or path:match('^edl://')
    mp.set_property_native('user-data/source-reading',{mode=o.mode,network=net})
    if path=='' then return end
    local values={cache='yes',['demuxer-max-bytes']=net and '1024MiB' or '150MiB',
        ['demuxer-max-back-bytes']=net and '256MiB' or '50MiB',
        ['demuxer-readahead-secs']=net and '60' or '1',['cache-pause-wait']=net and (stream and '0.5' or '3') or '1',
        ['cache-pause-initial']='no'}
    for name,value in pairs(values) do
        local info=mp.get_property_native('option-info/'..name,{})
        if not info['set-from-commandline'] then
            if not net and o.mode=='auto' then value=defaults[name] end
            if value then
                local ok,err=mp.set_property('file-local-options/'..name,value)
                if not ok then mp.msg.error(name..'：'..tostring(err)) end
            end
        end
    end
end
for _,name in ipairs({'cache','demuxer-max-bytes','demuxer-max-back-bytes','demuxer-readahead-secs','cache-pause-wait','cache-pause-initial'}) do
    defaults[name]=mp.get_property(name)
end
mp.set_property_native('user-data/source-reading',{mode=o.mode})
mp.add_hook('on_load',45,apply)
mp.register_script_message('set',function(mode)
    if mode~='auto' and mode~='net' and mode~='local' then return end
    local ok,err=store.update_options(config,{mode=mode})
    if not ok then mp.msg.error(err);return end
    o.mode=mode;apply()
end)
