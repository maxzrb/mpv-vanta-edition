# 功能移植 FATE 归档

本目录保存诊断与追剧、音频控制、视频视觉的可复用固定样例、测试定义和手写参考。回归时从仓库根目录运行，样例与参考只从本目录或其固定媒体读取，运行产物写入 `tmp/feature-port/`。

## 追剧与交互

```powershell
python -B -X utf8 tools/fate/feature-port/other/test-episode-preferences-fate.py --runtime tmp/vanta-av/app
python -B -X utf8 tools/fate/feature-port/other/test-other-fate.py --runtime tmp/vanta-av/app
```

两条命令均使用真实候选 mpv 通过 IPC 执行并逐字比较固定参考。第一条覆盖同季选轨与片头片尾，第二条覆盖混合目录播放列表、禁用轨道和字幕位置。

真实 mpv 字幕搜索与诊断菜单：

```powershell
$root = (Get-Location).Path
$out = Join-Path $root 'tmp/feature-port/interaction'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$env:AV10_OUTPUT = Join-Path $out 'actual.txt'
& (Join-Path $root 'tmp/vanta-av/app/mpv.com') `
  "--config-dir=$(Join-Path $root 'tmp/vanta-av/app/portable_config')" `
  "--script=$(Join-Path $root 'tools/fate/feature-port/other/samples/interaction-probe.lua')" `
  --vo=gpu-next --gpu-api=d3d11 --gpu-context=d3d11 --ao=null --pause=yes --keep-open=yes `
  --focus-on=never --no-input-cursor --geometry=960x540 --osd-scale-by-window=no --terminal=no `
  "--log-file=$(Join-Path $out 'run.log')" `
  (Join-Path $root 'tools/fate/feature-port/other/samples/episode-preferences/Show.S01E01.mkv')
$reference = Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $root 'tools/fate/feature-port/other/ref/interaction/ref.txt')
$actual = Get-Content -Raw -Encoding UTF8 -LiteralPath $env:AV10_OUTPUT
if ($LASTEXITCODE -ne 0 -or $reference -cne $actual) { throw '交互 FATE 未通过' }
```

## 音频控制

```powershell
pwsh -NoProfile -File tools/fate/feature-port/audio/run-fate.ps1 -PlayerRoot tmp/vanta-av/app
```

固定输入为 `audio/samples/input-stereo.wav`、`vst3-config.json`、`MVerb.vst3` 与探针脚本，参考为 `audio/ref/audio-controls`。脚本只把隔离运行配置及规范化输出写到 `tmp/feature-port/audio/`。

## 视频视觉

```powershell
$root = (Get-Location).Path
$work = Join-Path $root 'tmp/feature-port/video/work'
New-Item -ItemType Directory -Force -Path (Join-Path $work 'files'), (Join-Path $work 'cache') | Out-Null
$actualPath = Join-Path $root 'tmp/feature-port/video/actual.txt'
& (Join-Path $root 'luajit.exe') `
  (Join-Path $root 'tools/fate/feature-port/video/samples/video-visual.lua') `
  (Join-Path $root 'tmp/vanta-av/app/portable_config') $work > $actualPath
$reference = (Get-Content -Raw -Encoding UTF8 -LiteralPath (Join-Path $root 'tools/fate/feature-port/video/ref/video-visual')).Replace("`r`n", "`n")
$actual = (Get-Content -Raw -Encoding UTF8 -LiteralPath $actualPath).Replace("`r`n", "`n")
if ($LASTEXITCODE -ne 0 -or $reference -cne $actual) { throw '视频视觉 FATE 未通过' }
```

`video/samples/sample.mkv` 与 `sample-1s.mkv` 是真实 mpv 快速检查可复用的固定媒体输入。
