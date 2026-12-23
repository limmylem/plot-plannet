@echo off
rem Exports the Windows game to exports\windows\. Needs the matching export templates.
setlocal
cd /d "%~dp0.."
if not defined GODOT set "GODOT=godot"
if not exist exports\windows mkdir exports\windows
"%GODOT%" --headless --export-release "Windows Desktop" exports/windows/PlotPlanet.exe
