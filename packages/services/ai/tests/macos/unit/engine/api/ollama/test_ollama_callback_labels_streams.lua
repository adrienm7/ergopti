--- tests/unit/ai/engine/api/ollama/test_ollama_callback_labels_streams.lua

--- ==============================================================================
--- MODULE: Ollama Callback Labels — Streams And Whole Requests
--- DESCRIPTION:
--- A raising callback of a stream, or of a request whose body the caller wrote,
--- is reported under its own name on every way the request can end.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
package.loaded["tests.support.ai.ollama.ollama_raised_callbacks"] = nil
local Raised = require("tests.support.ai.ollama.ollama_raised_callbacks")
local World, raising, raised = Raised.World, Raised.raising, Raised.names

--- Starts one stream whose callbacks raise.
local function stream(world)
	world.api.fetch_batch("typed context", "context", "llama3:1b", 0.4, 8, 1,
		{ system = "Continue." }, raising, raising, nil, true, raising)
	return world.tasks[#world.tasks]
end

--- Ends one curl task as ShellRunner does.
local function finish(task, code, remaining)
	task.settled = true
	task.on_done(code, remaining or "", "")
end

helpers.describe("Ollama stream callback names", function()
	helpers.it("names the failure callback of a transport error and of an empty stream", function()
		for _, code in ipairs({ 28, 0 }) do
			helpers.assert_eq(raised(function(world) finish(stream(world), code) end), { "on_fail" })
		end
	end)

	helpers.it("names the partial and success callbacks of a finished stream", function()
		helpers.assert_eq(raised(function(world)
			local task = stream(world)
			task.on_chunk(task, World.record("typed context goes on", false))
			finish(task, 0, World.record("", true))
		end), { "on_partial", "on_success" })
	end)

	helpers.it("names the failure callback of a payload that cannot be allocated", function()
		helpers.assert_eq(raised(function(world)
			world.allocation = { nil, "SCRIPTED_ALLOCATION" }
			stream(world)
		end), { "on_fail" })
	end)

	helpers.it("names the failure callback of a curl that cannot be created or started", function()
		helpers.assert_eq(raised(function(world)
			world.on_spawn = function() return nil end
			stream(world)
		end), { "on_fail" })
		helpers.assert_eq(raised(function(world)
			world.on_spawn = function(task)
				task.on_start = function() return false end
				return task
			end
			stream(world)
		end), { "on_fail" })
	end)
end)

helpers.describe("Ollama whole request callback names", function()
	--- Sends one chat request and lists the given models for it.
	local function chat(world, listed)
		world.api.request_chat({ model = "llama3:1b" }, raising, raising)
		world.vision.answer(listed or World.tags("llama3:1b"))
	end

	local cases = {
		{ label = "a refused listing", name = "on_fail", run = function(world) chat(world, { status = 500, body = "" }) end },
		{ label = "an absent model", name = "on_fail", run = function(world) chat(world, World.tags("other")) end },
		{ label = "an HTTP refusal", name = "on_fail", run = function(world)
			chat(world); world.vision.answer({ status = 500, body = "" })
		end },
		{ label = "an empty answer", name = "on_fail", run = function(world)
			chat(world); world.vision.answer(World.chat(""))
		end },
		{ label = "an answer", name = "on_text", run = function(world)
			chat(world); world.vision.answer(World.chat("hello"))
		end },
		{ label = "a body that cannot be encoded", name = "on_fail", run = function(world)
			world.encode_error = "SCRIPTED"
			world.api.request_chat({ model = "llama3:1b" }, raising, raising)
		end },
	}
	for _, case in ipairs(cases) do
		helpers.it("names the callback of " .. case.label, function()
			helpers.assert_eq(raised(case.run), { case.name })
		end)
	end
end)

return true
