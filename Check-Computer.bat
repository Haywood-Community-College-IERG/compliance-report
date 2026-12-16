@ECHO OFF
:: Check that this computer has the programs the project needs, and offer to install the rest.
::     Check-Computer.bat -NoInstall    only check

SETLOCAL
:: This uses the PowerShell that comes with Windows, because PowerShell 7 may be missing.
:: Windows blocks scripts there by default; Bypass allows this one, this time only.
:: Clearing PSModulePath keeps it from loading PowerShell 7's modules.
SET "PSModulePath="
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Check-Computer.ps1" %*
EXIT /b %errorlevel%
