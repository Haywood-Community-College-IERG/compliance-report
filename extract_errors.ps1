#Requires -Version 5.1
# Pull the problems the accreditation filter reported out of a render log:
# missing evidence files, missing standards, and images without alt text.
#
#   .\render_log.bat website     (writes trace_website.log)
#   powershell -ExecutionPolicy Bypass -File .\extract_errors.ps1 trace_website.log
param (
    [string]$InputFileName = "trace_website.log"
)

if (!(Test-Path -Path $InputFileName -PathType Leaf)) {
    Write-Error "Log file not found: $InputFileName"
    exit 1
}

# Extract the TYPE from the input file name (trace_website.log -> website)
$Type = $InputFileName -replace '.*_(.*)\..*', '$1'
$OutputFileName = "extract_errors_$Type.txt"

# Warnings look like: (W) accreditation: Evidence file not found (Standard 1 - Board-Policy.pdf)
$pattern = '(?:\(W\)|WARN(?:ING)?:?)\s*(accreditation|pdfpages):\s*(.*)$'

$found = Get-Content $InputFileName -Encoding UTF8 | ForEach-Object {
    $m = [regex]::Match($_, $pattern)
    if ($m.Success) {
        $m.Groups[2].Value.Trim()
    }
} | Sort-Object -Unique

$found | Out-File $OutputFileName -Encoding utf8

Write-Output "Found $(@($found).Count) problems. Saved to $OutputFileName"
