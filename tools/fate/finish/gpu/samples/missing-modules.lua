-- 隔离脚本目录故意不提供任何 script-modules，验证 quality.lua 仍可无错误启动。
local cfg = assert(arg[1], '缺少隔离配置目录')
local props, errors = {
    ['video-params'] = nil,
    vf = {},
    ['glsl-shaders'] = {},
    interpolation = false,
    ['video-sync'] = 'audio',
    ['profile-list'] = {
        {name = 'Performance-Balanced'},
        {name = 'Performance-HighQuality'},
    },
    ['user-data/video-visual'] = {},
    ['user-data/quality'] = {},
}, {}

local mp = {}
function mp.get_property_native(key, default)
    if props[key] == nil then return default end
    return props[key]
end
function mp.get_property_bool(key, default)
    local value = props[key]
    if value == nil then return default end
    return value == true or value == 'yes'
end
function mp.get_property_number(key, default)
    return tonumber(props[key]) or default
end
function mp.get_property(key, default)
    if props[key] == nil then return default end
    return tostring(props[key])
end
function mp.set_property_native(key, value)
    props[key] = value
    return true
end
function mp.command_native(command)
    if command[1] == 'expand-path' then
        local path = command[2]
        if path:sub(1, 3) == '~~/' then return cfg .. '/' .. path:sub(4) end
        return path
    end
    return nil
end
function mp.commandv() end
function mp.command() return true end
function mp.osd_message() end
function mp.enable_messages() end
function mp.get_time() return 0 end
function mp.get_script_directory() return cfg .. '/scripts' end
function mp.add_timeout(_, callback)
    local timer = {callback = callback}
    function timer:kill() self.killed = true end
    return timer
end
function mp.register_script_message() end
function mp.register_event() end
function mp.observe_property() end

package.loaded.mp = mp
package.loaded['mp.msg'] = {
    error = function(text) errors[#errors + 1] = tostring(text) end,
    warn = function() end,
    info = function() end,
    debug = function() end,
}
package.loaded['mp.options'] = nil
package.loaded['mp.utils'] = {
    format_json = function() return '{}' end,
    parse_json = function() return {} end,
    join_path = function(left, right) return left .. '/' .. right end,
    split_path = function(path) return '.', path end,
    file_info = function() return nil end,
}

local ok, err = pcall(dofile, cfg .. '/scripts/quality.lua')
if not ok then
    io.write('startup=failed\n')
    io.write('error=' .. tostring(err) .. '\n')
    os.exit(1)
end
local quality = props['user-data/quality'] or {}
local adaptive = props['user-data/adaptive-quality'] or quality.adaptive or {}
local ai = props['user-data/ai-interpolation'] or quality.ai or {}
io.write('startup=ok\n')
io.write('quality_state=' .. tostring(quality.state or '') .. '\n')
io.write('adaptive_state=' .. tostring(adaptive.state or '') .. '\n')
io.write('adaptive_reason=' .. tostring(adaptive.reason or '') .. '\n')
io.write('ai_state=' .. tostring(ai.state or '') .. '\n')
io.write('ai_reason=' .. tostring(ai.reason or '') .. '\n')
io.write('vf=' .. tostring(#(props.vf or {})) .. '\n')
io.write('errors=' .. tostring(#errors) .. '\n')
