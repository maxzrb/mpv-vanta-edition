-- 刷新率兼容：跟随片源刷新率时按什么顺序挑刷新率，和每台显示器记住的“这个模式不能用”怎么记。
-- 只有纯函数：挑模式在 vision.lua 的 dm_target，问“画面正常吗”和记忆在 vision_monitor.lua。
-- 回归测试（tests/regression/test-refresh-compat.py）直接执行这个文件。
--
-- 有的显示器不支持 24 Hz（列表里没有），有的列着却黑屏。片源帧率的整数倍（48 / 72 / 96 / 120 Hz）
-- 播出来一样不抖，所以对应刷新率用不了时先试整数倍，再不行才不换刷新率。

local M = {}

-- Windows 把 23.976 / 29.97 / 47.952 / 59.94 / 119.88 Hz 列成 23 / 29 / 47 / 59 / 119
M.EXACT = {[23] = 23.976, [29] = 29.97, [47] = 47.952, [59] = 59.94, [119] = 119.88}
-- 24 没有就用 23（反过来也一样）：差千分之一，四十来秒补一帧
M.PAIR = {[24] = 23, [23] = 24, [30] = 29, [29] = 30, [60] = 59, [59] = 60,
          [48] = 47, [47] = 48, [120] = 119, [119] = 120}
local FAMILY = {[23] = 24, [29] = 30, [47] = 48, [59] = 60, [119] = 120}
-- 兼容模式只用 ≥ 这个刷新率的模式：黑屏的多半是 24 / 25 / 30 Hz 这些低刷新率
M.COMPAT_MIN = 47
M.MAX_MULTIPLE = 6

function M.exact(hz) return M.EXACT[hz] or hz end

-- 记忆按“家族”：23 和 24 记成 24，显示器不行的通常是这一档
function M.family(hz) return FAMILY[hz] or hz end

-- 记住的模式：3840x2160@24
function M.key(w, h, hz) return string.format('%dx%d@%d', w, h, M.family(hz)) end

-- 给人看的刷新率：23.976、24
function M.label(hz)
    local e = M.EXACT[hz]
    return e and string.format('%.3f', e):gsub('0+$', '') or tostring(hz)
end

-- 记住的一档给人看：23.976 / 24
function M.family_label(hz)
    local f = M.family(hz)
    local low = M.PAIR[f]
    return low and M.EXACT[low] and (M.label(low) .. ' / ' .. f) or tostring(f)
end

-- 记住的模式给人看：3840×2160 23.976 / 24 Hz
function M.key_label(key)
    local w, h, hz = tostring(key):match('^(%d+)x(%d+)@(%d+)$')
    return w and string.format('%s×%s %s Hz', w, h, M.family_label(tonumber(hz))) or tostring(key)
end

-- 片源帧率 → 刷新率代码（和 Windows 列出来的一样）
function M.code(rate)
    if not rate or rate <= 0 then return nil end
    for code, exact in pairs(M.EXACT) do
        if math.abs(rate - exact) < 0.02 then return code end
    end
    return math.floor(rate + 0.5)
end

-- 这个刷新率是不是帧率的整数倍（默认误差万分之 5；配对时放宽到千分之 1.5：24 Hz 放 23.976）；
-- 第二个结果是几倍
function M.whole(fps, hz, tolerance)
    if not fps or fps <= 0 or not hz then return false end
    local r = M.exact(hz)
    local n = math.floor(r / fps + 0.5)
    return n >= 1 and math.abs(r - n * fps) / r < (tolerance or 0.0005), n
end

-- 挑刷新率的顺序。want：片源（或插帧后）的帧率；cur：显示器现在的刷新率；compat：兼容模式。
-- direct：对应的刷新率和配对的（24 → 23）；multiples：现在的刷新率（已经是整数倍时，不用换），
-- 然后 2 到 6 倍。兼容模式两张表都去掉低于 COMPAT_MIN 的，现在的刷新率是整数倍时排最前。
function M.candidates(want, cur, compat)
    local direct, multiples, seen = {}, {}, {}
    if not want or want <= 0 then return direct, multiples end
    local min = compat and M.COMPAT_MIN or 0
    local function add(list, z, rate)
        if not z or seen[z] or z < min then return end
        -- 配对的刷新率差得太多（帧率不是 23.976 / 24 这样的一对）就不算
        if rate and math.abs(M.exact(z) - rate) / rate >= 0.0015 then return end
        seen[z] = true
        list[#list + 1] = z
    end
    local keep = cur and M.whole(want, cur)
    if compat and keep then add(direct, cur) end
    local z = M.code(want)
    add(direct, z)
    add(direct, M.PAIR[z], want)
    if keep then add(multiples, cur) end
    for n = 2, M.MAX_MULTIPLE do
        local rate = want * n
        local c = M.code(rate)
        add(multiples, c, rate)
        add(multiples, M.PAIR[c], rate)
    end
    return direct, multiples
end

-- 这台显示器记住的（vision_monitor 公布的 user-data/vision/refresh）：这个模式能不能用
-- memory = {bad = {['3840x2160@24'] = …}, exclude = {['24'] = true}}；session = 这次播放器里切失败过的
function M.usable(memory, session, w, h, hz)
    if session and session[w .. 'x' .. h .. '@' .. hz] then return false end
    if type(memory) ~= 'table' then return true end
    if type(memory.exclude) == 'table' and memory.exclude[tostring(M.family(hz))] then return false end
    if type(memory.bad) == 'table' and memory.bad[M.key(w, h, hz)] then return false end
    return true
end

return M
