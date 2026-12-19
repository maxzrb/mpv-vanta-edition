-- 驱动换轨保护真实模块；固定输出用于与参考逐字比较。
local guard_module = dofile(arg[1])
local scenario = dofile(arg[2])

local function run_recover()
    local props, commands, emit, hook, advance = scenario.NewScenario()
    local guard = guard_module.new(props.mp, props.msg)
    emit('start-file', { playlist_entry_id = 'entry-1' })
    emit('file-loaded')
    emit('playback-restart')
    advance(1)
    guard.arm(2)
    props['time-pos'] = 2
    hook('on_unload')
    emit('end-file', { playlist_entry_id = 'entry-1', reason = 'eof' })
    hook('on_after_end_file')
    emit('start-file', { playlist_entry_id = 'entry-1' })
    hook('on_load')
    props['time-pos'] = 5
    emit('file-loaded')
    emit('playback-restart')
    return props, commands
end

local function run_fail()
    local props, commands, emit, hook, advance = scenario.NewScenario()
    local guard = guard_module.new(props.mp, props.msg)
    emit('start-file', { playlist_entry_id = 'entry-1' })
    emit('file-loaded')
    emit('playback-restart')
    advance(1)
    guard.arm(2)
    props['time-pos'] = 2
    hook('on_unload')
    emit('end-file', { playlist_entry_id = 'entry-1', reason = 'eof' })
    hook('on_after_end_file')
    emit('start-file', { playlist_entry_id = 'entry-1' })
    hook('on_load')
    props['time-pos'] = 2
    emit('file-loaded')
    hook('on_unload')
    emit('end-file', { playlist_entry_id = 'entry-1', reason = 'eof' })
    hook('on_after_end_file')
    return props, commands
end

local function has(commands, expected)
    for _, command in ipairs(commands) do if command == expected then return true end end
    return false
end

local recover_props, recover_commands = run_recover()
local fail_props, fail_commands = run_fail()
local recover_state = recover_props['user-data/audio-switch-guard'] or {}
local fail_state = fail_props['user-data/audio-switch-guard'] or {}

print('recover.command=' .. tostring(has(recover_commands, 'playlist-play-index:0')))
print('recover.phase=' .. tostring(recover_state.phase))
print('recover.retried=' .. tostring(recover_state.retried))
print('fail.command=' .. tostring(has(fail_commands, 'stop:keep-playlist')))
print('fail.phase=' .. tostring(fail_state.phase))
print('fail.stopped=' .. tostring(has(fail_commands, 'stop:keep-playlist')))
