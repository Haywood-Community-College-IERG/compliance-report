<#
.SYNOPSIS
Test the computer check without installing anything. Run it in Windows PowerShell:
powershell -NoProfile -ExecutionPolicy Bypass -File tests\Test-Computer.ps1
#>
$ErrorActionPreference = "Stop"
$module = Import-Module (Join-Path $PSScriptRoot "..\setup\Computer.psm1") -Force -PassThru
$root = Join-Path ([IO.Path]::GetTempPath()) "computer-test-$([guid]::NewGuid())"
New-Item -ItemType Directory "$root\bin", "$root\saved" | Out-Null
$script:failed = 0
$path = $env:Path

function Check { param ([string]$what, [bool]$ok)
    if ($ok) { Write-Host "  pass  $what" -ForegroundColor Green } else { Write-Host "  FAIL  $what" -ForegroundColor Red; $script:failed++ }
}
function Get-Status { param ([string]$name) return Get-ComputerCheck | Where-Object { $_.name -eq $name } }

try {
    # Pretend computer: only the programs put in $root\bin, and a saved PATH of $root\saved.
    $env:Path = "$root\bin;$env:SystemRoot\System32"
    & $module { param($saved) $script:saved = $saved; function script:Get-SavedPath { $script:saved } } "$root\saved"
    & $module { param($root) foreach ($tool in $script:tools) { if ($tool.files) { $tool.files = @("$root\$($tool.name)") } } } $root

    Check "nothing is found on an empty computer" (!(Get-ComputerCheck | Where-Object { $_.status -ne "missing" }))
    Set-Content "$root\bin\quarto.bat" "@ECHO 1.9.38"
    Check "an old Quarto is too old" ((Get-Status "Quarto").status -eq "old")
    Set-Content "$root\bin\quarto.bat" "@ECHO 1.10.2"
    Check "Quarto 1.10 is new enough" ((Get-Status "Quarto").status -eq "ok")
    Set-Content "$root\bin\java.bat" '@ECHO openjdk version "21.0.13.1" 2026-11-17 LTS 1>&2'
    Check "Java's version is read" ((Get-Status "Java").version -eq "21.0.13.1")
    Set-Content "$root\saved\git.bat" "@ECHO git version 2.56.1.windows.2"
    $git = Get-Status "Git"
    Check "a program installed since this terminal opened is found, with a note" ($git.status -eq "ok" -and $git.new_terminal)
    Check "PATH does not repeat folders" ((Add-SavedPath "C:\a;$root\saved") -eq "C:\a;$root\saved")
    Check "PATH is put back" ($env:Path -eq "$root\bin;$env:SystemRoot\System32")

    Remove-Item "$root\bin\quarto.bat"
    # A stand-in for winget that writes down what it was asked and "installs" Quarto.
    Set-Content "$root\bin\winget.bat" "@ECHO %*>`"$root\asked.txt`"`r`n@ECHO @ECHO 1.11.9>`"$root\saved\quarto.bat`""
    Check "an install is confirmed by looking again" (Install-ComputerTool -Name "Quarto")
    Check "winget is asked for the right package" ((Get-Content "$root\asked.txt") -like "install --id Posit.Quarto --exact*")
    Set-Content "$root\bin\winget.bat" "@EXIT /b 1"
    Check "a failed install is reported" (!(Install-ComputerTool -Name "Google Chrome"))
    Set-Content "$root\bin\winget.bat" "@EXIT /b -1978335215"
    $said = Install-ComputerTool -Name "Google Chrome" 6>&1 | Out-String
    Check "an installer winget does not recognize is explained" ($said.Contains("winget has not caught up") -and $said.Contains("False"))
    Remove-Item "$root\bin\winget.bat"
    Check "no winget is not an error" (!(Install-ComputerTool -Name "Google Chrome"))
} finally {
    $env:Path = $path
    Remove-Item $root -Recurse -Force
}

Write-Host ""
if ($failed) { Write-Host "$failed failed" -ForegroundColor Red; exit 1 }
Write-Host "All passed" -ForegroundColor Green
