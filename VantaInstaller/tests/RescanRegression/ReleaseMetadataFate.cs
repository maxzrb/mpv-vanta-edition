using System.IO;
using System.Text.Json;
using Vanta.Core.Services;

internal static class ReleaseMetadataFate
{
    private sealed record Case(string Name, string Kind, string? Version, JsonElement Json);
    private sealed record Sample(Case[] Cases);

    public static void Run(string samplePath)
    {
        var sample = JsonSerializer.Deserialize<Sample>(
            File.ReadAllText(samplePath),
            new JsonSerializerOptions(JsonSerializerDefaults.Web))!;
        foreach (var test in sample.Cases)
        {
            switch (test.Kind)
            {
                case "versions":
                    var versions = UpdateService.ParseModelScopeVersionDirectories(test.Json.GetRawText());
                    Console.WriteLine($"{test.Name} versions={string.Join(',', versions)}");
                    break;

                case "release":
                    var info = UpdateService.ParseModelScopeRelease(test.Version ?? "", test.Json.GetRawText());
                    if (info is null)
                    {
                        Console.WriteLine($"{test.Name} incomplete");
                        break;
                    }
                    var baseAsset = info.Assets.First(asset =>
                        asset.Name.StartsWith("01-mpv-base-", StringComparison.OrdinalIgnoreCase));
                    var configAsset = info.Assets.First(asset =>
                        asset.Name.StartsWith("04-mpv-config-", StringComparison.OrdinalIgnoreCase));
                    Console.WriteLine(
                        $"{test.Name} assets={info.Assets.Count} base={baseAsset.Size} config={configAsset.Size} sha={baseAsset.Sha256 ?? "-"}");
                    break;
            }
        }
    }
}
