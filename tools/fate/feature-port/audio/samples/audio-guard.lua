-- 换轨保护固定场景：用可观察的 mp 桩模拟两次网络提前 EOF。
local M = {}

function M.NewScenario()
    local events, hooks, props = {}, {}, {
        path = 'https://example.invalid/show.mkv',
        ['demuxer-via-network'] = true,
        duration = 100,
        seekable = true,
        ['play-direction'] = 'forward',
        ['options/rebase-start-time'] = true,
        ['options/end'] = 'none',
        ['options/length'] = 'none',
        ['options/frames'] = 'all',
        playlist = { { id = 'entry-1' } },
        ['playlist-current-pos'] = 0,
        ['time-pos'] = 1,
        seeking = false,
        ['eof-reached'] = false,
        pause = false,
        aid = 2,
        ['options/aid'] = 'auto',
        ['options/sid'] = 'auto',
        ['options/pause'] = 'no',
        ['options/speed'] = 1,
    }
    local commands, clock = {}, 1
    local function get(name, default)
        local value = props[name]
        if value == nil then return default end
        return value
    end
    local mp = {
        get_property_native = get,
        get_property = get,
        get_property_bool = function(name, default)
            local value = props[name]
            if value == nil then return default end
            return value == true
        end,
        get_property_number = function(name)
            return type(props[name]) == 'number' and props[name] or nil
        end,
        set_property_native = function(name, value) props[name] = value end,
        commandv = function(...)
            local parts = {}
            for index = 1, select('#', ...) do parts[index] = tostring(select(index, ...)) end
            commands[#commands + 1] = table.concat(parts, ':')
        end,
        get_time = function() return clock end,
        add_timeout = function()
            return { kill = function() end }
        end,
        observe_property = function() end,
        unobserve_property = function() end,
        register_event = function(name, callback)
            events[name] = events[name] or {}
            events[name][#events[name] + 1] = callback
        end,
        add_hook = function(name, priority, callback)
            hooks[name] = hooks[name] or {}
            hooks[name][priority] = callback
        end,
        osd_message = function() end,
    }
    local msg = { warn = function() end, info = function() end }
    local function emit_event(name, event)
        for _, callback in ipairs(events[name] or {}) do callback(event or {}) end
    end
    local function run_hook(name)
        local list = hooks[name] or {}
        local priorities = {}
        for priority in pairs(list) do priorities[#priorities + 1] = priority end
        table.sort(priorities)
        for _, priority in ipairs(priorities) do list[priority]() end
    end
    local function advance(seconds)
        clock = clock + seconds
    end
    props.mp, props.msg = mp, msg
    return props, commands, emit_event, run_hook, advance
end

return M
