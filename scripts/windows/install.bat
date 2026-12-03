@echo off
rem Install the NewSEGS app on Windows, with conda and without Docker.
rem Double-click this file, or run it from a Command Prompt or Anaconda Prompt:
rem
rem     scripts\windows\install.bat              create the conda environment if needed, and install
rem     scripts\windows\install.bat -Recreate    create the conda environment again
rem
rem The work is done by install.ps1; this runs it whatever the PowerShell execution policy.
setlocal
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
set "NEWSEGS_EXIT=%ERRORLEVEL%"

rem Keep the window open when started by double-clicking, so that the messages can be read
set "NEWSEGS_DOUBLE_CLICKED="
for %%a in (%CMDCMDLINE%) do if /i "%%~a"=="/c" set "NEWSEGS_DOUBLE_CLICKED=1"
if defined NEWSEGS_DOUBLE_CLICKED pause

exit /b %NEWSEGS_EXIT%
