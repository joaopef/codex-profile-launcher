Set-StrictMode -Version Latest

function Get-ChatProperty($Object, [string]$Name) {
    if ($null -ne $Object) {
        $property = $Object.PSObject.Properties[$Name]
        if ($null -ne $property) { $property.Value }
    }
}

function Read-LocalChatRecords([string]$Path) {
    $share = [IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete
    $stream = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, $share)
    $reader = [IO.StreamReader]::new($stream)
    try {
        while ($null -ne ($line = $reader.ReadLine())) {
            if ([string]::IsNullOrWhiteSpace($line)) { continue }
            try { ConvertFrom-Json -InputObject $line -ErrorAction Stop } catch { continue }
        }
    } finally { $reader.Dispose() }
}

function Get-LocalCatalogDatabase([string]$HomePath, [string]$Prefix) {
    Get-ChildItem -LiteralPath $HomePath -File -Filter ($Prefix + '_*.sqlite') | Where-Object {
        $_.BaseName -match ('^' + $Prefix + '_\d+$') -and -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint)
    } | Sort-Object { [int]($_.BaseName -replace '^.*_', '') } -Descending | Select-Object -First 1
}

function Resolve-CodexRolloutPath([string]$StoredPath, [string]$RootPrefix) {
    if (-not $StoredPath) { return }
    if ($StoredPath.StartsWith('\\?\UNC\', [StringComparison]::OrdinalIgnoreCase)) {
        $StoredPath = '\\' + $StoredPath.Substring(8)
    } elseif ($StoredPath.StartsWith('\\?\', [StringComparison]::Ordinal)) {
        $StoredPath = $StoredPath.Substring(4)
    }

    # SQLite also retains legacy or synthetic paths. Reading the transcript from
    # the catalog must work even if no safe filesystem fallback can be resolved.
    if ($StoredPath -notmatch '^(?:[a-z]:[\\/]|\\\\[^\\]+\\[^\\]+\\)' -or
        ($StoredPath -replace '^[a-z]:', '') -match '[<>:"|?*\x00-\x1f]') { return }
    try { $resolved = [IO.Path]::GetFullPath($StoredPath) }
    catch [ArgumentException], [NotSupportedException], [IO.PathTooLongException] { return }
    if ($resolved.StartsWith($RootPrefix, [StringComparison]::OrdinalIgnoreCase) -and
        $resolved.EndsWith('.jsonl', [StringComparison]::OrdinalIgnoreCase)) { $resolved }
}

function Read-CodexHistoryCatalog([IO.FileInfo]$Catalog, [string]$HomePath) {
    if (-not ('CodexProfileLauncher.CodexHistorySqlite' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'CodexHistorySqlite.cs')
    }
    $columns = @([CodexProfileLauncher.CodexHistorySqlite]::Query($Catalog.FullName, 'PRAGMA table_info(threads)', $null) |
        ForEach-Object { $_[1] })
    if ($columns.Count -eq 0) { throw 'A base do Codex não contém um catálogo de chats reconhecido.' }
    $names = @('name', 'title', 'first_user_message') | Where-Object { $_ -in $columns } | ForEach-Object { "NULLIF(TRIM($_), '')" }
    $title = 'COALESCE(' + (@($names) + "'Chat Codex sem título'" -join ', ') + ')'
    $clock = @('recency_at_ms', 'updated_at_ms', 'updated_at * 1000') | Where-Object { ($_ -split ' ')[0] -in $columns }
    $time = 'COALESCE(' + (@($clock) + '0' -join ', ') + ')'
    $filter = if ('thread_source' -in $columns) {
        "COALESCE(thread_source, '') NOT IN ('subagent','guardian_review') AND (thread_source IS NOT NULL OR lower(COALESCE(source,'')) NOT LIKE '%subagent%')"
    } else { "lower(COALESCE(source,'')) NOT LIKE '%subagent%'" }
    $archived = if ('archived' -in $columns) { 'archived' } else { '0' }
    $history = Get-LocalCatalogDatabase -HomePath $HomePath -Prefix 'thread_history'
    $historyPath = if ($history) { $history.FullName } else { $null }
    $sql = "SELECT id, $title, $time, $archived, rollout_path FROM threads WHERE $filter ORDER BY 3 DESC, id DESC"
    $rows = [CodexProfileLauncher.CodexHistorySqlite]::Query($Catalog.FullName, $sql, $null)
    $rootPrefix = $HomePath.TrimEnd('\') + '\'
    foreach ($row in $rows) {
        $updated = $null
        if ($row[2] -and [long]$row[2] -gt 0) { $updated = [DateTimeOffset]::FromUnixTimeMilliseconds([long]$row[2]).LocalDateTime }
        $label = ($row[1] -split '\r?\n', 2)[0].Trim()
        if ($label.Length -gt 150) { $label = $label.Substring(0, 150) + '…' }
        $localFile = Resolve-CodexRolloutPath -StoredPath $row[4] -RootPrefix $rootPrefix
        [pscustomobject]@{
            Title = $label; Source = 'Codex local'; Path = $localFile; Updated = $updated
            ThreadId = $row[0]; Archived = $row[3] -eq '1'; HistoryPath = $historyPath
        }
    }
}

function Get-CodexTransferChats {
    [CmdletBinding()]
    param([string]$HomePath = (Join-Path ([Environment]::GetFolderPath('UserProfile')) '.codex'))

    $homeItem = Get-Item -LiteralPath $HomePath -Force -ErrorAction SilentlyContinue
    if ($null -eq $homeItem -or -not $homeItem.PSIsContainer) { return }
    if ($homeItem.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'A pasta Codex pessoal é um redirecionamento.' }
    $catalog = Get-LocalCatalogDatabase -HomePath $homeItem.FullName -Prefix 'state'
    if ($catalog) {
        Read-CodexHistoryCatalog -Catalog $catalog -HomePath $homeItem.FullName
        return
    }
    $titleIndex = @{}
    $indexFile = Get-Item -LiteralPath (Join-Path $homeItem.FullName 'session_index.jsonl') -Force -ErrorAction SilentlyContinue
    if ($null -ne $indexFile -and -not $indexFile.PSIsContainer -and -not ($indexFile.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Read-LocalChatRecords $indexFile.FullName | ForEach-Object {
            $id = [string](Get-ChatProperty $_ 'id')
            $title = [string](Get-ChatProperty $_ 'thread_name')
            if ($id -and $title) { $titleIndex[$id] = $title }
        }
    }

    $folders = [Collections.Generic.Stack[IO.DirectoryInfo]]::new()
    foreach ($name in @('sessions', 'archived_sessions')) {
        $folder = Get-Item -LiteralPath (Join-Path $homeItem.FullName $name) -Force -ErrorAction SilentlyContinue
        if ($null -ne $folder -and $folder.PSIsContainer) { $folders.Push($folder) }
    }
    $chats = while ($folders.Count -gt 0) {
        $folder = $folders.Pop()
        if ($folder.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        foreach ($item in Get-ChildItem -LiteralPath $folder.FullName -Force) {
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
            if ($item.PSIsContainer) { $folders.Push($item); continue }
            if ($item.Name -notmatch '^rollout-.+-(?<id>[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})\.jsonl$') { continue }
            $threadId = $Matches.id
            $metadata = Read-LocalChatRecords $item.FullName | Where-Object type -eq 'session_meta' | Select-Object -First 1
            $metadataSource = Get-ChatProperty (Get-ChatProperty $metadata 'payload') 'source'
            if ($metadataSource -and ($metadataSource -eq 'guardian_review' -or $metadataSource -eq 'subagent' -or
                $metadataSource.PSObject.Properties['subagent'])) { continue }
            $title = $titleIndex[$threadId]
            if (-not $title) {
                $first = Get-LocalTransferMessages -Path $item.FullName -UserOnly | Select-Object -First 1
                if ($first) {
                    $title = ($first.Text.Trim() -split '\r?\n', 2)[0].Trim()
                    if ($title.Length -gt 100) { $title = $title.Substring(0, 100).TrimEnd() + '…' }
                }
            }
            if (-not $title) { $title = 'Chat Codex de ' + $item.LastWriteTime.ToString('dd/MM/yyyy HH:mm') }
            [pscustomobject]@{
                Title = $title; Source = 'Codex local'; Path = $item.FullName; Updated = $item.LastWriteTime
                ThreadId = $threadId; HistoryPath = $null; Archived = $folder.FullName -like '*\archived_sessions*'
            }
        }
    }
    $seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $chats | Sort-Object -Property Updated -Descending | Where-Object { $seen.Add($_.ThreadId) }
}

function Read-ChatGptTransferExport {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Path)

    $file = Get-Item -LiteralPath $Path -ErrorAction Stop
    switch ($file.Extension.ToLowerInvariant()) {
        '.json' { Read-ChatGptConversations -Json ([IO.File]::ReadAllText($file.FullName)) }
        '.zip' {
            Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
            $archive = [IO.Compression.ZipFile]::OpenRead($file.FullName)
            try {
                $entries = @($archive.Entries | Where-Object Name -match '^conversations(?:[-_]\d+)?\.json$')
                if ($entries.Count -eq 0) { throw 'O ZIP não contém um ficheiro conversations.json ou uma parte numerada.' }
                foreach ($entry in $entries) {
                    $reader = [IO.StreamReader]::new($entry.Open())
                    try { Read-ChatGptConversations -Json $reader.ReadToEnd() } finally { $reader.Dispose() }
                }
            } finally { $archive.Dispose() }
        }
        default { throw 'Seleciona um export do ChatGPT em formato ZIP ou JSON.' }
    }
}

function Read-ChatGptConversations([string]$Json) {
    try { $conversations = ConvertFrom-Json -InputObject $Json -ErrorAction Stop }
    catch { throw 'Não foi possível ler o JSON de conversas do ChatGPT.' }
    foreach ($conversation in @($conversations)) {
        $mapping = Get-ChatProperty $conversation 'mapping'
        if ($null -eq $mapping) { continue }
        $title = [string](Get-ChatProperty $conversation 'title')
        if (-not $title) { $title = 'Chat sem título' }
        $updated = $null
        $timestamp = 0.0
        foreach ($field in @('update_time', 'create_time')) {
            if ([double]::TryParse([string](Get-ChatProperty $conversation $field), [ref]$timestamp) -and
                $timestamp -gt 0 -and $timestamp -lt 253402300799) {
                $updated = [DateTimeOffset]::FromUnixTimeSeconds([long][Math]::Floor($timestamp)).LocalDateTime
                break
            }
        }
        [pscustomobject]@{ Title = $title; Source = 'Export do ChatGPT'; Conversation = $conversation; Updated = $updated }
    }
}

function Get-LocalTransferMessages([string]$Path, [switch]$UserOnly) {
    Read-LocalChatRecords $Path | ForEach-Object {
        if ((Get-ChatProperty $_ 'type') -ne 'response_item') { return }
        $item = Get-ChatProperty $_ 'payload'
        if ((Get-ChatProperty $item 'type') -ne 'message') { return }
        $role = Get-ChatProperty $item 'role'
        if ($role -notin 'user', 'assistant' -or ($UserOnly -and $role -ne 'user')) { return }
        $text = @(Get-ChatProperty $item 'content' | ForEach-Object {
            if ((Get-ChatProperty $_ 'type') -in 'input_text', 'output_text', 'text') {
                Get-ChatProperty $_ 'text'
            }
        }) -join "`n`n"
        if (-not $text.Trim() -or $text -match '(?is)^\s*(?:<environment_context\b|# AGENTS\.md instructions\b|<developer_instructions\b|<permissions instructions\b)') { return }
        [pscustomobject]@{ Role = $role; Text = $text }
    }
}

function Get-WebTransferMessages($Conversation) {
    $mapping = Get-ChatProperty $Conversation 'mapping'
    $nodeId = [string](Get-ChatProperty $Conversation 'current_node')
    $visited = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $messages = [Collections.Generic.Stack[object]]::new()
    while ($nodeId -and $visited.Add($nodeId)) {
        $node = Get-ChatProperty $mapping $nodeId
        if ($null -eq $node) { break }
        $message = Get-ChatProperty $node 'message'
        $nodeId = [string](Get-ChatProperty $node 'parent')
        $role = Get-ChatProperty (Get-ChatProperty $message 'author') 'role'
        $recipient = Get-ChatProperty $message 'recipient'
        if ($role -notin 'user', 'assistant' -or ($recipient -and $recipient -ne 'all')) { continue }
        if (Get-ChatProperty (Get-ChatProperty $message 'metadata') 'is_visually_hidden_from_conversation') { continue }
        $text = @(Get-ChatProperty (Get-ChatProperty $message 'content') 'parts' | Where-Object { $_ -is [string] }) -join "`n`n"
        if ($text.Trim()) { $messages.Push([pscustomobject]@{ Role = $role; Text = $text }) }
    }
    $messages
}

function Get-ChatTransferMessages($Chat) {
    switch ($Chat.Source) {
        'Codex local' {
            $historyPath = Get-ChatProperty $Chat 'HistoryPath'
            if ($historyPath) {
                $items = [CodexProfileLauncher.CodexHistorySqlite]::Query($historyPath, @'
SELECT item_type, item_json FROM thread_items
WHERE thread_id = ? AND item_type IN ('userMessage', 'agentMessage')
ORDER BY rollout_ordinal
'@, $Chat.ThreadId)
                if ($items.Count -gt 0) {
                    foreach ($entry in $items) {
                        try { $message = ConvertFrom-Json -InputObject $entry[1] -ErrorAction Stop } catch { continue }
                        if ($entry[0] -eq 'userMessage') {
                            $text = @(Get-ChatProperty $message 'content' | ForEach-Object {
                                if ((Get-ChatProperty $_ 'type') -eq 'text') { Get-ChatProperty $_ 'text' }
                            }) -join "`n`n"
                            $role = 'user'
                        } else {
                            $text = [string](Get-ChatProperty $message 'text')
                            $role = 'assistant'
                        }
                        if ($text.Trim()) { [pscustomobject]@{ Role = $role; Text = $text } }
                    }
                    return
                }
            }
            if ($Chat.Path -and (Test-Path -LiteralPath $Chat.Path -PathType Leaf)) { Get-LocalTransferMessages $Chat.Path }
        }
        'Export do ChatGPT' { Get-WebTransferMessages $Chat.Conversation }
        default { throw 'Origem de chat desconhecida.' }
    }
}

function Format-ChatTransferMarkdown($Chat, [object[]]$Messages) {
    if ($Messages.Count -eq 0) { throw 'Este chat não tem mensagens de texto legíveis.' }
    $markdown = [Text.StringBuilder]::new()
    $heading = $Chat.Title -replace '[\r\n]+', ' '
    $null = $markdown.AppendLine('# ' + $heading).AppendLine().AppendLine('Cópia de referência · ' + $Chat.Source).AppendLine()
    foreach ($message in $messages) {
        $speaker = if ($message.Role -eq 'user') { 'Utilizador' } else { 'Assistente' }
        $null = $markdown.AppendLine('## ' + $speaker).AppendLine().AppendLine($message.Text).AppendLine()
    }
    $markdown.ToString()
}

function ConvertTo-ChatTransferMarkdown {
    param([Parameter(Mandatory)]$Chat)

    Format-ChatTransferMarkdown -Chat $Chat -Messages @(Get-ChatTransferMessages $Chat)
}

function Get-ChatTransferDrafts {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$Chats)

    foreach ($chat in $Chats) {
        $messages = @(Get-ChatTransferMessages $chat)
        [pscustomobject]@{
            Title = $chat.Title
            Messages = $messages
            PreviewMarkdown = (Format-ChatTransferMarkdown -Chat $chat -Messages $messages)
        }
    }
}

function Save-ChatTransferMarkdown {
    [CmdletBinding()]
    param([Parameter(Mandatory)][object[]]$Chats, [Parameter(Mandatory)][string]$Destination)

    $folder = Get-Item -LiteralPath $Destination -ErrorAction Stop
    if (-not $folder.PSIsContainer) { throw 'Seleciona uma pasta de destino.' }
    $prepared = for ($i = 0; $i -lt $Chats.Count; $i++) {
        $chat = $Chats[$i]
        $name = ($chat.Title -replace '[<>:"/\\|?*\x00-\x1f]', '-').Trim(' ', '.')
        if (-not $name) { $name = 'Chat' }
        if ($name.Length -gt 75) { $name = $name.Substring(0, 75).TrimEnd(' ', '.') }
        $preview = Get-ChatProperty $chat 'PreviewMarkdown'
        if (-not $preview) { $preview = ConvertTo-ChatTransferMarkdown -Chat $chat }
        [pscustomobject]@{ Name = ('{0:D3} - {1}.md' -f ($i + 1), $name); Text = $preview }
    }
    $batch = 'Chats - ' + [DateTime]::Now.ToString('yyyy-MM-dd HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $target = [IO.Directory]::CreateDirectory((Join-Path $folder.FullName $batch))
    foreach ($item in $prepared) {
        $path = Join-Path $target.FullName $item.Name
        $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
        $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
        try { $writer.Write($item.Text) } finally { $writer.Dispose() }
        $path
    }
}

Export-ModuleMember -Function Get-CodexTransferChats, Read-ChatGptTransferExport, ConvertTo-ChatTransferMarkdown, Get-ChatTransferDrafts, Save-ChatTransferMarkdown
