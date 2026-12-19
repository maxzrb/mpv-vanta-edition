--[[
  空间音频核心逻辑（纯函数，不依赖 mpv）。

  负责三件事：
  1. PAD / DirAC 天空生成器的目录、参数表与默认值；
  2. 从内置 speakers.yaml 派生带生成器的 Omniphony 配置（写 render 段几个键）；
  3. 生成统一的菜单模型（uosc open-menu 可用）。

  背景：orender_set_option 只认 decode_thread / heard_us，天空生成器只能在建立
  渲染会话时由配置里的 render.object_generator_id + synthetic_objects_enabled +
  generator_params 生效，所以这里用「派生一份配置 YAML」的做法交给
  --ad-orender-config。回归测试直接执行本文件的纯函数。
]]

local M = {}

-- 生成器目录。id 与 Omniphony 的 object_generator_id 一致；off 表示不补天空。
M.GENERATORS = {
    { id = 'off',   name = '关闭（不补天空）', desc = '按片源原声道直接渲染' },
    { id = 'pad',   name = 'PAD',              desc = '把左右/环绕声里去相关的氛围声抬到天空，对白留在地面' },
    { id = 'dirac', name = 'DirAC',            desc = '按频段提取扩散成分，均匀铺到全部天空音箱' },
}

-- 参数表，数值与 Omniphony 0.7.0 object_gen.rs 的 param_schema 一致。
M.PARAMS = {
    pad = {
        { key = 'strength',      label = '氛围强度',     min = 0.0,  max = 1.0,   step = 0.01, default = 0.5 },
        { key = 'hpf_hz',        label = '低频截止',     min = 20.0, max = 2000.0, step = 10.0, default = 300.0, unit = 'Hz' },
        { key = 'gain_db',       label = '天空电平',     min = -24.0, max = 24.0,  step = 0.5,  default = 0.0,   unit = 'dB' },
        { key = 'center_amount', label = '中置到天空',   min = 0.0,  max = 1.0,   step = 0.01, default = 0.4 },
        { key = 'center_hpf_hz', label = '中置低频截止', min = 300.0, max = 8000.0, step = 50.0, default = 3000.0, unit = 'Hz' },
    },
    dirac = {
        { key = 'amount',       label = '扩散电平', min = 0.0,   max = 1.0,   step = 0.01, default = 0.5 },
        { key = 'diffuse_bias', label = '扩散偏置', min = 0.0,   max = 1.0,   step = 0.01, default = 0.0 },
        { key = 'hpf_hz',       label = '低频截止', min = 300.0, max = 8000.0, step = 50.0, default = 500.0, unit = 'Hz' },
    },
}

-- 生成器 id → 名称
local NAME = {}
for _, g in ipairs(M.GENERATORS) do NAME[g.id] = g.name end
M.NAME = NAME

-- 把任意输入规范成 off / pad / dirac
function M.normalize_id(id)
    id = tostring(id or ''):lower():match('^%s*(.-)%s*$')
    if id == 'pad' or id == 'dirac' then return id end
    return 'off'
end

-- 目录顺序循环：off → pad → dirac → off
function M.next(id)
    id = M.normalize_id(id)
    if id == 'off' then return 'pad' end
    if id == 'pad' then return 'dirac' end
    return 'off'
end

-- 返回目录副本，供菜单/设置页读取
function M.catalog()
    local out = {}
    for i, g in ipairs(M.GENERATORS) do out[i] = { id = g.id, name = g.name, desc = g.desc } end
    return out
end

-- 某生成器的参数 schema；off 返回空表
function M.params_for(id)
    return M.PARAMS[M.normalize_id(id)] or {}
end

-- 某生成器的默认参数表
function M.defaults(id)
    local out = {}
    for _, p in ipairs(M.params_for(id)) do out[p.key] = p.default end
    return out
end

-- 数字格式化：整数补 .0，小数去掉多余的 0，保证派生 YAML 稳定
local function fmt_num(v)
    v = tonumber(v)
    if not v then return '0.0' end
    if v == math.floor(v) and math.abs(v) < 1e15 then
        return string.format('%d.0', math.floor(v))
    end
    local s = string.format('%.4f', v)
    s = s:gsub('0+$', ''):gsub('%.$', '')
    return s
end
M.format_number = fmt_num

-- 按 schema 把参数表补全、裁剪到合法范围。缺省用默认值。
function M.coerce_params(id, params)
    id = M.normalize_id(id)
    local out = M.defaults(id)
    if type(params) == 'table' then
        for _, p in ipairs(M.params_for(id)) do
            local v = tonumber(params[p.key])
            if v then out[p.key] = math.min(p.max, math.max(p.min, v)) end
        end
    end
    return out
end

-- 单参数步进：delta 取 '+' / '-' / '='（重置）。返回新值。
function M.step_param(id, key, cur, delta)
    id = M.normalize_id(id)
    for _, p in ipairs(M.params_for(id)) do
        if p.key == key then
            if delta == '=' then return p.default end
            local v = tonumber(cur) or p.default
            if delta == '-' then v = v - p.step else v = v + p.step end
            -- 消除浮点累加误差
            v = math.floor(v / p.step + 0.5) * p.step
            return math.min(p.max, math.max(p.min, v))
        end
    end
    return nil
end

---------------------------------------------------------------- 配置派生

local function split_lines(text)
    text = tostring(text or ''):gsub('^\239\187\191', ''):gsub('\r\n', '\n'):gsub('\r', '\n')
    local t = {}
    for l in (text .. '\n'):gmatch('(.-)\n') do t[#t + 1] = l end
    if t[#t] == '' then t[#t] = nil end
    return t
end

local function indent_of(l) return #(l:match('^ *')) end
local function is_blank(l)
    local s = l:match('^%s*(.-)%s*$')
    return s == '' or s:sub(1, 1) == '#'
end

local MANAGED = {
    synthetic_objects_enabled = true,
    object_generator_id = true,
    generator_params = true,
}

-- 派生带生成器的配置。
-- base_text：内置 speakers/binaural 或用户现有配置全文。
-- opts.generator：off / pad / dirac；opts.params：{ [gen] = { key = value } }。
-- 返回新配置文本；无法解析时返回 nil 和错误码。
function M.derive(base_text, opts)
    opts = opts or {}
    local gen = M.normalize_id(opts.generator)
    local lines = split_lines(base_text)

    -- 找 render 段
    local r
    for i, l in ipairs(lines) do
        if l:match('^render:%s*$') or l:match('^render:%s+#') then r = i break end
    end

    -- 没有 render 段：在末尾补一个
    if not r then
        lines[#lines + 1] = 'render:'
        r = #lines
    end

    -- render 子级的缩进与范围
    local child, last = 2, r
    for i = r + 1, #lines do
        local l = lines[i]
        if not is_blank(l) then
            if indent_of(l) == 0 then break end
            if not child then child = indent_of(l) end
            child = math.min(child, indent_of(l))
            last = i
        end
    end
    child = child or 2

    -- 标出要删掉的托管键所在行（含其子行）
    local drop = {}
    local i = r + 1
    while i <= last do
        local l = lines[i]
        local key = (not is_blank(l) and indent_of(l) == child) and l:match('^%s*([%w_]+)%s*:')
        if key and MANAGED[key] then
            local j = i
            while j + 1 <= last do
                local nxt = lines[j + 1]
                if not is_blank(nxt) and indent_of(nxt) <= child then break end
                j = j + 1
            end
            for k = i, j do drop[k] = true end
            i = j + 1
        else
            i = i + 1
        end
    end

    -- 组装托管块
    local pad = string.rep(' ', child)
    local managed = {}
    if gen == 'off' then
        managed[#managed + 1] = pad .. 'synthetic_objects_enabled: false'
    else
        managed[#managed + 1] = pad .. 'synthetic_objects_enabled: true'
        managed[#managed + 1] = pad .. 'object_generator_id: ' .. gen
        local vals = M.coerce_params(gen, (opts.params or {})[gen])
        managed[#managed + 1] = pad .. 'generator_params:'
        managed[#managed + 1] = pad .. '  ' .. gen .. ':'
        for _, p in ipairs(M.params_for(gen)) do
            managed[#managed + 1] = pad .. '    ' .. p.key .. ': ' .. fmt_num(vals[p.key])
        end
    end

    -- 输出：render 及其保留的子行，再补托管块，再接 render 段之后的行
    local out = {}
    for idx = 1, r do out[#out + 1] = lines[idx] end
    for idx = r + 1, last do
        if not drop[idx] then out[#out + 1] = lines[idx] end
    end
    for _, l in ipairs(managed) do out[#out + 1] = l end
    for idx = last + 1, #lines do out[#out + 1] = lines[idx] end
    return table.concat(out, '\n') .. '\n'
end

---------------------------------------------------------------- 菜单模型

-- 规范化状态：{ generator, overlay, labels, objects, trails, heatmap, params }
function M.normalize_state(state)
    state = type(state) == 'table' and state or {}
    local s = {
        generator = M.normalize_id(state.generator),
        overlay = state.overlay == true,
        labels = state.labels ~= false,
        objects = state.objects ~= false,
        trails = state.trails ~= false,
        heatmap = state.heatmap == true,
        params = {},
    }
    for _, g in ipairs({ 'pad', 'dirac' }) do
        s.params[g] = M.coerce_params(g, (type(state.params) == 'table' and state.params[g]) or nil)
    end
    return s
end

-- 生成 uosc open-menu 可用的菜单表。
function M.menu(state)
    local s = M.normalize_state(state)
    local items = {}

    for _, g in ipairs(M.GENERATORS) do
        items[#items + 1] = {
            title = g.name,
            hint = g.desc,
            value = 'script-message spatial-set-generator ' .. g.id,
            active = s.generator == g.id,
            bold = s.generator == g.id,
        }
    end

    items[#items + 1] = {
        title = '声场对象视图',
        value = 'script-message spatial-toggle-overlay',
        active = s.overlay,
    }

    if s.overlay then
        local disp = {
            { title = '对象名称', value = 'script-message spatial-overlay labels', active = s.labels },
            { title = '对象标记', value = 'script-message spatial-overlay objects', active = s.objects },
            { title = '运动拖尾', value = 'script-message spatial-overlay trails', active = s.trails },
            { title = '能量热图', value = 'script-message spatial-overlay heatmap', active = s.heatmap },
        }
        items[#items + 1] = { title = '视图显示', items = disp }
    end

    if s.generator ~= 'off' then
        local sub = {}
        for _, p in ipairs(M.params_for(s.generator)) do
            local v = s.params[s.generator][p.key]
            local suffix = p.unit and (' ' .. p.unit) or ''
            sub[#sub + 1] = {
                title = string.format('%s：%s%s', p.label, fmt_num(v), suffix),
                items = {
                    { title = '增加', value = string.format('script-message spatial-param %s %s +', s.generator, p.key) },
                    { title = '减少', value = string.format('script-message spatial-param %s %s -', s.generator, p.key) },
                    { title = '重置', value = string.format('script-message spatial-param %s %s =', s.generator, p.key) },
                },
            }
        end
        items[#items + 1] = { title = '参数（' .. M.NAME[s.generator] .. '）', items = sub }
    end

    return { title = '空间音频', type = 'spatial', keep_open = true, items = items }
end

-- 把菜单模型摊平成稳定文本，供 FATE 逐字比较。
function M.menu_text(state)
    local menu = M.menu(state)
    local acc = { 'title=' .. menu.title }
    local function walk(items, depth)
        for _, it in ipairs(items) do
            local line = string.rep('  ', depth) .. '- ' .. tostring(it.title)
            if it.value then line = line .. ' [' .. it.value .. ']' end
            if it.active ~= nil then line = line .. ' active=' .. tostring(it.active) end
            acc[#acc + 1] = line
            if it.items then walk(it.items, depth + 1) end
        end
    end
    walk(menu.items, 1)
    return table.concat(acc, '\n')
end

return M
