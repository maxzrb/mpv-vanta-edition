namespace Vanta.Core.Services;

// 所有分包先解压至同一暂存目录，替换时记录旧文件，失败后逆序恢复。
internal sealed class UpgradeFiles : IDisposable
{
    private readonly string root;
    private readonly List<(string Destination, string? Previous)> applied = [];
    private bool committed;
    public string Work { get; }
    public string Stage => Path.Combine(Work, "new");

    public UpgradeFiles(string directory)
    {
        root = Path.GetFullPath(directory);
        Work = Path.Combine(root, "tmp", "upgrade-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(Stage);
    }

    public void Apply(CancellationToken ct)
    {
        foreach (var source in Directory.EnumerateFiles(Stage, "*", SearchOption.AllDirectories))
        {
            ct.ThrowIfCancellationRequested();
            var relative = Path.GetRelativePath(Stage, source);
            var destination = Path.Combine(root, relative);
            if (File.Exists(destination) && (relative.StartsWith("portable_config\\files\\", StringComparison.OrdinalIgnoreCase) ||
                relative.Equals("portable_config\\input.conf", StringComparison.OrdinalIgnoreCase) ||
                relative.Equals("portable_config\\script-opts\\sub_qwen.conf", StringComparison.OrdinalIgnoreCase) ||
                relative.Equals("portable_config\\script-opts\\audio_passthrough.conf", StringComparison.OrdinalIgnoreCase))) continue;
            Directory.CreateDirectory(Path.GetDirectoryName(destination)!);
            string? saved = null;
            if (File.Exists(destination))
            {
                saved = Path.Combine(Work, "old", relative);
                Directory.CreateDirectory(Path.GetDirectoryName(saved)!);
                File.Replace(source, destination, saved);
            }
            else File.Move(source, destination);
            applied.Add((destination, saved));
        }
    }

    public void Commit() => committed = true;

    public void Dispose()
    {
        if (!committed)
        {
            foreach (var (destination, previous) in applied.AsEnumerable().Reverse())
            {
                if (previous is null) File.Delete(destination);
                else File.Move(previous, destination, true);
            }
        }
        Directory.Delete(Work, true);
    }
}
