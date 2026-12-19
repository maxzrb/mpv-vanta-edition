-- SOURCE: https://github.com/kelciour/mpv-scripts/blob/master/sub-export.lua
-- COMMIT: 29 Aug 2018 5039d8b
--
-- Usage:
-- add bindings to input.conf:
-- key   script-message-to sub_export export-selected-subtitles
--
--  Note:
--     The script support subtitles in srt, ass, and sup formats.
--  Note:
--     A small circle at the top-right corner is a sign that export is happenning now.
--  Note:
--     The exported subtitles will be automatically selected with visibility set to true.
--  Note:
--     It could take ~1-5 minutes to export subtitles.

local msg = require 'mp.msg'
local utils = require 'mp.utils'
local script_dir = mp.get_script_directory() or utils.split_path(debug.getinfo(1, 'S').source:gsub('^@', ''))
local runtime = dofile(utils.join_path(script_dir, '../script-modules/ffmpeg-runtime.lua'))
local options = require "mp.options"

---- Script Options ----
local o = {
    -- eng=English, chs=Chinese
    language = "eng",
}

options.read_options(o)
------------------------

local active
local sequence = 0

local function message(zh, en)
    local text = o.language == 'chs' and zh or en
    msg.info(text)
    mp.osd_message(text, 3)
end

local function cancel()
    local task = active
    active = nil
    if task and task.request then mp.abort_async_command(task.request) end
end

local function export_selected_subtitles()
    local track = mp.get_property_native('current-tracks/sub')
    local media = mp.get_property('path')
    if not media or not track then return message('请先选择内封字幕', 'Select an embedded subtitle track') end
    if track.external then return message('当前选择的是外挂字幕', 'The selected subtitle is external') end
    local ext = ({subrip='srt', ass='ass', ssa='ass', hdmv_pgs_subtitle='sup'})[track.codec]
    if not ext or not track['ff-index'] then return message('此字幕格式不支持导出', 'Unsupported subtitle format') end
    cancel()
    sequence = sequence + 1
    local dir = utils.split_path(media)
    local stem = mp.get_property('filename/no-ext')
    for _, part in ipairs({track.title or '', track.lang or ''}) do
        if part ~= '' then stem = stem .. '.' .. part:gsub('[<>:"/\\|?*%c]', '_') end
    end
    local ffmpeg = runtime.tool('ffmpeg')
    if not ffmpeg then return message('缺少 FFmpeg 运行库', 'Missing FFmpeg runtime') end
    local function stage_in(folder)
        local name = utils.join_path(folder, stem)
        local prefix = name .. '.vanta-' .. mp.get_property('pid') .. '-' .. sequence
        local tmp = prefix .. '.' .. ext
        if utils.file_info(tmp) then return end
        local file = io.open(tmp, 'wb')
        if file then file:close();return tmp, name end
    end
    local tmp, name = stage_in(dir)
    if not tmp then tmp, name = stage_in(os.getenv('TEMP') or '/tmp') end
    if not tmp then return message('无法创建字幕文件', 'Cannot create subtitle file') end
    local task = {media=media, sid=track.id}
    active = task
    message('正在导出字幕', 'Exporting subtitles')
    task.request = mp.command_native_async({name='subprocess', playback_only=true,
        args={ffmpeg,'-nostdin','-y','-loglevel','error','-i',media,'-map','0:' .. track['ff-index'],'-c:s','copy',tmp}},
        function(ok, result)
            if active ~= task then os.remove(tmp);return end
            active = nil
            if mp.get_property('path') ~= media or mp.get_property_number('sid') ~= task.sid then os.remove(tmp);return end
            if not ok or not result or result.status ~= 0 then os.remove(tmp);return message('字幕导出失败，请查看 FFmpeg 日志', 'Subtitle export failed; see FFmpeg log') end
            local dest = name .. '.' .. ext
            local suffix = 1
            while utils.file_info(dest) do
                dest = name .. '.' .. suffix .. '.' .. ext
                suffix = suffix + 1
            end
            if not os.rename(tmp,dest) then os.remove(tmp);return message('无法保存导出的字幕', 'Cannot save exported subtitles') end
            if mp.commandv('sub-add',dest,'select') then mp.set_property_bool('sub-visibility',true) end
            message('字幕已导出：' .. dest, 'Subtitle exported: ' .. dest)
        end)
end

mp.register_event('end-file', cancel)
mp.observe_property('sid','native',function() if active and mp.get_property_number('sid') ~= active.sid then cancel() end end)
mp.register_script_message('cancel-export', cancel)
mp.register_script_message('export-selected-subtitles', export_selected_subtitles)
