using System.Diagnostics;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.Json;
using Vanta.Core.Services;

internal static class UpgradeContentProbeFate
{
    private sealed record FileSample(string Path, string Content);
    private sealed record Case(
        string Name, string Package, FileSample[] Installed, FileSample[] Archive,
        bool Split = false, string? Variant = null, bool Large = false);
    private sealed record Sample(Case[] Cases);

    public static async Task RunAsync(string samplePath)
    {
        var sample = JsonSerializer.Deserialize<Sample>(File.ReadAllText(samplePath),
            new JsonSerializerOptions(JsonSerializerDefaults.Web))!;
        foreach (var test in sample.Cases)
        {
            var root = Directory.CreateTempSubdirectory("vanta-probe-fate-");
            try
            {
                Console.WriteLine($"{test.Name} {(await RunCaseAsync(test, root.FullName) ? "match" : "different")}");
            }
            finally
            {
                root.Delete(recursive: true);
            }
        }
    }

    private static async Task<bool> RunCaseAsync(Case test, string root)
    {
        var installDirectory = Directory.CreateDirectory(Path.Combine(root, "已安装")).FullName;
        WriteFiles(installDirectory, test.Installed);

        var stage = Directory.CreateDirectory(Path.Combine(root, "归档内容")).FullName;
        WriteFiles(stage, test.Archive);
        if (test.Large)
        {
            // 6 MiB 固定伪随机内容不可压缩，确保归档大于探测窗口并进入头尾读取路径。
            var large = new byte[6 * 1024 * 1024];
            new Random(12345).NextBytes(large);
            File.WriteAllBytes(Path.Combine(installDirectory, "large.bin"), large);
            File.WriteAllBytes(Path.Combine(stage, "large.bin"), large);
        }
        var archivePath = Path.Combine(root, "sample.7z");
        CreateArchive(stage, archivePath);

        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        var port = ((IPEndPoint)listener.LocalEndpoint).Port;
        using var stop = new CancellationTokenSource(TimeSpan.FromSeconds(60));
        var routes = new Dictionary<string, byte[]>(StringComparer.Ordinal);
        List<UpdateService.ReleaseAsset> assets;
        var stem = test.Package switch
        {
            "03" when test.Variant == "fasterwhisper" => "03-mpv-fasterwhisper-addon-v1.0.0.7z",
            "03" => "03-mpv-qwen-asr-v1.0.0.7z",
            _ => "02-mpv-extras-v1.0.0.7z",
        };
        if (test.Split)
        {
            var data = await File.ReadAllBytesAsync(archivePath);
            var cut = Math.Max(1, Math.Min(1 * 1024 * 1024, data.Length / 2));
            var first = data[..cut];
            var second = data[cut..];
            routes[$"/{stem}.001"] = first;
            routes[$"/{stem}.002"] = second;
            assets =
            [
                new($"{stem}.001", $"http://127.0.0.1:{port}/{stem}.001", first.Length, null),
                new($"{stem}.002", $"http://127.0.0.1:{port}/{stem}.002", second.Length, null),
            ];
        }
        else
        {
            var data = await File.ReadAllBytesAsync(archivePath);
            routes[$"/{stem}"] = data;
            assets = [new(stem, $"http://127.0.0.1:{port}/{stem}", data.Length, null)];
        }

        var server = ServeAsync(listener, routes, stop.Token);
        try
        {
            var result = await UpgradePackageContentProbe.MatchesInstalledAsync(
                assets, installDirectory, test.Package, _ => { }, stop.Token);
            return result.Matches;
        }
        finally
        {
            stop.Cancel();
            listener.Stop();
            try
            {
                await server.WaitAsync(TimeSpan.FromSeconds(5));
            }
            catch
            {
                // 测试收尾时连接可能已被取消，不影响判定结果。
            }
        }
    }

    private static void WriteFiles(string directory, IEnumerable<FileSample> files)
    {
        foreach (var file in files)
        {
            var path = Path.Combine(directory, file.Path);
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            File.WriteAllText(path, file.Content, new UTF8Encoding(false));
        }
    }

    private static void CreateArchive(string stage, string archivePath)
    {
        var sevenZip = Path.Combine(Directory.GetCurrentDirectory(), "7z.exe");
        if (!File.Exists(sevenZip))
        {
            throw new FileNotFoundException("找不到仓库根目录的 7z.exe", sevenZip);
        }

        var psi = new ProcessStartInfo
        {
            FileName = sevenZip,
            WorkingDirectory = stage,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
            StandardOutputEncoding = Encoding.UTF8,
            StandardErrorEncoding = Encoding.UTF8,
        };
        foreach (var argument in new[] { "a", "-t7z", "-mx=1", "-bd", archivePath, "." })
        {
            psi.ArgumentList.Add(argument);
        }

        using var process = Process.Start(psi) ?? throw new InvalidOperationException("无法启动 7z 建包。");
        var stdout = process.StandardOutput.ReadToEnd();
        var stderr = process.StandardError.ReadToEnd();
        process.WaitForExit();
        if (process.ExitCode != 0)
        {
            throw new InvalidOperationException($"7z 建包失败：{stderr}{stdout}");
        }
    }

    private static async Task ServeAsync(
        TcpListener listener,
        IReadOnlyDictionary<string, byte[]> routes,
        CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            TcpClient client;
            try
            {
                client = await listener.AcceptTcpClientAsync(ct);
            }
            catch (OperationCanceledException)
            {
                return;
            }
            catch (SocketException) when (ct.IsCancellationRequested)
            {
                return;
            }

            _ = Task.Run(async () =>
            {
                using (client)
                await using (var stream = client.GetStream())
                {
                    var reader = new StreamReader(stream, Encoding.ASCII, leaveOpen: true);
                    var request = await reader.ReadLineAsync(ct);
                    var range = "";
                    string? line;
                    while (!string.IsNullOrEmpty(line = await reader.ReadLineAsync(ct)))
                    {
                        if (line.StartsWith("Range:", StringComparison.OrdinalIgnoreCase))
                        {
                            range = line["Range:".Length..].Trim();
                        }
                    }

                    var path = request?.Split(' ').ElementAtOrDefault(1) ?? "/";
                    if (!routes.TryGetValue(path, out var data))
                    {
                        await WriteResponseAsync(stream,
                            "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                            ReadOnlyMemory<byte>.Empty, ct);
                        return;
                    }

                    var (from, to) = ParseRange(range, data.Length);
                    var body = data.AsMemory((int)from, (int)(to - from + 1));
                    var header = $"HTTP/1.1 206 Partial Content\r\nContent-Length: {body.Length}\r\n" +
                                 $"Content-Range: bytes {from}-{to}/{data.Length}\r\n" +
                                 "Accept-Ranges: bytes\r\nConnection: close\r\n\r\n";
                    await WriteResponseAsync(stream, header, body, ct);
                }
            }, ct);
        }
    }

    private static (long From, long To) ParseRange(string header, long length)
    {
        if (!header.StartsWith("bytes=", StringComparison.OrdinalIgnoreCase))
        {
            return (0, length - 1);
        }
        var parts = header["bytes=".Length..].Split('-', 2);
        var from = long.Parse(parts[0]);
        var to = string.IsNullOrEmpty(parts[1]) ? length - 1 : long.Parse(parts[1]);
        return (from, Math.Min(to, length - 1));
    }

    private static async Task WriteResponseAsync(
        NetworkStream stream,
        string header,
        ReadOnlyMemory<byte> body,
        CancellationToken ct)
    {
        await stream.WriteAsync(Encoding.ASCII.GetBytes(header), ct);
        if (!body.IsEmpty)
        {
            await stream.WriteAsync(body, ct);
        }
        await stream.FlushAsync(ct);
    }
}
