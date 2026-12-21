-- 网络音频换轨后的有界恢复。
--
-- mpv 在网络流前段切换 aid 时，解复用器偶发把本次读取当成提前 EOF，
-- 随后自动跳到下一集。本模块只在满足“网络源、完整播放、仍在前段”时
-- 为当前条目安排一次原位置重开；第二次失败立即停止并阻止自动跳集。
-- 不把 URL、请求头或认证选项写入磁盘，状态只保存在当前 Lua 会话。

local M = {}

function M.new(mp, msg)
    local id, loaded, armed, ending, pending, retry, start_owner
    local watching, observe_retry_position
    local last_phase = ''

    local auth = {
        'http-header-fields', 'user-agent', 'referrer', 'cookies', 'cookies-file',
        'http-proxy', 'tls-verify', 'tls-ca-file', 'tls-cert-file', 'tls-key-file',
        'force-media-title',
    }

    local function publish(phase)
        if phase == last_phase and phase ~= 'armed' then return end
        last_phase = phase
        mp.set_property_native('user-data/audio-switch-guard', {
            phase = phase,
            armed = armed ~= nil,
            retrying = retry ~= nil,
            retried = armed ~= nil and armed.retried == true,
            retry_count = retry and 1 or 0,
        })
    end

    local function number(value)
        return type(value) == 'number' and value == value and value >= 0 and value < 1e15
            and value or nil
    end

    local function duration_now()
        local value = number(mp.get_property_native('duration'))
        return value and value > 0 and value or nil
    end

    local function same(a, b)
        return a ~= nil and b ~= nil and tostring(a) == tostring(b)
    end

    local function copy(value)
        if type(value) ~= 'table' then return value end
        local out = {}
        for key, item in pairs(value) do out[key] = copy(item) end
        return out
    end

    local function get(key)
        return mp.get_property_native(key)
    end

    local function local_path(path)
        if type(path) ~= 'string' or path == '' then return nil end
        if path:match('^[/\\][/\\]') then return false end
        local scheme = path:match('^([%a][%w+.-]*):')
        if not scheme or (#scheme == 1 and path:match('^%a:[/\\]')) then return true end
        if scheme:lower() == 'file' then
            local host = path:lower():match('^file://([^/]*)')
            local location = path:lower():match('^file://[^/]*(.*)$') or ''
            if location:gsub('%%5c', '\\'):gsub('%%2f', '/'):match('^[/\\][/\\]') then
                return false
            end
            return not host or host == '' or host:lower() == 'localhost'
        end
        return false
    end

    local function is_local_source()
        if get('demuxer-via-network') == true then return false end
        local a, b = local_path(get('path')), local_path(get('stream-open-filename'))
        return a ~= false and b ~= false and (a == true or b == true)
    end

    local function can_resync_audio_switch()
        return is_local_source()
    end

    local function is_network_source()
        if get('demuxer-via-network') == true then return true end
        for _, key in ipairs({ 'path', 'stream-open-filename' }) do
            local path = get(key)
            if type(path) == 'string' then
                if path:match('^[/\\][/\\]') then return true end
                local scheme = path:lower():match('^([%a][%w+.-]*):')
                if scheme and (
                    (' http https ftp ftps smb sftp dav davs webdav webdavs rtsp rtsps rtmp rtmps udp tcp tls mmsh mmst ')
                        :find(' ' .. scheme .. ' ', 1, true)
                    or (scheme == 'file' and local_path(path) == false)
                ) then
                    return true
                end
            end
        end
        return false
    end

    local function full_playback()
        return get('seekable') == true
            and mp.get_property('play-direction', 'forward') == 'forward'
            and mp.get_property_bool('options/rebase-start-time', true)
            and mp.get_property('options/end', 'none') == 'none'
            and mp.get_property('options/length', 'none') == 'none'
            and mp.get_property('options/frames', 'all') == 'all'
            and mp.get_property_number('ab-loop-a') == nil
            and mp.get_property_number('ab-loop-b') == nil
    end

    local function early(position, duration)
        return number(position) and number(duration) and duration > 0
            and position < duration - math.max(5, math.min(30, duration * 0.02))
    end

    local function entry_index(expected)
        local list = get('playlist') or {}
        for index, item in ipairs(list) do
            if same(item.id, expected) then return index - 1, item end
        end
    end

    local function still_current(expected)
        local index, item = entry_index(expected)
        return index ~= nil and same(id, expected)
            and get('playlist-current-pos') == index, index, item
    end

    local function restore_start()
        local owner = start_owner
        start_owner = nil
        if owner and same(id, owner.id)
            and tostring(get('options/start')) == tostring(owner.value) then
            mp.set_property_native('file-local-options/start', owner.before)
        end
    end

    local function clear_retry()
        if retry and retry.timer then retry.timer:kill() end
        if watching then mp.unobserve_property(observe_retry_position) watching = false end
        retry = nil
    end

    local function stop_failed()
        clear_retry()
        armed, ending, pending = nil, nil, nil
        restore_start()
        mp.commandv('stop', 'keep-playlist')
        msg.warn('网络音频换轨恢复失败，已阻止自动跳到下一集')
        mp.osd_message('切换音轨后网络读取失败，已阻止自动跳集。请从原目录重新打开本集。', 8)
        publish('failed')
    end

    local function complete_if_ready()
        if not retry or not retry.loaded or not retry.restarted or not still_current(retry.id)
            or get('seeking') ~= false or get('eof-reached') == true then
            return
        end
        local position = number(get('time-pos'))
        local was_ready = retry.ready_at_target
        if position and math.abs(position - retry.position) <= 5 then
            retry.ready_at_target = true
        end
        if position and retry.ready_at_target
            and (was_ready or get('pause') == true or position >= retry.position + 0.25) then
            local completed = retry
            restore_start()
            clear_retry()
            completed.retried = true
            armed = completed
            msg.info('网络音频换轨已自动恢复')
            mp.osd_message('换轨后的网络读取已恢复', 2)
            publish('completed')
        end
    end

    local function snapshot_options(target)
        target.options = {}
        for _, key in ipairs(auth) do
            local value = get('options/' .. key)
            if value ~= nil then target.options[key] = copy(value) end
        end
        for _, key in ipairs({ 'aid', 'sid', 'pause', 'speed' }) do
            local value = get(key)
            if value ~= nil then target.options[key] = copy(value) end
        end
    end

    local function arm(aid)
        local previous = armed
        armed = nil
        if retry or not loaded or not still_current(id) or not is_network_source()
            or not full_playback() then
            return
        end
        if previous and (not same(previous.id, id)
            or mp.get_time() - previous.started > previous.window) then
            previous = nil
        end
        local position = number(get('time-pos')) or (previous and previous.position)
        local duration = duration_now() or (previous and previous.duration)
        if not early(position, duration) then return end
        local timeout = number(get('options/network-timeout')) or 10
        armed = {
            id = id,
            position = position,
            duration = duration,
            started = mp.get_time(),
            aid = aid,
            window = math.max(15, math.min(120, timeout + 5)),
        }
        last_phase = ''
        publish('armed')
    end

    mp.register_event('start-file', function(event)
        id, loaded, armed, ending, pending = event.playlist_entry_id, false, nil, nil, nil
        if retry and not same(retry.id, id) then clear_retry() end
        if retry then retry.loaded, retry.restarted, retry.ready_at_target = false, false, false end
        start_owner = nil
        last_phase = ''
        publish(retry and 'retrying' or 'idle')
    end)

    observe_retry_position = function()
        complete_if_ready()
    end

    mp.register_event('file-loaded', function()
        loaded = true
        if retry and same(retry.id, id) then retry.loaded = true end
    end)

    mp.register_event('playback-restart', function()
        if retry and same(retry.id, id) then retry.restarted = true end
        complete_if_ready()
    end)

    mp.add_hook('on_unload', 1, function()
        ending = nil
        local current = still_current(id)
        local position = number(get('time-pos'))
        if current and retry and same(retry.id, id) then
            if not retry.loaded or early(position or retry.position, duration_now() or retry.duration) then
                ending = { id = id, failed = true }
            end
        elseif current and armed and mp.get_time() - armed.started <= armed.window
            and full_playback() and is_network_source()
            and early(position or armed.position, duration_now() or armed.duration) then
            if armed.retried then
                ending = { id = id, failed = true }
            else
                ending = armed
                ending.position = position or armed.position
                snapshot_options(ending)
            end
        end
        loaded, armed = false, nil
        restore_start()
    end)

    mp.register_event('end-file', function(event)
        if ending and same(event.playlist_entry_id, ending.id)
            and (event.reason == 'eof' or event.reason == 'error') then
            pending = ending
        else
            pending = nil
            clear_retry()
            publish('idle')
        end
        ending = nil
    end)

    -- 在核心选择下一播放列表条目之前拦截，只允许恢复同一集一次。
    mp.add_hook('on_after_end_file', 1, function()
        local target = pending
        pending = nil
        if not target then return end
        local current, index = still_current(target.id)
        if not current then
            clear_retry()
            publish('idle')
            return
        end
        if target.failed then
            stop_failed()
            return
        end
        clear_retry()
        retry = target
        watching = true
        mp.observe_property('time-pos', 'native', observe_retry_position)
        retry.timer = mp.add_timeout(target.window, function()
            if retry == target and still_current(target.id) then stop_failed() end
        end)
        msg.warn('切换音轨后出现提前网络 EOF，正在恢复当前条目一次')
        mp.osd_message('切换音轨后网络读取中断，正在恢复本集…', 3)
        publish('retrying')
        mp.commandv('playlist-play-index', tostring(index))
    end)

    mp.add_hook('on_load', 1, function()
        if not retry or not still_current(retry.id) then return end
        for key, value in pairs(retry.options or {}) do
            mp.set_property_native('file-local-options/' .. key, copy(value))
        end
    end)

    mp.add_hook('on_load', 99, function()
        if not retry or not still_current(retry.id) then return end
        local value = tostring(retry.position)
        local before = get('options/start')
        mp.set_property_native('file-local-options/start', value)
        start_owner = { id = id, before = before, value = get('options/start') }
        if retry.aid ~= nil then
            mp.set_property_native('file-local-options/aid', retry.aid)
        end
    end)

    publish('idle')
    return {
        is_local_source = is_local_source,
        can_resync_audio_switch = can_resync_audio_switch,
        arm = arm,
        state = function()
            return { phase = last_phase, armed = armed ~= nil, retrying = retry ~= nil }
        end,
    }
end

return M
