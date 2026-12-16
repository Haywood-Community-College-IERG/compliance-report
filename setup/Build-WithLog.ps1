# Build the report in this terminal and keep a log, as the build window does. Start it with
# convert_and_render_log.bat.
#
# This runs in the PowerShell that comes with Windows (5.1). Use only plain ASCII characters here.
param (
    # "trace" also logs how each piece of text was read, for finding a hard problem.
    [string]$Option
)

$ErrorActionPreference = "Stop"
$project = Split-Path $PSScriptRoot
Import-Module (Join-Path $PSScriptRoot "BuildLog.psm1") -Force
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$env:REPORT_TRACE = $(if ($Option -eq "trace") { "--trace" } else { "" })

$lines = New-Object Collections.Generic.List[string]
$code = $null
Push-Location $project
try {
    $ErrorActionPreference = "Continue"
    & cmd.exe /d /c ".\convert_and_render.bat 2>&1" | ForEach-Object { $lines.Add("$_"); Write-Host $_ }
    $code = $LASTEXITCODE
} finally {
    # This also runs when someone stops the build with Ctrl+C.
    Pop-Location
    $env:REPORT_TRACE = ""
    $text = ($lines -join "`n") -replace "\x1b\[[0-9;]*[A-Za-z]", ""
    $problems = Get-Problems $text
    $say = $(if ($null -eq $code) { "Stopped. The report was not finished." } else { (Get-BuildResult $code $text $problems).say })
    $summary = (@($say) + (Format-Problems $problems)) -join "`n"
    $log = Save-ProjectLog $project $(if ($Option -eq "trace") { "Build with trace" } else { "Build" }) $text $summary
    Write-Host ""
    Write-Host $summary
    Write-Host ""
    Write-Host "Log: $log"
}
exit $code
