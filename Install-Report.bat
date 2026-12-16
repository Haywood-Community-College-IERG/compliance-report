@ECHO OFF
:: Set up this project in a window: check the computer, choose the report, and fill in the
:: college's details. To do the same from the command line, use Check-Computer.bat and
:: Setup-Report.bat.

SETLOCAL
:: See Check-Computer.bat for why it starts this way.
SET "PSModulePath="
ECHO Opening the setup window. Keep this window open until you are done.
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0setup\Install-Report.ps1"
EXIT /b %errorlevel%
