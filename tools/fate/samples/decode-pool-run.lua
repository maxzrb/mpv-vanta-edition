local sample_path = arg and arg[1] or 'tools/fate/samples/decode-pool.lua'
local policy = dofile('portable_config/script-modules/decode-pool-policy.lua')
local sample = dofile(sample_path)

for _, case in ipairs(sample.sizes) do
    local size = policy.frame_bytes(case.w, case.h, case.format, case.bpp)
    print(string.format('size %s %s', case.name, tostring(size or 'unknown')))
end

for _, case in ipairs(sample.plan) do
    local result = policy.plan(case.input, case.options)
    assert(result, case.name)
    local pool = policy.new_pool({
        bytes = result.frame_bytes, frame_cap = result.frame_cap,
        opening_rung = result.opening_rung, budget_limit = case.options and case.options.budget_limit,
    })
    local reference = pool:limit(result.lookahead_frames)
    assert(pool:budget() == result.budget_bytes and pool:limit() == result.queue_max, case.name)
    print(string.format(
        'plan name=%s bytes=%d mib=%.3f lookahead=%d rung=%d budget=%.1f cap=%d queue=%d initial=%d reference=%d',
        case.name, result.frame_bytes, result.frame_mib, result.lookahead_frames,
        result.opening_rung, result.budget_mib, result.frame_cap, result.queue_max,
        result.pool_initial, reference))
end

for _, case in ipairs(sample.dynamic) do
    local pool = policy.new_pool(case.options)
    local steps = {}
    for _, step in ipairs(case.steps) do
        pool:step(step)
        steps[#steps + 1] = string.format('%.1f:%d:%d:%.1f:%s', step.now, pool.rung,
            pool:limit(), pool:budget() / (1024 * 1024), pool.verdict)
    end
    print(string.format('dynamic name=%s steps=%s changes=%d final=%d %s',
        case.name, table.concat(steps, ','), pool.changes, pool.rung, pool.verdict))
end
