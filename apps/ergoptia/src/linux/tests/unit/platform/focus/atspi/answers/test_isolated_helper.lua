--- tests/unit/platform/focus/atspi/answers/test_isolated_helper.lua

--- ==============================================================================
--- MODULE: Isolated Focus Helper Tests
--- DESCRIPTION:
--- Runs the composed helper command for real, with a stand-in for the adapter
--- the child loads: the child finds its modules through the inherited search
--- path, or through the literal loader when the daemon was started with one,
--- answers one marked record, and is killed at its deadline.
--- ==============================================================================

local helpers = require("tests.helpers")
local Files = require("tests.support.platform.module_files")
local Focus = require("platform.focus.atspi_focus")
local Runner = require("core.process.adapters.shell_runner")
local Timings = require("core.timing.engine.timings")
local uv = require("luv")

local SNAPSHOT = 'return {role=61,name="Search",attributes={id="q"},active_scope=true,native_bus_name=":1.7",native_object_path="/field",'
	.. 'window_bus_name=":1.8",window_object_path="/window",process_id=7,app_id="editor",window_title="W"},true'
local LITERAL = { "ERGOPTI_LITERAL_DRIVER_ROOT", "ERGOPTI_LITERAL_SHARED_ROOT", "ERGOPTI_RUNTIME_PREFIX",
	"ERGOPTI_LITERAL_DIRECT", "ERGOPTI_LITERAL_DAEMON" }

--- Writes one file below a folder, with its parents.
local function write(folder, name, text)
	local parent = folder
	for part in name:gmatch("([^/]+)/") do
		parent = parent .. "/" .. part
		uv.fs_mkdir(parent, 448)
	end
	local file = assert(io.open(folder .. "/" .. name, "w"))
	file:write(text)
	file:close()
end

--- Removes a folder this test made.
local function remove(folder)
	local entries = uv.fs_scandir(folder)
	while entries do
		local name, kind = uv.fs_scandir_next(entries)
		if not name then break end
		if kind == "directory" then remove(folder .. "/" .. name) else os.remove(folder .. "/" .. name) end
	end
	uv.fs_rmdir(folder)
end

--- Runs a body with a stand-in adapter first on the child's search path.
--- @param bodies table { plain, context } Lua bodies of the two native queries.
--- @param body function Receives the folder.
local function with_child(bodies, body)
	local folder = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/focus-helper-XXXXXX"))
	write(folder, Files.below_driver("platform.focus.atspi_focus"), "assert(require('core.process.engine.system_commands').path('env'))\n"
		.. "io.stderr:write('noise')\nreturn { _get_native_snapshot = function() " .. (bodies.plain or "return nil, false") .. " end,"
		.. " _get_native_context_snapshot = function() " .. (bodies.context or "return nil, false") .. " end }\n")
	local path, exec_checked, ms, inherited = package.path, Runner.exec_checked, Timings.ms, {}
	for _, name in ipairs(LITERAL) do inherited[name] = os.getenv(name); uv.os_unsetenv(name) end
	package.path = folder .. "/?.lua;" .. package.path
	local called, detail = pcall(body, folder)
	package.path, Runner.exec_checked, Timings.ms = path, exec_checked, ms
	for _, name in ipairs(LITERAL) do
		if inherited[name] then uv.os_setenv(name, inherited[name]) else uv.os_unsetenv(name) end
	end
	remove(folder)
	if not called then error(detail, 0) end
end

helpers.describe("isolated focus helper", function()
	helpers.it("answers the snapshot its child read", function()
		with_child({ plain = SNAPSHOT }, function()
			helpers.assert_eq({ Focus.get_snapshot() }, { { role = 61, name = "Search", attributes = { id = "q" }, active_scope = true,
				native_bus_name = ":1.7", native_object_path = "/field" }, true })
			helpers.assert_eq({ Focus.get_context_snapshot() }, { nil, false }, "the other question has its own answer")
		end)
	end)

	helpers.it("asks for the context through its own question", function()
		with_child({ context = SNAPSHOT }, function()
			local context, conclusive = Focus.get_context_snapshot()
			helpers.assert_eq({ context.app_id, context.process_id, conclusive }, { "editor", 7, true })
			helpers.assert_eq({ Focus.get_role() }, { nil, false })
		end)
	end)

	helpers.it("answers nothing from a child without a verdict, and keeps its noise to itself", function()
		with_child({ plain = "return { role = 61, attributes = {} }, false" }, function()
			local command
			Runner.exec_checked = function(text)
				command = text
				local pipe = assert(io.popen("{ " .. text .. "; } 2>&1; echo \" $?\""))
				local output = pipe:read("*a")
				pipe:close()
				helpers.assert_eq(output, " 2\n", "the child ends with a failure and prints nothing")
				return false, ""
			end
			helpers.assert_eq({ Focus.get_snapshot() }, { nil, false })
			helpers.assert_not_nil(command)
		end)
	end)

	helpers.it("is killed at the probe's deadline, in whole seconds and at least one", function()
		with_child({ plain = SNAPSHOT }, function()
			local asked, commands = nil, {}
			Runner.exec_checked = function(command) commands[#commands + 1] = command; return false end
			for _, budget in ipairs({ 1, 1000, 2000, 2001 }) do
				Timings.ms = function(...) asked = { ... }; return budget end
				Focus.get_snapshot()
			end
			helpers.assert_eq(asked, { "privacy", "atspi_probe_timeout_ms" })
			local seconds = {}
			for index, command in ipairs(commands) do seconds[index] = tonumber(command:match(" %-s KILL (%d+)s ")) end
			helpers.assert_eq(seconds, { 1, 1, 2, 3 })
		end)
	end)
end)

helpers.describe("isolated focus helper of a literal installation", function()
	-- The stand-in loader records what it was given, one word a line.
	local LOADER = "return { install = function(...) local out = assert(io.open(os.getenv('ERGOPTI_LITERAL_DRIVER_ROOT')..'/given', 'w'))"
		.. " for i = 1, 4 do out:write(tostring((select(i, ...))), '\\n') end out:close() end }"

	--- What the child's loader received.
	local function given(settings)
		local words
		with_child({ plain = SNAPSHOT }, function(folder)
			write(folder, Files.below_driver("core.lifecycle.engine.literal_module_loader"), LOADER)
			uv.os_setenv("ERGOPTI_LITERAL_DRIVER_ROOT", folder)
			uv.os_setenv("ERGOPTI_LITERAL_SHARED_ROOT", "/shared root")
			uv.os_setenv("ERGOPTI_RUNTIME_PREFIX", "/runtime")
			for name, value in pairs(settings) do uv.os_setenv(name, value) end
			helpers.assert_true(select(2, Focus.get_snapshot()))
			local file = assert(io.open(folder .. "/given"), "the literal loader is installed first")
			words = file:read("*a"):gsub("^" .. folder:gsub("%p", "%%%0"), "ROOT")
			file:close()
		end)
		return words
	end

	helpers.it("installs the same loader as its parent, with the parent's mode", function()
		helpers.assert_eq(given({}), "ROOT\n/shared root\n/runtime\nnil\n")
		helpers.assert_eq(given({ ERGOPTI_LITERAL_DAEMON = "1" }), "ROOT\n/shared root\n/runtime\ndaemon\n")
		helpers.assert_eq(given({ ERGOPTI_LITERAL_DAEMON = "1", ERGOPTI_LITERAL_DIRECT = "1" }), "ROOT\n/shared root\n/runtime\nchild-direct\n")
	end)

	helpers.it("installs none when the variable is empty", function()
		with_child({ plain = SNAPSHOT }, function()
			uv.os_setenv("ERGOPTI_LITERAL_DRIVER_ROOT", "")
			helpers.assert_true(select(2, Focus.get_snapshot()))
		end)
	end)
end)
