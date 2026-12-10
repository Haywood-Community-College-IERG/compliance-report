@ECHO OFF
:: Set up this project for one step of reaffirmation: the Quality Assurance Report, the
:: Focused Report, or the Response Report. Run once after cloning, and again with
:: -Report focused or -Report response to move on. Writes report.json. Pass -Force to start over.

where pwsh.exe >nul 2>&1
IF %errorlevel% neq 0 (
    ECHO pwsh.exe not found. Please ensure PowerShell 7 is installed and available in the PATH.
    ECHO Go to https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell-on-windows to download.
    EXIT /b 1
)

pwsh -NoProfile -File "%~dp0Setup-Report.ps1" %*
