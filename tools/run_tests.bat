@echo off
rem Runs every test. Set GODOT to the full path of the Godot console exe
rem if the engine isn't on your PATH as "godot".
setlocal
cd /d "%~dp0.."
if not defined GODOT set "GODOT=godot"
set "LOG=%TEMP%\plot_planet_tests.log"

rem The very first import crashes on exit with the terrain add-on, so allow one retry.
"%GODOT%" --headless --import >"%LOG%" 2>&1
if errorlevel 1 "%GODOT%" --headless --import >"%LOG%" 2>&1
if errorlevel 1 goto failed
"%GODOT%" --headless -s res://addons/gut/gut_cmdln.gd >"%LOG%" 2>&1
if errorlevel 1 goto failed
rem GUT skips a test file that doesn't compile, so treat that as a failure too.
findstr /c:"SCRIPT ERROR" /c:"Parse Error" "%LOG%" >nul
if not errorlevel 1 goto failed
type "%LOG%"
rem Two real copies of the game, playing together.
"%GODOT%" --headless -- --coop-test
if errorlevel 1 exit /b 1
"%GODOT%" --headless -- --ride-test
if errorlevel 1 exit /b 1
exit /b 0

:failed
type "%LOG%"
echo FAILED
exit /b 1
