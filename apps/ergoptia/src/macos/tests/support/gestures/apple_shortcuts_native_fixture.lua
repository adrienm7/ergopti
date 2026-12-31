--- tests/support/gestures/apple_shortcuts_native_fixture.lua

--- ==============================================================================
--- MODULE: Controlled Signed Query Helper
--- DESCRIPTION:
--- Loads shortcuts/adapters/apple_shortcuts_native.lua over a file system and a
--- process layer the test drives. Unlike a real helper, the exit callback and the
--- settlement observers are separate calls, so each one is seen alone.
--- ==============================================================================

local M = {}

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Timings = require("core.timing.engine.timings")

M.CLI = "/usr/bin/shortcuts"
-- The app's launcher, beside which the helper is signed.
M.APP = require("core.text._generated.identifiers").product_names.app
M.LAUNCHER = "/owned/" .. M.APP
M.HELPER = "/owned/ErgoptiAutomationQuery"
M.ID = "11111111-1111-1111-1111-111111111111"

local OWNED = { "shortcuts.adapters.apple_shortcuts_native", "shortcuts.adapters.apple_shortcuts",
	"keyboard.adapters.karabiner.lease_helper", "core.process.adapters.shell_runner", "core.timing.engine.timings" }

--- The metadata of a system file.
--- @param changes table|nil Changed fields.
function M.file(changes)
	local value = { mode = "file", permissions = "r-xr-xr-x", dev = 1, ino = 12, uid = 0, gid = 0, size = 40,
		modification = 4, change = 5 }
	for key, change in pairs(changes or {}) do value[key] = change end
	return value
end

--- One process of the signed helper.
local function process(f, args, done, chunk)
	local task = { args = args, inputs = {}, observers = {}, starts = 0, closes = 0, stops = 0, physical = false,
		accepts_start = true, accepts_input = true, accepts_close = true, accepts_stop = true }
	function task.start()
		task.starts = task.starts + 1
		if f.on_start then f.on_start(task) end
		return task.accepts_start
	end
	function task.set_input(value) task.inputs[#task.inputs + 1] = value; return task.accepts_input end
	function task.close_input() task.closes = task.closes + 1; return task.accepts_close end
	function task.terminate() task.stops = task.stops + 1; return task.accepts_stop end
	function task.isSettled() return task.physical end
	function task.onSettled(callback) task.observers[#task.observers + 1] = callback; return true end
	--- One chunk of the protocol stream.
	function task.emit(stdout, stderr) return chunk(task, stdout, stderr) end
	--- The exit callback alone.
	function task.exit(code, stdout, stderr) task.physical = true; done(code, stdout or "", stderr or "") end
	--- The settlement observers alone.
	function task.settle()
		task.physical = true
		for _, callback in ipairs(task.observers) do callback() end
	end
	return task
end

--- Runs body over one fresh adapter.
--- @param body function fn(f) f = { native, tasks, files, wires, launcher }.
function M.with(body)
	helpers.with_fresh_modules(OWNED, function()
		local previous = _G.hs
		local f = { tasks = {}, wires = {}, launcher = function() return M.LAUNCHER end,
			files = { [M.CLI] = M.file(), [M.HELPER] = M.file({ ino = 13 }) } }
		package.loaded["core.timing.engine.timings"] = Timings
		package.loaded["keyboard.adapters.karabiner.lease_helper"] = { resolve = function() return f.launcher() end }
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(_, args, done, chunk)
			local task = process(f, args, done, chunk)
			f.tasks[#f.tasks + 1] = task
			if f.on_construct then f.on_construct(task) end
			if f.refuse_construction then return nil end
			return task
		end }
		local function read(path) return f.files[path] end
		_G.hs = { task = { new = function() end },
			base64 = { decode = function(value)
				if f.decode_error then error("not base64") end
				return f.wires[value]
			end },
			fs = { symlinkAttributes = read, attributes = read, pathToAbsolute = function(path) return path end } }
		local ok, failure = xpcall(function()
			f.native = require("shortcuts.adapters.apple_shortcuts_native")

			--- The packet a revalidation of the first shortcut expects.
			function f.packet(operation, changes)
				local data = { version = 1, nonce = 1, operation = operation or "revalidate", status = "observed",
					rows = Json.array({ { id = M.ID, name = "Resize", accepts_input = false } }), truncated = false }
				for key, value in pairs(changes or {}) do data[key] = value end
				return Json.encode(data)
			end

			--- Revalidates the first shortcut; the outcome is what the consumer is told.
			--- @return table|nil handle
			--- @return table outcome { calls, success, value, reason }
			function f.revalidate(admitted)
				local outcome = { calls = 0 }
				local handle = f.native.revalidate_program(M.CLI, { "run", M.ID }, function(success, value, reason)
					outcome.calls, outcome.success, outcome.value, outcome.reason = outcome.calls + 1, success, value, reason
				end, admitted or function() return true end)
				return handle, outcome
			end

			--- Discovers through the picker's owner; the reply is delivered by the owner.
			--- @return table outcome { calls, value, reason, accepted, refusal }
			function f.discover()
				local outcome = { calls = 0 }
				outcome.owner = assert(f.native.create())
				outcome.accepted, outcome.refusal = outcome.owner.discover(function(value, reason)
					outcome.calls, outcome.value, outcome.reason = outcome.calls + 1, value, reason
				end)
				return outcome, f.tasks[#f.tasks]
			end
			body(f)
		end, debug.traceback)
		_G.hs = previous
		if not ok then error(failure, 0) end
	end)
end

return M
