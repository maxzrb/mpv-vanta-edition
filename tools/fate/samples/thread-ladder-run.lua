local sample_path = arg and arg[1] or 'tools/fate/samples/thread-ladder.lua'
local policy = dofile('portable_config/script-modules/decode-thread-policy.lua')
local sample = dofile(sample_path)

for _, case in ipairs(sample.plan) do
    local result = policy.plan(case.input, case.options)
    assert(result, case.name)
    print(string.format('plan name=%s initial=%d ceiling=%d boundary=%d ladder=%s',
        case.name, result.initial, result.ceiling, result.boundary,
        table.concat(result.ladder, '/')))
end

for _, case in ipairs(sample.frame_delay) do
    local delay = policy.frame_delay(case.input, case.options)
    print(string.format('frame-delay name=%s delay=%d', case.name, delay))
end

for _, case in ipairs(sample.dynamic) do
    local ladder = policy.new(case.options)
    local steps = {}
    for _, step in ipairs(case.steps) do
        ladder:step(step)
        steps[#steps + 1] = string.format('%.1f:%d:%s', step.now, ladder.threads, ladder.verdict)
    end
    print(string.format('dynamic name=%s steps=%s changes=%d final=%d %s',
        case.name, table.concat(steps, ','), ladder.changes, ladder.threads,
        ladder.verdict))
end
