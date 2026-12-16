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
