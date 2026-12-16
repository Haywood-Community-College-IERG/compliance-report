# Open one of the project's windows. Start-Here.bat and the others run this with no terminal, so
# if a window cannot open, this says so in a message box.
#
# This runs in the PowerShell that comes with Windows (5.1). Use only plain ASCII characters here.
param ([Parameter(Mandatory)][string]$Name)
try { . (Join-Path $PSScriptRoot "$Name.ps1") }
catch {
    Add-Type -AssemblyName PresentationFramework
    $where = $_.InvocationInfo.PositionMessage -replace "(?s)\r?\n\s*\+.*", ""
    [void][Windows.MessageBox]::Show("Something went wrong:`n`n$($_.Exception.Message)`n`n$where", "Accreditation report", "OK", "Error")
    exit 1
}
