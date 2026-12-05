using System.Collections.ObjectModel;
using System.ComponentModel;
using System.Diagnostics;
using System.IO;
using System.Windows;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using Vanta.Core.Services;
using Wpf.Ui.Controls;

namespace Vanta.Installer.ViewModels;

/// <summary>应用模式</summary>
public enum AppMode
{
    Home,
    Install,
    Uninstall,
    Settings,
}

/// <summary>
/// 主窗口视图模型：模式状态机 + 安装向导步骤
/// 模式：Home（仪表盘）/ Install（安装向导）/ Uninstall（卸载）/ Settings（设置）
/// </summary>
public partial class MainViewModel : ObservableObject
{
    private readonly AppSession _session;
    private readonly object[] _installPages;
    private readonly HomeViewModel _home;
    private readonly UninstallViewModel _uninstall;
    private readonly SettingsViewModel _settings;

    /// <summary>安装进度页（第 4 步），一键升级与普通安装共用。</summary>
    private InstallViewModel InstallPage => (InstallViewModel)_installPages[3];

    /// <summary>安装步骤指示</summary>
    public ObservableCollection<StepItem> InstallSteps { get; } = [];

    /// <summary>卸载步骤指示</summary>
    public ObservableCollection<StepItem> UninstallSteps { get; } = [];

    /// <summary>左侧导航项</summary>
    public ObservableCollection<NavItem> NavItems { get; } = [];

    /// <summary>当前模式</summary>
    [ObservableProperty]
    private AppMode _currentMode = AppMode.Home;

    /// <summary>当前内容页视图模型</summary>
    [ObservableProperty]
    private object _currentPage = null!;

    /// <summary>应用版本号（左下角显示，跟随程序集版本自动更新）</summary>
    public string VersionText
    {
        get
        {
            var version = System.Reflection.Assembly.GetExecutingAssembly().GetName().Version;
            return version is null ? string.Empty : $"v{version.Major}.{version.Minor}.{version.Build}";
        }
    }

    /// <summary>是否有新的 VantaInstaller 版本可下载（启动时异步检查）</summary>
    [ObservableProperty]
    private bool _hasInstallerUpdate;

    /// <summary>自更新按钮文本（有新版 {x} / 下载中… / 校验中… / 失败提示）</summary>
    [ObservableProperty]
    private string? _installerUpdateText;

    /// <summary>最新安装器下载直链（镜像全部失败时浏览器兜底用）</summary>
    [ObservableProperty]
    private string? _installerUpdateUrl;

    /// <summary>是否正在下载自更新（防重复触发）</summary>
    [ObservableProperty]
    private bool _isInstallerUpdateDownloading;

    /// <summary>最近一次检测到的自更新信息（含 SHA-256，下载后校验）</summary>
    private UpdateService.InstallerUpdateInfo? _installerUpdateInfo;

    /// <summary>当前安装步骤索引</summary>
    [ObservableProperty]
    private int _currentStep;

    // ---- 面板可见性 ----
    public bool ShowNavItems => CurrentMode is AppMode.Home or AppMode.Settings;
    public bool ShowInstallSteps => CurrentMode == AppMode.Install;
    public bool ShowUninstallSteps => CurrentMode == AppMode.Uninstall;
    public bool ShowBottomBar => CurrentMode is AppMode.Install or AppMode.Uninstall or AppMode.Settings;
    public bool ShowNextButton => CurrentMode is AppMode.Install or AppMode.Uninstall;

    /// <summary>是否显示右侧横向步骤条（安装/卸载模式）</summary>
    public bool ShowSteps => CurrentMode is AppMode.Install or AppMode.Uninstall;

    /// <summary>当前模式的步骤集合（右侧步骤条用）</summary>
    public ObservableCollection<StepItem> CurrentSteps =>
        CurrentMode == AppMode.Uninstall ? UninstallSteps : InstallSteps;

    // ---- 底部按钮状态 ----
    public bool CanGoBack => CurrentMode switch
    {
        AppMode.Install => CurrentStep > 0 && CurrentPage is not InstallViewModel { IsRunning: true },
        AppMode.Uninstall => !IsUninstallRunning,
        _ => false,
    };

    private bool IsUninstallRunning => CurrentPage is UninstallViewModel { IsRunning: true };

    /// <summary>是否可返回主页（安装/卸载进行中不可）</summary>
    public bool CanGoHome => CurrentPage is not (InstallViewModel { IsRunning: true } or UninstallViewModel { IsRunning: true });

    public bool IsLastStep => CurrentMode switch
    {
        AppMode.Install => CurrentStep == _installPages.Length - 1,
        _ => false,
    };

    public string NextButtonText => CurrentMode switch
    {
        AppMode.Install => CurrentPage switch
        {
            InstallViewModel { IsRunning: true } => "安装中…",
            InstallViewModel { IsCompleted: false } => "开始安装",
            InstallViewModel => "下一步",
            _ when IsLastStep => "完成",
            _ => "下一步",
        },
        AppMode.Uninstall when CurrentPage is UninstallViewModel { IsCompleted: true } => "返回主页",
        AppMode.Uninstall => "开始卸载",
        _ => "下一步",
    };

    public bool CanNext => CurrentMode switch
    {
        AppMode.Install => CurrentPage switch
        {
            InstallViewModel { IsRunning: true } => false,
            InstallViewModel => true,
            WelcomeViewModel w => w.CanProceed,
            LocationViewModel l => l.CanProceed,
            PackagesViewModel p => p.CanProceed,
            _ => true,
        },
        AppMode.Uninstall => CurrentPage switch
        {
            // 卸载完成后：主按钮 = 返回主页，应始终可用
            UninstallViewModel { IsCompleted: true } => true,
            // 卸载中：禁用
            UninstallViewModel { IsRunning: true } => false,
            UninstallViewModel u => u.CanProceed,
            _ => false,
        },
        _ => false,
    };

    public MainViewModel()
    {
        _session = new AppSession();

        _home = new HomeViewModel(this);
        _uninstall = new UninstallViewModel(_session, this);
        _settings = new SettingsViewModel(_session, this);

        _installPages =
        [
            new WelcomeViewModel(_session),
            new LocationViewModel(_session),
            new PackagesViewModel(_session),
            new InstallViewModel(_session),
            new DoneViewModel(_session),
        ];

        // 订阅所有页面 VM 属性变化，实时刷新按钮状态
        // （此前只订阅安装页，导致卸载/设置状态变化不刷新主按钮）
        foreach (var page in _installPages)
        {
            if (page is ObservableObject observable)
            {
                observable.PropertyChanged += OnPagePropertyChanged;
            }
        }
        (_uninstall as ObservableObject).PropertyChanged += OnPagePropertyChanged;
        (_settings as ObservableObject).PropertyChanged += OnPagePropertyChanged;

        // 初始化安装步骤
        string[] installNames = ["欢迎", "安装位置", "选择组件", "开始安装", "完成"];
        for (int i = 0; i < installNames.Length; i++)
        {
            InstallSteps.Add(new StepItem { Index = i + 1, Name = installNames[i], IsCurrent = i == 0 });
        }

        // 初始化卸载步骤
        string[] uninstallNames = ["检测与选项", "执行", "完成"];
        for (int i = 0; i < uninstallNames.Length; i++)
        {
            UninstallSteps.Add(new StepItem { Index = i + 1, Name = uninstallNames[i], IsCurrent = i == 0 });
        }

        // 初始化导航项
        NavItems.Add(new NavItem { Name = "首页", Symbol = SymbolRegular.Home24, Command = GoHomeCommand, IsActive = true });
        NavItems.Add(new NavItem { Name = "安装", Symbol = SymbolRegular.ArrowDownload24, Command = StartInstallCommand });
        NavItems.Add(new NavItem { Name = "卸载", Symbol = SymbolRegular.Delete24, Command = StartUninstallCommand });
        NavItems.Add(new NavItem { Name = "设置", Symbol = SymbolRegular.Settings24, Command = OpenSettingsCommand });

        _currentStep = 0;
        _currentPage = _home;

        // 启动后异步检查 VantaInstaller 自身更新（失败静默，不影响启动）
        _ = CheckInstallerUpdateAsync();
    }

    /// <summary>启动时检查 VantaInstaller 自身更新；异常静默。</summary>
    private async Task CheckInstallerUpdateAsync()
    {
        try
        {
            var version = System.Reflection.Assembly.GetExecutingAssembly().GetName().Version;
            var current = version is null ? null : $"{version.Major}.{version.Minor}.{version.Build}";
            var update = await UpdateService.CheckInstallerUpdateAsync(current);
            if (update is null)
            {
                return;
            }

            InstallerUpdateText = $"有新版 {update.LatestVersion}";
            InstallerUpdateUrl = update.AssetUrl;
            _installerUpdateInfo = update;
            HasInstallerUpdate = true;
        }
        catch
        {
            // 检查失败静默（离线/网络异常不影响启动）
        }
    }

    /// <summary>
    /// 下载新版 VantaInstaller：默认先 ModelScope 数据集、失败降级 GitHub 官方直连。
    /// 下载并按 GitHub digest 校验 SHA-256 后不立即重启——提示已就绪，
    /// 应用关闭时由 SelfUpdateReplacer 自动替换当前 exe（全部失败回退浏览器直链）。
    /// </summary>
    [RelayCommand]
    private async Task OpenInstallerUpdateAsync()
    {
        if (IsInstallerUpdateDownloading || _installerUpdateInfo is not { } info)
        {
            return;
        }
        if (!string.IsNullOrEmpty(SelfUpdateReplacer.PendingNewExePath))
        {
            return; // 已有就绪的更新等待关闭时替换
        }

        IsInstallerUpdateDownloading = true;
        InstallerUpdateText = "准备下载…";
        try
        {
            var updatesDir = Path.Combine(
                Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
                "VantaInstaller",
                "updates");
            var fileName = $"VantaInstaller-win-x64-v{info.LatestVersion}.exe";

            var aria2 = new Aria2Service();
            void OnProgress(string _, int pct) => InstallerUpdateText = $"下载中 {pct}%";
            aria2.ProgressChanged += OnProgress;
            try
            {
                // 降级顺序固定：ModelScope 国内直连 → GitHub 官方直连
                var mirrors = new[]
                {
                    MirrorRegistry.Find("modelscope")!,
                    MirrorRegistry.Find("official")!,
                };
                await aria2.DownloadWithMirrorsAsync(
                    info.AssetUrl,
                    updatesDir,
                    mirrors,
                    fileName);
            }
            finally
            {
                aria2.ProgressChanged -= OnProgress;
            }

            var downloaded = Path.Combine(updatesDir, fileName);
            if (!string.IsNullOrWhiteSpace(info.Sha256))
            {
                InstallerUpdateText = "校验中…";
                var actual = await PackageIntegrityService.ComputeSha256Async(downloaded, _ => { }, CancellationToken.None);
                if (!string.Equals(actual, info.Sha256, StringComparison.OrdinalIgnoreCase))
                {
                    try
                    {
                        File.Delete(downloaded);
                    }
                    catch
                    {
                        // 删除失败不影响报错
                    }
                    throw new InvalidOperationException("新版安装器 SHA-256 校验失败，已删除下载文件。");
                }
            }

            SelfUpdateReplacer.PendingNewExePath = downloaded;
            InstallerUpdateText = "已下载·关闭后自动升级";
        }
        catch
        {
            // ModelScope 与官方直连均失败：回退浏览器直链兜底，按钮保留供重试
            InstallerUpdateText = "下载失败·点击重试";
            try
            {
                if (!string.IsNullOrEmpty(InstallerUpdateUrl))
                {
                    Process.Start(new ProcessStartInfo
                    {
                        FileName = InstallerUpdateUrl,
                        UseShellExecute = true,
                    });
                }
            }
            catch
            {
                // 浏览器也打不开时仅保留按钮重试
            }
        }
        finally
        {
            IsInstallerUpdateDownloading = false;
        }
    }

    // ============ 模式切换 ============

    /// <summary>返回主页</summary>
    [RelayCommand]
    private void GoHome()
    {
        CurrentMode = AppMode.Home;
        CurrentPage = _home;
        _home.Refresh();
        UpdatePanelState();
    }

    /// <summary>进入安装模式</summary>
    [RelayCommand]
    private void StartInstall()
    {
        if (InstallPage.IsRunning)
        {
            // 一键升级/安装仍在后台进行：从任意页面返回时显示现有进度，绝不能 Reset 或忽略点击。
            ShowInstallPage();
            return;
        }
        InstallPage.Reset();
        CurrentMode = AppMode.Install;
        CurrentStep = 0;
        CurrentPage = _installPages[0];
        ((WelcomeViewModel)CurrentPage).Refresh();
        UpdatePanelState();
        UpdateSteps();
    }

    /// <summary>进入卸载模式</summary>
    [RelayCommand]
    private void StartUninstall()
    {
        if (InstallPage.IsRunning)
        {
            // 安装/升级未完成时不允许切入卸载，回到安装进度页。
            ShowInstallPage();
            return;
        }
        CurrentMode = AppMode.Uninstall;
        CurrentPage = _uninstall;
        _uninstall.Refresh();
        UpdateUninstallSteps(0);
        UpdatePanelState();
    }

    /// <summary>刷新卸载步骤高亮（0 检测与选项 / 1 执行 / 2 完成）</summary>
    private void UpdateUninstallSteps(int index)
    {
        for (int i = 0; i < UninstallSteps.Count; i++)
        {
            UninstallSteps[i].IsCurrent = i == index;
        }
        OnPropertyChanged(nameof(CurrentSteps));
    }

    /// <summary>更新卸载步骤高亮（0 检测 / 1 执行 / 2 完成），供卸载 VM 调用</summary>
    public void UpdateUninstallStep(int index) => UpdateUninstallSteps(index);

    /// <summary>子页面 VM 状态变化时刷新主按钮（卸载/设置调用）</summary>
    public void NotifySubViewModelChanged() => OnPagePropertyChanged(null, null!);

    /// <summary>进入设置模式</summary>
    [RelayCommand]
    private void OpenSettings()
    {
        CurrentMode = AppMode.Settings;
        CurrentPage = _settings;
        _settings.Refresh();
        UpdatePanelState();
    }

    /// <summary>进入设置页并自动执行检查更新（首页更新建议入口）</summary>
    [RelayCommand]
    private void GoSettingsForUpdate()
    {
        OpenSettings();
        _ = _settings.CheckUpdateCommand.ExecuteAsync(null);
    }

    /// <summary>
    /// 一键升级：检测到 Vanta 安装时，按已有组件和 Release 摘要下载所需的包
    /// （临时目录 %TEMP%\VantaInstaller\upgrade\vX.Y.Z\，ModelScope→GitHub 降级）
    /// 并直接进入安装页执行覆盖升级（复用备份/校验/进度/完成页）。
    /// 未检测到 Vanta 安装或网络异常时回退设置页手动流程。
    /// </summary>
    [RelayCommand]
    private async Task OneClickUpgradeAsync()
    {
        var installVm = InstallPage;
        if (installVm.IsRunning)
        {
            return;
        }
        var detected = InstallationDetector.Detect();
        if (detected is not { IsVanta: true })
        {
            GoSettingsForUpdate();
            return;
        }

        UpdateService.UpdateInfo? latest = null;
        try
        {
            latest = await UpdateService.CheckLatestAsync();
        }
        catch
        {
            // 网络异常走手动流程兜底
        }
        if (latest is null)
        {
            GoSettingsForUpdate();
            return;
        }

        if (installVm.IsRunning)
        {
            return;
        }
        installVm.Reset();
        _session.InstallDirectory = detected.Directory;

        // 直接进入安装页（第 4 步）并自动开始：下载增量包 → 覆盖升级
        ShowInstallPage();
        installVm.StartInstall(latest);
    }

    /// <summary>刷新主页状态（卸载/安装完成后调用）</summary>
    public void RefreshHome() => _home.Refresh();

    // ============ 安装向导 ============

    /// <summary>下一步</summary>
    [RelayCommand]
    private void Next()
    {
        if (CurrentMode == AppMode.Uninstall)
        {
            if (CurrentPage is UninstallViewModel { IsCompleted: true })
            {
                UpdateUninstallSteps(2);
                GoHome();
            }
            else if (CurrentPage is UninstallViewModel u && u.CanProceed && !u.IsRunning)
            {
                UpdateUninstallSteps(1);
                u.StartUninstall();
            }
            return;
        }

        if (CurrentMode != AppMode.Install)
        {
            return;
        }

        // 安装页：未完成时点击 = 开始安装
        if (CurrentPage is InstallViewModel installVm)
        {
            if (!installVm.IsCompleted)
            {
                if (!installVm.IsRunning)
                {
                    installVm.StartInstall();
                }
                return;
            }
        }
        else if (!CanNext)
        {
            return;
        }

        if (CurrentStep >= _installPages.Length - 1)
        {
            // 安装完成后返回主页
            GoHome();
            return;
        }

        CurrentStep++;
        CurrentPage = _installPages[CurrentStep];
        UpdateSteps();

        // 页面激活时刷新（扫描/目录等异步数据）
        switch (CurrentPage)
        {
            case LocationViewModel locationVm:
                locationVm.Refresh();
                break;
            case PackagesViewModel packagesVm:
                packagesVm.Refresh();
                break;
        }

        if (CurrentPage is DoneViewModel doneVm)
        {
            doneVm.Refresh();
        }
    }

    /// <summary>上一步</summary>
    [RelayCommand]
    private void Back()
    {
        if (CurrentMode == AppMode.Uninstall)
        {
            GoHome();
            return;
        }

        if (CurrentMode != AppMode.Install)
        {
            return;
        }
        if (CurrentStep <= 0)
        {
            return;
        }

        CurrentStep--;
        CurrentPage = _installPages[CurrentStep];
        UpdateSteps();
    }

    /// <summary>取消并退出</summary>
    [RelayCommand]
    private void Cancel()
    {
        // 安装/卸载进行中不允许直接退出
        if (InstallPage.IsRunning || CurrentPage is UninstallViewModel { IsRunning: true })
        {
            return;
        }
        Application.Current.Shutdown();
    }

    // ============ 内部 ============

    private void OnPagePropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        OnPropertyChanged(nameof(CanNext));
        OnPropertyChanged(nameof(CanGoBack));
        OnPropertyChanged(nameof(NextButtonText));
        OnPropertyChanged(nameof(CanGoHome));
    }

    /// <summary>刷新安装步骤高亮与按钮状态</summary>
    private void UpdateSteps()
    {
        for (int i = 0; i < InstallSteps.Count; i++)
        {
            InstallSteps[i].IsCurrent = i == CurrentStep;
        }

        OnPropertyChanged(nameof(CanGoBack));
        OnPropertyChanged(nameof(IsLastStep));
        OnPropertyChanged(nameof(NextButtonText));
        OnPropertyChanged(nameof(CanNext));
    }

    /// <summary>切换到安装进度页（不重置当前安装任务）。</summary>
    private void ShowInstallPage()
    {
        CurrentMode = AppMode.Install;
        CurrentStep = 3;
        CurrentPage = InstallPage;
        UpdatePanelState();
        UpdateSteps();
    }

    /// <summary>刷新面板可见性与导航高亮</summary>
    private void UpdatePanelState()
    {
        foreach (var item in NavItems)
        {
            item.IsActive = CurrentMode switch
            {
                AppMode.Home => item.Name == "首页",
                AppMode.Install => item.Name == "安装",
                AppMode.Uninstall => item.Name == "卸载",
                AppMode.Settings => item.Name == "设置",
                _ => false,
            };
        }

        OnPropertyChanged(nameof(ShowNavItems));
        OnPropertyChanged(nameof(ShowInstallSteps));
        OnPropertyChanged(nameof(ShowUninstallSteps));
        OnPropertyChanged(nameof(ShowBottomBar));
        OnPropertyChanged(nameof(ShowNextButton));
        OnPropertyChanged(nameof(ShowSteps));
        OnPropertyChanged(nameof(CurrentSteps));
        OnPropertyChanged(nameof(CanGoBack));
        OnPropertyChanged(nameof(IsLastStep));
        OnPropertyChanged(nameof(NextButtonText));
        OnPropertyChanged(nameof(CanNext));
        OnPropertyChanged(nameof(CurrentSteps));
    }
}
