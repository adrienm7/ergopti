--- tests/unit/ai/engine/streaming/test_streaming_handler_flickering_runtime.lua

--- ==============================================================================
--- MODULE: Streaming Handler: a runtime that closes between two reads
--- DESCRIPTION:
--- The engine's runtime answer is not a plain memory read: while the Ollama
--- daemon is being recovered, each read may run one more restart attempt, so two
--- reads in a row can differ. One closed answer ends the callback that met it:
--- it publishes no row, reports no end of request and counts no failure.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.api.streaming_handler_fixture")

local eq = helpers.assert_eq
local prediction, texts = Fixture.prediction, Fixture.texts

--- Answers « closed » once, on the given read counted from now.
--- @param f table Fixture.
--- @param read number Position of the closed answer.
local function close_on_read(f, read)
	local reads = 0
	f.runtime_answer = function()
		reads = reads + 1
		return reads ~= read
	end
end

--- Runs a scenario whose runtime answers can be scripted.
--- @param body function Receives the fixture.
local function with_runtime(body)
	local live
	Fixture.with_handler({ context = { runtime_available = function()
		return live == nil or live.runtime_answer == nil or live.runtime_answer()
	end } }, function(f)
		live = f
		body(f)
	end)
end

helpers.describe("streaming handler: a runtime that closes between two reads", function()
	helpers.it("publishes no final row once a read after the timer reset is closed", function()
		with_runtime(function(f)
			f.hooks.reset = function() close_on_read(f, 1); return true end
			f.success({ prediction("one") }, 5, true)
			eq(texts(f.pending.value), "")
			eq(f.visible.value, false)
			eq({ f.marks, f.terminals, #f.finals }, { 0, 0, 0 })
			eq(f.logged("success", "prediction(s) received"), 0)
		end)
	end)

	for read = 1, 2 do
		helpers.it("publishes no final row when read " .. read .. " after the timing line is closed", function()
			with_runtime(function(f)
				f.hooks.mark = function() close_on_read(f, read); return true end
				f.success({ prediction("one") }, 5, true)
				eq(texts(f.pending.value), "")
				eq(f.visible.value, false)
				eq({ #f.suggested, f.terminals, #f.finals }, { 0, 0, 0 })
			end)
		end)

		helpers.it("reports no failed request when read " .. read .. " after the timing line is closed", function()
			with_runtime(function(f)
				f.visible.value = true
				f.pending.value = { prediction("older") }
				f.hooks.mark = function() close_on_read(f, read); return true end
				f.fail()
				eq(f.terminals, 0)
				eq(f.logged("warn", "LLM request failed"), 0)
			end)
		end)

		helpers.it("ignores a partial answer met by a closed read " .. read, function()
			with_runtime(function(f)
				f.partial("one")
				close_on_read(f, read)
				f.partial("another text")
				eq(f.logged("warn", "broke the cumulative-prefix contract"), 0)
				f.partial("one two")
				eq(#f.shows, 2, "the stream goes on from its last accepted text")
			end)
		end)

		helpers.it("does not count a failure met by a closed read " .. read, function()
			with_runtime(function(f)
				close_on_read(f, read)
				f.fail()
				f.runtime_answer = nil
				for _ = 1, 3 do f.fail() end
				eq(f.logged("warn", "Repeated LLM failures"), 0)
				f.fail()
				eq(f.logged("warn", "Repeated LLM failures"), 1)
			end)
		end)
	end
end)

return true
