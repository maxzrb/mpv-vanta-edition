-- 延用视界的槽位顺序，音轨、直通和光盘菜单变化时只重建本脚本的滤镜。
local mp=require 'mp'
local utils=require 'mp.utils'
local msg=require 'mp.msg'
local function expand(path) return mp.command_native({'expand-path',path}) end
local store=dofile(mp.find_config_file('script-modules/safe-file.lua') or expand('~~/script-modules/safe-file.lua'))
local chain_core=dofile(mp.find_config_file('script-modules/audio-chain-core.lua') or expand('~~/script-modules/audio-chain-core.lua'))
local path=expand('~~/files/vst3.json')
local saved=store.read(path)
local config=saved and saved~='' and utils.parse_json(saved) or {}
if type(config)~='table' then config={} end
local slots=type(config.slots)=='table' and config.slots or {}
local enabled=config.enabled==true
local folder=utils.join_path(mp.get_property('working-directory'),expand('~~/files/vst3'))
local function state_path(slot)
    return utils.join_path(folder,'slot-'..slot.id..'.bin')
end
local function af_command(i,cmd,arg)
    return mp.commandv('af-command','vst3-'..i,cmd,arg or '')
end
local function status(i)
    local file=utils.join_path(folder,'status-'..mp.get_property('pid')..'-'..i..'.json')
    if not af_command(i,'write-status',file) then return end
    local data=store.read(file)
    os.remove(file)
    if data and data~='' then return utils.parse_json(data) end
end
local function resolve(file)
    if type(file)~='string' or not file:match('^%a:[/\\]') or not file:lower():match('%.vst3$') then return end
    local info=utils.file_info(file)
    if info and info.is_dir then
        local _,name=utils.split_path(file)
        file=utils.join_path(file,'Contents/x86_64-win/'..name)
        info=utils.file_info(file)
    end
    if info and info.is_file then return file end
end
local function scan(dir,items,depth)
    for _,name in ipairs(utils.readdir(dir,'all') or {}) do
        local file=utils.join_path(dir,name)
        if name:lower():match('%.vst3$') then
            local bin=resolve(file)
            if bin then items[#items+1]={title=name:sub(1,-6),description=dir,value={'script-message-to','vst3','add',bin}} end
        elseif depth>0 then
            local info=utils.file_info(file)
            if info and info.is_dir then scan(file,items,depth-1) end
        end
    end
end
local function apply()
    local fmt=mp.get_property('audio-params/format','')
    local skip=fmt=='' or fmt:find('spdif',1,true) or mp.get_property_bool('disc-menu-active')
        or mp.get_property_native('user-data/audio-passthrough/enabled')=='yes' or mp.get_property_bool('idle-active')
    local list,route,loudness,final={},{},{},{}
    local old,old_by_label={},{}
    local chain=mp.get_property_native('af',{})
    local original_sig=chain_core.signature(chain)
    for _,f in ipairs(chain) do
        if (f.label or ''):match('^vst3%-%d+$') then
            old[#old+1]=f
            old_by_label[f.label]=f
        elseif chain_core.is_route(f) then route[#route+1]=f
        elseif chain_core.is_loudness(f) then loudness[#loudness+1]=f
        elseif chain_core.is_test(f) then final[#final+1]=f
        else list[#list+1]=f end
    end
    local active,change,missing=0,false,false
    local plugins={}
    if enabled and not skip then
        local ok,err=store.ensure_directory(folder)
        if not ok then msg.error(err);return end
        for i,slot in ipairs(slots) do
            if not slot.bypass then
                local file=resolve(slot.file)
                if file then
                    active=active+1
                    local label='vst3-'..i
                    local params={file=file,state=state_path(slot)}
                    -- 标签必须跟稳定槽位编号走，否则旁路前一槽后参数命令会打到错误实例。
                    local previous=old_by_label[label]
                    if not previous or previous.label~=label or previous.params.file~=file or previous.params.state~=params.state then change=true end
                    plugins[#plugins+1]={name='vst3',label=label,enabled=true,params=params}
                else missing=true end
            end
        end
    end
    -- 立体声升混前先运行 VST3，避免双声道插件收到 12 路而拒绝加载。
    local insert_at=#list+1
    for i,f in ipairs(list) do if chain_core.is_upmix(f) then insert_at=i break end end
    for _,f in ipairs(plugins) do table.insert(list,insert_at,f) insert_at=insert_at+1 end
    -- 固定尾部：响度 → 物理接线 → 逐路测试。
    for _,f in ipairs(loudness) do list[#list+1]=f end
    for _,f in ipairs(route) do list[#list+1]=f end
    for _,f in ipairs(final) do list[#list+1]=f end
    local label=not enabled and '关闭' or skip and '待机' or missing and '缺少插件' or active==0 and '旁路' or '已配置 '..active..' 个'
    if change or active~=#old or chain_core.signature(list)~=original_sig then
        local ok,err=mp.set_property_native('af',list)
        if not ok then label='加载失败';msg.error('VST3：'..tostring(err)) end
    end
    mp.set_property_native('user-data/vst3',{label=label,enabled=enabled,count=#slots})
end
local function save()
    local ok,err=store.write(path,utils.format_json({enabled=enabled,slots=slots,serial=config.serial}))
    if not ok then msg.error(err);mp.osd_message('VST3 设置保存失败',3) end
    apply()
end
local function open(items,title)
    mp.commandv('script-message-to','uosc','open-menu',utils.format_json({type='vst3',title=title,items=items}))
end
local function parameters(i)
    local data=status(i)
    if not data then mp.osd_message('插件尚未运行',3);return end
    local items={{title=data.plugin_name,hint=data.channels..' 声道 · '..data.latency_samples..' 采样延迟',selectable=false,muted=true,separator=true}}
    for _,param in ipairs(data.parameter_info or {}) do
        if math.floor(param.flags/2)%2==0 and math.floor(param.flags/16)%2==0 then
            local key=tostring(param.id)
            local function command(value)
                return {'script-message-to','vst3','param',tostring(i),key,tostring(value)}
            end
            local values={}
            local step=param.step_count or 0
            if step>0 and step<=16 then
                for n=0,step do
                    values[#values+1]={title=step==1 and (n==0 and '关' or '开') or tostring(n),
                        active=math.abs(n/step-param.normalized)<.00001,value=command(n/step)}
                end
            else
                for _,delta in ipairs({-.1,-.01,0,.01,.1}) do
                    values[#values+1]={title=delta==0 and '恢复默认' or string.format('%+d%%',100*delta),
                        value=command(delta==0 and param.default_normalized or math.min(1,math.max(0,param.normalized+delta)))}
                end
            end
            items[#items+1]={title=param.title,hint=string.format('%.4g %s',param.plain or param.normalized,param.units or ''),items=values}
        end
    end
    open(items,'插件参数')
end
local function editor(i)
    local slot=slots[i]
    if not slot then return end
    local data=status(i)
    if not data then mp.osd_message('插件尚未运行',3);return end
    if data.has_editor==false then mp.osd_message('该插件未提供原生图形界面',4);return end
    local open=data.editor_open==true
    local _,file=utils.split_path(slot.file)
    local cmd=open and 'close-editor' or 'open-editor'
    if not af_command(i,cmd,file:sub(1,-6)) then mp.osd_message('插件界面操作失败',3);return end
    if not open then
        mp.add_timeout(0.5,function()
            local live=status(i)
            if not live then return end
            if live.has_editor==false then
                mp.osd_message('该插件未提供原生图形界面',4)
            elseif live.editor_error and live.editor_error~='' then
                mp.osd_message('无法打开插件界面：'..live.editor_error,5)
            elseif live.editor_open~=true then
                mp.osd_message('插件界面未打开',4)
            end
        end)
    end
end
mp.register_script_message('param',function(index,id,value)
    local i=tonumber(index)
    if not slots[i] or not tonumber(id) or not tonumber(value) then return end
    if not af_command(i,'set-param',id..'='..value) then mp.osd_message('参数调整失败',3);return end
    if not af_command(i,'save-state',state_path(slots[i])) then msg.error('插件状态未保存') end
    parameters(i)
end)
local function menu()
    local items={{title='启用插件链',active=enabled,icon=enabled and 'check_box' or 'check_box_outline_blank',value={'script-message-to','vst3','toggle'}},
        {title='添加插件…',icon='add',value={'script-message-to','vst3','browse'},separator=true}}
    for i,slot in ipairs(slots) do
        local _,file=utils.split_path(slot.file)
        local rows={}
        local function row(label,op) rows[#rows+1]={title=label,value={'script-message-to','vst3','slot',tostring(i),op}} end
        local data=enabled and not slot.bypass and status(i)
        if data and data.active and not data.faulted then
            if data.has_editor~=false then
                row(data.editor_open and '关闭原生界面…' or '打开原生界面…','editor')
            end
            row('插件参数…','params');row('保存当前设置','save');row('载入已保存设置','load')
        end
        row(slot.bypass and '取消旁路' or '旁路','bypass')
        if i>1 then row('上移','up') end
        if i<#slots then row('下移','down') end
        row('移除','remove')
        items[#items+1]={title=i..' · '..file:sub(1,-6),description=slot.file,hint=slot.bypass and '旁路' or not enabled and '关闭' or not data and '未运行' or data.faulted and '加载失败' or data.active and data.channels..' 声道' or '待机',items=rows}
    end
    open(items,'VST3 音频插件')
end
mp.register_script_message('menu',menu)
mp.register_script_message('browse',function()
    local items={}
    scan(expand('~~/vst3'),items,2)
    local common=os.getenv('CommonProgramFiles')
    if common then scan(utils.join_path(common,'VST3'),items,3) end
    table.sort(items,function(a,b) return a.title:lower()<b.title:lower() end)
    table.insert(items,1,{title='从文件选择…',value={'script-message-to','open_dialog','select_files','vst3','VST3|*.vst3'}})
    open(items,'添加 VST3 插件')
end)
local function add(file)
    local bin=resolve(file)
    if not bin then mp.osd_message('找不到 64 位 VST3 插件',3);return end
    config.serial=(tonumber(config.serial) or 0)+1
    slots[#slots+1]={file=bin,bypass=false,id=config.serial};enabled=true;save()
end
mp.register_script_message('select_files_reply',function(json)
    for _,file in ipairs(utils.parse_json(json) or {}) do add(file) end
    menu()
end)
mp.register_script_message('add',function(file) add(file);menu() end)
mp.register_script_message('toggle',function() enabled=not enabled;save();menu() end)
mp.register_script_message('slot',function(index,op)
    local i=tonumber(index);local slot=slots[i]
    if not slot then return end
    if op=='params' then parameters(i);return end
    if op=='editor' then editor(i);return end
    if op=='save' or op=='load' then
        if not af_command(i,op..'-state',state_path(slot)) then mp.osd_message('插件设置读写失败',3) end
        return
    end
    if op=='remove' then table.remove(slots,i)
    elseif op=='bypass' then slot.bypass=not slot.bypass
    elseif op=='up' and i>1 then slots[i-1],slots[i]=slot,slots[i-1]
    elseif op=='down' and i<#slots then slots[i+1],slots[i]=slot,slots[i+1]
    else return end
    save();menu()
end)
for _,name in ipairs({'audio-params/format','disc-menu-active','user-data/audio-passthrough/enabled','idle-active'}) do
    mp.observe_property(name,'native',function() if enabled then apply() end end)
end
mp.register_event('file-loaded',function() if enabled then apply() end end)
apply()
