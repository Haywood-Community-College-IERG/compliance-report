@ECHO OFF

SETLOCAL
:: Clearing PSModulePath keeps Windows' PowerShell from loading PowerShell 7's modules.
SET "PSModulePath="

:: Check if a parameter was provided
IF "%~1"=="" (
    ECHO No source path provided. Please provide a source path as a parameter.
    EXIT /b 1
)

:: Pass the parameter to the PowerShell script
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Create-Accred-Zip.ps1 -SourcePath "%~1"