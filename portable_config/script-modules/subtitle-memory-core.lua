--[[
  * 外部字幕来源身份与本地路径规范化的纯函数模块。
  * 不访问 mpv 全局状态，供同季记忆脚本与固定输入回归复用。
]]

local M = {}

local function trim(value)
    return tostring(value or ''):match('^%s*(.-)%s*$')
end

local function is_uri(value)
    return value:match('^[%a][%w%+%.%-]+://') ~= nil
end

function M.path_key(value)
    local path = tostring(value or ''):gsub('\\', '/')
    -- Windows 路径不区分大小写；统一小写不影响 UTF-8 中文文件名。
    if path:match('^%a:/') or path:match('^//') then return path:lower() end
    return path
end

function M.basename(value)
    return tostring(value or ''):match('([^/\\]+)$') or tostring(value or '')
end

function M.dirname(value)
    return tostring(value or ''):match('^(.*)[\\/][^\\/]+$')
end

local function collapse(path)
    local prefix, rest
    local drive = path:match('^(%a:)/')
    if drive then
        prefix, rest = drive:lower() .. '/', path:match('^%a:/(.*)$') or ''
    elseif path:sub(1, 2) == '//' then
        local server, share, tail = path:match('^//([^/]+)/([^/]+)/?(.*)$')
        if not server or not share then return nil end
        prefix, rest = '//' .. server:lower() .. '/' .. share:lower() .. '/', tail or ''
    elseif path:sub(1, 1) == '/' then
        prefix, rest = '/', path:sub(2)
    else
        prefix, rest = '', path
    end
    local parts = {}
    for part in rest:gmatch('[^/]+') do
        if part == '.' then
            -- 当前目录不进入规范路径。
        elseif part == '..' then
            if #parts == 0 then
                if prefix == '' then return nil end
            else
                parts[#parts] = nil
            end
        else
            parts[#parts + 1] = part
        end
    end
    local tail = table.concat(parts, '/')
    if prefix == '/' then return '/' .. tail end
    return prefix .. tail
end

function M.to_local(value, base)
    local path = trim(value):gsub('^"(.*)"$', '%1'):gsub('\\', '/')
    if path == '' then return nil end
    if path:lower():match('^file:///') then
        path = path:sub(9)
        if path:match('^%a:/') then
            -- file:///C:/... 已还原为 C:/...
        else
            path = '/' .. path
        end
    elseif is_uri(path) then
        return nil
    end
    if path:match('^/[%a]:/') then path = path:sub(2) end
    local absolute = path:match('^%a:/') or path:sub(1, 1) == '/' or path:sub(1, 2) == '//'
    if not absolute then
        base = trim(base):gsub('\\', '/')
        if base == '' then return nil end
        path = base:gsub('/+$', '') .. '/' .. path
    end
    path = collapse(path)
    if not path or path:match('^//[%?%.]/') then return nil end
    return path
end

function M.same_local(first, second, base)
    local a = M.to_local(first, base)
    local b = M.to_local(second, base)
    return a ~= nil and b ~= nil and M.path_key(a) == M.path_key(b)
end

function M.local_reference(media_path, subtitle_path, base)
    local media = M.to_local(media_path, base)
    local subtitle = M.to_local(subtitle_path, base)
    if not subtitle then return nil end
    local ref = {
        kind = 'local',
        path = subtitle,
        name = M.basename(subtitle),
    }
    if media then
        local directory = M.dirname(media)
        if directory then
            local prefix = M.path_key(directory) .. '/'
            local key = M.path_key(subtitle)
            if key:sub(1, #prefix) == prefix then
                ref.relative = subtitle:sub(#directory + 2)
            end
        end
    end
    return ref
end

function M.remote_reference(value)
    local raw = trim(value):gsub('^"(.*)"$', '%1')
    if raw == '' or not is_uri(raw) then return nil end
    return {
        kind = 'remote',
        uri = raw,
        name = M.basename(raw),
    }
end

function M.source_reference(media_path, value, base)
    local local_ref = M.local_reference(media_path, value, base)
    if local_ref then return local_ref end
    return M.remote_reference(value)
end

function M.resolve_reference(media_path, reference, base)
    if type(reference) ~= 'table' or reference.kind ~= 'local' then return nil end
    local media = M.to_local(media_path, base)
    local directory = media and M.dirname(media) or base
    if type(reference.relative) == 'string' and reference.relative ~= '' and directory then
        local resolved = M.to_local(reference.relative, directory)
        if resolved then return resolved end
    end
    if type(reference.path) == 'string' and reference.path ~= '' then
        return M.to_local(reference.path, directory)
    end
    return nil
end

function M.same_reference(first, second, base)
    if type(first) ~= 'table' or type(second) ~= 'table' then return false end
    if first.kind ~= second.kind then return false end
    if first.kind == 'local' then
        local a = first.path or first.relative
        local b = second.path or second.relative
        return a ~= nil and b ~= nil and M.same_local(a, b, base)
    end
    if first.kind == 'remote' then
        return first.uri ~= nil and first.uri == second.uri
    end
    return false
end

return M
