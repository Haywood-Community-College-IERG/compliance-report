<#
.SYNOPSIS
Test the settings window by using it.

.DESCRIPTION
powershell -NoProfile -STA -ExecutionPolicy Bypass -File tests\Test-Settings.ps1
Add -Pictures <folder> to save a picture of each page.
#>
param ([string]$Pictures)
. (Join-Path $PSScriptRoot "Window.ps1")

$source = "$root\R&D (1)\Report"
$e = [string][char]0xE9
$box = [string][char]0x2610

function Get-Box { param ([string]$name) return ($fields | Where-Object { $_.name -eq $name }).box }
function Open-Page { param ([string]$page) $ui.Pages.SelectedIndex = [Array]::IndexOf(@($pages.Keys), $page); Wait-Window }
function Read-Saved { return Read-Json "$copy\report.json" }

try {
    Copy-Project
    Write-Host "When it cannot be used"
    . "$copy\setup\Edit-Settings.ps1" -NoShow
    Check "a project that is not set up says so" ($ui.Message.Text -like "*not set up yet*" -and !$ui.Save.IsEnabled)
    $window.Close()
    Write-Text "$copy\report.json" '{ "report": "quality-assurance", '
    . "$copy\setup\Edit-Settings.ps1" -NoShow
    Check "a broken file is explained" ($ui.Message.Text -like "report.json has a mistake*" -and !$ui.Save.IsEnabled)
    $window.Close()
    Write-Text "$copy\report.json" '{ "report": "quality-assurance", "principles_file": "principles/old.json" }'
    . "$copy\setup\Edit-Settings.ps1" -NoShow
    Check "old settings are sent to the updater" ($ui.Message.Text -like "*Update-Report.bat*")
    $window.Close()
    Remove-Item "$copy\report.json"

    Write-Host "Nothing changed"
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$copy\Setup-Report.ps1" -Report quality-assurance -SourcePath $source -Institution "Caf$e ""A&B"" College" | Out-Null
    # A setting this version does not know, and unusual values, must survive.
    $start = Read-Saved
    $start["my_own"] = [ordered]@{ a = 1 }
    $start["update_check_days"] = 3
    $start["documents"] = @($start["documents"]) + "Extra"
    Write-Text "$copy\report.json" ((Format-Json $start) + "`r`n")
    $before = Read-Text "$copy\report.json"
    . "$copy\setup\Edit-Settings.ps1" -NoShow
    Show-OffScreen
    foreach ($page in $pages.Keys) { Open-Page $page; Save-Picture "Settings $($pages[$page])" }
    Press "Save"
    Check "saving with no changes leaves the file alone" ($ui.Status.Text -eq "Nothing has changed." -and (Read-Text "$copy\report.json") -ceq $before)
    Check "an unusual value is shown" ("$((Get-Box 'update_check_days').SelectedItem)" -eq "Every 3 days")

    Write-Host "Mistakes"
    (Get-Box "titles.pdf_file").Text = "A/B"
    Open-Page "Other"
    Press "Save"
    Check "a bad file name is refused, on its page" ($ui.Message.Text -like "Name of the PDF file cannot have*" -and $ui.Heading.Text -eq "Report" -and (Read-Text "$copy\report.json") -ceq $before)
    (Get-Box "titles.pdf_file").Text = "QA-Report"
    Check "the message goes away when it is fixed" (!$ui.Message.Text)
    (Get-Box "institution.name").Text = " "
    Press "Save"
    Check "a blank name is refused" ($ui.Message.Text -eq "College name cannot be blank." -and $ui.Heading.Text -eq "College")
    (Get-Box "institution.name").Text = "Our College"
    (Get-Box "institution.website").Text = "college.edu"
    Press "Save"
    Check "a website without https is refused" ($ui.Message.Text -like "The website must start*")
    (Get-Box "institution.website").Text = "https://college.edu"

    Write-Host "Saving"
    (Get-Box "framing").IsChecked = $false
    (Get-Box "judgment").Text = "Met, Partly Met,  Not Met"
    Press "AddContact"
    $boxes = $ui.Contacts.Children[1].Tag.boxes
    $boxes["name"].Text = "Second Person"
    Copy-Item -LiteralPath "$source\Other Supporting Documents\Overview.docx" "$source\Other Supporting Documents\History.docx"
    [IO.File]::WriteAllText("$source\Other Supporting Documents\Letter.pdf", "x")
    Show-Sections
    Check "files that are not in the report yet are offered" (($ui.NewSection.ItemsSource -join "|") -eq "History.docx|Letter.pdf")
    $ui.NewSection.SelectedIndex = 1
    Press "AddSection"
    Press "Save"
    Check "a PDF needs alt text" ($ui.Message.Text -like "The section for Letter.pdf needs*" -and $ui.Heading.Text -eq "Sections")
    $ui.Sections.SelectedIndex = $ui.Sections.Items.Count - 1
    $ui.SectionHeading.Text = "Letter from the President"
    $ui.SectionAlt.Text = "A signed letter"
    Check "the list shows the new heading" ("$($ui.Sections.SelectedItem)" -eq "Letter from the President (Letter.pdf)")
    $ui.NewSection.SelectedIndex = 0
    Press "AddSection"
    Press "MoveUp"
    $at = [Array]::IndexOf(@($parts | ForEach-Object { $_["document"] }), "Leadership")
    $ui.Sections.SelectedIndex = $at
    Press "RemoveSection"
    $ui.Sections.SelectedIndex = 0
    Check "the welcome page cannot be removed" (!$ui.RemoveSection.IsEnabled -and !$ui.MoveUp.IsEnabled)
    Save-Picture "Settings Sections, edited"
    Press "Save"
    $saved = Read-Saved
    Check "it says what changed" ($ui.Status.Text -like "Saved. Changed: Name of the PDF file; *Contacts; Sections.*")
    Check "the changes are in report.json" ($saved["titles"]["pdf_file"] -eq "QA-Report" -and $saved["institution"]["name"] -eq "Our College" -and $saved["framing"] -eq $false -and $saved["judgment"] -eq "$box Met $box Partly Met $box Not Met")
    Check "both contacts are saved" (@($saved["institution"]["contacts"]).Count -eq 2 -and $saved["institution"]["contacts"][1]["name"] -eq "Second Person")
    $last = @($saved["parts"])[-2, -1]
    Check "sections are saved in order" ($last[0]["document"] -eq "History" -and $last[1]["pdf"] -eq "Letter.pdf" -and $last[1]["alt"] -eq "A signed letter")
    Check "the lists of files follow the sections" ((@($saved["documents"]) -join "|") -eq "Overview|Substantive Changes|Support|Extra|History" -and $saved["copy_files"] -contains "Letter.pdf")
    Check "everything else is as it was" ($saved["my_own"]["a"] -eq 1 -and $saved["update_check_days"] -eq 3 -and (Format-Json $saved["source"]) -eq (Format-Json $start["source"]) -and (@($saved.Keys) -join ",") -eq (@($start.Keys) -join ","))
    Check "the settings from before are kept" ((Read-Text "$copy\report.before-edit.json") -ceq $before)

    Write-Host "Folders, standards, and choices"
    (Get-Box "source.path").Text = "Reports"
    Press "Save"
    Check "a folder has to be a full path" ($ui.Message.Text -like "Source folder must be a full path*")
    (Get-Box "source.path").Text = "C:\New Place"
    (Get-Box "update_check_days").SelectedIndex = 3
    foreach ($item in $ui.Standards.Children) { if ($item.Tag -in "2.1", "A") { $item.IsChecked = $true } }
    Press "Save"
    $saved = Read-Saved
    Check "folders inside the source folder move with it" ($saved["source"]["others_path"] -eq "C:\New Place/Other Supporting Documents" -and $saved["source"]["images_copy_path"] -like "C:\New Place*")
    Check "standards are a list, and never is the number 0" ((Format-Json $saved["standards"] -Compress) -eq '["2.1","A"]' -and (Read-Text "$copy\report.json").Contains('"update_check_days": 0'))
    Check "it says to run setup for new folders" ($ui.Status.Text -like "*run Install-Report.bat.")

    Write-Host "Closing, and changes from somewhere else"
    $script:asked = @()
    function Confirm-Choice { param ($question) $script:asked += $question; return $false }
    (Get-Box "report_date").Text = "Someday"
    $text = (Read-Text "$copy\report.json").Replace("Our College", "Edited Elsewhere")
    Write-Text "$copy\report.json" $text
    Press "Save"
    Check "it asks before replacing someone else's change" ($asked[0] -like "report.json was changed by something else*" -and (Read-Text "$copy\report.json") -ceq $text)
    $window.Close()
    Check "it asks about unsaved changes, and No keeps the file" ($asked[-1] -like "Save your changes*" -and (Read-Text "$copy\report.json") -ceq $text)

    Write-Host "What the build makes of it"
    $saved = Read-Saved
    $saved["source"] = $start["source"]
    Write-Text "$copy\report.json" (Format-Json $saved)
    Push-Location $copy
    & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$copy\ConvertFrom-Docx-To-Md.ps1" -config "$copy\report.json" | Out-Null
    Pop-Location
    Check "the conversion accepts the saved settings" ($LASTEXITCODE -eq 0)
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
Complete-Tests
