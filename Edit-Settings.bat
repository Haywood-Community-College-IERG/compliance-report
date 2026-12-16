@ECHO OFF
:: Change the settings in report.json in a window that explains each one.

SETLOCAL
:: See Check-Computer.bat for why it starts this way.
SET "PSModulePath="
:: conhost --headless runs it with no terminal, and this one closes right away.
START "" conhost.exe --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0setup\Open-Window.ps1" Edit-Settings
