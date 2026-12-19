--[[
  * bluray-disc-menu.lua - 由状态生成 uosc 光盘菜单载荷（纯函数，便于回归）
  *
  * 统一菜单：标题/版本列表 + discnav 导航 + 区码/最短时长/跳过限制/视角 设置
  * + 重新打开入口。按钮值都是 {'script-message-to', <脚本>, <动作>, <参数>}，
  * 由主脚本的脚本消息处理，不依赖任何强制键位。
]]

local M = {}

-- 各设置的循环取值顺序（供主脚本 cycle 使用）
M.choices = {
    region = { 'auto', 'a', 'b', 'c' },
    dvd_region = { 'auto', '1', '2', '3', '4', '5', '6', '7', '8' },
    min_length = { '0', '180', '600' },
    uo = { 'auto', 'disabled', 'relaxed', 'safe', 'compliant' },
    disc_menu = { 'no', 'yes' },
}

local REGION_LABEL = { auto = '自动（按名称或 B 区）', a = 'A 区', b = 'B 区', c = 'C 区' }
local UO_LABEL = { auto = '自动', disabled = '全部可跳过', relaxed = '宽松', safe = '稳妥', compliant = '完全遵守' }

function M.min_length_label(v)
    v = tostring(v or '0')
    if v == '0' then return '不隐藏' end
    if v == '180' then return '短于 3 分钟' end
    if v == '600' then return '短于 10 分钟' end
    return '短于 ' .. v .. ' 秒'
end

function M.region_label(v) return REGION_LABEL[tostring(v or 'auto')] or tostring(v) end
function M.uo_label(v) return UO_LABEL[tostring(v or 'auto')] or tostring(v) end
function M.dvd_region_label(v)
    v = tostring(v or 'auto')
    return v == 'auto' and '自动' or (v .. ' 区')
end
function M.disc_menu_label(v) return tostring(v) == 'yes' and '进入光盘菜单' or '直接播放正片' end

function M.format_title(title, title_format)
    if title.has_ordinal then
        if title_format == 'index' then return string.format('%02d', title.ordinal) end
        return string.format('标题 %02d', title.ordinal)
    end
    return title.title
end

local function cmd(script, action, ...)
    local t = { 'script-message-to', script, action }
    local extra = { ... }
    for i = 1, select('#', ...) do t[#t + 1] = extra[i] end
    return t
end

-- state 字段见 bluray-titles-menu.lua 的 gather_state()
function M.build(state)
    state = state or {}
    local script = state.script or 'bluray-titles-menu'
    local caps = state.caps or {}
    local kind = state.source_kind or 'none'
    local disc = state.disc == true
    local supported = state.supported == true
    local editions = state.editions or {}
    local items = {}
    local selected_index

    local function add(item) items[#items + 1] = item; return items[#items] end
    local function status(title, hint)
        return add({ title = title, hint = hint, selectable = false, muted = true })
    end

    -- 状态行
    if not supported then
        status('当前核心未启用光盘菜单导航', '缺少 discnav 命令，仅可使用标题/版本切换')
    elseif not disc then
        status('当前未打开光盘', '请先打开本地或网盘蓝光 / UHD ISO / DVD')
    elseif #editions == 0 then
        status('当前原盘没有可切换标题', '标题仍在读取时可稍后重新打开此菜单')
    else
        local cur = state.current_edition
        status(string.format('共 %d 个标题', #editions),
            cur and ('当前 ID ' .. tostring(cur)) or '选择标题后直接切换，不重新扫描原盘')
    end

    -- 标题 / 版本
    if disc and #editions > 0 then
        for _, t in ipairs(editions) do
            local item = add({
                title = M.format_title(t, state.title_format),
                hint = t.duration_text or '时长未知',
                active = (tonumber(state.current_edition) == t.id),
                value = cmd(script, 'select-title', tostring(t.id)),
            })
            if tonumber(state.current_edition) == t.id then selected_index = #items end
        end
        items[#items].separator = true
    end

    -- 光盘导航
    if disc and supported then
        add({ title = '光盘主菜单', value = cmd(script, 'nav', 'menu') })
        add({ title = '标题菜单', value = cmd(script, 'nav', 'title-menu') })
        add({ title = '弹出菜单', hint = state.menu_active and '已打开' or nil,
            value = cmd(script, 'nav', 'popup') })
        add({ title = '返回播放', value = cmd(script, 'nav', 'prev') })
        items[#items].separator = true
    end

    -- 设置
    if caps.disc_menu ~= false then
        add({ title = '打开原盘时', hint = M.disc_menu_label(state.auto_menu and 'yes' or 'no') ,
            value = cmd(script, 'cycle', 'disc_menu') })
    end
    if caps.region ~= false then
        add({ title = '蓝光区码', hint = M.region_label(state.region), value = cmd(script, 'cycle', 'region') })
        add({ title = 'DVD 区码', hint = M.dvd_region_label(state.dvd_region), value = cmd(script, 'cycle', 'dvd_region') })
    end
    if caps.min_length ~= false then
        add({ title = '隐藏短标题', hint = M.min_length_label(state.min_length), value = cmd(script, 'cycle', 'min_length') })
    end
    if caps.uo ~= false then
        add({ title = '跳过限制', hint = M.uo_label(state.uo), value = cmd(script, 'cycle', 'uo') })
    end
    if caps.angle then
        add({ title = '换视角', hint = string.format('视角 %d', tonumber(state.angle) or 1),
            value = cmd(script, 'cycle-angle') })
    end
    items[#items].separator = true

    -- 重新打开
    if disc then
        add({ title = '重新打开并进入菜单', hint = '按当前区码重新载入原盘菜单',
            value = cmd(script, 'reopen', 'menu') })
        add({ title = '直接播放正片', hint = '菜单卡住时直接打开主标题', value = cmd(script, 'reopen', 'main') })
        if caps.region ~= false then
            for _, r in ipairs({ 'a', 'b', 'c' }) do
                add({ title = '按 ' .. r:upper() .. ' 区重开菜单', description = '用于处理区码不匹配',
                    value = cmd(script, 'reopen-region', r) })
            end
        end
        items[#items].separator = true
    end

    -- BD-J 状态
    status('BD-J Java 菜单', state.bdj_ready and '已就绪（内置 Java）'
        or '当前核心未内置 Java · 仅 HDMV/DVD 菜单与正片可用')

    local footnote
    if supported and disc then
        footnote = '导航键由核心 discnav 接管；本菜单不抢占方向键，需要时用遥控/绑定发送 nav'
    elseif disc then
        footnote = '当前核心无 discnav，仅支持标题/版本切换'
    else
        footnote = '只读取当前原盘信息，不接管 ISO 加载与 DVD 回退'
    end

    return {
        type = 'bluray_titles_menu',
        title = '光盘菜单 · 标题 / 版本 / 导航',
        fixed_columns = true,
        min_width = 420,
        selected_index = selected_index or 1,
        footnote = footnote,
        items = items,
    }
end

return M
