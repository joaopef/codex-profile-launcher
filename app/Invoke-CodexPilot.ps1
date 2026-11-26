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

function Get-ProfileStatus($Profile, [string]$ExpectedExecutable) {
    $tracked = Get-TrackedProcess -StatePath (Join-Path $Profile.Root 'process.json') -ExpectedExecutable $ExpectedExecutable
    $codeFiles = @(Get-ChildItem -LiteralPath $Profile.CodexHome -Force -ErrorAction SilentlyContinue)
    $webFiles = @(Get-ChildItem -LiteralPath $Profile.WebData -Force -ErrorAction SilentlyContinue)
    [pscustomobject]@{
        ProcessId = $(if ($tracked) { $tracked.Id })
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
        Get-ProfileStatus -Profile $profile -ExpectedExecutable $package.Path
        return
    }

    $existing = Get-TrackedProcess -StatePath $statePath -ExpectedExecutable $package.Path
    $startInfo = New-CodexPilotStartInfo -Executable $package.Path -Profile $profile
    if ($null -ne $existing) {
        $activation = Start-CodexPilotProcess -Launch $startInfo
        try {
            if (-not $activation.WaitForExit(8000)) {
                throw 'O processo de reativação ainda está em execução. Verifica as janelas antes de tentar novamente.'
            }
            if ($activation.ExitCode -ne 0) {
                throw ('O processo de reativação terminou com código {0}.' -f $activation.ExitCode)
            }
            Write-PilotEvent -LogPath $logPath -Event 'existing-profile-activated' -ProcessId $existing.Id -Version $package.Version
        } finally { $activation.Dispose() }
        Get-ProfileStatus -Profile $profile -ExpectedExecutable $package.Path
        return
    }

    Write-PilotEvent -LogPath $logPath -Event 'starting' -ProcessId 0 -Version $package.Version
    try { $launched = Start-CodexPilotProcess -Launch $startInfo }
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
        Get-ProfileStatus -Profile $profile -ExpectedExecutable $package.Path
    } finally { $launched.Dispose() }
} finally {
    if ($lockHeld) { $gate.ReleaseMutex() }
    $gate.Dispose()
}
