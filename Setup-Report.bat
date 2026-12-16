@ECHO OFF
:: Set up this project for one step of reaffirmation: the Quality Assurance Report, the
:: Focused Report, or the Response Report. Run once after cloning, and again with
:: -Report focused or -Report response to move on. Writes report.json. Pass -Force to start over.

SETLOCAL
:: Clearing PSModulePath keeps Windows' PowerShell from loading PowerShell 7's modules.
SET "PSModulePath="
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Setup-Report.ps1" %*
