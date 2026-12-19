-- 升混、滤镜排序与响度菜单的固定输入。
return {
    layout_yaml = [[
render:
  current_layout:
    - {name: FL, coord_mode: cartesian, x: -1, y: 1, z: 0}
    - {name: FR, coord_mode: cartesian, x: 1, y: 1, z: 0}
    - {name: FC, coord_mode: cartesian, x: 0, y: 1, z: 0}
    - {name: LFE, coord_mode: cartesian, x: 0, y: 1, z: -1}
    - {name: BL, coord_mode: cartesian, x: -1, y: -1, z: 0}
    - {name: BR, coord_mode: cartesian, x: 1, y: -1, z: 0}
    - {name: SL, coord_mode: cartesian, x: -1, y: 0, z: 0}
    - {name: SR, coord_mode: cartesian, x: 1, y: 0, z: 0}
    - {name: TFL, coord_mode: cartesian, x: -1, y: 1, z: 1}
    - {name: TFR, coord_mode: cartesian, x: 1, y: 1, z: 1}
    - {name: TBL, coord_mode: cartesian, x: -1, y: -1, z: 1}
    - {name: TBR, coord_mode: cartesian, x: 1, y: -1, z: 1}
  osc: false
]],
    layout_51 = {
        'FL', 'FR', 'FC', 'LFE', 'BL', 'BR',
    },
    chain = {
        { name = 'lavfi', label = 'beq', enabled = true, params = { graph = 'beqgraph' } },
        { name = 'vst3', label = 'vst3-2', enabled = true },
        { name = 'lavfi', label = 'audio-loudness', enabled = true, params = { graph = 'old-loud' } },
        { name = 'lavfi', label = 'audio-upmix', enabled = true, params = { graph = 'old-upmix' } },
        { name = 'lavfi', label = 'vchmap', enabled = true },
        { name = 'lavfi', label = 'audio-speaker-test', enabled = true, params = { graph = 'old-test' } },
    },
}
