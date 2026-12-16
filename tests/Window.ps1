# What the tests of the two windows share. Each test runs this file in its own scope.
# It needs $Pictures, the folder to save pictures in (or nothing).

$ErrorActionPreference = "Stop"
$repo = Split-Path $PSScriptRoot
Import-Module "$repo\setup\Common.psm1" -Force
$root = Join-Path ([IO.Path]::GetTempPath()) "window-test-$([guid]::NewGuid())"
$copy = "$root\project"
$failed = 0

function Check { param ([string]$what, [bool]$ok)
    if ($ok) { Write-Host "  pass  $what" -ForegroundColor Green } else { Write-Host "  FAIL  $what" -ForegroundColor Red; $script:failed++ }
}
function Wait-Window {
    # Let the window run for a moment.
    $frame = New-Object Windows.Threading.DispatcherFrame
    $null = $window.Dispatcher.BeginInvoke([Windows.Threading.DispatcherPriority]::Background, [Action]{ $frame.Continue = $false }.GetNewClosure())
    [Windows.Threading.Dispatcher]::PushFrame($frame)
    Start-Sleep -Milliseconds 50
}
function Wait-Work { param ([int]$seconds = 60)
    # Let the window run until it has finished what it is doing.
    $until = (Get-Date).AddSeconds($seconds)
    do { Wait-Window } while ($script:work -and (Get-Date) -lt $until)
    if ($script:work) { throw "Still working after $seconds seconds" }
}
function Press { param ([string]$name, [switch]$NoWait)
    $ui[$name].RaiseEvent((New-Object Windows.RoutedEventArgs([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
    if (!$NoWait) { Wait-Work 300 }
}
function Show-OffScreen {
    $window.WindowStartupLocation = "Manual"
    $window.Left = -20000
    $window.ShowInTaskbar = $false
    $window.ShowActivated = $false
    $window.Show()
    Wait-Window
}
function Save-Picture { param ([string]$name)
    if (!$Pictures) { return }
    Wait-Window
    $window.UpdateLayout()
    $content = $window.Content
    $image = New-Object Windows.Media.Imaging.RenderTargetBitmap([int]($content.ActualWidth * 1.5), [int]($content.ActualHeight * 1.5), 144, 144, [Windows.Media.PixelFormats]::Pbgra32)
    $back = New-Object Windows.Media.DrawingVisual
    $draw = $back.RenderOpen()
    $area = New-Object Windows.Rect(0, 0, $content.ActualWidth, $content.ActualHeight)
    $draw.DrawRectangle([Windows.Media.Brushes]::White, $null, $area)
    $brush = New-Object Windows.Media.VisualBrush($content)
    $brush.ViewboxUnits = "Absolute"
    $brush.Viewbox = $area
    $draw.DrawRectangle($brush, $null, $area)
    $draw.Close()
    $image.Render($back)
    $png = New-Object Windows.Media.Imaging.PngBitmapEncoder
    $png.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($image))
    $stream = [IO.File]::Create((Join-Path $Pictures "$name.png"))
    $png.Save($stream)
    $stream.Dispose()
}
function Copy-Project {
    # A copy of the project with the tracked and new files in this working folder.
    New-Item -ItemType Directory $copy | Out-Null
    if ($Pictures) { $script:Pictures = (New-Item -ItemType Directory -Force $Pictures).FullName }
    Push-Location $repo
    $files = git -c core.quotepath=off ls-files --cached --others --exclude-standard
    Pop-Location
    foreach ($file in $files | Where-Object { Test-Path -LiteralPath "$repo\$_" }) {
        New-Item -ItemType Directory -Force (Split-Path "$copy\$file") | Out-Null
        Copy-Item -LiteralPath "$repo\$file" "$copy\$file"
    }
}
function Complete-Tests {
    Write-Host ""
    if ($script:failed) { Write-Host "$($script:failed) failed" -ForegroundColor Red; exit 1 }
    Write-Host "All passed" -ForegroundColor Green
}
