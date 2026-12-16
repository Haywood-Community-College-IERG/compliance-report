@ECHO OFF
:: Change the settings in report.json in a window that explains each one.

SETLOCAL
:: See Check-Computer.bat for why it starts this way.
SET "PSModulePath="
ECHO Opening the settings window. Keep this window open until you are done.
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0setup\Edit-Settings.ps1"
EXIT /b %errorlevel%
