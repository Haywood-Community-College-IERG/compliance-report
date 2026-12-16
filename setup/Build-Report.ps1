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
$busy_buttons = @("Build", "CheckWebsite", "OpenWebsite", "OpenPdf", "OpenFolder")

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

# Each warning, what to say about it, and what to do. {1} and {2} are the parts in parentheses.
$known_problems = @(
    @{ match = "Evidence file not found \((.+?) - (.+)\)$"; say = "The evidence file {2} is missing."
       fix = "Put it in this standard's evidence folder, or correct the link's text. (Spaces are shown as dashes.)" }
    @{ match = "evidence folder not found \((.+?) - .+\)$"; say = "It has links to evidence, but no evidence folder."
       fix = "Add the evidence folder and its PDFs." }
    @{ match = "Standard file not found \((.+?) - (.+)\)$"; say = "It links to {2}, which is not in this report."
       fix = "Correct the number, or remove the link." }
    @{ match = "Image has no alt text \((.+?) - .+\)"; say = "A picture has no alt text, so the PDF cannot be built."
       fix = "In Word, right-click the picture, choose View Alt Text, and describe it." }
    @{ match = "Heading level skipped \((.+?)\.qmd: ""(.+)"" is (Heading \d) after (Heading \d)\)"; say = "The heading ""{2}"" is {3}, but it comes right after {4}."
       fix = "Use the next heading level down, in order." }
    @{ match = "No folder for standard (\S+) found in"; say = "It has no folder in the source folder, so it is not in the report."
       fix = "Add the folder, or run Install-Report.bat to create it." }
    @{ match = "More than one folder for standard (\S+) found in .+? : (.+)$"; say = "It has more than one folder, so it is not in the report: {2}"
       fix = "Keep one, and move or rename the others." }
    @{ match = "Evidence folder not found: .*[\\/]([^\\/]+)[\\/][^\\/]+$"; say = "It has no evidence folder."
       fix = "Add the evidence folder, even if it is empty." }
    @{ match = "[\\/]([^\\/]+)\.docx not found\. Skipping"; say = "Its Word document is missing, so it is not in the report."
       fix = "Put it back, with the same name as its folder." }
    @{ match = "[\\/]([^\\/]+\.pdf) not found\. Skipping"; say = "This PDF is missing, so it is not in the report."
       fix = "Put it in Other Supporting Documents." }
    @{ match = "Logo (.+) not found"; place = "Title page"; say = "The logo {1} is missing."
       fix = "Run Install-Report.bat to choose it again." }
    @{ match = "No Welcome document found"; place = "Welcome"; say = "There is no welcome document, so the report has no home page."
       fix = "Add it to Other Supporting Documents." }
    @{ match = "Invalid URI '.*?documents/([^/']+)/([^']+)'"; say = "The link to {2} may not open."
       fix = "Take characters such as # and % out of the file's name and the link's text." }
)

function Format-Place {
    # "Standard-02.1", "Standard 02.1", and "2.1" are all "Standard 2.1".
    param ([string]$place)
    $place = $place.Replace("-", " ")
    if ($place -match "^\d") { $place = "Standard $place" }
    if ($place -match "^[A-Z]$") { $place = "Attestation $place" }
    return $place -replace "^Standard 0+(?=\d)", "Standard "
}

function Get-Problems {
    # The list of things to fix, from the build's output. The website and the PDF often report
    # the same one, so each is listed once.
    param ([string]$text)
    $list = New-Object Collections.ArrayList
    foreach ($line in $text -split "\r?\n" | Where-Object { $_ -match "^\s*(\(W\)|WARN(ING)?:)" } | Select-Object -Unique) {
        # The same thing as "Standard file not found", from the PDF.
        if ($line -match "left as plain text: that section is not in this report") { continue }
        if ($line -match "verapdf is not installed|verapdf not found|PDF standard validation") { continue }   # said at the end
        $problem = $null
        foreach ($known in $known_problems) {
            $found = [regex]::Match($line, $known.match)
            if (!$found.Success) { continue }
            $say = $known.say
            for ($i = $found.Groups.Count - 1; $i -ge 1; $i--) { 
                $value = $found.Groups[$i].Value
                if ($value -match "^(Standard|Attestation)-") { $value = Format-Place $value }
                $say = $say.Replace("{$i}", $value)
            }
            $place = $(if ($known.place) { $known.place } else { Format-Place $found.Groups[1].Value })
            $problem = @{ place = $place; say = $say; fix = $known.fix }
            break
        }
        if (!$problem) { $problem = @{ place = "Other"; say = ($line -replace "^\s*(\(W\)|WARN(ING)?:)\s*(accreditation:|pdfpages:)?\s*", ""); fix = "" } }
        # In the PDF, every page is in one file, so it cannot say which document a heading is in.
        if ($problem.place -eq "report" -and ($list | Where-Object { $_.say -eq $problem.say })) { continue }
        if ($list | Where-Object { $_.say -eq $problem.say -and $_.place -eq $problem.place }) { continue }
        $null = $list.Add($problem)
    }
    return , $list.ToArray()
}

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
    Start-BatchFile "convert_and_render.bat" { param ($code, $text) Complete-Build $code $text } $ui.Output { param ($text) Show-Steps $text "working" }
}

function Save-BuildLog {
    # The log starts with how it turned out and the things to fix.
    param ([string]$text, $problems)
    $summary = @("$($ui.Message.Text) $($ui.Status.Text)".Trim()) + @($problems | Where-Object { $_ } | ForEach-Object { "- $($_.place): $($_.say) $($_.fix)" })
    Save-Log "Build" $text ($summary -join "`n")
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
    if ($code -ne 0) {
        Show-Steps $text "failed"
        $ui.Status.Text = ""
        $reason = [regex]::Match($text, "(?m)^ERROR: (?!error:|Typst)(.+?)\s*$").Groups[1].Value
        if ($text -match "missing alt text") { $reason = "The PDF cannot be built until every picture has alt text. See the list below." }
        if (!$reason) { $reason = "Open Details to see what happened." }
        Show-Message "The report was not finished. $reason"
        Save-BuildLog $text $problems
        return
    }
    Show-Steps $text "done"
    $ui.Steps.Visibility = "Collapsed"   # leaves more room for the list
    $status = "Your report is ready."
    if ($problems.Count) { $status = "Your report is ready, but there are things to fix." }
    if ($text -match "Validating report\.pdf against PDF/UA-?1\.*PASSED") { $status += " The PDF passed its accessibility check." }
    elseif ($text -match "verapdf") { $status += " The PDF's accessibility was not checked, because veraPDF or Java is not installed. Run Check-Computer.bat to add them." }
    if ($text -match "(?m)^(Version \S+) of this project is available") { $status += " $($Matches[1]) of this project is also available. To get it, run Update-Report.bat." }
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
