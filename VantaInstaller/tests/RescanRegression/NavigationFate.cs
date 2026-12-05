using System.IO;
using System.Reflection;
using System.Text.Json;
using Vanta.Installer.ViewModels;

internal static class NavigationFate
{
    private sealed record Case(string Name, bool IsRunning, string Message, string? InitialPage = null);
    private sealed record Sample(Case[] Cases);

    public static void Run(string samplePath)
    {
        var sample = JsonSerializer.Deserialize<Sample>(File.ReadAllText(samplePath),
            new JsonSerializerOptions(JsonSerializerDefaults.Web))!;
        foreach (var test in sample.Cases)
        {
            var main = new MainViewModel();
            if (test.InitialPage == "Settings")
            {
                main.OpenSettingsCommand.Execute(null);
            }
            var pages = (object[])typeof(MainViewModel)
                .GetField("_installPages", BindingFlags.Instance | BindingFlags.NonPublic)!
                .GetValue(main)!;
            var install = (InstallViewModel)pages[3];
            install.IsRunning = test.IsRunning;
            install.CurrentMessage = test.Message;

            // 当前位于首页时点击“安装”导航，必须回到正在运行的安装页而不是被忽略。
            main.StartInstallCommand.Execute(null);
            Console.WriteLine($"{test.Name} mode={main.CurrentMode} step={main.CurrentStep} page={main.CurrentPage.GetType().Name} running={install.IsRunning} message={install.CurrentMessage}");
        }
    }
}
