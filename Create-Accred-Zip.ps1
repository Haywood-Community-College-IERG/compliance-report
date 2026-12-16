#Requires -Version 5.1
param (
    [string]$SourcePath
)

$ErrorActionPreference = "Stop"
Import-Module (Join-Path $PSScriptRoot "setup\Common.psm1") -Force
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

# Use the name of the source folder as the zip file name
$source = (Resolve-Path -LiteralPath $SourcePath).ProviderPath.TrimEnd("\")
$zipFileName = "$(Split-Path -Path $source -Leaf).zip"

Write-Host "Creating zip file $zipFileName from $SourcePath"

# Compress-Archive in Windows' PowerShell puts backslashes in the names inside the zip file,
# which Macs do not read as folders, so add each file with forward slashes.
$zipFile = Join-Path (Get-Location -PSProvider FileSystem).ProviderPath $zipFileName
if (Test-Path -LiteralPath $zipFile) { Remove-Item -LiteralPath $zipFile -Force }
$root = Get-LongPath $source
$zip = [IO.Compression.ZipFile]::Open($zipFile, [IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($file in [IO.Directory]::GetFiles($root, "*", [IO.SearchOption]::AllDirectories)) {
        $name = $file.Substring($root.Length + 1).Replace("\", "/")
        [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $file, $name, [IO.Compression.CompressionLevel]::Fastest)
    }
} finally {
    $zip.Dispose()
}
