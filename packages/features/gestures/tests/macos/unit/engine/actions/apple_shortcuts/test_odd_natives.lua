--- tests/unit/gestures/engine/actions/apple_shortcuts/test_odd_natives.lua

--- ==============================================================================
--- MODULE: Odd Files, Identities and Output of the Shortcuts Tool (macOS)
--- DESCRIPTION:
--- An identity that hides a foreign field is refused, a path that is no file is
--- not resolved, a query that ended forgets who waited for it, and the output of
--- the tool is kept whatever word it holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local NativeFixture = require("tests.support.gestures.apple_shortcuts_native_fixture")
local OwnerFixture = require("tests.support.gestures.apple_shortcuts_owner_fixture")

local CLI = NativeFixture.CLI

helpers.describe("odd answers of the system (macOS)", function()
	helpers.it("refuse an identity whose foreign field stands for a missing one", function()
		local f = OwnerFixture.new()
		f.ports.identity = function()
			return setmetatable({ executable = CLI, note = "foreign" }, { __index = { token = "CLI" } })
		end
		local accepted, reason = f.owner.discover(function() end)
		helpers.assert_eq({ accepted, reason, #f.tasks }, { false, "identity_refused", 0 })
	end)

	helpers.it("resolve only the path of a file", function()
		NativeFixture.with(function(f)
			local resolved = 0
			_G.hs.fs.pathToAbsolute = function(path) resolved = resolved + 1; return path end
			f.files[CLI] = NativeFixture.file({ mode = "directory" })
			helpers.assert_nil(f.native.cli_identity())
			helpers.assert_eq(resolved, 0)
			f.files[CLI] = NativeFixture.file()
			helpers.assert_eq(f.native.cli_identity().executable, CLI)
			helpers.assert_true(resolved > 0, "a file is resolved")
		end)
	end)

	helpers.it("end a query whose helper answered before its start and exited during it", function()
		NativeFixture.with(function(f)
			local handle, outcome = f.revalidate()
			f.tasks[1].emit("Q1 REFUSED 5\n", "")
			helpers.assert_eq(outcome.calls, 0, "the process has not ended yet")
			f.on_start = function(task) task.settle() end
			handle.start()
			helpers.assert_eq({ outcome.calls, outcome.success, handle.isSettled() }, { 1, false, true })
			helpers.assert_eq(f.native.available(), true, "the next query is not held back")
		end)
	end)

	helpers.it("forget who waited for a query that ended", function()
		NativeFixture.with(function(f)
			f.wires.WIRE = f.packet()
			local handle, outcome = f.revalidate()
			local held, told = setmetatable({}, { __mode = "v" }), { count = 0 }
			do
				local payload = {}
				held.callback = function() told.count = told.count + 1; return payload end
			end
			handle.onSettled(held.callback)
			handle.start()
			f.tasks[1].emit("Q1 HELD\nQ1 DATA WIRE\nQ1 RETIRED 0\n", "")
			f.tasks[1].exit(0)
			collectgarbage()
			collectgarbage()
			helpers.assert_eq({ outcome.calls, told.count, handle.isSettled() }, { 1, 1, true })
			helpers.assert_nil(held.callback)
		end)
	end)
end)

--- Runs the stored shortcut over one process the test feeds.
--- @param feed function fn(chunk, exit) plays the tool.
--- @return table run As the transport filled it.
local function run_tool(feed)
	local run = { max_bytes = 100, timeout_sec = 60 }
	helpers.with_fresh_modules({ "shortcuts.adapters.apple_shortcuts_cli", "core.process.adapters.shell_runner",
		"core.events.timer_scheduler", "shortcuts.adapters.apple_shortcuts_native" }, function()
		local chunk, exit
		package.loaded["shortcuts.adapters.apple_shortcuts_native"] = { cli_identity = function() return {} end }
		package.loaded["core.events.timer_scheduler"] = { after = function() return {}, true end, cancel = function() end }
		package.loaded["core.process.adapters.shell_runner"] = { spawn = function(_, _, on_exit, on_chunk)
			exit, chunk = on_exit, on_chunk
			return { start = function() return true end, terminate = function() return true end,
				isSettled = function() return false end, onSettled = function() return true end }
		end }
		local ports = require("shortcuts.adapters.apple_shortcuts_cli").ports(function() return run end)
		local scalar = Json.encode({ version = 1, executable = CLI, arguments = Json.array({ "run", NativeFixture.ID }) })
		helpers.assert_eq(ports.invoke(scalar, nil, function() end).start(), true)
		feed(chunk, exit)
	end)
	return run
end

helpers.describe("the error output of the tool (macOS)", function()
	helpers.it("is kept whole when a chunk is a single word", function()
		local run = run_tool(function(chunk, exit)
			for _, word in ipairs({ "file", " ", "mutated", "" }) do chunk(nil, "", word) end
			exit(1, "", "\n")
		end)
		helpers.assert_eq({ run.code, run.stderr, run.overflow }, { 1, "file mutated\n", false })
	end)
end)
