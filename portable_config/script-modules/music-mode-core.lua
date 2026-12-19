-- 音乐模式纯逻辑：媒体判定、模式归一化和随机防重复队列。
local M = {}

local MODES = {
    off = '关闭',
    loop = '列表循环',
    single = '单曲循环',
    random = '随机循环',
}

local AUDIO_EXTENSIONS = {
    mp3 = true, flac = true, wav = true, wave = true, m4a = true,
    aac = true, ogg = true, oga = true, opus = true, ape = true,
    wv = true, wma = true, alac = true, aiff = true, aif = true,
    dsf = true, dff = true, mka = true, tak = true, tta = true,
    mid = true, midi = true,
}

M.modes = MODES
M.audio_extensions = AUDIO_EXTENSIONS

function M.normalize_mode(value, fallback)
    local mode = tostring(value or ''):lower():gsub('^%s+', ''):gsub('%s+$', '')
    if mode == 'background' then return 'loop' end
    if MODES[mode] then return mode end
    fallback = tostring(fallback or 'off'):lower()
    if MODES[fallback] then return fallback end
    return 'off'
end

function M.mode_label(mode)
    return MODES[M.normalize_mode(mode)] or MODES.off
end

function M.mode_detail(mode)
    mode = M.normalize_mode(mode)
    if mode == 'random' then return '随机防重复' end
    if mode == 'single' then return '单曲循环' end
    if mode == 'loop' then return '列表循环' end
    return '已关闭'
end

function M.path_extension(path)
    path = tostring(path or ''):gsub('[?#].*$', ''):lower()
    return path:match('%.([%w]+)$')
end

function M.is_audio_only(snapshot)
    snapshot = type(snapshot) == 'table' and snapshot or {}
    if snapshot.path == nil or snapshot.path == '' then return false end
    if snapshot.real_video == true then return false end
    local extension = M.path_extension(snapshot.path)
    if extension and AUDIO_EXTENSIONS[extension] then return true end
    return snapshot.has_audio == true
end

local function entry_key(item, pos)
    if item.id ~= nil and tostring(item.id) ~= '' then return tostring(item.id) end
    if item.filename ~= nil and tostring(item.filename) ~= '' then return tostring(item.filename) end
    return tostring(pos)
end

M.entry_key = entry_key

function M.audio_entries(playlist)
    local entries = {}
    for index, item in ipairs(playlist or {}) do
        local pos = index - 1
        if item.filename then
            local extension = M.path_extension(item.filename)
            if extension and AUDIO_EXTENSIONS[extension] then
                entries[#entries + 1] = {
                    pos = pos,
                    id = item.id,
                    filename = item.filename,
                    key = entry_key(item, pos),
                }
            end
        end
    end
    return entries
end

function M.playlist_signature(playlist)
    local parts = {}
    for index, item in ipairs(playlist or {}) do
        if item.filename then
            parts[#parts + 1] = tostring(index - 1) .. ':'
                .. tostring(item.id or '') .. ':'
                .. tostring(item.filename)
        end
    end
    return table.concat(parts, '\n')
end

function M.shuffle(list, random)
    random = random or math.random
    for index = #list, 2, -1 do
        local swap_index = math.floor(tonumber(random(index)) or index)
        if swap_index < 1 then swap_index = 1 end
        if swap_index > index then swap_index = index end
        list[index], list[swap_index] = list[swap_index], list[index]
    end
    return list
end

local Queue = {}
Queue.__index = Queue

function M.new_random_queue(random)
    return setmetatable({
        random = random or math.random,
        pending = {},
        played = {},
        signature = nil,
    }, Queue)
end

function Queue:remove_pending(key)
    for index = #self.pending, 1, -1 do
        if self.pending[index].key == key then
            table.remove(self.pending, index)
        end
    end
end

function Queue:mark_entry(entry)
    if not entry then return end
    self.played[entry.key] = true
    self:remove_pending(entry.key)
end

function Queue:current_entry(playlist, current_pos)
    local item = playlist and playlist[current_pos + 1]
    if not item or not item.filename then return nil end
    return {
        pos = current_pos,
        id = item.id,
        filename = item.filename,
        key = entry_key(item, current_pos),
    }
end

function Queue:mark_current(playlist, current_pos)
    self:mark_entry(self:current_entry(playlist, current_pos))
end

function Queue:ensure(playlist, current_pos)
    local signature = M.playlist_signature(playlist)
    if signature ~= self.signature then
        self.signature = signature
        self.pending = {}
        self.played = {}
        self:mark_current(playlist, current_pos)
    end
    if #self.pending > 0 then return end

    local entries = M.audio_entries(playlist)
    local candidates = {}
    for _, entry in ipairs(entries) do
        if entry.pos ~= current_pos and not self.played[entry.key] then
            candidates[#candidates + 1] = entry
        end
    end
    if #candidates == 0 and #entries > 1 then
        self.played = {}
        self:mark_current(playlist, current_pos)
        for _, entry in ipairs(entries) do
            if entry.pos ~= current_pos then candidates[#candidates + 1] = entry end
        end
    end
    M.shuffle(candidates, self.random)
    self.pending = candidates
end

function Queue:next(playlist, current_pos)
    self:mark_current(playlist, current_pos)
    self:ensure(playlist, current_pos)
    local selected = table.remove(self.pending, 1)
    if selected then
        self.played[selected.key] = true
    end
    return selected
end

function Queue:reset()
    self.pending = {}
    self.played = {}
    self.signature = nil
end

function Queue:snapshot()
    local pending = {}
    for index, entry in ipairs(self.pending) do
        pending[index] = entry.pos
    end
    local played = {}
    for key in pairs(self.played) do played[#played + 1] = key end
    table.sort(played)
    return {
        signature = self.signature or '',
        pending = pending,
        played = played,
    }
end

return M
