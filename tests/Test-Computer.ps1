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

    Remove-Item "$root\saved\git.bat"
    # A stand-in for winget that writes down what it was asked and "installs" Git.
    Set-Content "$root\bin\winget.bat" "@ECHO %*>`"$root\asked.txt`"`r`n@ECHO @ECHO git version 2.56.1>`"$root\saved\git.bat`""
    Check "an install is confirmed by looking again" (Install-ComputerTool -Name "Git")
    Check "winget is asked for the right package" ((Get-Content "$root\asked.txt") -like "install --id Git.Git --exact*--scope user*")
    Remove-Item "$root\saved\git.bat"
    Set-Content "$root\bin\winget.bat" "@EXIT /b 1"
    Check "a failed install is reported" (!(Install-ComputerTool -Name "Git"))
    Set-Content "$root\bin\winget.bat" "@EXIT /b -1978335215"
    $said = Install-ComputerTool -Name "Git" 6>&1 | Out-String
    Check "an installer winget does not recognize is explained" ($said.Contains("winget has not caught up") -and $said.Contains("False"))
    Remove-Item "$root\bin\winget.bat"
    Check "no winget is not an error" (!(Install-ComputerTool -Name "Git"))

    # The saved PATH, in a stand-in place in the registry.
    $place = "Software\ReportToolsTest-$PID"
    $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($place)
    $key.SetValue("Path", "%USERPROFILE%\bin;C:\Mine;", "ExpandString")
    & $module { param($place) $script:path_key = $place; Add-UserPath "C:\New\bin"; Add-UserPath "C:\New\bin" } $place
    $saved = $key.GetValue("Path", "", "DoNotExpandEnvironmentNames")
    $kind = $key.GetValueKind("Path")
    $key.Dispose()
    [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKey($place)
    Check "the saved PATH gets the folder once, and the rest stays the same" ($saved -eq "%USERPROFILE%\bin;C:\Mine;C:\New\bin" -and $kind -eq "ExpandString")

    # Downloads, from a stand-in for the maker's website and into a stand-in Programs folder.
    New-Item -ItemType Directory "$root\zip\jdk-21-jre\bin", "$root\Programs" | Out-Null
    Set-Content "$root\zip\jdk-21-jre\bin\java.exe" "x"
    # With forward slashes in its names, as real ones have.
    $zip = [IO.Compression.ZipFile]::Open("$root\java.zip", "Create")
    $long = "jdk-21-jre/lib/" + ("long folder name/" * 14) + "file.txt"
    foreach ($name in "jdk-21-jre/bin/java.exe", $long) { $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, "$root\zip\jdk-21-jre\bin\java.exe", $name) }
    $zip.Dispose()
    & $module {
        param($root)
        $script:programs = "$root\Programs"
        $script:fake = @{ url = "https://example.invalid/java.zip"; sha256 = (Get-FileHash "$root\java.zip").Hash }
        function script:Find-Download { return $script:fake }
        function script:Add-UserPath { param($folder) $script:added = $folder; Set-Content "$($script:saved)\java.bat" '@ECHO openjdk version "21.0.1" 1>&2' }
        function script:curl.exe { Copy-Item "$(Split-Path $script:programs)\java.zip" $args[[Array]::IndexOf($args, "--output") + 1]; $global:LASTEXITCODE = 0 }
    } $root
    Remove-Item "$root\bin\java.bat"
    Check "a download is installed for this person" ((Install-ComputerTool -Name "Java") -and (Test-Path "$root\Programs\Java\bin\java.exe") -and (& $module { $script:added }) -eq "$root\Programs\Java\bin")
    Check "nothing is left behind" (@(Get-ChildItem "$root\Programs").Count -eq 1)
    & $module { $script:fake.sha256 = "0" * 64 }
    $said = Install-ComputerTool -Name "Java" 6>&1 | Out-String
    Check "a download that does not match its checksum is not used" ($said.Contains("not the file its maker published") -and $said.Contains("False") -and (Test-Path "$root\Programs\Java\bin\java.exe"))
} finally {
    $env:Path = $path
    & cmd.exe /d /c rmdir /s /q "\\?\$root"
}

Write-Host ""
if ($failed) { Write-Host "$failed failed" -ForegroundColor Red; exit 1 }
Write-Host "All passed" -ForegroundColor Green
