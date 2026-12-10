param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][string]$Destination
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$RootDir = (Resolve-Path -LiteralPath $Source).Path
$BaseBuild = (Resolve-Path -LiteralPath $Destination).Path
$fixtureRoot = (Resolve-Path -LiteralPath (Join-Path $RootDir 'tmp/modernization/base-webui-fate')).Path
if ((Split-Path (Split-Path $BaseBuild -Parent) -Parent) -ne $fixtureRoot -or
        (Get-ChildItem -LiteralPath $BaseBuild -Force) -or
        ((Get-Item -LiteralPath $BaseBuild).Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        ((Get-Item -LiteralPath (Split-Path $BaseBuild -Parent)).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw '验收暂存目录必须是夹具目录下新建的空目录'
}
if (Get-ChildItem -LiteralPath (Join-Path $RootDir 'portable_config') -Recurse -Force -Attributes ReparsePoint) {
    throw '源配置含重解析点，不能在验收夹具中递归清理'
}

$Version = '0.0.0'
$file = Join-Path $RootDir 'build-01-base.ps1'
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseInput(
    (Get-Content -LiteralPath $file -Encoding UTF8 -Raw), $file, [ref]$tokens, [ref]$errors)
if ($errors) { throw ($errors | Out-String) }

# 执行构建器原有复制与清理语句，归档和发布入口不参与夹具。
$statements = $ast.EndBlock.Statements
$helpers = @('Invoke-CopyTo', 'Invoke-CopyConfig', 'Copy-IfExists', 'Remove-GeneratedArtifacts')
$stageStart = 'Invoke-CopyConfig $BaseBuild'
$stageEnd = 'Remove-GeneratedArtifacts $BaseBuild'
$copying = $false
$steps = foreach ($statement in $statements) {
    if ($statement -is [System.Management.Automation.Language.FunctionDefinitionAst] -and
            $statement.Name -in $helpers) {
        $statement.Extent.Text
    }
    if ($statement.Extent.Text -eq $stageStart) { $copying = $true }
    if ($copying) {
        $statement.Extent.Text
        if ($statement.Extent.Text -eq $stageEnd) { $copying = $false; break }
    }
}
if ($steps[-1] -ne $stageEnd) { throw '找不到 01 Base 的完整暂存步骤' }
& ([ScriptBlock]::Create($steps -join [Environment]::NewLine))
