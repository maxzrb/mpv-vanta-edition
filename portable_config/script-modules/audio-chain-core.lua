-- 音频滤镜链顺序的纯函数定义。
--
-- 普通顺序：升混 → BEQ → VST3 → 响度 → 物理接线 → 逐音箱测试。
-- 立体声升混时 VST3 提前到升混之前，让只支持双声道的常见插件仍能加载；
-- BEQ 留在升混之后，继续按最终多声道布局计算低音炮。
local M = {}

local function label_of(filter)
    return type(filter) == 'table' and tostring(filter.label or '') or ''
end

function M.is_upmix(filter)
    local label = label_of(filter)
    return label == 'audio-upmix' or label == 'audio-upmix-ch'
end

function M.is_vst3(filter)
    return label_of(filter):match('^vst3%-%d+$') ~= nil
end

function M.is_loudness(filter)
    return label_of(filter) == 'audio-loudness'
end

function M.is_test(filter)
    return label_of(filter) == 'audio-speaker-test'
end

function M.is_route(filter)
    local label = label_of(filter)
    return label == 'vchmap' or label == 'vchmap-ch'
end

function M.is_after_beq(filter)
    return M.is_vst3(filter) or M.is_loudness(filter) or M.is_test(filter) or M.is_route(filter)
end

function M.is_owned(filter)
    return M.is_upmix(filter) or M.is_loudness(filter) or M.is_test(filter)
end

-- 把已有链与新生成的本脚本滤镜重新装配成固定顺序。
-- wanted：{ upmix = {filter...}, loudness = filter|nil, test = filter|nil }
function M.build(chain, wanted)
    wanted = type(wanted) == 'table' and wanted or {}
    local middle, routes, vst = {}, {}, {}
    local has_upmix = #(wanted.upmix or {}) > 0
    for _, filter in ipairs(chain or {}) do
        if not M.is_owned(filter) then
            if M.is_route(filter) then
                routes[#routes + 1] = filter
            elseif has_upmix and M.is_vst3(filter) then
                vst[#vst + 1] = filter
            else
                middle[#middle + 1] = filter
            end
        end
    end

    local out = {}
    for _, filter in ipairs(vst) do out[#out + 1] = filter end
    for _, filter in ipairs(wanted.upmix or {}) do out[#out + 1] = filter end
    for _, filter in ipairs(middle) do out[#out + 1] = filter end
    if wanted.loudness then out[#out + 1] = wanted.loudness end
    for _, filter in ipairs(routes) do out[#out + 1] = filter end
    if wanted.test then out[#out + 1] = wanted.test end
    return out
end

-- 比较链结构与本脚本拥有的 graph。用户调整外来滤镜参数时不重建整条链。
function M.signature(chain)
    local rows = {}
    for _, filter in ipairs(chain or {}) do
        local label = label_of(filter)
        local name = tostring(type(filter) == 'table' and filter.name or '')
        local enabled = type(filter) == 'table' and filter.enabled == true and '1' or '0'
        local extra = ''
        if M.is_owned(filter) and type(filter.params) == 'table' then
            extra = tostring(filter.params.graph or '')
        end
        rows[#rows + 1] = table.concat({ name, label, enabled, extra }, '\31')
    end
    return table.concat(rows, '\30')
end

return M
