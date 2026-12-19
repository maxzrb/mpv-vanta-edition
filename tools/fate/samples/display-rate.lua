-- 配对、整数倍、兼容模式、排除整个刷新率家族。
local rate=dofile(arg[1])
for _,case in ipairs({{23.976,165,false},{24,120,true},{25,60,false},{29.97,60,false},{0,120,false}}) do
    local direct,multiple=rate.candidates(unpack(case))
    io.write(table.concat(direct,','),'|',table.concat(multiple,','),'\n')
end
local prefs={exclude={['24']=true},bad={[rate.key(1920,1080,60)]=true}}
for _,hz in ipairs({23,24,48,59,60,120}) do
    io.write(hz,' ',tostring(rate.usable(prefs,nil,1920,1080,hz)),'\n')
end
