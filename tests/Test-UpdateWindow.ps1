<#
.SYNOPSIS
Test the update window by using it. Needs an internet connection.

.DESCRIPTION
powershell -NoProfile -STA -ExecutionPolicy Bypass -File tests\Test-UpdateWindow.ps1
Add -Pictures <folder> to save pictures of the window. tests\Test-Updater.ps1 tests the updating itself.
#>
param ([string]$Pictures)
. (Join-Path $PSScriptRoot "Window.ps1")

function Wait-Check {
    Show-OffScreen
    $until = (Get-Date).AddSeconds(90)
    do { Wait-Work 90 } until ($ui.Status.Text -notlike "Looking for*" -or (Get-Date) -gt $until)
}
function Get-PlanText {
    return ($ui.Plan.Children | ForEach-Object { if ($_ -is [Windows.Controls.DockPanel]) { "- " + $_.Children[1].Text } else { $_.Text } }) -join "`n"
}

try {
    Copy-Project
    $new = "$root\new & newer"
    Copy-Item -LiteralPath $copy $new -Recurse
    $version = [IO.File]::ReadAllText("$new\VERSION").Trim()
    # An older copy, with a change of the college's own and settings from an older version.
    [IO.File]::WriteAllText("$copy\VERSION", "2.3.0`r`n")
    $scss = [IO.File]::ReadAllText("$copy\custom.scss").Replace('$custom1: #7030A0', '$custom1: #004B33')
    [IO.File]::WriteAllText("$copy\custom.scss", $scss)
    $settings = Read-Json "$copy\reports\quality-assurance.json"
    $settings.Remove("templates"); $settings.Remove("framing")
    Write-Text "$copy\report.json" (Format-Json $settings)
    $old_settings = Read-Text "$copy\report.json"

    Write-Host "Checking"
    . "$copy\setup\Update-Report.ps1" -NoShow -From $new
    Wait-Check
    $text = Get-PlanText
    Check "it names both versions" ($ui.Status.Text -eq "Version $version is available. This copy is version 2.3.0." -and $ui.Update.IsEnabled -and $ui.Update.Content -eq "_Update to $version")
    Check "it says what is new, what is kept, and what changes" ($text.Contains("New in version $version") -and $text -match "Your changes that are kept\n- custom\.scss" -and $text.Contains("- framing is new"))
    Check "nothing has changed yet, and there is nothing to undo" ((Read-Text "$copy\VERSION").Trim() -eq "2.3.0" -and !$ui.Undo.IsEnabled)
    Save-Picture "Update 1 Available"

    Write-Host "Updating"
    Press "Update"
    Check "it updates" ($ui.Status.Text -eq "Updated to version $version" -and (Read-Text "$copy\VERSION").Trim() -eq $version -and (Read-Text "$copy\report.json").Contains('"framing"'))
    Check "the college's change is kept" ((Read-Text "$copy\custom.scss").Contains("#004B33"))
    Check "it can be undone, but not done twice" ($ui.Undo.IsEnabled -and $ui.OpenBackup.IsVisible -and !$ui.Update.IsEnabled)
    Save-Picture "Update 2 Done"

    Write-Host "Undoing"
    function Confirm-Choice { param ($question) $script:asked = $question; return $false }
    Press "Undo"
    Check "it asks first, and No changes nothing" ($asked -like "Undo the update from version 2.3.0 to $version*" -and (Read-Text "$copy\VERSION").Trim() -eq $version)
    function Confirm-Choice { return $true }
    Press "Undo"
    Check "it puts everything back" ($ui.Status.Text -eq "The update is undone" -and (Read-Text "$copy\VERSION").Trim() -eq "2.3.0" -and (Read-Text "$copy\report.json") -eq $old_settings)
    Save-Picture "Update 3 Undone"
    $window.Close()

    Write-Host "A file that cannot be replaced"
    . "$copy\setup\Update-Report.ps1" -NoShow -From $new
    Wait-Check
    $lock = [IO.File]::Open("$copy\VERSION", "Open", "Read", "Read")
    Press "Update"
    $lock.Dispose()
    Check "it says so in plain words, and puts everything back" ($ui.Status.Text -eq "The update did not finish" -and $ui.Message.Text -like "The update stopped and every file was put back. Close any*try again." -and (Read-Text "$copy\report.json") -eq $old_settings)
    Check "you can try again" $ui.Update.IsEnabled
    Save-Picture "Update 4 File open"
    $window.Close()

    Write-Host "Up to date, offline, and Fifth-Year copies"
    [IO.File]::WriteAllText("$copy\VERSION", "$version`r`n")
    Remove-Item "$copy\report.json"
    . "$copy\setup\Update-Report.ps1" -NoShow
    Wait-Check
    Check "a current copy says it is up to date" ($ui.Status.Text -eq "This copy is up to date" -and !$ui.Update.IsEnabled -and !$ui.PlanPanel.IsVisible)
    Save-Picture "Update 5 Up to date"
    $window.Close()
    $script_text = Read-Text "$copy\Update-Report.ps1"
    Write-Text "$copy\Update-Report.ps1" $script_text.Replace("https://api.github.com", "https://offline.invalid")
    . "$copy\setup\Update-Report.ps1" -NoShow
    Wait-Check
    Check "offline is explained" ($ui.Status.Text -eq "Could not look for a newer version" -and !$ui.Update.IsEnabled)
    $window.Close()
    Write-Text "$copy\Update-Report.ps1" $script_text
    Write-Text "$copy\report.json" '{ "report": "fifth-year", "response": false, "titles": {} }'
    . "$copy\setup\Update-Report.ps1" -NoShow -From $new
    Wait-Check
    Check "a Fifth-Year copy is told to stay as it is" ($ui.Status.Text -like "This copy should stay*" -and $ui.Note.Text -like "*Fifth-Year*" -and !$ui.Update.IsEnabled)

    # Everything the list can hold, for the picture and the order.
    $plan = [pscustomobject]@{ from = "2.3.0"; to = "2.4.0"; notices = @("standards lists 5.4, which the Principles file does not have."); settings = @("framing is new, set to true."); releases = @([pscustomobject]@{ version = "2.4.0"; date = "2027-01-01"; notes = @("Something new.") })
        files = @("conflict", "merge", "kept", "keep", "add", "update" | ForEach-Object { [pscustomobject]@{ action = $_; path = "$_.yml" } }) }
    Show-Plan
    $text = Get-PlanText
    Check "what needs attention comes first" ($text.IndexOf("conflict.yml") -lt $text.IndexOf("standards lists") -and $text.IndexOf("standards lists") -lt $text.IndexOf("New in version"))
    Check "every kind of change is listed" ($text.Contains("merge.yml") -and $text.Contains("- kept.yml`n- keep.yml") -and $text.Contains("- 1 to add, 1 to update"))
    Save-Picture "Update 6 Everything"
    $window.Close()
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
Complete-Tests
