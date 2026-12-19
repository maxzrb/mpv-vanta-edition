<#
  比较两个独立构建根目录中的固定产物。
  固定产物大小和 SHA-256 同时一致时，才输出参考 FATE 的 PASS 行。
  失败会返回非零退出码，便于构建入口和本地复现脚本阻断。
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ReferenceBuild,
    [Parameter(Mandatory)][string]$CandidateBuild,
    [switch]$UpdateReference
)

$ErrorActionPreference = 'Stop'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$samplePath = Join-Path $repoRoot 'tools/fate/samples/core-build-artifacts.json'
$sample = Get-Content -LiteralPath $samplePath -Encoding UTF8 | ConvertFrom-Json
$baseDist = [System.IO.Path]::GetFullPath($ReferenceBuild)
$candidateDist = [System.IO.Path]::GetFullPath($CandidateBuild)
if (Test-Path -LiteralPath (Join-Path $baseDist 'dist') -PathType Container) {
    $baseDist = Join-Path $baseDist 'dist'
}
if (Test-Path -LiteralPath (Join-Path $candidateDist 'dist') -PathType Container) {
    $candidateDist = Join-Path $candidateDist 'dist'
}

if ($baseDist -eq $candidateDist) { throw '请提供两个独立的构建目录' }
$actualLines = foreach ($name in $sample.artifacts) {
    $basePath = Join-Path $baseDist $name
    $candidatePath = Join-Path $candidateDist $name
    foreach ($path in @($basePath, $candidatePath)) {
        if (-not (Test-Path -LiteralPath $path)) {
            throw "缺少固定构建产物：$path"
        }
    }
    $baseSize = (Get-Item -LiteralPath $basePath).Length
    $candidateSize = (Get-Item -LiteralPath $candidatePath).Length
    $baseHash = (Get-FileHash -LiteralPath $basePath -Algorithm SHA256).Hash.ToLowerInvariant()
    $candidateHash = (Get-FileHash -LiteralPath $candidatePath -Algorithm SHA256).Hash.ToLowerInvariant()
    $match = $baseSize -eq $candidateSize -and $baseHash -eq $candidateHash
    if ($match) {
        "$name size=$baseSize sha256=$baseHash PASS"
    } else {
        "$name reference_size=$baseSize candidate_size=$candidateSize " +
            "reference_sha256=$baseHash candidate_sha256=$candidateHash FAIL"
    }
}
$actual = ($actualLines -join "`n") + "`n"
$work = Join-Path $repoRoot 'tmp/modernization/core-build-fate'
New-Item -ItemType Directory -Force -Path $work | Out-Null
$actualPath = Join-Path $work 'actual.txt'
[System.IO.File]::WriteAllText($actualPath, $actual, [System.Text.UTF8Encoding]::new($false))
Write-Output $actual.TrimEnd()

$referencePath = Join-Path $repoRoot 'tools/fate/ref/core-build-dynamic-repro'
if ($actual -match '(?m) FAIL$') {
    Write-Output "构建 A/B 本身不一致，拒绝更新参考，实际结果：$actualPath"
    exit 1
}
if ($UpdateReference) {
    [System.IO.File]::WriteAllText(
        $referencePath,
        $actual,
        [System.Text.UTF8Encoding]::new($false)
    )
    Write-Output "更新参考输出：$referencePath"
    exit 0
}
if (-not (Test-Path -LiteralPath $referencePath)) {
    throw "缺少固定参考输出：$referencePath"
}
$reference = [System.IO.File]::ReadAllText($referencePath, [System.Text.Encoding]::UTF8).Replace("`r`n", "`n")
if ($actual -ne $reference) {
    Write-Output "构建产物与固定 FATE 参考不一致，实际结果：$actualPath"
    exit 1
}
exit 0
