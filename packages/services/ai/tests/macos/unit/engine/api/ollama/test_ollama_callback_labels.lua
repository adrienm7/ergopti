--- tests/unit/ai/engine/api/ollama/test_ollama_callback_labels.lua

--- ==============================================================================
--- MODULE: Ollama Callback Labels
--- DESCRIPTION:
--- A caller's callback that raises is contained and logged under the name of
--- the callback it was, at every place the client hands an answer back.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
package.loaded["tests.support.ai.ollama.ollama_raised_callbacks"] = nil
local Raised = require("tests.support.ai.ollama.ollama_raised_callbacks")
local World, raising, raised = Raised.World, Raised.raising, Raised.names

--- Sends one buffered batch request whose callbacks raise.
local function batch(world)
	world.api.fetch_batch("typed context", "context", "llama3:1b", 0.4, 8, 1,
		{ system = "Continue." }, raising, raising, nil, false, nil)
	return world.infer
end

--- Starts one stream whose callbacks raise.
local function stream(world)
	world.api.fetch_batch("typed context", "context", "llama3:1b", 0.4, 8, 1,
		{ system = "Continue." }, raising, raising, nil, true, function() end)
end

helpers.describe("Ollama availability callback names", function()
	local cases = {
		{ label = "an unreachable server", name = "on_missing", response = { status = 500 } },
		{ label = "a listed model", name = "on_available", response = World.tags("llama3:1b") },
		{ label = "an unlisted model", name = "on_missing", response = World.tags("other") },
		{ label = "an unreadable list", name = "on_missing", response = { status = 200, body = "[" } },
	}
	for _, case in ipairs(cases) do
		helpers.it("names the callback of " .. case.label, function()
			helpers.assert_eq(raised(function(world)
				world.api.check_availability("llama3:1b", raising, raising)
				world.check.answer(case.response)
			end), { case.name })
		end)
	end
end)

helpers.describe("Ollama buffered callback names", function()
	local cases = {
		{ label = "an HTTP error", name = "on_fail", response = { status = 500, body = "" } },
		{ label = "an unreadable body", name = "on_fail", response = { status = 200, body = "{" } },
		{ label = "a scalar body", name = "on_fail", response = { status = 200, body = "3" } },
		{ label = "a body without a message", name = "on_fail", response = { status = 200, body = "{}" } },
		{ label = "an empty answer", name = "on_fail", response = World.chat("") },
		{ label = "an answer", name = "on_success", response = World.chat("typed context goes on") },
	}
	for _, case in ipairs(cases) do
		helpers.it("names the callback of " .. case.label, function()
			helpers.assert_eq(raised(function(world)
				batch(world).answer(case.response)
			end), { case.name })
		end)
	end

	helpers.it("names the raw reader", function()
		helpers.assert_eq(raised(function(world)
			world.api.request_raw("m", "plain", "typed", "", 0.2, 9, raising, raising)
			world.infer.answer(World.chat("free text"))
		end), { "on_raw" })
	end)

	helpers.it("names the failure callback of an unencodable request", function()
		helpers.assert_eq(raised(function(world)
			world.encode_error = "SCRIPTED"
			batch(world)
		end), { "on_fail" })
		helpers.assert_eq(raised(function(world)
			world.encode_error = "SCRIPTED"
			stream(world)
		end), { "on_fail" })
	end)
end)

helpers.describe("Ollama inventory callback names", function()
	local cases = {
		{ label = "a refresh", name = "on_done", run = function(world) world.api.refresh_local_models(raising) end },
		{ label = "a model check", name = "on_result",
			run = function(world) world.api.verify_local_model("llama3:1b", raising) end },
	}
	for _, case in ipairs(cases) do
		for _, response in ipairs({ World.tags("llama3:1b"), { status = 500, body = "" } }) do
			helpers.it("names the callback of " .. case.label .. " answered " .. response.status, function()
				helpers.assert_eq(raised(function(world)
					case.run(world)
					world.listing.answer(response)
				end), { case.name })
			end)
		end
	end
end)

return true
