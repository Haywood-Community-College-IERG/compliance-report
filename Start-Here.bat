@ECHO OFF
:: Open the start window, with buttons to set up, change settings, build, and update.

SETLOCAL
:: See Check-Computer.bat for why it starts this way.
SET "PSModulePath="
:: conhost --headless runs it with no terminal, and this one closes right away.
START "" conhost.exe --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0setup\Open-Window.ps1" Start-Here
