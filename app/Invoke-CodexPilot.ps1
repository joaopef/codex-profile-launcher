[CmdletBinding()]
param(
    [ValidateSet('Diagnose', 'Start', 'Status')][string]$Action = 'Diagnose',
    [string]$ProfileRoot = (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'CodexProfileLauncher\pilot'),
    [switch]$PrivateLocalAppData
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Import-Module (Join-Path $PSScriptRoot 'Codex.StorePackage.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'Codex.Pilot.psm1') -Force

function Get-TrackedProcess([string]$StatePath, [string]$ExpectedExecutable) {
    if (-not (Test-Path -LiteralPath $StatePath -PathType Leaf)) { return }
    $launch = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
    $process = Get-Process -Id ([int]$launch.ProcessId) -ErrorAction SilentlyContinue
    if ($null -eq $process) { return }
    if ($process.StartTime.ToUniversalTime().Ticks -ne [long]$launch.StartedUtcTicks) { return }
    if ($process.ProcessName -ine [IO.Path]::GetFileNameWithoutExtension($ExpectedExecutable)) { return }
    $process
}

function Get-ProfileStatus($Profile, $Package) {
    $tracked = Get-TrackedProcess -StatePath (Join-Path $Profile.Root 'process.json') -ExpectedExecutable $Package.Path
    $codeFiles = @(Get-ChildItem -LiteralPath $Profile.CodexHome -Force -ErrorAction SilentlyContinue)
    $webFiles = @(Get-ChildItem -LiteralPath $Profile.WebData -Force -ErrorAction SilentlyContinue)
    [pscustomobject]@{
        ProcessId = $(if ($tracked) { $tracked.Id })
        StoreIdentity = $(if ($tracked) { Test-CodexAppIdentity -Process $tracked -AppId $Package.AppId })
        WindowObserved = ($null -ne $tracked -and $tracked.MainWindowHandle -ne [IntPtr]::Zero)
        CodexEntries = $codeFiles.Count
        ElectronEntries = $webFiles.Count
        ChromiumLocalState = (Test-Path -LiteralPath (Join-Path $Profile.WebData 'Local State') -PathType Leaf)
        CredentialFileExists = (Test-Path -LiteralPath (Join-Path $Profile.CodexHome 'auth.json') -PathType Leaf)
    }
}

function Write-PilotEvent([string]$LogPath, [string]$Event, [int]$ProcessId, [string]$Version, [int]$ExitCode = 0) {
    $entry = [ordered]@{
        timestampUtc = [DateTime]::UtcNow.ToString('o')
        event = $Event
        pid = $ProcessId
        packageVersion = $Version
        exitCode = $ExitCode
    }
    Add-Content -LiteralPath $LogPath -Value ($entry | ConvertTo-Json -Compress) -Encoding UTF8
}

function Start-BusinessIcon([Diagnostics.Process]$Process) {
    $helper = Join-Path $PSScriptRoot 'BusinessIcon.exe'
    if (-not [IO.File]::Exists($helper) -or -not [IO.File]::Exists((Join-Path $PSScriptRoot 'Business.ico'))) { return }
    try {
        $info = [Diagnostics.ProcessStartInfo]::new()
        $info.FileName = $helper
        $info.WorkingDirectory = $PSScriptRoot
        $info.UseShellExecute = $false
        $info.CreateNoWindow = $true
        $info.Arguments = '{0} {1}' -f $Process.Id, $Process.StartTime.ToUniversalTime().Ticks
        $child = [Diagnostics.Process]::Start($info)
        try {
            if ($child.WaitForExit(250) -and $child.ExitCode -ne 0) {
                Write-PilotEvent -LogPath $logPath -Event 'icon-unavailable' -ProcessId $Process.Id -Version $package.Version -ExitCode $child.ExitCode
            }
        } finally { $child.Dispose() }
    } catch {
        Write-PilotEvent -LogPath $logPath -Event 'icon-unavailable' -ProcessId $Process.Id -Version $package.Version -ExitCode $_.Exception.HResult
    }
}

function Write-PilotProcessState([string]$StatePath, [Diagnostics.Process]$Process) {
    $pendingState = $StatePath + '.' + [Guid]::NewGuid().ToString('N')
    $backupState = $pendingState + '.bak'
    $state = [ordered]@{
        ProcessId = $Process.Id
        StartedUtcTicks = $Process.StartTime.ToUniversalTime().Ticks.ToString()
    } | ConvertTo-Json -Compress
    try {
        [IO.File]::WriteAllText($pendingState, $state)
        if ([IO.File]::Exists($StatePath)) { [IO.File]::Replace($pendingState, $StatePath, $backupState) }
        else { [IO.File]::Move($pendingState, $StatePath) }
    } finally {
        [IO.File]::Delete($pendingState)
        [IO.File]::Delete($backupState)
    }
}

$package = Resolve-CodexStorePackage -RequireAppxRegistration:($Action -eq 'Start')
if ($Action -eq 'Diagnose') {
    [pscustomobject]@{
        PackageVersion = $package.Version
        AppId = $package.AppId
        ExecutableLocated = (Test-Path -LiteralPath $package.Path -PathType Leaf)
        ExecutionAliasAvailable = [IO.File]::Exists($package.ExecutionAlias)
        ShellSessionId = (Get-Process -Id $PID).SessionId
        VisibleDesktopAppProcesses = @(Get-Process -Name ChatGPT -ErrorAction SilentlyContinue).Count
    }
    return
}

$gate = [Threading.Mutex]::new($false, 'Local\CodexProfileLauncherPilot')
$lockHeld = $false
try {
    try { $lockHeld = $gate.WaitOne(0) }
    catch [Threading.AbandonedMutexException] { $lockHeld = $true }
    if (-not $lockHeld) { throw 'Já está a decorrer uma operação sobre o perfil de ensaio.' }

    $profile = Initialize-CodexPilotProfile -Root $ProfileRoot -ReadOnly:($Action -eq 'Status') -PrivateLocalAppData:$PrivateLocalAppData
    if ($null -eq $profile) {
        [pscustomobject]@{ ProfileExists = $false }
        return
    }

    $statePath = Join-Path $profile.Root 'process.json'
    $logPath = Join-Path $profile.Root 'launcher.jsonl'
    foreach ($filePath in @($statePath, $logPath)) {
        $item = Get-Item -LiteralPath $filePath -Force -ErrorAction SilentlyContinue
        if ($null -ne $item -and ($item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
            throw 'O ficheiro de estado ou de diagnóstico do launcher é inválido.'
        }
    }

    if ($Action -eq 'Status') {
        Get-ProfileStatus -Profile $profile -Package $package
        return
    }

    $existing = Get-TrackedProcess -StatePath $statePath -ExpectedExecutable $package.Path
    if ($existing -and -not (Test-CodexAppIdentity -Process $existing -AppId $package.AppId)) {
        Write-PilotEvent -LogPath $logPath -Event 'restart-required' -ProcessId $existing.Id -Version $package.Version
        throw 'O Business está aberto sem identidade da Store. Guarda o trabalho, usa Ctrl+Q na janela Business e volta a abri-la pelo launcher.'
    }
    if (-not [IO.File]::Exists($package.ExecutionAlias)) {
        throw 'O alias chatgpt-desktop.exe está indisponível. Verifica os aliases de execução de aplicações nas Definições do Windows e a instalação da Store.'
    }
    $startInfo = New-CodexPilotStartInfo -Executable $package.ExecutionAlias -Profile $profile
    if ($null -ne $existing) {
        $activation = Start-CodexPilotProcess -Launch $startInfo -Package $package
        try {
            if (-not $activation.WaitForExit(8000)) {
                throw 'O processo de reativação ainda está em execução. Verifica as janelas antes de tentar novamente.'
            }
            if ($activation.ExitCode -ne 0) {
                throw ('O processo de reativação terminou com código {0}.' -f $activation.ExitCode)
            }
            Write-PilotEvent -LogPath $logPath -Event 'existing-profile-activated' -ProcessId $existing.Id -Version $package.Version
            Start-BusinessIcon -Process $existing
        } finally { $activation.Dispose() }
        Get-ProfileStatus -Profile $profile -Package $package
        return
    }

    Write-PilotEvent -LogPath $logPath -Event 'starting' -ProcessId 0 -Version $package.Version
    try { $launched = Start-CodexPilotProcess -Launch $startInfo -Package $package }
    catch {
        Write-PilotEvent -LogPath $logPath -Event 'start-failed' -ProcessId 0 -Version $package.Version -ExitCode $_.Exception.HResult
        throw
    }
    try {
        Write-PilotProcessState -StatePath $statePath -Process $launched
        if ($launched.WaitForExit(1800)) {
            Write-PilotEvent -LogPath $logPath -Event 'exited-during-startup' -ProcessId $launched.Id -Version $package.Version -ExitCode $launched.ExitCode
            throw ('O processo terminou durante o arranque. Código de saída {0}.' -f $launched.ExitCode)
        }
        Write-PilotEvent -LogPath $logPath -Event 'process-started' -ProcessId $launched.Id -Version $package.Version
        Start-BusinessIcon -Process $launched
        Get-ProfileStatus -Profile $profile -Package $package
    } finally { $launched.Dispose() }
} finally {
    if ($lockHeld) { $gate.ReleaseMutex() }
    $gate.Dispose()
}
