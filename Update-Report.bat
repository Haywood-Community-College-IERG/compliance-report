@ECHO OFF
:: Update this copy of the project to the newest version, and bring report.json up to date.
:: Shows what would change and asks before changing anything.
::     Update-Report.bat -Preview    only show what would change
::     Update-Report.bat -Details    list every file, not just how many
::     Update-Report.bat -Undo       put back the files the last update changed

:: An update can replace this file while it is running, and -Undo can remove it. (GOTO) ends the
:: batch file before the rest of the line runs, so Windows does not look for it again.
:: Clearing PSModulePath keeps Windows' PowerShell from loading PowerShell 7's modules.
(GOTO) 2>nul & SET "PSModulePath=" & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Update-Report.ps1" %*
