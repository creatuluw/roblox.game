@echo off
setlocal EnableExtensions
rem tools/check.cmd <game> - THE per-game definition of done.
rem Usage: tools\check.cmd starter        (games live under games\<name>)
rem Gate order: wally -> lint -> format -> sourcemap -> strict types -> build -> headless tests.
rem Non-zero exit = not done. Fix errors before claiming any feature complete.

set "GAME=%~1"
if "%GAME%"=="" (
	echo usage: tools\check.cmd ^<game^>
	echo example: tools\check.cmd starter
	echo or via moon: moon run games/starter:check
	exit /b 1
)
if not exist "games\%GAME%\default.project.json" (
	echo [check] no game named "%GAME%" under games\ 1>&2
	exit /b 1
)

cd /d "%~dp0.."
set "G=games\%GAME%"

if not exist "%G%\Packages" (
	echo [0/6] wally install - Packages folder missing in %G%...
	pushd "%G%"
	call wally install
	if errorlevel 1 (
		popd
		goto :fail
	)
	popd
)

if not exist "build\%GAME%" mkdir "build\%GAME%"

echo [1/6] selene lint - lib + %GAME%...
call selene lib\shared "%G%\src" "%G%\tests" tools\test.luau
if errorlevel 1 goto :fail

echo [2/6] stylua --check...
call stylua --check lib\shared "%G%\src" "%G%\tests" tools\test.luau
if errorlevel 1 goto :fail

echo [3/6] rojo sourcemap...
call rojo sourcemap "%G%\default.project.json" -o "build\%GAME%\sourcemap.json" --include-non-scripts --absolute
if errorlevel 1 goto :fail

echo [4/6] luau-lsp analyze - strict types, Roblox defs...
call luau-lsp analyze --definitions=tools\defs\globalTypes.d.luau --sourcemap="build\%GAME%\sourcemap.json" lib\shared "%G%\src"
if errorlevel 1 goto :fail

echo [5/6] rojo build...
call rojo build "%G%\default.project.json" -o "build\%GAME%\dev.rbxlx"
if errorlevel 1 goto :fail

echo [6/6] lune run tests - headless specs for %GAME%...
call lune run tools\test.luau "%GAME%"
if errorlevel 1 goto :fail

echo.
echo GATE GREEN - %GAME%
exit /b 0

:fail
echo.
echo GATE RED - %GAME% ^(a step failed - fix before continuing^)
exit /b 1
