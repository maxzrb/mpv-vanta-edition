-- VST3 原生编辑器 FATE 驱动：打开窗口、核对状态，再关闭。
local mp = require 'mp'
local utils = require 'mp.utils'
local options = require 'mp.options'

local o = {
    status = '',
}
options.read_options(o, 'vst3-editor')

local function read_status()
    if o.status == '' then
        return nil
    end
    local file = io.open(o.status, 'rb')
    if not file then
        return nil
    end
    local data = file:read('*a')
    file:close()
    if not data or data == '' then
        return nil
    end
    return utils.parse_json(data)
end

local function write_status()
    mp.commandv('af-command', '@vst3', 'write-status', o.status)
end

local function print_field(name, value)
    print(name .. '=' .. value)
end

local function fail(message)
    print_field('error', message)
    mp.commandv('quit', '2')
end

mp.register_event('file-loaded', function()
    mp.add_timeout(0.4, function()
        write_status()
        local status = read_status()
        if not status then
            fail('no-status')
            return
        end
        print_field('has_editor', status.has_editor == false and 'no' or 'yes')
        if not mp.commandv('af-command', '@vst3', 'open-editor',
                           'FATE VST3 Editor') then
            fail('open-command')
            return
        end
        mp.add_timeout(0.9, function()
            write_status()
            local opened = read_status()
            if not opened then
                fail('no-open-status')
                return
            end
            print_field('editor_open', opened.editor_open == true and 'yes' or 'no')
            print_field('editor_hwnd_positive',
                        (tonumber(opened.editor_hwnd) or 0) > 0 and 'yes' or 'no')
            mp.commandv('af-command', '@vst3', 'close-editor')
            mp.add_timeout(0.5, function()
                write_status()
                local closed = read_status()
                print_field('editor_open_after_close',
                            closed and closed.editor_open == true and 'yes' or 'no')
                mp.commandv('quit')
            end)
        end)
    end)
end)
