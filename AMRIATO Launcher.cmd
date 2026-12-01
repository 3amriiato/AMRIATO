@echo off
rem Opens the AMRIATO launcher (the same as AMRIATO.exe).
if exist "%~dp0AMRIATO.exe" (start "" "%~dp0AMRIATO.exe") else (start "" powershell -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0launcher\Launcher.ps1")
