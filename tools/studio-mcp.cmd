@echo off
setlocal EnableExtensions
rem studio-mcp.cmd - launches Roblox Studio's built-in MCP server.
rem Modern Studio ships StudioMCP.exe inside the version folder; older versions used
rem mcp.bat (which hardcodes one version and breaks on updates). This wrapper always
rem resolves the NEWEST one under %LOCALAPPDATA%\Roblox and runs it from its own folder
rem (the server breaks when started from a cwd whose path has spaces).

for /f "usebackq delims=" %%F in (`powershell -NoProfile -Command "$exe = Get-ChildItem \"$env:LOCALAPPDATA\Roblox\Versions\" -Recurse -Filter StudioMCP.exe -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1; if (-not $exe) { $exe = Get-ChildItem \"$env:LOCALAPPDATA\Roblox\" -Recurse -Include mcp.bat, StudioMCP.exe -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1 }; if ($exe) { $exe.FullName }"`) do set "MCPCMD=%%F"

if not defined MCPCMD (
	echo [studio-mcp] no StudioMCP.exe or mcp.bat found under %LOCALAPPDATA%\Roblox 1>&2
	echo [studio-mcp] Is Roblox Studio installed and updated? See INSTALL.md step 1. 1>&2
	exit /b 1
)

for %%D in ("%MCPCMD%") do set "MCPCMD_DIR=%%~dpD"
pushd "%MCPCMD_DIR%"
"%MCPCMD%" %*
set "EXITCODE=%ERRORLEVEL%"
popd
exit /b %EXITCODE%
