--- tests/support/updater/watch_scenario.lua

--- ==============================================================================
--- MODULE: Update Watcher Scenario
--- DESCRIPTION:
--- A scratch installation with its previous copy, a stand-in launcher and the
--- real watcher shell run over them, for the tests of the updated daemon's start.
--- ==============================================================================

local Restarter = require("updater.engine.restarter")

local M = {}

local function quote(value) return "'" .. tostring(value):gsub("'", "'\\''") .. "'" end

local function read(path)
	local handle = io.open(path, "rb")
	local text = handle and handle:read("*a")
	if handle then handle:close() end
	return text
end

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
end

--- Builds an installation root, its previous copy and a fresh token.
--- @param opts table { reporter? } whether the new tree carries the boot reporter.
--- @return table scenario
local function scenario(opts)
	local dir = os.tmpname()
	os.remove(dir)
	assert(os.execute("mkdir -p " .. quote(dir .. "/install/linux/updater/engine") .. " " .. quote(dir .. "/install.old")))
	write(dir .. "/install/marker", "new")
	write(dir .. "/install.old/marker", "old")
	if opts.reporter ~= false then write(dir .. "/install/linux/updater/engine/boot_ready.lua", "-- reporter\n") end
	local token = Restarter.allocate_token()
	assert(token, "a token folder must be allocated")
	return { dir = dir, root = dir .. "/install", token = token, log = dir .. "/watch.log", runs = dir .. "/runs" }
end

--- Writes a stand-in launcher: it records each run and reports pid to the token or stays silent.
--- @param s table Scenario.
--- @param report string|nil "self", a literal pid, or nil for none.
--- @return string path
local function launcher(s, report)
	local path = s.dir .. "/launcher"
	local lines = { "#!/bin/sh", "echo run >> " .. quote(s.runs) }
	if report == "self" then
		lines[#lines + 1] = 'if [ -n "$ERGOPTI_UPDATER_BOOT_READY" ]; then echo $$ > "$ERGOPTI_UPDATER_BOOT_READY.tmp"; mv "$ERGOPTI_UPDATER_BOOT_READY.tmp" "$ERGOPTI_UPDATER_BOOT_READY"; fi'
		lines[#lines + 1] = "echo $$ > " .. quote(s.dir .. "/daemon.pid")
		lines[#lines + 1] = "exec sleep 3"
	elseif report then
		lines[#lines + 1] = 'if [ -n "$ERGOPTI_UPDATER_BOOT_READY" ]; then echo ' .. report .. ' > "$ERGOPTI_UPDATER_BOOT_READY"; fi'
	end
	write(path, table.concat(lines, "\n") .. "\n")
	assert(os.execute("chmod +x " .. quote(path)))
	return path
end

--- Runs the watcher with a short wait so a silent daemon fails fast.
--- @param mode string "relay" or "systemd".
--- @param s table Scenario.
--- @param tail table Launcher argv (relay) or unit (systemd).
--- @return boolean exited_zero
local function watch(mode, s, tail)
	local original = Restarter.WATCH_SCRIPT
	Restarter.WATCH_SCRIPT = original:gsub('%[ "%$ready_ticks" %-gt %d+ %]', '[ "$ready_ticks" -gt 5 ]')
	local command = Restarter.watch_command(mode, { root = s.root, token = s.token, log = s.log }, tail)
	Restarter.WATCH_SCRIPT = original
	local ok = os.execute(command .. " >/dev/null 2>&1")
	return ok == true or ok == 0
end

--- Runs fn while the trusted resolver names a private stand-in for one program.
--- @param name string Program name, such as "systemctl".
--- @param stand_in string Absolute path of the private executable.
--- @param fn function
local function with_program(name, stand_in, fn)
	local resolver = require("core.process.engine.system_commands")
	local path = resolver.path
	resolver.path = function(asked) if asked == name then return stand_in end; return path(asked) end
	local ok, err = pcall(fn)
	resolver.path = path
	if not ok then error(err, 0) end
end

local function runs(s)
	local _, count = (read(s.runs) or ""):gsub("run\n", "")
	return count
end

local function cleanup(s)
	local pid = (read(s.dir .. "/daemon.pid") or ""):match("^(%d+)")
	if pid then os.execute("kill " .. pid .. " >/dev/null 2>&1") end
	os.execute("rm -rf " .. quote(s.dir) .. " " .. quote((s.token:gsub("/ready$", ""))))
end

M.quote = quote
M.read = read
M.write = write
M.scenario = scenario
M.launcher = launcher
M.watch = watch
M.with_program = with_program
M.runs = runs
M.cleanup = cleanup

return M
