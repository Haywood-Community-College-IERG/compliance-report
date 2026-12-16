#Requires -Version 5.1
<#
.SYNOPSIS
Update this copy of the project to the newest version, and bring report.json up to date.

.DESCRIPTION
Finds the newest version on GitHub, downloads it to a temporary folder, and runs the
update steps that come with it (update/Invoke-Update.ps1 in the new version). You see what
would change first, and nothing changes until you agree. Your own edits are kept, and every
file that is changed is backed up in the _updates folder.

An older copy that does not have this script can use it too: save this one file in the
project folder, open a terminal there, and run:
    powershell -ExecutionPolicy Bypass -File .\Update-Report.ps1

.EXAMPLE
Update-Report.bat              # opens the update window
Update-Report.bat -Preview
Update-Report.bat -Undo
Update-Report.bat -Check     # what convert_and_render.bat runs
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
    # Only say whether there is a newer version, and only if it has been long enough since the
    # last time: update_check_days in report.json (1 is daily, 0 is never).
    [switch]$Check,
    # Update even if this copy is set up for a report the new version cannot build.
    [switch]$Force,
    # With -Preview, also write what would change to this file. The update window reads it.
    [string]$PlanFile,
    # Use this .zip file or unzipped folder as the new version instead of downloading it.
    [string]$From
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [Text.Encoding]::UTF8   # before any output, so checkboxes show
$ProgressPreference = "SilentlyContinue"
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12   # GitHub needs it
$project = $PSScriptRoot
$repo = "Haywood-Community-College-IERG/compliance-report"

if ($Undo) {
    $module = Join-Path $project "update/ReportUpdate.psm1"
    if (!(Test-Path $module)) { Write-Host "There is no update to undo."; exit 1 }
    Import-Module $module -Force
    if (Undo-Update -Project $project) { exit 0 } else { exit 1 }
}

function Get-LatestVersion {
    $tags = Invoke-RestMethod "https://api.github.com/repos/$repo/tags?per_page=100" -TimeoutSec 10
    return $tags.name | Where-Object { $_ -match "^v\d+\.\d+\.\d+$" } | ForEach-Object { [version]$_.Substring(1) } |
        Sort-Object | Select-Object -Last 1
}

$version_file = Join-Path $project "VERSION"
$current = if (Test-Path $version_file) { [version](Get-Content $version_file -Raw).Trim() } else { [version]"0.0.0" }

if ($Check) {
    # This runs during a build, so a problem here must never stop the build or get in its way.
    try {
        $days = 1
        $settings = ConvertFrom-Json ([IO.File]::ReadAllText((Join-Path $project "report.json")))
        if ($null -ne $settings.update_check_days) { $days = [double]$settings.update_check_days }
        $stamp = Join-Path $project "_updates/last-check.txt"
        $due = !(Test-Path $stamp) -or (Get-Item $stamp).LastWriteTime.AddDays($days) -le (Get-Date)
        if ($days -gt 0 -and $due) {
            $latest = Get-LatestVersion
            New-Item -ItemType Directory -Force -Path (Split-Path $stamp) | Out-Null
            Set-Content $stamp "Newest version: $latest"
            if ($latest -gt $current) {
                Write-Host ""
                Write-Host "Version $latest of this project is available. This copy is version $current." -ForegroundColor Cyan
                Write-Host "Run Update-Report.bat to see what is new. Nothing changes until you agree."
            }
        }
    } catch { Write-Verbose "Could not check for a new version: $($_.Exception.Message)" }
    exit 0
}

$temp = Join-Path ([IO.Path]::GetTempPath()) "report-update-$([guid]::NewGuid())"
$new = $project

try {
    if ($From) {
        $new = (Resolve-Path -LiteralPath $From).ProviderPath
    } else {
        Write-Host "Looking for a newer version..."
        try {
            $latest = Get-LatestVersion
            if ($latest -gt $current) {
                Write-Host "Downloading version $latest..."
                New-Item -ItemType Directory -Path $temp | Out-Null
                $zip = Join-Path $temp "new.zip"
                Invoke-WebRequest -UseBasicParsing "https://github.com/$repo/archive/refs/tags/v$latest.zip" -OutFile $zip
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
    & $steps -Project $project -NewVersion $new -Preview:$Preview -Yes:$Yes -Details:$Details -Force:$Force -PlanFile $PlanFile
    exit $LASTEXITCODE
} finally {
    Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue
}
