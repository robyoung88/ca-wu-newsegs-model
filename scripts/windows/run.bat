@echo off
rem Run the NewSEGS app on Windows, with conda and without Docker.
rem Double-click this file, or run it from a Command Prompt or Anaconda Prompt:
rem
rem     scripts\windows\run.bat
rem
rem The app opens in the browser, at http://localhost:8050 unless .env says otherwise.
rem Keep the window open while using the app; press Ctrl+C, or close the window, to stop it.
rem
rem The work is done by run.ps1; this runs it whatever the PowerShell execution policy.
setlocal
title NewSEGS app
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0run.ps1" %*
set "NEWSEGS_EXIT=%ERRORLEVEL%"

rem Keep the window open when started by double-clicking, so that the messages can be read
set "NEWSEGS_DOUBLE_CLICKED="
for %%a in (%CMDCMDLINE%) do if /i "%%~a"=="/c" set "NEWSEGS_DOUBLE_CLICKED=1"
if defined NEWSEGS_DOUBLE_CLICKED pause

exit /b %NEWSEGS_EXIT%
