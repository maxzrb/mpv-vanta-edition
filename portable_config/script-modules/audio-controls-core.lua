-- 响度预设、设置规范化和菜单模型的纯函数。
local M = {}

M.LOUDNESS = {
    { id = 'off',      label = '关闭',           hint = '不添加响度滤镜' },
    { id = 'dialogue', label = '动态均衡',       hint = 'dynaudnorm：适合对白与夜间观看' },
    { id = 'r128',     label = 'R128 -16 LUFS',  hint = 'loudnorm：按广播响度目标动态归一' },
}

local LOUD_NAME, LOUD_GRAPH = {}, {}
for _, item in ipairs(M.LOUDNESS) do LOUD_NAME[item.id] = item.label end
LOUD_GRAPH.dialogue = 'dynaudnorm=f=500:g=31:p=0.5:m=5:r=0.9'
LOUD_GRAPH.r128 = 'loudnorm=I=-16:TP=-1.5:LRA=11'
M.LOUDNESS_NAME = LOUD_NAME
M.LOUDNESS_ORDER = { 'off', 'dialogue', 'r128' }
local UPMIX_VALID = { off = true, tv = true, film = true, music = true }

function M.normalize(settings)
    settings = type(settings) == 'table' and settings or {}
    local upmix = tostring(settings.upmix or 'off'):lower()
    local loudness = tostring(settings.loudness or 'off'):lower()
    return {
        upmix = UPMIX_VALID[upmix] and upmix or 'off',
        loudness = LOUD_GRAPH[loudness] and loudness or 'off',
    }
end

function M.loudness_graph(id)
    return LOUD_GRAPH[id]
end

function M.next_loudness(id)
    for index, item in ipairs(M.LOUDNESS_ORDER) do
        if item == id then return M.LOUDNESS_ORDER[index % #M.LOUDNESS_ORDER + 1] end
    end
    return 'dialogue'
end

-- 菜单只给状态与 script-message 值，可由任意界面渲染；不依赖特定 OSC。
function M.menu(settings, ctx)
    settings = M.normalize(settings)
    ctx = type(ctx) == 'table' and ctx or {}
    local script = tostring(ctx.script or 'audio_controls')
    local function action(command, argument)
        local value = { 'script-message-to', script, command }
        if argument ~= nil then value[#value + 1] = tostring(argument) end
        return value
    end

    local upmix_group = {
        title = '立体声升混',
        hint = settings.upmix == 'off' and '关闭'
            or (ctx.upmix_active and '正在输出多声道' or '切到音箱空间渲染后生效'),
        icon = 'surround_sound',
        items = {},
    }
    for _, item in ipairs(ctx.upmix_schemes or {}) do
        upmix_group.items[#upmix_group.items + 1] = {
            title = item.label,
            hint = item.hint,
            active = settings.upmix == item.id,
            value = action('upmix', item.id),
        }
    end
    local loudness_group = {
        title = '响度预设',
        hint = ctx.loudness_active and '正在处理' or (ctx.passthrough and '直通接管中' or '未启用'),
        icon = 'graphic_eq',
        items = {},
    }
    for _, item in ipairs(ctx.loudness_modes or M.LOUDNESS) do
        loudness_group.items[#loudness_group.items + 1] = {
            title = item.label,
            hint = item.hint,
            active = settings.loudness == item.id,
            value = action('loudness', item.id),
        }
    end
    local items = {
        {
            title = '当前音轨',
            hint = (ctx.track or '未加载') .. ' · ' .. (ctx.mode_label or '自动解码')
                .. (ctx.passthrough and ' · 直通接管中' or ''),
            selectable = false,
            muted = true,
            separator = true,
        },
        upmix_group,
        loudness_group,
    }
    local slots = {}
    for index = 1, tonumber(ctx.channel_count or 0) do
        slots[#slots + 1] = {
            title = ctx.slot_labels and ctx.slot_labels[index] or ('第 ' .. index .. ' 路'),
            hint = ctx.test_slot == index and '正在播放' or nil,
            active = ctx.test_slot == index,
            value = action('speaker-test', index),
        }
    end
    if ctx.test_slot then
        slots[#slots + 1] = {
            title = '停止测试',
            icon = 'stop_circle',
            value = action('stop-test'),
            separator = true,
        }
    end
    items[#items + 1] = {
        title = '逐声道测试音',
        hint = #slots > 0 and '当前输出 ' .. tostring(ctx.channel_count) .. ' 路' or '没有活动音频',
        icon = 'volume_up',
        items = slots,
    }
    items[#items + 1] = {
        title = '换轨保护',
        hint = ctx.guard_label or '等待播放',
        selectable = false,
        muted = true,
    }
    return {
        type = 'audio_processing',
        title = '音频处理',
        keep_open = true,
        items = items,
    }
end

return M
