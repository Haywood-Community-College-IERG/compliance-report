@ECHO OFF
:: Check the website against WCAG 2.1 AA. See Test-Accessibility.ps1.
::     Test-Accessibility.bat -SkipRender    check the last render again

SETLOCAL
:: Clearing PSModulePath keeps Windows' PowerShell from loading PowerShell 7's modules.
SET "PSModulePath="
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Test-Accessibility.ps1" %*
EXIT /b %errorlevel%
