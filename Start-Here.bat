@ECHO OFF
:: Open the start window, with buttons to set up, change settings, build, and update.

SETLOCAL
:: See Check-Computer.bat for why it starts this way.
SET "PSModulePath="
ECHO Opening the start window. Keep this window open until you are done.
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0setup\Start-Here.ps1"
EXIT /b %errorlevel%
