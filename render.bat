@ECHO OFF

:: Check for the existence of quarto.exe
where quarto.exe >nul 2>&1
IF %errorlevel% neq 0 (
    ECHO quarto.exe not found. Please ensure Quarto 1.10+ is installed and available in the PATH.
    ECHO Go to https://quarto.org/docs/get-started/ to download.
    EXIT /b 1
)

REM In PowerShell, use $env:QUARTO_LOG_LEVEL="DEBUG"
SET PROFILE=website
IF NOT "%1"=="" SET PROFILE=%1

:: convert_and_render_log.bat sets REPORT_TRACE.
quarto render --profile=%PROFILE% --no-cache %REPORT_TRACE%
