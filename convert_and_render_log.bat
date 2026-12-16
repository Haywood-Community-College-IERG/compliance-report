@ECHO OFF
:: Build the report in this terminal and keep a log in _logs, named with the date and time. It
:: starts with how the build turned out and what to fix, as the build window's logs do.
::     convert_and_render_log.bat trace    also log how each piece of text was read

SETLOCAL
:: See Check-Computer.bat for why it starts this way.
SET "PSModulePath="
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0setup\Build-WithLog.ps1" %*
EXIT /b %errorlevel%
