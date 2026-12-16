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

:: An update can replace this file while it is running, and -Undo can remove it. (GOTO) ends the
:: batch file before the rest of the line runs, so Windows does not look for it again.
(GOTO) 2>nul & pwsh -NoProfile -File "%~dp0Update-Report.ps1" %*
