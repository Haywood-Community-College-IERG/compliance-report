#Requires -Version 7
<#
.SYNOPSIS
Update this copy of the project to the newest version, and bring report.json up to date.

.DESCRIPTION
Finds the newest version on GitHub, downloads it to a temporary folder, and runs the
update steps that come with it (update/Invoke-Update.ps1 in the new version). You see what
would change first, and nothing changes until you agree. Your own edits are kept, and every
file that is changed is backed up in the _updates folder.

An older copy that does not have this script can use it too: save this one file in the
project folder and run it.

.EXAMPLE
pwsh .\Update-Report.ps1
pwsh .\Update-Report.ps1 -Preview
pwsh .\Update-Report.ps1 -Undo
#>
param (
    # Show what would change, and stop.
    [switch]$Preview,
    # Do not ask before updating.
    [switch]$Yes,
    # List every file that would be added, updated, or removed, not just how many.
    [switch]$Details,
    # Put back the files the last update changed.
    [switch]$Undo,
    # Update even if this copy is set up for a report the new version cannot build.
    [switch]$Force,
    # Use this .zip file or unzipped folder as the new version instead of downloading it.
    [string]$From
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [Text.Encoding]::UTF8   # before any output, so checkboxes show
$ProgressPreference = "SilentlyContinue"
$project = $PSScriptRoot
$repo = "Haywood-Community-College-IERG/compliance-report"

if ($Undo) {
    $module = Join-Path $project "update/ReportUpdate.psm1"
    if (!(Test-Path $module)) { Write-Host "There is no update to undo."; exit 1 }
    Import-Module $module -Force
    if (Undo-Update -Project $project) { exit 0 } else { exit 1 }
}

$version_file = Join-Path $project "VERSION"
$current = if (Test-Path $version_file) { [version](Get-Content $version_file -Raw).Trim() } else { [version]"0.0.0" }
$temp = Join-Path ([IO.Path]::GetTempPath()) "report-update-$([guid]::NewGuid())"
$new = $project

try {
    if ($From) {
        $new = (Resolve-Path -LiteralPath $From).ProviderPath
    } else {
        Write-Host "Looking for a newer version..."
        try {
            $tags = Invoke-RestMethod "https://api.github.com/repos/$repo/tags?per_page=100"
            $latest = $tags.name | Where-Object { $_ -match "^v\d+\.\d+\.\d+$" } | ForEach-Object { [version]$_.Substring(1) } |
                Sort-Object | Select-Object -Last 1
            if ($latest -gt $current) {
                Write-Host "Downloading version $latest..."
                New-Item -ItemType Directory -Path $temp | Out-Null
                $zip = Join-Path $temp "new.zip"
                Invoke-WebRequest "https://github.com/$repo/archive/refs/tags/v$latest.zip" -OutFile $zip
                $new = $zip
            }
        } catch {
            Write-Warning "Could not get the newest version from GitHub: $($_.Exception.Message)"
            if (!(Test-Path (Join-Path $project "update/Invoke-Update.ps1"))) { exit 1 }
            Write-Host "Checking only the settings in report.json."
        }
    }
    if ($new -like "*.zip") {
        $unzipped = Join-Path $temp "new"
        Expand-Archive -LiteralPath $new -DestinationPath $unzipped
        # GitHub puts everything inside one folder.
        $new = if (Test-Path (Join-Path $unzipped "_quarto.yml")) { $unzipped } else { (Get-ChildItem $unzipped -Directory | Select-Object -First 1).FullName }
    }
    $steps = Join-Path $new "update/Invoke-Update.ps1"
    if (!(Test-Path $steps)) { Write-Host "There is no newer version that this script can update to."; exit 1 }
    & $steps -Project $project -NewVersion $new -Preview:$Preview -Yes:$Yes -Details:$Details -Force:$Force
    exit $LASTEXITCODE
} finally {
    Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue
}
