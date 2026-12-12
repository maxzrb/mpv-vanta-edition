using System.Text.Json;

namespace Vanta.Core.Services;

/// <summary>
/// 检查更新服务：优先读取 ModelScope 数据集目录，失败时回退 GitHub Releases API。
/// </summary>
public static class UpdateService
{
    /// <summary>仓库（改为新名 mpv-vanta-edition）</summary>
    public const string Repo = "maxzrb/mpv-vanta-edition";

    private const string ModelScopeDataset = "AerithDream/mpv-vanta-edition";
    private const string ModelScopeTreeApi =
        $"https://modelscope.cn/api/v1/datasets/{ModelScopeDataset}/repo/tree?Revision=master&Root=";

    /// <summary>统一 HTTP 客户端标识。</summary>
    internal const string ClientUserAgent = "VantaInstaller/0.3.19";

    /// <summary>检查结果</summary>
    public sealed record UpdateInfo(
        string LatestVersion,
        string ReleaseUrl,
        string PublishedAt,
        IReadOnlyList<ReleaseAsset> Assets)
    {
        public IReadOnlyList<string> AssetNames => Assets.Select(a => a.Name).ToList();

        /// <summary>是否有可用更新（对比本地包版本）</summary>
        public bool HasNewer(string? currentVersion) =>
            !string.IsNullOrWhiteSpace(currentVersion)
            && !string.Equals(TrimV(currentVersion), TrimV(LatestVersion), StringComparison.OrdinalIgnoreCase)
            && UpdateService.CompareVersions(TrimV(LatestVersion), TrimV(currentVersion)) > 0;

        private static string TrimV(string v) => v.TrimStart('v', 'V');
    }

    /// <summary>Release 资产</summary>
    public sealed record ReleaseAsset(string Name, string Url, long Size, string? Sha256)
    {
        public string SizeText => Models.VantaPackage.FormatSize(Size);
    }

    /// <summary>VantaInstaller 自身更新信息</summary>
    public sealed record InstallerUpdateInfo(
        string LatestVersion,
        string ReleaseUrl,
        string AssetUrl,
        long AssetSize,
        string? Sha256 = null);

    /// <summary>
    /// 检查 VantaInstaller 自身是否有更新：
    /// 从最新正式 Release 中找 VantaInstaller-win-x64-v*.exe 资产，
    /// 与当前安装器版本比较；无更新或网络异常返回 null。
    /// </summary>
    public static async Task<InstallerUpdateInfo?> CheckInstallerUpdateAsync(
        string? currentVersion,
        CancellationToken ct = default)
    {
        if (string.IsNullOrWhiteSpace(currentVersion))
        {
            return null;
        }

        var info = await CheckLatestAsync(ct);
        if (info is null)
        {
            return null;
        }

        var asset = info.Assets.FirstOrDefault(a =>
            a.Name.StartsWith("VantaInstaller-win-x64-", StringComparison.OrdinalIgnoreCase)
            && a.Name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase));
        if (asset is null)
        {
            return null;
        }

        var version = ParseInstallerVersion(asset.Name);
        if (version is null)
        {
            return null;
        }

        var cur = currentVersion.Trim().TrimStart('v', 'V');
        if (CompareVersions(version, cur) <= 0)
        {
            return null;
        }

        return new InstallerUpdateInfo(version, info.ReleaseUrl, asset.Url, asset.Size, asset.Sha256);
    }

    /// <summary>从资产名解析安装器版本：VantaInstaller-win-x64-v0.3.2.exe → 0.3.2</summary>
    private static string? ParseInstallerVersion(string assetName)
    {
        const string marker = "VantaInstaller-win-x64-v";
        var idx = assetName.IndexOf(marker, StringComparison.OrdinalIgnoreCase);
        if (idx < 0)
        {
            return null;
        }

        var versionPart = assetName[(idx + marker.Length)..].TrimStart('v', 'V');
        var exeIdx = versionPart.IndexOf(".exe", StringComparison.OrdinalIgnoreCase);
        if (exeIdx > 0)
        {
            versionPart = versionPart[..exeIdx];
        }

        var parts = versionPart.Split('.');
        return parts.Length == 3 && parts.All(p => int.TryParse(p, out _))
            ? versionPart
            : null;
    }

    /// <summary>简单语义化版本比较：1.4.2 &gt; 1.4.1</summary>
    internal static int CompareVersions(string a, string b)
    {
        var pa = a.Split('.', '-').Select(s => int.TryParse(s, out var n) ? n : 0).ToArray();
        var pb = b.Split('.', '-').Select(s => int.TryParse(s, out var n) ? n : 0).ToArray();
        for (int i = 0; i < Math.Max(pa.Length, pb.Length); i++)
        {
            var x = i < pa.Length ? pa[i] : 0;
            var y = i < pb.Length ? pb[i] : 0;
            if (x != y)
            {
                return x.CompareTo(y);
            }
        }
        return 0;
    }

    /// <summary>
    /// 查询最新 Release（仅正式版，非草稿/预发布）。
    /// </summary>
    public static async Task<UpdateInfo?> CheckLatestAsync(CancellationToken ct = default)
        => await CheckReleaseEndpointAsync("latest", ct);

    /// <summary>按版本查询正式 Release，供安装前读取资产 SHA-256（ModelScope 优先、GitHub 兜底）。</summary>
    public static async Task<UpdateInfo?> CheckVersionAsync(string version, CancellationToken ct = default)
    {
        var normalized = version.Trim().TrimStart('v', 'V');
        return await CheckReleaseEndpointAsync($"tags/v{normalized}", ct);
    }

    private static async Task<UpdateInfo?> CheckReleaseEndpointAsync(string endpoint, CancellationToken ct)
    {
        try
        {
            var modelScope = await CheckModelScopeEndpointAsync(endpoint, ct).ConfigureAwait(false);
            if (modelScope is not null)
            {
                return modelScope;
            }
        }
        catch (Exception ex) when (ex is HttpRequestException or IOException
            || ex is System.Text.Json.JsonException
            || ex is OperationCanceledException && !ct.IsCancellationRequested)
        {
            // ModelScope 目录不可读时回退 GitHub API，避免检查更新直接失败。
        }

        return await CheckGitHubReleaseEndpointAsync(endpoint, ct).ConfigureAwait(false);
    }

    /// <summary>
    /// 从 ModelScope 数据集目录读取 Release：发布目录按语义化版本排序，只接受含 01/04
    /// 必需包的完整版本。
    /// </summary>
    private static async Task<UpdateInfo?> CheckModelScopeEndpointAsync(string endpoint, CancellationToken ct)
    {
        if (string.Equals(endpoint, "latest", StringComparison.Ordinal))
        {
            var rootJson = await GetModelScopeTreeJsonAsync("", ct).ConfigureAwait(false);
            foreach (var version in ParseModelScopeVersionDirectories(rootJson))
            {
                var releaseJson = await GetModelScopeTreeJsonAsync($"v{version}", ct).ConfigureAwait(false);
                var info = ParseModelScopeRelease(version, releaseJson);
                if (info is not null)
                {
                    return info;
                }
            }
            return null;
        }

        const string tagPrefix = "tags/v";
        if (endpoint.StartsWith(tagPrefix, StringComparison.OrdinalIgnoreCase))
        {
            var version = endpoint[tagPrefix.Length..].Trim();
            if (!IsReleaseVersion(version))
            {
                return null;
            }
            var releaseJson = await GetModelScopeTreeJsonAsync($"v{version}", ct).ConfigureAwait(false);
            return ParseModelScopeRelease(version, releaseJson);
        }

        return null;
    }

    /// <summary>读取 ModelScope 数据集目录 JSON；Root 为空表示数据集根目录。</summary>
    private static async Task<string> GetModelScopeTreeJsonAsync(string root, CancellationToken ct)
    {
        using var http = new HttpClient { Timeout = TimeSpan.FromSeconds(15) };
        http.DefaultRequestHeaders.UserAgent.ParseAdd(ClientUserAgent);
        var url = ModelScopeTreeApi + Uri.EscapeDataString(root);
        using var response = await http.GetAsync(url, HttpCompletionOption.ResponseHeadersRead, ct)
            .ConfigureAwait(false);
        response.EnsureSuccessStatusCode();
        return await response.Content.ReadAsStringAsync(ct).ConfigureAwait(false);
    }

    /// <summary>解析数据集根目录中的版本目录，按版本号降序返回（忽略 README 等普通文件）。</summary>
    internal static IReadOnlyList<string> ParseModelScopeVersionDirectories(string json)
    {
        using var doc = JsonDocument.Parse(json);
        if (!TryGetModelScopeFiles(doc.RootElement, out var files))
        {
            return [];
        }

        return files
            .Where(file => file.Type.Equals("tree", StringComparison.OrdinalIgnoreCase))
            .Select(file => file.Name)
            .Where(name => name.StartsWith('v') && IsReleaseVersion(name[1..]))
            .Select(name => name[1..])
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .OrderByDescending(version => version, Comparer<string>.Create(CompareVersions))
            .ToList();
    }

    /// <summary>解析单个版本的目录清单；缺少 01 Base、02 Extras 或 04 Config 时视为未完成。</summary>
    internal static UpdateInfo? ParseModelScopeRelease(string version, string json)
    {
        if (!IsReleaseVersion(version))
        {
            return null;
        }

        using var doc = JsonDocument.Parse(json);
        if (!TryGetModelScopeFiles(doc.RootElement, out var files))
        {
            return null;
        }

        var blobs = files
            .Where(file => file.Type.Equals("blob", StringComparison.OrdinalIgnoreCase) && file.Size > 0)
            .ToList();
        var baseName = $"01-mpv-base-v{version}.7z";
        var extrasStem = $"02-mpv-extras-v{version}.7z";
        var configName = $"04-mpv-config-v{version}.7z";
        if (!blobs.Any(file => file.Name.Equals(baseName, StringComparison.OrdinalIgnoreCase))
            || !blobs.Any(file => file.Name.Equals(extrasStem, StringComparison.OrdinalIgnoreCase)
                || file.Name.StartsWith(extrasStem + ".", StringComparison.OrdinalIgnoreCase))
            || !blobs.Any(file => file.Name.Equals(configName, StringComparison.OrdinalIgnoreCase)))
        {
            return null;
        }

        var assets = blobs
            .OrderBy(file => file.Name, StringComparer.OrdinalIgnoreCase)
            .Select(file => new ReleaseAsset(
                file.Name,
                $"https://github.com/{Repo}/releases/download/v{version}/{file.Name}",
                file.Size,
                NormalizeSha256(file.Sha256)))
            .ToList();
        return new UpdateInfo(
            $"v{version}",
            $"https://github.com/{Repo}/releases/tag/v{version}",
            "",
            assets);
    }

    private static bool TryGetModelScopeFiles(JsonElement root, out List<ModelScopeFile> files)
    {
        files = [];
        if (root.TryGetProperty("Code", out var code)
            && code.TryGetInt32(out var codeValue) && codeValue != 200)
        {
            return false;
        }
        if (!root.TryGetProperty("Data", out var data)
            || !data.TryGetProperty("Files", out var array)
            || array.ValueKind != JsonValueKind.Array)
        {
            return false;
        }

        foreach (var item in array.EnumerateArray())
        {
            var name = item.TryGetProperty("Name", out var n) ? n.GetString() ?? "" : "";
            var type = item.TryGetProperty("Type", out var t) ? t.GetString() ?? "" : "";
            var size = item.TryGetProperty("Size", out var s) && s.TryGetInt64(out var sz) ? sz : 0L;
            var sha256 = item.TryGetProperty("Sha256", out var h) ? h.GetString() : null;
            if (name.Length > 0)
            {
                files.Add(new ModelScopeFile(name, type, size, sha256));
            }
        }
        return true;
    }

    private static bool IsReleaseVersion(string version) =>
        Version.TryParse(version, out var parsed)
        && parsed.Build >= 0
        && parsed.Revision < 0
        && parsed.ToString() == version;

    private static async Task<UpdateInfo?> CheckGitHubReleaseEndpointAsync(string endpoint, CancellationToken ct)
    {
        using var http = new HttpClient();
        http.DefaultRequestHeaders.UserAgent.ParseAdd(ClientUserAgent);
        http.DefaultRequestHeaders.Accept.ParseAdd("application/vnd.github+json");
        http.DefaultRequestHeaders.Add("X-GitHub-Api-Version", "2022-11-28");
        http.Timeout = TimeSpan.FromSeconds(15);

        var url = $"https://api.github.com/repos/{Repo}/releases/{endpoint}";
        var json = await http.GetStringAsync(url, ct);
        using var doc = JsonDocument.Parse(json);
        var root = doc.RootElement;

        var tag = root.TryGetProperty("tag_name", out var t) ? t.GetString() ?? "" : "";
        var html = root.TryGetProperty("html_url", out var h) ? h.GetString() ?? "" : "";
        var published = root.TryGetProperty("published_at", out var p) ? p.GetString() ?? "" : "";
        var assets = new List<ReleaseAsset>();
        if (root.TryGetProperty("assets", out var a) && a.ValueKind == JsonValueKind.Array)
        {
            foreach (var item in a.EnumerateArray())
            {
                var name = item.TryGetProperty("name", out var n) ? n.GetString() ?? "" : "";
                var assetUrl = item.TryGetProperty("browser_download_url", out var u) ? u.GetString() ?? "" : "";
                var size = item.TryGetProperty("size", out var s) && s.TryGetInt64(out var sz) ? sz : 0L;
                var digest = item.TryGetProperty("digest", out var d) ? d.GetString() : null;
                var sha256 = NormalizeSha256Digest(digest);
                if (!string.IsNullOrEmpty(name))
                {
                    assets.Add(new ReleaseAsset(name, assetUrl, size, sha256));
                }
            }
        }

        return new UpdateInfo(tag, html, published, assets);
    }

    private static string? NormalizeSha256Digest(string? digest)
    {
        const string prefix = "sha256:";
        if (string.IsNullOrWhiteSpace(digest)
            || !digest.StartsWith(prefix, StringComparison.OrdinalIgnoreCase))
        {
            return null;
        }

        return NormalizeSha256(digest[prefix.Length..]);
    }

    private static string? NormalizeSha256(string? value)
    {
        if (string.IsNullOrWhiteSpace(value))
        {
            return null;
        }

        value = value.Trim();
        return value.Length == 64 && value.All(Uri.IsHexDigit) ? value.ToUpperInvariant() : null;
    }

    private sealed record ModelScopeFile(string Name, string Type, long Size, string? Sha256);

    /// <summary>
    /// 从最新正式 Release 中找到镜像测速样本。
    /// 优先取 01 base 包（体积足够大，能填满测速采样窗口，避免小样本提前 EOF 导致数值失真）；
    /// 找不到时回退到体积最大的 .7z 资产。
    /// </summary>
    public static ReleaseAsset? FindProbeAsset(UpdateInfo info)
    {
        var archives = info.Assets
            .Where(asset => asset.Name.EndsWith(".7z", StringComparison.OrdinalIgnoreCase))
            .ToList();
        if (archives.Count == 0)
        {
            return null;
        }

        return archives.FirstOrDefault(asset =>
                   asset.Name.StartsWith("01-mpv-base-", StringComparison.OrdinalIgnoreCase))
               ?? archives.OrderByDescending(asset => asset.Size).First();
    }
}
