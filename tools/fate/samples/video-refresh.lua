local test_observers, test_observe = {}, mp.observe_property
mp.observe_property = function(name, kind, fn)
    test_observers[name] = fn
    return test_observe(name,kind,fn)
end
local test_periodic, test_ticks = mp.add_periodic_timer, {}
mp.add_periodic_timer = function(seconds, fn, ...)
    local timer = test_periodic(seconds, fn, ...)
    test_ticks[timer] = fn
    return timer
end
-- 加载被测脚本
mp.add_periodic_timer = test_periodic
mp.observe_property = test_observe
mp.register_script_message('test-video-refresh',function()
    local name = mp.get_script_name()
    local thumb = name=='thumbfast'
    local prior, schedule = mp.get_property_native, mp.add_timeout
    local rows, work, queued, incoming = {}, 0
    local dims = thumb and calc_dimensions
    local function notify(key,value)
        if key=='video-params' then incoming=value end
        test_observers[key](key,value)
    end
    local function flush()
        if thumb then watch_changes()
        elseif queued then local callback=queued;queued=nil;callback() end
    end
    if thumb then
        calc_dimensions=function() work=work+1;return dims() end
        notify('video-out-params',{dw=640,dh=360,par=1})
    else
        mp.add_timeout=function(delay,fn)
            if delay==0 then queued=fn;return end
            return schedule(delay,fn)
        end
        mp.get_property_native=function(key,...)
            if key=='video-params' then work=work+1;return incoming end
            return prior(key,...)
        end
    end
    local function frame(i,full)
        return {w=640,h=360,par=1,rotate=0,gamma='pq',colormatrix='dolbyvision',
            colorlevels=full and 'full' or 'limited',['max-pq-y']=.6+i*.0001}
    end
    notify('video-params',frame(0));flush()
    work=0
    for i=1,240 do
        notify('video-params',frame(i))
        if thumb then notify('video-out-params',{dw=640,dh=360,par=1,['max-pq-y']=.6+i*.0001}) end
        flush()
    end
    rows[1]=name..' frames=240 updates='..work
    if thumb then
        notify('video-params',frame(0,true));flush()
        rows[2]='full-dv disabled='..tostring(disabled)
        notify('video-params',frame(0));flush()
        notify('video-rotate',90);flush()
        rows[3]='limited enabled='..tostring(not disabled)..' rotation='..tostring(last_rotate)
        local w=effective_w
        notify('video-out-params',{dw=360,dh=640,par=1});flush()
        rows[4]='resize='..tostring(w~=effective_w)
        -- 在一次回调内重放三次连续移动，只允许首个位置与最后位置触发定位。
        local saved_run, saved_time, fast = run, last_seek_time, allow_fast_seek
        for j, duration in ipairs({8, 30, 120}) do
            local requests = {}
            run = function(command) requests[#requests + 1] = command end
            notify('duration', duration)
            seek_timer:kill()
            for _, position in ipairs({1, 3, 6}) do
                last_seek_time = position
                request_seek()
            end
            for _ = 1, 6 do
                if seek_timer:is_enabled() then test_ticks[seek_timer]() end
            end
            rows[4+j] = ('duration=%d timer=%s %s'):format(
                duration, tostring(seek_timer:is_enabled()), table.concat(requests, '|'))
        end
        seek_timer:kill()
        run, last_seek_time, allow_fast_seek = saved_run, saved_time, fast
        -- 在隔离配置内用实际 BGRA 文件重放占用。关闭读句柄前不得报告已交付或丢弃新图。
        local old_path, original_move, attempts = options.thumbnail, move_file, 0
        options.thumbnail = mp.command_native({'expand-path', '~~/preview-lock'})
        assert(not spawned and not mp.utils.file_info(options.thumbnail .. '.bgra'))
        local function write_frame(path, byte, size)
            local file = assert(io.open(path, 'wb'))
            assert(file:write(string.rep(byte, size)))
            assert(file:close())
        end
        local function read_frame()
            local file = assert(io.open(options.thumbnail .. '.bgra', 'rb'))
            local result = file:read('*a')
            assert(file:close())
            return result
        end
        move_file = function(...)
            attempts = attempts + 1
            return original_move(...)
        end
        for _ = 1, 120 do assert(not check_new_thumb()) end
        move_file = original_move
        local bytes = effective_w * effective_h * 4
        assert(bytes > 0)
        local rw, rh, lw, lh = real_w, real_h, last_real_w, last_real_h
        last_real_w, last_real_h = real_res(effective_w, effective_h, bytes)
        local path = options.thumbnail .. '.bgra'
        write_frame(path, 'A', bytes)
        -- 普通 Lua 读句柄可能允许删除。明确只共享读取，和 Windows 读者的占用条件一致。
        local ffi = require 'ffi'
        if not winapi.ffi then
            ffi.cdef[[
                void* __stdcall CreateFileW(const wchar_t*, unsigned long, unsigned long, void*, unsigned long, unsigned long, void*);
                bool __stdcall CloseHandle(void*);
                int __stdcall MultiByteToWideChar(unsigned int, unsigned long, const char*, int, wchar_t*, int);
            ]]
        end
        local wide = ffi.new('wchar_t[?]', #path + 1)
        assert(ffi.C.MultiByteToWideChar(65001, 8, path, -1, wide, #path + 1) > 0)
        local function hold()
            local handle = ffi.C.CreateFileW(wide, 0x80000000, 1, nil, 3, 0, nil)
            assert(handle ~= ffi.cast('void*', -1))
            return handle
        end
        local held = hold()
        write_frame(options.thumbnail, 'B', bytes)
        local premature = check_new_thumb()
        local retry = check_new_thumb()
        assert(ffi.C.CloseHandle(held))
        local delivered = check_new_thumb()
        local intact = read_frame() == string.rep('B', bytes)
        write_frame(options.thumbnail, 'C', 7)
        local incomplete = check_new_thumb()
        local kept = read_frame() == string.rep('B', bytes)
        -- 连续拖动期间读者仍持有旧图，释放时只交付最新完整位置。
        held = hold()
        write_frame(options.thumbnail, 'D', bytes)
        local blocked = not check_new_thumb()
        write_frame(options.thumbnail, 'E', bytes)
        blocked = not check_new_thumb() and blocked
        assert(ffi.C.CloseHandle(held))
        local latest = check_new_thumb() and blocked and read_frame() == string.rep('E', bytes)
        rows[#rows+1] = ('idle=120 moves=%d locked=%s retry=%s delivered=%s intact=%s truncated=%s kept=%s latest=%s')
            :format(attempts, tostring(premature), tostring(retry), tostring(delivered), tostring(intact),
                tostring(incomplete), tostring(kept), tostring(latest))
        -- 旧图尚未解锁，新到的截断文件不能挤掉上一张已经验证过的完整图。
        held = hold()
        write_frame(options.thumbnail, 'F', bytes)
        local queued = not check_new_thumb()
        write_frame(options.thumbnail, 'G', 7)
        queued = not check_new_thumb() and queued
        local old_kept = read_frame() == string.rep('E', bytes)
        assert(ffi.C.CloseHandle(held))
        local recovered = check_new_thumb() and read_frame() == string.rep('F', bytes)
        -- 文件大小正好是两帧时也不能把它当成一帧，误判为两倍的长边。
        write_frame(options.thumbnail, 'H', bytes * 2)
        local oversized = check_new_thumb()
        local preserved = read_frame() == string.rep('F', bytes)
        rows[#rows+1] = ('queued=%s held=%s recovered=%s oversized=%s preserved=%s')
            :format(tostring(queued), tostring(old_kept), tostring(recovered), tostring(oversized), tostring(preserved))
        -- 输出固定为已经补齐行列的 BGRA。少一行和多一行都能被旧的尺寸猜测容忍。
        local stride = effective_w * 4
        write_frame(options.thumbnail, 'I', bytes - stride)
        local short = check_new_thumb()
        write_frame(options.thumbnail, 'J', bytes + stride)
        local extra = check_new_thumb()
        rows[#rows+1] = ('one-row-short=%s one-row-extra=%s intact=%s')
            :format(tostring(short), tostring(extra), tostring(read_frame() == string.rep('F', bytes)))
        remove_thumbnail_files()
        options.thumbnail = old_path
        real_w, real_h, last_real_w, last_real_h = rw, rh, lw, lh
        notify('video-rotate',prior('video-rotate'))
        notify('video-out-params',prior('video-out-params'))
    else
        work=0
        local stereo=frame(0)
        stereo['stereo-in']='sbs2l'
        notify('video-params',stereo);flush()
        rows[2]='stereo='..tostring(prior('user-data/mvc-3d/state/is_3d'))..' updates='..work
        notify('video-params',nil);flush()
        rows[3]='detached='..tostring(not prior('user-data/mvc-3d/state/is_3d'))
    end
    mp.get_property_native,mp.add_timeout=prior,schedule
    if thumb then calc_dimensions=dims end
    notify('video-params',prior('video-params'));flush()
    mp.set_property_native('user-data/video-refresh-'..name,rows)
end)
