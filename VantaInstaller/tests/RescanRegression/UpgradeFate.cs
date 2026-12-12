using System.IO;
using System.Text.Json;
using Vanta.Core.Services;

internal static class UpgradeFate
{
    private sealed record FileSample(string Path, string Content);
    private sealed record Case(
        string Name, string[]? Omit = null, FileSample[]? Write = null, string[]? HideRelease = null,
        string? ChangeDigest = null, string[]? ChangeDigests = null,
        string? OmitLatestAsset = null, string? OmitDownload = null,
        bool? ProbeMatches = null, bool ProbeThrows = false, string? ProbeReason = null);
    private sealed record Sample(
        UpdateService.UpdateInfo Latest, UpdateService.UpdateInfo[] Sources,
        FileSample[] Installed, string[] Cache, Case[] Cases);

    public static async Task RunAsync(string samplePath)
    {
        var sample = JsonSerializer.Deserialize<Sample>(File.ReadAllText(samplePath),
            new JsonSerializerOptions(JsonSerializerDefaults.Web))!;
        foreach (var test in sample.Cases)
        {
            var root = Directory.CreateTempSubdirectory("vanta-upgrade-fate-");
            try
            {
                await RunCaseAsync(sample, test, root.FullName);
            }
            finally
            {
                root.Delete(recursive: true);
            }
        }
    }

    private static async Task RunCaseAsync(Sample sample, Case test, string root)
    {
        var installDirectory = Directory.CreateDirectory(Path.Combine(root, "已安装")).FullName;
        var cacheDirectory = Directory.CreateDirectory(Path.Combine(root, "下载缓存")).FullName;
        foreach (var file in sample.Installed.Where(file => test.Omit?.Contains(file.Path) != true).Concat(test.Write ?? []))
        {
            var path = Path.Combine(installDirectory, file.Path);
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            File.WriteAllText(path, file.Content);
        }

        var latest = sample.Latest with
        {
            Assets = sample.Latest.Assets.Where(a => a.Name != test.OmitLatestAsset).Select(a =>
                (test.ChangeDigest == a.Name || test.ChangeDigests?.Contains(a.Name) == true)
                    ? a with { Sha256 = new string('1', 64) } : a).ToList(),
        };
        List<string> probes = [];
        UpgradePackageContentProbe.PackageContentComparer? comparer = null;
        if (test.ProbeMatches is not null || test.ProbeThrows || test.ProbeReason is not null)
        {
            comparer = (_, _, id, _, _) =>
            {
                probes.Add(id);
                if (test.ProbeThrows)
                {
                    throw new IOException("模拟远端归档不可读");
                }
                return Task.FromResult(new PackageContentProbeResult(
                    test.ProbeMatches == true, test.ProbeReason));
            };
        }
        List<string> requests = [];
        IReadOnlyList<UpdateService.ReleaseAsset> planned;
        try
        {
            planned = await UpgradePackagePlanner.PlanAsync(latest, installDirectory, _ => { }, loadRelease: (version, _) =>
            {
                requests.Add(version);
                return Task.FromResult(test.HideRelease?.Contains(version) == true
                    ? null : sample.Sources.SingleOrDefault(release => release.LatestVersion == $"v{version}"));
            }, contentComparer: comparer);
        }
        catch (InvalidDataException)
        {
            Console.WriteLine($"{test.Name} invalid-volume-list");
            return;
        }

        // 用显式归档清单扫描下载目录，保留实际场景中的旧包和中断分卷。
        var names = planned.Select(asset => asset.Name).ToHashSet(StringComparer.OrdinalIgnoreCase);
        foreach (var name in names.Where(name => name != test.OmitDownload).Concat(sample.Cache))
        {
            File.WriteAllText(Path.Combine(cacheDirectory, name), "");
        }
        var scan = PackageScanner.Scan(cacheDirectory, allowMissingBase: true, archiveNames: names);
        var downloads = string.Join(',', planned.Select(asset => asset.Name.Split("-v", 2)[0][..2] + asset.Name.Split(".7z", 2)[1]));
        var bytes = planned.Sum(asset => asset.Size);
        var installs = scan.CanInstall ? string.Join(',', scan.Packages.Select(package => package.Id)) : "missing-download";
        var probeText = probes.Count == 0 ? "" : $" probe={string.Join(',', probes)}";
        Console.WriteLine($"{test.Name} releases={string.Join(',', requests)} download={downloads} bytes={bytes} install={installs}{probeText}");
    }
}
