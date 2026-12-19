-- 空间音频纯函数回归的固定输入。
-- base 使用随包的最小 speakers/binaural 配置，派生结果应能直接交给 orender。
local S = 'render:\n  osc: false\n  binaural:\n    output_mode: speakers\n'
local B = 'render:\n  osc: false\n  binaural:\n    output_mode: binaural\n'

return {
    derive = {
        { name = 'pad-default', generator = 'pad', base = S },
        { name = 'pad-custom', generator = 'pad', base = S, params = { pad = { strength = 0.75, gain_db = -6 } } },
        { name = 'dirac-default', generator = 'dirac', base = S },
        { name = 'off', generator = 'off', base = S },
        {
            name = 'replace-existing', generator = 'pad',
            base = 'render:\n  osc: false\n  binaural:\n    output_mode: speakers\n' ..
                '  synthetic_objects_enabled: true\n  object_generator_id: dirac\n' ..
                '  generator_params:\n    dirac:\n      amount: 0.9\n  master_gain: -3.0\n',
        },
        { name = 'missing-render', generator = 'dirac', base = 'foo: 1\n' },
        { name = 'binaural-base', generator = 'pad', base = B },
    },
    cycle = {
        { start = 'off', n = 4 },
    },
    step = {
        { gen = 'pad',   key = 'strength',      delta = '+', cur = 0.99 },
        { gen = 'pad',   key = 'gain_db',       delta = '-', cur = -23.5 },
        { gen = 'dirac', key = 'hpf_hz',        delta = '+', cur = 7950 },
        { gen = 'pad',   key = 'center_amount', delta = '=', cur = 0.9 },
        { gen = 'dirac', key = 'amount',        delta = '-', cur = 0 },
    },
    menu = {
        { name = 'off', state = { generator = 'off' } },
        { name = 'pad-on', state = { generator = 'pad', overlay = true, heatmap = true } },
    },
    normalize = {
        { input = 'PAD' }, { input = 'Dirac' }, { input = 'none' }, { input = '' }, { input = 'bogus' },
    },
}
