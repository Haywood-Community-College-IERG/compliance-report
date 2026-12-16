@ECHO OFF
:: Build the report in a window that shows how far along it is and lists what to fix in the Word
:: documents. To build from the command line, use convert_and_render.bat.

SETLOCAL
:: See Check-Computer.bat for why it starts this way.
SET "PSModulePath="
:: conhost --headless runs it with no terminal, and this one closes right away.
START "" conhost.exe --headless powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0setup\Open-Window.ps1" Build-Report
