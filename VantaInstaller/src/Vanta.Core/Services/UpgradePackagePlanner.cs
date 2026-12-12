namespace Vanta.Core.Services;

/// <summary>根据已安装扩展的来源和 Release 摘要生成一键升级下载清单。</summary>
public static class UpgradePackagePlanner
{
    private static readonly string[] PackageNames =
        ["01-mpv-base", "02-mpv-extras", "03-mpv-qwen-asr", "04-mpv-config"];

    public static async Task<IReadOnlyList<UpdateService.ReleaseAsset>> PlanAsync(
        UpdateService.UpdateInfo latest,
        string installDirectory,
        Action<string> log,
        CancellationToken ct = default,
        Func<string, CancellationToken, Task<UpdateService.UpdateInfo?>>? loadRelease = null,
        UpgradePackageContentProbe.PackageContentComparer? contentComparer = null)
    {
        loadRelease ??= UpdateService.CheckVersionAsync;
        var latestVersion = latest.LatestVersion.TrimStart('v', 'V');
        if (!IsPackageVersion(latestVersion))
        {
            throw new InvalidOperationException($"无法识别 Release 版本：{latest.LatestVersion}");
        }

        var releases = new Dictionary<string, UpdateService.UpdateInfo?> { [latestVersion] = latest };
        var planned = new List<UpdateService.ReleaseAsset>();
        foreach (var preferred in PackageNames)
        {
            ct.ThrowIfCancellationRequested();
            var package = preferred == "03-mpv-qwen-asr" && GetPackageAssets(latest, preferred).Count == 0
                ? "03-mpv-fasterwhisper-addon" : preferred;
            var assets = GetPackageAssets(latest, package);
            var id = package[..2];
            if (assets.Count == 0)
            {
                if (id is "01" or "04")
                {
                    throw new InvalidOperationException($"新版 Release 缺少 {id} 号包。");
                }
                continue;
            }

            // 01 含全局版本标记，04 是最终配置覆盖层。只单独追踪可独立沿用的扩展包。
            if (id is "02" or "03")
            {
                var extras = id == "02";
                var qwen = package == "03-mpv-qwen-asr";
                var readme = Path.Combine(installDirectory,
                    extras ? "EXTRAS-README.txt" : qwen ? "Qwen-ASR/PACKAGE.txt" : "README-FasterWhisper扩展包.txt");
                var mainFile = Path.Combine(installDirectory,
                    extras ? "VSPipe.exe" : qwen ? "Qwen-ASR/transcribe.py" : "Faster-Whisper-XXL/faster-whisper-xxl.exe");
                var runtimeDir = Path.Combine(installDirectory, extras ? "vs-plugins" : qwen ? "Qwen-ASR/packs" : "Faster-Whisper-XXL/_xxl_data");
                var supportFile = Path.Combine(installDirectory, extras ? "python.exe" : qwen ? "Qwen-ASR/runtime/python.exe" : "Faster-Whisper-XXL/ffmpeg.exe");
                var incomplete = File.Exists(ExtractionMarker(installDirectory, id));
                var hasMainFile = File.Exists(mainFile);
                var hasRuntime = Directory.Exists(runtimeDir);
                var hasSupportFile = File.Exists(supportFile);
                var hasShaders = extras && Directory.Exists(Path.Combine(installDirectory, "portable_config", "shaders"));
                var legacyInstalled = qwen && File.Exists(Path.Combine(installDirectory, "Faster-Whisper-XXL/faster-whisper-xxl.exe"));
                if (!legacyInstalled && !incomplete && !hasMainFile && !hasRuntime && !hasSupportFile && !hasShaders && !File.Exists(readme))
                {
                    log($"[{id}] 本机未安装此扩展，跳过。");
                    continue;
                }

                // 归档原样复用时，说明里的版本仍然指向最初生成归档的 Release。
                var backendsPresent = !qwen || new[] { "model/conv_frontend.onnx", "model/encoder.int8.onnx", "model/decoder.int8.onnx", "packs/cpu-gpu/model/Qwen3-ASR-0.6B-Q8_0.gguf", "packs/cpu-gpu/model/mmproj-Qwen3-ASR-0.6B-Q8_0.gguf", "packs/cpu-gpu/vulkan/llama-server.exe", "packs/npu/vendor/openvino/libs/openvino_intel_npu_plugin.dll" }.All(p => File.Exists(Path.Combine(installDirectory,"Qwen-ASR",p)));
                var sourceVersion = !incomplete && backendsPresent && hasMainFile && hasRuntime && hasSupportFile && (!extras || hasShaders)
                    ? ReadSourceVersion(readme, extras ? "MPV Vanta Edition 02 Extras v" : qwen ? "Vanta Qwen ASR v" : "MPV Faster-Whisper 扩展包 v")
                    : null;
                if (sourceVersion is not null)
                {
                    if (!releases.TryGetValue(sourceVersion, out var source))
                    {
                        try
                        {
                            source = await loadRelease(sourceVersion, ct).ConfigureAwait(false);
                        }
                        catch (Exception ex) when (ex is HttpRequestException or System.Text.Json.JsonException
                            || ex is OperationCanceledException && !ct.IsCancellationRequested)
                        {
                            log($"无法读取 v{sourceVersion} 的包摘要：{ex.Message}");
                        }
                        releases[sourceVersion] = source;
                    }

                    if (source?.LatestVersion.TrimStart('v', 'V') == sourceVersion
                        && SamePackage(assets, GetPackageAssets(source, package, requireComplete: false)))
                    {
                        log($"[{id}] 与已装来源 v{sourceVersion} 的归档 SHA-256 一致，跳过 {Models.VantaPackage.FormatSize(assets.Sum(a => a.Size))}。");
                        continue;
                    }
                }

                // 归档 SHA 会因版本说明文字或重新压缩而变化。此时只读取远端归档头尾，
                // 用文件清单与本机内容核对，避免仅版本横幅变化也下载数 GB 整包。
                if (!incomplete && contentComparer is not null)
                {
                    log($"[{id}] 归档摘要与来源不同，正在核对本机文件内容…");
                    try
                    {
                        var probe = await contentComparer(assets, installDirectory, id, log, ct).ConfigureAwait(false);
                        if (probe.Matches)
                        {
                            log($"[{id}] {probe.Reason ?? "本机内容与新版归档一致"}，跳过 {Models.VantaPackage.FormatSize(assets.Sum(a => a.Size))}。");
                            continue;
                        }
                        log($"[{id}] 内容核对未通过：{probe.Reason ?? "存在差异"}，下载整包。");
                    }
                    catch (OperationCanceledException) when (ct.IsCancellationRequested)
                    {
                        throw;
                    }
                    catch (Exception ex)
                    {
                        log($"[{id}] 无法核对本机文件内容：{ex.Message}，下载整包。");
                    }
                }
                else
                {
                    log($"[{id}] 内容有变化或无法确认本机包来源，下载整包。");
                }
            }

            planned.AddRange(assets);
        }

        return planned;
    }

    internal static string ExtractionMarker(string directory, string id) =>
        Path.Combine(directory, $".vanta-incomplete-{id}");

    private static string? ReadSourceVersion(string path, string prefix)
    {
        try
        {
            using var reader = File.OpenText(path);
            var header = reader.ReadLine()?.Trim();
            if (header is not null && header.StartsWith(prefix, StringComparison.Ordinal))
            {
                var version = header[prefix.Length..];
                return IsPackageVersion(version) ? version : null;
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            // 找不到可信的包来源时，由升级计划重新下载扩展。
        }
        return null;
    }

    private static bool IsPackageVersion(string version) =>
        Version.TryParse(version, out var parsed) && parsed.Build >= 0 && parsed.Revision < 0 && parsed.ToString() == version;

    private static IReadOnlyList<UpdateService.ReleaseAsset> GetPackageAssets(
        UpdateService.UpdateInfo release, string package, bool requireComplete = true)
    {
        var stem = $"{package}-v{release.LatestVersion.TrimStart('v', 'V')}.7z";
        var assets = release.Assets.Where(a =>
            a.Name.Equals(stem, StringComparison.OrdinalIgnoreCase) ||
            (a.Name.Length == stem.Length + 4 && a.Name.StartsWith(stem + ".", StringComparison.OrdinalIgnoreCase)
                && a.Name.AsSpan(stem.Length + 1).IndexOfAnyExceptInRange('0', '9') < 0))
            .OrderBy(a => a.Name, StringComparer.OrdinalIgnoreCase)
            .ToList();
        if (assets.Count == 1 && assets[0].Size > 0 && assets[0].Name.Equals(stem, StringComparison.OrdinalIgnoreCase))
        {
            return assets;
        }
        for (var i = 0; i < assets.Count; i++)
        {
            if (assets[i].Size <= 0 || !assets[i].Name.Equals($"{stem}.{i + 1:D3}", StringComparison.OrdinalIgnoreCase))
            {
                return requireComplete
                    ? throw new InvalidDataException($"{stem} 归档的分卷清单不完整或重复。")
                    : [];
            }
        }
        return assets;
    }

    private static bool SamePackage(IReadOnlyList<UpdateService.ReleaseAsset> latest, IReadOnlyList<UpdateService.ReleaseAsset> source) =>
        latest.Count == source.Count && latest.Zip(source).All(pair =>
            pair.First.Size == pair.Second.Size
            && pair.First.Sha256 is { Length: 64 } sha256 && sha256.All(Uri.IsHexDigit)
            && sha256.Equals(pair.Second.Sha256, StringComparison.OrdinalIgnoreCase));
}
