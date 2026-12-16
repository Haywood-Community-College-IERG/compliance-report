#Requires -Version 5.1
<#
.SYNOPSIS
Check every page of the website for WCAG 2.1 AA problems with axe-core.

.DESCRIPTION
1. Renders the website with the a11y profile into _a11y (the published _site is not touched).
   Each page then runs axe-core and writes its findings into the page.
2. Serves _a11y on a local web address (browsers will not run the check from file:// pages).
3. Opens each page in headless Chrome (or Edge), reads the findings, and writes
   accessibility-report.txt.

The PDF is checked separately: rendering the pdf profile validates it against PDF/UA-1
and stops with an error if it fails.

.EXAMPLE
Test-Accessibility.bat
Test-Accessibility.bat -SkipRender     # check the last _a11y render again
#>
param (
    [string]$OutputDir = "_a11y",
    [string]$ReportFile = "accessibility-report.txt",
    [int]$Port = 8765,
    [switch]$SkipRender
)

$ErrorActionPreference = "Stop"
Import-Module (Join-Path $PSScriptRoot "setup\Common.psm1") -Force
$console_encoding = [Console]::OutputEncoding
[Console]::OutputEncoding = [Text.Encoding]::UTF8   # what Chrome writes
[Environment]::CurrentDirectory = (Get-Location -PSProvider FileSystem).ProviderPath

$browser = @(
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
    "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1

if (!$browser) {
    Stop-Script "Google Chrome (or Microsoft Edge) is needed to run the checks."
}
if ($browser -like "*msedge.exe") {
    Write-Warning "Using Edge. If no results come back, install Google Chrome; Edge's headless mode may not return pages."
}

if (!$SkipRender) {
    Write-Host "Rendering the website with accessibility checks into $OutputDir"
    & quarto render --profile "website,a11y" --no-cache --output-dir $OutputDir
    if ($LASTEXITCODE -ne 0) {
        Stop-Script "quarto render failed"
    }
}

$root = (Resolve-Path $OutputDir).ProviderPath
$pages = Get-ChildItem -Path $root -Recurse -Filter *.html |
    Where-Object { $_.FullName -notlike "*\site_libs\*" }

# A small static web server, run in the background for the length of the check.
$server = Start-Job -ArgumentList $root, $Port -ScriptBlock {
    param($root, $port)
    $types = @{ ".html" = "text/html"; ".js" = "text/javascript"; ".css" = "text/css";
                ".json" = "application/json"; ".svg" = "image/svg+xml"; ".png" = "image/png";
                ".jpg" = "image/jpeg"; ".jpeg" = "image/jpeg"; ".woff2" = "font/woff2"; ".pdf" = "application/pdf" }
    $listener = [System.Net.HttpListener]::new()
    $listener.Prefixes.Add("http://127.0.0.1:$port/")
    $listener.Start()
    try {
        while ($listener.IsListening) {
            $ctx = $listener.GetContext()
            $rel = [Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath.TrimStart("/"))
            if ($rel -eq "__stop") {
                $ctx.Response.Close()
                break
            }
            $path = Join-Path $root $rel
            if (Test-Path $path -PathType Container) { $path = Join-Path $path "index.html" }
            if (Test-Path $path -PathType Leaf) {
                $bytes = [IO.File]::ReadAllBytes($path)
                $ext = [IO.Path]::GetExtension($path).ToLower()
                $ctx.Response.ContentType = $(if ($types[$ext]) { $types[$ext] } else { "application/octet-stream" })
                $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
            } else {
                $ctx.Response.StatusCode = 404
            }
            $ctx.Response.Close()
        }
    } finally {
        $listener.Stop()
    }
}

$profile_dir = Join-Path ([IO.Path]::GetTempPath()) "quarto-a11y-browser"
$results = [System.Collections.Generic.List[string]]::new()
$problem_pages = 0

try {
    # Wait for the web server to start.
    $ready = $false
    foreach ($try in 1..60) {
        try { [void](Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:$Port/" -TimeoutSec 5); $ready = $true; break }
        catch { Start-Sleep -Milliseconds 500 }
    }
    if (!$ready) { throw "The web server for the check did not start. Try another port, such as -Port 8799." }
    $ErrorActionPreference = "Continue"   # Chrome's own warnings must not stop the check
    foreach ($page in $pages) {
        $rel = (Get-RelativePath $root $page.FullName).Replace("\", "/")
        $url = "http://127.0.0.1:$Port/$rel"

        $dom = & $browser --headless=new --disable-gpu --no-first-run --user-data-dir="$profile_dir" `
            --virtual-time-budget=30000 --dump-dom $url 2>$null | Out-String

        if ($dom -notmatch "quarto-axe-report") {
            $results.Add("$rel`n  Could not read the axe report (the page may not have finished loading).")
            $problem_pages++
            continue
        }
        if ($dom -match "quarto-axe-no-violations") {
            Write-Host "OK    $rel"
            continue
        }

        $problem_pages++
        Write-Host "ISSUE $rel"
        $results.Add($rel)
        # Each violation has a description, a help line, and the elements it applies to.
        $parts = $dom -split 'class="quarto-axe-violation-description"'
        foreach ($part in $parts | Select-Object -Skip 1) {
            $desc = [regex]::Match($part, '^>([^<]*)').Groups[1].Value
            $help = [regex]::Match($part, 'quarto-axe-violation-help"[^>]*>(.*?)</div>', "Singleline").Groups[1].Value -replace "<[^>]+>", ""
            $targets = [regex]::Matches($part, 'quarto-axe-violation-target"[^>]*>([^<]*)<') | ForEach-Object { $_.Groups[1].Value }
            $results.Add("  - " + [System.Net.WebUtility]::HtmlDecode($desc))
            if ($help) { $results.Add("    " + [System.Net.WebUtility]::HtmlDecode($help.Trim())) }
            foreach ($t in $targets | Select-Object -First 5) {
                $results.Add("    at " + [System.Net.WebUtility]::HtmlDecode($t))
            }
        }
    }
} finally {
    [Console]::OutputEncoding = $console_encoding
    # Ask the server to stop (it is waiting for a request, so Stop-Job alone would hang).
    try { Invoke-WebRequest -UseBasicParsing "http://127.0.0.1:$Port/__stop" -TimeoutSec 5 | Out-Null } catch { }
    Wait-Job $server -Timeout 10 | Out-Null
    Remove-Job $server -Force | Out-Null
}

$summary = "Checked $($pages.Count) pages against WCAG 2.1 AA: $problem_pages with problems."
$results.Insert(0, $summary)
$results.Insert(1, "")
Write-Text $ReportFile (($results -join [Environment]::NewLine) + [Environment]::NewLine)
Write-Host ""
Write-Host $summary
Write-Host "Details: $ReportFile"
if ($problem_pages -gt 0) { exit 1 }
