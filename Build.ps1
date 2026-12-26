#Requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$app = Join-Path $PSScriptRoot 'app'
$dist = Join-Path $PSScriptRoot 'dist'
$package = Join-Path $dist 'Codex-Profile-Launcher'
$packageApp = Join-Path $package 'app'
$null = New-Item -ItemType Directory -Path $packageApp -Force

$framework = Join-Path $env:SystemRoot 'Microsoft.NET'
$compiler = @('Framework64', 'Framework') | ForEach-Object {
    Join-Path $framework ($_ + '\v4.0.30319\csc.exe')
} | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
$automation = Join-Path $framework 'assembly\GAC_MSIL\System.Management.Automation\v4.0_3.0.0.0__31bf3856ad364e35\System.Management.Automation.dll'
if (-not $compiler -or -not (Test-Path -LiteralPath $automation -PathType Leaf)) {
    throw 'Windows PowerShell 5.1 and the .NET Framework compiler are required.'
}

$launch = Join-Path $package 'Abrir-Codex.exe'
$bootstrap = Join-Path $app 'LauncherBootstrap.cs'
$icon = Join-Path $app 'CodexLauncher.ico'
& $compiler /nologo /target:winexe /optimize+ /codepage:65001 /reference:System.Windows.Forms.dll `
    ('/reference:' + $automation) ('/win32icon:' + $icon) ('/out:' + $launch) $bootstrap
if ($LASTEXITCODE -ne 0) { throw 'The launcher executable did not compile.' }

$iconHelper = Join-Path $packageApp 'BusinessIcon.exe'
$businessIcon = Join-Path $app 'Business.ico'
& $compiler /nologo /target:winexe /optimize+ /codepage:65001 ('/win32icon:' + $businessIcon) `
    ('/out:' + $iconHelper) (Join-Path $app 'BusinessIcon.cs')
if ($LASTEXITCODE -ne 0) { throw 'The Business icon helper did not compile.' }

$runtime = @('Codex-Launcher.ps1', 'Codex.ChatTransfer.psm1', 'Codex.Pilot.psm1', 'Codex.StorePackage.psm1',
    'CodexHistorySqlite.cs', 'CodexLauncher.ico', 'Business.ico', 'Invoke-CodexPilot.ps1', 'QuietProcess.cs', 'Show-ChatTransfer.ps1')
foreach ($name in $runtime) { Copy-Item -LiteralPath (Join-Path $app $name) -Destination (Join-Path $packageApp $name) -Force }
foreach ($name in @('README.md', 'LICENSE')) { Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination (Join-Path $package $name) -Force }
$archive = Join-Path $dist 'Codex-Profile-Launcher-Windows.zip'
Compress-Archive -LiteralPath @($launch, $packageApp, (Join-Path $package 'README.md'), (Join-Path $package 'LICENSE')) -DestinationPath $archive -Force
Get-Item -LiteralPath $archive
