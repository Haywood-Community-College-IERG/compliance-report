@ECHO OFF
:: Convert the Word documents to Quarto Markdown.
:: Settings (source folder, naming, report type) come from report.json, which
:: Setup-Report.bat writes. Any ConvertFrom-Docx-To-Md.ps1 parameter added after
:: this command overrides report.json, for example:
::     ConvertFrom-Docx-To-Md.bat -debug

SETLOCAL

:: Check for the existence of pwsh.exe
where pwsh.exe >nul 2>&1
IF %errorlevel% neq 0 (
    ECHO pwsh.exe not found. Please ensure PowerShell 7 is installed and available in the PATH.
    ECHO Go to https://learn.microsoft.com/en-us/powershell/scripting/install/installing-powershell-on-windows to download.
    EXIT /b 1
)

:: Check for the existence of quarto.exe (its bundled pandoc is used for conversion)
where quarto.exe >nul 2>&1
IF %errorlevel% neq 0 (
    ECHO quarto.exe not found. Please ensure Quarto 1.10+ is installed and available in the PATH.
    ECHO Go to https://quarto.org/docs/get-started/ to download.
    EXIT /b 1
)

IF NOT EXIST "%~dp0report.json" (
    ECHO This project is not set up yet. Run Setup-Report.bat first.
    EXIT /b 1
)

ECHO Converting DOCX files to MD files...

pwsh -NoProfile -File "%~dp0ConvertFrom-Docx-To-Md.ps1" -config "%~dp0report.json" %*

ENDLOCAL
