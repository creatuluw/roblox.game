@echo off
setlocal EnableExtensions
rem studio-mcp.cmd — launches Roblox Studio's built-in MCP server.
rem Studio's own mcp.bat hardcodes one Studio version and breaks on every Studio update,
rem so this wrapper always resolves the newest mcp.bat under %LOCALAPPDATA%\Roblox
rem (pattern from LeniLilac/roblox-port-template).

for /f "usebackq delims=" %%F in (`powershell -NoProfile -Command "(Get-ChildItem \"$env:LOCALAPPDATA\Roblox\" -Recurse -Filter mcp.bat -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1).FullName"`) do set "MCPCMD=%%F"

if not defined MCPCMD (
	echo [studio-mcp] mcp.bat not found under %LOCALAPPDATA%\Roblox 1>&2
	echo [studio-mcp] Is Roblox Studio installed? See INSTALL.md step 1. 1>&2
	exit /b 1
)

rem echo [studio-mcp] using %MCPCMD% 1>&2
call "%MCPCMD%"
