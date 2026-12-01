@echo off
setlocal EnableExtensions
rem tools/build.cmd <game> - production-style build into build\<game>\dev.rbxlx
rem (dev build; the release/ShipCheck pipeline is described in docs\reference\procedures.md)

set "GAME=%~1"
if "%GAME%"=="" (
	echo usage: tools\build.cmd ^<game^>
	exit /b 1
)
if not exist "games\%GAME%\default.project.json" (
	echo [build] no game named "%GAME%" under games\ 1>&2
	exit /b 1
)
cd /d "%~dp0.."
if not exist "build\%GAME%" mkdir "build\%GAME%"
call rojo build "games\%GAME%\default.project.json" -o "build\%GAME%\dev.rbxlx"
if errorlevel 1 exit /b 1
echo built build\%GAME%\dev.rbxlx
