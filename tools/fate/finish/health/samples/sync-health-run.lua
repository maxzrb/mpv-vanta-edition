local module_path = arg[1]
local sample_path = arg[2]
local Core = dofile(module_path)
local scenarios = dofile(sample_path)

local function value(text)
    if text == nil or text == '' then return '-' end
    return tostring(text)
end

local function print_state(label, state)
    print(string.format(
        '%s status=%s severity=%s reason=%s drops30=%d drops10=%d timing=%d maxav=%.3f played=%d grace=%d reset=%s',
        label,
        value(state.status),
        value(state.severity),
        value(state.reason),
        state.drops_30s,
        state.drops_10s,
        state.timing_faults_30s,
        state.max_avsync,
        state.played,
        state.grace,
        value(state.reset_reason)
    ))
end

for _, scenario in ipairs(scenarios) do
    print('case=' .. scenario.name)
    local health = Core.new(scenario.options)
    local tick = 0
    for _, step in ipairs(scenario.steps) do
        if step.action == 'sample' then
            tick = tick + 1
            local state, events = health:sample(step.snapshot)
            local event_names = {}
            for _, event in ipairs(events) do
                event_names[#event_names + 1] = event.type
            end
            print_state('tick=' .. tick .. ':' .. table.concat(event_names, ','), state)
        elseif step.action == 'reset_window' then
            local state = health:reset_window(
                step.reason,
                step.set_grace == true,
                step.clear_reported == true
            )
            print_state('reset-window', state)
        elseif step.action == 'reset_playback' then
            local state = health:reset_playback(step.reason)
            print_state('reset-playback', state)
        end
    end
end
