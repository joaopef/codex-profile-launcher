param($Owner, [switch]$VerifyLayout, [string]$VerifyWorkflowHome, [string]$VerifyPreviewPath, [switch]$VerifyPersonalCatalog)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
Add-Type -AssemblyName PresentationFramework, System.Windows.Forms

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Copiar chats para Business" Width="960" Height="650" MinWidth="680" MinHeight="440"
        WindowStartupLocation="CenterOwner" Background="#202124" Foreground="#F0F3F4" FontFamily="Segoe UI">
    <Window.Resources>
        <BooleanToVisibilityConverter x:Key="VisibleWhenMarked"/>
        <Style TargetType="Button">
            <Setter Property="Padding" Value="12,6"/>
            <Setter Property="MinHeight" Value="30"/>
            <Setter Property="Background" Value="#2E3338"/>
            <Setter Property="Foreground" Value="#F0F3F4"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="ButtonSurface" Background="{TemplateBinding Background}" BorderBrush="#434C53"
                                BorderThickness="1" CornerRadius="8" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center" RecognizesAccessKey="True"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="ButtonSurface" Property="Background" Value="#3A4449"/></Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="ButtonSurface" Property="BorderBrush" Value="#A0E9DB"/></Trigger>
                            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="ButtonSurface" Property="Opacity" Value="0.5"/></Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>
    <Grid Margin="20">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
        <DockPanel Margin="0,0,0,14">
            <Button x:Name="WebSource" DockPanel.Dock="Right" Content="Importar export do _ChatGPT…" Margin="8,0,0,0"/>
            <Button x:Name="CodexSource" DockPanel.Dock="Right" Content="_Codex pessoal" Margin="8,0,0,0"/>
            <TextBlock Text="Copiar chats" FontSize="24" FontWeight="SemiBold" VerticalAlignment="Center"/>
        </DockPanel>
        <Grid Grid.Row="1">
            <Grid.ColumnDefinitions><ColumnDefinition Width="2*"/><ColumnDefinition Width="14"/><ColumnDefinition Width="3*"/></Grid.ColumnDefinitions>
            <Grid>
                <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>
                <Label Content="Pesquisar pelo _título" Target="{Binding ElementName=SearchBox}" Foreground="#BDC5C9" Padding="0,0,0,5"/>
                <TextBox x:Name="SearchBox" Grid.Row="1" Padding="7,6" Margin="0,0,0,9" Background="#2B2D31"
                         Foreground="#F0F3F4" CaretBrush="#F0F3F4" BorderBrush="#434C53"/>
                <ListBox x:Name="ChatList" Grid.Row="2" SelectionMode="Single"
                         Background="#26282B" Foreground="#F0F3F4" BorderBrush="#383C40" Padding="4"
                         ScrollViewer.HorizontalScrollBarVisibility="Disabled" AutomationProperties.Name="Chats disponíveis">
                    <ListBox.ItemContainerStyle>
                        <Style TargetType="ListBoxItem">
                            <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
                            <Setter Property="Foreground" Value="#F0F3F4"/>
                            <Setter Property="Template">
                                <Setter.Value>
                                    <ControlTemplate TargetType="ListBoxItem">
                                        <Border x:Name="RowSurface" Background="Transparent" BorderThickness="1" BorderBrush="Transparent"
                                                CornerRadius="7" Padding="7,4">
                                            <ContentPresenter/>
                                        </Border>
                                        <ControlTemplate.Triggers>
                                            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="RowSurface" Property="Background" Value="#31373A"/></Trigger>
                                            <Trigger Property="IsSelected" Value="True"><Setter TargetName="RowSurface" Property="Background" Value="#354B49"/></Trigger>
                                            <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="RowSurface" Property="BorderBrush" Value="#A0E9DB"/></Trigger>
                                        </ControlTemplate.Triggers>
                                    </ControlTemplate>
                                </Setter.Value>
                            </Setter>
                        </Style>
                    </ListBox.ItemContainerStyle>
                    <ListBox.ItemTemplate>
                        <DataTemplate>
                            <StackPanel Margin="4,5" ToolTip="{Binding Title}">
                                <TextBlock Text="{Binding Title}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                                <TextBlock Text="{Binding Detail}" FontSize="11" Foreground="#BDC5C9" Margin="0,3,0,0"/>
                                <TextBlock Text="Selecionado para copiar" FontSize="11" Foreground="#9BE4C2" Margin="0,3,0,0"
                                           Visibility="{Binding Marked, Converter={StaticResource VisibleWhenMarked}}"/>
                            </StackPanel>
                        </DataTemplate>
                    </ListBox.ItemTemplate>
                </ListBox>
            </Grid>
            <Grid Grid.Column="2">
                <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
                <StackPanel Margin="1,0,0,10">
                    <TextBlock x:Name="ChatTitle" Text="Escolhe um chat para ler" FontSize="20" FontWeight="SemiBold" TextWrapping="Wrap"/>
                    <TextBlock x:Name="ChatDetail" Foreground="#BDC5C9" Margin="0,4,0,0"/>
                </StackPanel>
                <Border Grid.Row="1" BorderThickness="1" BorderBrush="#383C40" Background="#242628" CornerRadius="9">
                    <FlowDocumentScrollViewer x:Name="Preview" VerticalScrollBarVisibility="Auto" IsToolBarVisible="False"
                                              IsSelectionEnabled="True" AutomationProperties.Name="Mensagens do chat"/>
                </Border>
                <Button x:Name="MarkButton" Grid.Row="2" Content="_Selecionar para copiar" IsEnabled="False" Background="#304743"
                        HorizontalAlignment="Left" Margin="0,9,0,0"/>
            </Grid>
        </Grid>
        <TextBlock x:Name="Status" Grid.Row="2" Margin="0,12,0,10" Foreground="#BDC5C9" TextWrapping="Wrap"
                   Text="Abre um chat para leres as mensagens." AutomationProperties.LiveSetting="Polite"/>
        <StackPanel Grid.Row="3" Orientation="Horizontal" HorizontalAlignment="Right">
            <Button x:Name="SaveButton" Content="_Guardar chats selecionados…" IsEnabled="False" Margin="0,0,8,0"/>
            <Button x:Name="BusinessButton" Content="Abrir _Business" IsEnabled="False" Margin="0,0,8,0"/>
            <Button Content="Fechar" IsCancel="True"/>
        </StackPanel>
    </Grid>
</Window>
'@

$reader = [Xml.XmlReader]::Create([IO.StringReader]::new($xaml))
try { $dialog = [Windows.Markup.XamlReader]::Load($reader) } finally { $reader.Dispose() }
if ($VerifyLayout) {
    foreach ($name in @('WebSource','CodexSource','SearchBox','ChatList','ChatTitle','ChatDetail','Preview','MarkButton','SaveButton','BusinessButton')) {
        if ($null -eq $dialog.FindName($name)) { throw "Falta o controlo $name no diálogo de cópia." }
    }
    $dialog.Close()
    return
}

if ($null -ne $Owner) {
    $dialog.Owner = $Owner
    $dialog.Icon = $Owner.Icon
}
$web = $dialog.FindName('WebSource')
$codex = $dialog.FindName('CodexSource')
$search = $dialog.FindName('SearchBox')
$list = $dialog.FindName('ChatList')
$preview = $dialog.FindName('Preview')
$chatTitle = $dialog.FindName('ChatTitle')
$chatDetail = $dialog.FindName('ChatDetail')
$mark = $dialog.FindName('MarkButton')
$notice = $dialog.FindName('Status')
$save = $dialog.FindName('SaveButton')
$business = $dialog.FindName('BusinessButton')
$module = Join-Path $PSScriptRoot 'Codex.ChatTransfer.psm1'
$state = @{ Catalog = @(); Marked = [ordered]@{}; Opened = $null; Saved = $false; Work = $null; Refreshing = $false }
$timer = [Windows.Threading.DispatcherTimer]::new()
$timer.Interval = [TimeSpan]::FromMilliseconds(100)

if (-not ('CodexProfileLauncher.ChatListRow' -as [type])) {
    Add-Type -TypeDefinition @'
using System.ComponentModel;
namespace CodexProfileLauncher
{
    public sealed class ChatListRow : INotifyPropertyChanged
    {
        public event PropertyChangedEventHandler PropertyChanged;
        public string Key { get; set; }
        public string Title { get; set; }
        public string Detail { get; set; }
        public object Chat { get; set; }
        private bool marked;
        public bool Marked
        {
            get { return marked; }
            set
            {
                if (value == marked) return;
                marked = value;
                if (PropertyChanged != null) PropertyChanged(this, new PropertyChangedEventArgs("Marked"));
            }
        }
    }
}
'@
}

function Sync-TransferButtons {
    $idle = $null -eq $state.Work
    $web.IsEnabled = $idle
    $codex.IsEnabled = $idle
    $search.IsEnabled = $idle
    $list.IsEnabled = $idle
    $mark.IsEnabled = $idle -and $null -ne $state.Opened
    $mark.Content = if ($mark.IsEnabled -and $list.SelectedItem.Marked) { '_Retirar da seleção' } else { '_Selecionar para copiar' }
    $save.IsEnabled = $idle -and $state.Marked.Count -gt 0
    $save.Content = if ($state.Marked.Count) { "_Guardar seleção ($($state.Marked.Count))…" } else { '_Guardar chats selecionados…' }
    $business.IsEnabled = $idle -and $state.Saved
}

function Start-TransferWork([string]$Command, [hashtable]$Parameters, [string]$ProgressText, [scriptblock]$Complete) {
    if ($null -ne $state.Work) { return }
    $notice.Text = $ProgressText
    $worker = [PowerShell]::Create()
    try {
        $null = $worker.AddCommand('Import-Module').AddArgument($module).AddParameter('ErrorAction', 'Stop').AddStatement()
        $null = $worker.AddCommand($Command).AddParameters($Parameters).AddParameter('ErrorAction', 'Stop')
        $state.Work = @{ Worker = $worker; Invocation = $worker.BeginInvoke(); Complete = $Complete }
        Sync-TransferButtons
        $timer.Start()
    } catch {
        $worker.Dispose()
        $notice.Text = $_.Exception.Message
        Sync-TransferButtons
    }
}

function Update-TransferList {
    $searchText = $search.Text.Trim()
    $visible = @($state.Catalog | Where-Object { $_.Title.IndexOf($searchText, [StringComparison]::CurrentCultureIgnoreCase) -ge 0 })
    $previous = $list.SelectedItem
    $state.Refreshing = $true
    try {
        $list.ItemsSource = $visible
        if ($null -ne $previous -and $previous -in $visible) { $list.SelectedItem = $previous }
    } finally { $state.Refreshing = $false }
    if ($null -eq $list.SelectedItem) {
        $state.Opened = $null
        $chatTitle.Text = 'Escolhe um chat para ler'
        $chatDetail.Text = ''
        $preview.Document = $null
    }
    $notice.Text = if ($list.Items.Count) { "$($list.Items.Count) chats. Clica num título para ler." } else { 'Nenhum chat encontrado nesta origem ou pesquisa.' }
    Sync-TransferButtons
}

function Add-ChatInlineText([Windows.Documents.Paragraph]$Paragraph, [string]$Line) {
    $position = 0
    foreach ($token in [regex]::Matches($Line, '\*\*[^*]+\*\*|`[^`]+`')) {
        if ($token.Index -gt $position) {
            $Paragraph.Inlines.Add([Windows.Documents.Run]::new($Line.Substring($position, $token.Index - $position)))
        }
        if ($token.Value.StartsWith('**')) {
            $run = [Windows.Documents.Run]::new($token.Value.Substring(2, $token.Length - 4))
            $run.FontWeight = [Windows.FontWeights]::SemiBold
        } else {
            $run = [Windows.Documents.Run]::new($token.Value.Substring(1, $token.Length - 2))
            $run.FontFamily = [Windows.Media.FontFamily]::new('Consolas')
        }
        $Paragraph.Inlines.Add($run)
        $position = $token.Index + $token.Length
    }
    if ($position -lt $Line.Length) { $Paragraph.Inlines.Add([Windows.Documents.Run]::new($Line.Substring($position))) }
}

function Show-ChatMessages([object[]]$Messages) {
    $colors = [Windows.Media.BrushConverter]::new()
    $document = [Windows.Documents.FlowDocument]::new()
    $document.FontFamily = [Windows.Media.FontFamily]::new('Segoe UI')
    $document.FontSize = 14
    $document.Foreground = $colors.ConvertFromString('#F0F3F4')
    $document.PagePadding = [Windows.Thickness]::new(20)
    $userBackground = $colors.ConvertFromString('#334542')
    $muted = $colors.ConvertFromString('#B6C9C5')
    foreach ($message in $Messages) {
        $isUser = $message.Role -eq 'user'
        $card = [Windows.Documents.Section]::new()
        if ($isUser) { $card.Background = $userBackground }
        $card.Padding = [Windows.Thickness]::new(14, 10, 14, 10)
        $card.Margin = if ($isUser) { [Windows.Thickness]::new(60, 0, 0, 13) } else { [Windows.Thickness]::new(0, 0, 25, 15) }
        $label = [Windows.Documents.Paragraph]::new([Windows.Documents.Run]::new($(if ($isUser) { 'Tu' } else { 'Assistente' })))
        $label.FontSize = 12
        $label.FontWeight = [Windows.FontWeights]::SemiBold
        $label.Foreground = $muted
        $label.Margin = [Windows.Thickness]::new(0, 0, 0, 6)
        $card.Blocks.Add($label)
        $codeBlock = $false
        foreach ($line in ($message.Text -split '\r?\n')) {
            if ($line -match '^\s*```') { $codeBlock = -not $codeBlock; continue }
            $paragraph = [Windows.Documents.Paragraph]::new()
            $paragraph.Margin = [Windows.Thickness]::new(0, 0, 0, 3)
            if ($codeBlock) {
                $paragraph.FontFamily = [Windows.Media.FontFamily]::new('Consolas')
                $paragraph.Inlines.Add([Windows.Documents.Run]::new($line))
            } elseif ($line -match '^\s{0,3}#{1,6}\s+(?<heading>.+)$') {
                $paragraph.FontSize = 17
                $paragraph.FontWeight = [Windows.FontWeights]::SemiBold
                Add-ChatInlineText $paragraph $Matches.heading
            } else {
                Add-ChatInlineText $paragraph ($line -replace '^\s{0,3}[-*]\s+', '• ')
            }
            if ($paragraph.Inlines.Count -eq 0) { $paragraph.Inlines.Add([Windows.Documents.Run]::new(' ')) }
            $card.Blocks.Add($paragraph)
        }
        $document.Blocks.Add($card)
    }
    $preview.Document = $document
}

$timer.Add_Tick({
    if ($null -eq $state.Work -or -not $state.Work.Invocation.IsCompleted) { return }
    $timer.Stop()
    $task = $state.Work
    try {
        $results = $task.Worker.EndInvoke($task.Invocation)
        if ($task.Worker.Streams.Error.Count) { throw $task.Worker.Streams.Error[0] }
        & $task.Complete $results
    } catch { $notice.Text = $_.Exception.Message }
    finally {
        $task.Worker.Dispose()
        $state.Work = $null
        Sync-TransferButtons
    }
})

$catalogLoaded = {
    param($results)
    $state.Catalog = @(foreach ($entry in $results) {
        $row = [CodexProfileLauncher.ChatListRow]::new()
        $row.Chat = $entry
        $row.Title = $entry.Title
        $row.Detail = if ($entry.Updated) { $entry.Source + '  ' + $entry.Updated.ToString('dd/MM/yyyy HH:mm') } else { $entry.Source }
        if ($entry.Source -eq 'Codex local') {
            $row.Key = 'Codex:' + $entry.ThreadId
            if ($entry.Archived) { $row.Detail += '  ·  Arquivado' }
        } else {
            $id = $entry.Conversation.PSObject.Properties['id']
            if (-not $id -or -not $id.Value) { $id = $entry.Conversation.PSObject.Properties['conversation_id'] }
            $row.Key = if ($id -and $id.Value) { 'Web:' + $id.Value } else { 'Web:' + [Guid]::NewGuid().ToString('N') }
        }
        $row.Marked = $state.Marked.Contains($row.Key)
        $row
    })
    Update-TransferList
}

$codex.Add_Click({ Start-TransferWork 'Get-CodexTransferChats' @{} 'A procurar os chats locais do Plus…' $catalogLoaded })
$web.Add_Click({
    $picker = [Microsoft.Win32.OpenFileDialog]::new()
    $picker.Title = 'Selecionar o export da conta pessoal'
    $picker.Filter = 'Export do ChatGPT (*.zip;*.json)|*.zip;*.json'
    if ($picker.ShowDialog($dialog)) {
        Start-TransferWork 'Read-ChatGptTransferExport' @{ Path = $picker.FileName } 'A ler o export do ChatGPT…' $catalogLoaded
    }
})
$search.Add_TextChanged({ if ($null -eq $state.Work) { Update-TransferList } })
$list.Add_SelectionChanged({
    if ($state.Refreshing -or $null -ne $state.Work) { return }
    $row = $list.SelectedItem
    $state.Opened = $null
    $preview.Document = $null
    Sync-TransferButtons
    if ($null -eq $row) { return }
    $chatTitle.Text = $row.Title
    $chatDetail.Text = $row.Detail
    if ($row.Marked) {
        $state.Opened = $state.Marked[$row.Key]
        Show-ChatMessages $state.Opened.Messages
        Sync-TransferButtons
        return
    }
    Start-TransferWork 'Get-ChatTransferDrafts' @{ Chats = @($row.Chat) } 'A abrir a conversa…' {
        param($results)
        $state.Opened = $results | Select-Object -First 1
        Show-ChatMessages $state.Opened.Messages
        $notice.Text = 'Lê a conversa e decide se a queres selecionar para copiar.'
    }
})
$mark.Add_Click({
    $row = $list.SelectedItem
    if ($null -eq $row -or $null -eq $state.Opened) { return }
    if ($row.Marked) {
        $state.Marked.Remove($row.Key)
        $row.Marked = $false
    } else {
        $state.Marked[$row.Key] = $state.Opened
        $row.Marked = $true
    }
    $notice.Text = "Chats selecionados para copiar: $($state.Marked.Count)."
    Sync-TransferButtons
})
$save.Add_Click({
    $picker = [System.Windows.Forms.FolderBrowserDialog]::new()
    try {
        $picker.Description = 'Escolhe onde guardar os Markdown selecionados.'
        if ($picker.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        Start-TransferWork 'Save-ChatTransferMarkdown' @{ Chats = @($state.Marked.Values | ForEach-Object { $_ }); Destination = $picker.SelectedPath } 'A guardar os ficheiros…' {
            param($results)
            $paths = @($results | ForEach-Object { $_ })
            if ($paths.Count -gt 0) {
                $state.Saved = $true
                $notice.Text = "$($paths.Count) Markdown guardados em $(Split-Path -Parent $paths[0]). Anexa-os num chat novo no Business."
            }
        }
    } finally { $picker.Dispose() }
})
$business.Add_Click({ $dialog.DialogResult = $true })
$dialog.Add_Closing({ param($sender, $eventArgs); if ($null -ne $state.Work) { $eventArgs.Cancel = $true } })
$dialog.Add_Loaded({
    $source = @{}
    if ($VerifyWorkflowHome) { $source.HomePath = $VerifyWorkflowHome }
    Start-TransferWork 'Get-CodexTransferChats' $source 'A procurar os chats locais do Plus…' $catalogLoaded
})

if ($VerifyWorkflowHome -or $VerifyPersonalCatalog) {
    $dialog.Opacity = 0
    $dialog.ShowInTaskbar = $false
    $check = @{ Started = [Diagnostics.Stopwatch]::StartNew(); Selected = $false; Passed = $false }
    $testTimer = [Windows.Threading.DispatcherTimer]::new()
    $testTimer.Interval = [TimeSpan]::FromMilliseconds(150)
    $testTimer.Add_Tick({
        if ($check.Started.Elapsed.TotalSeconds -gt 12) {
            $testTimer.Stop()
            if ($state.Work) { $state.Work.Worker.Dispose(); $state.Work = $null }
            $dialog.Close()
        } elseif ($null -eq $state.Work -and $list.Items.Count -gt 0) {
            if ($VerifyPersonalCatalog) {
                $check.Passed = $list.Items.Count -eq $state.Catalog.Count -and
                    @($state.Catalog.Key | Sort-Object -Unique).Count -eq $state.Catalog.Count
                $testTimer.Stop()
                $dialog.Close()
                return
            }
            if (-not $check.Selected) {
                $check.Selected = $true
                $list.SelectedIndex = 0
            } else {
                if ($preview.Document) {
                    $shown = [Windows.Documents.TextRange]::new($preview.Document.ContentStart, $preview.Document.ContentEnd).Text
                    $readable = $chatTitle.Text -eq 'Projeto piloto' -and $shown.Contains('Pergunta local') -and
                        $shown.Contains('Resposta local') -and -not $shown.Contains('**Resposta local**') -and -not $shown.Contains('## Utilizador')
                    $separate = $mark.IsEnabled -and -not $save.IsEnabled
                    $mark.RaiseEvent([Windows.RoutedEventArgs]::new([Windows.Controls.Primitives.ButtonBase]::ClickEvent))
                    $marked = $save.IsEnabled -and $list.SelectedItem.Marked -and $state.Marked.Count -eq 1
                    if ($VerifyPreviewPath) {
                        $dialog.UpdateLayout()
                        $content = $dialog.Content
                        $bitmap = [Windows.Media.Imaging.RenderTargetBitmap]::new([int]($content.ActualWidth + 40),
                            [int]($content.ActualHeight + 40), 96, 96, [Windows.Media.PixelFormats]::Pbgra32)
                        $bitmap.Render($content)
                        $png = [Windows.Media.Imaging.PngBitmapEncoder]::new()
                        $png.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($bitmap))
                        $file = [IO.File]::Open($VerifyPreviewPath, [IO.FileMode]::CreateNew)
                        try { $png.Save($file) } finally { $file.Dispose() }
                    }
                    $search.Text = 'filtro sem correspondência'
                    $keptWhileHidden = $save.IsEnabled -and $list.Items.Count -eq 0
                    $search.Clear()
                    $markedAfterFilter = $list.Items.Count -eq 1 -and $list.Items[0].Marked
                    $check.Passed = $readable -and $separate -and $marked -and $keptWhileHidden -and $markedAfterFilter
                }
                $testTimer.Stop()
                $dialog.Close()
            }
        }
    })
    $testTimer.Start()
    $null = $dialog.ShowDialog()
    if (-not $check.Passed) { throw "A verificação da lista ou da leitura do chat falhou. $($notice.Text)" }
    return
}
$dialog.ShowDialog()
