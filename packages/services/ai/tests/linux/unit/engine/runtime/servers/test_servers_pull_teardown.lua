--- tests/unit/ai/engine/runtime/servers/test_servers_pull_teardown.lua

--- ==============================================================================
--- MODULE: Ollama Pull Window Teardown Tests
--- DESCRIPTION:
--- Proves how a shutdown shows its cancellation and retires a window that answers
--- wrongly at any step.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.runtime.model_pull_world")
local run = World.run

--- Answers the window's session from a scripted list, then as the window does.
local function sessions(world, answers)
	world.session_id = function(original)
		if #answers == 0 then return original() end
		local answer = table.remove(answers, 1)
		if answer == "raise" then error("window gone") end
		if answer == "nil" then return nil end
		return answer
	end
end

helpers.describe("Ollama pull window teardown", function()
	helpers.it("a plain cancellation leaves the window to its owner", function()
		run(function(Download, world)
			world.start()
			helpers.assert_eq(Download.cancel(), true)
			helpers.assert_nil(world.window.retire_calls)
			helpers.assert_eq(#world.window.completions, 0)
			helpers.assert_eq(world.logged("error", ""), 0, "neither observer nor holder was given")
		end)
	end)

	helpers.it("a repeated cancellation is refused as long as the window cannot be read or refuses", function()
		run(function(Download, world)
			world.start()
			sessions(world, { "raise" })
			helpers.assert_eq(Download.shutdown(), false)
			for step = 1, 3 do
				local answers = {}
				for index = 1, step - 1 do answers[index] = 11 end
				answers[step] = "raise"
				sessions(world, answers)
				helpers.assert_eq(Download.cancel(), false, "step " .. step)
			end
			world.session_id = nil
			world.window.complete_refused = true
			helpers.assert_eq(Download.cancel(), false)
			world.window.complete_refused, world.window.retire_refused = false, true
			helpers.assert_eq(Download.cancel(), false)
			sessions(world, { 11, "raise" })
			helpers.assert_eq(Download.cancel(), false, "the retirement could not be read back")
			world.window.retire_refused = false
			helpers.assert_eq(Download.cancel(), true)
		end)
	end)

	helpers.it("a cancellation finished from inside the session read is not repeated", function()
		for _, outer in ipairs({ "shutdown", "cancel" }) do
			run(function(Download, world)
				world.start()
				sessions(world, { "raise" })
				Download.shutdown()
				local nested
				world.session_id = function(original)
					world.session_id = nil
					nested = Download.cancel()
					return original()
				end
				helpers.assert_eq(Download[outer](), false)
				helpers.assert_eq(nested, true)
				helpers.assert_eq(world.window.retire_calls, 1)
				helpers.assert_eq(#world.window.completions, 1)
			end)
		end
	end)

	helpers.it("a cancellation whose wording cannot be read shows nothing and keeps the pull", function()
		run(function(Download, world)
			world.start()
			local I18n = require("core.i18n.engine.i18n")
			local get = I18n.get
			I18n.get = function() error("catalogue") end
			local ok, ended = pcall(Download.shutdown)
			I18n.get = get
			helpers.assert_eq({ ok, ended }, { true, false })
			helpers.assert_eq(#world.window.completions, 0)
			helpers.assert_eq(Download.shutdown(), true)
		end)
	end)
end)

helpers.describe("Ollama pull window teardown (2)", function()
	helpers.it("a finished pull's window is retired by the shutdown", function()
		run(function(Download, world)
			world.start()
			world.frame({ status = "success" })
			world.done({ ok = true })
			helpers.assert_eq(Download.shutdown(), true)
			helpers.assert_eq(world.window.retired_session, 11)
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_eq(world.logged("error", ""), 0, "no observer was set")
		end)
	end)

	helpers.it("a session read that fails or answers no serial keeps the pull at every step", function()
		for _, bad in ipairs({ "raise", "x", 0, -1, 1.5 }) do
			for step = 1, 4 do
				run(function(Download, world)
					world.start()
					local answers = {}
					for index = 1, step - 1 do answers[index] = 11 end
					answers[step] = bad
					sessions(world, answers)
					helpers.assert_eq(Download.shutdown(), false, tostring(bad) .. " at step " .. step)
					helpers.assert_eq(Download.is_active(), true)
					helpers.assert_eq(#world.window.completions, step > 2 and 1 or 0)
					helpers.assert_eq(world.window.retire_calls, step > 3 and 1 or nil)
					helpers.assert_eq(Download.shutdown(), true, "a later healthy read ends it")
					-- A completion whose session could not be read back may be shown again.
					if step ~= 3 then helpers.assert_eq(#world.window.completions, 1, "the cancellation is shown once") end
					helpers.assert_eq(world.window.retired_session, 11)
				end)
			end
		end
	end)

	helpers.it("a window that vanished meanwhile needs no more presentation", function()
		run(function(Download, world)
			world.start()
			sessions(world, { "nil" })
			helpers.assert_eq(Download.shutdown(), true)
			helpers.assert_eq(#world.window.completions, 0)
			helpers.assert_nil(world.window.retire_calls)
		end)
		run(function(Download, world)
			world.start()
			sessions(world, { 11, 11, "nil" })
			helpers.assert_eq(Download.shutdown(), true)
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_nil(world.window.retire_calls)
		end)
		for _, gone in ipairs({ "nil", 12 }) do
			run(function(Download, world)
				world.start()
				world.window.retire_refused = true
				sessions(world, { 11, 11, 11, gone })
				helpers.assert_eq(Download.shutdown(), true, "the refused window is gone anyway")
				helpers.assert_eq(world.window.retire_calls, 1)
			end)
		end
	end)
end)

helpers.describe("Ollama pull window teardown (3)", function()
	helpers.it("a raising completion or retirement is no acknowledgement while the window lives", function()
		for _, name in ipairs({ "complete", "retire" }) do
			run(function(Download, world)
				world.start()
				world[name] = function() error("window " .. name) end
				helpers.assert_eq(Download.shutdown(), false)
				helpers.assert_eq(Download.is_active(), true)
				world[name] = nil
				helpers.assert_eq(Download.shutdown(), true)
				helpers.assert_eq(world.window.retired_session, 11)
			end)
		end
	end)

	helpers.it("a teardown re-entered from the window is refused, then the outer one ends", function()
		for _, name in ipairs({ "complete", "retire" }) do
			run(function(Download, world)
				world.start()
				local nested = {}
				world[name] = function(original, ...)
					nested[#nested + 1] = Download.shutdown()
					return original(...)
				end
				helpers.assert_eq(Download.shutdown(), true)
				helpers.assert_eq(nested, { false })
				helpers.assert_eq(world.window.retire_calls, 1)
			end)
		end
	end)

	helpers.it("a failed pull already shown is only retired", function()
		run(function(Download, world)
			world.start()
			world.done({ ok = false })
			helpers.assert_eq(Download.shutdown(), true)
			helpers.assert_eq(#world.window.completions, 1)
			helpers.assert_eq(world.window.retired_session, 11)
			helpers.assert_eq(world.shown().on_retry(), false)
			helpers.assert_eq(Download.shutdown(), true)
			helpers.assert_eq(world.window.retire_calls, 1)
		end)
	end)
end)
