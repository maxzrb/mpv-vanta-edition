-- 检查状态说明不会把整数容器、浮点存储与主图像交接混为一谈。
package.path='portable_config/script-modules/?.lua;'..package.path
local precision=require 'render-precision'
for _,test in ipairs({
    {'nv12','整数 8bit'}, {'p010','整数 10bit'}, {'yuv444p16','整数 16bit'},
    {'yuv422p','整数 8bit'}, {'rgba16hf','浮点存储 16bit'},
    {'rgb10a2','整数 10bit'}, {'gbrpf32le','浮点存储 32bit'}, {'opaque','位深未知'},
    {'yuv420p9le','整数 9bit'}, {'yuv422p12le','整数 12bit'}, {'yuv444p16le','整数 16bit'},
    {'p210le','整数 10bit'}, {'p212','整数 12bit'}, {'p216be','整数 16bit'},
    {'p410','整数 10bit'}, {'p412be','整数 12bit'}, {'p416le','整数 16bit'},
    {'nv20le','整数 10bit'}, {'x2rgb10le','整数 10bit'}, {'xv48le','整数 16bit'},
    {'gray14le','整数 14bit'}, {'p012le','整数 12bit'}, {'nv24','整数 8bit'},
    {'yuva444p12le','整数 12bit'}, {'gbrap14le','整数 14bit'},
}) do
    assert(precision.format({pixelformat=test[1]}):find(test[2],1,true),test[1])
end
assert(precision.format({pixelformat='d3d11',['hw-pixelformat']='p010'}):find('整数 10bit',1,true))
assert(precision.format({pixelformat='d3d11',['hw-pixelformat']='p212'}):find('整数 12bit',1,true))
assert(precision.format({pixelformat='d3d11',['hw-pixelformat']='p012',
    ['component-depth']=0}):find('整数 12bit',1,true))
assert(precision.format({pixelformat='yuv444p14',['component-depth']=14}):find('整数 14bit',1,true))
assert(precision.format({pixelformat='yuv444p14',['component-bits']={14,14,14}}):find('整数 14bit',1,true))
assert(precision.handoff('d3d11va',{pixelformat='d3d11'},{{name='lavfi'}}):find('保持 GPU',1,true))
assert(precision.handoff('d3d11va',{pixelformat='yuv420p10'},{{name='vapoursynth'}}):find('下载帧',1,true))
assert(precision.handoff('d3d11va-copy',{pixelformat='yuv420p10'},{}):find('复制到系统内存',1,true))
assert(precision.handoff('d3d11va',{pixelformat='yuv420p10'},{{name='vapoursynth',enabled=false}}):find('输出格式 yuv420p10',1,true))
assert(precision.handoff('no',{},{}):find('软件解码',1,true))
io.write('格式精度／交接说明 PASS\n')
