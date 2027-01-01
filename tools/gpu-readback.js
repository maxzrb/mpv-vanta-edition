// 维护诊断：只读取自有测试播放器的实际交换链，不修改视频像素和渲染选项。
const seen = new Set();
let requested = null;
let scheduled = 0;
let presentedChain = null;
const textures = [];
// 仅记录诊断进程中 NV12/P010 资源成功建成的着色器视图，用于核对实际输入路径。
const videoTextures = new Map();
const videoViews = {direct: 0, copy: 0, last: null};
let chains = 0, factories = 0, presents = 0, submitted = 0;
const colorSpaces = new Map();
const dxgiPaths = new Map();
const hdrMetadata = new Map();
const masteringXY = new Map();
const hdrMetadataCalls = new Map();
function method(object, index) { return object.readPointer().add(index * Process.pointerSize).readPointer(); }
function call(object, index, result, args) { return new NativeFunction(method(object, index), result, ['pointer', ...args]); }
function release(object) { if (object && !object.isNull()) call(object, 2, 'uint', [])(object); }
function capture(chain, id, texture = null) {
    let source = null, device = null, context = null, staging = null, mapped = false;
    try {
        const iid = Memory.alloc(16);
        iid.writeByteArray([0xf2,0xaa,0x15,0x6f,0x08,0xd2,0x89,0x4e,0x9a,0xb4,0x48,0x95,0x35,0xd3,0x4f,0x9c]);
        const output = Memory.alloc(Process.pointerSize);
        if (texture) {
            if (call(texture, 0, 'int', ['pointer','pointer'])(texture, iid, output) !== 0)
                throw new Error('呈现纹理 QueryInterface 失败');
        } else if (call(chain, 9, 'int', ['uint','pointer','pointer'])(chain, 0, iid, output) !== 0)
            throw new Error('交换链 GetBuffer 失败');
        source = output.readPointer();
        const desc = Memory.alloc(44);
        call(source, 10, 'void', ['pointer'])(source, desc);
        const width = desc.readU32(), height = desc.add(4).readU32(), format = desc.add(16).readU32();
        if (width === 0 || height === 0 || width * height > 4194304 || desc.add(20).readU32() !== 1)
            throw new Error('诊断图像尺寸或采样格式不支持');
        if (![10,24,28,87].includes(format)) throw new Error('未知交换链格式 ' + format);
        call(source, 3, 'void', ['pointer'])(source, output); device = output.readPointer();
        call(device, 40, 'void', ['pointer'])(device, output); context = output.readPointer();
        desc.add(28).writeU32(3); desc.add(32).writeU32(0);
        desc.add(36).writeU32(0x20000); desc.add(40).writeU32(0);
        if (call(device, 5, 'int', ['pointer','pointer','pointer'])(device, desc, ptr(0), output) !== 0)
            throw new Error('只读 staging 创建失败');
        staging = output.readPointer();
        call(context, 47, 'void', ['pointer','pointer'])(context, staging, source);
        const map = Memory.alloc(16);
        if (call(context, 14, 'int', ['pointer','uint','uint','uint','pointer'])(context, staging, 0, 1, 0, map) !== 0)
            throw new Error('只读 GPU Map 失败');
        mapped = true;
        const stride = map.add(8).readU32();
        if (stride * height > 67108864) throw new Error('诊断数据大小超限');
        const bytes = map.readPointer().readByteArray(stride * height);
        send({capture: id, submitted, width, height, format, stride, color_space: texture ? presentation.color : colorSpaces.get(chain.toString()),
            presentation: texture ? 'displayable' : dxgiPaths.get(chain.toString()),
            hdr_metadata: hdrMetadata.get(chain.toString()),
            mastering_xy: masteringXY.get(chain.toString()),
            hdr_metadata_calls: hdrMetadataCalls.get(chain.toString()),
            video_views: videoViews, textures: textures.slice(-120), scope: '实际呈现前原始存储值；非DWM或面板输出'}, bytes);
    } catch (e) { send({capture: id, error: String(e)}); }
    finally {
        if (mapped) call(context, 15, 'void', ['pointer','uint'])(context, staging, 0);
        release(staging); release(context); release(device); release(source);
    }
}
function watchChain(object, factoryIndex) {
    const path = factoryIndex === 24 ? 'dcomp' : 'dxgi';
    dxgiPaths.set(object.toString(), path);
    chains++;
    colorSpaces.set(object.toString(),0);
    hdrMetadata.delete(object.toString());
    masteringXY.delete(object.toString());
    hdrMetadataCalls.set(object.toString(), 0);
    const guid=Memory.alloc(16), output=Memory.alloc(Process.pointerSize);
    guid.writeByteArray([0xdb,0x9b,0xd9,0x94,0xf8,0xf1,0xb0,0x4a,0xb2,0x36,0x7d,0xa0,0x17,0x0e,0xda,0xb1]);
    if (call(object,0,'int',['pointer','pointer'])(object,guid,output)===0) {
        const chain3=output.readPointer(), address=method(chain3,38), key='color:'+address;
        dxgiPaths.set(chain3.toString(), path);
        if (!seen.has(key)) {
            seen.add(key);
            Interceptor.attach(address,{onEnter(args) {this.object=args[0].toString();this.color=args[1].toUInt32();},
                onLeave(result) {if(result.toInt32()===0)colorSpaces.set(this.object,this.color);}});
        }
        release(chain3);
    }
    guid.writeByteArray([0x5a,0x5d,0x58,0x3d,0x4a,0xbd,0x9e,0x48,0xb1,0xf4,0x3d,0xbc,0xb6,0x45,0x2f,0xfb]);
    if (call(object,0,'int',['pointer','pointer'])(object,guid,output)===0) {
        const chain4 = output.readPointer(), address = method(chain4,40), key = 'hdr:' + address;
        if (!seen.has(key)) {
            seen.add(key);
            Interceptor.attach(address, {
                onEnter(args) {
                    this.chain = args[0].toString();
                    const type = args[1].toUInt32(), block = args[3];
                    this.data = {type};
                    this.xy = null;
                    if (type === 1 && args[2].toUInt32() === 28 && !block.isNull()) {
                        // 保留 DXGI 原始整数。前八个 16 位数依次为红、绿、蓝与白点的 xy。
                        this.xy = Array.from({length: 8}, (_, i) => block.add(2 * i).readU16());
                        this.data.mastering_max = block.add(16).readU32();
                        this.data.mastering_min = block.add(20).readU32();
                        this.data.max_cll = block.add(24).readU16();
                        this.data.max_fall = block.add(26).readU16();
                    }
                },
                onLeave(result) {
                    if (result.toInt32() === 0) {
                        hdrMetadata.set(this.chain, this.data);
                        masteringXY.set(this.chain, this.xy);
                        hdrMetadataCalls.set(this.chain, (hdrMetadataCalls.get(this.chain) || 0) + 1);
                    }
                },
            });
        }
        release(chain4);
    }
    const address = method(object, 8), key = 'present:' + address;
    if (seen.has(key)) return; seen.add(key);
    Interceptor.attach(address, {onEnter(args) {
        presents++;
        if (!(args[2].toUInt32() & 1)) {
            submitted++;
            presentedChain = args[0].toString();
        }
        // 在呈现线程读取，避免与视频绘制并行访问同一 immediate context。
        if (requested !== null && submitted >= scheduled && !(args[2].toUInt32() & 1)) { const id = requested; requested = null; capture(args[0], id); }
    }});
}
function watchDevice(device) {
    const address = method(device, 5), key = 'texture:' + address;
    if (seen.has(key)) return; seen.add(key);
    Interceptor.attach(address, {onEnter(args) {
        const d = args[1];
        this.output = args[3];
        this.description = {width:d.readU32(), height:d.add(4).readU32(), arraySize:d.add(12).readU32(), format:d.add(16).readU32(),
                            usage:d.add(28).readU32(), bind:d.add(32).readU32(), cpu:d.add(36).readU32()};
    }, onLeave(result) {
        const d = this.description;
        if (result.toInt32() === 0 && !this.output.isNull()) {
            const id = this.output.readPointer().toString();
            videoTextures.delete(id);
            if ((d.format === 103 || d.format === 104) && (d.bind & 8))
                videoTextures.set(id, (d.bind & 512) ? 'direct' : 'copy');
        }
        if (result.toInt32() === 0 && d.width >= 32 && d.height >= 32 && d.bind !== 0) {
            textures.push(d); if (textures.length > 240) textures.shift();
        }
    }});
    const srv = method(device, 7), srvKey = 'view:' + srv;
    if (seen.has(srvKey)) return; seen.add(srvKey);
    Interceptor.attach(srv, {onEnter(args) {
        this.path = videoTextures.get(args[1].toString());
    }, onLeave(result) {
        if (this.path && result.toInt32() === 0) {
            videoViews[this.path]++;
            videoViews.last = this.path;
        }
    }});
}
function watchFactory(object) {
    factories++;
    const guid = Memory.alloc(16), output = Memory.alloc(Process.pointerSize);
    guid.writeByteArray([0x1c,0x3a,0xc8,0x50,0x72,0xe0,0x48,0x4c,0x87,0xb0,0x36,0x30,0xfa,0x36,0xa6,0xd0]);
    const result = call(object, 0, 'int', ['pointer','pointer'])(object, guid, output);
    const modern = result === 0 ? output.readPointer() : null;
    for (const [index, outputIndex] of (modern ? [[10,3],[15,6],[24,4]] : [[10,3]])) {
        const address = method(index === 10 ? object : modern, index), key = 'factory:' + address;
        if (seen.has(key)) continue; seen.add(key);
        Interceptor.attach(address, {onEnter(args) { this.output = args[outputIndex]; },
            onLeave(result) { if (result.toInt32() === 0 && !this.output.isNull()) watchChain(this.output.readPointer(), index); }});
    }
    release(modern);
}
// 播放器一次只使用一个呈现管理器和一个表面。按注册关系读取当前帧，
// 重建时丢弃旧指针，不能把后备交换链误记为独立翻转的输出。
let presentation = null;
function watchPresentation(factory) {
    function watch(object, index, name, callbacks) {
        const address = method(object, index), key = 'ipm:' + name + ':' + address;
        if (seen.has(key)) return;
        seen.add(key);
        Interceptor.attach(address, callbacks);
    }
    watch(factory, 5, 'manager', {
        onEnter(args) { this.output = args[1]; },
        onLeave(hr) {
            if (hr.toInt32() !== 0) return;
            const manager = this.output.readPointer();
            presentation = {manager, buffers: new Map(), surface: null, color: null, texture: null};
            watch(manager, 3, 'add', {
                onEnter(args) {
                    this.owner = args[0];
                    this.texture = args[1];
                    this.output = args[2];
                },
                onLeave(hr) {
                    if (hr.toInt32() === 0 && this.owner.equals(presentation.manager))
                        presentation.buffers.set(this.output.readPointer().toString(), this.texture);
                },
            });
            watch(manager, 4, 'surface', {
                onEnter(args) { this.owner = args[0]; this.output = args[2]; },
                onLeave(hr) {
                    if (hr.toInt32() !== 0 || !this.owner.equals(presentation.manager)) return;
                    const surface = this.output.readPointer();
                    presentation.surface = surface;
                    presentation.texture = presentation.color = null;
                    watch(surface, 4, 'buffer', {
                        onEnter(args) { this.owner = args[0]; this.buffer = args[1].toString(); },
                        onLeave(hr) {
                            if (hr.toInt32() === 0 && presentation.surface && this.owner.equals(presentation.surface))
                                presentation.texture = presentation.buffers.get(this.buffer);
                        },
                    });
                    watch(surface, 5, 'space', {
                        onEnter(args) { this.owner = args[0]; this.space = args[1].toUInt32(); },
                        onLeave(hr) {
                            if (hr.toInt32() === 0 && presentation.surface && this.owner.equals(presentation.surface))
                                presentation.color = this.space;
                        },
                    });
                },
            });
            watch(manager, 9, 'present', {onEnter(args) {
                if (!args[0].equals(presentation.manager) || !presentation.texture) return;
                presents++;
                submitted++;
                presentedChain = null;
                if (requested !== null && submitted >= scheduled) {
                    const id = requested;
                    requested = null;
                    capture(args[0], id, presentation.texture);
                }
            }});
        },
    });
}
Process.attachModuleObserver({onAdded(module) {
    if (module.name.toLowerCase() === 'dcomp.dll') {
        const address = module.findExportByName('CreatePresentationFactory');
        if (address) Interceptor.attach(address, {
            onEnter(args) { this.output = args[2]; },
            onLeave(hr) { if (hr.toInt32() === 0) watchPresentation(this.output.readPointer()); },
        });
    }
    if (module.name.toLowerCase() === 'dxgi.dll') {
        for (const name of ['CreateDXGIFactory','CreateDXGIFactory1','CreateDXGIFactory2']) {
            const address = module.findExportByName(name); if (!address) continue;
            Interceptor.attach(address, {onEnter(args) { this.output = args[name === 'CreateDXGIFactory2' ? 2 : 1]; },
                onLeave(result) { if (result.toInt32() === 0) watchFactory(this.output.readPointer()); }});
        }
    }
    if (module.name.toLowerCase() === 'd3d11.dll') {
        const address = module.findExportByName('D3D11CreateDevice');
        if (address) Interceptor.attach(address, {onEnter(args) { this.output=args[7]; },
            onLeave(result) { if (result.toInt32()===0 && !this.output.isNull()) watchDevice(this.output.readPointer()); }});
    }
}});
rpc.exports = {
    // 记录指定的真实呈现，倍速测试不能用 IPC 返回时的当前时间猜测图像所属帧。
    arm(id, target = 0) { requested = id; scheduled = target; },
    status() { return {chains,factories,presents,submitted,textures:textures.length}; },
    // 暂停逐帧测试读取上一次成功提交的信令，避免读回操作额外推进一帧。
    hdrsignal() { return hdrMetadata.get(presentedChain) || null; },
};
