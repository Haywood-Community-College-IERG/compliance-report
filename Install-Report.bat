@ECHO OFF
:: Set up this project in a window: check the computer, choose the report, and fill in the
:: college's details. To do the same from the command line, use Check-Computer.bat and
:: Setup-Report.bat.

SETLOCAL
:: See Check-Computer.bat for why it starts this way.
SET "PSModulePath="
:: conhost --headless runs it with no terminal, and this one closes right away.
START "" conhost.exe --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0setup\Open-Window.ps1" Install-Report
