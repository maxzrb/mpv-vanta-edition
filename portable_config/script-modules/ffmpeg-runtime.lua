-- 只认当前 mpv.exe 旁的运行库，不接受配置覆盖或 PATH 回退。
local mp = require 'mp'
local utils = require 'mp.utils'
local dir = mp.command_native({'expand-path', '~~exe_dir/runtimes/ffmpeg'})
local runtime = {dir = dir}
local absolute = dir and (dir:match('^%a:[/\\]') or dir:match('^[/\\][/\\]'))

function runtime.tool(name)
    if not absolute then
        mp.msg.error('无法定位 mpv.exe 所在目录')
        return nil
    end
    local path = utils.join_path(dir, name .. '.exe')
    local info = utils.file_info(path)
    if info and info.is_file then return path end
    mp.msg.error('缺少 FFmpeg 运行库工具 ' .. path)
end

return runtime
