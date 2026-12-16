<#
.SYNOPSIS
Test the parts of setup and conversion that are easy to break in the PowerShell that comes
with Windows: accented letters, single items, long paths, and names inside zip files.

.DESCRIPTION
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Scripts.ps1
Needs Quarto. Works on a copy of the project in a temporary folder.
#>
$ErrorActionPreference = "Stop"
$repo = Split-Path $PSScriptRoot
Import-Module "$repo\setup\Common.psm1" -Force
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = Join-Path ([IO.Path]::GetTempPath()) "scripts-test-$([guid]::NewGuid())"
$copy = "$root\project"
$failed = 0
$e = [string][char]0xE9          # e with an accent
$box = [string][char]0x2610
$curly = [string][char]0x2019

function Check { param ([string]$what, [bool]$ok)
    if ($ok) { Write-Host "  pass  $what" -ForegroundColor Green } else { Write-Host "  FAIL  $what" -ForegroundColor Red; $script:failed++ }
}
function Run { param ([string]$script, [string[]]$options)
    $ErrorActionPreference = "Continue"
    $script:output = (& powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$copy\$script" @options 2>&1 | Out-String)
    return $LASTEXITCODE
}

try {
    Push-Location $repo
    $files = git -c core.quotepath=off ls-files --cached --others --exclude-standard
    Pop-Location
    foreach ($file in $files | Where-Object { Test-Path -LiteralPath "$repo\$_" }) {
        New-Item -ItemType Directory -Force (Split-Path "$copy\$file") | Out-Null
        Copy-Item -LiteralPath "$repo\$file" "$copy\$file"
    }
    Set-Location $copy

    Write-Host "Text"
    $bad = Get-ChildItem $repo -Recurse -Include *.ps1, *.psm1, *.xaml | Where-Object { $_.FullName -notmatch "\\_updates\\" -and [IO.File]::ReadAllText($_.FullName) -match "[^\x00-\x7F]" }
    Check "scripts have only plain characters: $($bad.Name -join ', ')" (!$bad)
    $value = [ordered]@{ a = "caf$e ""q"" & <b> 'x' C:\y"; b = @(); c = @(@{ d = $null }); e = $true; f = 1.5 }
    Check "JSON comes back the same" ((Format-Json (ConvertTo-Table (ConvertFrom-Json (Format-Json $value))) -Compress) -eq (Format-Json $value -Compress))
    Check "JSON leaves & < > ' readable" ((Format-Json $value).Contains("& <b> 'x'"))

    $s = [IO.Path]::DirectorySeparatorChar
    Check "folders use this computer's separator" ((ConvertTo-LocalPath "C:/a\b/c\") -eq "C:${s}a${s}b${s}c")

    Write-Host "Setup"
    $source = "$root\Jos$e & Co\Focused Report"
    $name = "St. Jos$e's College"
    Check "setup succeeds" ((Run "Setup-Report.ps1" @("-Report", "focused", "-Standards", "2.1", "-SourcePath", $source, "-Institution", $name, "-ContactName", "Pat & Co", "-ContactEmail", "pat@example.edu")) -eq 0)
    $settings = Read-Json "$copy\report.json"
    $settings["institution"]["contacts"][0]["phone"] = ""
    Write-Text "$copy\report.json" (Format-Json $settings)
    Check "report.json keeps accents, checkboxes, and one-item lists" ($settings["institution"]["name"] -eq $name -and $settings["judgment"] -eq "$box Met $box Not Met" -and $settings["standards"] -is [array] -and $settings["copy_files"] -is [array])
    $docx = "$source\Standard 02.1\Standard 02.1.docx"
    $zip = [IO.Compression.ZipFile]::OpenRead($docx)
    $reader = New-Object IO.StreamReader($zip.GetEntry("word/document.xml").Open())
    $xml = $reader.ReadToEnd()
    $reader.Dispose(); $zip.Dispose()
    Check "the narrative has its checkboxes" ([regex]::Matches($xml, "<w:t>$box</w:t>").Count -eq 2)

    Check "a mistake is explained in one plain line" ((Run "Setup-Report.ps1" @("-Logo", "$root\missing.png")) -eq 1 -and $output.Trim() -eq "ERROR: Logo not found: $root\missing.png")

    Write-Host "Conversion"
    # Evidence whose full path is longer than 260 characters, and a curly apostrophe.
    $long = "Minutes " + ("of the long meeting " * 8)
    $evidence = "$source\Standard 02.1\_Artifacts"
    [IO.File]::WriteAllText((Get-LongPath "$evidence\$long.pdf"), "x")
    [IO.File]::WriteAllText("$evidence\Dean$($curly)s Pol$($e)cy.pdf", "x")
    [IO.File]::WriteAllText("$evidence\100% Review #3.pdf", "x")
    Check "conversion succeeds" ((Run "ConvertFrom-Docx-To-Md.ps1" @("-config", "$copy\report.json")) -eq 0)
    $copied = @([IO.Directory]::GetFiles((Get-LongPath "$copy\documents\Standard-02.1")) | ForEach-Object { $_.Substring($_.LastIndexOf("\") + 1) })
    Check "evidence with a long path is copied" ("$evidence\$long.pdf".Length -gt 260 -and $copied -contains "$($long.Replace(' ', '-')).pdf")
    Check "a curly apostrophe becomes a straight one" ($copied -contains "Dean's-Pol$($e)cy.pdf")
    Check "evidence with # and % gets a name that works in a link" ($copied -contains "100_pct-Review-_num3.pdf")
    $report = Read-Text "$copy\report.qmd"
    Check "a single contact is on the title page" ($report.Contains('- name: "Pat & Co"'))
    Check "accents are right in the report" ($report.Contains($name))
    Check "the one standard is in the report" ($report.Contains("principles/Standard-02.1.qmd") -and (Test-Path "$copy\principles\Standard-02.1.qmd"))

    $zip = [IO.Compression.ZipFile]::OpenRead("$copy\Accreditation_Report_COPY\README_FIRST.docx")
    $reader = New-Object IO.StreamReader($zip.GetEntry("word/document.xml").Open())
    $guide = @(([xml]$reader.ReadToEnd()).GetElementsByTagName("w:t") | ForEach-Object { $_.InnerText })
    $reader.Dispose(); $zip.Dispose()
    Check "the readers' guide is filled in" ($guide -contains "$name Focused Report" -and $guide -contains "Pat & Co" -and $guide -contains "pat@example.edu" -and $guide -contains "Focused-Report.pdf")
    Check "nothing is left to fill in" (!($guide -match "\{[A-Z_]+\}"))

    Write-Host "Zip file"
    New-Item -ItemType Directory "$copy\Accreditation_Report\_site\a" -Force | Out-Null
    Set-Content "$copy\Accreditation_Report\_site\a\Pol$($e)cy.html" "x"
    Check "zipping succeeds" ((Run "Create-Accred-Zip.ps1" @("-SourcePath", ".\Accreditation_Report")) -eq 0)
    $zip = [IO.Compression.ZipFile]::OpenRead("$copy\Accreditation_Report.zip")
    $entry = $zip.Entries[0].FullName
    $zip.Dispose()
    Check "names in it have forward slashes and accents" ($entry -eq "_site/a/Pol$($e)cy.html")
} finally {
    Set-Location $repo
    & cmd.exe /d /c rmdir /s /q "\\?\$root"
}

Write-Host ""
if ($failed) { Write-Host "$failed failed" -ForegroundColor Red; exit 1 }
Write-Host "All passed" -ForegroundColor Green
