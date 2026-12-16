# The update window. Start it with Update-Report.bat.
#
# The updating is done by Update-Report.ps1 in the project folder, so the window and the command
# line always do the same thing. With -PlanFile, it writes what would change to a file, which
# this shows. The layout is in Update-Report.xaml, and what it shares with the other windows is
# in Window.ps1.
#
# This runs in the PowerShell that comes with Windows (5.1). Use only plain ASCII characters here.
param (
    # Use this .zip file or unzipped folder as the new version instead of downloading it.
    [string]$From,
    # Make the window but do not show it. The tests use this.
    [switch]$NoShow
)

$ErrorActionPreference = "Stop"
$layout_file = "Update-Report.xaml"
$busy_question = "The update is still working. Stop it and close? Stopping partway can leave some files updated and some not."
. (Join-Path $PSScriptRoot "Window.ps1")

$plan_file = Join-Path ([IO.Path]::GetTempPath()) "report-plan-$([guid]::NewGuid()).json"
$plan = $null

function Confirm-Choice {
    param ([string]$question)
    return [Windows.MessageBox]::Show($window, $question, $window.Title, "YesNo", "Question", "No") -eq "Yes"
}

function Get-LastUpdate {
    # The newest backup that has not been undone, or nothing.
    foreach ($file in Get-ChildItem (Join-Path $project "_updates\*\update.json") -ErrorAction SilentlyContinue | Sort-Object FullName -Descending) {
        $record = Read-JsonFile $file.FullName
        if (!$record.undone) { return @{ folder = $file.DirectoryName; from = $record.from; to = $record.to } }
    }
}

function Show-Undo {
    $last = Get-LastUpdate
    $ui.Undo.IsEnabled = [bool]$last
    $ui.OpenBackup.Visibility = $(if ($last) { "Visible" } else { "Collapsed" })
}

function Show-Status {
    param ([string]$text, [string]$note)
    $ui.Status.Text = $text
    $ui.Note.Text = $note
    Send-Announcement $ui.Status
}

function Start-Updater {
    param ([string[]]$options, [scriptblock]$done)
    Show-Message ""
    $ui.Update.IsEnabled = $ui.Undo.IsEnabled = $false
    $ui.Progress.Visibility = "Visible"
    if ($From) { $options += "-From", $From }
    $list = @("-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", (Join-Path $project "Update-Report.ps1")) + $options
    Start-Work $windows_powershell (Join-Arguments $list) $done
}

function Get-Reason {
    # Why the updater stopped, without PowerShell's details.
    param ([string]$text)
    $text = $text -replace "\r?\n", " "
    if ($text -match "(The update stopped and every file was put back\..*?)(\(|At [A-Z]:|$)") { return $Matches[1].Trim() }
    if ($text -match "(Could not download the version this copy started from.*?Nothing was changed\.)") { return $Matches[1] }
    return "To see what happened, run Update-Report.bat -Preview in a terminal."
}

### What would change

function Add-Section {
    param ([string]$heading, $items, [string]$note)
    $items = @($items | Where-Object { $_ })
    if (!$items.Count) { return }
    $title = New-Object Windows.Controls.TextBlock
    $title.Text = $heading
    $title.FontWeight = "SemiBold"
    $title.TextWrapping = "Wrap"
    $title.Margin = "0,0,0,4"
    $null = $ui.Plan.Children.Add($title)
    if ($note) {
        $text = New-Object Windows.Controls.TextBlock
        $text.Text = $note
        $text.TextWrapping = "Wrap"
        $text.Margin = "0,0,0,4"
        $null = $ui.Plan.Children.Add($text)
    }
    foreach ($item in $items) {
        $line = New-Object Windows.Controls.DockPanel
        $dot = New-Object Windows.Controls.TextBlock
        $dot.Text = [string][char]0x2022
        $dot.Margin = "8,0,8,0"
        $null = $line.Children.Add($dot)
        $text = New-Object Windows.Controls.TextBlock
        $text.Text = $item
        $text.TextWrapping = "Wrap"
        $text.Margin = "0,0,0,3"
        $null = $line.Children.Add($text)
        $null = $ui.Plan.Children.Add($line)
    }
    $ui.Plan.Children[$ui.Plan.Children.Count - 1].Margin = "0,0,0,12"
}

function Show-Plan {
    $ui.Plan.Children.Clear()
    $files = @{}
    foreach ($file in $plan.files) { $files[$file.action] = @($files[$file.action]) + $file.path }
    Add-Section "Your changes that need another look" $files["conflict"] "You and the new version both changed the same part of these. The new version is used there. Your copies are in the backup, so you can make your changes again."
    Add-Section "Check these in report.json" $plan.notices
    foreach ($release in @($plan.releases) | Where-Object { $_ } | Sort-Object { [version]$_.version } -Descending) {
        Add-Section "New in version $($release.version) ($($release.date))" $release.notes
    }
    Add-Section "Changes to your settings (report.json)" $plan.settings
    Add-Section "Your changes that are combined with the new version" $files["merge"]
    Add-Section "Your changes that are kept" (@($files["kept"]) + @($files["keep"]) + @($files["unused"]))
    $counts = foreach ($action in "add", "update", "remove") {
        $count = @($files[$action] | Where-Object { $_ }).Count
        if ($count) { "$count to $action" }
    }
    Add-Section "Other project files" ($counts -join ", ")
    $ui.PlanPanel.Visibility = $(if ($ui.Plan.Children.Count) { "Visible" } else { "Collapsed" })
    $ui.PlanScroll.ScrollToTop()
}

function Start-Check {
    Show-Status "Looking for a newer version..." ""
    Start-Updater @("-Preview", "-PlanFile", $plan_file) {
        param ($code, $text)
        $ui.Progress.Visibility = "Collapsed"
        Show-Undo
        $script:plan = Read-JsonFile $plan_file
        Remove-Item -LiteralPath $plan_file -ErrorAction SilentlyContinue
        if (!$plan) {
            Show-Status "The check did not finish" ""
            Show-Message (Get-Reason $text)
            return
        }
        $offline = $text -match "Could not get the newest version from GitHub"
        if ($plan.retired) {
            Show-Status "This copy should stay at version $($plan.from)" $plan.retired
            return
        }
        Show-Plan
        $ui.Update.IsEnabled = $plan.has_changes
        if ($plan.from -ne $plan.to) {
            Show-Status "Version $($plan.to) is available. This copy is version $($plan.from)." "Every file that changes is backed up first, and you can undo the update."
            $ui.Update.Content = "_Update to $($plan.to)"
        } elseif ($plan.has_changes) {
            Show-Status "Your settings need an update" "The project files are version $($plan.to), but report.json is from an older version."
            $ui.Update.Content = "_Update the settings"
        } elseif ($offline) {
            Show-Status "Could not look for a newer version" "This copy is version $($plan.to). Check the internet connection, then open this window again."
        } else {
            Show-Status "This copy is up to date" "It is version $($plan.to), the newest."
        }
        if ($offline -and $plan.has_changes) { $ui.Note.Text += " GitHub could not be reached, so there may also be a newer version." }
    }
}

$ui.Update.Add_Click({
    if ($script:work) { return }
    Show-Status "Updating..." "Keep this window open until it is done."
    Start-Updater @("-Yes") {
        param ($code, $text)
        $ui.Progress.Visibility = "Collapsed"
        Show-Undo
        if ($code -ne 0) {
            Show-Status "The update did not finish" ""
            Show-Message (Get-Reason $text)
            $ui.Update.IsEnabled = $true
            return
        }
        $next = "To bring the starter documents up to date too, run Install-Report.bat and keep your report selected."
        if (!(Test-Path (Join-Path $project "report.json"))) { $next = "Next, run Install-Report.bat to set up your report." }
        $done = $(if ($plan.from -ne $plan.to) { "Updated to version $($plan.to)" } else { "Your settings are updated" })
        Show-Status $done "$next The files as they were are in the backup."
        $null = $ui.Close.Focus()
    }
})

$ui.Undo.Add_Click({
    if ($script:work) { return }
    $last = Get-LastUpdate
    if (!$last) { return }
    $what = $(if ($last.from -ne $last.to) { "the update from version $($last.from) to $($last.to)" } else { "the last change to your settings" })
    if (!(Confirm-Choice "Undo ${what}? Anything you edited since then is saved in the backup.")) { return }
    Show-Status "Putting the files back..." "Keep this window open until it is done."
    $ui.PlanPanel.Visibility = "Collapsed"
    Start-Updater @("-Undo") {
        param ($code, $text)
        $ui.Progress.Visibility = "Collapsed"
        if ($code -ne 0) {
            Show-Status "The undo did not finish" ""
            Show-Message (Get-Reason $text)
            Show-Undo
            return
        }
        $note = "The files are as they were before the update."
        if ($text -match "These had changed since the update") { $note += " Some had changed since then. Those copies are in the backup, in the folder named before undo." }
        # This window's own files may be from the older version now, so there is no more to do here.
        Show-Status "The update is undone" "$note You can close this window."
        $null = $ui.Close.Focus()
    }
})

$ui.OpenBackup.Add_Click({
    $last = Get-LastUpdate
    Start-Process -FilePath "explorer.exe" -ArgumentList "`"$(if ($last) { $last.folder } else { Join-Path $project '_updates' })`""
})
$ui.Close.Add_Click({ $window.Close() })
$window.Add_ContentRendered({ Start-Check })
if (!$NoShow) { $null = $window.ShowDialog() }
