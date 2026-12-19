-- 固定输入回放：只调用生产策略模块并输出规范化结果。
local data = assert(dofile(assert(arg[1], '缺少固定输入')))
local gpu = dofile('portable_config/script-modules/gpu-capability.lua')
local adaptive = dofile('portable_config/script-modules/adaptive-quality-core.lua')
local ai = dofile('portable_config/script-modules/ai-interpolation-core.lua')

local function join(value)
    local result = {}
    for index, item in ipairs(value or {}) do result[index] = tostring(item) end
    return table.concat(result, ',')
end

local function line(section, name, ...)
    local values = {section, name, ...}
    for index, value in ipairs(values) do values[index] = tostring(value) end
    io.write(table.concat(values, '|'), '\n')
end

for _, name in ipairs(data.classification or {}) do
    local kind = gpu.classify(name, 'balanced')
    line('class', name, kind.tier, kind.class, kind.vendor)
end

for _, case in ipairs(data.adapter_cases or {}) do
    local selected = gpu.select_adapter(case.adapters, {
        configured_adapter = case.configured,
        unknown_tier = 'balanced',
    })
    line('adapter', case.name, selected.name, selected.tier, selected.class,
        selected.vendor, selected.index or selected._index or -1,
        selected.detected == true and 'yes' or 'no',
        selected.configured == true and 'yes' or 'no')
end

local runtime = data.runtime or {}
local root, config = runtime.root or '', runtime.config_root or ''
for _, case in ipairs(runtime.cases or {}) do
    local exists = {}
    for _, raw in ipairs(case.exists or {}) do
        local path = raw:gsub('%$ROOT', root):gsub('%$CONFIG', config)
        exists[path] = true
    end
    local capability = gpu.inspect({
        root = root,
        config_root = config,
        exists = function(path) return exists[path] == true end,
        adapters = {{name = case.gpu, order = 0, excluded = false}},
        unknown_tier = 'balanced',
    })
    local preset_order = {
        'rife-dml', 'rife-dml-426', 'rife-dml-heavy', 'rife-dml-720',
        'rife-std', 'rife-trt', 'rife-trt-426', 'rife-trt-heavy',
    }
    local presets = {}
    for _, id in ipairs(preset_order) do
        presets[#presets + 1] = id .. '=' .. tostring(capability.presets[id].state)
    end
    line('runtime', case.name, capability.gpu, capability.tier, capability.class,
        capability.vendor,
        #capability.available_backends > 0 and table.concat(capability.available_backends, ',') or 'none',
        capability.fallback.mvt.ready and 'mvt=ready' or 'mvt=missing',
        table.concat(presets, ';'))
end

local plan_gpu = {
    low = {tier = 'low', class = 'low', vendor = 'intel', gpu = 'Intel UHD'},
    balanced = {tier = 'balanced', class = 'balanced', vendor = 'unknown', gpu = 'unknown'},
    medium = {tier = 'medium', class = 'medium', vendor = 'nvidia', gpu = 'RTX 4050'},
    high = {tier = 'high', class = 'high', vendor = 'nvidia', gpu = 'RTX 4060'},
    high_flagship = {tier = 'high', class = 'flagship', vendor = 'nvidia', gpu = 'RTX 4090'},
}

for _, case in ipairs(data.adaptive_plans or {}) do
    local input = {capability = plan_gpu[case.gpu] or plan_gpu.balanced, video = case.video}
    for key, value in pairs(case.input or {}) do input[key] = value end
    local plan = adaptive.plan(input, case.options)
    local ladder = {}
    for index, entry in ipairs(plan.ladder or {}) do ladder[index] = entry.id end
    line('adaptive', case.name, plan.state, plan.reason, plan.profile,
        plan.suggested, plan.level, string.format('%.0f', plan.pixel_rate or 0),
        #ladder > 0 and table.concat(ladder, '>') or 'none',
        plan.concurrent_ai and 'concurrent' or 'single')
end

for _, case in ipairs(data.adaptive_guards or {}) do
    local guard = adaptive.new_guard(case.options)
    guard:reset(0, 0)
    local actions = {}
    for _, sample in ipairs(case.samples or {}) do
        local action = guard:step(sample, sample.now)
        if action then
            actions[#actions + 1] = string.format('%s:%s:%s', tostring(sample.now),
                action.action, action.reason)
        end
    end
    line('adaptive_guard', case.name, #actions > 0 and table.concat(actions, ',') or 'none')
end

local function ai_capability(kind)
    local result = {
        tier = 'high', class = 'flagship', vendor = 'nvidia', gpu = 'RTX 4090',
        available_backends = {}, backends = {}, presets = {},
        fallback = {mvt = {ready = false, state = 'missing', reason = '', missing = {}}},
    }
    local function set_backend(name, ready, state, reason)
        result.backends[name] = {ready = ready, state = state, reason = reason or '', missing = {}}
    end
    local function set_preset(id, ready, backend)
        result.presets[id] = {
            ready = ready, backend = backend,
            state = ready and 'ready' or 'missing',
            reason = ready and '运行库与模型就绪' or '缺少运行文件', missing = {},
        }
    end
    if kind == 'nvidia_full' then
        set_backend('directml', true, 'ready')
        set_backend('tensorrt', true, 'ready')
        set_backend('ncnn', false, 'missing')
        set_preset('rife-dml', true, 'directml')
        set_preset('rife-trt', true, 'tensorrt')
        result.available_backends = {'directml', 'tensorrt'}
    elseif kind == 'all_full' then
        set_backend('directml', true, 'ready')
        set_backend('tensorrt', true, 'ready')
        set_backend('ncnn', true, 'ready')
        set_preset('rife-dml', true, 'directml')
        set_preset('rife-trt', true, 'tensorrt')
        set_preset('rife-std', true, 'ncnn')
        result.available_backends = {'directml', 'tensorrt', 'ncnn'}
    elseif kind == 'mvt_only' then
        set_backend('directml', false, 'missing', '缺少 DirectML 运行库')
        set_backend('tensorrt', false, 'missing', '缺少 TensorRT 运行库')
        set_backend('ncnn', false, 'missing', '未找到 NCNN RIFE 插件')
        result.available_backends = {}
        result.fallback.mvt = {ready = true, state = 'ready', reason = 'MVTools 运行库就绪', missing = {}}
    elseif kind == 'directml_only' then
        set_backend('directml', true, 'ready')
        set_backend('tensorrt', false, 'unsupported', 'TensorRT 补帧需要已识别的 NVIDIA 显卡')
        set_backend('ncnn', false, 'missing', '未找到 NCNN RIFE 插件')
        set_preset('rife-dml', true, 'directml')
        result.presets['rife-trt'] = {
            ready = false, state = 'unsupported', backend = 'tensorrt',
            reason = 'TensorRT 补帧需要已识别的 NVIDIA 显卡', missing = {},
        }
        result.available_backends = {'directml'}
        result.fallback.mvt = {ready = true, state = 'ready', reason = 'MVTools 运行库就绪', missing = {}}
    elseif kind == 'low' then
        result.tier, result.class, result.vendor, result.gpu = 'low', 'low', 'intel', 'Intel UHD'
        set_backend('directml', false, 'missing', '')
        set_backend('tensorrt', false, 'unsupported', '')
        set_backend('ncnn', false, 'missing', '')
    elseif kind == 'balanced' then
        result.tier, result.class, result.vendor, result.gpu = 'balanced', 'balanced', 'unknown', 'unknown'
        set_backend('directml', false, 'missing', '')
        set_backend('tensorrt', false, 'unsupported', '')
        set_backend('ncnn', false, 'missing', '')
    end
    return result
end

for _, case in ipairs(data.ai_plans or {}) do
    local input = {
        capability = ai_capability(case.capability),
        video = case.video,
        video_ready = case.video ~= nil,
    }
    for key, value in pairs(case.input or {}) do input[key] = value end
    local plan = ai.plan(input, case.options)
    line('ai', case.name, plan.state, plan.reason, plan.backend or '',
        plan.preset or '', plan.managed and 'managed' or 'unmanaged', plan.fallback)
end

for _, case in ipairs(data.warmup or {}) do
    local warmup = ai.new_warmup(case.options)
    warmup:start(0, case.source_fps, 'test')
    warmup:mark_initialized(case.initialized or 0)
    local values = {}
    for _, sample in ipairs(case.samples or {}) do
        local result = warmup:step(sample.now, sample.fps, {paused = sample.paused})
        local text = string.format('%s:%s:%s', tostring(sample.now), result.action, result.phase or '')
        if result.reason and result.reason ~= '' then text = text .. ':' .. result.reason end
        values[#values + 1] = text
    end
    line('warmup', case.name, table.concat(values, ','))
end

for _, case in ipairs(data.ai_guards or {}) do
    local guard = ai.new_guard(case.options)
    guard:reset(0, 0)
    local actions = {}
    for _, sample in ipairs(case.samples or {}) do
        local action = guard:step(sample, sample.now)
        if action then
            actions[#actions + 1] = string.format('%s:%s:%s', tostring(sample.now),
                action.action, action.reason)
        end
    end
    line('ai_guard', case.name, #actions > 0 and table.concat(actions, ',') or 'none')
end
