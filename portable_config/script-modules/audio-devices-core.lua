-- 音频设备与输出设置的纯逻辑模块，不直接访问 mpv。
-- 设备切换只负责描述与判定，避免与 audio-passthrough.lua 的 ASIO/直通逻辑互相覆盖。

local M = {}

M.MENU_TYPE = 'audio-devices'
M.RECONNECT_COOLDOWN = 0.8
M.RECOVERY_RETRY_DELAY = 2.0
M.RECOVERY_MAX_ATTEMPTS = 4

local DRIVER_LABELS = {
    auto = '自动',
    wasapi = 'WASAPI',
    asio = 'ASIO',
    sdl = 'SDL',
    openal = 'OpenAL',
    null = '空输出',
    pcm = 'PCM',
}

function M.driver_of(name)
    name = tostring(name or '')
    if name == '' then return '' end
    if name == 'auto' then return 'auto' end
    return name:match('^([^/]+)/') or name
end

function M.driver_label(driver)
    driver = tostring(driver or ''):lower()
    return DRIVER_LABELS[driver] or driver:upper()
end

function M.is_asio(name)
    return M.driver_of(name):lower() == 'asio'
end

function M.is_wasapi(name)
    return M.driver_of(name):lower() == 'wasapi'
end

function M.is_explicit_device(name)
    return type(name) == 'string' and name ~= '' and name ~= 'auto'
end

function M.device_label(name, description)
    name = tostring(name or '')
    description = tostring(description or '')
    if name == '' or name == 'auto' then
        return '自动（系统默认设备）'
    end
    local driver = M.driver_of(name)
    local shown = description ~= '' and description or name
    if driver == 'auto' then return shown end
    return M.driver_label(driver) .. ' · ' .. shown
end

function M.normalize_device_list(list)
    local out = {}
    if type(list) ~= 'table' then return out end
    for _, item in ipairs(list) do
        if type(item) == 'table' and type(item.name) == 'string' and item.name ~= '' then
            local driver = M.driver_of(item.name)
            local description = tostring(item.description or item.name)
            out[#out + 1] = {
                name = item.name,
                description = description,
                driver = driver,
                driver_label = M.driver_label(driver),
                is_auto = item.name == 'auto',
                is_asio = driver:lower() == 'asio',
                is_wasapi = driver:lower() == 'wasapi',
                label = M.device_label(item.name, description),
            }
        end
    end
    local rank = { wasapi = 1, asio = 2, sdl = 3, openal = 4 }
    table.sort(out, function(a, b)
        if a.is_auto ~= b.is_auto then return a.is_auto end
        local ra = rank[a.driver] or 9
        local rb = rank[b.driver] or 9
        if ra ~= rb then return ra < rb end
        local la, lb = a.label:lower(), b.label:lower()
        if la == lb then return a.name < b.name end
        return la < lb
    end)
    return out
end

function M.find_device(devices, name)
    if type(devices) ~= 'table' then return nil end
    for _, item in ipairs(devices) do
        if item.name == name then return item end
    end
    return nil
end

function M.device_missing(desired, devices, initialized)
    if not initialized or not M.is_explicit_device(desired) then return false end
    if type(devices) ~= 'table' or #devices == 0 then return false end
    return M.find_device(devices, desired) == nil
end

function M.same_value(a, b)
    if type(a) == 'boolean' or type(b) == 'boolean' then
        local function truth(v)
            return v == true or v == 'yes' or v == 'true' or v == 1
        end
        return truth(a) == truth(b)
    end
    local na, nb = tonumber(a), tonumber(b)
    if na ~= nil and nb ~= nil then return na == nb end
    return tostring(a) == tostring(b)
end

function M.value_text(value)
    if value == true then return '开启' end
    if value == false then return '关闭' end
    if value == nil then return '未设置' end
    return tostring(value)
end

local BOOL_CHOICES = {
    { value = false, label = '关闭' },
    { value = true, label = '开启' },
}

local function number_choices(values, unit)
    local out = {}
    for _, value in ipairs(values) do
        out[#out + 1] = {
            value = value,
            label = tostring(value) .. (unit and (' ' .. unit) or ''),
        }
    end
    return out
end

-- 所有设置都只在菜单显式操作时写入运行时属性，脚本启动不会改用户配置。
M.SETTINGS = {
    {
        id = 'buffer',
        prop = 'audio-buffer',
        label = '软件音频缓冲',
        kind = 'number',
        passthrough_owned = true,
        choices = number_choices({ 0.2, 0.5, 1.0, 2.0 }, '秒'),
    },
    {
        id = 'exclusive',
        prop = 'audio-exclusive',
        label = 'WASAPI 独占输出',
        kind = 'bool',
        passthrough_owned = true,
        choices = BOOL_CHOICES,
    },
    {
        id = 'channels',
        prop = 'audio-channels',
        label = '输出声道布局',
        kind = 'string',
        passthrough_owned = true,
        choices = {
            { value = 'auto-safe', label = '自动安全（auto-safe）' },
            { value = 'auto', label = '自动（auto）' },
            { value = 'stereo', label = '立体声（stereo）' },
            { value = '5.1', label = '5.1' },
            { value = '7.1', label = '7.1' },
            { value = 'fl-fr-fc-lfe-sl-sr-tfl-tfr-tbl-tbr', label = '7.1.4（Dirac 顺序）' },
        },
    },
    {
        id = 'format',
        prop = 'audio-format',
        label = '输出采样格式',
        kind = 'string',
        spdif_sensitive = true,
        choices = {
            { value = 'no', label = '自动（no）' },
            { value = 'float', label = 'float' },
            { value = 'floatp', label = 'floatp' },
            { value = 's16', label = 's16' },
            { value = 's32', label = 's32' },
        },
    },
    {
        id = 'samplerate',
        prop = 'audio-samplerate',
        label = '输出采样率',
        kind = 'number',
        spdif_sensitive = true,
        choices = number_choices({ 0, 44100, 48000, 96000, 192000 }, 'Hz'),
    },
    {
        id = 'fallback_null',
        prop = 'audio-fallback-to-null',
        label = '设备失败时回退空输出',
        kind = 'bool',
        choices = BOOL_CHOICES,
    },
    {
        id = 'wait_open',
        prop = 'audio-wait-open',
        label = '打开设备后等待',
        kind = 'number',
        choices = number_choices({ 0, 0.5, 1, 2, 5 }, '秒'),
    },
    {
        id = 'stream_silence',
        prop = 'audio-stream-silence',
        label = '空闲时输出静音',
        kind = 'bool',
        choices = BOOL_CHOICES,
    },
    {
        id = 'normalize_downmix',
        prop = 'audio-normalize-downmix',
        label = '下混时归一化音量',
        kind = 'bool',
        choices = BOOL_CHOICES,
    },
    {
        id = 'wasapi_exclusive_buffer',
        prop = 'wasapi-exclusive-buffer',
        label = 'WASAPI 独占缓冲',
        kind = 'string',
        requires = 'wasapi',
        choices = {
            { value = 'default', label = '设备默认' },
            { value = 'min', label = '设备最小值' },
            { value = '10000', label = '10000 微秒' },
            { value = '20000', label = '20000 微秒' },
        },
    },
    {
        id = 'asio_buffer_size',
        prop = 'asio-buffer-size',
        label = 'ASIO 缓冲大小',
        kind = 'number',
        requires = 'asio',
        choices = number_choices({ 0, 128, 256, 512, 1024, 2048 }, '帧'),
    },
    {
        id = 'asio_channel_offset',
        prop = 'asio-channel-offset',
        label = 'ASIO 声道偏移',
        kind = 'number',
        requires = 'asio',
        choices = number_choices({ 0, 2, 4, 6, 8, 16 }, '声道'),
    },
    {
        id = 'asio_sample_rate',
        prop = 'asio-sample-rate',
        label = 'ASIO 采样率',
        kind = 'number',
        requires = 'asio',
        choices = number_choices({ 0, 44100, 48000, 96000, 192000 }, 'Hz'),
    },
    {
        id = 'asio_sample_type',
        prop = 'asio-sample-type',
        label = 'ASIO 采样类型',
        kind = 'string',
        requires = 'asio',
        choices = {
            { value = 'auto', label = '自动（auto）' },
            { value = 'int16', label = 'int16' },
            { value = 'int24', label = 'int24' },
            { value = 'int32', label = 'int32' },
            { value = 'float32', label = 'float32' },
        },
    },
}

M.SETTING_BY_ID = {}
for _, spec in ipairs(M.SETTINGS) do
    M.SETTING_BY_ID[spec.id] = spec
end

function M.get_setting(id)
    return M.SETTING_BY_ID[id]
end

function M.choice_index(spec, value)
    if not spec or type(spec.choices) ~= 'table' then return nil end
    for index, choice in ipairs(spec.choices) do
        if M.same_value(choice.value, value) then return index end
    end
    return nil
end

function M.choice_label(spec, value)
    local index = M.choice_index(spec, value)
    if index then return spec.choices[index].label end
    return M.value_text(value)
end

function M.setting_supported(spec, option_exists)
    return spec ~= nil and option_exists(spec.prop)
end

function M.setting_block_reason(spec, context)
    context = context or {}
    if spec.requires == 'wasapi' and not context.wasapi_selected then
        return '仅在 WASAPI 设备下可用'
    end
    if spec.requires == 'asio' and not context.asio_selected then
        return '仅在 ASIO 设备下可用'
    end
    if spec.passthrough_owned and context.passthrough_loaded then
        return '由 audio-passthrough 管理'
    end
    if spec.spdif_sensitive and context.passthrough_enabled then
        return '源码直通开启时由 audio-passthrough 管理'
    end
    if spec.prop == 'audio-fallback-to-null' and context.temp_fallback then
        return '设备丢失恢复临时接管，恢复后自动还原'
    end
    return nil
end

M.CHANNEL_MAP_MAX_SLOTS = 64
M.CHANNEL_MAP_MAX_TEXT = 1024

-- 与 mpv audio/chmap.c 的扬声器名称和 ID 保持一致，供自定义输入校验与样式化输出使用。
M.CHANNEL_MAP_SPEAKERS = {
    { name = 'fl',   id = 0  },
    { name = 'fr',   id = 1  },
    { name = 'fc',   id = 2  },
    { name = 'lfe',  id = 3  },
    { name = 'bl',   id = 4  },
    { name = 'br',   id = 5  },
    { name = 'flc',  id = 6  },
    { name = 'frc',  id = 7  },
    { name = 'bc',   id = 8  },
    { name = 'sl',   id = 9  },
    { name = 'sr',   id = 10 },
    { name = 'tc',   id = 11 },
    { name = 'tfl',  id = 12 },
    { name = 'tfc',  id = 13 },
    { name = 'tfr',  id = 14 },
    { name = 'tbl',  id = 15 },
    { name = 'tbc',  id = 16 },
    { name = 'tbr',  id = 17 },
    { name = 'dl',   id = 29 },
    { name = 'dr',   id = 30 },
    { name = 'wl',   id = 31 },
    { name = 'wr',   id = 32 },
    { name = 'sdl',  id = 33 },
    { name = 'sdr',  id = 34 },
    { name = 'lfe2', id = 35 },
    { name = 'tsl',  id = 36 },
    { name = 'tsr',  id = 37 },
    { name = 'bfc',  id = 38 },
    { name = 'bfl',  id = 39 },
    { name = 'bfr',  id = 40 },
    { name = 'na',   id = 64 },
}

local SPEAKER_BY_NAME = {}
local SPEAKER_BY_ID = {}
for _, speaker in ipairs(M.CHANNEL_MAP_SPEAKERS) do
    SPEAKER_BY_NAME[speaker.name] = speaker
    SPEAKER_BY_ID[speaker.id] = speaker
end

-- mpv 支持的标准布局别名。自定义输入会展开为显式的槽位序列。
local STANDARD_CHANNEL_MAPS = {
    ['empty'] = '',
    ['mono'] = 'fc',
    ['1.0'] = 'fc',
    ['stereo'] = 'fl-fr',
    ['2.0'] = 'fl-fr',
    ['2.1'] = 'fl-fr-lfe',
    ['3.0'] = 'fl-fr-fc',
    ['3.0(back)'] = 'fl-fr-bc',
    ['4.0'] = 'fl-fr-fc-bc',
    ['quad'] = 'fl-fr-bl-br',
    ['quad(side)'] = 'fl-fr-sl-sr',
    ['3.1'] = 'fl-fr-fc-lfe',
    ['3.1(back)'] = 'fl-fr-lfe-bc',
    ['5.0'] = 'fl-fr-fc-bl-br',
    ['5.0(alsa)'] = 'fl-fr-bl-br-fc',
    ['5.0(side)'] = 'fl-fr-fc-sl-sr',
    ['4.1'] = 'fl-fr-fc-lfe-bc',
    ['4.1(alsa)'] = 'fl-fr-bl-br-lfe',
    ['5.1'] = 'fl-fr-fc-lfe-bl-br',
    ['5.1(alsa)'] = 'fl-fr-bl-br-fc-lfe',
    ['5.1(side)'] = 'fl-fr-fc-lfe-sl-sr',
    ['6.0'] = 'fl-fr-fc-bc-sl-sr',
    ['6.0(front)'] = 'fl-fr-flc-frc-sl-sr',
    ['hexagonal'] = 'fl-fr-fc-bl-br-bc',
    ['6.1'] = 'fl-fr-fc-lfe-bc-sl-sr',
    ['6.1(back)'] = 'fl-fr-fc-lfe-bl-br-bc',
    ['6.1(top)'] = 'fl-fr-fc-lfe-bl-br-tc',
    ['6.1(front)'] = 'fl-fr-lfe-flc-frc-sl-sr',
    ['7.0'] = 'fl-fr-fc-bl-br-sl-sr',
    ['7.0(front)'] = 'fl-fr-fc-flc-frc-sl-sr',
    ['7.0(rear)'] = 'fl-fr-fc-bl-br-sdl-sdr',
    ['7.1'] = 'fl-fr-fc-lfe-bl-br-sl-sr',
    ['7.1(alsa)'] = 'fl-fr-bl-br-fc-lfe-sl-sr',
    ['7.1(wide)'] = 'fl-fr-fc-lfe-bl-br-flc-frc',
    ['7.1(wide-side)'] = 'fl-fr-fc-lfe-flc-frc-sl-sr',
    ['7.1(top)'] = 'fl-fr-fc-lfe-bl-br-tfl-tfr',
    ['7.1(rear)'] = 'fl-fr-fc-lfe-bl-br-sdl-sdr',
    ['octagonal'] = 'fl-fr-fc-bl-br-bc-sl-sr',
    ['cube'] = 'fl-fr-bl-br-tfl-tfr-tbl-tbr',
    ['hexadecagonal'] = 'fl-fr-fc-bl-br-bc-sl-sr-tfc-tfl-tfr-tbl-tbc-tbr-wl-wr',
    ['downmix'] = 'fl-fr',
    ['22.2'] = 'fl-fr-fc-lfe-bl-br-flc-frc-bc-sl-sr-tc-tfl-tfc-tfr-tbl-tbc-tbr-lfe2-tsl-tsr-bfc-bfl-bfr',
    ['auto'] = '',
}

-- 纯数字声道数按 mpv 默认布局展开；9 路以上在 mpv 中是未命名布局，不能作为物理映射。
local DEFAULT_CHANNEL_MAPS = {
    [1] = 'fc',
    [2] = 'fl-fr',
    [3] = 'fl-fr-lfe',
    [4] = 'fl-fr-fc-bc',
    [5] = 'fl-fr-fc-bl-br',
    [6] = 'fl-fr-fc-lfe-bl-br',
    [7] = 'fl-fr-fc-lfe-bc-sl-sr',
    [8] = 'fl-fr-fc-lfe-bl-br-sl-sr',
}

local function trim_text(text)
    return (text:gsub('^%s+', ''):gsub('%s+$', ''))
end

local function channel_map_error(code, message)
    return {
        valid = false,
        code = code,
        error = message,
        map = '',
        slots = 0,
        named_slots = 0,
        padding_slots = 0,
        speakers = {},
    }
end

local function parse_channel_map(text)
    if type(text) ~= 'string' then
        return channel_map_error('type', '声道映射必须是字符串')
    end
    text = trim_text(text):lower()
    if text == '' then
        return channel_map_error('empty', '声道映射不能为空')
    end
    if #text > M.CHANNEL_MAP_MAX_TEXT then
        return channel_map_error('too-long', '声道映射文本过长')
    end

    local alias = STANDARD_CHANNEL_MAPS[text]
    if alias ~= nil then
        if alias == '' then
            if text == 'auto' then
                return channel_map_error('auto', '自定义声道映射不能使用 auto')
            end
            return channel_map_error('empty-layout', '声道布局不包含任何槽位')
        end
        text = alias
    else
        local count_text = text:match('^%d+$')
        if count_text then
            local count = tonumber(count_text)
            if count and DEFAULT_CHANNEL_MAPS[count] then
                text = DEFAULT_CHANNEL_MAPS[count]
            elseif count and count >= 1 and count <= M.CHANNEL_MAP_MAX_SLOTS then
                return channel_map_error('no-speakers',
                    '仅指定声道数量时没有扬声器名称，无法固定物理槽位')
            else
                return channel_map_error('invalid-count',
                    '声道数量必须在 1 到 ' .. M.CHANNEL_MAP_MAX_SLOTS .. ' 之间')
            end
        else
            local unknown_count = text:match('^unknown(%d+)$')
            if unknown_count then
                local count = tonumber(unknown_count)
                if count and count >= 1 and count <= M.CHANNEL_MAP_MAX_SLOTS then
                    return channel_map_error('no-speakers',
                        '未命名声道不含可映射的扬声器')
                end
                return channel_map_error('invalid-count',
                    '声道数量必须在 1 到 ' .. M.CHANNEL_MAP_MAX_SLOTS .. ' 之间')
            end
        end
    end

    -- 自定义输入允许空格、逗号和分号作为槽位分隔符，写回核心前统一为连字符。
    text = text:gsub('，', '-')
    text = text:gsub('[,;]+', '-')
    text = text:gsub('%s+', '-')
    text = text:gsub('%-+', '-')
    text = text:gsub('^%-', ''):gsub('%-$', '')
    if text == '' then
        return channel_map_error('empty', '声道映射不能为空')
    end

    local tokens = {}
    local seen = {}
    local named_slots, padding_slots = 0, 0
    for token in text:gmatch('[^-]+') do
        local speaker = SPEAKER_BY_NAME[token]
        if not speaker then
            local numeric = token:match('^sp(%d+)$')
            if numeric then
                local id = tonumber(numeric)
                if id and id >= 0 and id <= 64 then
                    speaker = SPEAKER_BY_ID[id] or { name = 'sp' .. id, id = id }
                end
            end
        end
        if not speaker then
            return channel_map_error('unknown-speaker', '未知声道名称：' .. token)
        end
        if #tokens >= M.CHANNEL_MAP_MAX_SLOTS then
            return channel_map_error('too-many-slots',
                '物理槽位不能超过 ' .. M.CHANNEL_MAP_MAX_SLOTS .. ' 个')
        end
        if speaker.id == 64 then
            padding_slots = padding_slots + 1
        else
            if seen[speaker.id] then
                return channel_map_error('duplicate-speaker',
                    '扬声器重复：' .. speaker.name)
            end
            seen[speaker.id] = true
            named_slots = named_slots + 1
        end
        tokens[#tokens + 1] = speaker.name
    end

    if #tokens == 0 then
        return channel_map_error('empty', '声道映射不能为空')
    end
    if named_slots == 0 then
        return channel_map_error('no-speakers', '物理槽位至少需要一个具名扬声器')
    end

    return {
        valid = true,
        code = '',
        error = '',
        map = table.concat(tokens, '-'),
        slots = #tokens,
        named_slots = named_slots,
        padding_slots = padding_slots,
        speakers = tokens,
    }
end

function M.inspect_channel_map(text)
    return parse_channel_map(text)
end

function M.normalize_channel_map(text)
    local info = parse_channel_map(text)
    if not info.valid then
        return nil, info.error, info.code
    end
    return info.map
end

M.CHANNEL_MAP_PROFILES = {
    {
        id = '714-12',
        label = '7.1.4 · 12 槽',
        hint = '槽 1–8 床/环绕，槽 9–12 顶部',
        map = 'fl-fr-fc-lfe-bl-br-sl-sr-tfl-tfr-tbl-tbr',
    },
    {
        id = '714-16',
        label = '7.1.4 · 16 槽（后补静音）',
        hint = '槽 9–12 顶部，槽 13–16 补 na 静音',
        map = 'fl-fr-fc-lfe-bl-br-sl-sr-tfl-tfr-tbl-tbr-na-na-na-na',
    },
    {
        id = '714-24',
        label = '7.1.4 · 24 槽（后补静音）',
        hint = '槽 9–12 顶部，槽 13–24 补 na 静音',
        map = 'fl-fr-fc-lfe-bl-br-sl-sr-tfl-tfr-tbl-tbr-na-na-na-na-na-na-na-na-na-na-na-na',
    },
    {
        id = '916-wave',
        label = '9.1.6 · WAVE 顺序',
        hint = 'WAVE：前宽 7–8，顶部前/后/侧 11–16',
        map = 'fl-fr-fc-lfe-bl-br-flc-frc-sl-sr-tfl-tfr-tbl-tbr-tsl-tsr',
    },
    {
        id = '916-host',
        label = '9.1.6 · Host 顺序',
        hint = 'Host：前宽 9–10，顶部前/侧/后 11–16',
        map = 'fl-fr-fc-lfe-bl-br-sl-sr-flc-frc-tfl-tfr-tsl-tsr-tbl-tbr',
    },
    {
        id = '222-wave',
        label = '22.2 · WAVE 顺序',
        hint = 'WAVE 24 槽：顶部 12–18，底部 22–24',
        map = 'fl-fr-fc-lfe-bl-br-flc-frc-bc-sl-sr-tc-tfl-tfc-tfr-tbl-tbc-tbr-lfe2-tsl-tsr-bfc-bfl-bfr',
    },
}

M.CHANNEL_MAP_BY_ID = {}
for _, profile in ipairs(M.CHANNEL_MAP_PROFILES) do
    local info = M.inspect_channel_map(profile.map)
    assert(info.valid, '无效的内置声道映射：' .. tostring(profile.id))
    profile.slots = info.slots
    profile.named_slots = info.named_slots
    profile.padding_slots = info.padding_slots
    profile.speakers = info.speakers
    profile.custom = false
    M.CHANNEL_MAP_BY_ID[profile.id] = profile
end

function M.channel_map_profile(id)
    return M.CHANNEL_MAP_BY_ID[id]
end

function M.channel_map_profile_for(text)
    local info = M.inspect_channel_map(text)
    if not info.valid then return nil end
    for _, profile in ipairs(M.CHANNEL_MAP_PROFILES) do
        if profile.map == info.map then
            return profile
        end
    end
    return nil
end

function M.custom_channel_map_profile(text)
    local info = M.inspect_channel_map(text)
    if not info.valid then
        return nil, info.error, info.code, info
    end
    return {
        id = 'custom',
        label = '自定义 · ' .. tostring(info.slots) .. ' 槽',
        hint = '有效 ' .. tostring(info.named_slots)
            .. ' · 静音 ' .. tostring(info.padding_slots),
        map = info.map,
        slots = info.slots,
        named_slots = info.named_slots,
        padding_slots = info.padding_slots,
        speakers = info.speakers,
        custom = true,
    }, nil, nil, info
end

return M
