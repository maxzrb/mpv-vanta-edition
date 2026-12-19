local module_path = arg[1]
    or 'tmp/vanta-av/app/portable_config/script-modules/audio-devices-core.lua'
local sample_path = arg[2]
    or 'tmp/av9/channel/fate/samples/channel-map.lua'

local core = dofile(module_path)
local sample = dofile(sample_path)

for _, id in ipairs(sample.profiles) do
    local profile = core.channel_map_profile(id)
    assert(profile, 'missing profile ' .. tostring(id))
    print(string.format('profile %s slots=%d named=%d padding=%d map=%s',
        profile.id, profile.slots, profile.named_slots, profile.padding_slots, profile.map))
end

for _, case in ipairs(sample.cases) do
    local info = core.inspect_channel_map(case.input)
    print(string.format('case %s valid=%s code=%s slots=%d named=%d padding=%d map=%s',
        case.name, tostring(info.valid), info.valid and '-' or info.code,
        info.slots, info.named_slots, info.padding_slots,
        info.valid and info.map or '-'))
    if info.valid then
        local preset = core.channel_map_profile_for(info.map)
        print('  profile_for=' .. (preset and preset.id or 'custom'))
        if not preset then
            local custom = core.custom_channel_map_profile(info.map)
            print(string.format('  custom label=%s hint=%s map=%s',
                custom.label, custom.hint, custom.map))
        end
    end
end
