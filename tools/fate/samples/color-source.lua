-- 同轨道仅改变场景亮度，随后改轨道标记、切屏并让 PQ 输出协商失败。
return {
    frames=240, profile=8, other=5,
    white=200, black=.005, peak=750, invalid_white=150, locked_engine='cb1',
    video={gamma='pq',primaries='bt.2020',colormatrix='bt.2020-ncl',['component-depth']=10},
    pending={w=256,h=256},
    rendered={gamma='srgb',primaries='bt.709',pixelformat='rgb10a2',
        ['max-luma']=80,['hq-peak-origin']='hdr10plus',['hq-source-peak']=400},
    moved={mode='sdr',identity='native-B',sdr_white_nits=110,bits=10},
    acm={mode='wcg',identity='native-B',sdr_white_nits=110,bits=10},
    acm_target={gamma='scrgb',primaries='bt.709',pixelformat='rgba16hf',['cb1-mapping']='sdr'},
    hdr={mode='hdr',identity='native-B',sdr_white_nits=110,bits=10},
    sdr={gamma='gamma2.4',primaries='bt.709',pixelformat='rgb10a2'},
}
