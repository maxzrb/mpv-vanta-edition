local module_path = arg[1]
local sample_path = arg[2]
local Core = dofile(module_path)
local sample = dofile(sample_path)

for _, case in ipairs(sample.audio_cases) do
    print(string.format('audio.%s=%s', case.name, tostring(Core.is_audio_only(case.snapshot))))
end

for index, case in ipairs(sample.mode_cases) do
    print(string.format(
        'mode.%d=%s',
        index,
        Core.normalize_mode(case.value, case.fallback)
    ))
end

local entries = Core.audio_entries(sample.playlist)
local positions = {}
for _, entry in ipairs(entries) do positions[#positions + 1] = tostring(entry.pos) end
print('audio_entries=' .. table.concat(positions, ','))

local shuffle_values = {}
for _, value in ipairs(sample.shuffle_input) do shuffle_values[#shuffle_values + 1] = value end
local shuffle_index = 0
Core.shuffle(shuffle_values, function(index)
    shuffle_index = shuffle_index + 1
    return sample.shuffle_rng[shuffle_index] or index
end)
print('shuffle=' .. table.concat(shuffle_values, ','))

local queue_index = 0
local queue = Core.new_random_queue(function(index)
    queue_index = queue_index + 1
    return sample.queue_rng[queue_index] or index
end)
local current = 0
local sequence = {}
for _ = 1, 5 do
    local selected = queue:next(sample.playlist, current)
    sequence[#sequence + 1] = selected and tostring(selected.pos) or '-'
    if selected then current = selected.pos end
end
print('random_sequence=' .. table.concat(sequence, ','))
