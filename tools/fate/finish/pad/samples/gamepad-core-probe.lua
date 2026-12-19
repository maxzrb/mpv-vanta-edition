-- FATE 固定探针：只调用生产纯逻辑模块并发布规范化结果。
local mp = require 'mp'
local utils = require 'mp.utils'

local input_path = os.getenv('PAD_FATE_INPUT')
local core_path = os.getenv('PAD_FATE_CORE')

local function bool(value)
    return value and 'true' or 'false'
end

local function join_conflicts(conflicts)
    return table.concat(conflicts or {}, ',')
end

local function run()
    local core = dofile(core_path)
    local file, open_error = io.open(input_path, 'rb')
    assert(file, open_error)
    local raw = file:read('*a')
    file:close()
    local sample = assert(utils.parse_json(raw))
    local output = {}

    local defaults = core.normalize({})
    local default_parts = { 'core', 'default' }
    for _, field in ipairs(sample.core.defaults_fields) do
        local group, key = field:match('^(%w+)%.(.+)$')
        local mapping = group == 'player' and defaults.player or defaults.nav
        default_parts[#default_parts + 1] = field .. '=' .. tostring(mapping[key] or '')
    end
    output[#output + 1] = table.concat(default_parts, '|')

    for _, item in ipairs(sample.core.capabilities) do
        local result = core.capability(item.present, item.input_gamepad, item.enabled, item.enable_setting)
        output[#output + 1] = table.concat({
            'core', 'cap', item.name,
            'available=' .. bool(result.available),
            'enabled=' .. bool(result.enabled),
            'active=' .. bool(result.active),
            'input_gamepad=' .. bool(result.input_gamepad),
            'reason=' .. result.reason,
        }, '|')
    end

    for _, item in ipairs(sample.core.mappings) do
        local cfg = core.normalize(item.raw)
        local parts = { 'core', 'map', item.name }
        for _, field in ipairs(item.fields) do
            local group, key = field:match('^(%w+)%.(.+)$')
            local mapping = group == 'player' and cfg.player or cfg.nav
            parts[#parts + 1] = field .. '=' .. tostring(mapping[key] or '')
        end
        parts[#parts + 1] = 'conflicts=' .. join_conflicts(cfg.conflicts)
        output[#output + 1] = table.concat(parts, '|')
    end

    for _, item in ipairs(sample.core.resolve) do
        local cfg = core.normalize(item.raw)
        local action = core.resolve(cfg, item.button, item.ctx, item.held)
        if action then
            output[#output + 1] = table.concat({
                'core', 'resolve', item.name,
                'scope=' .. action.scope,
                'action=' .. action.action,
                'key=' .. action.key,
                'repeatable=' .. bool(action.repeatable),
            }, '|')
        else
            output[#output + 1] = table.concat({ 'core', 'resolve', item.name, 'nil' }, '|')
        end
    end
    return output
end

local ok, result = xpcall(run, debug.traceback)
if not ok then
    result = { 'error=' .. tostring(result):gsub('[\r\n]+', ' ') }
end
mp.set_property_native('user-data/gamepad-test/result', result)
mp.set_property_bool('user-data/gamepad-test/ready', true)
