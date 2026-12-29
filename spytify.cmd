@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\spytify.ps1" %*
exit /b %errorlevel%
