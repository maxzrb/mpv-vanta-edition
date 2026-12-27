-- 在原有 uosc 实例中重放属性通知，直接读胶囊绘出的 ASS 文本。
mp.register_script_message('test-media-rates', function()
    local m, bar = Elements.media_info, Elements.timeline
    local visibility, center, ax, bx = m.get_visibility, m.get_center_y, bar.ax, bar.bx
    local smoothing, mode = options.media_info_bitrate_smoothing, m.bitrate_mode
    local number, native, count = mp.get_property_number, mp.get_property_native, 0
    local props = {['video-bitrate']=5800000, ['audio-bitrate']=200000,
        ['file-size']=12500000, duration=20, ['cache-speed']=2097152, ['demuxer-via-network']=true}
    local function read(fn, name, ...)
        if props[name] == nil then return fn(name, ...) end
        count = count + 1
        return props[name]
    end
    mp.get_property_number = function(...) return read(number, ...) end
    mp.get_property_native = function(...) return read(native, ...) end
    local function change(name, value)
        props[name] = value
        if m.test_observers[name] then m.test_observers[name](name, value) end
    end
    m.get_visibility = function() return 1 end
    m.get_center_y = function() return 100 end
    bar.ax, bar.bx = 0, 2400
    options.media_info_bitrate_smoothing = 0
    m.bitrate_mode = 'live'
    for name, value in pairs(props) do change(name, value) end
    local function labels()
        local ass = m:render().text:gsub('{[^}]*}', '')
        return (ass:match('[%d.]+ Mbps') or '-') .. ' ' .. (ass:match('[%d.]+ MB/s') or '-')
    end
    local original_width, original_zone = text_width, cursor.zone
    local measures, hits, hit, click = 0, 0
    text_width = function(...)
        measures = measures + 1
        return original_width(...)
    end
    cursor.zone = function(_, event, box, callback)
        assert(event == 'primary_click' and box.bx > box.ax and box.by > box.ay)
        hits, hit, click = hits + 1, box, callback
    end
    local rows = {labels()}
    local first, width = m:render().text, m.layout_width
    count, measures, hits = 0, 0, 0
    for _ = 1, 100 do assert(m:render().text == first and m.layout_width == width) end
    rows[#rows+1] = ('redraws=100 reads=%d measures=%d hits=%d'):format(count, measures, hits)
    local left = hit.ax
    -- 逐帧检查透明度标签，除透明度以外的几何、样式、文字和点击区都应不变。
    local function strip_alpha(s)
        return (s:gsub('\\alpha&H%x+&', ''):gsub('\\[134]a&H%x+&', ''))
    end
    local fixed, level = strip_alpha(first), 1
    m.get_visibility = function() return level end
    measures, hits = 0, 0
    for frame = 1, 32 do
        level = frame / 32
        local faded = m:render().text
        local alpha = ('\\alpha&H%X&'):format(255 - math.ceil(255 * level))
        assert(faded:find(alpha, 1, true) and strip_alpha(faded) == fixed)
        assert(hit.ax == left and m.layout_width == width)
    end
    rows[#rows+1] = ('fade=32 measures=%d hits=%d'):format(measures, hits)
    assert(m:render().text == first)
    bar.ax, bar.bx = 17, 2417
    assert(m:render().text ~= first and hit.ax == left + 17)
    bar.ax, bar.bx = 0, 1
    local previous = hits
    assert(m:render().text == '' and m.layout_width == 0 and hits == previous)
    bar.bx = 2400
    m.get_visibility = function() return .5 end
    assert(m:render().text ~= first)
    m.get_visibility = function() return 1 end
    assert(m:render().text == first and hit.ax == left)
    local border = options.text_border
    options.text_border = border + 3
    m:on_options()
    assert(m:render().text ~= first)
    options.text_border = border
    m:on_options()
    assert(m:render().text == first)
    click()
    assert(m.bitrate_mode == 'avg' and labels() == '5.0 Mbps 2.0 MB/s')
    click()
    assert(m.bitrate_mode == 'live' and m:render().text == first)
    rows[#rows+1] = 'resize fade options click restored'
    -- 仍接收隐藏的数据源，切换时必须立即显示最近一次通知的数值。
    local saved_render, requests = request_render, 0
    request_render = function() requests = requests + 1 end
    change('demuxer-via-network', false)
    assert(labels() == '6.0 Mbps -')
    requests = 0
    for i = 1, 120 do change('cache-speed', (i + 2) * 1048576) end
    local offline = requests
    requests = 0
    change('demuxer-via-network', true)
    assert(requests == 1 and labels() == '6.0 Mbps 122.0 MB/s')
    requests = 0
    for i = 1, 120 do change('cache-speed', 122 * 1048576 + i) end
    local unchanged = requests
    change('cache-speed', 2097152)
    assert(labels() == '6.0 Mbps 2.0 MB/s')
    requests = 0
    for i = 1, 120 do
        change('file-size', 12500000 + i * 100000)
        change('duration', 20 + i / 12)
    end
    local live_only = requests
    click()
    assert(labels() == '6.5 Mbps 2.0 MB/s')
    requests = 0
    for i = 1, 120 do
        change('video-bitrate', 5800000 + i * 50000)
        change('audio-bitrate', 200000 + i * 5000)
    end
    local average_only = requests
    requests = 0
    change('duration', 0)
    assert(requests == 1 and labels() == '12.6 Mbps 2.0 MB/s')
    change('video-bitrate', 8800000)
    assert(requests == 2 and labels() == '9.6 Mbps 2.0 MB/s')
    change('file-size', 12500000)
    change('duration', 20)
    assert(labels() == '5.0 Mbps 2.0 MB/s')
    click()
    assert(labels() == '9.6 Mbps 2.0 MB/s')
    change('video-bitrate', 5800000)
    change('audio-bitrate', 200000)
    assert(m:render().text == first)
    request_render = saved_render
    rows[#rows+1] = ('redraws offline=%d unchanged=%d live-only=%d average-only=%d fallback=ok')
        :format(offline, unchanged, live_only, average_only)
    -- 连续改变码率和网络速率。每次热绘与同参数强制重排的完整 ASS、宽度和命中区逐项核对。
    local mt = getmetatable(assdraw.ass_new())
    local draw_text, draws, warm, widths, zones = mt.txt, 0, 0, 0, 0
    mt.txt = function(ass, x, y, align, ...)
        -- 只统计左侧居中对齐的胶囊文字。测宽时单独绘制的边界样本不在画面上。
        if align == 4 then draws = draws + 1 end
        return draw_text(ass, x, y, align, ...)
    end
    for frame = 1, 32 do
        change('video-bitrate', 5800000 + frame * 500000)
        change('cache-speed', (frame + 2) * 1048576)
        measures, hits, draws = 0, 0, 0
        local text = m:render().text
        local box, total = hit, m.layout_width
        warm, widths, zones = warm + draws, widths + measures, zones + hits
        assert(text:find(('%.1f Mbps'):format(6 + frame / 2), 1, true))
        assert(text:find(('%.1f MB/s'):format(frame + 2), 1, true))
        assert(box.ax == left and hits == 1)
        m:on_options()
        assert(m:render().text == text and m.layout_width == total)
        assert(box.ax == hit.ax and box.bx == hit.bx and box.ay == hit.ay and box.by == hit.by)
    end
    mt.txt = draw_text
    rows[#rows+1] = ('updates=32 texts=%d measures=%d hits=%d same=32'):format(warm, widths, zones)
    -- 每次只变一个数字。数字跨单位及变宽后也要和完整重绘一致。
    local singles = 0
    for i = 1, 16 do
        change('video-bitrate', i % 2 == 1 and 480000 or 128000000)
        measures = 0
        local current, total = m:render().text, m.layout_width
        singles = singles + measures
        m:on_options()
        assert(current == m:render().text and m.layout_width == total)
        change('cache-speed', i % 2 == 1 and 512000 or 8 * 1048576)
        measures = 0
        current, total = m:render().text, m.layout_width
        singles = singles + measures
        m:on_options()
        assert(current == m:render().text and m.layout_width == total)
    end
    rows[#rows+1] = ('single-updates=32 measures=%d same=32'):format(singles)
    change('video-bitrate', 21800000)
    change('cache-speed', 34 * 1048576)
    m:render()
    -- 固定部分能放下时，尾部数字变窄应重新出现，变宽时不留旧的点击区。
    local wide = m.layout_width
    change('video-bitrate', 5800000)
    change('cache-speed', 2097152)
    assert(m:render().text == first and width < wide)
    bar.bx = math.ceil(width)
    hits = 0
    assert(m:render().text == first and hits == 1)
    change('video-bitrate', 21800000)
    change('cache-speed', 34 * 1048576)
    local narrow = m:render().text
    assert(not narrow:find('Mbps', 1, true) and m.layout_width < width and hits == 1)
    change('video-bitrate', 5800000)
    change('cache-speed', 2097152)
    assert(m:render().text == first and hits == 2 and hit.ax == left)
    bar.bx = 2400
    text_width, cursor.zone = original_width, original_zone
    change('video-bitrate', 8300000)
    change('cache-speed', 3145728)
    rows[#rows+1] = labels()
    m.bitrate_mode = 'avg'
    rows[#rows+1] = labels()
    change('duration', 10)
    change('demuxer-via-network', false)
    rows[#rows+1] = labels()
    change('file-size', 0)
    rows[#rows+1] = labels()
    change('video-bitrate', 0)
    change('audio-bitrate', 0)
    change('current-tracks/video', {['demux-bitrate']=3900000})
    change('current-tracks/audio', {['demux-bitrate']=100000})
    rows[#rows+1] = labels()
    change('current-tracks/audio', nil)
    rows[#rows+1] = labels()
    change('audio-out-params/format', 'spdif-truehd')
    rows[#rows+1] = 'spdif=' .. tostring(m:render().text:find('源码直通', 1, true) ~= nil)
    change('audio-out-params/format', 'floatp')
    rows[#rows+1] = 'pcm=' .. tostring(m:render().text:find('源码直通', 1, true) ~= nil)
    -- 帧率估计抖动不改变编码与音轨。标签未变时，还应复用排版并避免请求重绘。
    local render, requests = request_render, 0
    request_render = function() requests = requests + 1 end
    local function fps()
        return m:render().text:match('[%d.]+FPS') or '-'
    end
    change('container-fps', 24)
    change('estimated-vf-fps', 24)
    assert(fps() == '24FPS')
    local collects = 0
    local function observe(value)
        local info = m.media_info
        change('estimated-vf-fps', value)
        local label = fps()
        if info ~= m.media_info then collects = collects + 1 end
        return label
    end
    requests = 0
    for i = 1, 240 do assert(observe(24 + i / 100000) == '24FPS') end
    local unchanged = requests
    local labels_fps = {observe(24000 / 1001), observe(50), observe(0)}
    change('container-fps', 60000 / 1001)
    labels_fps[#labels_fps+1] = fps()
    rows[#rows+1] = ('fps stable=240 redraws=%d collects=%d labels=%s'):format(
        unchanged, collects, table.concat(labels_fps, ','))
    request_render = render
    mp.get_property_number, mp.get_property_native = number, native
    for _,name in ipairs({'estimated-vf-fps','container-fps','video-bitrate','audio-bitrate','file-size','duration','cache-speed',
        'demuxer-via-network','current-tracks/video','current-tracks/audio','audio-out-params/format'}) do
        change(name, native(name))
    end
    m.get_visibility, m.get_center_y, bar.ax, bar.bx = visibility, center, ax, bx
    options.media_info_bitrate_smoothing, m.bitrate_mode = smoothing, mode
    mp.set_property_native('user-data/uosc-rates-test', rows)
end)
