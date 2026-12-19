-- 直接执行候选纯函数模块，输出规范化结果供 FATE 逐字比较。
local upmix = dofile(arg[1])
local chain = dofile(arg[2])
local controls = dofile(arg[3])
local sample = dofile(arg[4])

local names = upmix.layout_names(sample.layout_yaml)
print('layout=' .. table.concat(names, ','))
print('layout.default=' .. table.concat(upmix.layout_names('render:\n  osc: false\n'), ','))
print('channel_layout=' .. tostring(upmix.channel_layout(names)))
print('slot3=' .. upmix.slot_label(3, names))

for _, scheme in ipairs(upmix.ORDER) do
    local graph, layout, count = upmix.stereo_graph(scheme, names)
    print(string.format('upmix.%s=%s|%s|%s', scheme, tostring(graph), tostring(layout), tostring(count)))
end
print('upmix.51.tv=' .. tostring((upmix.stereo_graph('tv', sample.layout_51))))
print('tone.4.2=' .. tostring(upmix.tone_graph(4, 2, 1000)))
print('tone.invalid=' .. tostring(upmix.tone_graph(4, 5, 1000)))
print('kind.stereo=' .. tostring(upmix.kind({ ['demux-channel-count'] = 2 })))
print('kind.multi=' .. tostring(upmix.kind({ ['demux-channel-count'] = 6 })))
print('next.off=' .. upmix.next_scheme('off'))
print('next.music=' .. upmix.next_scheme('music'))

local function tags(list)
    local out = {}
    for _, filter in ipairs(list) do out[#out + 1] = filter.label end
    return table.concat(out, ',')
end
local u = { name = 'lavfi', label = 'audio-upmix', enabled = true, params = { graph = 'new-upmix' } }
local l = { name = 'lavfi', label = 'audio-loudness', enabled = true, params = { graph = 'new-loud' } }
local t = { name = 'lavfi', label = 'audio-speaker-test', enabled = true, params = { graph = 'new-test' } }
print('chain.with-upmix=' .. tags(chain.build(sample.chain, { upmix = { u }, loudness = l, test = t })))
print('chain.no-upmix=' .. tags(chain.build(sample.chain, { loudness = l, test = t })))
print('chain.upmix-loud=' .. tags(chain.build(sample.chain, { upmix = { u }, loudness = l })))

local bad = controls.normalize({ upmix = 'surround', loudness = 'max' })
print('controls.invalid=' .. bad.upmix .. ',' .. bad.loudness)
print('loud.dialogue=' .. tostring(controls.loudness_graph('dialogue')))
print('loud.r128=' .. tostring(controls.loudness_graph('r128')))
print('loud.next=' .. controls.next_loudness('dialogue') .. ',' .. controls.next_loudness('r128'))

local model = controls.menu({ upmix = 'film', loudness = 'r128' }, {
    script = 'audio_controls',
    track = 'pcm_s16le · 2 声道',
    mode_label = '音箱空间渲染',
    upmix_active = true,
    loudness_active = true,
    channel_count = 2,
    slot_labels = { '第 1 路 · FL', '第 2 路 · FR' },
    upmix_schemes = upmix.SCHEMES,
    guard_label = '等待播放',
})
print('menu.type=' .. model.type)
print('menu.upmix=' .. table.concat(model.items[2].items[3].value, ','))
print('menu.loudness=' .. table.concat(model.items[3].items[3].value, ','))
print('menu.test=' .. table.concat(model.items[4].items[2].value, ','))
