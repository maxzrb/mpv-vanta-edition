using System.Globalization;
using System.IO;
using System.Text.Json;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Xml.Linq;
using Vanta.Installer.Views;

internal static class UiLayoutFate
{
    private sealed record Case(
        string Name, double Width, double Height, double Value,
        string Track, string Fill, double IndicatorWidth, string Percent, double VersionLeft);
    private sealed record Sample(Case[] Cases);

    public static void Run(string samplePath)
    {
        var sample = JsonSerializer.Deserialize<Sample>(File.ReadAllText(samplePath),
            new JsonSerializerOptions(JsonSerializerDefaults.Web))!;
        var app = new Vanta.Installer.App();
        app.InitializeComponent();
        foreach (var test in sample.Cases)
        {
            RunCase(test, app);
        }
    }

    private static void RunCase(Case test, Application app)
    {
        var style = app.Resources[typeof(ProgressBar)] as Style
            ?? throw new InvalidOperationException("缺少全局 ProgressBar 样式。");
        var bar = new ProgressBar
        {
            Style = style,
            Width = test.Width,
            Height = test.Height,
            Minimum = 0,
            Maximum = 100,
            Value = test.Value,
        };
        bar.ApplyTemplate();
        bar.Measure(new Size(test.Width, test.Height));
        bar.Arrange(new Rect(0, 0, test.Width, test.Height));
        bar.UpdateLayout();

        var track = bar.Template?.FindName("PART_Track", bar) as FrameworkElement
            ?? throw new InvalidOperationException("ProgressBar 模板缺少 PART_Track。");
        var indicator = bar.Template?.FindName("PART_Indicator", bar) as FrameworkElement
            ?? throw new InvalidOperationException("ProgressBar 模板缺少 PART_Indicator。");
        var expectedWidth = track.ActualWidth * test.Value / 100;
        if (Math.Abs(indicator.ActualWidth - expectedWidth) > 0.6)
        {
            throw new InvalidOperationException(
                $"进度填充宽度错误：{indicator.ActualWidth:F1}，预期 {expectedWidth:F1}。");
        }
        CheckColor(bar.Background, test.Track, "进度条轨道");
        CheckColor(bar.Foreground, test.Fill, "进度条填充");

        var view = new InstallView();
        var percent = view.FindName("PercentLabel") as TextBlock
            ?? throw new InvalidOperationException("安装页缺少 PercentLabel。");
        CheckColor(percent.Foreground, test.Percent, "百分比文字");
        if (view.FindName("UpgradeProgressBar") is not ProgressBar)
        {
            throw new InvalidOperationException("安装页缺少 UpgradeProgressBar。");
        }

        var versionLeft = ReadVersionLeftMargin();
        if (Math.Abs(versionLeft - test.VersionLeft) > 0.1)
        {
            throw new InvalidOperationException($"版本号左边距错误：{versionLeft}，预期 {test.VersionLeft}。");
        }

        Console.WriteLine(
            $"{test.Name} track={ColorOf(bar.Background)} fill={ColorOf(bar.Foreground)} " +
            $"indicator={indicator.ActualWidth.ToString("F1", CultureInfo.InvariantCulture)} " +
            $"percent={ColorOf(percent.Foreground)} version-left={versionLeft.ToString("F0", CultureInfo.InvariantCulture)}");
    }

    private static double ReadVersionLeftMargin()
    {
        var path = Path.Combine(Directory.GetCurrentDirectory(),
            "VantaInstaller", "src", "Vanta.Installer", "MainWindow.xaml");
        var doc = XDocument.Load(path);
        XNamespace x = "http://schemas.microsoft.com/winfx/2006/xaml";
        var panel = doc.Descendants()
            .FirstOrDefault(element => (string?)element.Attribute(x + "Name") == "VersionPanel")
            ?? throw new InvalidOperationException("MainWindow.xaml 缺少 VersionPanel。");
        var margin = (string?)panel.Attribute("Margin") ?? "";
        return double.Parse(margin.Split(',')[0].Trim(), CultureInfo.InvariantCulture);
    }

    private static void CheckColor(Brush? brush, string expected, string label)
    {
        var actual = ColorOf(brush);
        if (!actual.Equals(expected, StringComparison.OrdinalIgnoreCase))
        {
            throw new InvalidOperationException($"{label}颜色错误：{actual}，预期 {expected}。");
        }
    }

    private static string ColorOf(Brush? brush) =>
        brush is SolidColorBrush solid ? solid.Color.ToString() : "not-solid";
}
