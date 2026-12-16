# The update steps, shared by every way of running an update.
#   Get-UpdatePlan     work out what would change (changes nothing)
#   Invoke-UpdatePlan  back up, then make the changes
#   Undo-Update        put back what the last update changed
#
# Each file is compared three ways: the version this copy started from, this copy, and the
# new version. A file that only the project changed is updated, a file that only the college
# changed is kept, and one that both changed is combined.

$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
Import-Module (Join-Path $PSScriptRoot "../setup/Common.psm1") -Force
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

$repo = "Haywood-Community-College-IERG/compliance-report"
$latin1 = [Text.Encoding]::GetEncoding(28591)   # Latin-1: # one character per byte, so any text survives unchanged
$utf8 = [Text.UTF8Encoding]::new($false)

### Files

function Read-Bytes {
    # Also reads a file that is open in Word.
    param ([string]$path)
    $stream = [IO.File]::Open($path, "Open", "Read", "ReadWrite, Delete")
    try {
        $memory = [IO.MemoryStream]::new()
        $stream.CopyTo($memory)
        return , $memory.ToArray()
    } finally { $stream.Dispose() }
}

function Save-Bytes {
    param ([string]$path, [byte[]]$bytes)
    New-Item -ItemType Directory -Force -Path (Split-Path $path) | Out-Null
    [IO.File]::WriteAllBytes($path, $bytes)
}

function Remove-ProjectFile {
    # Remove a file, and its folder if that leaves it empty.
    param ([string]$path)
    Remove-Item -LiteralPath $path -Force
    $folder = Split-Path $path
    if (!(Get-ChildItem -LiteralPath $folder -Force)) { Remove-Item -LiteralPath $folder }
}

function Test-Text {
    param ([byte[]]$bytes)
    return [Array]::IndexOf($bytes, [byte]0, 0, [Math]::Min($bytes.Length, 8000)) -lt 0
}

function Get-Hash {
    param ([byte[]]$bytes)
    $sha = [Security.Cryptography.SHA256]::Create()
    try { return [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace("-", "") } finally { $sha.Dispose() }
}

function Get-Signature {
    # Two files with the same signature have the same content. Line endings do not count, and
    # neither do a Word file's properties: SharePoint and OneDrive rewrite those on their own.
    param ([string]$path)
    if (!(Test-Path -LiteralPath $path -PathType Leaf)) { return $null }
    $bytes = Read-Bytes $path
    if ($path -like "*.docx") {
        try {
            $zip = [IO.Compression.ZipArchive]::new([IO.MemoryStream]::new($bytes))
            $parts = foreach ($entry in $zip.Entries | Where-Object { $_.FullName -like "word/*" -and $_.Name } | Sort-Object FullName) {
                $memory = [IO.MemoryStream]::new()
                $stream = $entry.Open()
                $stream.CopyTo($memory)
                $stream.Dispose()
                $content = $memory.ToArray()
                if ($entry.Name -like "*.rels") {
                    # Where links and pictures point. SharePoint adds its own entries (customXml).
                    $links = [regex]::Matches($utf8.GetString($content), "<Relationship\s[^>]*>").Value | Where-Object { $_ -notmatch "customXml" } | ForEach-Object {
                        $link = $_
                        ("Id", "Type", "Target" | ForEach-Object { [regex]::Match($link, "\b$_=""([^""]*)""").Groups[1].Value }) -join "|"
                    }
                    $content = $utf8.GetBytes(($links | Sort-Object) -join "`n")
                }
                "$($entry.FullName) $(Get-Hash $content)"
            }
            return Get-Hash $utf8.GetBytes($parts -join "`n")
        } catch [IO.InvalidDataException] { }   # not really a Word file: compare the bytes
    }
    if (Test-Text $bytes) { $bytes = $latin1.GetBytes($latin1.GetString($bytes).Replace("`r`n", "`n")) }
    return Get-Hash $bytes
}

function Get-TreeFiles {
    param ([string]$root)
    if (!$root) { return @() }
    return @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | ForEach-Object { (Get-RelativePath $root $_.FullName).Replace("\", "/") } |
        Where-Object { $_ -notmatch "^(\.git|\.quarto|_updates)/|^report(\..+)?\.json$" })
}

function Merge-TextFile {
    # Combine the college's changes with the new version. Returns the action and the file to use.
    param ([string]$path, [string]$mine, [string]$base, [string]$new, [string]$work)
    $conflict = @{ path = $path; action = "conflict"; source = $new }
    $ErrorActionPreference = "Continue"   # a warning from git must not stop the update
    if (!$base -or !(Get-Command git -ErrorAction SilentlyContinue)) { return $conflict }
    $dir = Join-Path $work "merge-$([guid]::NewGuid())"
    New-Item -ItemType Directory -Path $dir | Out-Null
    foreach ($side in @{ mine = $mine; base = $base; new = $new }.GetEnumerator()) {
        [IO.File]::WriteAllText("$dir/$($side.Key)", $latin1.GetString((Read-Bytes $side.Value)).Replace("`r`n", "`n"), $latin1)
    }
    Copy-Item "$dir/mine" "$dir/merged"
    git merge-file -q "$dir/merged" "$dir/base" "$dir/new" 2>$null
    if ($LASTEXITCODE -eq 0) { return @{ path = $path; action = "merge"; source = "$dir/merged" } }
    # Overlapping changes. Half-combined code could break, so use the new version of a script
    # as it is. In other files, use the new version only where the changes overlap.
    if ($LASTEXITCODE -lt 0 -or $LASTEXITCODE -ge 128 -or $path -match "\.(ps1|psm1|bat|lua|typ|json)$") { return $conflict }
    git merge-file -q --theirs "$dir/mine" "$dir/base" "$dir/new" 2>$null
    if ($LASTEXITCODE -eq 0) { $conflict.source = "$dir/mine" }
    return $conflict
}

function Get-FilePlan {
    param ([string]$project, [string]$base, [string]$new, [string]$work)
    $paths = @(Get-TreeFiles $base) + @(Get-TreeFiles $new) | Sort-Object -Unique
    foreach ($path in $paths) {
        $mine_file = Join-Path $project $path
        $base_file = Join-Path $base $path
        $new_file = Join-Path $new $path
        $m = Get-Signature $mine_file
        $b = Get-Signature $base_file
        $n = Get-Signature $new_file
        if ($m -eq $n) { continue }
        if ($n -eq $b) {                               # nothing new
            if ($m) { @{ path = $path; action = "kept" } }
            continue
        }
        if (!$n) { @{ path = $path; action = if ($m -eq $b) { "remove" } else { "unused" } } }
        elseif (!$m) { @{ path = $path; action = "add"; source = $new_file } }
        elseif ($m -eq $b) { @{ path = $path; action = "update"; source = $new_file } }
        elseif ((Test-Text (Read-Bytes $mine_file)) -and (Test-Text (Read-Bytes $new_file))) {
            Merge-TextFile $path $mine_file $(if ($b) { $base_file }) $new_file $work
        } else { @{ path = $path; action = "keep"; source = $new_file } }
    }
}

function Write-ProjectFile {
    # Copy a file in with the line endings this copy of the project uses.
    param ([string]$source, [string]$destination, [bool]$crlf)
    $bytes = Read-Bytes $source
    if (Test-Text $bytes) {
        if (Test-Path -LiteralPath $destination) { $crlf = $latin1.GetString((Read-Bytes $destination)).Contains("`r`n") }
        if ($destination -like "*.bat") { $crlf = $true }
        $text = $latin1.GetString($bytes).Replace("`r`n", "`n")
        if ($crlf) { $text = $text.Replace("`n", "`r`n") }
        $bytes = $latin1.GetBytes($text)
    }
    Save-Bytes $destination $bytes
}

### Versions

function Get-StartingVersion {
    # The version this copy started from, and where to download it.
    param ([string]$project, $changes)
    $file = Join-Path $project "VERSION"
    if (Test-Path $file) {
        $version = (Get-Content $file -Raw).Trim()
        return @{ version = $version; archive = "refs/tags/v$version" }
    }
    # Before 2.0.0 there was no VERSION file. Recognize those copies by a file they have.
    foreach ($old in $changes.before_version_file) {
        if (Test-Path (Join-Path $project $old.has)) { return @{ version = $old.version; archive = $old.archive } }
    }
    throw "This folder does not look like a copy of the project: $project"
}

function Get-VersionFolder {
    param ([string]$archive, [string]$work)
    $zip = Join-Path $work "base.zip"
    try { Invoke-WebRequest -UseBasicParsing "https://github.com/$repo/archive/$archive.zip" -OutFile $zip }
    catch { throw "Could not download the version this copy started from, which is needed to tell your changes apart from the project's. Nothing was changed. ($($_.Exception.Message))" }
    Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $work "base")
    return (Get-ChildItem (Join-Path $work "base") -Directory | Select-Object -First 1).FullName
}

### Settings (report.json). A setting is named by its path, such as "titles.report".

function Get-SettingNames {
    param ($settings)
    foreach ($key in $settings.Keys) {
        if ($settings[$key] -is [Collections.IDictionary]) { foreach ($sub in $settings[$key].Keys) { "$key.$sub" } } else { $key }
    }
}

function Find-Setting {
    # The table that holds a setting and its key in that table, or $null when it is not there.
    param ($settings, [string]$name)
    $table = $settings
    $keys = $name.Split(".")
    foreach ($key in $keys | Select-Object -SkipLast 1) {
        if ($table -isnot [Collections.IDictionary]) { return $null }
        $table = $table[$key]
    }
    if ($table -isnot [Collections.IDictionary] -or !$table.Contains($keys[-1])) { return $null }
    return @{ table = $table; key = $keys[-1] }
}

function Get-ValueText {
    # A setting's value as JSON, to compare or show. $null when it is not there.
    param ($settings, [string]$name)
    $found = Find-Setting $settings $name
    if (!$found) { return $null }
    return Format-Json $found.table[$found.key] -Compress
}

function Copy-Setting {
    param ($from, $to, [string]$name)
    $source = Find-Setting $from $name
    $keys = $name.Split(".")
    $table = $to
    foreach ($key in $keys | Select-Object -SkipLast 1) {
        if (!$table.Contains($key)) { $table[$key] = [ordered]@{} }
        $table = $table[$key]
    }
    $table[$keys[-1]] = $source.table[$source.key]
}

function Format-Value {
    # A value to show, or what it is when it is too long to show.
    param ([string]$text, $preset)
    if ($text.Length -gt 90) { return "the default for the $($preset['titles']['report'])" }
    return $text
}

function Get-SettingsPlan {
    param ([string]$project, [string]$base, [string]$new, $changes)
    $result = @{ settings = @(); notices = @(); retired = $null; json = $null }
    $file = Join-Path $project "report.json"
    if (!(Test-Path $file)) { return $result }

    $settings = Read-Json $file
    $said = [Collections.Generic.List[string]]::new()
    $notices = [Collections.Generic.List[string]]::new()
    $describe = $changes.settings

    # What the old version would have written, to tell a default from the college's own choice.
    $old_report = $settings["report"]
    $was_response = $settings["response"] -eq $true
    $defaults = $null
    $old_preset = if ($base) { Join-Path $base "reports/$old_report.json" }
    if ($old_preset -and (Test-Path $old_preset)) {
        $defaults = Read-Json $old_preset
        # Version 1.1 kept the changes for a response report inside the same file.
        if ($defaults["response"] -is [Collections.IDictionary]) {
            if ($was_response) {
                foreach ($key in @($defaults["response"].Keys)) { if ($key -ne "_comment") { $defaults[$key] = $defaults["response"][$key] } }
            }
            $defaults.Remove("response")
        }
    }

    # The report
    if (!(Test-Path (Join-Path $new "reports/$old_report.json"))) {
        $becomes = $changes.renamed_reports[$old_report]
        if (!$becomes) { $result.retired = $changes.retired_report; return $result }
        $settings["report"] = if ($was_response) { $becomes["response"] } else { $becomes["report"] }
        $said.Add("report: ""$old_report"" is now ""$($settings['report'])""")
    }
    $preset = Read-Json (Join-Path $new "reports/$($settings['report']).json")
    $preset.Remove("templates")   # used only by Setup-Report

    # Renamed, removed, and replaced settings
    foreach ($release in $changes.releases | Sort-Object { [version]$_.version }) {
        foreach ($change in $release.settings) {
            $name = $change["setting"]
            $found = Find-Setting $settings $name
            if (!$found) { continue }
            if ($change["renamed_to"]) {
                $to = $change["renamed_to"]
                if (!(Find-Setting $settings $to)) {
                    $was_default = $defaults -and (Get-ValueText $settings $name) -eq (Get-ValueText $defaults $name)
                    $found.table[$to.Split(".")[-1]] = $found.table[$found.key]
                    if ($was_default) { Copy-Setting $preset $settings $to }
                }
                $found.table.Remove($found.key)
                $said.Add("$name is now called $to, set to $(Format-Value (Get-ValueText $settings $to) $preset)")
            } elseif ($change["removed"]) {
                $found.table.Remove($found.key)
                $said.Add("$name is removed: $($change['removed'])")
            } elseif ($change["old_defaults"] -contains $found.table[$found.key]) {
                $before = Get-ValueText $settings $name
                Copy-Setting $preset $settings $name
                $said.Add("$name changes from $before to $(Get-ValueText $settings $name)")
            }
        }
    }

    # New settings and new defaults
    foreach ($name in Get-SettingNames $preset | Where-Object { $_ -ne "report" }) {
        $mine = Get-ValueText $settings $name
        $now = Get-ValueText $preset $name
        $before = if ($defaults) { Get-ValueText $defaults $name }
        if ($mine -eq $now) { continue }
        if ($null -eq $mine) {
            Copy-Setting $preset $settings $name
            $said.Add("$name is new, set to $(Format-Value $now $preset). $($describe[$name])")
        } elseif ($name -in "step", "response", "description", "review_team" -or $mine -eq $before) {
            Copy-Setting $preset $settings $name
            $said.Add("$name changes to $(Format-Value $now $preset)")
        } elseif ($before -and $before -ne $now) {
            $notices.Add("$name has a new default: $(Format-Value $now $preset). Yours is kept.")
        }
    }

    # Things only a person can decide
    $principles = Join-Path $new $settings["principles_file"]
    if (!(Test-Path $principles)) { $principles = Join-Path $project $settings["principles_file"] }
    if (Test-Path $principles) {
        $valid = (Read-Json $principles)["report_standards"]
        $unknown = @($settings["standards"] | Where-Object { $_ -and $_ -notin $valid })
        if ($unknown) { $notices.Add("standards lists $($unknown -join ', '), which the Principles file does not have. Standards may have new numbers, so check the whole list.") }
    } else { $notices.Add("principles_file names $($settings['principles_file']), which was not found.") }
    foreach ($name in Get-SettingNames $settings | Where-Object { !$describe.Contains($_) }) {
        $notices.Add("$name is not a setting this version uses. Check its spelling, or delete it.")
    }

    $result.settings = $said
    $result.notices = $notices
    if ($said.Count) { $result.json = Format-Json $settings }
    return $result
}

### The plan

function Get-UpdatePlan {
    param (
        [Parameter(Mandatory)][string]$Project,
        # A folder with the new version. The project's own folder checks only the settings.
        [Parameter(Mandatory)][string]$NewVersion,
        # A temporary folder that lasts until the plan has been carried out.
        [Parameter(Mandatory)][string]$Work
    )
    $Project = (Resolve-Path -LiteralPath $Project).ProviderPath.TrimEnd("\")
    $NewVersion = (Resolve-Path -LiteralPath $NewVersion).ProviderPath.TrimEnd("\")
    $changes = Read-Json (Join-Path $NewVersion "data/changes.json")
    $start = Get-StartingVersion $Project $changes
    $to = (Get-Content (Join-Path $NewVersion "VERSION") -Raw).Trim()
    if ([version]$start.version -gt [version]$to) { throw "This copy is version $($start.version), which is newer than $to." }

    $base = $null
    $files = @()
    if ($Project -ne $NewVersion -and $start.version -ne $to) {
        $base = Get-VersionFolder $start.archive $Work
        $files = @(Get-FilePlan $Project $base $NewVersion $Work)
    }
    $settings = Get-SettingsPlan $Project $base $NewVersion $changes
    # Version 1.0 had no report.json and built only the Fifth-Year Interim Report.
    $retired = if ([version]$start.version -lt [version]"1.1") { $changes.retired_report } else { $settings.retired }

    return @{
        project     = $Project
        from        = $start.version
        to          = $to
        releases    = @($changes.releases | Where-Object { [version]$_.version -gt [version]$start.version } | Sort-Object { [version]$_.version })
        files       = $files
        settings    = $settings.settings
        notices     = $settings.notices
        report_json = $settings.json
        retired     = $retired
        has_changes = [bool]($settings.json -or ($files | Where-Object { $_.action -notin "kept", "unused" }))
    }
}

function Invoke-UpdatePlan {
    # Returns the backup folder.
    param ([Parameter(Mandatory)]$Plan)
    $project = $Plan.project
    $backup = Join-Path $project "_updates/$(Get-Date -Format 'yyyy-MM-dd HHmmss')"
    $readme = Join-Path $project "README.md"
    $crlf = !(Test-Path $readme) -or $latin1.GetString((Read-Bytes $readme)).Contains("`r`n")
    $todo = @($Plan.files | Where-Object { $_.action -notin "keep", "kept", "unused" })
    if ($Plan.report_json) { $todo += @{ path = "report.json"; action = "settings" } }

    # Back up everything before changing anything.
    New-Item -ItemType Directory -Force -Path "$backup/files" | Out-Null
    $record = [ordered]@{ from = $Plan.from; to = $Plan.to; undone = $false; files = @() }
    foreach ($item in $todo) {
        $file = Join-Path $project $item.path
        $existed = Test-Path -LiteralPath $file
        if ($existed) { Save-Bytes (Join-Path "$backup/files" $item.path) (Read-Bytes $file) }
        $record.files += [ordered]@{ path = $item.path; existed = $existed; after = $null }
    }
    foreach ($item in $Plan.files | Where-Object { $_.action -eq "keep" }) {
        Write-ProjectFile $item.source (Join-Path "$backup/new version" $item.path) $crlf
    }
    $save = { Write-Text "$backup/update.json" (Format-Json $record) }
    & $save

    try {
        for ($i = 0; $i -lt $todo.Count; $i++) {
            $file = Join-Path $project $todo[$i].path
            switch ($todo[$i].action) {
                "remove" { Remove-ProjectFile $file }
                "settings" { [IO.File]::WriteAllText($file, $Plan.report_json + [Environment]::NewLine, $utf8) }
                default { Write-ProjectFile $todo[$i].source $file $crlf }
            }
            if (Test-Path -LiteralPath $file) { $record.files[$i].after = Get-Hash (Read-Bytes $file) }
        }
        & $save
    } catch {
        $problem = $_.Exception.Message
        & $save
        Undo-Update -Project $project -Quiet | Out-Null
        throw "The update stopped and every file was put back. Close any of the project's files that are open, then try again. ($problem)"
    }
    return $backup
}

function Undo-Update {
    # Returns $true when an update was undone.
    param ([Parameter(Mandatory)][string]$Project, [switch]$Quiet)
    $last = Get-ChildItem (Join-Path $Project "_updates/*/update.json") -ErrorAction SilentlyContinue | Sort-Object FullName -Descending |
        Where-Object { !(Read-Json $_.FullName)["undone"] } | Select-Object -First 1
    if (!$last) { Write-Host "There is no update to undo."; return $false }
    $backup = $last.DirectoryName
    $record = Read-Json $last.FullName
    $edited = @()
    foreach ($item in $record["files"]) {
        $file = Join-Path $Project $item["path"]
        $saved = Join-Path "$backup/files" $item["path"]
        $hash = if (Test-Path -LiteralPath $file) { Get-Hash (Read-Bytes $file) }
        if ($item["existed"] -and $hash -eq (Get-Hash (Read-Bytes $saved))) { continue }
        # Keep a copy of anything edited since the update.
        if ($hash -and $item["after"] -and $hash -ne $item["after"]) {
            Save-Bytes (Join-Path "$backup/before undo" $item["path"]) (Read-Bytes $file)
            $edited += $item["path"]
        }
        if ($item["existed"]) { Save-Bytes $file (Read-Bytes $saved) }
        elseif ($hash) { Remove-ProjectFile $file }
    }
    $record["undone"] = $true
    Write-Text $last.FullName (Format-Json $record)
    if (!$Quiet) {
        Write-Host "Put back the files from before the update to version $($record['to'])."
        if ($edited) {
            Write-Host "These had changed since the update. Copies are in $backup\before undo:"
            $edited | ForEach-Object { Write-Host "  - $_" }
        }
    }
    return $true
}

Export-ModuleMember -Function Get-UpdatePlan, Invoke-UpdatePlan, Undo-Update
