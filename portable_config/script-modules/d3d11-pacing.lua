-- 复用播放诊断已采集的同卡 3D 区间，无轮询。仅管理本文件的提交间隔。
local function install(mp, msg)
    local key = 'd3d11-sync-interval'
    local option = 'file-local-options/' .. key
    local active, blocked, touched = false, false, false
    -- 仅放行已验证的普通窗口。没有确认适配器、色彩路线或直连硬解时沿用核心默认值。
    local required = {
        ['user-data/adaptive-quality/gpu'] = 'AMD Radeon RX 6600',
        ['user-data/color-target/mode'] = 'sdr-acm',
        ['user-data/color-target/signal'] = 'sdr',
        ['user-data/color-target/pipeline'] = 'hq',
        ['current-vo'] = 'gpu-next', ['current-gpu-context'] = 'd3d11',
        ['hwdec-current'] = 'd3d11va', ['video-sync'] = 'audio',
        ['d3d11-flip'] = true, ['swapchain-depth'] = 2, ['window-maximized'] = false,
        ['window-minimized'] = false, fullscreen = false,
        speed = 1, interpolation = false,
    }
    local counters = {'frame-drop-count', 'decoder-frame-drop-count', 'vo-delayed-frame-count'}
    local baseline = {}
    local read = mp.get_property_native

    local function eligible()
        -- 刷新率低于两倍帧率时相邻两帧可能争用同一刷新周期。
        -- 允许桌面取最新帧前，仍为合成保留至少四分之一的刷新余量。
        local fps, hz = read('container-fps'), read('display-fps')
        if not fps or not hz or fps < 100 or hz < 1.25 * fps or hz >= 2 * fps then return false end
        for name, expected in pairs(required) do
            if read(name) ~= expected then return false end
        end
        return not next(read('vf') or {}) and not next(read('glsl-shaders') or {})
            and not read('user-data/sync-health/unstable')
    end

    local function write(value)
        local ok, err = mp.set_property_native(option, value)
        if ok and read(key) == value then return true end
        msg.warn('切换 D3D11 提交间隔失败：' .. tostring(err or '回读不符'))
        return false
    end

    local changed
    local function release(reason)
        if not active then return end
        active = false
        mp.unobserve_property(changed)
        -- 用户接管后不写回；新增掉帧也不在同一文件内来回切换。
        if read(key) ~= 0 or not write(1) then blocked = true end
        msg.verbose('退出 D3D11 窗口调度：' .. reason)
    end

    changed = function(name, value)
        if not active then return end
        if name == key then
            if value ~= 0 then release('外部指定间隔') end
        elseif baseline[name] then
            if value and value > baseline[name] then
                blocked = true
                release('新增丢帧或迟帧')
            elseif value then
                baseline[name] = value
            end
        elseif required[name] ~= nil then
            if value ~= required[name] then release(name) end
        elseif name == 'vf' or name == 'glsl-shaders' then
            if next(value or {}) then release(name) end
        elseif name == 'user-data/sync-health/unstable' then
            if value then release('同步异常') end
        elseif not eligible() then
            release('刷新率或片源变化')
        end
    end

    local function sample(_, load)
        -- 整卡接近饱和且其他进程至少占一半，才将排队交给桌面合成器。
        -- 焦点交接时切换提交方式会让旧帧统计重新参与追赶。等待新的同焦点区间，
        -- 短暂切走又切回时，不来回改写交换链间隔。
        if not read('focused') or not load or not load.total or not load.process or load.total < 95
            or load.process <= 0 or load.process * 2 > load.total then
            release('竞争消退或采样失效')
            return
        end
        if blocked or active or not eligible() or read(key) ~= 1
            or read('option-info/' .. key .. '/set-from-commandline')
            or (not touched and read('option-info/' .. key .. '/set-locally')) then return end
        if not write(0) then blocked = true; return end
        active, touched = true, true
        for _, name in ipairs(counters) do
            baseline[name] = read(name) or 0
            mp.observe_property(name, 'number', changed)
        end
        for name in pairs(required) do mp.observe_property(name, 'native', changed) end
        for _, name in ipairs({key, 'display-fps', 'container-fps', 'vf', 'glsl-shaders',
            'user-data/sync-health/unstable'}) do
            mp.observe_property(name, 'native', changed)
        end
        msg.verbose('启用 D3D11 窗口调度，保持翻转模型和音频时钟')
    end

    mp.observe_property('user-data/render-load', 'native', sample)
    mp.register_event('end-file', function()
        release('文件结束')
        blocked, touched = false, false
    end)
    mp.register_event('shutdown', function() release('关闭') end)
end

return install
