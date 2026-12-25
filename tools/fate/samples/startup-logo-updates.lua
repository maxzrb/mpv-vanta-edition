-- 在真实徽标脚本内部重放单徽标、双徽标和重新隐藏，核对每个透明度级别。
mp.register_script_message('test-logo-updates', function()
    assert(manifest and #levels == 6)
    cancel_display(true)
    local saved, counters = {}, {}
    local writes, removed, added, orphaned = 0, 0, 0, 0
    local live = {}
    local function record(key, value)
        if key:match('^user%-data/startup%-format%-logos/') then
            writes = writes + 1
            local name = key:match('[^/]+$')
            counters[name] = (counters[name] or 0) + 1
        end
    end
    for _, name in ipairs({'set_property', 'set_property_bool', 'set_property_native'}) do
        local original = mp[name]
        saved[name] = original
        mp[name] = function(key, value, ...)
            record(key, value)
            return original(key, value, ...)
        end
    end
    local command = mp.command_native
    mp.command_native = function(args, ...)
        local id = args[2]
        if args[1] == 'overlay-add' then
            live[id] = true
            added = added + 1
        elseif args[1] == 'overlay-remove' then
            if not live[id] then orphaned = orphaned + 1 end
            live[id] = nil
            removed = removed + 1
        end
        return command(args, ...)
    end
    for _, pair in ipairs({{video='hdr10'}, {video='hlg', audio='flac'}}) do
        state.current = pair
        publish_state()
        for i = 1, #levels do assert(render_level(i)) end
        for i = #levels - 1, 1, -1 do assert(render_level(i)) end
        cancel_display(true)
        cancel_display(true)
    end
    mp.command_native = command
    for name, fn in pairs(saved) do mp[name] = fn end
    assert(not next(live))
    mp.set_property_native('user-data/logo-updates-test', {
        ('layers add=%d remove=%d empty=%d'):format(added, removed, orphaned),
        ('writes total=%d settings=%d video=%d audio=%d visible=%d'):format(
            writes, counters.settings or 0, counters.video or 0, counters.audio or 0, counters.visible or 0),
    })
end)
