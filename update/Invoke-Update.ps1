#Requires -Version 5.1
# The command-line update. Update-Report.ps1 runs this from the NEW version, so each version
# brings its own update steps. The work is in ReportUpdate.psm1; this only shows it and asks.
param (
    [Parameter(Mandatory)][string]$Project,
    [Parameter(Mandatory)][string]$NewVersion,
    [switch]$Preview,
    [switch]$Yes,
    [switch]$Details,
    [switch]$Force,
    [string]$PlanFile
)

$ErrorActionPreference = "Stop"
Import-Module (Join-Path $PSScriptRoot "ReportUpdate.psm1") -Force
Import-Module (Join-Path $PSScriptRoot "../setup/Common.psm1") -Force

$work = Join-Path ([IO.Path]::GetTempPath()) "report-update-$([guid]::NewGuid())"
New-Item -ItemType Directory -Path $work | Out-Null

function Show-List {
    param ([string]$heading, $items)
    if (!$items) { return }
    Write-Host ""
    Write-Host $heading -ForegroundColor Cyan
    foreach ($item in $items) { Write-Host "  - $item" }
}

try {
    $plan = Get-UpdatePlan -Project $Project -NewVersion $NewVersion -Work $work

    if ($PlanFile) {
        Write-Text $PlanFile (Format-Json ([ordered]@{
            from = $plan.from; to = $plan.to; retired = $plan.retired; has_changes = $plan.has_changes
            releases = @($plan.releases | ForEach-Object { [ordered]@{ version = $_.version; date = $_.date; notes = $_.notes } })
            files = @($plan.files | ForEach-Object { [ordered]@{ action = $_.action; path = $_.path } })
            settings = @($plan.settings); notices = @($plan.notices)
        }))
    }
    if ($plan.from -eq $plan.to) {
        Write-Host "The project files are version $($plan.to). Checking the settings in report.json."
    } else {
        Write-Host "This copy is version $($plan.from). The new version is $($plan.to)."
    }

    if ($plan.retired -and !$Force) {
        Write-Host ""
        Write-Host $plan.retired -ForegroundColor Yellow
        Write-Host "Nothing was changed. To update this copy anyway, run Update-Report again with -Force."
        exit 2
    }

    foreach ($release in $plan.releases) { Show-List "New in version $($release.version) ($($release.date))" $release.notes }

    $routine = [ordered]@{ add = "Files to add"; update = "Files to update"; remove = "Files to remove (no longer used)" }
    $headings = [ordered]@{
        kept     = "Your changes that are kept"
        merge    = "Files you changed: your changes are combined with the new version"
        conflict = "Files where your changes and the new version overlap: the new version is used there. Redo your changes from the backup"
        keep     = "Files you changed: yours is kept, and the new version is saved with the backup"
        unused   = "Files you changed that this project no longer uses (kept)"
    }
    if ($Details) {
        $headings = $routine + $headings
    } else {
        Show-List "Project files (add -Details to list them)" ($routine.Keys | ForEach-Object {
            $action = $_
            $count = @($plan.files | Where-Object { $_.action -eq $action }).Count
            if ($count) { "$count to $action" }
        })
    }
    foreach ($action in $headings.Keys) {
        Show-List $headings[$action] ($plan.files | Where-Object { $_.action -eq $action } | ForEach-Object { $_.path })
    }
    Show-List "Changes to report.json" $plan.settings
    Show-List "Check these in report.json (not changed)" $plan.notices

    Write-Host ""
    if (!$plan.has_changes) {
        Write-Host "Nothing needs to change."
        exit 0
    }
    if ($Preview) {
        Write-Host "This was a preview. Nothing was changed."
        exit 0
    }
    if (!$Yes -and (Read-Host "Make these changes? (y/n)") -notmatch "^\s*y") {
        Write-Host "Nothing was changed."
        exit 0
    }

    $backup = Invoke-UpdatePlan -Plan $plan
    Write-Host "Updated. The files as they were are in $backup"
    Write-Host "To go back, run Update-Report.bat -Undo"
    if (!(Test-Path (Join-Path $Project "report.json"))) {
        Write-Host "Next: run Setup-Report.bat to set up your report."
    } elseif ($plan.retired) {
        Write-Host "Next: report.json was not changed. Run Setup-Report.bat -Force to set up one of the new reports."
    } else {
        Write-Host "Next: run Setup-Report.bat -CreateFolders to bring the starter narratives up to date, then convert_and_render.bat."
    }
    if (($plan.files | Where-Object { $_.action -ne "kept" }) -and (Test-Path (Join-Path $Project ".git"))) {
        Write-Host "This folder is a git clone. The update made no commits, so git lists the updated files as modified."
    }
    exit 0
} finally {
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}
