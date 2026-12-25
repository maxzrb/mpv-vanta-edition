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

local cpu = dofile('portable_config/script-modules/decode-processors.lua')
local pool = dofile('portable_config/script-modules/decode-pool-policy.lua')
for _, case in ipairs(sample.processors) do
    local sets = {}
    for i = 0, case.count - 1 do
        sets[#sets + 1] = {id = i, group = math.floor(i / 64), index = i % 64,
            allocated = case.allocated and case.allocated[i], owned = case.owned and case.owned[i]}
    end
    if case.duplicate then sets[#sets + 1] = sets[1] end
    local count, source = cpu.count(sets, case.mask, case.defaults, case.fallback or case.count)
    print(string.format('processors name=%s count=%d source=%s', case[1], count, source))
end

for _, case in ipairs(sample.startup) do
    local result = policy.startup({
        codec = case[2], frame_bytes = pool.frame_bytes(case[4], case[5], case[3]),
        width = case[4], height = case[5], fps = case[6], speed = case.speed,
        cores = case.cores or 16, budget = (case.mib or 8192) * 1024 * 1024,
        custom_delay = case.custom_delay,
    }, {
        reserve = case.reserve or -1, max_threads = case.cap or 32, boundary = case.boundary,
        ladder = not case.disabled,
    })
    print(string.format('startup name=%s initial=%d ceiling=%d delay=%d',
        case[1], result.initial, result.ceiling, result.delay))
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
