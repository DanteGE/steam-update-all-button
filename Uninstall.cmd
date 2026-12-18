@echo off
rem Steam Update All Button - uninstaller (double-click)
set "SCRIPT=%LOCALAPPDATA%\SteamUpdateAllButton\SteamUpdateAllButton.ps1"
if not exist "%SCRIPT%" set "SCRIPT=%~dp0src\SteamUpdateAllButton.ps1"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -Uninstall -Wait
