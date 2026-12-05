using System.IO;
using System.Text.Json;
using Vanta.Core.Services;

internal static class UpgradeFilesFate
{
    private sealed record FileSample(string Path, string Content);
    private sealed record Case(string Name, FileSample[] Files, FileSample[] Stage, FileSample[] Expect);
    private sealed record Sample(Case[] Cases);

    public static void Run(string samplePath)
    {
        var sample = JsonSerializer.Deserialize<Sample>(File.ReadAllText(samplePath),
            new JsonSerializerOptions(JsonSerializerDefaults.Web))!;
        foreach (var test in sample.Cases)
        {
            var root = Directory.CreateTempSubdirectory("vanta-upgrade-files-fate-");
            try
            {
                var install = Directory.CreateDirectory(Path.Combine(root.FullName, "已安装")).FullName;
                WriteFiles(install, test.Files);
                using var upgrade = new UpgradeFiles(install);
                WriteFiles(upgrade.Stage, test.Stage);
                upgrade.Apply(CancellationToken.None);
                upgrade.Commit();
                var passed = test.Expect.All(file =>
                    File.ReadAllText(Path.Combine(install, file.Path.Replace('/', Path.DirectorySeparatorChar))) == file.Content);
                Console.WriteLine($"{test.Name} {(passed ? "PASS" : "FAIL")}");
            }
            finally
            {
                root.Delete(recursive: true);
            }
        }
    }

    private static void WriteFiles(string root, IEnumerable<FileSample> files)
    {
        foreach (var file in files)
        {
            var path = Path.Combine(root, file.Path.Replace('/', Path.DirectorySeparatorChar));
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            File.WriteAllText(path, file.Content);
        }
    }
}
