using System.Diagnostics;
using System.Globalization;
using System.Net.Http.Headers;
using System.Runtime.InteropServices;
using System.Text;
using Microsoft.Win32.SafeHandles;

namespace Vanta.Core.Services;

/// <summary>归档内容探测结果。Matches 为 true 表示本机文件与远端归档内容一致。</summary>
public sealed record PackageContentProbeResult(bool Matches, string? Reason);

/// <summary>
/// 一键升级内容核对器。摘要不同时只读取远端 7z 的头尾元数据，列出归档内文件，
/// 再与本机文件大小和 CRC-32 对照，避免因仅改版本说明而重新压缩时下载整包。
/// </summary>
public static class UpgradePackageContentProbe
{
    public delegate Task<PackageContentProbeResult> PackageContentComparer(
        IReadOnlyList<UpdateService.ReleaseAsset> assets,
        string installDirectory,
        string packageId,
        Action<string> log,
        CancellationToken ct);

    private const int HeaderBytes = 32;
    private const int TailBytes = 4 * 1024 * 1024;
    private const uint FsctlSetSparse = 0x000900C4;
    private static readonly IReadOnlyList<DownloadMirror> RangeMirrors =
    [
        MirrorRegistry.Find("modelscope")!,
        MirrorRegistry.Find("official")!,
    ];

    public static async Task<PackageContentProbeResult> MatchesInstalledAsync(
        IReadOnlyList<UpdateService.ReleaseAsset> assets,
        string installDirectory,
        string packageId,
        Action<string> log,
        CancellationToken ct = default)
    {
        if (assets.Count == 0 || assets.Any(asset => asset.Size <= 0 || string.IsNullOrWhiteSpace(asset.Url)))
        {
            return new(false, "新版归档地址或大小不完整");
        }
        var qwen = packageId == "03"
            && assets.Any(asset => asset.Name.Contains("qwen-asr", StringComparison.OrdinalIgnoreCase));

        var probePath = Path.Combine(Path.GetTempPath(), "VantaInstaller", "probe", $"{Guid.NewGuid():N}.7z");
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(probePath)!);
            var error = await CreateSparseArchiveAsync(assets, probePath, ct).ConfigureAwait(false);
            if (error is not null)
            {
                return new(false, error);
            }

            var entries = await ListArchiveAsync(probePath, ct).ConfigureAwait(false);
            if (entries.Count == 0)
            {
                return new(false, "归档清单为空");
            }
            return await Task.Run(() => CompareInstalled(entries, installDirectory, packageId, qwen, log, ct), ct)
                .ConfigureAwait(false);
        }
        catch (OperationCanceledException) when (ct.IsCancellationRequested)
        {
            throw;
        }
        catch (OperationCanceledException)
        {
            return new(false, "读取归档超时");
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or HttpRequestException
            or InvalidOperationException or FormatException or OverflowException)
        {
            return new(false, $"读取归档内容失败：{ex.Message}");
        }
        finally
        {
            try
            {
                if (File.Exists(probePath))
                {
                    File.Delete(probePath);
                }
            }
            catch
            {
                // 临时探测文件清理失败不影响升级判断。
            }
        }
    }

    /// <summary>
    /// 生成仅包含归档头尾的稀疏临时文件。7z 读取清单只需要起始头和尾部目录，
    /// 不会读取已压缩的数据区，因此联机核对只产生几 MB 流量。
    /// </summary>
    private static async Task<string?> CreateSparseArchiveAsync(
        IReadOnlyList<UpdateService.ReleaseAsset> assets,
        string probePath,
        CancellationToken ct)
    {
        long totalSize = 0;
        foreach (var asset in assets)
        {
            totalSize = checked(totalSize + asset.Size);
        }
        if (totalSize <= HeaderBytes)
        {
            return "归档过小，无法读取清单";
        }

        using var http = CreateHttpClient();
        using var stream = new FileStream(probePath, FileMode.CreateNew, FileAccess.ReadWrite, FileShare.Read);
        if (!TrySetSparse(stream))
        {
            return "临时目录不支持稀疏文件";
        }
        stream.SetLength(totalSize);

        // 小归档直接取完整内容，避免头尾范围在分卷边界重叠时留下空洞。
        if (totalSize <= TailBytes)
        {
            long position = 0;
            foreach (var asset in assets)
            {
                var data = await GetRangeAsync(http, asset.Url, asset.Size, 0, asset.Size - 1, ct)
                    .ConfigureAwait(false);
                stream.Position = position;
                await stream.WriteAsync(data, ct).ConfigureAwait(false);
                position += data.LongLength;
            }
            await stream.FlushAsync(ct).ConfigureAwait(false);
            return null;
        }

        var head = await GetRangeAsync(http, assets[0].Url, assets[0].Size, 0, HeaderBytes - 1, ct)
            .ConfigureAwait(false);
        stream.Position = 0;
        await stream.WriteAsync(head, ct).ConfigureAwait(false);

        var tailLength = (int)Math.Min(TailBytes, totalSize);
        var last = assets[^1];
        var lastStart = Math.Max(0, last.Size - tailLength);
        var tail = await GetRangeAsync(http, last.Url, last.Size, lastStart, last.Size - 1, ct)
            .ConfigureAwait(false);
        stream.Position = totalSize - tail.LongLength;
        await stream.WriteAsync(tail, ct).ConfigureAwait(false);
        await stream.FlushAsync(ct).ConfigureAwait(false);
        return null;
    }

    private static HttpClient CreateHttpClient()
    {
        var http = new HttpClient { Timeout = TimeSpan.FromSeconds(120) };
        http.DefaultRequestHeaders.UserAgent.ParseAdd(UpdateService.ClientUserAgent);
        return http;
    }

    private static async Task<byte[]> GetRangeAsync(
        HttpClient http,
        string originalUrl,
        long expectedSize,
        long from,
        long to,
        CancellationToken ct)
    {
        Exception? lastError = null;
        var attempted = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var mirror in RangeMirrors)
        {
            var url = mirror.Resolve(originalUrl);
            if (!attempted.Add(url))
            {
                continue;
            }
            try
            {
                return await GetRangeFromUrlAsync(http, url, expectedSize, from, to, ct).ConfigureAwait(false);
            }
            catch (Exception ex) when (ex is HttpRequestException or IOException or InvalidOperationException
                or OperationCanceledException && !ct.IsCancellationRequested)
            {
                lastError = ex;
            }
        }
        throw new IOException($"ModelScope 与官方直连均无法读取归档范围：{lastError?.Message}", lastError);
    }

    private static async Task<byte[]> GetRangeFromUrlAsync(
        HttpClient http,
        string url,
        long expectedSize,
        long from,
        long to,
        CancellationToken ct)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, url);
        request.Headers.Range = new RangeHeaderValue(from, to);
        request.Headers.AcceptEncoding.ParseAdd("identity");
        using var response = await http.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, ct)
            .ConfigureAwait(false);
        if ((int)response.StatusCode != 206)
        {
            throw new InvalidOperationException($"远端不支持范围请求（HTTP {(int)response.StatusCode}）");
        }

        var range = response.Content.Headers.ContentRange;
        if (range?.From != from || range.To != to || range.Length != expectedSize)
        {
            throw new IOException("远端返回的范围与请求不一致");
        }

        var data = await response.Content.ReadAsByteArrayAsync(ct).ConfigureAwait(false);
        var expected = checked((int)(to - from + 1));
        if (data.Length != expected)
        {
            throw new IOException($"远端返回 {data.Length} 字节，预期 {expected} 字节");
        }
        return data;
    }

    private static async Task<IReadOnlyList<ArchiveEntry>> ListArchiveAsync(string path, CancellationToken ct)
    {
        var sevenZip = new SevenZipService();
        var exe = await sevenZip.LocateAsync().ConfigureAwait(false);
        var psi = new ProcessStartInfo
        {
            FileName = exe,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };
        psi.ArgumentList.Add("l");
        psi.ArgumentList.Add("-sccUTF-8");
        psi.ArgumentList.Add("-slt");
        psi.ArgumentList.Add("-bd");
        psi.ArgumentList.Add(path);

        using var process = Process.Start(psi) ?? throw new InvalidOperationException("无法启动 7z 进程。");
        var stdout = process.StandardOutput.ReadToEndAsync(ct);
        var stderr = process.StandardError.ReadToEndAsync(ct);
        await process.WaitForExitAsync(ct).ConfigureAwait(false);
        var output = await stdout.ConfigureAwait(false);
        var error = await stderr.ConfigureAwait(false);
        if (process.ExitCode != 0)
        {
            throw new InvalidOperationException($"7z 无法读取归档清单：{error.Trim()}");
        }
        return ParseEntries(output);
    }

    private static IReadOnlyList<ArchiveEntry> ParseEntries(string output)
    {
        var entries = new List<ArchiveEntry>();
        string? path = null;
        long? size = null;
        uint? crc = null;
        var isDirectory = false;
        var isArchive = false;

        void Flush()
        {
            if (!isArchive && path is not null && !isDirectory)
            {
                // 缺少大小或 CRC 的文件条目也保留，比较阶段会明确判为不一致。
                // 7z 对 0 字节文件通常省略 CRC，按标准空文件 CRC=0 处理。
                var entrySize = size ?? -1;
                var entryCrc = crc ?? (entrySize == 0 ? 0u : null);
                entries.Add(new ArchiveEntry(path, entrySize, entryCrc));
            }
            path = null;
            size = null;
            crc = null;
            isDirectory = false;
            isArchive = false;
        }

        foreach (var rawLine in output.Split('\n'))
        {
            var line = rawLine.TrimEnd('\r');
            if (line.Length == 0)
            {
                Flush();
                continue;
            }
            var separator = line.IndexOf(" = ", StringComparison.Ordinal);
            if (separator < 0)
            {
                continue;
            }
            var key = line[..separator];
            var value = line[(separator + 3)..];
            switch (key)
            {
                case "Path":
                    path = value;
                    break;
                case "Size":
                    if (long.TryParse(value, NumberStyles.None, CultureInfo.InvariantCulture, out var parsedSize))
                    {
                        size = parsedSize;
                    }
                    break;
                case "CRC":
                    if (uint.TryParse(value, NumberStyles.HexNumber, CultureInfo.InvariantCulture, out var parsedCrc))
                    {
                        crc = parsedCrc;
                    }
                    break;
                case "Attributes":
                    isDirectory = value.Contains('D');
                    break;
                case "Type":
                    isArchive = value.Equals("7z", StringComparison.OrdinalIgnoreCase);
                    break;
            }
        }
        Flush();
        return entries;
    }

    private static PackageContentProbeResult CompareInstalled(
        IReadOnlyList<ArchiveEntry> entries,
        string installDirectory,
        string packageId,
        bool qwen,
        Action<string> log,
        CancellationToken ct)
    {
        var root = Path.TrimEndingDirectorySeparator(Path.GetFullPath(installDirectory));
        var rootPrefix = root.EndsWith(Path.DirectorySeparatorChar)
            ? root : root + Path.DirectorySeparatorChar;
        if (!Directory.Exists(root))
        {
            return new(false, "安装目录不存在");
        }

        var checkedCount = 0;
        var versionOnly = 0;
        var laterPackageFiles = 0;
        foreach (var entry in entries)
        {
            ct.ThrowIfCancellationRequested();
            var relative = entry.Path.Replace('/', '\\').TrimStart('\\');
            if (relative.Length == 0)
            {
                continue;
            }
            if (Path.IsPathRooted(relative)
                || relative.Split('\\', StringSplitOptions.RemoveEmptyEntries).Contains("..", StringComparer.Ordinal))
            {
                return new(false, $"归档包含非法路径：{entry.Path}");
            }

            var local = Path.GetFullPath(Path.Combine(root, relative));
            if (!local.StartsWith(rootPrefix, StringComparison.OrdinalIgnoreCase))
            {
                return new(false, $"归档路径越过安装目录：{entry.Path}");
            }

            // sub-qwen.lua 同时存在于 03 和 04，安装顺序决定由 04 最终覆盖。
            // 03 的副本不作为最终目录判据，否则 04 单独更新时会再次误报 03 变化。
            if (qwen && relative.Equals("portable_config\\scripts\\sub-qwen.lua",
                    StringComparison.OrdinalIgnoreCase))
            {
                laterPackageFiles++;
                continue;
            }

            // 版本说明只是横幅，不参与功能校验；缺失或新旧长度不同都不应触发整包下载。
            if (IsVersionMarker(packageId, qwen, relative, entry.Size))
            {
                versionOnly++;
                continue;
            }

            var file = new FileInfo(local);
            if (!file.Exists || file.Length != entry.Size)
            {
                return new(false, $"本机文件缺失或大小不同：{relative}");
            }

            if (entry.Crc is null)
            {
                return new(false, $"归档缺少校验值：{relative}");
            }
            if (Crc32.Compute(local, ct) != entry.Crc.Value)
            {
                return new(false, $"本机文件内容不同：{relative}");
            }
            checkedCount++;
            if (checkedCount % 1000 == 0)
            {
                log($"[{packageId}] 已核对 {checkedCount}/{entries.Count} 个文件…");
            }
        }

        var detail = versionOnly > 0
            ? $"{checkedCount} 个文件一致，{versionOnly} 个版本说明文件不同或缺失"
            : $"{checkedCount} 个文件完全一致";
        if (laterPackageFiles > 0)
        {
            detail += $"，{laterPackageFiles} 个共存文件由 04 覆盖";
        }
        return new(true, detail);
    }

    private static bool IsVersionMarker(string packageId, bool qwen, string relativePath, long size) =>
        size <= 8192
        && (packageId == "02" && relativePath.Equals("EXTRAS-README.txt", StringComparison.OrdinalIgnoreCase)
            || packageId == "03" && qwen
            && relativePath.Equals("Qwen-ASR\\PACKAGE.txt", StringComparison.OrdinalIgnoreCase)
            || packageId == "03" && !qwen
            && relativePath.Equals("README-FasterWhisper扩展包.txt", StringComparison.OrdinalIgnoreCase));

    private static bool TrySetSparse(FileStream stream)
    {
        try
        {
            return DeviceIoControl(stream.SafeFileHandle, FsctlSetSparse, IntPtr.Zero, 0,
                IntPtr.Zero, 0, out _, IntPtr.Zero);
        }
        catch
        {
            return false;
        }
    }

    [DllImport("kernel32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool DeviceIoControl(
        SafeFileHandle hDevice,
        uint dwIoControlCode,
        IntPtr lpInBuffer,
        uint nInBufferSize,
        IntPtr lpOutBuffer,
        uint nOutBufferSize,
        out uint lpBytesReturned,
        IntPtr lpOverlapped);

    private sealed record ArchiveEntry(string Path, long Size, uint? Crc);
}
