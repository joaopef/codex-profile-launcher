Set-StrictMode -Version 3

$script:CodexPackageName = 'OpenAI.Codex'
$script:CodexPackageFamily = 'OpenAI.Codex_2p2nqsd0c76g0'
$script:CodexPackagePublisher = 'CN=50BDFD77-8903-4850-9FFE-6E8522F64D5B'
$script:PackageRepositoryPath = 'Registry::HKEY_CURRENT_USER\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages'

function Get-RegisteredCodexPackage {
    param([switch]$RequireAppxRegistration)

    if (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue) {
        try {
            $appxPackages = @(Get-AppxPackage -Name $script:CodexPackageName -ErrorAction Stop |
                Where-Object { $_.PackageFamilyName -eq $script:CodexPackageFamily })
        }
        catch {
            Write-Verbose 'Get-AppxPackage could not enumerate the package. Checking the current-user registration.'
            $appxPackages = @()
        }

        if ($appxPackages.Count -gt 0) {
            foreach ($package in $appxPackages) {
                [pscustomobject]@{
                    Root = $package.InstallLocation
                    FamilyName = $package.PackageFamilyName
                    Version = [version]$package.Version
                }
            }
            return
        }
    }

    if ($RequireAppxRegistration) {
        throw 'Windows could not verify the package registration through Get-AppxPackage. Start the pilot from the normal Windows desktop context.'
    }

    if (-not (Test-Path -LiteralPath $script:PackageRepositoryPath -PathType Container -ErrorAction Stop)) {
        return
    }

    $packagePattern = '^OpenAI\.Codex_(?<version>\d+\.\d+\.\d+\.\d+)_(?:x86|x64|arm|arm64|neutral)__2p2nqsd0c76g0$'
    foreach ($registration in (Get-ChildItem -LiteralPath $script:PackageRepositoryPath -ErrorAction Stop)) {
        if ($registration.PSChildName -notmatch $packagePattern) {
            continue
        }
        $version = [version]$Matches['version']
        $root = [string]$registration.GetValue('PackageRootFolder', '')
        if ([string]::IsNullOrWhiteSpace($root)) {
            continue
        }
        if ($root -notmatch '^[A-Za-z]:[\\/]' -or
            [IO.Path]::GetFileName($root.TrimEnd('\', '/')) -ne $registration.PSChildName) {
            throw 'The current-user OpenAI.Codex registration points to an invalid package directory.'
        }
        [pscustomobject]@{
            Root = $root
            FamilyName = $script:CodexPackageFamily
            Version = $version
        }
    }
}

function Read-CodexAppxManifest([string]$ManifestPath) {
    $readerSettings = New-Object System.Xml.XmlReaderSettings
    $readerSettings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $readerSettings.XmlResolver = $null
    $readerSettings.MaxCharactersInDocument = 4MB

    try {
        $reader = [System.Xml.XmlReader]::Create($ManifestPath, $readerSettings)
        try {
            $manifest = New-Object System.Xml.XmlDocument
            $manifest.XmlResolver = $null
            $manifest.Load($reader)
            return $manifest
        }
        finally {
            $reader.Dispose()
        }
    }
    catch {
        throw 'Invalid AppxManifest.xml in the registered OpenAI.Codex package.'
    }
}

function Resolve-CodexStorePackageFromCandidates {
    param([object[]]$Candidates)

    $package = $Candidates |
        Where-Object { $_.FamilyName -eq $script:CodexPackageFamily } |
        Sort-Object -Property Version -Descending |
        Select-Object -First 1
    if (-not $package) {
        throw 'The Microsoft Store package OpenAI.Codex is not registered for the current Windows user.'
    }
    if ([string]::IsNullOrWhiteSpace($package.Root) -or
        $package.Root -notmatch '^[A-Za-z]:[\\/]') {
        throw 'The registered OpenAI.Codex package does not have a local absolute install path.'
    }

    $rootItem = Get-Item -LiteralPath $package.Root -Force -ErrorAction Stop
    if ($rootItem -isnot [System.IO.DirectoryInfo]) {
        throw 'The registered OpenAI.Codex package path is not a directory.'
    }
    $root = $rootItem.FullName
    $manifestPath = Join-Path $root 'AppxManifest.xml'
    if (($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
        ([IO.File]::Exists($manifestPath) -and
        ([IO.File]::GetAttributes($manifestPath) -band [IO.FileAttributes]::ReparsePoint))) {
        throw 'The registered OpenAI.Codex package contains a filesystem redirect.'
    }
    $manifest = Read-CodexAppxManifest $manifestPath
    $namespaces = New-Object System.Xml.XmlNamespaceManager($manifest.NameTable)
    $namespaces.AddNamespace('appx', 'http://schemas.microsoft.com/appx/manifest/foundation/windows10')
    $identity = $manifest.SelectSingleNode('/appx:Package/appx:Identity', $namespaces)
    if ($null -eq $identity -or $identity.GetAttribute('Name') -cne $script:CodexPackageName -or
        $identity.GetAttribute('Publisher') -cne $script:CodexPackagePublisher -or
        $identity.GetAttribute('Version') -ne $package.Version.ToString()) {
        throw 'The Appx manifest identity does not match the registered OpenAI.Codex package.'
    }

    $apps = $manifest.SelectNodes('/appx:Package/appx:Applications/appx:Application[@Id="App"]', $namespaces)
    if ($apps.Count -ne 1) {
        throw 'The registered OpenAI.Codex package must declare exactly one application with ID App.'
    }
    $relativeExe = $apps[0].GetAttribute('Executable')
    if ([string]::IsNullOrWhiteSpace($relativeExe) -or [IO.Path]::IsPathRooted($relativeExe) -or
        $relativeExe -match '[<>:"|?*]' -or [IO.Path]::GetExtension($relativeExe) -ine '.exe') {
        throw 'The Appx manifest must declare a relative application executable.'
    }

    $exePath = [IO.Path]::GetFullPath((Join-Path $root $relativeExe))
    $rootPrefix = $root.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    if (-not $exePath.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw 'The Appx manifest points to an executable outside the package.'
    }
    if (-not (Test-Path -LiteralPath $exePath -PathType Leaf -ErrorAction Stop)) {
        throw 'The Appx manifest executable was not found in the registered OpenAI.Codex package.'
    }
    for ($path = $exePath; $path.StartsWith($rootPrefix, [StringComparison]::OrdinalIgnoreCase);
        $path = [IO.Path]::GetDirectoryName($path)) {
        if ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint) {
            throw 'The Appx manifest executable crosses a filesystem redirect.'
        }
    }

    # Use the package-specific execution alias so Windows supplies the Store identity.
    $aliasPath = $null
    $aliasNode = $apps[0].SelectSingleNode("./*[local-name()='Extensions']/*[@Category='windows.appExecutionAlias']/*[local-name()='AppExecutionAlias']/*[local-name()='ExecutionAlias' and @Alias='chatgpt-desktop.exe']")
    if ($null -ne $aliasNode) {
        $localRoot = [Environment]::GetFolderPath('LocalApplicationData')
        $aliasPath = Join-Path $localRoot ('Microsoft\WindowsApps\' + $package.FamilyName + '\chatgpt-desktop.exe')
    }

    [pscustomobject]@{
        Path = $exePath
        ExecutionAlias = $aliasPath
        Root = $root
        Version = $package.Version
        FamilyName = $package.FamilyName
        AppId = $package.FamilyName + '!App'
    }
}

function Resolve-CodexStorePackage {
    [CmdletBinding()]
    param([switch]$RequireAppxRegistration)

    Resolve-CodexStorePackageFromCandidates -Candidates @(Get-RegisteredCodexPackage -RequireAppxRegistration:$RequireAppxRegistration)
}

Export-ModuleMember -Function Resolve-CodexStorePackage
