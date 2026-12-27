-- 固定 24 fps 片源和 2 秒窗口。下游反压时只解出 32 帧，不能跨插帧滤镜重建解码器。
local ccd = {name = 'vapoursynth', label = 'quality-denoise'}
local rife = {name = 'vapoursynth', label = 'quality-memc'}
return {
    {name = 'ccd-rife', chain = {ccd, rife}},
    {name = 'minterpolate', chain = {{name = 'lavfi', params = {graph = 'minterpolate=fps=48'}}}},
    {name = 'rife', chain = {{name = 'rife'}}},
    {name = 'disabled', chain = {{name = 'vapoursynth', label = 'quality-memc', enabled = false}}},
    {name = 'ccd', chain = {ccd}},
    {name = 'lavfi-null', chain = {{name = 'lavfi', params = {graph = 'null'}}}},
}
