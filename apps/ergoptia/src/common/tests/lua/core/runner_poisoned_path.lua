--- common/tests/lua/core/runner_poisoned_path.lua

--- ==============================================================================
--- MODULE: Lua Runner Poisoned PATH
--- DESCRIPTION:
--- The behavioural half of decision-absolute-command-paths: a user's aliases
--- and PATH must never change what a driver runs. Every shell command that a
--- production source of the drivers starts through io.popen or os.execute runs
--- here with a PATH whose first folder holds poisoned fakes of the common
--- programs (ls, rm, find, defaults, plutil, grep, ...). A command that names a
--- program by its absolute path never reaches them; a bare name does, and the
--- fake records the call and exits 97. The runner then fails, naming each call.
---
--- FEATURES & RATIONALE:
--- 1. Only production spawns are poisoned: the first Lua frame above the call
---    must be a driver or shared source outside a tests folder. A test's own
---    fixture commands keep the real PATH.
--- 2. Files the static gate lists as pending in its
---    absolute-command-paths-allowlist.json are skipped. A call
---    counts only when the production command's own shell, or a Python helper
---    it started, ran the fake: a test's fake program, or a pending script,
---    runs its own commands.
--- 3. The fakes are POSIX shell scripts; the Windows test mode has no /bin/sh
---    and is not poisoned (the AHK driver resolves System32 programs itself).
--- 4. install() runs once, after the runner's home isolation and before any
---    module loads, so a module that captures io.popen captures the wrapper.
--- ==============================================================================

local M = {}

-- Repository paths come from the manifest projection, never typed here.
local RepoPaths = require("core.text._generated.repo_paths")

-- The programs a user commonly replaces or aliases, and the ones the drivers
-- run most: a bare spelling of any of them reaches a fake.
M.POISONED = {
	"awk", "basename", "cat", "chmod", "cp", "curl", "cut", "date", "defaults", "dirname", "env", "find",
	"grep", "head", "id", "ioreg", "kill", "killall", "launchctl", "ln", "ls", "lsof", "mkdir", "mkfifo",
	"mktemp", "mv", "open", "osascript", "pgrep", "pkill", "plutil", "ps", "readlink", "rm", "rmdir", "sed",
	"sleep", "sort", "stat", "sysctl", "tail", "tar", "tee", "touch", "tr", "uname", "uniq", "unzip", "wc",
	"xargs", "xattr", "zip",
}

-- Exit status of a fake: distinct, so a caught call is recognisable.
M.FAKE_STATUS = 97

local _installed = nil

--- Quotes one value for /bin/sh.
--- @param value string
--- @return string
local function quote(value)
	return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

--- Reads a whole file, or nil.
--- @param path string
--- @return string|nil
local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("a")
	file:close()
	return text
end

--- Expands the {id} templates of an allowlist path through the manifest ids.
--- @param template string A path starting with a manifest id in braces.
--- @return string path Repository-relative.
local function expand(template)
	return (template:gsub("{([%w._]+)}", function(id)
		local value = RepoPaths.ids[id]
		if value == nil then error("runner_poisoned_path: unknown manifest id " .. id, 0) end
		return value
	end))
end

--- The pending sources of the static gate, repository-relative.
--- @param repo_root string
--- @return table set
local function pending_files(repo_root)
	local raw = read(repo_root .. "/" .. RepoPaths.ids["tools.test"] .. "/absolute-command-paths-allowlist.json")
	if raw == nil then error("runner_poisoned_path: the absolute command path allowlist is missing", 2) end
	local set = {}
	for file in raw:gmatch('"file"%s*:%s*"([^"]+)"') do set[expand(file)] = true end
	return set
end

--- Whether the code that started a child is a production source to poison.
--- @param drivers_root string Absolute drivers folder (from the manifest ids).
--- @param repo_root string Absolute repository root.
--- @param pending table Pending repository-relative files.
--- @return string|nil caller Repository-relative production source, or nil.
local function production_caller(drivers_root, repo_root, pending)
	for level = 3, 24 do
		local info = debug.getinfo(level, "S")
		if info == nil then return nil end
		local source = info.source or ""
		if source:sub(1, 1) == "@" then
			local path = source:sub(2)
			-- The runner's own wrappers and the drivers' process adapters sit
			-- between the call and the code that asked for it.
			if not path:find("/tests/lua/core/runner_", 1, true)
				and not path:find("/core/process/adapters/shell_runner%.lua$") then
				if path:sub(1, #drivers_root + 1) ~= drivers_root .. "/" then return nil end
				if path:find("/tests/", #drivers_root, true) then return nil end
				local relative = path:sub(#repo_root + 2)
				if pending[relative] then return nil end
				return relative .. ":" .. tostring(debug.getinfo(level, "l").currentline)
			end
		end
	end
	return nil
end

--- Writes the fake programs into a fresh folder.
--- @param dir string Folder to create.
--- @param log string Calls log path.
local function write_fakes(dir, log)
	assert(os.execute("/bin/mkdir -p " .. quote(dir)), "runner_poisoned_path: cannot create the fake folder")
	for _, name in ipairs(M.POISONED) do
		local path = dir .. "/" .. name
		local file = assert(io.open(path, "wb"), "runner_poisoned_path: cannot write " .. path)
		file:write("#!/bin/sh\n",
			"# A production command named this program without its absolute path.\n",
			"parent=$(/bin/ps -o args= -p \"$PPID\" 2>/dev/null)\n",
			"printf '%s\\t%s\\t%s\\n' ", quote(name), " \"${ERGOPTI_POISON_CALLER:-?}\" \"$parent\" >> ", quote(log), "\n",
			"exit ", tostring(M.FAKE_STATUS), "\n")
		file:close()
	end
	assert(os.execute("/bin/chmod 755 " .. quote(dir) .. "/*"), "runner_poisoned_path: cannot mark the fakes executable")
end

--- The recorded calls, minus those started by a pending script.
--- @return table calls { name, parent }
function M.calls()
	if _installed == nil then error("runner_poisoned_path.calls() before install()", 2) end
	local calls = {}
	local text = read(_installed.log) or ""
	for line in text:gmatch("[^\n]+") do
		local name, caller, parent = line:match("^([^\t]*)\t([^\t]*)\t(.*)$")
		-- Only a program the production command's own shell (or one of its
		-- Python helpers) started counts: a fake program a test hands to
		-- production may run whatever it likes, and a pending script is counted
		-- by the static gate.
		-- A command text runs in `sh -c` (nested ones included); a script file
		-- runs as `sh <file>` and is left out.
		local direct = parent ~= nil and (parent:match("^%S*sh %-c") ~= nil or parent:match("^%S*sh %-%a*c ") ~= nil
			or parent:match("^%S*python[%d.]*%s") ~= nil)
		if name and direct then calls[#calls + 1] = { name = name, caller = caller, parent = parent } end
	end
	return calls
end

--- Poisons production spawns and fails the run on a caught call.
--- @param drivers_root string Absolute drivers folder (from the manifest ids).
--- @return boolean installed False on a host without /bin/sh (Windows).
function M.install(drivers_root)
	if _installed ~= nil then error("runner_poisoned_path.install called twice", 2) end
	if package.config:sub(1, 1) ~= "/" then return false end
	-- The folder that holds the shared tree and the drivers side by side.
	local suffix = "/" .. assert(expand("{ergoptia.shared}"):match("^(.+)/[^/]+$"))
	if drivers_root:sub(-#suffix) ~= suffix then error("runner_poisoned_path: unexpected drivers root " .. drivers_root, 2) end
	local repo_root = drivers_root:sub(1, #drivers_root - #suffix)
	local base = os.tmpname()
	os.remove(base)
	local pending = pending_files(repo_root)
	local pending_scripts = {}
	for file in pairs(pending) do
		if file:match("%.sh$") then pending_scripts[#pending_scripts + 1] = file:match("[^/]+$") end
	end
	local state = { dir = base .. "-poisoned-bin", log = base .. "-poisoned-calls.log", pending = pending,
		pending_scripts = pending_scripts }
	write_fakes(state.dir, state.log)
	--- The command with the fakes first on PATH when production started it.
	local function poisoned(command)
		if type(command) ~= "string" then return command end
		local caller = production_caller(drivers_root, repo_root, state.pending)
		if caller == nil then return command end
		-- A pending script keeps its PATH: it runs its own bare names until its
		-- conversion, and the static gate counts them.
		for _, script in ipairs(state.pending_scripts) do
			if command:find("/" .. script, 1, true) then return command end
		end
		return "ERGOPTI_POISON_CALLER=" .. quote(caller) .. "; PATH=" .. quote(state.dir)
			.. ":\"$PATH\"; export PATH ERGOPTI_POISON_CALLER; " .. command
	end
	local popen, execute, exit = io.popen, os.execute, os.exit
	io.popen = function(command, ...) return popen(poisoned(command), ...) end
	os.execute = function(command, ...) return execute(poisoned(command), ...) end
	state.wrappers = { [io.popen] = popen, [os.execute] = execute }
	os.exit = function(code, ...)
		local calls = M.calls()
		execute("/bin/rm -rf " .. quote(state.dir) .. " " .. quote(state.log))
		if #calls > 0 then
			io.stderr:write(string.format(
				"\ntests/run.lua: %d production command(s) named a program without its absolute path "
					.. "(decision-absolute-command-paths):\n", #calls))
			for _, call in ipairs(calls) do
				io.stderr:write(string.format("  %s  from %s  (parent: %s)\n", call.name, call.caller, call.parent))
			end
			if code == 0 or code == true or code == nil then code = 1 end
		end
		return exit(code, ...)
	end
	_installed = state
	return true
end

--- The native function a process entry point runs: itself when nothing wraps
--- it, or the one this runner's wrapper hands every call to. A test that
--- requires native process I/O checks this, so the guard does not read as a
--- fake that replaced io.popen or os.execute.
--- @param fn function io.popen or os.execute as the test sees it.
--- @return function native
function M.native(fn)
	return _installed and _installed.wrappers[fn] or fn
end

--- Test seam: the installed state (fake folder, log), or nil.
--- @return table|nil
function M._state() return _installed end

return M
