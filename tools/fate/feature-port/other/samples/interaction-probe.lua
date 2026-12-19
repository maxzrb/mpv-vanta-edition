-- FATE 交互探针：由真实 mpv 加载，验证快捷键与诊断菜单入口。
local mp = require 'mp'

local output_path = os.getenv('AV10_OUTPUT')
local finished = false

local function write_result(lines)
    if not output_path or finished then return end
    finished = true
    local file = assert(io.open(output_path, 'w'))
    file:write(table.concat(lines, '\n') .. '\n')
    file:close()
    mp.commandv('quit')
end

local function read_context()
    local context = mp.get_property_native('user-data/uosc/menu/context') or {}
    if not context.type then
        context = {type = mp.get_property_native('user-data/uosc/menu/type')}
    end
    return context
end

local function select_subtitle()
    for _, track in ipairs(mp.get_property_native('track-list') or {}) do
        if track.type == 'sub' and track.codec ~= 'null' then
            mp.set_property_native('sid', track.id)
            return
        end
    end
end

mp.register_event('file-loaded', function()
    if finished then return end
    select_subtitle()
    mp.add_timeout(.50, function()
        mp.commandv('keypress', 'CTRL+SHIFT+m')
        mp.add_timeout(.25, function()
            local subtitle_type = read_context().type or 'none'
            mp.commandv('script-message-to', 'uosc', 'close-menu')
            mp.add_timeout(.15, function()
                mp.commandv('script-message-to', 'av_diagnostics', 'open')
                mp.add_timeout(.25, function()
                    local diagnostic_type = read_context().type or 'none'
                    local has_gpu, has_audio = false, false
                    for _, row in ipairs(mp.get_property_native('user-data/playback-diagnostics') or {}) do
                        if row.title == '图形后端' then has_gpu = true end
                        if row.title == '音频输出' then has_audio = true end
                    end
                    mp.commandv('keypress', 'ESC')
                    write_result({
                        'subtitle-lines=' .. subtitle_type,
                        'diagnostics=' .. diagnostic_type,
                        'diagnostic-gpu-row=' .. tostring(has_gpu and 1 or 0),
                        'diagnostic-audio-row=' .. tostring(has_audio and 1 or 0),
                    })
                end)
            end)
        end)
    end)
end)

mp.add_timeout(15, function()
    write_result({'timeout=true'})
end)
