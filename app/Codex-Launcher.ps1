[CmdletBinding()]
param(
    [switch]$VerifyLayout,
    [string]$PreviewPath,
    [switch]$RequireNoConsole,
    [switch]$VerifyCatalog
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
if ($RequireNoConsole) {
    if (-not ('CodexLauncherVerification.Console' -as [type])) {
        Add-Type -Namespace CodexLauncherVerification -Name Console -MemberDefinition @'
[DllImport("kernel32.dll")]
public static extern uint GetConsoleCP();
'@
    }
    if ([CodexLauncherVerification.Console]::GetConsoleCP() -ne 0) {
        throw 'O PowerShell arrancou com uma consola associada.'
    }
}
if ($VerifyCatalog) {
    & (Join-Path $PSScriptRoot 'Show-ChatTransfer.ps1') -VerifyPersonalCatalog
    return
}
Add-Type -AssemblyName PresentationFramework

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Codex Profile Launcher" Width="428" SizeToContent="Height"
        WindowStartupLocation="CenterScreen" ResizeMode="CanMinimize"
        Background="#111C29" Foreground="#F0F4FA" FontFamily="Segoe UI">
    <Window.Resources>
        <Style x:Key="ProfileButton" TargetType="Button">
            <Setter Property="Background" Value="#1B2B3D"/>
            <Setter Property="Foreground" Value="#F0F4FA"/>
            <Setter Property="Padding" Value="12,10"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Surface" BorderThickness="2" CornerRadius="8"
                                BorderBrush="Transparent" Background="{TemplateBinding Background}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}"
                                              VerticalAlignment="Center" RecognizesAccessKey="True"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Surface" Property="Background" Value="#243950"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Surface" Property="BorderBrush" Value="#A9DBFF"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Surface" Property="Opacity" Value="0.57"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>
    <StackPanel x:Name="LauncherSurface" Margin="23,20,23,19" Background="#111C29"
                KeyboardNavigation.TabNavigation="Cycle">
        <TextBlock Text="Codex Launcher" FontWeight="SemiBold" FontSize="25"/>
        <Button x:Name="PlusButton" Style="{StaticResource ProfileButton}" Margin="0,17,0,0"
                AutomationProperties.Name="Abrir Plus" ToolTip="Alt+P">
            <StackPanel Orientation="Horizontal">
                <Border Width="37" Height="37" CornerRadius="6" Background="#174840" Margin="0,0,13,0">
                    <TextBlock Text="P" FontWeight="SemiBold" FontSize="19" Foreground="#A5F1DD"
                               HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
                <StackPanel VerticalAlignment="Center">
                    <AccessText x:Name="PlusLabel" Text="_Plus" FontSize="15" FontWeight="SemiBold"/>
                    <TextBlock Text="Conta pessoal" FontSize="12" Foreground="#B0C2D5"/>
                </StackPanel>
            </StackPanel>
        </Button>
        <Button x:Name="BusinessButton" Style="{StaticResource ProfileButton}" Margin="0,8,0,0"
                AutomationProperties.Name="Abrir Business" ToolTip="Alt+C">
            <StackPanel Orientation="Horizontal">
                <Border Width="37" Height="37" CornerRadius="6" Background="#4C3C28" Margin="0,0,13,0">
                    <TextBlock Text="C" FontWeight="SemiBold" FontSize="19" Foreground="#FFD99F"
                               HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
                <StackPanel VerticalAlignment="Center">
                    <AccessText x:Name="BusinessLabel" Text="_CeM Business" FontSize="15" FontWeight="SemiBold"/>
                    <TextBlock Text="Perfil do piloto" FontSize="12" Foreground="#B0C2D5"/>
                </StackPanel>
            </StackPanel>
        </Button>
        <Button x:Name="TransferButton" Content="Copiar c_hats…" Margin="0,13,0,0" Padding="12,5"
                HorizontalAlignment="Left" AutomationProperties.Name="Copiar chats para Business"/>
        <TextBlock x:Name="StatusText" Text="Escolhe um perfil." TextWrapping="Wrap" Margin="1,10,0,0"
                   Foreground="#B0C2D5" FontSize="12" AutomationProperties.LiveSetting="Polite"/>
    </StackPanel>
</Window>
'@

$xmlReader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($xaml))
try { $window = [System.Windows.Markup.XamlReader]::Load($xmlReader) }
finally { $xmlReader.Dispose() }
$iconFile = Join-Path $PSScriptRoot 'CodexLauncher.ico'
if (Test-Path -LiteralPath $iconFile -PathType Leaf) {
    $iconStream = [IO.File]::OpenRead($iconFile)
    try {
        $icon = [Windows.Media.Imaging.IconBitmapDecoder]::new($iconStream,
            [Windows.Media.Imaging.BitmapCreateOptions]::None, [Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
        $window.Icon = $icon.Frames | Sort-Object PixelWidth -Descending | Select-Object -First 1
    } finally { $iconStream.Dispose() }
}
$plus = $window.FindName('PlusButton')
$business = $window.FindName('BusinessButton')
$status = $window.FindName('StatusText')
$transfer = $window.FindName('TransferButton')
$surface = $window.FindName('LauncherSurface')
$plus.Add_Click({ Open-CodexProfile -Profile Plus -Label 'Plus' })
$business.Add_Click({ Open-CodexProfile -Profile Business -Label 'Business' })

if ($VerifyLayout) {
    $script:verifiedRoutes = [System.Collections.Generic.List[string]]::new()
    function Open-CodexProfile([string]$Profile, [string]$Label) { $script:verifiedRoutes.Add($Profile) }
    $controlsVerified = 0
    foreach ($button in @($plus, $business)) {
        if ($button -is [System.Windows.Controls.Button] -and $button.Focusable -and $button.IsTabStop) {
            $controlsVerified++
            $button.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        }
    }
    if (($script:verifiedRoutes -join ',') -ne 'Plus,Business') { throw 'Os botões não abriram os perfis esperados.' }
    if ($window.FindName('PlusLabel').Text -ne '_Plus' -or $window.FindName('BusinessLabel').Text -ne '_CeM Business') {
        throw 'As teclas de acesso dos perfis não foram atribuídas.'
    }
    if ($transfer -isnot [System.Windows.Controls.Button]) { throw 'Falta o botão Copiar chats.' }
    & (Join-Path $PSScriptRoot 'Show-ChatTransfer.ps1') -VerifyLayout
    if ($PreviewPath) {
        $surface.Measure([System.Windows.Size]::new(380, 500))
        $height = [int][Math]::Ceiling($surface.DesiredSize.Height)
        $surface.Arrange([System.Windows.Rect]::new(0, 0, 380, $height))
        $bitmap = [System.Windows.Media.Imaging.RenderTargetBitmap]::new(380, $height, 96, 96,
            [System.Windows.Media.PixelFormats]::Pbgra32)
        $bitmap.Render($surface)
        $encoder = [System.Windows.Media.Imaging.PngBitmapEncoder]::new()
        $encoder.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
        $file = [System.IO.File]::Open($PreviewPath, [System.IO.FileMode]::CreateNew)
        try { $encoder.Save($file) } finally { $file.Dispose() }
    }
    $window.Close()
    [pscustomobject]@{
        ControlsVerified = $controlsVerified
        AllowsMinimize = $window.ResizeMode -ne [System.Windows.ResizeMode]::NoResize
        HasCustomIcon = $null -ne $window.Icon
    }
    return
}

$script:pending = $null
$openingTimer = [System.Windows.Threading.DispatcherTimer]::new()
$openingTimer.Interval = [TimeSpan]::FromMilliseconds(100)

function Open-CodexProfile([string]$Profile, [string]$Label) {
    if ($null -ne $script:pending) { return }
    $plus.IsEnabled = $false
    $business.IsEnabled = $false
    $transfer.IsEnabled = $false
    $status.Text = "A abrir $Label…"
    $worker = [PowerShell]::Create()
    try {
        $null = $worker.AddScript({
            param($Root, $Profile)
            $ErrorActionPreference = 'Stop'
            if ($Profile -eq 'Plus') {
                Import-Module (Join-Path $Root 'Codex.StorePackage.psm1')
                $package = Resolve-CodexStorePackage -RequireAppxRegistration
                $explorer = Join-Path $env:SystemRoot 'explorer.exe'
                Start-Process -FilePath $explorer -ArgumentList ('shell:AppsFolder\' + $package.AppId)
                'Pedido para abrir o Plus enviado.'
            } else {
                $result = & (Join-Path $Root 'Invoke-CodexPilot.ps1') -Action Start
                $windowState = 'Exited'
                if ($result.WindowObserved) {
                    $windowState = 'Opened'
                } elseif ($result.ProcessId) {
                    $profileProcess = Get-Process -Id $result.ProcessId -ErrorAction SilentlyContinue
                    if ($profileProcess) {
                        try {
                            Import-Module (Join-Path $Root 'Codex.Pilot.psm1')
                            $windowState = Wait-CodexPilotWindow -Process $profileProcess
                        } finally { $profileProcess.Dispose() }
                    }
                }
                switch ($windowState) {
                    'Opened' { 'Janela Business aberta.' }
                    'Exited' { 'O processo Business terminou antes de a janela ser confirmada.' }
                    'TimedOut' { 'Pedido enviado. Não foi possível confirmar a janela Business.' }
                }
            }
        }).AddArgument($PSScriptRoot).AddArgument($Profile)
        $script:pending = @{ Worker = $worker; Invocation = $worker.BeginInvoke(); Label = $Label }
        $openingTimer.Start()
    } catch {
        $worker.Dispose()
        $plus.IsEnabled = $true
        $business.IsEnabled = $true
        $transfer.IsEnabled = $true
        $status.Text = "Falha ao abrir $Label. $($_.Exception.Message)"
    }
}

$openingTimer.Add_Tick({
    if ($null -eq $script:pending -or -not $script:pending.Invocation.IsCompleted) { return }
    $openingTimer.Stop()
    $operation = $script:pending
    try {
        $result = $operation.Worker.EndInvoke($operation.Invocation)
        $status.Text = [string]($result | Select-Object -Last 1)
    } catch {
        $status.Text = "Falha ao abrir $($operation.Label). $($_.Exception.Message)"
    } finally {
        $operation.Worker.Dispose()
        $script:pending = $null
        $plus.IsEnabled = $true
        $business.IsEnabled = $true
        $transfer.IsEnabled = $true
    }
})
$transfer.Add_Click({
    try {
        if (& (Join-Path $PSScriptRoot 'Show-ChatTransfer.ps1') -Owner $window) {
            Open-CodexProfile -Profile Business -Label 'Business'
        }
    } catch { $status.Text = "Falha ao abrir Copiar chats. $($_.Exception.Message)" }
})
$window.Add_Closing({
    param($sender, $eventArgs)
    if ($null -ne $script:pending) { $eventArgs.Cancel = $true }
})
$null = $window.ShowDialog()
