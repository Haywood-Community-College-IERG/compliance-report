@ECHO OFF
:: Update this copy of the project to the newest version, and bring report.json up to date.
:: Shows what would change and asks before changing anything.
::     Update-Report.bat -Preview    only show what would change
::     Update-Report.bat -Details    list every file, not just how many
::     Update-Report.bat -Undo       put back the files the last update changed

where pwsh.exe >nul 2>&1
IF %errorlevel% neq 0 (
    ECHO pwsh.exe not found. Please ensure PowerShell 7 is installed and available in the PATH.
    ECHO Go to https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell-on-windows to download.
    EXIT /b 1
)

:: Keep this on one line: the update can replace this file while it is running.
pwsh -NoProfile -File "%~dp0Update-Report.ps1" %* & EXIT /b
