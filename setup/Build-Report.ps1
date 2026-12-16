# The build window. Start it with Build-Report.bat.
#
# convert_and_render.bat does the building. This shows how far along it is, and turns the
# warnings in its output into a list of things to fix. The layout is in Build-Report.xaml, and
# what it shares with the setup window is in Window.ps1.
#
# This runs in the PowerShell that comes with Windows (5.1). Use only plain ASCII characters here.
param (
    # Make the window but do not show it. The tests use this.
    [switch]$NoShow
)

$ErrorActionPreference = "Stop"
$layout_file = "Build-Report.xaml"
$busy_question = "The report is still building. Stop it and close?"
. (Join-Path $PSScriptRoot "Window.ps1")
$busy_buttons = @("Build", "CheckWebsite", "Trace", "OpenWebsite", "OpenPdf", "OpenFolder")

$settings = Read-JsonFile (Join-Path $project "report.json")
$finished = Join-Path $project "Accreditation_Report"
$website = Join-Path $finished "_site\index.html"
$pdf = $(if ($settings) { Join-Path $finished "$($settings.titles.pdf_file).pdf" } else { "" })

### Steps. Each starts when convert_and_render.bat writes its line.

$steps = @(
    @{ name = "Read the Word documents"; starts = "(?m)^Migrate Word documents" }
    @{ name = "Build the website"; starts = "(?m)^Render markdown to website" }
    @{ name = "Build the PDF"; starts = "(?m)^Render markdown to pdf" }
    @{ name = "Put the report together"; starts = "(?m)^Make sure share folder exists" }
)

function Show-Steps {
    # $state is working, done, failed, or stopped: how the step it got to turned out.
    param ([string]$text, [string]$state)
    $at = -1
    for ($i = 0; $i -lt $steps.Count; $i++) { if ($text -match $steps[$i].starts) { $at = $i } }
    $ui.Steps.Children.Clear()
    for ($i = 0; $i -lt $steps.Count; $i++) {
        $note = "waiting"
        if ($i -lt $at -or $state -eq "done") { $note = "done" }
        elseif ($i -eq $at) { $note = $(switch ($state) { "failed" { "did not finish" } "stopped" { "stopped" } default { "working..." } }) }
        elseif ($state -ne "working") { $note = "not started" }
        if ($i -eq 1 -and $i -eq $at -and $state -eq "working") {
            $page = [regex]::Matches($text, "(?m)^\[\s*(\d+)/(\d+)\]") | Select-Object -Last 1
            if ($page) { $note = "page $($page.Groups[1].Value) of $($page.Groups[2].Value)" }
        }
        $line = New-Object Windows.Controls.TextBlock
        $line.Text = "$($i + 1). $($steps[$i].name): $note"
        $line.Margin = "0,0,0,4"
        if ($i -eq $at -and $state -ne "done") { $line.FontWeight = "SemiBold" }
        $null = $ui.Steps.Children.Add($line)
    }
    # Have a screen reader say each new step, but not every page.
    if ($state -eq "working" -and $at -ge 0 -and $at -ne $script:step_said) {
        $script:step_said = $at
        $ui.Status.Text = "Step $($at + 1) of $($steps.Count): $($steps[$at].name)"
        Send-Announcement $ui.Status
    }
}

### Things to fix

function Find-Document {
    # The Word document for "Standard 2.1", "Attestation A", or "Overview", or nothing.
    param ([string]$place)
    $source = $settings.source
    if ($place -match "^(Standard|Attestation) (\S+)$") {
        $number = [regex]::Escape($Matches[2])
        $pattern = $(if ($Matches[1] -eq "Standard") { "(?<![\d.])0*$number(?![\d.])" } else { "Attestation[ _-]*$number(?![\w.])" })
        $folder = @(Get-ChildItem -LiteralPath $source.path -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $pattern })
        if ($folder.Count -ne 1) { return }
        $file = Join-Path $folder[0].FullName "$($folder[0].Name).docx"
    } else { $file = Join-Path "$($source.others_path)" "$place.docx" }
    if (Test-Path -LiteralPath $file) { return $file }
}

function Show-Problems {
    param ($list)
    $ui.Problems.Children.Clear()
    $ui.ProblemPanel.Visibility = $(if ($list.Count) { "Visible" } else { "Collapsed" })
    $ui.ProblemHeading.Text = $(if ($list.Count -eq 1) { "1 thing to fix" } else { "$($list.Count) things to fix" })
    foreach ($group in $list | ForEach-Object { $_.place } | Select-Object -Unique) {
        $row = New-Object Windows.Controls.DockPanel
        $row.Margin = "0,0,0,4"
        $file = Find-Document $group
        if ($file) {
            $button = New-Object Windows.Controls.Button
            $button.Content = "Open in Word"
            $button.Tag = $file
            [Windows.Automation.AutomationProperties]::SetName($button, "Open $group in Word")
            [Windows.Controls.DockPanel]::SetDock($button, "Right")
            $button.Add_Click({ Start-Process -FilePath $this.Tag })
            $null = $row.Children.Add($button)
        }
        $name = New-Object Windows.Controls.TextBlock
        $name.Text = $group
        $name.FontWeight = "SemiBold"
        $name.VerticalAlignment = "Center"
        $null = $row.Children.Add($name)
        $null = $ui.Problems.Children.Add($row)
        foreach ($problem in $list | Where-Object { $_.place -eq $group }) {
            $text = New-Object Windows.Controls.TextBlock
            $text.TextWrapping = "Wrap"
            $text.Margin = "12,0,0,10"
            $text.Text = "$($problem.say) $($problem.fix)".Trim()
            $null = $ui.Problems.Children.Add($text)
        }
    }
}

### Building

function Show-Finished {
    # The finished report, if there is one.
    $ui.OpenWebsite.IsEnabled = Test-Path -LiteralPath $website
    $ui.OpenPdf.IsEnabled = $pdf -and (Test-Path -LiteralPath $pdf)
    $ui.OpenFolder.IsEnabled = Test-Path -LiteralPath $finished
    $built = $(if ($ui.OpenPdf.IsEnabled) { "Last built: $((Get-Item -LiteralPath $pdf).LastWriteTime.ToString('f'))" } else { "Not built yet" })
    $ui.ReportInfo.Text = "Word documents and evidence: $($settings.source.path.Replace('/', '\'))`n$built"
}

function Start-Build {
    Show-Message ""
    $script:step_said = -1
    $script:stopped = $false
    Show-Problems @()
    $ui.Status.Text = "Starting..."
    $ui.Steps.Visibility = $ui.Progress.Visibility = $ui.Details.Visibility = "Visible"
    $ui.Progress.IsIndeterminate = $true
    $ui.Output.Text = ""
    $ui.Stop.IsEnabled = $true
    # render.bat uses this. The program gets it when it starts, so it can be cleared right after.
    $script:tracing = [bool]$ui.Trace.IsChecked
    $env:REPORT_TRACE = $(if ($script:tracing) { "--trace" } else { "" })
    Start-BatchFile "convert_and_render.bat" { param ($code, $text) Complete-Build $code $text } $ui.Output { param ($text) Show-Steps $text "working" }
    $env:REPORT_TRACE = ""
}

function Save-BuildLog {
    # The log starts with how it turned out and the things to fix.
    param ([string]$text, $problems)
    $summary = @("$($ui.Message.Text) $($ui.Status.Text)".Trim()) + (Format-Problems $problems)
    Save-Log $(if ($script:tracing) { "Build with trace" } else { "Build" }) $text ($summary -join "`n")
    $ui.OpenLogs.IsEnabled = $true
}

function Complete-Build {
    param ([int]$code, [string]$text)
    $ui.Stop.IsEnabled = $false
    $ui.Progress.Visibility = "Collapsed"
    Show-Finished
    $problems = Get-Problems $text
    if ($script:stopped) {
        Show-Steps $text "stopped"
        $ui.Status.Text = "Stopped. The report was not finished."
        Save-BuildLog $text $problems
        Send-Announcement $ui.Status
        return
    }
    Show-Problems $problems
    $result = Get-BuildResult $code $text $problems
    if (!$result.ready) {
        Show-Steps $text "failed"
        $ui.Status.Text = ""
        Show-Message $result.say.Replace("The details say what happened.", "Open Details to see what happened.")
        Save-BuildLog $text $problems
        return
    }
    Show-Steps $text "done"
    $ui.Steps.Visibility = "Collapsed"   # leaves more room for the list
    $status = $result.say
    $ui.Status.Text = $status
    Send-Announcement $ui.Status
    Save-BuildLog $text $problems
    if ($ui.CheckWebsite.IsChecked) { Start-WebsiteCheck $status }
}

function Start-WebsiteCheck {
    param ([string]$status)
    $script:build_status = $status
    $ui.Status.Text = "$status Now checking the website's accessibility..."
    Send-Announcement $ui.Status
    $ui.Progress.Visibility = "Visible"
    $ui.Stop.IsEnabled = $true
    Start-BatchFile "Test-Accessibility.bat" {
        param ($code, $text)
        $ui.Stop.IsEnabled = $false
        $ui.Progress.Visibility = "Collapsed"
        Show-Finished
        $result = "The website's accessibility check did not finish. Open Details to see why."
        if ($script:stopped) { $result = "The website's accessibility check was stopped." }
        elseif ($text -match "Checked (\d+) pages against WCAG 2\.1 AA: (\d+) with problems") {
            $result = "All $($Matches[1]) website pages passed the accessibility check."
            if ([int]$Matches[2]) { $result = "The accessibility check found something on $($Matches[2]) of $($Matches[1]) website pages. See accessibility-report.txt in the project folder." }
        }
        $ui.Status.Text = "$($script:build_status) $result"
        Save-Log "Website accessibility check" $text $result
        Send-Announcement $ui.Status
    } $ui.Output
}

$ui.Build.Add_Click({ if (!$script:work) { Start-Build } })
$ui.Stop.Add_Click({ $script:stopped = $true; Stop-Work })
$ui.Close.Add_Click({ $window.Close() })
$ui.OpenWebsite.Add_Click({ Start-Process -FilePath $website })
$ui.OpenPdf.Add_Click({ Start-Process -FilePath $pdf })
$logs = Join-Path $project "_logs"
$ui.OpenLogs.IsEnabled = Test-Path -LiteralPath $logs
$ui.OpenLogs.Add_Click({ Start-Process -FilePath "explorer.exe" -ArgumentList "`"$logs`"" })
$ui.OpenFolder.Add_Click({ Start-Process -FilePath "explorer.exe" -ArgumentList "`"$finished`"" })

### Start

if (!$settings) {
    $ui.ReportTitle.Text = "This project is not set up yet"
    $ui.ReportInfo.Text = "Close this window and run Install-Report.bat first."
} elseif (!(Test-Path (Join-Path $project "$($settings.principles_file)"))) {
    $ui.ReportTitle.Text = "The settings are from an older version"
    $ui.ReportInfo.Text = "Close this window and run Update-Report.bat first."
    $settings = $null
} else {
    $ui.ReportTitle.Text = "$($settings.titles.report), $($settings.institution.name)"
    Show-Finished
}
if (!$settings) { foreach ($name in $busy_buttons) { $ui[$name].IsEnabled = $false } }
$null = $ui.Build.Focus()
if (!$NoShow) { $null = $window.ShowDialog() }
