# What this project needs on the computer, shared by every way of checking it.
#   Get-ComputerCheck      look for each program (changes nothing)
#   Install-ComputerTool   install one of them
#
# This runs in the PowerShell that comes with Windows (5.1). Use only plain ASCII characters
# here: 5.1 misreads others.

$ErrorActionPreference = "Stop"

Import-Module (Join-Path $PSScriptRoot "Common.psm1") -Force
Add-Type -AssemblyName System.IO.Compression.FileSystem
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

# Everything installs for this person only, so it does not need an administrator. how is
#   download   the maker's Zip file, checked and put in this person's Programs folder
#   quarto     Quarto installs it
#   winget     Windows' installer, with --scope user
#   page       its own website, when there is no other way to install it for one person
$tools = @(
    @{ name = "Quarto"; required = $true; command = "quarto"; ask = "quarto --version"; minimum = "1.10"
       why = "Converts the Word documents and builds the website and PDF."; how = "download"; folder = "Quarto"; program = "quarto.exe"
       url = "https://quarto.org/docs/get-started/" }
    @{ name = "Java"; required = $false; command = "java"; ask = "java -version 2>&1"
       why = "Runs veraPDF."; how = "download"; folder = "Java"; program = "java.exe"
       url = "https://adoptium.net/" }
    @{ name = "veraPDF"; required = $false; files = @("$env:LOCALAPPDATA\quarto\verapdf\verapdf.bat"); needs = @("Quarto", "Java")
       why = "Checks that the PDF is accessible (PDF/UA-1)."; how = "quarto"
       url = "https://quarto.org/docs/output-formats/pdf-basics.html" }
    @{ name = "Google Chrome"; required = $false
       files = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe", "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe", "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")
       why = "Checks that the website is accessible."; how = "page"
       url = "https://www.google.com/chrome/" }
    @{ name = "Git"; required = $false; command = "git"; ask = "git --version"
       why = "Lets an update combine your changes to a file with a new version's."; how = "winget"; package = "Git.Git"
       url = "https://git-scm.com/downloads/win" }
)
$programs = Join-Path $env:LOCALAPPDATA "Programs"
$path_key = "Environment"   # in the registry, under this person's own settings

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
                why = $tool.why; url = $tool.url; how = $tool.how; needs = $tool.needs; new_terminal = $new_terminal
            }
        }
    } finally { $env:Path = $here }
}

function Find-Download {
    # The newest Zip file from a program's maker, and the checksum they publish for it.
    param ([string]$name)
    if ($name -eq "Quarto") {
        $release = Invoke-RestMethod "https://api.github.com/repos/quarto-dev/quarto-cli/releases/latest" -TimeoutSec 30
        $file = $release.assets | Where-Object { $_.name -match "^quarto-[\d.]+-win\.zip$" } | Select-Object -First 1
        return @{ url = $file.browser_download_url; sha256 = "$($file.digest)" -replace "^sha256:", "" }
    }
    $release = @(Invoke-RestMethod "https://api.adoptium.net/v3/assets/latest/21/hotspot?architecture=x64&image_type=jre&os=windows&vendor=eclipse" -TimeoutSec 30)[0]
    return @{ url = $release.binary.package.link; sha256 = $release.binary.package.checksum }
}

function Add-UserPath {
    # Add a folder to this person's saved PATH. Other entries, such as %USERPROFILE%\bin, stay
    # exactly as they are.
    param ([string]$folder)
    $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($script:path_key, $true)
    try {
        $path = "$($key.GetValue('Path', '', 'DoNotExpandEnvironmentNames'))"
        if (($path -split ";") -contains $folder) { return }
        $key.SetValue("Path", (@($path.TrimEnd(";"), $folder) | Where-Object { $_ }) -join ";", "ExpandString")
    } finally { $key.Dispose() }
    # Tell Windows, so new terminals see it. Removing a variable that is not there does that.
    [Environment]::SetEnvironmentVariable("REPORT_TOOLS_CHANGED", $null, "User")
}

function Expand-LongZip {
    # Unpack a Zip file that may have long paths in it, which Expand-Archive cannot.
    param ([string]$path, [string]$folder)
    $zip = [IO.Compression.ZipFile]::OpenRead($path)
    try {
        $made = @{}
        foreach ($entry in $zip.Entries | Where-Object { $_.Name }) {
            $name = $entry.FullName.Replace("/", "\")
            if ($name -match "(^|\\)\.\.(\\|$)|^\\|:") { throw "The download has a file that would go outside its folder." }
            $file = Get-LongPath (Join-Path $folder $name)
            $parent = $file.Substring(0, $file.LastIndexOf("\"))
            if (!$made[$parent]) { [void][IO.Directory]::CreateDirectory($parent); $made[$parent] = $true }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $file, $true)
        }
    } finally { $zip.Dispose() }
}

function Install-Download {
    param ($tool)
    $work = Join-Path $programs "$($tool.folder)-$([guid]::NewGuid().ToString('N').Substring(0, 8))"
    [void](New-Item -ItemType Directory -Force -Path $work)
    try {
        Write-Host "Finding the newest $($tool.name)..."
        $found = Find-Download $tool.name
        if ($found.url -notmatch "^https://" -or $found.sha256 -notmatch "^[0-9A-Fa-f]{64}$") { throw "Its website did not say where to get it." }
        Write-Host "Downloading $($found.url)"
        $zip = Join-Path $work "download.zip"
        & curl.exe --location --fail --silent --show-error --retry 2 --output $zip $found.url | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "It could not be downloaded." }
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $found.sha256) { throw "The download is not the file its maker published, so it was not used." }
        Write-Host "Unpacking it..."
        $unpacked = Join-Path $work "files"
        Expand-LongZip $zip $unpacked
        $program = Get-ChildItem -LiteralPath $unpacked -Recurse -Filter $tool.program | Where-Object { $_.Directory.Name -eq "bin" } | Select-Object -First 1
        if (!$program) { throw "The download does not have $($tool.program) in it." }
        $home_folder = $program.Directory.Parent.FullName
        # Put it in place of the one from before, if there is one.
        $folder = Join-Path $programs $tool.folder
        if (Test-Path -LiteralPath $folder) { Remove-Item -LiteralPath (Get-LongPath $folder) -Recurse -Force }
        [IO.Directory]::Move($home_folder, $folder)
        Add-UserPath (Join-Path $folder "bin")
        Write-Host "Installed in $folder"
    } finally { Remove-Item -LiteralPath (Get-LongPath $work) -Recurse -Force -ErrorAction SilentlyContinue }
}

function Install-ComputerTool {
    # Returns $true when the program is there afterward. When it is not, says why.
    param ([Parameter(Mandatory)][string]$Name)
    $tool = $tools | Where-Object { $_.name -eq $Name }
    $here = $env:Path
    try {
        $env:Path = Add-SavedPath $here
        switch ($tool.how) {
            "download" { Install-Download $tool }
            "quarto" { & quarto install $tool.name.ToLower() --no-prompt | Out-Host }
            "page" {
                Start-Process $tool.url
                Write-Host "$Name's website is open in your browser. If Windows asks for permission while it installs, choose No to install it for just you."
            }
            "winget" {
                if (!(Test-Command "winget")) { throw "Windows' installer (winget) is not on this computer." }
                & winget install --id $tool.package --exact --source winget --scope user | Out-Host
                if ($LASTEXITCODE -eq -1978335215) {
                    # The file is not the one winget has on record. Never skip that check.
                    throw "The installer is not the one winget has on record. That usually means $Name came out with a new version and winget has not caught up."
                }
            }
        }
    } catch {
        Write-Host "ERROR: $Name was not installed. $($_.Exception.Message)"
        return $false
    } finally { $env:Path = $here }
    $now = Get-ComputerCheck | Where-Object { $_.name -eq $Name }
    if ($now.status -eq "old") { Write-Host "ERROR: The new $Name is installed, but Windows still finds an older one that was installed for everyone. Remove that one in Settings > Apps, or ask your IT department to." }
    return $now.status -eq "ok"
}

Export-ModuleMember -Function Get-ComputerCheck, Install-ComputerTool, Add-SavedPath
