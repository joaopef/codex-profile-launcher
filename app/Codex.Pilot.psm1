Set-StrictMode -Version Latest

function Assert-CodexPilotPath {
    param([Parameter(Mandatory)][string]$Path)

    $directory = [IO.DirectoryInfo]::new($Path)
    while ($null -ne $directory) {
        if ($directory.Exists -and ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw [InvalidOperationException]::new('O perfil do ensaio tem de usar pastas locais sem redirecionamentos.')
        }
        $directory = $directory.Parent
    }
}

function Initialize-CodexPilotProfile {
    param([Parameter(Mandatory)][string]$Root, [switch]$ReadOnly, [switch]$PrivateLocalAppData)

    $fullRoot = [IO.Path]::GetFullPath($Root)
    if ($fullRoot.StartsWith('\\') -or $fullRoot -eq [IO.Path]::GetPathRoot($fullRoot)) {
        throw [InvalidOperationException]::new('Indica uma pasta de perfil num disco local.')
    }
    Assert-CodexPilotPath -Path $fullRoot
    $marker = Join-Path $fullRoot '.codex-profile-launcher-pilot-v1'
    $privateMarker = Join-Path $fullRoot '.codex-profile-launcher-private-localappdata'
    if ([IO.Directory]::Exists($fullRoot)) {
        $markerItem = Get-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue
        if ($null -eq $markerItem -or $markerItem.PSIsContainer -or
            ($markerItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw [InvalidOperationException]::new('O launcher só usa uma pasta nova ou um perfil de ensaio que já lhe pertença.')
        }
    } else {
        if ($ReadOnly) { return }
        $null = [IO.Directory]::CreateDirectory($fullRoot)
        if ($PrivateLocalAppData) { [IO.File]::Open($privateMarker, [IO.FileMode]::CreateNew).Dispose() }
        $markerFile = [IO.File]::Open($marker, [IO.FileMode]::CreateNew)
        $markerFile.Dispose()
    }

    $codexHome = Join-Path $fullRoot 'codex-home'
    $webData = Join-Path $fullRoot 'web-data'
    $privateMarkerItem = Get-Item -LiteralPath $privateMarker -Force -ErrorAction SilentlyContinue
    $localAppData = $null
    if ($null -ne $privateMarkerItem) {
        if ($privateMarkerItem.PSIsContainer -or ($privateMarkerItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw [InvalidOperationException]::new('O marcador de LocalAppData privado é inválido.')
        }
        $localAppData = Join-Path $fullRoot 'local-app-data'
        Assert-CodexPilotPath -Path $localAppData
        if (-not $ReadOnly) { $null = [IO.Directory]::CreateDirectory($localAppData) }
    } elseif ($PrivateLocalAppData) {
        throw [InvalidOperationException]::new('Cria um perfil de ensaio novo para experimentar LocalAppData privado.')
    }
    Assert-CodexPilotPath -Path $codexHome
    Assert-CodexPilotPath -Path $webData
    if (-not $ReadOnly) {
        $null = [IO.Directory]::CreateDirectory($codexHome)
        $null = [IO.Directory]::CreateDirectory($webData)
    }
    [pscustomobject]@{ Root = $fullRoot; CodexHome = $codexHome; WebData = $webData; LocalAppData = $localAppData }
}

function New-CodexPilotStartInfo {
    param(
        [Parameter(Mandatory)][string]$Executable,
        [Parameter(Mandatory)]$Profile
    )

    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $Executable
    $startInfo.WorkingDirectory = $Profile.Root
    $startInfo.UseShellExecute = $false
    $startInfo.Arguments = '--user-data-dir="' + $Profile.WebData + '"'
    $childEnvironment = $startInfo.EnvironmentVariables
    foreach ($key in @($childEnvironment.Keys)) {
        if ($key -match '^(?:CODEX|OPENAI|CHATGPT)_.*(?:API_KEY|TOKEN|CREDENTIAL|PASSWORD|SECRET)(?:_|$)' -or
            $key -in @('CODEX_CLI_PATH', 'CODEX_THREAD_ID', 'CODEX_ELECTRON_AGENT_RUN_ID', 'CODEX_ELECTRON_START_IN_BACKGROUND')) {
            $childEnvironment.Remove($key)
        }
    }
    $childEnvironment['CODEX_HOME'] = $Profile.CodexHome
    $childEnvironment['CODEX_ELECTRON_USER_DATA_PATH'] = $Profile.WebData
    if ($Profile.LocalAppData) { $childEnvironment['LOCALAPPDATA'] = $Profile.LocalAppData }
    $startInfo
}

function Initialize-ProcessApi {
    if (-not ('CodexProfileLauncher.QuietProcess' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'QuietProcess.cs')
    }
}

function Test-CodexAppIdentity {
    param([Parameter(Mandatory)][Diagnostics.Process]$Process, [Parameter(Mandatory)][string]$AppId)

    Initialize-ProcessApi
    [CodexProfileLauncher.QuietProcess]::HasAppIdentity($Process, $AppId)
}

function Start-CodexPilotProcess {
    param([Parameter(Mandatory)][Diagnostics.ProcessStartInfo]$Launch, $Package)

    Initialize-ProcessApi
    if ($null -ne $Package) {
        return [CodexProfileLauncher.QuietProcess]::Start($Launch, $Package.AppId, $Package.Path)
    }
    [CodexProfileLauncher.QuietProcess]::Start($Launch)
}

function Wait-CodexPilotWindow {
    param(
        [Parameter(Mandatory)][Diagnostics.Process]$Process,
        [ValidateRange(0, 120000)][int]$TimeoutMilliseconds = 25000
    )

    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        try {
            $Process.Refresh()
            if ($Process.HasExited) { return 'Exited' }
            if ($Process.MainWindowHandle -ne [IntPtr]::Zero) { return 'Opened' }
        } catch [InvalidOperationException] {
            return 'Exited'
        }

        $remaining = $TimeoutMilliseconds - $clock.ElapsedMilliseconds
        if ($remaining -le 0) { return 'TimedOut' }
        [Threading.Thread]::Sleep([int][Math]::Min(200, $remaining))
    }
}

Export-ModuleMember -Function Initialize-CodexPilotProfile, New-CodexPilotStartInfo, Start-CodexPilotProcess, Wait-CodexPilotWindow, Test-CodexAppIdentity
