-- 输入是一张显卡、两个进程和两个引擎。两次区间采样各需一对计数器。
local ffi = require 'ffi'
local load_dll = ffi.load
local collected, formatted, closed = 0, 0, 0
local input = {
    {'pid_41_luid_A_phys_0_eng_0_engtype_3D', 17},
    {'pid_85_luid_A_phys_0_eng_0_engtype_3D', 6},
    {'pid_41_luid_A_phys_0_eng_1_engtype_VideoDecode', 31},
}
local pdh = {}
function pdh.PdhOpenQueryA(_, _, out) out[0] = ffi.cast('void *', 1); return 0 end
function pdh.PdhAddEnglishCounterA(_, _, _, out) out[0] = ffi.cast('void *', 2); return 0 end
function pdh.PdhCollectQueryData() collected = collected + 1; return 0 end
function pdh.PdhCloseQuery() closed = closed + 1; return 0 end
function pdh.PdhGetFormattedCounterArrayA(_, _, size, count, rows)
    size[0], count[0] = #input * ffi.sizeof('vanta_pdh_item'), #input
    if rows == nil then return -2147481646 end
    formatted = formatted + 1
    for i, sample in ipairs(input) do
        local item = rows[i - 1]
        item.name, item.value.status, item.value.number = sample[1], 0, sample[2]
    end
    return 0
end
ffi.load = function(name)
    if name == 'pdh' then return pdh end
    return load_dll(name)
end
local metrics = dofile(arg[1])
ffi.load = load_dll
function metrics.adapters() return {a={name='GPU', order=1}} end
for i = 1, 2 do
    local first = metrics.gpu(41, '3D', true)
    local row = metrics.gpu(41, '3D')['a/0']
    io.write(('interval=%d prime=%s process=%d total=%d\n'):format(i, tostring(first == nil), row.process, row.total))
end
local all = metrics.gpu(41)['a/0']
metrics.close()
io.write(('all process=%d total=%d collected=%d formatted=%d closed=%d\n'):format(
    all.process, all.total, collected, formatted, closed))
