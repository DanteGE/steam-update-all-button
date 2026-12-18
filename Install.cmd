@echo off
rem Steam Update All Button - installer (double-click)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0src\SteamUpdateAllButton.ps1" -Install -Wait
