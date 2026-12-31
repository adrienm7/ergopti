--- common/tests/lua/platform/spawned_script.lua

--- ==============================================================================
--- MODULE: Spawned Script Harness
--- DESCRIPTION:
--- Runs one repository tool script in a child interpreter, over a synthetic file
--- tree and test-owned doubles, and returns what it printed. A tool script reads
--- arg, ends the process itself and replaces globals, so it cannot run inside
--- the test runner.
---
--- FEATURES & RATIONALE:
--- 1. The child is the runner's own interpreter and inherits its environment, so
---    a line coverage hook sees the script too.
--- 2. The child always ends through os.exit, where such a hook writes its rows.
--- 3. The Linux runner gives its children its own LUA_INIT, which drops the
---    mutation runner's line hook: the child loads that hook again when the
---    mutation runner asks for coverage.
--- ==============================================================================

local RepoPaths = require("core.text._generated.repo_paths")

local M = {}

local function quote(value) return "'" .. tostring(value):gsub("'", "'\\''") .. "'" end
M.quote = quote

local function scratch_path()
	local path = os.tmpname()
	os.remove(path)
	return path
end

--- The checkout holding the driver whose root is given.
--- @param driver_root string Absolute driver root.
--- @param driver_id string Manifest id of that driver.
function M.checkout(driver_root, driver_id)
	return driver_root:sub(1, #driver_root - #RepoPaths.ids[driver_id] - 1)
end

--- Absolute path of a tool script of this checkout.
function M.tool(checkout, relative)
	return checkout .. "/" .. RepoPaths.ids.tools .. "/" .. relative
end

-- The path of this file without « /../ » nor a doubled slash: a test that ran before
-- can have left a search path that reaches the shared tree through its driver.
local function own_path()
	local path = debug.getinfo(1, "S").source:gsub("^@", ""):gsub("/+", "/")
	local climbs
	repeat path, climbs = path:gsub("/[^/]+/%.%./", "/", 1) until climbs == 0
	return path
end

local PATH_TABLE = "manifest/_generated/paths.lua"

-- The checkout this harness runs from.
local function own_checkout()
	local own = own_path()
	local shared = "/" .. RepoPaths.ids["ergoptia.shared"] .. "/"
	return own:sub(1, assert(own:find(shared, 1, true), "the harness lives in the shared tree"))
end

local function path_table()
	local handle = assert(io.open(own_checkout() .. PATH_TABLE, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- Writes files below a new folder, whose name holds a quote and a space.
--- The table of path ids is one of them: a script reads it before anything else.
--- @param files table<string, string> Relative path to content.
--- @return table tree `root` and `remove()`.
function M.tree(files)
	local root = scratch_path() .. " it's"
	assert(os.execute("mkdir -p " .. quote(root)))
	local planted = { [PATH_TABLE] = path_table() }
	for relative, content in pairs(files) do planted[relative] = content end
	for relative, content in pairs(planted) do
		local path = root .. "/" .. relative
		assert(os.execute("mkdir -p " .. quote(path:match("^(.*)/"))))
		local handle = assert(io.open(path, "wb"))
		assert(handle:write(content))
		handle:close()
	end
	return { root = root, remove = function() os.execute("rm -rf -- " .. quote(root)) end }
end

-- The line hook of the mutation tool, for a run that records coverage.
local function coverage_hook()
	local hook = own_checkout() .. RepoPaths.ids.tools .. "/mutation/coverage.lua"
	return "if os.getenv('ERGOPTI_MUTATION_COVERAGE') and not debug.gethook() then dofile("
		.. string.format("%q", hook) .. ") end"
end

--- Runs a script.
--- @param spec table `script` absolute path; `args` list; `setup` Lua source run
---   before it; `cwd`; `arg0` what the script sees as arg[0]; `stdin` text.
--- @return table result `status`, `out` (standard output) and `err`.
function M.run(spec)
	local base = scratch_path()
	local function put(suffix, text)
		local handle = assert(io.open(base .. suffix, "wb"))
		assert(handle:write(text))
		handle:close()
	end
	local args = {}
	for _, value in ipairs(spec.args or {}) do args[#args + 1] = string.format("%q", value) end
	put(".lua", table.concat({
		coverage_hook(),
		"arg = { [0] = " .. string.format("%q", spec.arg0 or spec.script) .. ", " .. table.concat(args, ", ") .. " }",
		spec.setup or "",
		"local ok, failure = xpcall(function() dofile(" .. string.format("%q", spec.script) .. ") end, debug.traceback)",
		"if rawget(_G, 'REPORT') then REPORT(ok, failure) end",
		"if not ok then io.stderr:write(tostring(failure), '\\n') end",
		"io.stdout:flush()",
		"os.exit(ok and 0 or 3)",
	}, "\n"))
	put(".in", spec.stdin or "")
	local interpreter = assert(arg and arg[-1], "the running Lua interpreter must be identifiable")
	local command = (spec.cwd and ("cd " .. quote(spec.cwd) .. " && ") or "")
		.. quote(interpreter) .. " " .. quote(base .. ".lua")
		.. " < " .. quote(base .. ".in") .. " > " .. quote(base .. ".out") .. " 2> " .. quote(base .. ".err")
		.. "; echo $?"
	local pipe = assert(io.popen(command, "r"))
	local status = tonumber(pipe:read("*a"))
	pipe:close()
	local function take(suffix)
		local handle = io.open(base .. suffix, "rb")
		local text = handle and handle:read("*a") or ""
		if handle then handle:close() end
		os.remove(base .. suffix)
		return text
	end
	local result = { status = status, out = take(".out"), err = take(".err") }
	take(".lua")
	take(".in")
	return result
end

return M
