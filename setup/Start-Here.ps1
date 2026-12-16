# The start window, with a button for each of the others. Start it with Start-Here.bat.
#
# The layout is in Start-Here.xaml, and what it shares with the other windows is in Window.ps1.
#
# This runs in the PowerShell that comes with Windows (5.1). Use only plain ASCII characters here.
param (
    # Make the window but do not show it. The tests use this.
    [switch]$NoShow
)

$ErrorActionPreference = "Stop"
$layout_file = "Start-Here.xaml"
$busy_question = "Still working. Stop it and close?"
. (Join-Path $PSScriptRoot "Window.ps1")

$buttons = [ordered]@{
    Setup    = @{ file = "Install-Report.bat"; text = "Check this computer, choose the report, and fill in your college's details and logos. Use it again to move on to the next report." }
    Settings = @{ file = "Edit-Settings.bat"; text = "Titles, contacts, standards, the sections of the report, folders, and more." }
    Build    = @{ file = "Build-Report.bat"; text = "Make the website and PDF, and see what to fix in the Word documents." }
    Update   = @{ file = "Update-Report.bat"; text = "Get the newest version. Your settings and changes are kept, and you can undo it." }
}

function Get-State {
    # What to say about this copy, which button is the next step, and which cannot be used yet.
    $path = Join-Path $project "report.json"
    if (!(Test-Path -LiteralPath $path)) {
        return @{ status = "Welcome. This project is not set up yet."; note = "Start with Set up."; next = "Setup"; off = @("Settings", "Build") }
    }
    try { $settings = Read-JsonFile $path }
    catch { return @{ status = "The settings cannot be read"; note = "report.json has a mistake in it. Change settings tells you how to fix it."; next = "Settings"; off = @("Setup", "Build") } }
    if (!(Test-Path (Join-Path $project "reports\$($settings.report).json")) -or !(Test-Path (Join-Path $project "$($settings.principles_file)"))) {
        return @{ status = "The settings are from an older version"; note = "Update this project first."; next = "Update"; off = @("Setup", "Settings", "Build") }
    }
    $pdf = Join-Path $project "Accreditation_Report\$($settings.titles.pdf_file).pdf"
    $note = "Not built yet."
    if (Test-Path -LiteralPath $pdf) { $note = "Last built: $((Get-Item -LiteralPath $pdf).LastWriteTime.ToString('f'))" }
    return @{ status = "$($settings.titles.report), $($settings.institution.name)"; note = $note; next = "Build"; off = @() }
}

function Get-NewerVersion {
    # The newer version that the last build's check found, or nothing.
    $found = Join-Path $project "_updates\last-check.txt"
    if (!(Test-Path $found) -or [IO.File]::ReadAllText($found) -notmatch "(\d+\.\d+\.\d+)") { return }
    if ([version]$Matches[1] -gt [version]$version) { return $Matches[1] }
}

$version = [IO.File]::ReadAllText((Join-Path $project "VERSION")).Trim()

function Show-State {
    $script:version = [IO.File]::ReadAllText((Join-Path $project "VERSION")).Trim()
    $state = Get-State
    $ui.Status.Text = $state.status
    $ui.Note.Text = $state.note
    $ui.Version.Text = "Version $version"
    foreach ($name in $buttons.Keys) {
        $next = $name -eq $state.next
        $ui[$name].IsEnabled = $name -notin $state.off
        $ui[$name].IsDefault = $next
        $ui[$name].FontWeight = $(if ($next) { "Bold" } else { "Normal" })
        $text = $buttons[$name].text
        if ($name -eq "Update") {
            $newer = Get-NewerVersion
            if ($newer) { $text = "Version $newer is available. $text" }
        }
        if ($next) { $text = "Next step: $($text.Substring(0, 1).ToLower())$($text.Substring(1))" }
        $ui["${name}Text"].Text = $text
        [Windows.Automation.AutomationProperties]::SetHelpText($ui[$name], $text)
    }
}

function Open-Window {
    param ([string]$file)
    Show-Message ""
    $path = Join-Path $project $file
    if (!(Test-Path -LiteralPath $path)) { Show-Message "$file is missing. Update this project to put it back."; return }
    Start-Process -FilePath $path -WorkingDirectory $project -WindowStyle Minimized
}

foreach ($name in $buttons.Keys) { $ui[$name].Add_Click({ Open-Window $buttons[$this.Name].file }) }
$ui.Guide.Add_Click({ Start-Process "https://github.com/Haywood-Community-College-IERG/compliance-report/blob/main/README.md" })
$ui.Close.Add_Click({ $window.Close() })
# Coming back from another window, things may have changed.
$window.Add_Activated({ Show-State })

Show-State
if (!$NoShow) { $null = $window.ShowDialog() }
