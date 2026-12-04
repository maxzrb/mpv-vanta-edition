-- Qwen 本地语音字幕，按播放器选择的音轨识别。
local mp = require 'mp'
local utils = require 'mp.utils'
local options = require 'mp.options'
local o = {threads='auto', output_path='source', pack='cpu-gpu', device='auto', preset='speech', window=6, step=4}
options.read_options(o, 'sub_qwen')
if o.threads=='1' then o.threads='auto' end
local function expand(path) return mp.command_native({'expand-path', path}) end
local function player_dir()
    local ffi = require 'ffi'
    ffi.cdef[[unsigned long __stdcall GetModuleFileNameW(void*, wchar_t*, unsigned long);
        int __stdcall WideCharToMultiByte(unsigned int, unsigned long, const wchar_t*, int, char*, int, const char*, int*);]]
    local win = ffi.load('kernel32')
    local wide = ffi.new('wchar_t[32768]')
    local size = win.GetModuleFileNameW(nil, wide, 32768)
    local text = ffi.new('char[?]', size*4+1)
    local bytes = win.WideCharToMultiByte(65001, 0, wide, size, text, size*4, nil, nil)
    return utils.split_path(ffi.string(text, bytes))
end
local root = player_dir()
local task, serial = nil, 0
local labels = {pack={['cpu-gpu']='CPU＋GPU', npu='NPU'}, device={auto='自动',cpu='CPU',nvidia='NVIDIA',amd='AMD',intel='Intel 显卡',npu='Intel NPU'},
    preset={speech='按语音断句',economy='省资源',balanced='均衡',long='长句',quick='低延迟',custom='自定义'},
    threads={auto='自动',['2']='2',['4']='4',['6']='6',['8']='8（仅大核）',['12']='12（仅大核）'}}
local last = '尚未运行'
local function state()
    for k in pairs(labels) do mp.set_property('user-data/sub-qwen/'..k, tostring(o[k])) end
    mp.set_property('user-data/sub-qwen/actual',last)
end
local function settings()
    mp.osd_message(('Qwen 语音字幕\n推理包　%s　　设备　%s\n节奏　%s　　线程　%s\n最近推理　%s'):format(labels.pack[o.pack] or o.pack,labels.device[o.device] or o.device,labels.preset[o.preset] or o.preset,o.threads,last),6)
end
local function save(changes)
    local path = expand('~~/script-opts/sub_qwen.conf')
    local f = io.open(path,'rb'); local text = f and f:read('*a') or ''; if f then f:close() end
    for k,v in pairs(changes) do
        local n; text,n = ('\n'..text):gsub('(\n%s*'..k..'%s*=)[^\r\n]*',function(prefix) return prefix..v end)
        text=text:sub(2); if n==0 then text=text..'\n'..k..'='..v..'\n' end
    end
    local tmp=path..'.'..mp.get_property('pid')..'.tmp'
    f=io.open(tmp,'wb')
    if not f then mp.osd_message('无法保存字幕设置'); return end
    local written=f:write(text); local closed=f:close()
    local ffi=require 'ffi'; ffi.cdef[[int __stdcall MoveFileExW(const wchar_t*,const wchar_t*,unsigned long); int __stdcall MultiByteToWideChar(unsigned int,unsigned long,const char*,int,wchar_t*,int);]]
    local win=ffi.load('kernel32')
    local function wide(s) local b=ffi.new('wchar_t[?]',#s+1); win.MultiByteToWideChar(65001,0,s,-1,b,#s+1); return b end
    if not written or not closed or win.MoveFileExW(wide(tmp),wide(path),1)==0 then os.remove(tmp); mp.osd_message('无法保存字幕设置'); return end
    for k,v in pairs(changes) do o[k]=type(o[k])=='number' and tonumber(v) or v end
    state()
    return true
end

local function choose(key,value)
    if not (labels[key] and labels[key][value]) then return end
    if key=='preset' and value=='custom' then
        require('mp.input').get({prompt='Qwen 自定义节奏（窗口秒数 步长秒数）', default_text=('%g %g'):format(o.window,o.step),
            submit=function(line)
                local a,b=line:match('^%s*(%S+)%s+(%S+)%s*$')
                local window,step=tonumber(a),tonumber(b)
                if not (step and window and step>=0.5 and step<=window and window<=30) then
                    mp.osd_message('请输入 0.5 ≤ 步长 ≤ 窗口 ≤ 30（秒）',4); return
                end
                if save({preset='custom',window=tostring(window),step=tostring(step)}) then settings() end
            end})
        return
    end
    local changes = {[key]=value}
    if key == 'device' and value == 'npu' then changes.pack='npu'
    elseif key == 'device' and value ~= 'auto' and value ~= 'cpu' then changes.pack='cpu-gpu'
    elseif key == 'pack' then changes.device='auto' end
    if save(changes) then mp.osd_message(labels[key][value]..(task and ' · 下次识别生效' or ''),2) end
end
state()

local function same_path(a,b)
    return a and a:gsub('\\','/'):lower()==b:gsub('\\','/'):lower()
end
local pending_final
local function live_selected(job)
    local sub=mp.get_property_native('current-tracks/sub')
    return sub and same_path(sub['external-filename'],job.stage)
end
local function on_screen(job)
    return live_selected(job) and mp.get_property_bool('sub-visibility',true)
        and mp.get_property('sub-text','')~=''
end
-- 记住本次挂载已经覆盖到的片中时刻。后面的字幕可以继续写入文件。
local function loaded_until(path, size)
    local f=io.open(path,'rb'); if not f then return end
    f:seek('set',math.max(0,size-8192))
    local tail=f:read(8192) or ''; f:close()
    local end_time
    for h,m,s,ms in tail:gmatch('%-%-> (%d+):(%d+):(%d+),(%d+)') do
        end_time=h*3600+m*60+s+ms/1000
    end
    return end_time
end
local function detach(job)
    job.timer:kill()
    for _, sub in ipairs(mp.get_property_native('track-list', {})) do
        if sub.type == 'sub' and same_path(sub['external-filename'], job.stage) then
            mp.commandv('sub-remove', sub.id)
        end
    end
end

local function actual(job)
    local f=io.open(job.status,'rb'); if not f then return end
    local text=f:read('*a'); f:close()
    if text~='' and text~=last then last=text; state(); mp.msg.info('实际推理设备：'..text) end
end

local function drop_pending()
    if pending_final then
        detach(pending_final)
        if pending_final.stage~=pending_final.path then os.remove(pending_final.stage) end
        pending_final=nil
    end
end

local function stop_worker()
    drop_pending()
    if not task then return end
    local old = task
    task = nil
    last='已取消'; state()
    detach(old)
    mp.abort_async_command(old.request)
end

local follow, follow_timer, selected_aid, completed_path
local function clear_completed()
    if not completed_path then return end
    for _,sub in ipairs(mp.get_property_native('track-list',{})) do
        if sub.type=='sub' and same_path(sub['external-filename'],completed_path) then mp.commandv('sub-remove',sub.id) end
    end
    completed_path=nil
end
local function cancel()
    follow=false; selected_aid=nil
    if follow_timer then follow_timer:kill(); follow_timer=nil end
    stop_worker()
end

local function begin()
    local track = mp.get_property_native('current-tracks/audio')
    if not track then return end
    local media = mp.get_property('path')
    local source = track['external-filename'] or mp.get_property('stream-open-filename', media)
    if not media or not source then return end
    drop_pending()
    local dir, name = utils.split_path(media)
    local remote = media:find('://', 1, true)
    local temp = os.getenv('TEMP') or expand('~~/cache')
    if remote then name = 'stream'; dir = temp end
    if o.output_path ~= 'source' then dir = expand(o.output_path) end
    if dir == '' then dir = mp.get_property('working-directory') end
    local stem = name:gsub('%.[^.]+$', '') .. '.qwen.a' .. track.id
    serial = serial + 1
    local suffix = ('-%s-%d-%.0f.part.srt'):format(mp.get_property('pid'), serial, mp.get_time()*1e6)
    local stage = utils.join_path(temp, 'vanta-qwen' .. suffix)
    local python, worker = utils.join_path(root,'python.exe'), utils.join_path(root,'Qwen-ASR/transcribe.py')
    local bundled=utils.join_path(root,'Qwen-ASR/runtime/python.exe')
    if utils.file_info(bundled) then python=bundled end
    if not utils.file_info(worker) or not utils.file_info(python) then
        mp.osd_message('请安装 03 Qwen 语音字幕包', 4); return
    end
    local index = track['ff-index']
    local stream = index and index >= 0 and ('0:' .. index) or '0:a:0'
    local offset=0
    if mp.get_property_bool('seekable',false) then offset=math.max(0,mp.get_property_number('time-pos',0)-2) end
    selected_aid=track.id
    local job = {stage=stage, status=stage..'.device', size=0, offset=offset}
    task = job
    last='正在加载'; state()
    -- 首次立即挂载；已有字幕快读完时，合并在对白间隙刷新。
    job.timer = mp.add_periodic_timer(o.preset=='quick' and 0.4 or 1, function()
        if mp.get_property_number('current-tracks/audio/id')~=track.id then return end
        actual(job)
        local info = utils.file_info(stage)
        if not info or info.size <= job.size then return end
        if job.size == 0 then
            mp.commandv('sub-add', stage, 'select', 'Qwen 语音字幕')
            mp.set_property_bool('sub-visibility', true)
        else
            if on_screen(job) then return end
            local pos=mp.get_property_number('time-pos',0)
            local delay=mp.get_property_number('sub-delay',0)
            if job.until_pts and pos-delay < job.until_pts-4 and mp.get_property_number('sub-speed',1)==1 then return end
            for _, sub in ipairs(mp.get_property_native('track-list', {})) do
                if sub.type == 'sub' and same_path(sub['external-filename'],stage) then mp.commandv('sub-reload', sub.id) end
            end
        end
        job.size = info.size
        job.until_pts=loaded_until(stage,info.size)
    end)
    mp.osd_message('正在识别当前音轨，再按 Alt+F 取消', 3)
    -- on_unload 统一取消；避免核心先结束子进程而被回调误判为启动失败。
    job.request = mp.command_native_async({name='subprocess', playback_only=false, capture_stderr=true,
        args={python, '-B', '-X', 'utf8', worker, '--threads', o.threads, '--offset', tostring(offset),
              '--pack',o.pack,'--device',o.device,'--preset',o.preset,'--window',tostring(o.window),'--step',tostring(o.step),
              '--stream', stream, '--stage', stage, '--status',job.status,'--', source}}, function(ok,result,err)
        if task ~= job or mp.get_property_number('current-tracks/audio/id')~=track.id then
            if task==job then detach(job); task=nil end
            os.remove(stage); os.remove(stage..'.full'); os.remove(job.status); return
        end
        actual(job); os.remove(job.status)
        task = nil
        job.timer:kill()
        if not ok or not result or result.status ~= 0 then
            detach(job)
            os.remove(stage)
            os.remove(stage..'.full')
            local silent = result and result.status == 2
            if not silent then mp.msg.error((result and result.stderr) or err or '识别失败') end
            local why = ((result and result.stderr) or err or ''):match('([^\r\n]+)[\r\n]*$') or '无法启动识别'
            last=silent and '当前音轨未检测到语音' or why; state()
            mp.osd_message(silent and '这条音轨未检测到语音' or why, 4)
            return
        end
        if offset>0 then stage=stage..'.full' end
        -- Windows 的 rename 不覆盖已有字幕；跨盘时由同目录临时文件完成发布。
        local function publish(folder)
            local path = utils.join_path(folder, stem .. '.srt')
            local n = 1
            while utils.file_info(path) do
                n = n + 1; path = utils.join_path(folder, stem .. '.' .. n .. '.srt')
            end
            if os.rename(stage, path) then return path end
            local staging = path .. suffix
            local src = io.open(stage, 'rb')
            local dst = src and io.open(staging, 'wb')
            if not dst then if src then src:close() end; return end
            local written = dst:write(src:read('*a')); src:close()
            local closed = dst:close()
            if written and closed and os.rename(staging, path) then os.remove(stage); return path end
            os.remove(staging)
        end
        local path = publish(dir) or publish(temp) or stage
        job.path=path
        pending_final=job
        local function finish()
            if mp.get_property_number('current-tracks/audio/id')~=track.id then drop_pending(); return end
            if on_screen(job) then return end
            local select=job.size==0 or live_selected(job)
            if path~=job.stage or job.size==0 then
                mp.commandv('sub-add',path,select and 'select' or 'auto','Qwen 语音字幕')
                drop_pending()
            else
                job.timer:kill(); pending_final=nil
                for _,sub in ipairs(mp.get_property_native('track-list',{})) do
                    if same_path(sub['external-filename'],path) then mp.commandv('sub-reload',sub.id); break end
                end
            end
            if job.size==0 then mp.set_property_bool('sub-visibility',true) end
            completed_path=path
            mp.msg.info('已加载 Qwen 字幕：'..path)
        end
        job.timer=mp.add_periodic_timer(0.1,finish)
        finish()
    end)
end

-- 切轨后立即撤下旧字幕。等待音轨和拖动位置稳定，再为最终选择启动一次识别。
local function schedule_follow()
    if follow_timer then follow_timer:kill() end
    follow_timer=mp.add_timeout(.3,function()
        follow_timer=nil
        if not follow then return end
        if mp.get_property_bool('seeking',false) then schedule_follow(); return end
        local aid=mp.get_property_number('current-tracks/audio/id')
        if not aid then return end
        if aid~=selected_aid then stop_worker(); clear_completed(); selected_aid=nil end
        if not selected_aid then begin(); return end
        if not task then return end
        local pos=mp.get_property_number('time-pos',0)
        local info=utils.file_info(task.stage)
        local covered=info and loaded_until(task.stage,info.size) or task.offset
        if pos>=task.offset and pos<=math.max(task.offset+6,covered or 0)+1 then return end
        stop_worker(); begin()
    end)
end

mp.observe_property('current-tracks/audio/id','number',function(_,aid)
    if not follow or aid==selected_aid then return end
    stop_worker(); clear_completed(); selected_aid=nil
    schedule_follow()
end)
mp.register_event('seek',function() if follow and (task or follow_timer) then schedule_follow() end end)
mp.add_hook('on_unload', 50, function() cancel(); completed_path=nil end)
mp.register_event('shutdown',cancel)
mp.register_script_message('generate',function()
    if task or follow_timer then cancel(); mp.osd_message('已取消语音识别'); return end
    if not mp.get_property_number('current-tracks/audio/id') then mp.osd_message('请先选择要识别的音轨'); return end
    clear_completed(); follow=true; begin()
end)
mp.register_script_message('choose', choose)
mp.register_script_message('settings', settings)
