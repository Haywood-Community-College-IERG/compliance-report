<#
.SYNOPSIS
Test the start window.

.DESCRIPTION
powershell -NoProfile -STA -ExecutionPolicy Bypass -File tests\Test-Start.ps1
Add -Pictures <folder> to save pictures of it.
#>
param ([string]$Pictures)
. (Join-Path $PSScriptRoot "Window.ps1")

try {
    Copy-Project
    . "$copy\setup\Start-Here.ps1" -NoShow
    function Start-Process { param ($FilePath, $ArgumentList, $WorkingDirectory) $script:opened = "$FilePath $ArgumentList" }
    Show-OffScreen
    Check "a new copy starts with Set up" ($ui.Setup.IsDefault -and $ui.SetupText.Text -like "Next step:*" -and !$ui.Build.IsEnabled -and !$ui.Settings.IsEnabled)
    Save-Picture "Start 1 New"
    foreach ($name in $buttons.Keys) {
        $script:opened = $null
        Press $name
        Check "$name opens a file that exists" ($opened -like "conhost.exe ""--headless""*""$copy\setup\Open-Window.ps1"" ""$($buttons[$name].file)""" -and (Test-Path "$copy\setup\$($buttons[$name].file).ps1") -and (Test-Path "$copy\$($buttons[$name].file).bat"))
    }

    Copy-Item "$copy\reports\focused.json" "$copy\report.json"
    $settings = Read-Json "$copy\report.json"
    $settings["institution"] = [ordered]@{ name = "Example College" }
    Write-Text "$copy\report.json" (Format-Json $settings)
    New-Item -ItemType Directory "$copy\_updates" -Force | Out-Null
    Write-Text "$copy\_updates\last-check.txt" "Newest version: 99.0.0"
    Show-State
    Check "once set up, the next step is to build" ($ui.Status.Text -eq "Focused Report, Example College" -and $ui.Note.Text -eq "Not built yet." -and $ui.Build.IsDefault -and !$ui.Setup.IsDefault -and $ui.Settings.IsEnabled)
    Check "a newer version is mentioned" ($ui.UpdateText.Text -like "Version 99.0.0 is available.*")
    Save-Picture "Start 2 Ready"
    Write-Text "$copy\_updates\last-check.txt" "Newest version: 1.0.0"
    Show-State
    Check "an older one is not" ($ui.UpdateText.Text -notlike "*is available*")

    $settings["principles_file"] = "principles/old.json"
    Write-Text "$copy\report.json" (Format-Json $settings)
    Show-State
    Check "old settings start with the update" ($ui.Update.IsDefault -and !$ui.Build.IsEnabled)
    Write-Text "$copy\report.json" "{"
    Show-State
    Check "a broken file does not stop it" ($ui.Status.Text -eq "The settings cannot be read" -and $ui.Settings.IsEnabled)
    Remove-Item "$copy\setup\Build-Report.ps1"
    Open-Window "Build-Report"
    Check "a missing file is explained" ($ui.Message.Text -like "Build-Report is missing*")
    $window.Close()
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
Complete-Tests
