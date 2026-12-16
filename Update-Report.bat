@ECHO OFF
:: Update this copy of the project to the newest version, and bring report.json up to date.
:: With no options, this opens a window that shows what would change. With any option, it runs
:: in this terminal instead. Either way, nothing changes until you agree.
::     Update-Report.bat -Preview    only show what would change
::     Update-Report.bat -Details    list every file, then ask
::     Update-Report.bat -Yes        update without asking
::     Update-Report.bat -Undo       put back the files the last update changed

:: An update can replace this file while it is running, and -Undo can remove it. (GOTO) ends the
:: batch file before the rest of the line runs, so Windows does not look for it again.
:: Clearing PSModulePath keeps Windows' PowerShell from loading PowerShell 7's modules.
IF "%~1"=="" (
    ECHO Opening the update window. Keep this window open until you are done.
    (GOTO) 2>nul & SET "PSModulePath=" & powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0setup\Update-Report.ps1"
)
(GOTO) 2>nul & SET "PSModulePath=" & powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Update-Report.ps1" %*
