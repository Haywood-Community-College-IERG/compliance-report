# What this project needs on the computer, shared by every way of checking it.
#   Get-ComputerCheck      look for each program (changes nothing)
#   Install-ComputerTool   install one of them
#
# This has to run in the PowerShell that comes with Windows (5.1), because PowerShell 7 may be
# what is missing. Use only plain ASCII characters here: 5.1 misreads others.

$ErrorActionPreference = "Stop"

$tools = @(
    @{ name = "PowerShell 7"; required = $true; command = "pwsh"; ask = 'pwsh -NoProfile -Command "$PSVersionTable.PSVersion.ToString()"'; minimum = "7.0"
       why = "Runs the project's scripts."; package = "Microsoft.PowerShell"
       url = "https://learn.microsoft.com/powershell/scripting/install/installing-powershell-on-windows" }
    @{ name = "Quarto"; required = $true; command = "quarto"; ask = "quarto --version"; minimum = "1.10"
       why = "Converts the Word documents and builds the website and PDF."; package = "Posit.Quarto"
       url = "https://quarto.org/docs/get-started/" }
    @{ name = "Java"; required = $false; command = "java"; ask = "java -version 2>&1"
       why = "Runs veraPDF."; package = "EclipseAdoptium.Temurin.21.JRE"
       url = "https://adoptium.net/" }
    @{ name = "veraPDF"; required = $false; files = @("$env:LOCALAPPDATA\quarto\verapdf\verapdf.bat"); needs = @("Quarto", "Java")
       why = "Checks that the PDF is accessible (PDF/UA-1)."; quarto = "verapdf"
       url = "https://quarto.org/docs/output-formats/pdf-basics.html" }
    @{ name = "Google Chrome"; required = $false
       files = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")
       why = "Checks that the website is accessible (Test-Accessibility.ps1)."; package = "Google.Chrome"
       url = "https://www.google.com/chrome/" }
    @{ name = "Git"; required = $false; command = "git"; ask = "git --version"
       why = "Lets Update-Report combine your changes to a file with a new version's."; package = "Git.Git"
       url = "https://git-scm.com/downloads/win" }
)

function Get-SavedPath {
    # The PATH a new terminal would get. This one may have been open since before an install.
    return (@("Machine", "User") | ForEach-Object { [Environment]::GetEnvironmentVariable("Path", $_) }) -join ";"
}

function Add-SavedPath {
    # A PATH with the saved folders it lacks. Repeating folders could make it too long for Windows.
    param ([string]$path)
    $folders = @($path -split ";" | Where-Object { $_ })
    foreach ($folder in (Get-SavedPath) -split ";") {
        $folder = [Environment]::ExpandEnvironmentVariables($folder)
        if ($folder -and $folders -notcontains $folder) { $folders += $folder }
    }
    return $folders -join ";"
}

function Test-Command {
    param ([string]$name)
    return [bool](Get-Command $name -CommandType Application -ErrorAction SilentlyContinue)
}

function Get-ComputerCheck {
    # One object for each program. status is ok, old, or missing.
    $here = $env:Path
    try {
        foreach ($tool in $tools) {
            $env:Path = $here
            $found = $false
            $new_terminal = $false
            $version = $null
            if ($tool.command) {
                $found = Test-Command $tool.command
                if (!$found) {
                    $env:Path = Add-SavedPath $here
                    $found = $new_terminal = Test-Command $tool.command
                }
                if ($found) {
                    $answer = (& cmd.exe /d /c $tool.ask) -join " "
                    if ($answer -match "\d+(\.\d+)+") { $version = $Matches[0] }
                }
            } else {
                $found = [bool]($tool.files | Where-Object { Test-Path -LiteralPath $_ })
            }
            $status = "missing"
            if ($found) { $status = "ok" }
            if ($found -and $tool.minimum -and (!$version -or [version]$version -lt [version]$tool.minimum)) { $status = "old" }
            [pscustomobject]@{
                name = $tool.name; required = $tool.required; status = $status; version = $version; minimum = $tool.minimum
                why = $tool.why; url = $tool.url; needs = $tool.needs; new_terminal = $new_terminal
            }
        }
    } finally { $env:Path = $here }
}

function Install-ComputerTool {
    # Returns $true when the program is there afterward. winget and Quarto show their own progress
    # and ask for any permission or license agreement themselves.
    param ([Parameter(Mandatory)][string]$Name)
    $tool = $tools | Where-Object { $_.name -eq $Name }
    $here = $env:Path
    try {
        $env:Path = Add-SavedPath $here
        if ($tool.quarto) {
            & quarto install $tool.quarto | Out-Host
        } elseif (Test-Command "winget") {
            & winget install --id $tool.package --exact --source winget | Out-Host
            if ($LASTEXITCODE -eq -1978335215) {
                # The file is not the one winget has on record. Never skip that check.
                Write-Host ""
                Write-Host "winget stopped because the installer is not the one it has on record. That usually means"
                Write-Host "$Name came out with a new version and winget has not caught up. Use its own website instead."
            }
        } else {
            Write-Host "Windows' installer (winget) is not on this computer. Download $Name from $($tool.url)"
        }
    } finally { $env:Path = $here }
    return (Get-ComputerCheck | Where-Object { $_.name -eq $Name }).status -eq "ok"
}

Export-ModuleMember -Function Get-ComputerCheck, Install-ComputerTool, Add-SavedPath
