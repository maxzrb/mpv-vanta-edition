--[[
  * beq-panel.lua - BEQ 曲线面板（ASS 叠加层）
  *
  * 只负责把一份视图数据画成曲线图、滤镜表和作者列表；不绑定任何按键，
  * 打开/关闭由 beq.lua 通过脚本消息或 uosc 菜单控制，避免抢占播放器快捷键。
]]

local mp = require 'mp'

local M = {}

local overlay = mp.create_osd_overlay('ass-events')
local is_open = false
local current_view = nil

local W, H = 1500, 1000
local GREEN, AMBER, RED, GREY, WHITE = '84DC3D', '20B0FF', '6060FF', 'B4B4B4', 'FFFFFF'
local PALETTE = { 'F7C34F', 'C868BA', '4FD5FF', '9262F0', 'F6B564', 'AEA490', '7373E5', 'C0E07A', 'D0D0D0' }
local TYPES = { LowShelf = 'LS', HighShelf = 'HS', PeakingEQ = 'PEQ' }

local function esc(s)
    return (tostring(s or ''):gsub('\\', '\\\226\129\160'):gsub('{', '\\{'):gsub('}', '\\}'))
end

-- 文字宽度（以字号为单位）：中文约 1，其他约 0.55
local function em(s)
    local n = 0
    for ch in tostring(s):gmatch('[%z\1-\127\194-\244][\128-\191]*') do
        n = n + (ch:byte() >= 0xE2 and 1 or 0.55)
    end
    return n
end

local function cut(s, width)
    s = tostring(s or '')
    if em(s) <= width then return s end
    local out, n = {}, 0
    for ch in s:gmatch('[%z\1-\127\194-\244][\128-\191]*') do
        n = n + (ch:byte() >= 0xE2 and 1 or 0.55)
        if n > width - 1 then break end
        out[#out + 1] = ch
    end
    return table.concat(out) .. '…'
end

local function screen_metrics()
    local osd = mp.get_property_native('osd-dimensions') or {}
    local w, h = osd.w or 0, osd.h or 0
    if w <= 0 or h <= 0 then return 1920, 1080, 1.0 end
    return w, h, h / 1080
end

-- 主绘制
local function draw(view)
    if not is_open then return end
    local ow, oh, s = screen_metrics()
    local k = math.min((ow / s - 40) / W, (oh / s - 40) / H, 1.1)
    if k <= 0 then k = 1 end
    local ox = (ow / s - W * k) / 2
    local oy = (oh / s - H * k) / 2
    local out = {}
    local function P(x, y) return string.format('%.1f %.1f', ox + x * k, oy + y * k) end
    local function shape(path, fill, falpha, bord, bcolor, balpha)
        out[#out + 1] = string.format('{\\an7\\pos(0,0)\\p1\\bord%.2f\\shad0\\1c&H%s&\\1a&H%s&\\3c&H%s&\\3a&H%s&}%s{\\p0}',
            bord or 0, fill, falpha or '00', bcolor or fill, balpha or 'FF', path)
    end
    local function rect(x, y, w, h, color, alpha)
        shape('m ' .. P(x, y) .. ' l ' .. P(x + w, y) .. ' ' .. P(x + w, y + h) .. ' ' .. P(x, y + h),
            color, alpha or '00')
    end
    local function line(pts, color, alpha, width)
        if #pts < 2 then return end
        local seg = {}
        for i = 1, #pts do seg[#seg + 1] = P(pts[i][1], pts[i][2]) end
        for i = #pts - 1, 2, -1 do seg[#seg + 1] = P(pts[i][1], pts[i][2]) end
        shape('m ' .. seg[1] .. ' l ' .. table.concat(seg, ' ', 2), '000000', 'FF', width * k / 2, color, alpha or '00')
    end
    local function dashed(pts, color, alpha, width)
        for i = 1, #pts - 1, 3 do
            line({ pts[i], pts[i + 1], pts[math.min(i + 2, #pts)] }, color, alpha, width)
        end
    end
    local function text(x, y, str, fs, color, an)
        out[#out + 1] = string.format('{\\an%d\\pos(%.1f,%.1f)\\fs%.1f\\bord0\\shad0\\1c&H%s&\\q2}%s',
            an or 7, ox + x * k, oy + y * k, fs * k, color or WHITE, esc(str))
    end

    rect(0, 0, W, H, '0D0B0A', '18')
    -- 标题与状态
    text(40, 28, 'BEQ 低频均衡', 42, WHITE)
    local sc = view.status_color or GREY
    local st = view.status_text or '未启用'
    rect(40 + em('BEQ 低频均衡') * 42 + 26, 34, em(st) * 22 + 30, 40, sc, 'B0')
    text(40 + em('BEQ 低频均衡') * 42 + 41, 42, st, 22, WHITE)
    if view.count_text then text(W - 40, 34, view.count_text, 20, GREY, 9) end

    -- 播放信息 / 条目信息
    local p = view.playing or {}
    local e = view.entry or {}
    local x0, lw = 40, 130
    text(x0, 96, '正在播放', 20, GREY)
    text(x0 + lw, 92, cut(string.format('%s%s', p.title or '', (p.year and p.year ~= '') and (' (' .. p.year .. ')') or ''), 44), 26, WHITE)
    local facts = {}
    if p.tmdb and p.tmdb ~= '' then facts[#facts + 1] = 'TMDB ' .. p.tmdb else facts[#facts + 1] = '无 TMDB 编号' end
    if p.audio and p.audio ~= '' then facts[#facts + 1] = '音轨 ' .. p.audio end
    if p.edition and p.edition ~= '' then facts[#facts + 1] = '版本 ' .. p.edition end
    text(x0 + lw, 128, cut(table.concat(facts, ' · '), 70), 20, GREY)
    if e.title and e.title ~= '' then
        text(x0, 168, 'BEQ 条目', 20, GREY)
        local lbl = string.format('%s%s · %s · %s', e.title, (e.year and e.year ~= '') and (' (' .. e.year .. ')') or '',
            e.author or '', e.audio or '')
        if e.edition and e.edition ~= '' then lbl = lbl .. ' · ' .. e.edition end
        text(x0 + lw, 164, cut(lbl, 52), 24, WHITE)
        if e.how and e.how ~= '' then
            local vc = (e.match == 'exact' and not (#(e.differs or {}) > 0)) and GREEN or AMBER
            text(x0 + lw, 200, cut(e.how, 64), 20, vc)
        end
    else
        text(x0, 168, view.message or '没有可显示的 BEQ 曲线。', 24, WHITE)
    end

    local opts = view.options or {}
    if #opts == 0 or not view.freqs then
        text(40, 300, view.message or '没有可显示的曲线。', 26, WHITE)
        if view.hint then text(40, 348, view.hint, 20, GREY) end
        overlay.data = table.concat(out, '\n')
        overlay:update()
        return
    end

    -- 曲线图：横轴 2～200Hz 对数，纵轴 dB
    local px, py, pw, ph = 90, 250, 900, 330
    local freqs = view.freqs
    local lo, hi = -5, 5
    local function span(list) for _, v in ipairs(list or {}) do lo = math.min(lo, v); hi = math.max(hi, v) end end
    for _, o in ipairs(opts) do span(o.curve) end
    span(view.applied_curve)
    if (view.limit or 0) > 0 then hi = math.max(hi, view.limit) end
    hi = math.ceil((hi + 1) / 5) * 5
    lo = math.max(math.floor(lo / 5) * 5, -24)
    if hi <= lo then hi = lo + 5 end
    local lf0, lf1 = math.log(freqs[1]), math.log(freqs[#freqs])
    local function fx(f) return px + (math.log(f) - lf0) / (lf1 - lf0) * pw end
    local function dy(v) return py + (hi - math.max(lo, math.min(hi, v))) / (hi - lo) * ph end
    local function pts(list) local t = {} for i = 1, #list do t[i] = { fx(freqs[i]), dy(list[i]) } end return t end

    rect(px, py, pw, ph, '000000', '40')
    for f = 3, 200 do
        local major = (f == 5 or f == 10 or f == 20 or f == 30 or f == 50 or f == 100 or f == 200)
        if major or f < 10 or (f < 100 and f % 10 == 0) or f == 150 then
            line({ { fx(f), py }, { fx(f), py + ph } }, WHITE, major and 'B8' or 'E0', 1)
            if major then text(fx(f), py + ph + 8, tostring(f), 20, GREY, 8) end
        end
    end
    text(px + pw, py + ph + 32, 'Hz', 18, GREY, 9)
    for v = lo, hi, 5 do
        line({ { px, dy(v) }, { px + pw, dy(v) } }, WHITE, v == 0 and '70' or 'C8', v == 0 and 1.5 or 1)
        text(px - 12, dy(v), string.format('%+d', v), 20, GREY, 6)
    end
    text(px - 12, py - 22, 'dB', 18, GREY, 6)
    if (view.limit or 0) > 0 then
        dashed({ { px, dy(view.limit) }, { px + pw, dy(view.limit) } }, RED, '50', 2)
        text(px + pw - 6, dy(view.limit) - 4, string.format('上限 +%g dB', view.limit), 18, RED, 3)
    end
    if (view.hpf or 0) > 0 then
        dashed({ { fx(view.hpf), py }, { fx(view.hpf), py + ph } }, AMBER, '60', 2)
        text(fx(view.hpf) + 6, py + 6, string.format('高通 %g Hz', view.hpf), 18, AMBER)
    end
    local chosen
    for i, o in ipairs(opts) do
        if o.chosen then chosen = o
        else line(pts(o.curve), PALETTE[((i - 1) % #PALETTE) + 1], '78', 2) end
    end
    if chosen then dashed(pts(chosen.curve), GREEN, '30', 2.5) end
    if view.applied_curve then
        local t = pts(view.applied_curve)
        if view.active then
            local poly = { 'm ' .. P(t[1][1], dy(0)) }
            for i = 1, #t do poly[#poly + 1] = P(t[i][1], math.min(t[i][2], dy(0))) end
            poly[#poly + 1] = P(t[#t][1], dy(0))
            shape(table.concat(poly, ' l ', 1, 1) .. ' l ' .. table.concat(poly, ' ', 2), GREEN, 'C8')
        end
        line(t, GREEN, view.active and '00' or '90', 4)
    end
    -- 图例
    local ly = py + ph + 42
    local function legend(label, color, dash)
        if dash then dashed({ { px, ly + 11 }, { px + 10, ly + 11 }, { px + 20, ly + 11 }, { px + 34, ly + 11 } }, color, '30', 2.5)
        else line({ { px, ly + 11 }, { px + 34, ly + 11 } }, color, '00', 4) end
        text(px + 44, ly, label, 19, 'D8D8D8')
        px = px + 44 + em(label) * 19 + 30
    end
    legend(view.active and '实际加载（含预衰减、高通）' or '加载后会是这样', GREEN, false)
    legend('目录原样（含 MV）', GREEN, true)
    if #opts > 1 then legend('其他作者', PALETTE[2], false) end

    -- 滤镜表
    local tx, tw = 1010, 450
    local cols = { { '频率 Hz', 100 }, { '增益', 80 }, { 'Q', 65 }, { '类型', 95 }, { '合计', 90 } }
    local rows = {}
    for _, f in ipairs((chosen and chosen.filters) or {}) do
        local kind, freq, gain, q, count = f[1], f[2], f[3], f[4], f[5] or 1
        rows[#rows + 1] = {
            string.format('%.1f', freq), string.format('%+g', gain),
            string.format('%.2f', q):gsub('0$', ''), (TYPES[kind] or kind) .. (count > 1 and (' ×' .. count) or ''),
            count > 1 and string.format('%+g', gain * count) or '',
        }
    end
    if chosen then rows[#rows + 1] = { '', string.format('%+g', chosen.mv or 0), '', 'MV', '' } end
    local rh = math.min(40, ph / math.max(#rows + 1, 1))
    rect(tx, py, tw, rh, WHITE, 'E8')
    for ri = 0, #rows do
        local y, x = py + ri * rh, tx
        for ci, c in ipairs(cols) do
            text(x + c[2] / 2, y + rh / 2, ri == 0 and c[1] or rows[ri][ci], math.min(22, rh * 0.55), ri == 0 and GREY or WHITE, 5)
            x = x + c[2]
        end
    end
    local x = tx
    for _, c in ipairs(cols) do line({ { x, py }, { x, py + rh * (#rows + 1) } }, WHITE, 'A0', 1) x = x + c[2] end
    line({ { x, py }, { x, py + rh * (#rows + 1) } }, WHITE, 'A0', 1)
    for ri = 0, #rows + 1 do line({ { tx, py + ri * rh }, { tx + tw, py + ri * rh } }, WHITE, 'A0', 1) end
    if chosen then
        text(tx, py + rh * (#rows + 1) + 14, string.format('目录峰值提升 %+.1f dB（含 MV）', chosen.peak or 0), 20, GREY)
    end

    -- 实际加载参数
    local plan = view.plan
    local sum
    if plan then
        sum = string.format('加载后峰值 %+.1f dB · 加在%s · 次声高通 %s',
            plan.peak or 0, (plan.channels == 'lfe') and '低音炮（LFE）' or '全部声道',
            (plan.hpf or 0) > 0 and (plan.hpf .. ' Hz') or '关闭')
        if (plan.trim or 0) > 0 then
            sum = sum .. string.format(' · 超过上限自动降低 %.1f dB', plan.trim)
        end
    else
        sum = view.message or ''
    end
    text(40, py + ph + 74, cut(sum, 74), 22, WHITE)

    -- 作者列表
    local list_y, row_h = 690, 34
    text(40, list_y - 34, '作者（在 uosc 菜单里选择；仅对这次播放生效）', 20, GREY)
    if (view.more or 0) > 0 then text(W - 40, list_y - 34, string.format('还有 %d 条未列出', view.more), 18, GREY, 9) end
    for i, o in ipairs(opts) do
        local col, row = math.floor((i - 1) / 5), (i - 1) % 5
        local x0r, y0 = 40 + col * 720, list_y + row * row_h
        rect(x0r, y0 + 8, 14, 14, o.chosen and GREEN or PALETTE[((i - 1) % #PALETTE) + 1], '00')
        local tags = {}
        if o.chosen then tags[#tags + 1] = view.active and '正在用' or '选中' end
        if o.match == 'exact' then tags[#tags + 1] = '音轨一致'
        elseif o.match == 'close' then tags[#tags + 1] = '音轨相近' else tags[#tags + 1] = '音轨不同' end
        if o.edition_ok == false then tags[#tags + 1] = '版本不同' end
        local head = string.format('%d  %s  %s  %s  峰值 %+.1f', i, cut(o.author or '', 12), cut(o.audio or '', 16),
            (o.mv and o.mv ~= 0) and string.format('MV %+g', o.mv) or '', o.peak or 0)
        text(x0r + 24, y0, head, 20, o.chosen and WHITE or 'D8D8D8')
        text(x0r + 24, y0 + 16, cut(table.concat(tags, ' · '), 60), 16,
            o.chosen and GREEN or ((o.match == 'exact' and o.edition_ok ~= false) and GREY or AMBER))
    end
    local warn = chosen and chosen.warning or ''
    if warn ~= '' then text(40, H - 66, cut('作者提醒：' .. warn, 110), 19, AMBER) end
    text(40, H - 34, '曲线数据：BEQ Catalogue · AVS Forum 各位作者', 19, GREY)
    text(W - 40, H - 34, view.footer or '在 uosc 菜单里关闭面板', 19, GREY, 9)

    overlay.data = table.concat(out, '\n')
    overlay:update()
    mp.set_property_native('user-data/beq/panel', { open = true, cursor = view.cursor or 0 })
end

function M.show(view)
    is_open = true
    current_view = view or current_view
    if current_view then draw(current_view) end
end

function M.redraw()
    if is_open and current_view then draw(current_view) end
end

function M.hide()
    if not is_open and not current_view then return end
    is_open = false
    current_view = nil
    overlay:remove()
    mp.set_property_native('user-data/beq/panel', { open = false })
end

function M.toggle(view)
    if is_open then M.hide() else M.show(view) end
end

function M.is_open()
    return is_open
end

return M
