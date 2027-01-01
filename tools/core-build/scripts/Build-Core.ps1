<#
  Vanta 核心源码可复现构建入口。
  所有上游提交、补丁哈希和 MSYS2 包版本由 manifest.json 与 locks/ 固定。
#>
[CmdletBinding()]
param(
    [string]$BuildRoot = (Join-Path $env:LOCALAPPDATA 'VantaCoreBuild\vanta-core-1.7.2-ffmpeg-runtime'),
    [string]$MsysRoot = 'C:\msys64',
    [string]$FFmpegRuntime = (Join-Path $PSScriptRoot '../../../runtimes/ffmpeg'),
    [int]$Jobs = 4,
    [switch]$Clean,
    [switch]$SkipFATE
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
$manifestPath = Join-Path $PSScriptRoot '..\manifest.json'
$manifest = Get-Content -LiteralPath $manifestPath -Encoding UTF8 | ConvertFrom-Json
if ([string]::IsNullOrWhiteSpace($FFmpegRuntime)) { throw 'Vanta 核心必须使用 runtimes/ffmpeg Shared SDK' }
$FFmpegRuntime = (Resolve-Path -LiteralPath $FFmpegRuntime).Path
if (-not (Test-Path -LiteralPath $FFmpegRuntime -PathType Container)) { throw "FFmpeg Runtime 目录不存在：$FFmpegRuntime" }
$runtimeHash = $manifest.ffmpeg_runtime_manifest_sha256
$checkRuntime = Join-Path $PSScriptRoot 'Test-FFmpegRuntime.ps1'
& $checkRuntime -RuntimeRoot $FFmpegRuntime -ExpectedManifestHash $runtimeHash
$spatial = Join-Path $repoRoot 'runtimes/omniphony'
$checkSpatial = Join-Path $PSScriptRoot 'Test-OmniphonyRuntime.ps1'
& $checkSpatial -RuntimeRoot $spatial
$msysRootResolved = (Resolve-Path -LiteralPath $MsysRoot).Path
$bash = Join-Path $msysRootResolved 'usr\bin\bash.exe'
if (-not (Test-Path -LiteralPath $bash)) {
    throw "找不到 MSYS2 Bash：$bash"
}

$buildRootFull = [System.IO.Path]::GetFullPath($BuildRoot)
if ($buildRootFull -match '\s') {
    throw "构建根目录不能含空格，请使用 -BuildRoot 指定如 C:\VantaCoreBuild 的路径：$buildRootFull"
}
if ($Jobs -lt 1 -or $Jobs -gt 32) {
    throw "Jobs 必须位于 1..32：$Jobs"
}
& subst.exe V: | Out-Null
if ($LASTEXITCODE -eq 0) {
    throw '固定构建盘符 V: 已被占用，请先解除该磁盘映射或关闭占用它的程序'
}

$knownDirs = @('sources', 'build', 'deps', 'dist', 'logs', 'toolchain', 'downloads')
if (Test-Path -LiteralPath $buildRootFull) {
    $marker = Join-Path $buildRootFull '.vanta-core-build-root'
    if (-not (Test-Path -LiteralPath $marker -PathType Leaf) -and (Get-ChildItem -LiteralPath $buildRootFull -Force)) {
        throw "非空目录缺少构建标记，拒绝复用：$buildRootFull"
    }
    if ($Clean) {
        foreach ($name in $knownDirs) {
            $target = Join-Path $buildRootFull $name
            if (Test-Path -LiteralPath $target) {
                $resolvedTarget = [System.IO.Path]::GetFullPath($target)
                if (-not $resolvedTarget.StartsWith($buildRootFull, [System.StringComparison]::OrdinalIgnoreCase)) {
                    throw "清理目标越界：$resolvedTarget"
                }
                Remove-Item -LiteralPath $resolvedTarget -Recurse -Force
            }
        }
    }
}

New-Item -ItemType Directory -Force -Path $buildRootFull | Out-Null
foreach ($name in $knownDirs) {
    New-Item -ItemType Directory -Force -Path (Join-Path $buildRootFull $name) | Out-Null
}
[System.IO.File]::WriteAllText(
    (Join-Path $buildRootFull '.vanta-core-build-root'),
    "build_id=$($manifest.build_id)`n",
    [System.Text.UTF8Encoding]::new($false)
)

function Invoke-Git {
    param([string[]]$Arguments, [string]$WorkingDirectory = $buildRootFull)
    & git -C $WorkingDirectory @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "git 失败：git $($Arguments -join ' ')"
    }
}

function Get-PinnedArchive {
    param($Source)
    $suffix = if ($Source.archive_url.EndsWith('.tar.xz')) { '.tar.xz' } else { '.tar.gz' }
    $archive = Join-Path $buildRootFull (Join-Path 'downloads' ($Source.id + $suffix))
    if (Test-Path -LiteralPath $archive) {
        $length = (Get-Item -LiteralPath $archive).Length
        $hash = (Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($length -eq $Source.archive_size -and $hash -eq $Source.archive_sha256) {
            return $archive
        }
        Remove-Item -LiteralPath $archive -Force
    }
    $partial = "$archive.partial"
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            Write-Host "  下载 $($Source.id)（第 $attempt 次）"
            Invoke-WebRequest -Uri $Source.archive_url -OutFile $partial -TimeoutSec 600
            $length = (Get-Item -LiteralPath $partial).Length
            $hash = (Get-FileHash -LiteralPath $partial -Algorithm SHA256).Hash.ToLowerInvariant()
            if ($length -ne $Source.archive_size -or $hash -ne $Source.archive_sha256) {
                throw "源码归档大小或 SHA-256 不匹配：$($Source.id)"
            }
            Move-Item -LiteralPath $partial -Destination $archive -Force
            return $archive
        } catch {
            Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
            if ($attempt -eq 3) {
                throw
            }
            Write-Warning "源码归档下载失败，将重试：$($Source.id) / $($_.Exception.Message)"
            Start-Sleep -Seconds $attempt
        }
    }
}

Write-Host "[1/5] 校验补丁、源码归档和工具链"
foreach ($property in $manifest.patches.PSObject.Properties) {
    $path = Join-Path $repoRoot $property.Name
    $actual = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $property.Value) {
        throw "补丁哈希不匹配：$($property.Name)"
    }
}
foreach ($file in $manifest.fixed_files) {
    $path = Join-Path $repoRoot $file.path
    if (-not (Test-Path -LiteralPath $path)) {
        throw "固定文件缺失：$($file.path)"
    }
    if ((Get-Item -LiteralPath $path).Length -ne $file.size) {
        throw "固定文件大小不匹配：$($file.path)"
    }
    if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $file.sha256) {
        throw "固定文件哈希不匹配：$($file.path)"
    }
}
$packageLock = Join-Path $repoRoot $manifest.toolchain.packages_lock
$packageMetadataPath = Join-Path $repoRoot $manifest.toolchain.packages_metadata
$packageLockHash = (Get-FileHash -LiteralPath $packageLock -Algorithm SHA256).Hash.ToLowerInvariant()
$packageMetadataHash = (Get-FileHash -LiteralPath $packageMetadataPath -Algorithm SHA256).Hash.ToLowerInvariant()
$packageMetadata = Get-Content -LiteralPath $packageMetadataPath -Encoding UTF8 | ConvertFrom-Json
$lockedPackages = @(
    Get-Content -LiteralPath $packageLock -Encoding UTF8 |
        Where-Object { $_ -and -not $_.StartsWith('#') }
)
if ($packageMetadata.package_count -ne $lockedPackages.Count -or
    $packageMetadata.packages.Count -ne $lockedPackages.Count) {
    throw 'MSYS2 包文本锁与元数据锁数量不一致'
}
$metadataVersions = @{}
foreach ($package in $packageMetadata.packages) {
    $metadataVersions[$package.name] = $package.version
}
foreach ($lockedPackage in $lockedPackages) {
    $parts = $lockedPackage.Split(' ', 2)
    if ($parts.Count -ne 2 -or $metadataVersions[$parts[0]] -ne $parts[1]) {
        throw "MSYS2 包文本锁与元数据锁不一致：$lockedPackage"
    }
}
$toolchainMarkerPath = Join-Path $msysRootResolved '.vanta-msys2-locked'
if (-not (Test-Path -LiteralPath $toolchainMarkerPath -PathType Leaf)) {
    throw "MSYS2 缺少固定套件标记，请先运行 Bootstrap-Msys2Toolchain.ps1：$toolchainMarkerPath"
}
$toolchainMarker = Get-Content -LiteralPath $toolchainMarkerPath -Encoding UTF8 | ConvertFrom-Json
if ($toolchainMarker.package_count -ne $lockedPackages.Count -or
    $toolchainMarker.package_metadata_sha256 -ne $packageMetadataHash -or
    $toolchainMarker.base_archive_sha256 -ne $manifest.msys2_base.sha256) {
    throw 'MSYS2 固定套件标记与 manifest.json 不一致'
}
$repoPosix = (& $bash -lc "cygpath -u '$($repoRoot.Replace('\','/'))'").Trim()
if (-not $repoPosix) {
    throw 'cygpath 转换失败'
}
$env:VANTA_BUILD_REPO = $repoPosix
$oldMSystem = $env:MSYSTEM
$oldChere = $env:CHERE_INVOKING
try {
    $env:MSYSTEM = $manifest.msystem
    $env:CHERE_INVOKING = '1'
    & $bash -lc 'bash "$VANTA_BUILD_REPO/tools/core-build/scripts/verify-toolchain.sh" "$VANTA_BUILD_REPO"'
    if ($LASTEXITCODE -ne 0) {
        throw '工具链与锁定清单不一致'
    }
} finally {
    $env:MSYSTEM = $oldMSystem
    $env:CHERE_INVOKING = $oldChere
}

Write-Host "[2/5] 下载、校验并解压固定源码"
foreach ($source in $manifest.sources) {
    $target = Join-Path $buildRootFull (Join-Path 'sources' $source.id)
    if (Test-Path -LiteralPath $target) {
        throw "源码目录已存在，请使用 -Clean：$target"
    }
    $archive = Get-PinnedArchive -Source $source
    $extractRoot = Join-Path $buildRootFull (Join-Path 'downloads' ('extract-' + $source.id))
    if (Test-Path -LiteralPath $extractRoot) {
        throw "解压目录已存在，请使用 -Clean：$extractRoot"
    }
    New-Item -ItemType Directory -Path $extractRoot | Out-Null
    $archivePosix = (& $bash -lc "cygpath -u '$($archive.Replace('\','/'))'").Trim()
    $extractPosix = (& $bash -lc "cygpath -u '$($extractRoot.Replace('\','/'))'").Trim()
    & $bash -lc "cd '$extractPosix' && tar -xf '$archivePosix' --exclude='*/AGENTS.md'"
    if ($LASTEXITCODE -ne 0) {
        throw "源码归档解压失败：$($source.id)"
    }
    $topLevel = @(Get-ChildItem -LiteralPath $extractRoot -Force)
    if ($topLevel.Count -ne 1 -or -not $topLevel[0].PSIsContainer) {
        throw "源码归档顶层结构异常：$($source.id)"
    }
    New-Item -ItemType Directory -Path $target | Out-Null
    foreach ($child in Get-ChildItem -LiteralPath $topLevel[0].FullName -Force) {
        Move-Item -LiteralPath $child.FullName -Destination $target
    }
    Remove-Item -LiteralPath $topLevel[0].FullName -Force
    Remove-Item -LiteralPath $extractRoot -Force
    Invoke-Git -WorkingDirectory $target -Arguments @('init', '--quiet')
    foreach ($relativePatch in $source.patches) {
        $patchPath = Join-Path $repoRoot $relativePatch
        Invoke-Git -WorkingDirectory $target -Arguments @('apply', '--ignore-whitespace', '--whitespace=nowarn', '--check', $patchPath)
        Invoke-Git -WorkingDirectory $target -Arguments @('apply', '--ignore-whitespace', '--whitespace=nowarn', $patchPath)
    }
    if ($source.cargo_lock_sha256) {
        $cargoLock = Join-Path $target 'Cargo.lock'
        if (-not (Test-Path -LiteralPath $cargoLock)) {
            throw "固定 Cargo.lock 缺失：$($source.id)"
        }
        $cargoLockHash = (Get-FileHash -LiteralPath $cargoLock -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($cargoLockHash -ne $source.cargo_lock_sha256) {
            throw "Cargo.lock SHA-256 不匹配：$($source.id)"
        }
        $cargoLockPackageCount = @(
            Select-String -LiteralPath $cargoLock -Pattern '^\[\[package\]\]$'
        ).Count
        if ($cargoLockPackageCount -ne $source.cargo_lock_packages) {
            throw "Cargo.lock 包数量不匹配：$($source.id)，实际 $cargoLockPackageCount"
        }
    }
    Write-Host "  $($source.id): $($source.commit)"
}

foreach ($vendor in $manifest.vendored) {
    $sourceRoot = Join-Path $repoRoot $vendor.path
    $vendorLockPath = Join-Path $repoRoot $vendor.lock
    $vendorLock = Get-Content -LiteralPath $vendorLockPath -Encoding UTF8 | ConvertFrom-Json
    foreach ($entry in $vendorLock.files) {
        $path = Join-Path $sourceRoot $entry.path
        if (-not (Test-Path -LiteralPath $path)) {
            throw "固定头文件缺失：$($vendor.id)/$($entry.path)"
        }
        if ((Get-Item -LiteralPath $path).Length -ne $entry.size) {
            throw "固定头文件大小不匹配：$($vendor.id)/$($entry.path)"
        }
        if ((Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant() -ne $entry.sha256) {
            throw "固定头文件哈希不匹配：$($vendor.id)/$($entry.path)"
        }
    }
    $target = Join-Path $buildRootFull (Join-Path 'sources' $vendor.id)
    New-Item -ItemType Directory -Path $target | Out-Null
    Copy-Item -LiteralPath $sourceRoot -Destination (Join-Path $target 'AMF') -Recurse
    Write-Host "  $($vendor.id): 内置 $($vendor.version)"
}

$uavHeader = Join-Path $repoRoot 'tools/core-build/overlays/uavs3d-version.h'
Copy-Item -LiteralPath $uavHeader -Destination (Join-Path $buildRootFull 'sources/uavs3d/version.h') -Force

Write-Host "[3/5] 下载并校验 CUDA 头文件"
$cuda = $manifest.pypi | Where-Object id -eq 'cuda-runtime'
$wheel = Join-Path $buildRootFull (Join-Path 'downloads' $cuda.filename)
if (-not (Test-Path -LiteralPath $wheel)) {
    Invoke-WebRequest -Uri $cuda.url -OutFile $wheel
}
$wheelLength = (Get-Item -LiteralPath $wheel).Length
$wheelHash = (Get-FileHash -LiteralPath $wheel -Algorithm SHA256).Hash.ToLowerInvariant()
if ($wheelLength -ne $cuda.size -or $wheelHash -ne $cuda.sha256) {
    throw 'CUDA wheel 大小或 SHA-256 不匹配'
}
$cudaDir = Join-Path $buildRootFull 'sources/cuda-runtime'
if (-not (Test-Path -LiteralPath $cudaDir)) {
    Expand-Archive -LiteralPath $wheel -DestinationPath $cudaDir
}

# FFmpeg 只使用经过全量校验的一套 Shared SDK 与运行库。
$runtime = Join-Path $buildRootFull 'dist/runtimes/ffmpeg'
New-Item -ItemType Directory -Path $runtime -Force | Out-Null
Get-ChildItem -LiteralPath $FFmpegRuntime -Force | Copy-Item -Destination $runtime -Recurse -Force
& $checkRuntime -RuntimeRoot $runtime -ExpectedManifestHash $runtimeHash

$spatialDist = Join-Path $buildRootFull 'dist/runtimes/omniphony'
New-Item -ItemType Directory -Path $spatialDist -Force | Out-Null
Get-ChildItem -LiteralPath $spatial -Force | Copy-Item -Destination $spatialDist -Recurse -Force
& $checkSpatial -RuntimeRoot $spatialDist

# 三个组件使用同一套已锁定的 UCRT64。中间文件留在构建目录，运行时只复制 DLL。
$overlays = Join-Path $repoRoot 'tools/core-build/overlays'
$hostBuild = Join-Path $buildRootFull 'build/vst3'
$av3Build = Join-Path $buildRootFull 'build/av3a'
$tvBuild = Join-Path $buildRootFull 'build/tvled'
$ucrt = Join-Path $msysRootResolved 'ucrt64'
$oldPath = $env:PATH
$oldEpoch = $env:SOURCE_DATE_EPOCH
$oldRustFlags = $env:CARGO_ENCODED_RUSTFLAGS
try {
    # 固定 AV3A 的链接时间，避免 Rust 的诊断字符串收录个人目录。分隔符保留路径里的空格。
    $env:SOURCE_DATE_EPOCH = [string]$manifest.source_date_epoch
    $cargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $env:USERPROFILE '.cargo' }
    $env:CARGO_ENCODED_RUSTFLAGS = @(
        "--remap-path-prefix=$repoRoot=/vanta/source"
        "--remap-path-prefix=$cargoHome=/vanta/cargo"
        "--remap-path-prefix=$buildRootFull=/vanta/buildroot"
        # GNU 链接器生成的 COFF 私有符号次序不稳定。发布库保留 PE 导出表和展开信息。
        '-Cstrip=symbols'
    ) -join [char]31
    & (Join-Path $overlays 'av3a/build-runtime.ps1') -GccBin (Join-Path $ucrt 'bin') -OutputDir $av3Build -TargetDir (Join-Path $av3Build 'target')
    & (Join-Path $overlays 'vst3/build-host.ps1') -ToolchainRoot $ucrt -SdkRoot (Join-Path $repoRoot 'tools/core-build/vendor/vst3-pluginterfaces') -OutputDir $hostBuild
    & (Join-Path $overlays 'tvled/build.ps1') -Compiler (Join-Path $ucrt 'bin/g++.exe') -BuildDir $tvBuild
} finally {
    $env:PATH = $oldPath
    $env:SOURCE_DATE_EPOCH = $oldEpoch
    $env:CARGO_ENCODED_RUSTFLAGS = $oldRustFlags
}
foreach ($module in 'vst3','tvled','av3a') {
    New-Item -ItemType Directory -Path (Join-Path $buildRootFull "dist/runtimes/$module") -Force | Out-Null
}
Copy-Item -LiteralPath (Join-Path $av3Build 'av3a_decoder.dll') -Destination (Join-Path $buildRootFull 'dist/runtimes/av3a') -Force
Copy-Item -LiteralPath (Join-Path $hostBuild 'vst3_host.dll') -Destination (Join-Path $buildRootFull 'dist/runtimes/vst3') -Force
Copy-Item -LiteralPath (Join-Path $tvBuild 'tvled_bridge.dll') -Destination (Join-Path $buildRootFull 'dist/runtimes/tvled') -Force

Write-Host "[4/5] 编译固定源码"
& subst.exe V: $buildRootFull
if ($LASTEXITCODE -ne 0) {
    throw "无法把构建根目录映射到 V:：$buildRootFull"
}
$canonicalMapped = $true
$oldMSystem = $env:MSYSTEM
$oldChere = $env:CHERE_INVOKING
$oldUcrt = $env:VANTA_UCRT_ROOT
try {
    $canonicalRootPosix = (& $bash -lc "cygpath -u 'V:/'").Trim()
    if (-not $canonicalRootPosix) {
        throw '固定构建盘符 V: 的 cygpath 转换失败'
    }
    $env:VANTA_BUILD_ROOT = $canonicalRootPosix
    # 保留调用方传入的无空格盘符。MSYS2 从 /ucrt64 反查时会展开 subst 的物理路径。
    $env:VANTA_UCRT_ROOT = $ucrt.Replace('\', '/')
    $env:MSYSTEM = $manifest.msystem
    $env:CHERE_INVOKING = '1'
    & $bash -lc "cd `"`$VANTA_BUILD_ROOT`" && bash `"`$VANTA_BUILD_REPO/tools/core-build/scripts/compile-core.sh`" `"`$VANTA_BUILD_REPO`" `"`$VANTA_BUILD_ROOT`" $Jobs $($manifest.source_date_epoch)"
    if ($LASTEXITCODE -ne 0) {
        throw '核心编译失败'
    }
} finally {
    $env:VANTA_UCRT_ROOT = $oldUcrt
    $env:MSYSTEM = $oldMSystem
    $env:CHERE_INVOKING = $oldChere
    if ($canonicalMapped) {
        & subst.exe V: /D | Out-Null
        $canonicalMapped = $false
    }
}

Write-Host "[5/5] 校验构建产物"
$dist = Join-Path $buildRootFull 'dist'
$mpvCom = Join-Path $dist 'mpv.com'
$mpvExe = Join-Path $dist 'mpv.exe'
if (-not (Test-Path -LiteralPath $mpvCom) -or -not (Test-Path -LiteralPath $mpvExe)) {
    throw '构建产物缺少 mpv.exe 或 mpv.com'
}
$version = @(& $mpvCom --no-config --version 2>&1)[0]
if ($LASTEXITCODE -ne 0 -or $version -notlike "mpv $($manifest.mpv_version)*") {
    throw "核心版本不匹配：$version"
}
$artifactHashes = [ordered]@{}
$programs = @('ffmpeg.exe', 'ffprobe.exe', 'ffplay.exe')
foreach ($name in $programs) {
    & (Join-Path $runtime $name) -version | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "$name 加载运行库失败" }
}
foreach ($file in Get-ChildItem -LiteralPath $dist -Recurse -File | Sort-Object FullName) {
    $name = [IO.Path]::GetRelativePath($dist, $file.FullName).Replace('\', '/')
    $artifactHashes[$name] = [ordered]@{
        size = $file.Length
        sha256 = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    }
}
$buildInfo = [ordered]@{
    schema = 1
    build_id = $manifest.build_id
    ffmpeg_runtime_manifest_sha256 = $runtimeHash
    target = $manifest.target
    built_at_utc = [DateTimeOffset]::FromUnixTimeSeconds(
        [long]$manifest.source_date_epoch
    ).UtcDateTime.ToString(
        'yyyy-MM-ddTHH:mm:ssZ',
        [System.Globalization.CultureInfo]::InvariantCulture
    )
    compile_root = 'V:\'
    source_date_epoch = $manifest.source_date_epoch
    package_lock_sha256 = $packageLockHash
    package_metadata_sha256 = $packageMetadataHash
    msys2_base_sha256 = $manifest.msys2_base.sha256
    manifest_sha256 = (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash.ToLowerInvariant()
    version_output = $version
    artifacts = $artifactHashes
}
$buildInfoPath = Join-Path $dist 'BUILDINFO.json'
[System.IO.File]::WriteAllText($buildInfoPath, ($buildInfo | ConvertTo-Json -Depth 6) + "`n", [System.Text.UTF8Encoding]::new($false))

$sumPath = Join-Path $dist 'SHA256SUMS.txt'
$sumLines = foreach ($name in $artifactHashes.Keys) {
    "$($artifactHashes[$name].sha256.ToUpperInvariant())  $name"
}
[System.IO.File]::WriteAllText($sumPath, (($sumLines -join "`n") + "`n"), [System.Text.UTF8Encoding]::new($false))

Write-Host "构建完成：$dist"
Write-Output "mpv.exe=$($artifactHashes['mpv.exe'].sha256)"
Write-Output "mpv.com=$($artifactHashes['mpv.com'].sha256)"
Write-Output "mpv-core.dll=$($artifactHashes['mpv-core.dll'].sha256)"
if (-not $SkipFATE) {
    Write-Host "运行源码构建 FATE 基线"
    & (Join-Path $repoRoot 'tools/core-build/scripts/Test-Core.ps1') -ArtifactRoot $dist
    if ($LASTEXITCODE -ne 0) {
        throw '源码构建 FATE 失败'
    }
}
