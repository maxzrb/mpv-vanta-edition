local mp = require 'mp'
local msg = require 'mp.msg'

local function exercise()
    local socket = require 'socket.core'
    local mime = require 'mime.core'
    local receiver = assert(socket.udp())
    local sender = assert(socket.udp())
    assert(receiver:setsockname('127.0.0.1', 0))
    assert(receiver:settimeout(2))
    local address, port = receiver:getsockname()

    -- 保持 LuaJIT 回收活跃，同时由 DLL 向同一个 Lua 状态写入数据。
    collectgarbage('setpause', 70)
    collectgarbage('setstepmul', 400)
    local count = 16384
    for i = 1, count do
        local payload = ('mpv-lua/%06d'):format(i)
        assert(sender:sendto(payload, address, port) == #payload)
        local received, peer, peer_port = receiver:receivefrom()
        assert(received == payload and peer == '127.0.0.1' and peer_port)
        local encoded = assert(mime.b64(received))
        assert(mime.unb64(encoded) == payload)
        if i % 64 == 0 then
            collectgarbage('collect')
        end
    end
    receiver:close()
    sender:close()
    return ('packet count=%d, MIME=%s'):format(count, assert(mime.b64('mpv-lua')))
end

local ok, value = pcall(exercise)
if ok then
    msg.info('FATE LuaSocket ' .. value)
else
    msg.error(value)
end
mp.commandv('quit', ok and '0' or '1')
