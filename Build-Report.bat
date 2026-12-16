@ECHO OFF
:: Build the report in a window that shows how far along it is and lists what to fix in the Word
:: documents. To build from the command line, use convert_and_render.bat.

SETLOCAL
:: See Check-Computer.bat for why it starts this way.
SET "PSModulePath="
ECHO Opening the build window. Keep this window open until you are done.
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0setup\Build-Report.ps1"
EXIT /b %errorlevel%
