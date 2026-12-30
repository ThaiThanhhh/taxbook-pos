@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0START-DEMO.ps1"
if errorlevel 1 pause
