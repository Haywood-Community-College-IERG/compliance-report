#Requires -Version 7
<#
.SYNOPSIS
Test Update-Report on copies of the older versions.

.DESCRIPTION
Run this from a git clone, with an internet connection. It makes copies of older versions in
a temporary folder, updates them to the version in this working folder, and checks the result.
#>
$ErrorActionPreference = "Stop"
$repo = Split-Path $PSScriptRoot
$root = Join-Path ([IO.Path]::GetTempPath()) "updater-test-$([guid]::NewGuid())"
New-Item -ItemType Directory $root | Out-Null
$script:failed = 0
$changes = Get-Content "$repo/data/changes.json" -Raw | ConvertFrom-Json
$v1_1 = ($changes.before_version_file | Where-Object version -eq "1.1").archive
$v1_0 = ($changes.before_version_file | Where-Object version -eq "1.0").archive

function Check { param ([string]$what, [bool]$ok)
    Write-Host "  $($ok ? 'pass' : 'FAIL')  $what" -ForegroundColor ($ok ? "Green" : "Red")
    if (!$ok) { $script:failed++ }
}
function New-Copy { param ([string]$name, [string]$version)
    # What someone gets from GitHub's Download Zip, plus the one file an older copy needs.
    $dir = Join-Path $root $name
    git -C $repo archive --format=zip -o "$root/$name.zip" $version
    Expand-Archive "$root/$name.zip" $dir
    Copy-Item "$repo/Update-Report.ps1" $dir
    return $dir
}
function Update { param ([string]$dir, [string[]]$options)
    $script:output = (pwsh -NoProfile -NonInteractive -File "$dir/Update-Report.ps1" @options 2>&1 | Out-String)
    return $LASTEXITCODE
}
function Get-State { param ([string]$dir)
    Get-ChildItem $dir -Recurse -File -Force | Where-Object FullName -NotLike "*_updates*" | ForEach-Object { "$($_.FullName) $((Get-FileHash $_.FullName).Hash)" }
}
function Edit { param ([string]$path, [string]$old, [string]$new)
    $text = [IO.File]::ReadAllText($path)
    if (!$text.Contains($old)) { throw "Test setup: '$old' is not in $path" }
    [IO.File]::WriteAllText($path, $text.Replace($old, $new))
}

try {
    # The new version: the tracked and new files in this working folder.
    $new = Join-Path $root "new"
    git -C $repo -c core.quotepath=off ls-files --cached --others --exclude-standard | Where-Object { Test-Path "$repo/$_" } | ForEach-Object {
        New-Item -ItemType Directory -Force (Split-Path "$new/$_") | Out-Null
        Copy-Item -LiteralPath "$repo/$_" "$new/$_"
    }
    $version = (Get-Content "$new/VERSION" -Raw).Trim()

    Write-Host "2.0.0, customized"
    $dir = New-Copy "customized" "v2.0.0"
    pwsh -NoProfile -NonInteractive -File "$dir/Setup-Report.ps1" -Report quality-assurance -SourcePath "$root/source" -Institution "Test College" -NoFolders | Out-Null
    Edit "$dir/custom.scss" '$custom1: #7030A0' '$custom1: #004B33'
    Add-Content "$dir/README.md" "Our own note"
    $before = Get-State $dir
    Check "preview succeeds" ((Update $dir @("-From", $new, "-Preview")) -eq 0)
    Check "preview counts files and lists the college's edits" ($output -match "\d+ to add" -and !$output.Contains("- VERSION") -and $output -match "(?s)Your changes that are kept\s+- custom\.scss")
    Check "-Details lists every file" ((Update $dir @("-From", $new, "-Preview", "-Details")) -eq 0 -and $output.Contains("- VERSION"))
    Check "preview changes nothing" (!(Compare-Object $before (Get-State $dir)))
    Check "update succeeds" ((Update $dir @("-From", $new, "-Yes")) -eq 0)
    Check "version is $version" ((Get-Content "$dir/VERSION" -Raw).Trim() -eq $version)
    Check "college's color is kept" ((Get-Content "$dir/custom.scss" -Raw).Contains("#004B33"))
    Check "college's README note is kept" ((Get-Content "$dir/README.md" -Raw).Contains("Our own note"))
    Check "README has the new text" ((Get-Content "$dir/README.md" -Raw).Contains("Update-Report"))
    Check "batch files have Windows line endings" ([IO.File]::ReadAllText("$dir/Update-Report.bat").Contains("`r`n"))
    Check "a second update has nothing to do" ((Update $dir @("-From", $new, "-Yes")) -eq 0 -and $output.Contains("Nothing needs to change"))
    Check "undo succeeds" ((Update $dir @("-Undo")) -eq 0)
    Check "undo puts everything back" (!(Compare-Object $before (Get-State $dir)))

    Write-Host "Undo removes the batch file that is running it"
    Check "update succeeds" ((Update $dir @("-From", $new, "-Yes")) -eq 0)
    $said = cmd /d /c "`"$dir\Update-Report.bat`" -Undo" 2>&1 | Out-String
    Check "undo succeeds with no error message" ($LASTEXITCODE -eq 0 -and $said.Contains("Put back") -and !$said.Contains("cannot be found") -and !(Test-Path "$dir/Update-Report.bat"))
    $said = cmd /d /c "`"$new\Update-Report.bat`" -Undo" 2>&1 | Out-String
    Check "the batch file passes on a failure" ($LASTEXITCODE -eq 1)

    Write-Host "The check during a build"
    $dir = New-Copy "check" "v2.0.0"
    $stamp = "$dir/_updates/last-check.txt"
    function Set-Days { param ($days) Set-Content "$dir/report.json" "{ `"update_check_days`": $days }" }
    Set-Days 0
    Check "0 never checks" ((Update $dir @("-Check")) -eq 0 -and !$output.Trim() -and !(Test-Path $stamp))
    Set-Days 1
    Check "a newer version is announced" ((Update $dir @("-Check")) -eq 0 -and $output.Contains("is available. This copy is version 2.0.0") -and (Test-Path $stamp))
    Check "it is quiet for the rest of the day" ((Update $dir @("-Check")) -eq 0 -and !$output.Trim())
    (Get-Item $stamp).LastWriteTime = (Get-Date).AddDays(-2)
    Set-Days 7
    Check "weekly is quiet after two days" ((Update $dir @("-Check")) -eq 0 -and !$output.Trim())
    Set-Days 1
    Check "daily checks again after two days" ((Update $dir @("-Check")) -eq 0 -and $output.Contains("is available"))
    Remove-Item $stamp
    Set-Content "$dir/VERSION" "99.0.0"
    Check "it is quiet when this copy is the newest" ((Update $dir @("-Check")) -eq 0 -and !$output.Trim() -and (Test-Path $stamp))
    Remove-Item $stamp
    Edit "$dir/Update-Report.ps1" "https://api.github.com" "https://offline.invalid"
    Check "offline is quiet, does not fail, and tries again next time" ((Update $dir @("-Check")) -eq 0 -and !$output.Trim() -and !(Test-Path $stamp))

    Write-Host "1.1, Compliance Certification"
    $dir = New-Copy "certification" $v1_1
    $settings = Get-Content "$dir/reports/reaffirmation.json" -Raw | ConvertFrom-Json -AsHashtable
    $settings.Remove("templates")
    $settings["response"] = $false
    $settings["standards"] = @("5.4", "11")
    $settings["titles"]["website"] = "Our Own Title"
    $settings["institution"] = @{ name = "Test College"; contacts = @(@{ name = "A"; title = "B"; phone = "C" }) }
    $settings["source"] = @{ path = "C:\our folder"; qep_path = "x"; core_requirement_suffix = "" }
    $settings["my_setting"] = 1
    $settings | ConvertTo-Json -Depth 10 | Set-Content "$dir/report.json"
    Edit "$dir/_quarto-website.yml" "images/Mountain.png" "images/Ours.png"
    Edit "$dir/ConvertFrom-Docx-To-Md.ps1" "#Requires -Version 7" "#Requires -Version 7`n# Our edit"
    Check "update succeeds" ((Update $dir @("-From", $new, "-Yes")) -eq 0)
    $now = Get-Content "$dir/report.json" -Raw | ConvertFrom-Json
    $preset = Get-Content "$new/reports/quality-assurance.json" -Raw | ConvertFrom-Json
    Check "report is quality-assurance, step 1" ($now.report -eq "quality-assurance" -and $now.step -eq 1)
    Check "heading is renamed and has the new default" ($now.titles.principles_heading -eq $preset.titles.principles_heading -and !$now.titles.requirements_heading)
    Check "unchanged defaults are updated" ($now.titles.report -eq $preset.titles.report -and $now.judgment -eq $preset.judgment -and $now.parts.Count -eq $preset.parts.Count)
    Check "college's title, folder, and contacts are kept" ($now.titles.website -eq "Our Own Title" -and $now.source.path -eq "C:\our folder" -and @($now.institution.contacts)[0].name -eq "A")
    Check "framing is added" ($now.framing -eq $true)
    Check "retired settings are removed" ("qep_path" -notin $now.source.PSObject.Properties.Name -and "qep_documents" -notin $now.PSObject.Properties.Name)
    Check "unknown standard and setting are reported" ($output.Contains("standards lists 5.4,") -and $output.Contains("my_setting is not a setting"))
    Check "college's icon is kept beside the new folder name" ((Get-Content "$dir/_quarto-website.yml" -Raw) -match "(?s)principles/\*\.qmd.*images/Ours\.png")
    Check "old standards file is removed" (!(Test-Path "$dir/principles/reaffirmation.json") -and (Test-Path "$dir/data/principles.json"))

    Write-Host "Edits that overlap the new version"
    $dir = New-Copy "overlap" $v1_1
    Edit "$dir/_quarto-website.yml" "requirements/*.qmd" "our-folder/*.qmd"
    Edit "$dir/_quarto-website.yml" "images/Mountain.png" "images/Ours.png"
    Edit "$dir/ConvertFrom-Docx-To-Md.ps1" "core_requirement_suffix" "our_suffix"
    Check "update succeeds and lists both files" ((Update $dir @("-From", $new, "-Yes")) -eq 0 -and $output -match "(?s)overlap: the new version is used there.*_quarto-website\.yml")
    $site = Get-Content "$dir/_quarto-website.yml" -Raw
    Check "new version is used where they overlap, with no conflict marks" ($site.Contains("principles/*.qmd") -and !$site.Contains("our-folder") -and !$site.Contains("<<<<<<<"))
    Check "other edits in that file are kept" ($site.Contains("images/Ours.png"))
    Check "a script with overlapping edits is the new version" (!(Compare-Object (Get-Content "$dir/ConvertFrom-Docx-To-Md.ps1") (Get-Content "$new/ConvertFrom-Docx-To-Md.ps1")))
    Check "the edited files are in the backup" ((Get-Content "$dir/_updates/*/files/_quarto-website.yml" -Raw).Contains("our-folder") -and (Get-Content "$dir/_updates/*/files/ConvertFrom-Docx-To-Md.ps1" -Raw).Contains("our_suffix"))

    Write-Host "A computer without git"
    $dir = New-Copy "no-git" "v2.0.0"
    Edit "$dir/custom.scss" '$custom1: #7030A0' '$custom1: #004B33'
    Add-Content "$dir/README.md" "Our own note"
    $path = $env:PATH
    $env:PATH = ($path -split ";" | Where-Object { $_ -and !(Test-Path (Join-Path $_ "git.*")) }) -join ";"
    try {
        if (Get-Command git -ErrorAction SilentlyContinue) { throw "Test setup: git is still on the PATH" }
        $code = Update $dir @("-From", $new, "-Yes")
    } finally { $env:PATH = $path }
    Check "update succeeds" ($code -eq 0)
    Check "a file only the college changed is kept" ((Get-Content "$dir/custom.scss" -Raw).Contains("#004B33"))
    Check "a file both changed is the new version, and is listed" (!(Get-Content "$dir/README.md" -Raw).Contains("Our own note") -and $output -match "(?s)overlap: the new version is used there.*README\.md")
    Check "the college's copy is in the backup" ((Get-Content "$dir/_updates/*/files/README.md" -Raw).Contains("Our own note"))

    Write-Host "Fifth-Year copies are refused"
    $dir = New-Copy "fifth-year" $v1_1
    Set-Content "$dir/report.json" '{ "report": "fifth-year", "response": false, "titles": {} }'
    $before = Get-State $dir
    Check "1.1 is refused and unchanged" ((Update $dir @("-From", $new, "-Yes")) -eq 2 -and !(Compare-Object $before (Get-State $dir)))
    $dir = New-Copy "original" $v1_0
    $before = Get-State $dir
    Check "1.0 is refused and unchanged" ((Update $dir @("-From", $new, "-Yes")) -eq 2 -and !(Compare-Object $before (Get-State $dir)))

    Write-Host "A file that cannot be replaced"
    $dir = New-Copy "locked" "v2.0.0"
    $before = Get-State $dir
    $lock = [IO.File]::Open("$dir/VERSION", "Open", "Read", "Read")
    $code = Update $dir @("-From", $new, "-Yes")
    $lock.Dispose()
    Check "update fails and everything is put back" ($code -ne 0 -and $output.Contains("every file was put back") -and !(Compare-Object $before (Get-State $dir)))
} finally {
    Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
}

Write-Host ""
if ($failed) { Write-Host "$failed failed" -ForegroundColor Red; exit 1 }
Write-Host "All passed" -ForegroundColor Green
