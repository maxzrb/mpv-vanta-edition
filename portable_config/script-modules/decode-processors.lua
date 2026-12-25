-- 读取当前进程能用的逻辑处理器。只做预算，不设置线程亲和性或处理器优先级。
local M = {}

-- 硬亲和性优先。进程默认 CPU 集是软限制，和硬掩码完全冲突时由硬掩码决定。
-- 同一逻辑处理器可能对应多个集合，跨组时必须把组号也计入标识。
function M.count(sets, allowed, defaults, fallback)
    local candidates, selected = {}, {}
    local count, preferred = 0, 0
    for _, cpu in ipairs(sets) do
        local group = allowed and allowed[cpu.group]
        if (not allowed or group == true or group and group[cpu.index])
            and (not cpu.allocated or cpu.owned) then
            local key = cpu.group * 64 + cpu.index
            if not candidates[key] then
                candidates[key], count = true, count + 1
            end
            if defaults and defaults[cpu.id] and not selected[key] then
                selected[key], preferred = true, preferred + 1
            end
        end
    end
    if preferred > 0 then return preferred, 'cpu-sets' end
    if count > 0 then return count, 'affinity' end
    return math.max(1, fallback), 'fallback'
end

local function windows_reader()
    local ffi = require 'ffi'
    local bit = require 'bit'
    if ffi.os ~= 'Windows' then return end
    ffi.cdef[[
        typedef struct {
            uint32_t size, type, id;
            uint16_t group;
            uint8_t index, core, cache, node, efficiency, flags;
        } VantaCpuSetHeader;
        void * __stdcall GetCurrentProcess(void);
        int __stdcall GetProcessAffinityMask(void *, uintptr_t *, uintptr_t *);
        uint16_t __stdcall GetActiveProcessorGroupCount(void);
        uint32_t __stdcall GetActiveProcessorCount(uint16_t);
        int __stdcall GetProcessGroupAffinity(void *, uint16_t *, uint16_t *);
        int __stdcall GetProcessDefaultCpuSets(void *, uint32_t *, uint32_t, uint32_t *);
        int __stdcall GetSystemCpuSetInformation(void *, uint32_t, uint32_t *, void *, uint32_t);
    ]]
    local kernel = ffi.load('kernel32')
    local process = kernel.GetCurrentProcess()
    local function affinity()
        local n = tonumber(kernel.GetActiveProcessorGroupCount())
        local ids, size = ffi.new('uint16_t[?]', n), ffi.new('uint16_t[1]', n)
        if kernel.GetProcessGroupAffinity(process, size, ids) == 0 or size[0] == 0 then
            if n > 1 then return nil, tonumber(kernel.GetActiveProcessorCount(0xffff)) end
            size[0], ids[0] = 1, 0
        end
        local allowed, total = {}, 0
        for i = 0, size[0] - 1 do
            local group = tonumber(ids[i])
            allowed[group] = true
            total = total + tonumber(kernel.GetActiveProcessorCount(group))
        end
        -- 跨组进程的单个掩码不能代表全部组。单组按字节读取，避免 double 丢失高位。
        if size[0] == 1 then
            local mask, active = ffi.new('uintptr_t[1]'), ffi.new('uintptr_t[1]')
            if kernel.GetProcessAffinityMask(process, mask, active) ~= 0 and mask[0] ~= 0 then
                local bytes, indices = ffi.cast('const uint8_t *', mask), {}
                total = 0
                for i = 0, ffi.sizeof(mask) * 8 - 1 do
                    if bit.band(bytes[math.floor(i / 8)], bit.lshift(1, i % 8)) ~= 0 then
                        indices[i], total = true, total + 1
                    end
                end
                allowed[tonumber(ids[0])] = indices
            end
        end
        return allowed, total
    end
    local function defaults()
        local length = ffi.new('uint32_t[1]')
        kernel.GetProcessDefaultCpuSets(process, nil, 0, length)
        local capacity = tonumber(length[0])
        if capacity == 0 then return end
        local ids = ffi.new('uint32_t[?]', capacity)
        if kernel.GetProcessDefaultCpuSets(process, ids, capacity, length) == 0 then return end
        local selected = {}
        for i = 0, length[0] - 1 do selected[tonumber(ids[i])] = true end
        return selected
    end
    local function read_sets()
        local length = ffi.new('uint32_t[1]')
        kernel.GetSystemCpuSetInformation(nil, 0, length, process, 0)
        local capacity = tonumber(length[0])
        if capacity == 0 then return end
        local data = ffi.new('uint8_t[?]', capacity)
        if kernel.GetSystemCpuSetInformation(data, capacity, length, process, 0) == 0 then return end
        local rows, pos = {}, 0
        -- 记录长度由系统提供，不假设系统只返回一种结构，也不把临时停放的核永久剔除。
        while pos + 8 <= length[0] do
            local row = ffi.cast('const VantaCpuSetHeader *', data + pos)
            local size = tonumber(row.size)
            if size < 8 or pos + size > length[0] then return end
            if row.type == 0 and size >= ffi.sizeof('VantaCpuSetHeader') then
                rows[#rows + 1] = {id = tonumber(row.id), group = tonumber(row.group),
                    index = tonumber(row.index), allocated = bit.band(row.flags, 2) ~= 0,
                    owned = bit.band(row.flags, 4) ~= 0}
            end
            pos = pos + size
        end
        return rows, defaults()
    end
    return function()
        local allowed, total = affinity()
        local ok, sets, selected = pcall(read_sets)
        if ok and sets then return M.count(sets, allowed, selected, total) end
        -- 旧 Windows 没有 CPU 集接口，仍按进程亲和性计算。
        if total > 0 then return total, 'affinity' end
    end
end

local supported, reader = pcall(windows_reader)
function M.available()
    if supported and reader then
        local ok, count, source = pcall(reader)
        if ok and count and count > 0 then return count, source end
    end
    return math.max(1, math.floor(tonumber(os.getenv('NUMBER_OF_PROCESSORS')) or 8)), 'environment'
end
return M
