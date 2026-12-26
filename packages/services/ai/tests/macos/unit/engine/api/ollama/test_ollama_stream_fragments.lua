--- tests/unit/ai/engine/api/ollama/test_ollama_stream_fragments.lua

--- ==============================================================================
--- MODULE: Ollama Stream Fragments
--- DESCRIPTION:
--- A record is reassembled whatever a piece of it reads, and text that is no
--- record fails the stream wherever it arrives, even a plain word.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

--- Runs one stream and returns how often it succeeded and failed.
--- @param feed function Receives (chunk) and returns the unread remainder.
local function outcome(feed)
	local ok, fail = World.recorder(), World.recorder()
	World.run(nil, function(world)
		world.api.fetch_batch("typed context", "context", "llama3:1b", 0.4, 8, 1,
			{ system = "Continue." }, ok.fn, fail.fn, nil, true, nil)
		local task = world.tasks[#world.tasks]
		local remaining = feed(function(text) task.on_chunk(task, text) end)
		task.settled = true
		task.on_done(0, remaining or "", "")
	end)
	return { #ok.calls, #fail.calls }, ok
end

helpers.describe("Ollama stream fragments", function()
	helpers.it("keeps a piece reading a whole word inside a record", function()
		local record = World.record("typed context goes mutated today", true)
		local first, second = record:match("^(.-)(mutated.*)$")
		local _, ok = outcome(function(chunk)
			chunk(first)
			chunk(second:sub(1, 7))
			chunk(second:sub(8))
		end)
		helpers.assert_true(ok.calls[1][1][1].to_type:find("mutated", 1, true) ~= nil)
	end)

	helpers.it("reassembles a record split around a whole word", function()
		local record = World.record("typed context goes mutated today", true)
		local first, second = record:match("^(.-)(mutated.*)$")
		helpers.assert_eq((outcome(function(chunk)
			chunk(first)
			chunk(second:sub(1, 7))
			chunk(second:sub(8))
		end)), { 1, 0 })
	end)

	helpers.it("fails on a line that is no record", function()
		helpers.assert_eq((outcome(function(chunk)
			chunk("mutated\n")
			chunk(World.record("typed context goes on", true))
		end)), { 0, 1 })
	end)

	helpers.it("fails on unread text that is no record", function()
		helpers.assert_eq((outcome(function(chunk)
			chunk(World.record("typed context goes on", true))
			return "mutated"
		end)), { 0, 1 })
	end)
end)

return true
