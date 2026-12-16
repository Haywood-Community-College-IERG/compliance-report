# What the project's windows share. Each window's script sets these, then runs this file in its
# own scope (". Window.ps1"):
#   $layout_file    the window's layout, such as "Install-Report.xaml"
#   $busy_question  what to ask when someone closes the window while it is working
# and, after it, $busy_buttons: the names of the buttons to turn off while it is working.
#
# This runs in the PowerShell that comes with Windows (5.1). Use only plain ASCII characters here.

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms
$project = Split-Path $PSScriptRoot
Import-Module (Join-Path $PSScriptRoot "Computer.psm1") -Force
$windows_powershell = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"

$layout = [IO.File]::ReadAllText((Join-Path $PSScriptRoot $layout_file))
$window = [Windows.Markup.XamlReader]::Parse($layout)
$ui = @{}
foreach ($match in [regex]::Matches($layout, 'x:Name="(\w+)"')) { $ui[$match.Groups[1].Value] = $window.FindName($match.Groups[1].Value) }

if ([Windows.SystemParameters]::HighContrast) {
    $ui.Header.Background = [Windows.SystemColors]::WindowBrush
    $ui.HeaderText.Foreground = [Windows.SystemColors]::WindowTextBrush
    $ui.Message.Foreground = [Windows.SystemColors]::WindowTextBrush
}

function Read-JsonFile {
    param ([string]$path)
    if (!(Test-Path -LiteralPath $path)) { return $null }
    return [IO.File]::ReadAllText($path) | ConvertFrom-Json
}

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

### Logs

function Save-Log {
    # Keep what a build or install wrote, in _logs, named with the date and time. Keeps the newest 30.
    param ([string]$name, [string]$text, [string]$summary)
    try {
        $folder = Join-Path $project "_logs"
        $null = New-Item -ItemType Directory -Force -Path $folder
        $time = Get-Date
        $file = Join-Path $folder "$($time.ToString('yyyy-MM-dd HHmmss')) $name.txt"
        $line = [Environment]::NewLine
        $top = "$name, $($time.ToString('yyyy-MM-dd h:mm:ss tt'))$line$(($summary -split '\r?\n') -join $line)$line$('-' * 70)$line"
        [IO.File]::WriteAllText($file, $top + ($text -replace "\r?\n", $line), (New-Object Text.UTF8Encoding($true)))
        Get-ChildItem -LiteralPath $folder -Filter *.txt | Sort-Object Name -Descending | Select-Object -Skip 30 | Remove-Item -Force
    } catch { }   # a log is not worth stopping for
}

### Opening another of the windows

function Open-ProjectWindow {
    # "Build-Report", for example. Returns $false, and says so, when it is missing.
    param ([string]$name)
    if (!(Test-Path -LiteralPath (Join-Path $PSScriptRoot "$name.ps1"))) {
        Show-Message "$name is missing. Update this project to put it back."
        return $false
    }
    $list = @("--headless", "powershell.exe", "-NoProfile", "-STA", "-ExecutionPolicy", "Bypass", "-File", (Join-Path $PSScriptRoot "Open-Window.ps1"), $name)
    Start-Process -FilePath "conhost.exe" -ArgumentList (Join-Arguments $list) -WorkingDirectory $project
    return $true
}

### Colors

function Get-Brightness {
    # How bright a color looks, from 0 (black) to 1 (white), as WCAG measures it.
    param ([double]$red, [double]$green, [double]$blue)
    $parts = foreach ($part in $red, $green, $blue) {
        $part = $part / 255
        if ($part -le 0.03928) { $part / 12.92 } else { [Math]::Pow(($part + 0.055) / 1.055, 2.4) }
    }
    return 0.2126 * $parts[0] + 0.7152 * $parts[1] + 0.0722 * $parts[2]
}

function Get-Ratio {
    # The contrast of two brightnesses, from 1 (the same) to 21 (black on white).
    param ([double]$one, [double]$two)
    return ([Math]::Max($one, $two) + 0.05) / ([Math]::Min($one, $two) + 0.05)
}

function Get-Contrast {
    # The contrast of two colors, such as "#7030A0". Text needs 4.5 or more (WCAG 2.1 AA).
    param ([Windows.Media.Color]$one, [Windows.Media.Color]$two)
    return Get-Ratio (Get-Brightness $one.R $one.G $one.B) (Get-Brightness $two.R $two.G $two.B)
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
        if ((Get-Ratio (Get-Brightness $bytes[$i + 2] $bytes[$i + 1] $bytes[$i]) $behind) -ge 2) { $seen++ }
    }
    return $solid -gt 0 -and $seen / $solid -ge 0.1
}

### Running a program without freezing the window

$work = $null
$busy_buttons = @()

function Start-Work {
    # The program's output is shown in $show (if given), $progress (if given) runs with all of
    # the output so far each time there is more, and $done runs at the end with the exit code
    # and the output.
    param ([string]$program, [string]$arguments, [scriptblock]$done, $show, [scriptblock]$progress, [switch]$OwnWindow)
    # Programs installed after this window opened are on the saved PATH.
    $env:Path = Add-SavedPath $script:start_path
    $options = @{ FilePath = $program; ArgumentList = $arguments; WorkingDirectory = $project; PassThru = $true }
    $script:work = @{ done = $done; show = $show; progress = $progress; shown = 0; files = @() }
    if (!$OwnWindow) {
        $script:work.files = @([IO.Path]::GetTempFileName(), [IO.Path]::GetTempFileName())
        $options += @{ RedirectStandardOutput = $script:work.files[0]; RedirectStandardError = $script:work.files[1]; WindowStyle = "Hidden" }
    }
    $script:work.process = Start-Process @options
    $null = $script:work.process.Handle   # without this, the exit code is lost
    foreach ($name in $script:busy_buttons) { $ui[$name].IsEnabled = $false }
    $timer.Start()
}

function Start-BatchFile {
    # Run one of the project's batch files. Errors and other output stay in order.
    param ([string]$name, [scriptblock]$done, $show, [scriptblock]$progress)
    Start-Work "cmd.exe" "/d /s /c `"`"$(Join-Path $project $name)`" 2>&1`"" $done $show $progress
}

function Stop-Work {
    # Stop the program that Start-Work started, and everything it started.
    if (!$script:work -or $script:work.process.HasExited) { return }
    & taskkill.exe /T /F /PID $script:work.process.Id | Out-Null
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
    if ($text.Length -ne $script:work.shown) {
        $script:work.shown = $text.Length
        if ($script:work.show) {
            $script:work.show.Text = $text
            $script:work.show.ScrollToEnd()
        }
        if ($script:work.progress) { & $script:work.progress $text }
    }
    if (!$ended) { return }
    $timer.Stop()
    $ended_work = $script:work
    $script:work = $null
    $ended_work.files | ForEach-Object { Remove-Item -LiteralPath $_ -ErrorAction SilentlyContinue }
    foreach ($name in $script:busy_buttons) { $ui[$name].IsEnabled = $true }
    & $ended_work.done $ended_work.process.ExitCode $text
})

$window.Add_Closing({
    if (!$script:work) { return }
    $answer = [Windows.MessageBox]::Show($window, $busy_question, $window.Title, "YesNo", "Warning", "No")
    if ($answer -ne "Yes") { $_.Cancel = $true; return }
    $timer.Stop()
    Stop-Work
})
