# The setup window. Start it with Install-Report.bat.
#
# The window only collects answers. Check-Computer.ps1 checks and installs programs,
# Setup-Report.ps1 sets up the report, and convert_and_render.bat builds it, so the window and
# the command line always do the same thing. The layout is in Install-Report.xaml.
#
# This runs in the PowerShell that comes with Windows (5.1). Use only plain ASCII characters here.
param (
    # Make the window but do not show it. The tests use this.
    [switch]$NoShow
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
$project = Split-Path $PSScriptRoot
Import-Module (Join-Path $PSScriptRoot "Computer.psm1") -Force

$layout = [IO.File]::ReadAllText((Join-Path $PSScriptRoot "Install-Report.xaml"))
$window = [Windows.Markup.XamlReader]::Parse($layout)
$ui = @{}
foreach ($match in [regex]::Matches($layout, 'x:Name="(\w+)"')) { $ui[$match.Groups[1].Value] = $window.FindName($match.Groups[1].Value) }

if ([Windows.SystemParameters]::HighContrast) {
    $ui.Header.Background = [Windows.SystemColors]::WindowBrush
    $ui.HeaderText.Foreground = [Windows.SystemColors]::WindowTextBrush
    $ui.Message.Foreground = [Windows.SystemColors]::WindowTextBrush
}

### What this copy already has

function Read-JsonFile {
    param ([string]$path)
    if (!(Test-Path -LiteralPath $path)) { return $null }
    return [IO.File]::ReadAllText($path) | ConvertFrom-Json
}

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

function Show-Message {
    # Also has a screen reader say it.
    param ([string]$text)
    $ui.Message.Text = $text
    if ($text) { Send-Announcement $ui.Message }
}

function Send-Announcement {
    param ($element)
    $peer = [Windows.Automation.Peers.UIElementAutomationPeer]::CreatePeerForElement($element)
    if ($peer) { try { $peer.RaiseAutomationEvent("LiveRegionChanged") } catch { } }   # needs a recent .NET
}

function Join-Arguments {
    # Quote each argument the way Windows programs expect.
    param ([string[]]$list)
    return ($list | ForEach-Object { '"' + (($_ -replace '(\\*)"', '$1$1\"') -replace '(\\+)$', '$1$1') + '"' }) -join " "
}

$work = $null

function Start-Work {
    # Run a program without freezing the window. Its output is shown in $show (if given), and
    # $done runs at the end with the exit code and everything the program wrote.
    param ([string]$program, [string]$arguments, [scriptblock]$done, $show, [switch]$OwnWindow)
    # Programs installed after this window opened are on the saved PATH.
    $env:Path = Add-SavedPath $script:start_path
    $options = @{ FilePath = $program; ArgumentList = $arguments; WorkingDirectory = $project; PassThru = $true }
    $script:work = @{ done = $done; show = $show; shown = 0; files = @() }
    if (!$OwnWindow) {
        $script:work.files = @([IO.Path]::GetTempFileName(), [IO.Path]::GetTempFileName())
        $options += @{ RedirectStandardOutput = $script:work.files[0]; RedirectStandardError = $script:work.files[1]; WindowStyle = "Hidden" }
    }
    $script:work.process = Start-Process @options
    $null = $script:work.process.Handle   # without this, the exit code is lost
    $ui.Back.IsEnabled = $ui.Next.IsEnabled = $false
    $timer.Start()
}

function Read-Work {
    $text = ""
    foreach ($file in $script:work.files) {
        $stream = [IO.File]::Open($file, "Open", "Read", "ReadWrite")
        $text += (New-Object IO.StreamReader($stream, [Text.Encoding]::UTF8)).ReadToEnd()
        $stream.Dispose()
    }
    return $text -replace "\x1b\[[0-9;]*[A-Za-z]", ""
}

$start_path = $env:Path
$env:NO_COLOR = "1"
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(250)
$timer.Add_Tick({
    $ended = $script:work.process.HasExited
    $text = Read-Work
    if ($script:work.show -and $text.Length -ne $script:work.shown) {
        $script:work.show.Text = $text
        $script:work.show.ScrollToEnd()
        $script:work.shown = $text.Length
    }
    if (!$ended) { return }
    $timer.Stop()
    $finished = $script:work
    $script:work = $null
    $finished.files | ForEach-Object { Remove-Item -LiteralPath $_ -ErrorAction SilentlyContinue }
    $ui.Back.IsEnabled = $ui.Next.IsEnabled = $true
    & $finished.done $finished.process.ExitCode $text
})

### Computer page

$check_script = Join-Path $project "Check-Computer.ps1"
$windows_powershell = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$tools = @()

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
    if ($tool.status -ne "ok") {
        $button = New-Object Windows.Controls.Button
        $button.Content = "Install"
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

function Install-Tool {
    param ([string]$name)
    if ($script:work) { return }
    $tool = $script:tools | Where-Object { $_.name -eq $name }
    $lacking = @($tool.needs | Where-Object { $need = $_; $need -and ($script:tools | Where-Object { $_.name -eq $need }).status -ne "ok" })
    if ($lacking) { Show-Message "$name needs $($lacking -join ' and ') first."; return }
    Show-Message ""
    $ui.CheckAgain.IsEnabled = $false
    # In its own window, so you can see the installer and answer its questions.
    Start-Work $windows_powershell "-NoProfile -ExecutionPolicy Bypass -File $(Join-Arguments $check_script) -Install $(Join-Arguments $name)" {
        param ($code)
        Start-ComputerCheck
        if ($code -ne 0) { Show-Message "$name was not installed. If you install it from its website, choose Check again." }
    }.GetNewClosure() -OwnWindow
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

function Get-Brightness {
    # How bright a color looks, from 0 (black) to 1 (white), as WCAG measures it.
    param ([double]$red, [double]$green, [double]$blue)
    $parts = foreach ($part in $red, $green, $blue) {
        $part = $part / 255
        if ($part -le 0.03928) { $part / 12.92 } else { [Math]::Pow(($part + 0.055) / 1.055, 2.4) }
    }
    return 0.2126 * $parts[0] + 0.7152 * $parts[1] + 0.0722 * $parts[2]
}

function Test-LogoVisible {
    # Whether enough of a logo stands out from the color behind it.
    param ([string]$path, $color)
    $small = New-Object Windows.Media.Imaging.BitmapImage
    $small.BeginInit()
    $small.CacheOption = "OnLoad"
    $small.DecodePixelWidth = 80
    $small.UriSource = New-Object Uri($path)
    $small.EndInit()
    $pixels = New-Object Windows.Media.Imaging.FormatConvertedBitmap($small, [Windows.Media.PixelFormats]::Bgra32, $null, 0)
    $bytes = New-Object byte[] ($pixels.PixelWidth * $pixels.PixelHeight * 4)
    $pixels.CopyPixels($bytes, $pixels.PixelWidth * 4, 0)
    $behind = Get-Brightness $color.R $color.G $color.B
    $solid = $seen = 0
    for ($i = 0; $i -lt $bytes.Length; $i += 4) {
        if ($bytes[$i + 3] -lt 128) { continue }   # see-through
        $solid++
        $front = Get-Brightness $bytes[$i + 2] $bytes[$i + 1] $bytes[$i]
        $contrast = ([Math]::Max($front, $behind) + 0.05) / ([Math]::Min($front, $behind) + 0.05)
        if ($contrast -ge 2) { $seen++ }
    }
    return $solid -gt 0 -and $seen / $solid -ge 0.1
}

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
    $names = [ordered]@{ CollegeName = "College"; Address = "Address"; CityStateZip = "City, state, ZIP"; Website = "Website"; ContactName = "Contact"; ContactTitle = "Contact's title"; ContactPhone = "Contact's phone"; ReportDate = "Report date"; Logo = "Logo for the PDF"; WebsiteLogo = "Logo for the website" }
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
        if ($code -ne 0) { Stop-Setup $false "Setup did not finish. The message below says why. Choose Back to change your answers."; return }
        if (!$ui.TestBuild.IsChecked) { Stop-Setup $true "Your report is set up."; return }
        $ui.Status.Text = "Your report is set up. Building it now, which can take a minute or two..."
        Send-Announcement $ui.Status
        Start-Work "cmd.exe" "/d /s /c `"`"$(Join-Path $project 'convert_and_render.bat')`"`"" {
            param ($code, $text)
            if ($code -eq 0) { Stop-Setup $true "Your report is set up, and it builds. Next, write the narratives in the source folder." }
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
$window.Add_Closing({
    if (!$script:work) { return }
    $answer = [Windows.MessageBox]::Show($window, "Setup is still working. Stop it and close?", $window.Title, "YesNo", "Warning", "No")
    if ($answer -ne "Yes") { $_.Cancel = $true; return }
    $timer.Stop()
    if ($script:work -and !$script:work.process.HasExited) { & taskkill.exe /T /F /PID $script:work.process.Id | Out-Null }
})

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
