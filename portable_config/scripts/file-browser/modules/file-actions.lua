-- 杳知文件浏览器的操作约定。多选以列表顺序为准，文件名只通过 JSON 传入子进程。
local mp = require 'mp'
local input = require 'mp.input'
local utils = require 'mp.utils'
local controls = require 'modules.controls'
local state = require 'modules.globals'.state
local paths = require 'modules.utils'
local scanning = require 'modules.navigation.scanning'
local busy = false

local worker = [=[
$ErrorActionPreference = 'Stop'
[Console]::InputEncoding = [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$bytes = [byte[]]::new($hex.Length / 2)
for ($i=0; $i -lt $bytes.Length; $i++) { $bytes[$i] = [Convert]::ToByte($hex.Substring(2*$i,2),16) }
$data = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
try {
    $dir = [IO.Path]::GetFullPath($data.directory)
    if (-not [IO.Directory]::Exists($dir)) { throw '目录不存在' }
    $files = @($data.files)
    if ($data.action -eq 'playlist') {
        $target = [IO.Path]::Combine($dir, '.ordered-chapters.m3u')
        $names = foreach ($file in $files) {
            if (-not [IO.File]::Exists($file)) { throw '文件不存在' }
            $name = [IO.Path]::GetFileName($file)
            if ([IO.Path]::GetFullPath($file) -ne [IO.Path]::Combine($dir,$name)) { throw '所选文件不在本目录' }
            if ($name -eq '.ordered-chapters.m3u') { throw '播放列表不能包含自身' }
            if ($name.StartsWith('#')) { './' + $name } else { $name }
        }
        $temp = [IO.Path]::Combine($dir,[IO.Path]::GetRandomFileName())
        $stream = [IO.File]::Open($temp,[IO.FileMode]::CreateNew)
        try {
            $bytes = [Text.Encoding]::UTF8.GetBytes(($names -join [char]10) + [char]10)
            $stream.Write($bytes,0,$bytes.Length)
        } finally { $stream.Dispose() }
        try {
            # Windows PowerShell 5 会把 $null 绑定为空字符串，必须显式传入空引用。
            if ($data.replace) { [IO.File]::Replace($temp,$target,[System.Management.Automation.Language.NullString]::Value) }
            else { [IO.File]::Move($temp,$target) }
        } finally { if ([IO.File]::Exists($temp)) { [IO.File]::Delete($temp) } }
    } elseif ($data.action -eq 'recycle') {
        Add-Type -AssemblyName Microsoft.VisualBasic
        foreach ($file in $files) {
            if (-not [IO.File]::Exists($file) -or [IO.DriveInfo]::new([IO.Path]::GetPathRoot($file)).DriveType -ne 'Fixed') {
                throw '仅支持本地固定磁盘上的文件'
            }
            [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($file,'OnlyErrorDialogs','SendToRecycleBin','ThrowException')
        }
    } elseif ($data.action -in 'move','copy') {
        $seen = @{}
        foreach ($file in $files) {
            $name = [IO.Path]::GetFileName($file)
            $dest = [IO.Path]::Combine($dir,$name)
            if (-not [IO.File]::Exists($file)) { throw "文件不存在 $file" }
            if ($seen.ContainsKey($name) -or [IO.File]::Exists($dest) -or [IO.Directory]::Exists($dest)) { throw "同名文件 $name" }
            $seen[$name] = $true
        }
        foreach ($file in $files) {
            $dest = [IO.Path]::Combine($dir,[IO.Path]::GetFileName($file))
            if ($data.action -eq 'move') { [IO.File]::Move($file,$dest) }
            else { [IO.File]::Copy($file,$dest,$false) }
        }
    } else { throw '未知文件操作' }
} catch { [Console]::Out.Write($_.Exception.Message); exit 1 }
]=]

local function absolute(path)
    return path:match('^%a:[/\\]') or path:match('^[/\\][/\\][^.?/\\]')
end

local function apply(data)
    -- Windows 版 mpv 未实现子进程管道写入。只把 UTF-8 数据的十六进制数字传给 PowerShell。
    local hex = utils.format_json(data):gsub('.',function(c) return string.format('%02x',c:byte()) end)
    if #hex + #worker > 32000 then mp.osd_message('选中路径过长，请分批操作');return end
    local command = "$hex='"..hex.."'"..string.char(10)..worker
    busy = true
    mp.command_native_async({name='subprocess', playback_only=false, capture_stdout=true, capture_stderr=true,
        args={'powershell.exe','-NoProfile','-NonInteractive','-Command',command}}, function(ok,result,err)
        busy = false
        if not ok or not result or result.status ~= 0 then
            local reason = result and result.stdout or ''
            mp.msg.error(reason ~= '' and reason or tostring(err or result and result.stderr))
            mp.osd_message(reason ~= '' and reason or '文件操作失败')
        else
            mp.osd_message('操作完成')
        end
        if state.directory == data.directory and not state.hidden then scanning.rescan() end
    end)
end

local function operate(action)
    if busy then mp.osd_message('文件操作进行中');return end
    local dir = state.directory or ''
    local files = {}
    local multi = next(state.selection)
    for i,item in ipairs(state.list) do
        local selected = multi and state.selection[i] or not multi and i == state.selected
        if selected and not (action == 'playlist' and item.name:lower() == '.ordered-chapters.m3u') then
            files[#files+1] = paths.get_full_path(item,dir)
        end
    end
    local first = files[1]
    if action == 'directory' or action == 'locate' then
        local path = action == 'directory' and dir or first
        if not path then return end
        if path:match('^ftps?://') then mp.commandv('run','explorer.exe',path);return end
        if not absolute(path) then return end
        path = path:gsub('/','\\')
        if action == 'locate' then mp.commandv('run','explorer.exe','/select,',path)
        else mp.commandv('run','explorer.exe',path) end
        return
    elseif action == 'open' and first then
        local args = {'run',mp.command_native({'expand-path','~~exe_dir/mpv.exe'}),'--'}
        for _,path in ipairs(files) do args[#args+1] = path end
        mp.commandv(unpack(args))
        return
    elseif action == 'paths' and first then
        local ok,err = mp.set_property('clipboard/text',table.concat(files,'\n'))
        mp.osd_message(ok and '路径已复制' or tostring(err))
        return
    end
    if not absolute(dir) then mp.osd_message('请选择文件目录');return end
    local target = utils.join_path(dir,'.ordered-chapters.m3u')
    if action == 'remove-list' then
        files,action = {target},'recycle'
    elseif action == 'copy' or action == 'move' then
        files = {}
        for path in mp.get_property('clipboard/text',''):gmatch('[^\r\n]+') do
            files[#files+1] = path:gsub('^"(.*)"$','%1')
        end
    end
    if #files == 0 then mp.osd_message('未选择文件');return end
    for _,file in ipairs(files) do
        if not absolute(file) or not (utils.file_info(file) or {}).is_file then
            mp.osd_message('请选择有效文件');return
        end
    end
    local data = {action=action,files=files,directory=dir,replace=action=='playlist' and utils.file_info(target)~=nil}
    if action == 'playlist' and not data.replace then apply(data);return end
    local label = ({copy='复制到',move='移动到',recycle='移入回收站',playlist='覆盖播放列表'})[action]
    local destination = (action=='move' or action=='copy') and ' '..dir or ''
    controls.close()
    local subject = #files == 1 and files[1] or ('%s 等 %d 项'):format(files[1],#files)
    input.select({prompt=subject..' · '..label..destination,
        items={'取消','确认'},submit=function(id) if id==2 then apply(data) end end,
        closed=function() controls.open() end})
end

for _,item in ipairs({{'Ctrl+c','paths'},{'Ctrl+v','copy'},{'Ctrl+x','move'},{'DEL','recycle'},
    {'Alt+DEL','recycle'},{'INS','playlist'},{'Ctrl+INS','remove-list'},{'Ctrl+ENTER','open'},
    {'Ctrl+o','directory'},{'Ctrl+O','locate'}}) do
    local action = item[2]
    table.insert(state.keybinds,{item[1],'file-'..action..'-'..#state.keybinds,function() operate(action) end})
end
