-- 片源固定为 PQ。变更系统 ICC 或显示器后换片，只有显式选择才建立新信任。
return {
    {'managed', 'wcg', 'A', 'one', 'choose'},
    {'managed-reload', 'wcg', 'A', 'one', 'reload'},
    {'fallback', 'wcg', 'A', 'one', 'timeout'},
    {'classic', 'sdr', 'A', 'one', 'reload'},
    {'selected', 'sdr', 'A', 'one', 'choose'},
    {'other', 'sdr', 'B', 'one', 'reload'},
    {'return', 'sdr', 'A', 'one', 'reload'},
    {'replaced', 'sdr', 'A', 'two', 'reload'},
    {'restored', 'sdr', 'A', 'one', 'reload'},
    {'clear', 'sdr', 'A', 'one', 'clear'},
}
