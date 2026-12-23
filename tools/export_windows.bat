@echo off
rem Exports the Windows game to exports\windows\. Needs the matching export templates.
setlocal
cd /d "%~dp0.."
if not defined GODOT set "GODOT=godot"
if not exist exports\windows mkdir exports\windows
rem The very first import crashes on exit with the terrain add-on, so allow one retry.
"%GODOT%" --headless --import >nul 2>&1
if errorlevel 1 "%GODOT%" --headless --import >nul 2>&1
"%GODOT%" --headless --export-release "Windows Desktop" exports/windows/PlotPlanet.exe
