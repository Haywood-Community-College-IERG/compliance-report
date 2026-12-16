<#
.SYNOPSIS
Check that this computer has the programs the project needs, and offer to install the rest.

.DESCRIPTION
Run it with Check-Computer.bat. It asks before installing each program. The list of programs
is in setup/Computer.psm1.

This runs in the PowerShell that comes with Windows, because PowerShell 7 may be what is
missing. Use only plain ASCII characters here.

.EXAMPLE
Check-Computer.bat
Check-Computer.bat -NoInstall
#>
param (
    # Only check. Do not offer to install anything.
    [switch]$NoInstall,
    # Install this one program without asking. The setup window uses this.
    [string]$Install,
    # Write the results as JSON. The setup window reads this.
    [switch]$Json
)

$ErrorActionPreference = "Stop"
Import-Module (Join-Path $PSScriptRoot "setup\Computer.psm1") -Force

function Show-Website {
    # After an install did not work, offer the program's own download page.
    param ([string]$name, [string]$url)
    Write-Host ""
    Write-Host "$name was not installed. You can download it from $url" -ForegroundColor Yellow
    if ((Read-Host "Open that page now? (y/n)") -match "^\s*y") {
        Start-Process $url
        Write-Host "After you install it, check this computer again."
    }
}

if ($Json) {
    ConvertTo-Json -InputObject @(Get-ComputerCheck) -Compress
    exit 0
}
if ($Install) {
    Write-Host "Installing $Install. Answer any questions here."
    Write-Host ""
    if (Install-ComputerTool -Name $Install) { exit 0 }
    Show-Website $Install (Get-ComputerCheck | Where-Object { $_.name -eq $Install }).url
    exit 1
}

Write-Host "Checking this computer..."
Write-Host ""
$checks = @(Get-ComputerCheck)
foreach ($check in $checks) {
    $label = $check.name
    if ($check.version) { $label += " ($($check.version))" }
    $kind = "optional"
    if ($check.required) { $kind = "required" }
    switch ($check.status) {
        "ok"      { Write-Host "  ok       $label" -ForegroundColor Green }
        "old"     { Write-Host "  too old  $label ($kind, needs $($check.minimum) or later)" -ForegroundColor Yellow }
        "missing" { Write-Host "  missing  $label ($kind)" -ForegroundColor Yellow }
    }
    Write-Host "           $($check.why)"
}
Write-Host ""

$wanted = @($checks | Where-Object { $_.status -ne "ok" })
$installed = $false
if ($wanted -and !$NoInstall) {
    foreach ($check in $wanted) {
        $lacking = @($check.needs | Where-Object { $need = $_; $need -and ($checks | Where-Object { $_.name -eq $need }).status -ne "ok" })
        if ($lacking) {
            Write-Host "$($check.name) needs $($lacking -join ' and ') first. Skipping it."
            continue
        }
        if ((Read-Host "Install $($check.name)? (y/n)") -notmatch "^\s*y") { continue }
        if (Install-ComputerTool -Name $check.name) {
            $check.status = "ok"
            $installed = $true
            Write-Host "$($check.name) is installed." -ForegroundColor Green
        } else {
            Show-Website $check.name $check.url
        }
        Write-Host ""
    }
} elseif ($wanted) {
    foreach ($check in $wanted) { Write-Host "Get $($check.name) from $($check.url)" }
}

if ($installed -or ($checks | Where-Object { $_.new_terminal })) {
    Write-Host "Open a new terminal window before you build, so it can find the newly installed programs."
}
$blocking = @($checks | Where-Object { $_.required -and $_.status -ne "ok" })
if ($blocking) {
    Write-Host "This computer is not ready yet. It still needs $(($blocking | ForEach-Object { $_.name }) -join ' and ')."
    exit 1
}
if ($checks | Where-Object { $_.status -ne "ok" }) {
    Write-Host "This computer can build the reports. The missing programs are optional."
} else {
    Write-Host "This computer has everything."
}
exit 0
