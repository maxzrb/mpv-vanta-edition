-- GPU 分档、便携 AI 运行库与预设能力探测；只读取传入信息，不修改播放状态。
-- License: MIT
local M = {}

local VALID_TIERS = {low = true, balanced = true, medium = true, high = true}
local VALID_CLASSES = {
    low = true, balanced = true, medium = true, high = true,
    upper_high = true, flagship = true,
}

local PRESETS = {
    ['rife-dml'] = {backend = 'directml', model = 'rife_v4.25_lite.onnx', script = 'MEMC_RIFE_DML.vpy'},
    ['rife-dml-426'] = {backend = 'directml', model = 'rife_v4.26.onnx', script = 'MEMC_RIFE_DML_426.vpy'},
    ['rife-dml-heavy'] = {backend = 'directml', model = 'rife_v4.26_heavy.onnx', script = 'MEMC_RIFE_DML_426_HEAVY.vpy'},
    ['rife-dml-720'] = {backend = 'directml', model = 'rife_v4.25_lite.onnx', script = 'MEMC_RIFE_DML_PERF_720.vpy'},
    ['rife-trt'] = {backend = 'tensorrt', model = 'rife_v4.25_lite.onnx', script = 'MEMC_RIFE_NV.vpy'},
    ['rife-trt-426'] = {backend = 'tensorrt', model = 'rife_v4.26.onnx', script = 'MEMC_RIFE_NV_426.vpy'},
    ['rife-trt-heavy'] = {backend = 'tensorrt', model = 'rife_v4.26_heavy.onnx', script = 'MEMC_RIFE_NV_426_HEAVY.vpy'},
    ['rife-std'] = {backend = 'ncnn', model = nil, script = 'MEMC_RIFE_STD.vpy'},
}
local PRESET_ORDER = {
    'rife-dml', 'rife-dml-426', 'rife-dml-heavy', 'rife-dml-720',
    'rife-std', 'rife-trt', 'rife-trt-426', 'rife-trt-heavy',
}

local function trim(value)
    return tostring(value or ''):match('^%s*(.-)%s*$')
end

local function lower(value)
    return trim(value):lower()
end

local function join_path(left, right)
    local prefix = tostring(left or ''):gsub('[/\\]+$', '')
    local suffix = tostring(right or ''):gsub('^[/\\]+', '')
    if prefix == '' then return suffix end
    if suffix == '' then return prefix end
    return prefix .. '/' .. suffix
end

local function valid_tier(value, fallback)
    value = lower(value)
    return VALID_TIERS[value] and value or fallback
end

local function is_mobile(name)
    return name:find('laptop', 1, true) ~= nil
        or name:find('mobile', 1, true) ~= nil
        or name:find('notebook', 1, true) ~= nil
        or name:match('max[%s%-_]*q') ~= nil
        or name:match('%d%d%d%d%s*m%f[^%w]') ~= nil
        or name:match('%f[%a]m%f[^%w]') ~= nil
end

function M.classify(name, unknown_tier)
    local text = lower(name)
    local fallback = valid_tier(unknown_tier, 'balanced')
    if text == '' or text:find('microsoft basic', 1, true)
        or text:find('remote display', 1, true) then
        return {tier = 'low', class = 'low', vendor = 'unknown', score = 0}
    end

    if text:find('nvidia', 1, true) or text:match('^rtx%s*%d')
        or text:match('^gtx%s*%d') then
        local rtx = tonumber(text:match('rtx%s*(%d%d%d%d)'))
        if rtx then
            local performance = rtx % 100
            local tier = performance >= 60 and 'high' or 'medium'
            local class = tier
            if tier == 'high' then
                if is_mobile(text) then
                    class = 'high'
                elseif performance >= 80 then
                    class = 'flagship'
                elseif performance >= 70 then
                    class = 'upper_high'
                end
            end
            return {
                tier = tier, class = class, vendor = 'nvidia',
                score = (tier == 'high' and 4000 or 3000) + rtx,
            }
        end

        local gtx = tonumber(text:match('gtx%s*(%d%d%d%d?)'))
        if gtx then
            local tier, score
            if gtx >= 1600 then
                tier, score = 'medium', 2600 + gtx
            elseif gtx >= 1080 then
                tier, score = 'high', 2800 + gtx
            elseif gtx >= 1060 then
                tier, score = 'medium', 2500 + gtx
            elseif gtx >= 970 then
                tier, score = 'medium', 2300 + gtx
            else
                tier, score = 'low', 1200 + gtx
            end
            return {tier = tier, class = tier, vendor = 'nvidia', score = score}
        end
        if text:match('%f[%a]mx%s*%d') or text:match('%f[%a]gt%s*%d') then
            return {tier = 'low', class = 'low', vendor = 'nvidia', score = 1300}
        end
        return {tier = 'medium', class = 'medium', vendor = 'nvidia', score = 2400}
    end

    if text:find('amd', 1, true) or text:find('radeon', 1, true)
        or text:match('^rx%s*%d') then
        local rx = tonumber(text:match('rx%s*(%d%d%d%d?)'))
        if rx then
            if rx >= 5000 then
                local upper = (rx % 1000) >= 600 or (rx >= 9060 and rx < 10000)
                local tier = upper and 'high' or 'medium'
                local class = tier
                if upper then
                    if (rx >= 7800 and rx < 8000) or (rx >= 9070 and rx < 9100) then
                        class = 'upper_high'
                    end
                end
                return {tier = tier, class = class, vendor = 'amd', score = (upper and 3800 or 2800) + rx}
            end
            if rx >= 570 then
                return {tier = 'medium', class = 'medium', vendor = 'amd', score = 2400 + rx}
            end
            return {tier = 'low', class = 'low', vendor = 'amd', score = 1400 + rx}
        end
        local vega = tonumber(text:match('vega%s*(%d+)'))
        if vega and vega >= 56 then
            return {tier = 'high', class = 'high', vendor = 'amd', score = 3500 + vega}
        end
        if text:find('vega', 1, true) or text:find('radeon(tm) graphics', 1, true)
            or text:match('radeon%s+%d+m') then
            return {tier = 'low', class = 'low', vendor = 'amd', score = 1500}
        end
        return {tier = 'balanced', class = 'balanced', vendor = 'amd', score = 2000}
    end

    if text:find('intel', 1, true) or text:match('^arc') then
        local arc = text:find('arc', 1, true)
            and (tonumber(text:match('%f[%a][ab]%s*(%d+)'))
                or tonumber(text:match('arc.-(%d+)')))
        if arc then
            local tier = arc >= 500 and 'high' or 'medium'
            return {tier = tier, class = tier, vendor = 'intel',
                score = (tier == 'high' and 3600 or 2600) + arc}
        end
        if text:find('arc', 1, true) then
            return {tier = 'medium', class = 'medium', vendor = 'intel', score = 2600}
        end
        return {tier = 'low', class = 'low', vendor = 'intel', score = 1000}
    end

    return {tier = fallback, class = fallback, vendor = 'unknown', score = 1800}
end

local function memory_bytes(adapter)
    return tonumber(adapter.memory) or tonumber(adapter.ram)
        or tonumber(adapter.dedicated_memory) or 0
end

function M.normalize_adapters(raw)
    local result = {}
    if type(raw) ~= 'table' then return result end
    local function add(item, fallback_index)
        if type(item) ~= 'table' then return end
        local copied = {}
        for key, value in pairs(item) do copied[key] = value end
        copied.name = trim(copied.name)
        if copied.name == '' then copied.name = '未命名显卡' end
        copied.memory = memory_bytes(copied)
        copied.order = tonumber(copied.order) or tonumber(copied.index) or fallback_index
        copied._index = fallback_index
        result[#result + 1] = copied
    end
    if #raw > 0 then
        for index, item in ipairs(raw) do add(item, index - 1) end
    else
        local keys = {}
        for key in pairs(raw) do keys[#keys + 1] = key end
        table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
        for _, key in ipairs(keys) do add(raw[key], #result) end
    end
    table.sort(result, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.name < b.name
    end)
    return result
end

local function classified_adapter(adapter, unknown_tier)
    local kind = M.classify(adapter.name, unknown_tier)
    local copied = {}
    for key, value in pairs(adapter) do copied[key] = value end
    copied.tier, copied.class, copied.vendor, copied.score =
        kind.tier, kind.class, kind.vendor, kind.score
    local gigabytes = math.min(memory_bytes(adapter) / (1024 * 1024 * 1024), 4)
    copied.score = copied.score + gigabytes
    return copied
end

function M.select_adapter(raw, options)
    options = type(options) == 'table' and options or {}
    local unknown_tier = valid_tier(options.unknown_tier, 'balanced')
    local adapters = M.normalize_adapters(raw)
    local wanted = lower(options.configured_adapter)
    if wanted ~= '' then
        for _, adapter in ipairs(adapters) do
            if lower(adapter.name) == wanted then
                local selected = classified_adapter(adapter, unknown_tier)
                selected.configured = true
                selected.detected = true
                return selected
            end
        end
        for _, adapter in ipairs(adapters) do
            local candidate = lower(adapter.name)
            if candidate:find(wanted, 1, true) or wanted:find(candidate, 1, true) then
                local selected = classified_adapter(adapter, unknown_tier)
                selected.configured = true
                selected.detected = true
                return selected
            end
        end
        local synthetic = classified_adapter({
            name = trim(options.configured_adapter), order = -1, index = -1,
            configured = true,
        }, unknown_tier)
        synthetic.configured, synthetic.detected = true, false
        return synthetic
    end

    local best
    for _, adapter in ipairs(adapters) do
        if adapter.excluded ~= true then
            local candidate = classified_adapter(adapter, unknown_tier)
            if not best or candidate.score > best.score then best = candidate end
        end
    end
    if best then
        best.detected = true
        best.excluded = false
        return best
    end
    return {
        name = 'unknown', index = -1, order = -1, memory = 0,
        tier = unknown_tier, class = unknown_tier, vendor = 'unknown',
        score = 0, detected = false, excluded = false,
    }
end

function M.preset_info(id)
    local spec = PRESETS[id]
    if not spec then return nil end
    return {
        backend = spec.backend, model = spec.model, script = spec.script,
        ai = true,
    }
end

function M.runtime_requirements(root, config_root, preset_id)
    root, config_root = tostring(root or ''), tostring(config_root or '')
    local spec = PRESETS[preset_id]
    if not spec then return nil end
    local base = {
        join_path(root, 'VSScript.dll'),
        join_path(root, 'portable.vs'),
        join_path(root, 'python.exe'),
        join_path(root, 'Lib/site-packages/vapoursynth.pyd'),
        join_path(root, 'Lib/site-packages/k7sfunc/__init__.py'),
        join_path(root, 'vs-plugins/akarin.dll'),
        join_path(config_root, 'vs/' .. spec.script),
    }
    local extra = {}
    if spec.backend == 'directml' then
        extra = {
            join_path(root, 'vs-plugins/vsort.dll'),
            join_path(root, 'vs-plugins/vsort/DirectML.dll'),
            join_path(root, 'vs-plugins/vsort/onnxruntime.dll'),
            join_path(root, 'vs-plugins/models/rife_v2/' .. spec.model),
        }
    elseif spec.backend == 'tensorrt' then
        extra = {
            join_path(root, 'vs-plugins/vstrt.dll'),
            join_path(root, 'vs-plugins/models/rife_v2/' .. spec.model),
            join_path(root, 'vs-plugins/vsmlrt-cuda/trtexec.exe'),
            join_path(root, 'vs-plugins/vsmlrt-cuda/nvinfer_10.dll'),
            join_path(root, 'vs-plugins/vsmlrt-cuda/nvonnxparser_10.dll'),
        }
    elseif spec.backend == 'ncnn' then
        extra = {{
            join_path(root, 'vs-plugins/rife.dll'),
            join_path(root, 'vs-plugins/librife.dll'),
        }}
    end
    return {base = base, extra = extra, backend = spec.backend, model = spec.model}
end

local function check_requirements(requirements, exists)
    local missing = {}
    for _, requirement in ipairs(requirements or {}) do
        if type(requirement) == 'table' then
            local found = false
            for _, path in ipairs(requirement) do
                if exists(path) then found = true; break end
            end
            if not found then
                missing[#missing + 1] = table.concat(requirement, '|')
            end
        elseif not exists(requirement) then
            missing[#missing + 1] = requirement
        end
    end
    return #missing == 0, missing
end

local function basename(path)
    return tostring(path or ''):match('([^/\\]+)$') or tostring(path or '')
end

local function runtime_missing_reason(prefix, missing)
    local first = missing and missing[1]
    return prefix .. '：缺少 ' .. basename(first)
end

local function mvt_capability(root, config_root, exists)
    local required = {
        join_path(root, 'VSScript.dll'),
        join_path(root, 'python.exe'),
        join_path(root, 'Lib/site-packages/vapoursynth.pyd'),
        join_path(root, 'Lib/site-packages/k7sfunc/__init__.py'),
        join_path(root, 'vs-plugins/libmvtools.dll'),
        join_path(root, 'vs-plugins/akarin.dll'),
        join_path(config_root, 'vs/MEMC_MVT_LQ.vpy'),
    }
    local ready, missing = check_requirements(required, exists)
    return {
        ready = ready,
        state = ready and 'ready' or 'missing',
        reason = ready and 'MVTools 运行库就绪' or runtime_missing_reason('MVTools 运行库不完整', missing),
        missing = missing,
    }
end

function M.inspect(input)
    input = type(input) == 'table' and input or {}
    local root = input.root or ''
    local config_root = input.config_root or ''
    local exists = type(input.exists) == 'function' and input.exists or function() return false end
    local selected = M.select_adapter(input.adapters, {
        configured_adapter = input.configured_adapter,
        unknown_tier = input.unknown_tier,
    })
    local tier_override = lower(input.tier_override)
    if VALID_TIERS[tier_override] then selected.tier = tier_override end
    if not VALID_CLASSES[selected.class] then selected.class = selected.tier end

    local backends = {}
    local presets = {}
    local shared_requirements = {
        join_path(root, 'VSScript.dll'),
        join_path(root, 'portable.vs'),
        join_path(root, 'python.exe'),
        join_path(root, 'Lib/site-packages/vapoursynth.pyd'),
        join_path(root, 'Lib/site-packages/k7sfunc/__init__.py'),
        join_path(root, 'vs-plugins/akarin.dll'),
    }
    local shared_ok, shared_missing = check_requirements(shared_requirements, exists)
    local base_missing = not shared_ok and shared_missing or nil
    for _, id in ipairs(PRESET_ORDER) do
        local spec = PRESETS[id]
        local requirements = M.runtime_requirements(root, config_root, id)
        local base_ok, missing = check_requirements(requirements.base, exists)
        local ok, reason, state = false, '', 'unavailable'
        if not base_ok then
            if not shared_ok then
                reason = runtime_missing_reason('VapourSynth 运行库不完整', shared_missing)
                missing = shared_missing
            else
                reason = '补帧脚本缺失：' .. basename(missing[1])
            end
            state = 'missing'
        elseif spec.backend == 'directml' and selected.excluded == true then
            reason, state = '当前显卡被 DirectML 补帧策略排除', 'unsupported'
        elseif spec.backend == 'tensorrt' and selected.vendor ~= 'nvidia' then
            reason, state = 'TensorRT 补帧需要已识别的 NVIDIA 显卡', 'unsupported'
        else
            local extra_ok, extra_missing = check_requirements(requirements.extra, exists)
            if not extra_ok then
                local label = spec.backend == 'directml' and 'DirectML 补帧'
                    or spec.backend == 'tensorrt' and 'TensorRT 补帧'
                    or 'NCNN RIFE'
                reason, state = runtime_missing_reason(label .. '运行库不完整', extra_missing), 'missing'
                missing = extra_missing
            else
                ok, reason, state = true, '运行库与模型就绪', 'ready'
                missing = {}
            end
        end
        local entry = {
            ready = ok, state = state, reason = reason, missing = missing,
            backend = spec.backend, model = spec.model, script = spec.script,
        }
        presets[id] = entry
        local backend = backends[spec.backend]
        if not backend then
            backend = {ready = false, state = state, reason = reason, missing = missing}
            backends[spec.backend] = backend
        end
        if ok and spec.backend == 'tensorrt' then
            backend.ready = true
            backend.state = 'ready'
            backend.reason = 'TensorRT 运行库与 NVIDIA 显卡就绪'
            backend.missing = {}
        elseif ok and not backend.ready then
            backend.ready = true
            backend.state = 'ready'
            backend.reason = spec.backend == 'directml' and 'DirectML 运行库与目标显卡就绪'
                or 'NCNN RIFE 插件就绪'
            backend.missing = {}
        end
    end

    if base_missing then
        for _, name in ipairs({'directml', 'tensorrt', 'ncnn'}) do
            backends[name] = backends[name] or {}
            backends[name].ready = false
            backends[name].state = 'missing'
            backends[name].reason = runtime_missing_reason('VapourSynth 运行库不完整', base_missing)
            backends[name].missing = base_missing
        end
    else
        if not backends.directml then
            backends.directml = selected.excluded == true
                and {ready = false, state = 'unsupported', reason = '当前显卡被 DirectML 补帧策略排除', missing = {}}
                or {ready = false, state = 'missing', reason = 'DirectML 运行库不完整', missing = {}}
        end
        if not backends.tensorrt then
            backends.tensorrt = selected.vendor ~= 'nvidia'
                and {ready = false, state = 'unsupported', reason = 'TensorRT 补帧需要已识别的 NVIDIA 显卡', missing = {}}
                or {ready = false, state = 'missing', reason = 'TensorRT 运行库不完整', missing = {}}
        end
        if not backends.ncnn then
            backends.ncnn = {ready = false, state = 'missing', reason = '未找到 NCNN RIFE 插件', missing = {}}
        end
    end

    local available_backends = {}
    for _, name in ipairs({'directml', 'tensorrt', 'ncnn'}) do
        if backends[name] and backends[name].ready then available_backends[#available_backends + 1] = name end
    end

    return {
        detected = selected.detected == true,
        gpu = selected.name,
        gpu_index = tonumber(selected.index) or tonumber(selected._index) or -1,
        gpu_memory = memory_bytes(selected),
        tier = selected.tier,
        class = selected.class,
        vendor = selected.vendor,
        excluded = selected.excluded == true,
        configured = selected.configured == true,
        backends = backends,
        presets = presets,
        available_backends = available_backends,
        fallback = {mvt = mvt_capability(root, config_root, exists)},
        runtime = {
            root = root, config_root = config_root,
            vapoursynth = base_missing == nil,
        },
    }
end

return M
