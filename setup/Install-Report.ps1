# The setup window. Start it with Install-Report.bat.
#
# The window only collects answers. Check-Computer.ps1 checks and installs programs,
# Setup-Report.ps1 sets up the report, and convert_and_render.bat builds it, so the window and
# the command line always do the same thing. The layout is in Install-Report.xaml, and what it
# shares with the build window is in Window.ps1.
#
# This runs in the PowerShell that comes with Windows (5.1). Use only plain ASCII characters here.
param (
    # Make the window but do not show it. The tests use this.
    [switch]$NoShow
)

$ErrorActionPreference = "Stop"
$layout_file = "Install-Report.xaml"
$busy_question = "Setup is still working. Stop it and close?"
. (Join-Path $PSScriptRoot "Window.ps1")
$busy_buttons = @("Back", "Next")

### What this copy already has

$reports = [ordered]@{ "quality-assurance" = $ui.ReportQA; "focused" = $ui.ReportFocused; "response" = $ui.ReportResponse }
$presets = @{}
foreach ($name in $reports.Keys) { $presets[$name] = Read-JsonFile (Join-Path $project "reports\$name.json") }
$existing = Read-JsonFile (Join-Path $project "report.json")
$principles = Read-JsonFile (Join-Path $project "data\principles.json")
# Settings from an older version have to be updated before Setup-Report can use them.
$outdated = $existing -and (!$presets.ContainsKey("$($existing.report)") -or !(Test-Path (Join-Path $project "$($existing.principles_file)")))

# The logos chosen before. Setup keeps its own copies in Support Files.
$site_file = Join-Path $project "_quarto-website.yml"
function Get-ChosenLogo {
    param ([string]$name)
    $file = $name.Split("/")[-1]
    if (!$existing -or !$file -or $file -eq "GenericLogo.png") { return "" }
    $path = Join-Path $existing.source.images_copy_path $file
    if (Test-Path -LiteralPath $path) { return $path.Replace("/", "\") }
    return ""
}
function Get-WebsiteLogo {
    if ([IO.File]::ReadAllText($site_file) -match '(?m)^\s+logo:\s*"?([^"\r\n]+)') { return $Matches[1].Trim() }
    return ""
}

# Each box on the College page, with its Setup-Report parameter and starter text.
$boxes = [ordered]@{
    CollegeName  = @{ parameter = "Institution"; starter = "College Name"; value = { $existing.institution.name } }
    Address      = @{ parameter = "Address"; starter = "Street Address"; value = { $existing.institution.address } }
    CityStateZip = @{ parameter = "CityStateZip"; starter = "City, ST ZIP"; value = { $existing.institution.city_state_zip } }
    Website      = @{ parameter = "Website"; starter = "https://www.college.edu/"; value = { $existing.institution.website } }
    ContactName  = @{ parameter = "ContactName"; starter = "Contact Name"; value = { @($existing.institution.contacts)[0].name } }
    ContactTitle = @{ parameter = "ContactTitle"; starter = "Contact Title"; value = { @($existing.institution.contacts)[0].title } }
    ContactPhone = @{ parameter = "ContactPhone"; starter = "Contact Phone"; value = { @($existing.institution.contacts)[0].phone } }
    ContactEmail = @{ parameter = "ContactEmail"; starter = ""; value = { @($existing.institution.contacts)[0].email } }
    ReportDate   = @{ parameter = "ReportDate"; starter = ""; value = { $existing.report_date } }
    Logo         = @{ parameter = "Logo"; starter = ""; value = { Get-ChosenLogo "$($existing.institution.logo)" } }
    WebsiteLogo  = @{ parameter = "WebsiteLogo"; starter = ""; value = { Get-ChosenLogo (Get-WebsiteLogo) } }
}
foreach ($name in $boxes.Keys) {
    $value = ""
    if ($existing) { $value = "$(& $boxes[$name].value)" }
    if ($value -eq $boxes[$name].starter) { $value = "" }
    $boxes[$name].original = $value
    $ui[$name].Text = $value
}

foreach ($item in $principles.standards) {
    $title = $item.title
    if ($item.group) { $title = "$($item.group.title): $title" }
    $kind = "Standard"
    if ($item.type -eq "attestation") { $kind = "Attestation" }
    $box = New-Object Windows.Controls.CheckBox
    $box.Margin = "0,3"
    $box.Tag = $item.number
    $text = New-Object Windows.Controls.TextBlock
    $text.Text = "$kind $($item.number): $title"
    $text.TextWrapping = "Wrap"
    $box.Content = $text
    [Windows.Automation.AutomationProperties]::SetName($box, $text.Text)
    if ($existing -and @($existing.standards) -contains $item.number) { $box.IsChecked = $true }
    $box.Add_Click({ Show-Message ""; Update-Count })
    $null = $ui.Standards.Children.Add($box)
}

### Helpers

function Get-Report { return @($reports.Keys | Where-Object { $reports[$_].IsChecked })[0] }
function Get-ReportTitle { return $presets[(Get-Report)].titles.report }
function Get-Standards { return @($ui.Standards.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag }) }
function Update-Count { $ui.StandardsCount.Text = "$(@(Get-Standards).Count) selected" }

### Computer page

$check_script = Join-Path $project "Check-Computer.ps1"
$tools = @()
$failed_tools = @()   # ones that did not install

function Start-ComputerCheck {
    $ui.Tools.Children.Clear()
    $text = New-Object Windows.Controls.TextBlock
    $text.Text = "Checking this computer..."
    $null = $ui.Tools.Children.Add($text)
    $ui.CheckAgain.IsEnabled = $false
    Start-Work $windows_powershell "-NoProfile -ExecutionPolicy Bypass -File $(Join-Arguments $check_script) -Json" {
        param ($code, $text)
        $ui.CheckAgain.IsEnabled = $true
        $ui.Tools.Children.Clear()
        try { $script:tools = @($text | ConvertFrom-Json | ForEach-Object { $_ }) }
        catch { Show-Message "The computer check did not work. Run Check-Computer.bat to see why."; return }
        foreach ($tool in $script:tools) { Add-ToolRow $tool }
    }
}

function Add-ToolRow {
    param ($tool)
    $row = New-Object Windows.Controls.DockPanel
    $row.Margin = "0,0,12,14"
    $state = switch ($tool.status) { "ok" { "Installed" } "old" { "Too old" } default { "Missing" } }
    if ($tool.status -ne "ok" -and $script:failed_tools -contains $tool.name) {
        # The install did not work, so offer its website too.
        $site = New-Object Windows.Controls.Button
        $site.Content = "Website"
        $site.Tag = $tool.url
        $site.VerticalAlignment = "Center"
        $site.Margin = "8,0,0,0"
        [Windows.Automation.AutomationProperties]::SetName($site, "Open $($tool.name)'s website to install it yourself")
        [Windows.Controls.DockPanel]::SetDock($site, "Right")
        $site.Add_Click({ Start-Process $this.Tag })
        $null = $row.Children.Add($site)
    }
    if ($tool.status -ne "ok") {
        $button = New-Object Windows.Controls.Button
        $button.Content = $(if ($tool.how -eq "page") { "Get it" } else { "Install" })
        $button.Tag = $tool.name
        $button.VerticalAlignment = "Center"
        [Windows.Automation.AutomationProperties]::SetName($button, "Install $($tool.name)")
        [Windows.Controls.DockPanel]::SetDock($button, "Right")
        $button.Add_Click({ Install-Tool $this.Tag })
        $null = $row.Children.Add($button)
    }
    $text = New-Object Windows.Controls.TextBlock
    $text.TextWrapping = "Wrap"
    $name = New-Object Windows.Documents.Run
    $name.Text = $tool.name
    $name.FontWeight = "SemiBold"
    $text.Inlines.Add($name)
    $detail = ": $state"
    if ($tool.version) { $detail += " ($($tool.version))" }
    if ($tool.status -ne "ok") { $detail += $(if ($tool.required) { ", required" } else { ", optional" }) }
    $text.Inlines.Add($detail)
    $text.Inlines.Add((New-Object Windows.Documents.LineBreak))
    $text.Inlines.Add($tool.why)
    $null = $row.Children.Add($text)
    $null = $ui.Tools.Children.Add($row)
}

function Add-FailedTool { param ([string]$name) $script:failed_tools += $name }

function Show-Progress {
    param ([string]$text)
    $ui.ToolNote.Text = $text
    $ui.ToolProgress.Visibility = $(if ($text -like "Installing*") { "Visible" } else { "Collapsed" })
    if ($text) { Send-Announcement $ui.ToolNote }
}

function Install-Tool {
    param ([string]$name)
    if ($script:work) { return }
    $tool = $script:tools | Where-Object { $_.name -eq $name }
    $lacking = @($tool.needs | Where-Object { $need = $_; $need -and ($script:tools | Where-Object { $_.name -eq $need }).status -ne "ok" })
    if ($lacking) { Show-Message "$name needs $($lacking -join ' and ') first."; return }
    Show-Message ""
    if ($tool.how -eq "page") {
        Start-Process $tool.url
        Show-Progress "$name's website is open in your browser. If Windows asks for permission while it installs, choose No to install it for just you. Then choose Check again."
        return
    }
    $ui.CheckAgain.IsEnabled = $false
    foreach ($row in $ui.Tools.Children) { foreach ($item in $row.Children) { if ($item -is [Windows.Controls.Button]) { $item.IsEnabled = $false } } }
    $command = "-NoProfile -ExecutionPolicy Bypass -File $(Join-Arguments $check_script) -Install $(Join-Arguments $name)"
    $done = {
        param ($code, $text)
        Show-Progress ""
        if ($text) { Save-Log "Install $name" $text "Exit code $code" }
        if ($code -ne 0) { Add-FailedTool $name }
        Start-ComputerCheck
        if ($code -ne 0) {
            $reason = [regex]::Match("$text", "(?m)^ERROR: (.+?)\s*$").Groups[1].Value
            if (!$reason) { $reason = "$name was not installed." }
            Show-Message "$reason To install it yourself, choose Website beside it, then choose Check again."
        }
    }.GetNewClosure()
    if ($tool.how -eq "winget") {
        # winget may have a license agreement to answer, so it needs a window of its own.
        Show-Progress "Installing $name in another window. Answer any questions there."
        Start-Work $windows_powershell $command $done -OwnWindow
    } else {
        Show-Progress "Installing $name for just you. This can take a few minutes..."
        Start-Work $windows_powershell "$command -Quiet" $done
    }
}

### Pages

$pages = [ordered]@{
    Computer  = @{ name = "Computer"; heading = "Check this computer" }
    Report    = @{ name = "Report"; heading = "Which report are you writing?" }
    Standards = @{ name = "Standards"; heading = "Which were rated Not Met?" }
    Folder    = @{ name = "Source folder"; heading = "Where are the Word documents and evidence?" }
    College   = @{ name = "College"; heading = "About your college" }
    Finish    = @{ name = "Finish"; heading = "Review and finish" }
}
$current = "Computer"

function Get-Pages { return @($pages.Keys | Where-Object { $_ -ne "Standards" -or (Get-Report) -ne "quality-assurance" }) }

function Show-Page {
    param ([string]$page)
    $script:current = $page
    Show-Message ""
    foreach ($name in $pages.Keys) { $ui["Page$name"].Visibility = $(if ($name -eq $page) { "Visible" } else { "Collapsed" }) }
    $list = Get-Pages
    $ui.StepList.Children.Clear()
    for ($i = 0; $i -lt $list.Count; $i++) {
        $text = New-Object Windows.Controls.TextBlock
        $text.Text = "$($i + 1). $($pages[$list[$i]].name)"
        $text.Margin = "0,0,0,10"
        if ($list[$i] -eq $page) { $text.FontWeight = "Bold" }
        $null = $ui.StepList.Children.Add($text)
    }
    $number = [Array]::IndexOf($list, $page) + 1
    $ui.Heading.Text = $pages[$page].heading
    [Windows.Automation.AutomationProperties]::SetName($ui.Heading, "Step $number of $($list.Count): $($pages[$page].heading)")
    $ui.Back.Visibility = $(if ($number -gt 1) { "Visible" } else { "Hidden" })
    $ui.Next.Content = $(if ($page -eq "Finish") { "_Set up" } else { "_Next" })
    switch ($page) {
        "Folder" { Update-Source }
        "Standards" {
            $ui.StandardsIntro.Text = "Select each standard and attestation the $($presets[(Get-Report)].review_team) rated Not Met. Use the arrow keys to move through the list and the space bar to select."
            Update-Count
        }
        "Finish" { Show-Summary }
    }
    $null = $ui.Heading.Focus()   # a screen reader then reads the new step
}

function Test-SameReport { return $existing -and (Get-Report) -eq $existing.report }

$suggested = ""
function Update-Source {
    # Suggest a folder until someone types one: this copy's own, or one beside the last step's.
    if ($ui.Source.Text -eq $script:suggested) {
        $parent = $env:USERPROFILE
        if ($existing) { $parent = Split-Path $existing.source.path }
        $script:suggested = Join-Path $parent (Get-ReportTitle)
        if (Test-SameReport) { $script:suggested = $existing.source.path.Replace("/", "\") }
        $ui.Source.Text = $script:suggested
    }
    Update-SourceNote
}

function Get-SourcePath { return $ui.Source.Text.Trim().Trim('"').TrimEnd("\", "/") }

function Update-SourceNote {
    $path = Get-SourcePath
    $ui.SourceNote.Text = ""
    if (!$path -or $path.IndexOfAny([IO.Path]::GetInvalidPathChars()) -ge 0) { return }
    if (!(Test-Path -LiteralPath $path)) { $ui.SourceNote.Text = "This folder does not exist yet. Setup will make it." }
    elseif (Get-ChildItem -LiteralPath $path -Force | Select-Object -First 1) { $ui.SourceNote.Text = "This folder already has files in it. Setup will not replace any of them." }
}

function Test-Page {
    # The problem with this page's answers, or nothing.
    switch ($script:current) {
        "Computer" {
            if (!$script:tools) { return "Check the computer first." }
            $blocking = @($script:tools | Where-Object { $_.required -and $_.status -ne "ok" } | ForEach-Object { $_.name })
            if ($blocking) { return "Install $($blocking -join ' and ') to continue." }
            if ($outdated) { return "This copy has settings from an older version. Close this window, run Update-Report.bat, then start again." }
        }
        "Standards" { if (@(Get-Standards).Count -eq 0) { return "Select at least one standard or attestation." } }
        "Folder" {
            $path = Get-SourcePath
            if ($path -notmatch '^([A-Za-z]:[\\/]|\\\\[^\\]+\\[^\\]+)' -or $path.Substring(2) -match '[<>:"|?*]') { return "Enter the full path of a folder, such as C:\Reports\$(Get-ReportTitle)." }
            if ($existing -and !(Test-SameReport) -and $path.Replace("/", "\") -eq $existing.source.path.Replace("/", "\")) {
                return "Choose a different folder. That one is for the $($existing.titles.report)."
            }
        }
        "College" {
            if (!$ui.CollegeName.Text.Trim()) { $null = $ui.CollegeName.Focus(); return "Enter the college's name." }
            foreach ($name in "Logo", "WebsiteLogo") {
                $logo = Get-BoxText $name
                if ($logo -and (!(Test-Path -LiteralPath $logo -PathType Leaf) -or $logo -notmatch "\.(png|jpe?g|svg)$")) { $null = $ui[$name].Focus(); return "The logo must be a PNG, JPG, or SVG file that exists." }
            }
        }
    }
}

function Get-BoxText { param ([string]$name) return $ui[$name].Text.Trim().Trim('"') }

$logo_places = @{
    Logo        = @{ place = "the PDF's white title page"; better = "dark or full-color" }
    WebsiteLogo = @{ place = "the dark bar at the top of the website"; better = "white or light" }
}

function Show-Logo {
    # Show a logo on the color it will be on. Windows cannot show an SVG file here.
    param ([string]$name)
    $path = Get-BoxText $name
    $image = $null
    if ($path -match "\.(png|jpe?g)$" -and (Test-Path -LiteralPath $path -PathType Leaf)) {
        try {
            $image = New-Object Windows.Media.Imaging.BitmapImage
            $image.BeginInit()
            $image.CacheOption = "OnLoad"   # so the file is not kept open
            $image.UriSource = New-Object Uri($path)
            $image.EndInit()
        } catch { $image = $null }
    }
    $ui["${name}Preview"].Source = $image
    $ui["${name}Panel"].Visibility = $(if ($image) { "Visible" } else { "Collapsed" })
    if (!$image) { return }
    $place = $logo_places[$name]
    $ui["${name}Note"].Text = "$(Split-Path $path -Leaf) on $($place.place)."
    if (!(Test-LogoVisible $path $ui["${name}Back"].Background.Color)) {
        $ui["${name}Note"].Text += " It is hard to see there. Choose a $($place.better) logo."
        $ui["${name}Note"].FontWeight = "SemiBold"
    } else { $ui["${name}Note"].FontWeight = "Normal" }
    Send-Announcement $ui["${name}Note"]
}

function Show-Summary {
    $lines = @("Report: $(Get-ReportTitle)")
    if ((Get-Report) -eq "quality-assurance") { $lines += "Covers: every standard and attestation" }
    else { $lines += "Covers: $((Get-Standards) -join ', ')" }
    $lines += "Source folder: $(Get-SourcePath)"
    $lines += "Starter folders and documents: $(if ($ui.CreateFolders.IsChecked) { 'create any that are missing' } else { 'do not create' })"
    $lines += ""
    $names = [ordered]@{ CollegeName = "College"; Address = "Address"; CityStateZip = "City, state, ZIP"; Website = "Website"; ContactName = "Contact"; ContactTitle = "Contact's title"; ContactPhone = "Contact's phone"; ContactEmail = "Contact's email"; ReportDate = "Report date"; Logo = "Logo for the PDF"; WebsiteLogo = "Logo for the website" }
    foreach ($name in $names.Keys) {
        $value = $ui[$name].Text.Trim()
        if (!$value) { $value = "(fill in later)" }
        $lines += "$($names[$name]): $value"
    }
    if ($existing -and !(Test-SameReport)) { $lines += ""; $lines += "Your $($existing.titles.report) settings will be kept as report.$($existing.report).json." }
    $ui.Output.Text = $lines -join "`r`n"
    $ui.Output.ScrollToHome()
    $ui.Status.Text = "Check these, then choose Set up. To change something, choose Back."
    $ui.TestBuild.Visibility = "Visible"
    $ui.Results.Visibility = "Collapsed"
}

function Get-SetupArguments {
    $list = @("-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", (Join-Path $project "Setup-Report.ps1"), "-Report", (Get-Report), "-SourcePath", (Get-SourcePath))
    if ((Get-Report) -ne "quality-assurance") { $list += "-Standards", ((Get-Standards) -join ",") }
    foreach ($name in $boxes.Keys) {
        $value = Get-BoxText $name
        # Pass the logos every time, so they are copied along if the source folder changes.
        if ($name -like "*Logo") { if ($value) { $list += "-$name", $value }; continue }
        # Pass only what changed, so starter text stays where a box was left blank.
        if ($name -eq "CollegeName" -or $value -ne $boxes[$name].original) { $list += "-$($boxes[$name].parameter)", $value }
    }
    $list += $(if ($ui.CreateFolders.IsChecked) { "-CreateFolders" } else { "-NoFolders" })
    return Join-Arguments $list
}

function Start-Setup {
    $ui.Status.Text = "Setting up..."
    $ui.TestBuild.Visibility = "Collapsed"
    $ui.Progress.Visibility = "Visible"
    Send-Announcement $ui.Status
    Start-Work $windows_powershell (Get-SetupArguments) {
        param ($code, $text)
        Save-Log "Setup" $text "Exit code $code"
        if ($code -ne 0) { Stop-Setup $false "Setup did not finish. The message below says why. Choose Back to change your answers."; return }
        if (!$ui.TestBuild.IsChecked) { Stop-Setup $true "Your report is set up."; return }
        $ui.Status.Text = "Your report is set up. Building it now, which can take a minute or two..."
        Send-Announcement $ui.Status
        Start-BatchFile "convert_and_render.bat" {
            param ($code, $text)
            Save-Log "Build" $text "Exit code $code"
            if ($code -eq 0) { Stop-Setup $true "Your report is set up, and it builds. Next, write the narratives in the source folder. To build the report again, run Build-Report.bat." }
            else { Stop-Setup $true "Your report is set up, but it did not build. The message below says why." }
            $ui.OpenReport.Visibility = $(if ($code -eq 0) { "Visible" } else { "Collapsed" })
        } $ui.Output
    } $ui.Output
}

function Stop-Setup {
    param ([bool]$ok, [string]$status)
    $ui.Progress.Visibility = "Collapsed"
    $ui.Status.Text = $status
    Send-Announcement $ui.Status
    $ui.OpenReport.Visibility = "Collapsed"
    if ($ok) {
        # Done. There is nothing to go back to.
        $ui.Results.Visibility = "Visible"
        $ui.Back.Visibility = $ui.Next.Visibility = "Collapsed"
        $ui.Close.Content = "Close"
        $null = $ui.Close.Focus()
    } else {
        $ui.Next.IsEnabled = $false   # until Back and Next show the summary again
    }
}

### What the buttons do

$ui.Next.Add_Click({
    if ($script:work) { return }
    $problem = Test-Page
    if ($problem) { Show-Message $problem; return }
    if ($script:current -eq "Finish") { Start-Setup; return }
    $list = Get-Pages
    Show-Page $list[[Array]::IndexOf($list, $script:current) + 1]
})
$ui.Back.Add_Click({
    if ($script:work) { return }
    $ui.Next.IsEnabled = $true
    $list = Get-Pages
    Show-Page $list[[Array]::IndexOf($list, $script:current) - 1]
})
$ui.Close.Add_Click({ $window.Close() })
$ui.CheckAgain.Add_Click({ Start-ComputerCheck })
$ui.Source.Add_TextChanged({ Show-Message ""; Update-SourceNote })
$ui.CollegeName.Add_TextChanged({ Show-Message "" })
foreach ($name in "Logo", "WebsiteLogo") {
    $ui[$name].Add_TextChanged({ Show-Message ""; Show-Logo $this.Name })
}
$ui.BrowseSource.Add_Click({
    $dialog = New-Object Windows.Forms.FolderBrowserDialog
    $dialog.Description = "Choose the source folder, or make a new one"
    $dialog.SelectedPath = Get-SourcePath
    if ($dialog.ShowDialog() -eq "OK") { $ui.Source.Text = $dialog.SelectedPath }
})
function Select-Logo {
    param ([string]$name, [string]$title)
    $dialog = New-Object Microsoft.Win32.OpenFileDialog
    $dialog.Title = $title
    $dialog.Filter = "Images (PNG, JPG, SVG)|*.png;*.jpg;*.jpeg;*.svg"
    if ($dialog.ShowDialog($window)) { $ui[$name].Text = $dialog.FileName }
}
$ui.BrowseLogo.Add_Click({ Select-Logo "Logo" "Choose a dark or full-color logo for the PDF" })
$ui.BrowseWebsiteLogo.Add_Click({ Select-Logo "WebsiteLogo" "Choose a white or light logo for the website" })
$ui.OpenSource.Add_Click({ Start-Process -FilePath "explorer.exe" -ArgumentList "`"$(Get-SourcePath)`"" })
$ui.OpenReport.Add_Click({ Start-Process -FilePath "explorer.exe" -ArgumentList "`"$(Join-Path $project 'Accreditation_Report')`"" })
### Start

# Preview the website's logo on the top bar's real color, which colleges change in custom.scss.
if ([IO.File]::ReadAllText((Join-Path $project "custom.scss")) -match '(?m)^\$custom1:\s*(#[0-9A-Fa-f]{6})\b') {
    $ui.WebsiteLogoBack.Background = (New-Object Windows.Media.BrushConverter).ConvertFromString($Matches[1])
}
Show-Logo "Logo"
Show-Logo "WebsiteLogo"

$ui.ReportIntro.Text = "This copy of the project builds one report at a time. You can move on to the next one later by running this again."
$start_report = "quality-assurance"
if ($existing -and !$outdated) {
    $start_report = $existing.report
    $ui.ReportIntro.Text = "This copy is set up for the $($existing.titles.report). Keep it selected to change its details, or choose the next report to move on."
}
$reports[$start_report].IsChecked = $true
Show-Page "Computer"
$window.Add_ContentRendered({ Start-ComputerCheck })
if (!$NoShow) { $null = $window.ShowDialog() }
