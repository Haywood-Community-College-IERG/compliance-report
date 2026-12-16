# Reading and writing files, shared by the project's scripts.
#
# The scripts run in the PowerShell that comes with Windows (5.1), so nothing else has to be
# installed. That version reads text as ANSI unless told otherwise, writes JSON that is hard to
# read, and has no ordered tables from JSON. These take care of that. They also work in
# PowerShell 7. In every script, use only plain ASCII characters: 5.1 misreads others.

$ErrorActionPreference = "Stop"
$utf8 = New-Object Text.UTF8Encoding($false)

function Read-Text {
    param ([string]$Path)
    return [IO.File]::ReadAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path), $utf8)
}

function Write-Text {
    # UTF-8 with no byte order mark.
    param ([string]$Path, [string]$Text)
    [IO.File]::WriteAllText($ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path), $Text, $utf8)
}

function ConvertTo-Table {
    # What ConvertFrom-Json returns, as ordered tables.
    param ($Value)
    if ($Value -is [Management.Automation.PSCustomObject]) {
        $table = [ordered]@{}
        foreach ($property in $Value.PSObject.Properties) { $table[$property.Name] = ConvertTo-Table $property.Value }
        return $table
    }
    if ($Value -is [array]) {
        $list = New-Object object[] $Value.Count
        for ($i = 0; $i -lt $Value.Count; $i++) { $list[$i] = ConvertTo-Table $Value[$i] }
        return , $list
    }
    return $Value
}

function Read-Json {
    # A JSON file as ordered tables: $settings["titles"]["report"].
    param ([string]$Path)
    return ConvertTo-Table (ConvertFrom-Json (Read-Text $Path))
}

function Format-JsonString {
    param ([string]$Text)
    $Text = $Text.Replace("\", "\\").Replace('"', '\"').Replace("`r", "\r").Replace("`n", "\n").Replace("`t", "\t")
    return '"' + [regex]::Replace($Text, "[\x00-\x1f]", { param($m) "\u{0:x4}" -f [int][char]$m.Value }) + '"'
}

function Format-Json {
    # JSON that is easy to read and edit. With -Compress, all on one line.
    param ($Value, [switch]$Compress, [string]$Indent = "")
    if ($null -eq $Value) { return "null" }
    if ($Value -is [string] -or $Value -is [char]) { return Format-JsonString $Value }
    if ($Value -is [bool]) { return "$Value".ToLower() }
    if ($Value -is [ValueType]) { return [Convert]::ToString($Value, [Globalization.CultureInfo]::InvariantCulture) }
    $inner = "$Indent  "
    $is_table = $Value -is [Collections.IDictionary]
    if ($is_table) {
        $colon = $(if ($Compress) { ":" } else { ": " })
        $items = @(foreach ($key in $Value.Keys) { (Format-JsonString $key) + $colon + (Format-Json $Value[$key] -Compress:$Compress -Indent $inner) })
        $open, $close = "{", "}"
    } else {
        $items = @(foreach ($item in $Value) { Format-Json $item -Compress:$Compress -Indent $inner })
        $open, $close = "[", "]"
    }
    if ($items.Count -eq 0) { return $open + $close }
    if ($Compress) { return $open + ($items -join ",") + $close }
    $line = [Environment]::NewLine
    return $open + $line + (($items | ForEach-Object { $inner + $_ }) -join ",$line") + $line + $Indent + $close
}

function ConvertTo-LocalPath {
    # A folder's path with the separator this computer uses (\ on Windows, / on macOS and Linux),
    # and none at the end.
    param ([string]$Path)
    $separator = [IO.Path]::DirectorySeparatorChar
    return $Path.Replace([char]"/", $separator).Replace([char]"\", $separator).TrimEnd($separator)
}

function Get-RelativePath {
    # The path of a file inside a folder, from that folder.
    param ([string]$Folder, [string]$Path)
    $Folder = (ConvertTo-LocalPath ([IO.Path]::GetFullPath($Folder))) + [IO.Path]::DirectorySeparatorChar
    return [IO.Path]::GetFullPath($Path).Substring($Folder.Length)
}

function Get-LongPath {
    # A form of the path that Windows accepts at any length. Evidence in a synced folder can
    # have a path longer than the usual limit of 260 characters.
    param ([string]$Path)
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
    if ([IO.Path]::DirectorySeparatorChar -ne "\") { return $full }   # only Windows has the limit
    $full = $full.Replace("/", "\")
    if ($full.StartsWith("\\?\")) { return $full }
    if ($full.StartsWith("\\")) { return "\\?\UNC\" + $full.Substring(2) }
    return "\\?\$full"
}

function Edit-ZipText {
    # Rewrite one text part of a .docx with a script block ($xml in, $xml out).
    param ($zip, [string]$name, [scriptblock]$change)
    $entry = $zip.GetEntry($name)
    if (!$entry) { return }
    $reader = [IO.StreamReader]::new($entry.Open())
    $xml = $reader.ReadToEnd()
    $reader.Close()
    $xml = & $change $xml
    $entry.Delete()
    $writer = [IO.StreamWriter]::new($zip.CreateEntry($name).Open(), $utf8)
    $writer.Write($xml)
    $writer.Close()
}

function Backup-Settings {
    # Before a change, copy the files it changes to _backups, named with the date and time, and
    # add a line to _backups/changes.txt that says what the change was. Returns the time used.
    param ([string]$Project, [string[]]$Files, [string]$Change)
    $folder = Join-Path $Project "_backups"
    [void](New-Item -ItemType Directory -Force -Path $folder)
    $time = Get-Date
    while (Test-Path (Join-Path $folder "$($time.ToString('yyyy-MM-dd HHmmss')) *")) { $time = $time.AddSeconds(1) }
    $stamp = $time.ToString("yyyy-MM-dd HHmmss")
    foreach ($file in $Files | Where-Object { Test-Path -LiteralPath $_ }) {
        Copy-Item -LiteralPath $file -Destination (Join-Path $folder "$stamp $(Split-Path $file -Leaf)")
    }
    [IO.File]::AppendAllText((Join-Path $folder "changes.txt"), "$stamp`t$Change$([Environment]::NewLine)", $utf8)
    return $stamp
}

function Stop-Script {
    # Say what is wrong in plain words, without PowerShell's details, and stop.
    param ([string]$Message)
    Write-Host "ERROR: $Message" -ForegroundColor Red
    exit 1
}

Export-ModuleMember -Function Stop-Script, ConvertTo-LocalPath, Edit-ZipText, Backup-Settings, Read-Text, Write-Text, ConvertTo-Table, Read-Json, Format-JsonString, Format-Json, Get-RelativePath, Get-LongPath
