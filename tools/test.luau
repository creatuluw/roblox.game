--!strict
-- tools/test.luau <game> — Lune spec runner for one game in the monorepo (headless; no Studio).
-- Usage: lune run tools/test.luau starter     (or via moon: moon run games/starter:test)
--
-- Discovers games/<game>/tests/**/*.spec.luau, runs each module's returned function(t, m),
-- prints "tests: N passed, M failed, F files", exits 1 on failure or zero specs.
--
-- Spec API:
--   t:test(name, fn)  — one test; use plain assert() inside fn
--   m                 — pre-resolved modules, keyed by repo path:
--                         m["shared/format"]  ← lib/shared/format.luau   (shared across ALL games)
--                         m["game/foo"]       ← games/<game>/src/shared/foo.luau (this game only)
--
-- Specs do NOT call require: Lune injects require at compile time, so luau.load'ed
-- spec chunks cannot use it. Engine-dependent specs (game:GetService, players, ...)
-- belong in Studio playtests / cloud tests, not here.

local fs = require("@lune/fs")
local process = require("@lune/process")
local luau = require("@lune/luau")

local passed = 0
local failed = 0
local filesRun = 0
local failures: { string } = {}

local game: string? = nil
for _, arg in process.args do
	if fs.isDir("games/" .. arg) then
		game = arg
		break
	end
end

if not game then
	print("usage: lune run tools/test.luau <game>")
	print("games available:")
	for _, dir in fs.readDir("games") do
		if fs.isDir("games/" .. dir) and fs.isDir(`games/{dir}/tests`) then
			print(`  - {dir}`)
		end
	end
	process.exit(1)
end

local function walk(dir: string, suffix: string): { string }
	local out: { string } = {}
	if not fs.isDir(dir) then
		return out
	end
	for _, entry in fs.readDir(dir) do
		local path = dir .. "/" .. entry
		if fs.isFile(path) then
			if string.sub(path, -#suffix) == suffix then
				table.insert(out, path)
			end
		elseif fs.isDir(path) then
			for _, p in walk(path, suffix) do
				table.insert(out, p)
			end
		end
	end
	return out
end

-- Pre-resolve requireable modules for the spec chunk. Lune's require is compile-time
-- injected, so the runner (not the spec) does all requiring. Module filenames must not
-- contain dots (Lune splits require paths on dots).
local modules: { [string]: any } = {}
local function collectModules(dir: string, keyPrefix: string)
	for _, path in walk(dir, ".luau") do
		local key = keyPrefix .. string.sub(path, #dir + 2, -6) -- strip dir/ and .luau
		local ok, mod = pcall(require, "../" .. string.sub(path, 1, -6))
		if ok then
			modules[key] = mod
		else
			failed += 1
			table.insert(failures, `- module load error ({key}): {mod}`)
		end
	end
end

collectModules("lib/shared", "shared/")
collectModules(`games/{game}/src/shared`, "game/")

local function makeT(): any
	local t = {}
	function t:test(name: string, fn: () -> ())
		local ok, err = pcall(fn)
		if ok then
			passed += 1
		else
			failed += 1
			table.insert(failures, `- {name}: {err}`)
		end
	end
	return t
end

local specs = walk(`games/{game}/tests`, ".spec.luau")

for _, path in specs do
	filesRun += 1
	-- Spec filenames contain dots ("format.spec.luau"), which Lune's require cannot
	-- resolve as a module path, so read the file and luau.load it instead.
	local source = fs.readFile(path)
	local chunk = luau.load(source, {
		debugName = process.cwd .. "/" .. path,
	})
	-- luau.load returns a chunk wrapper: calling it evaluates the module and returns
	-- whatever the spec file returned (the test function).
	local okChunk, specFn = pcall(chunk)
	if not okChunk or type(specFn) ~= "function" then
		failed += 1
		table.insert(failures, `- spec did not return a function: {path} ({specFn})`)
		continue
	end
	local t = makeT()
	local ranOk, err = pcall(specFn, t, modules)
	if not ranOk then
		failed += 1
		table.insert(failures, `- spec crashed ({path}): {err}`)
	end
end

print(`tests: {passed} passed, {failed} failed, {filesRun} files`)

for _, line in failures do
	print(line)
end

if failed > 0 then
	process.exit(1)
end
if filesRun == 0 then
	print("no specs found - a gate that tests nothing proves nothing")
	process.exit(1)
end
