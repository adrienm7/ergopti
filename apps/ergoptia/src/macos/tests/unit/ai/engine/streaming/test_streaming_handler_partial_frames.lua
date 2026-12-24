--- tests/unit/ai/engine/streaming/test_streaming_handler_partial_frames.lua

--- ==============================================================================
--- MODULE: Streaming Handler Partial Frames
--- DESCRIPTION:
--- Pins what one interim snapshot paints: which raw answers are drawn, which rows
--- they become, the exact tooltip view, and the cumulative-prefix contract that
--- decides whether a snapshot may repaint the live surface.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.api.streaming_handler_fixture")

local eq = helpers.assert_eq
local texts, prediction = Fixture.texts, Fixture.prediction

helpers.describe("streaming handler: when the partial callback exists", function()
	for _, case in ipairs({
		{ name = "streaming off", streaming = false, multi = true, offered = false },
		{ name = "multi reveal off", streaming = true, multi = false, offered = false },
		{ name = "both on", streaming = true, multi = true, offered = true },
	}) do
		helpers.it("offers it only with " .. case.name .. " = " .. tostring(case.offered), function()
			Fixture.with_handler({ context = {
				is_streaming_enabled = case.streaming, is_streaming_multi_enabled = case.multi,
			} }, function(f)
				eq(type(f.partial), case.offered and "function" or "nil")
				eq(type(f.success), "function")
				eq(type(f.fail), "function")
			end)
		end)
	end
end)

helpers.describe("streaming handler: the view of a partial frame", function()
	helpers.it("paints one placeholder row with the streaming view", function()
		Fixture.with_handler(nil, function(f)
			f.partial("answer")
			eq(#f.shows, 1)
			local view = f.last_show()
			eq(#view.predictions, 1)
			eq(helpers.deep_equal(view.predictions[1], {
				to_type = " answer", deletes = 3, rewrite = "span", chunks = {}, nw = "answer",
				has_corrections = false, disable_bold = true, _is_stream_placeholder = true,
			}), true)
			eq(view.current_index, 1)
			eq(view.enabled, "preview")
			eq(view.info_bar, "streaming bar")
			eq(view.shortcut_modifier, nil)
			eq(view.indent, 4)
			eq(view.navigation_modifiers, f.context.navigation_mods)
			eq(view.background_color, "tint:ai_prediction")
			eq(view.loading_text, "…")
			eq(view.reserved_count, 3)
			eq(view.session_id, 7)
			eq(view.commit_guard(), true)
			f.runtime = false
			eq(view.commit_guard(), false, "a runtime closed after the paint started must refuse the commit")
			f.runtime = true
			f.supersede()
			eq(view.commit_guard(), false)
			eq(f.pending.value, view.predictions)
			eq(f.visible.value, true)
			eq(#f.ui_failures, 0)
		end)
	end)

	helpers.it("parses each separated block against the typed text", function()
		Fixture.with_handler(nil, function(f)
			f.partial(" one \n===\n===two")
			eq(#f.parsed, 2)
			eq(f.parsed[1].buffer, "typed buffer")
			eq(f.parsed[1].tail, "typed tail")
			eq(f.parsed[1].block, "one")
			eq(f.parsed[2].block, "two")
			eq(texts(f.pending.value), " one| two")
		end)
	end)

	helpers.it("hands a snapshot made of separators only to the parser whole", function()
		Fixture.with_handler(nil, function(f)
			f.partial("===")
			eq(#f.parsed, 1)
			eq(f.parsed[1].block, "===")
		end)
	end)

	for _, case in ipairs({
		{ index = false, shown = 1 }, { index = 0, shown = 1 }, { index = 1, shown = 1 },
		{ index = 2, shown = 2 }, { index = 9, shown = 2 },
	}) do
		helpers.it("keeps the cursor inside two rows from index " .. tostring(case.index), function()
			Fixture.with_handler(nil, function(f)
				f.index = case.index or nil
				f.partial("one===two")
				eq(f.last_show().current_index, case.shown)
			end)
		end)
	end
end)

helpers.describe("streaming handler: which blocks become rows", function()
	for _, case in ipairs({
		{ name = "next words", result = { to_type = " typed", nw = "shown" }, shown = "shown" },
		{ name = "the typed text without next words", result = { to_type = " typed", nw = "" }, shown = " typed" },
		{ name = "the typed text for foreign next words", result = { to_type = " typed", nw = 5 }, shown = " typed" },
		{ name = "nothing for blank next words", result = { to_type = " typed", nw = " \t" } },
		{ name = "nothing without any text", result = { nw = "" } },
		{ name = "nothing for a refused block", result = false },
	}) do
		helpers.it("displays " .. case.name, function()
			Fixture.with_handler(nil, function(f)
				f.hooks.parse = function() return case.result or nil end
				f.partial("block")
				eq(#f.parsed, 1)
				eq(#f.shows, case.shown and 1 or 0)
				if case.shown then
					eq(f.pending.value[1].nw, case.shown)
				else
					eq(#f.pending.value, 0)
					eq(f.visible.value, false)
				end
			end)
		end)
	end

	helpers.it("skips a raising block and a noise block but keeps their neighbour", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.parse = function(block)
				if block == "broken" then error("parser refused") end
				return { to_type = " " .. block, nw = block }
			end
			f.hooks.noise = function(text) return text == " noise" end
			f.partial("broken===noise===kept")
			eq(texts(f.pending.value), " kept")
			eq(#f.noise, 2, "a block that did not parse must not reach the noise gate")
			eq(f.noise[2].text, " kept")
			eq(f.noise[2].prediction.nw, "kept")
		end)
	end)

	helpers.it("keeps finished rows, drops older placeholders and repeated texts", function()
		Fixture.with_handler(nil, function(f)
			f.pending.value = {
				prediction(" done"), prediction(" stale", { _is_stream_placeholder = true }), prediction(""),
			}
			f.partial("done===fresh===fresh")
			eq(texts(f.pending.value), " done|| fresh")
		end)
	end)

	helpers.it("never merges rows that type nothing", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.parse = function(block)
				local row = { to_type = "", nw = block }
				if block == "nil" then row.to_type = nil end
				return row
			end
			f.pending.value = { prediction(""), { nw = "finished without typed text" } }
			f.partial("one===two===nil===nil")
			eq(#f.pending.value, 6)
		end)
	end)

	helpers.it("ignores blank and foreign snapshots without consuming the prefix", function()
		Fixture.with_handler(nil, function(f)
			f.partial(" \n")
			f.partial(12)
			f.partial({})
			f.partial("answer")
			eq(#f.shows, 1)
			eq(f.parsed[1].block, "answer")
			eq(f.logged("warn", "cumulative-prefix"), 0)
		end)
	end)

	helpers.it("draws nothing while only hidden reasoning has arrived", function()
		Fixture.with_handler(nil, function(f)
			f.partial("<think>secret</think> ")
			eq(#f.parsed, 0)
			eq(#f.shows, 0)
			f.partial("<think>secret</think> answer")
			eq(f.parsed[1].block, "answer")
		end)
	end)
end)

helpers.describe("streaming handler: the cumulative-prefix contract", function()
	helpers.it("repaints growing text only, never an unchanged snapshot", function()
		Fixture.with_handler(nil, function(f)
			f.partial("an")
			f.partial("an")
			f.partial("answer")
			eq(#f.shows, 2)
			eq(f.parsed[2].block, "answer")
		end)
	end)

	helpers.it("closes a stream whose snapshot stops extending the previous one", function()
		Fixture.with_handler(nil, function(f)
			local stream = {}
			f.partial("answer", stream)
			f.partial("other", stream)
			f.partial("answer again", stream)
			eq(#f.shows, 1)
			eq(f.logged("warn", "Streaming partial broke the cumulative-prefix contract"), 1)
		end)
	end)

	helpers.it("restarts under a new identity, even after a broken stream", function()
		Fixture.with_handler(nil, function(f)
			f.partial("<think>one", {})
			f.partial("broken", nil)
			f.partial("second", {})
			eq(#f.shows, 1)
			eq(f.parsed[1].block, "second", "the reasoning state of the previous stream must not leak")
			eq(f.logged("warn", "cumulative-prefix"), 1, "a missing identity continues the current stream")
		end)
	end)

	helpers.it("replaces the row of the previous sequential stream", function()
		Fixture.with_handler(nil, function(f)
			f.partial("one", { concurrent = "yes" })
			f.partial("two", "stream-name")
			eq(texts(f.pending.value), " two", "only concurrent == true keeps several live rows")
		end)
	end)

	helpers.it("stays closed after the final answer, whatever the identity", function()
		Fixture.with_handler(nil, function(f)
			f.partial("one")
			f.success({ prediction(" final") }, 1, true)
			local paints = #f.shows
			f.partial("one more")
			f.partial("new", {})
			f.partial("parallel", { concurrent = true })
			eq(#f.shows, paints)
			eq(#f.parsed, 1)
			eq(texts(f.pending.value), " final")
		end)
	end)
end)

helpers.describe("streaming handler: a partial frame belongs to its request", function()
	for _, case in ipairs({
		{ name = "a newer request", arrange = function(f) f.supersede() end },
		{ name = "a closed runtime", arrange = function(f) f.runtime = false end },
	}) do
		helpers.it("does not parse for " .. case.name, function()
			Fixture.with_handler(nil, function(f)
				case.arrange(f)
				f.partial("answer")
				f.partial(false)
				eq(#f.parsed, 0)
				eq(#f.shows, 0)
			end)
		end)
	end

	helpers.it("does not paint when parsing outlived its request", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.parse = function(block) f.supersede(); return { to_type = block, nw = block } end
			f.partial("answer")
			eq(#f.shows, 0)
			eq(#f.pending.value, 0)
			eq(f.visible.value, false)
			eq(#f.ui_failures, 0)
		end)
	end)

	helpers.it("does not publish rows when the paint itself handed over", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.show = function() f.supersede(); return true end
			f.partial("answer")
			eq(#f.shows, 1)
			eq(#f.pending.value, 0)
			eq(f.visible.value, false)
			eq(#f.ui_failures, 0)
		end)
	end)

	helpers.it("reports the refused partial stage", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.show = function() return "painted" end
			f.partial("answer")
			eq(#f.pending.value, 0)
			eq(f.ui_failures[1].stage, "partial render")
			eq(f.ui_failures[1].detail, "painted")
			eq(f.logged("error", "Tooltip partial render did not commit (result: painted)."), 1)
		end)
	end)
end)
