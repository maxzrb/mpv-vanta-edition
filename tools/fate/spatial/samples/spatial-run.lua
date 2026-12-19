-- FATE 驱动：直接执行真实模块 spatial-core.lua 的纯函数并打印规范化结果。
local core = dofile(arg[2] or 'tmp/vanta-av/app/portable_config/script-modules/spatial-core.lua')
local sample = dofile(arg[1] or 'tmp/av9/spatial/fate/samples/spatial.lua')

for _, c in ipairs(sample.derive or {}) do
    print('== derive ' .. c.name .. ' ==')
    io.write(core.derive(c.base, { generator = c.generator, params = c.params }))
    print('')
end

for _, c in ipairs(sample.cycle or {}) do
    local seq = { c.start }
    local x = c.start
    for _ = 1, c.n do x = core.next(x); seq[#seq + 1] = x end
    print('cycle start=' .. c.start .. ' -> ' .. table.concat(seq, '/'))
end

for _, c in ipairs(sample.step or {}) do
    print(string.format('step %s %s %s from=%s -> %s', c.gen, c.key, c.delta,
        tostring(c.cur), core.format_number(core.step_param(c.gen, c.key, c.cur, c.delta))))
end

for _, c in ipairs(sample.menu or {}) do
    print('== menu ' .. c.name .. ' ==')
    print(core.menu_text(c.state))
end

for _, c in ipairs(sample.normalize or {}) do
    print('normalize ' .. tostring(c.input) .. ' -> ' .. core.normalize_id(c.input))
end
