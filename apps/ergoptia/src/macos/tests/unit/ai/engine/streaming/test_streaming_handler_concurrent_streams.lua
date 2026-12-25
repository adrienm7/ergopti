--- tests/unit/ai/engine/streaming/test_streaming_handler_concurrent_streams.lua

--- ==============================================================================
--- MODULE: Streaming Handler Concurrent Candidates and Withdrawals
--- DESCRIPTION:
--- Several candidates may stream at once: each keeps its own row and its own
--- prefix state until it finishes or fails. A failed stream's rows leave the offer
--- at once, so Tab can never type an abandoned answer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.api.streaming_handler_fixture")

local eq = helpers.assert_eq
local texts, prediction = Fixture.texts, Fixture.prediction

local function stream() return { concurrent = true } end

helpers.describe("streaming handler: concurrent candidates", function()
	helpers.it("keeps one growing row per stream, in arrival order", function()
		Fixture.with_handler(nil, function(f)
			local first, second = stream(), stream()
			f.partial("one", first)
			f.partial("two", second)
			eq(texts(f.pending.value), " one| two")
			f.partial("one", first)
			eq(#f.shows, 2, "another stream's snapshot must not make this one look new")
			f.partial("one grows", first)
			eq(texts(f.pending.value), " one grows| two")
			eq(#f.shows, 3)
			f.partial("one grows", first)
			eq(#f.shows, 3, "an unchanged snapshot must not repaint")
		end)
	end)

	helpers.it("closes only the stream that broke its prefix", function()
		Fixture.with_handler(nil, function(f)
			local first, second = stream(), stream()
			f.partial("one", first)
			f.partial("rewritten", first)
			f.partial("one again", first)
			eq(#f.shows, 1)
			eq(f.logged("warn", "Streaming partial broke the cumulative-prefix contract"), 1)
			f.partial("two", second)
			eq(texts(f.pending.value), " one| two")
		end)
	end)

	helpers.it("filters the reasoning of each stream on its own", function()
		Fixture.with_handler(nil, function(f)
			local first, second = stream(), stream()
			f.partial("<think>hidden", first)
			f.partial("visible", second)
			eq(texts(f.pending.value), " visible")
			f.partial("<think>hidden</think>answer", first)
			eq(texts(f.pending.value), " answer| visible")
		end)
	end)

	helpers.it("forgets a finished stream without repainting", function()
		Fixture.with_handler(nil, function(f)
			local first, second = stream(), stream()
			f.partial("one", first)
			f.partial("two", second)
			f.partial(true, first)
			eq(#f.shows, 2)
			eq(texts(f.pending.value), " one| two", "its row stays until its answer replaces it")
			f.partial("two more", second)
			eq(texts(f.pending.value), " two more")
		end)
	end)

	helpers.it("ignores the finish mark of a sequential stream", function()
		Fixture.with_handler(nil, function(f)
			local identity = {}
			f.partial("one", identity)
			f.partial(true, identity)
			f.partial("one more", identity)
			eq(#f.shows, 2)
			eq(#f.loadings, 0)
			eq(texts(f.pending.value), " one more")
		end)
	end)

	helpers.it("lets a failure forget every live stream", function()
		Fixture.with_handler(nil, function(f)
			f.partial("one", stream())
			f.fail()
			f.success({ prediction(" answer") }, 1, false)
			eq(texts(f.pending.value), " answer")
		end)
	end)

end)

helpers.describe("streaming handler: finished answers beside concurrent candidates", function()
	helpers.it("shows finished answers beside the rows still streaming", function()
		Fixture.with_handler(nil, function(f)
			local first, second, third = stream(), stream(), stream()
			f.partial("one", first)
			f.partial("two", second)
			f.partial("answer", third)
			f.partial(true, first)
			f.success({ prediction(" answer") }, 1, false)
			eq(texts(f.pending.value), " answer| two",
				"a streaming row that repeats a finished answer is not offered twice")
			eq(f.pending.value[2]._is_stream_placeholder, true)
			eq(f.last_show().loading_text, "◐ Enrichissement… 2/3")
		end)
	end)

	helpers.it("offers two streams showing the same text once beside an answer", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.parse = function(block) return { to_type = " " .. block, nw = "same" } end
			f.partial("one", stream())
			f.partial("two", stream())
			eq(#f.pending.value, 2)
			f.success({ prediction(" answer") }, 1, false)
			eq(texts(f.pending.value), " answer| one")
		end)
	end)
end)

helpers.describe("streaming handler: withdrawing a failed concurrent stream", function()
	helpers.it("takes only its row off offer with the streaming view", function()
		Fixture.with_handler(nil, function(f)
			local first, second = stream(), stream()
			f.partial("one", first)
			f.partial("two", second)
			table.insert(f.pending.value, 1, prediction(" done"))
			f.index = 9
			f.partial(false, first)
			eq(texts(f.pending.value), " done| two")
			eq(#f.shows, 3)
			local view = f.last_show()
			eq(view.predictions, f.pending.value)
			Fixture.assert_streaming_view(f, view, 2)
			eq(f.visible.value, true)
			f.partial("two more", second)
			eq(texts(f.pending.value), " done| two more", "the withdrawn stream must not come back")
		end)
	end)

	for _, case in ipairs({ { index = false, shown = 1 }, { index = 0, shown = 1 }, { index = 2, shown = 2 } }) do
		helpers.it("keeps the cursor in range from index " .. tostring(case.index), function()
			Fixture.with_handler(nil, function(f)
				local first = stream()
				f.partial("one", first)
				f.partial("two", stream())
				f.partial("three", stream())
				f.index = case.index or nil
				f.partial(false, first)
				eq(f.last_show().current_index, case.shown)
			end)
		end)
	end

	helpers.it("ignores a stream it never saw or already dropped", function()
		Fixture.with_handler(nil, function(f)
			local first = stream()
			f.partial("one", first)
			f.partial(false, stream())
			f.partial(true, first)
			f.partial(false, first)
			eq(#f.shows, 1)
			eq(#f.loadings, 0)
			eq(texts(f.pending.value), " one")
		end)
	end)

	helpers.it("returns to the loading surface when nothing is left", function()
		Fixture.with_handler(nil, function(f)
			local first = stream()
			f.partial("one", first)
			f.partial(false, first)
			eq(#f.shows, 1)
			eq(#f.loadings, 1)
			eq(f.loadings[1].n, 3)
			eq(f.loadings[1][1], "llm.generating")
			eq(f.loadings[1][2], "preview")
			eq(f.loadings[1][3], "tint:ai_loading")
			eq(#f.pending.value, 0)
			eq(f.visible.value, false)
		end)
	end)
end)

helpers.describe("streaming handler: withdrawing a failed sequential stream", function()
	helpers.it("removes its rows, keeps finished ones and accepts the same identity again", function()
		Fixture.with_handler(nil, function(f)
			local identity = {}
			f.pending.value = { prediction(" done") }
			f.partial("one", identity)
			f.partial("broken", identity)
			f.partial(false, identity)
			eq(texts(f.pending.value), " done")
			eq(texts(f.last_show().predictions), " done")
			f.partial("<think>retry</think>answer")
			eq(texts(f.pending.value), " done| answer", "the retry starts from an empty prefix")
		end)
	end)

	helpers.it("discards the reasoning state of the withdrawn stream", function()
		Fixture.with_handler(nil, function(f)
			f.partial("one<think>hidden")
			f.partial(false)
			eq(#f.loadings, 1)
			f.partial("answer")
			eq(texts(f.pending.value), " answer")
			eq(f.parsed[#f.parsed].block, "answer")
		end)
	end)

	helpers.it("ignores the late failure of an older identity", function()
		Fixture.with_handler(nil, function(f)
			local older, current = {}, {}
			f.partial("one", older)
			f.partial("two", current)
			f.partial(false, older)
			eq(#f.loadings, 0)
			eq(texts(f.pending.value), " two")
			f.partial("two more", current)
			eq(texts(f.pending.value), " two more")
		end)
	end)

	helpers.it("forgets the identity it withdrew", function()
		Fixture.with_handler(nil, function(f)
			local identity = {}
			f.partial("one", identity)
			f.partial(false, identity)
			f.partial("two")
			f.partial(false, identity)
			eq(#f.loadings, 1, "the identity is already gone, so its second failure is stale")
			eq(texts(f.pending.value), " two")
		end)
	end)

end)

helpers.describe("streaming handler: a withdrawal that must leave the surface alone", function()
	helpers.it("repaints nothing when the stream had no row", function()
		Fixture.with_handler(nil, function(f)
			f.pending.value = { prediction(" done") }
			f.visible.value = true
			f.partial(false)
			eq(#f.shows, 0)
			eq(#f.loadings, 0)
			eq(f.visible.value, true)
		end)
	end)

	for _, concurrent in ipairs({ true, false }) do
		helpers.it("leaves the final answer alone, concurrent = " .. tostring(concurrent), function()
			Fixture.with_handler(nil, function(f)
				local identity = { concurrent = concurrent }
				f.partial("one", identity)
				f.success({ prediction(" final"), }, 1, true)
				f.pending.value = { prediction(" final", { _is_stream_placeholder = true }) }
				f.partial(false, identity)
				eq(texts(f.pending.value), " final")
				eq(#f.loadings, 0)
			end)
		end)
	end

	for _, surface in ipairs({ "show", "loading" }) do
		helpers.it("keeps the rows when the " .. surface .. " repaint is refused", function()
			Fixture.with_handler(nil, function(f)
				if surface == "show" then f.pending.value = { prediction(" done") } end
				f.partial("one")
				local before = texts(f.pending.value)
				f.hooks[surface] = function() return false end
				f.partial(false)
				eq(texts(f.pending.value), before)
				eq(f.visible.value, true)
				eq(#f.ui_failures, 1)
				eq(f.ui_failures[1].stage, "stream withdrawal")
			end)
		end)
	end
end)
