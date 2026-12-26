--- tests/unit/ai/engine/streaming/test_streaming_handler_final_predictions.lua

--- ==============================================================================
--- MODULE: Streaming Handler Answer Delivery
--- DESCRIPTION:
--- Pins the success callback: which answers survive the filters, how a new batch
--- merges with the rows on offer, the exact view that is painted, and the order in
--- which state, telemetry and the terminal hooks commit.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.engine.api.streaming_handler_fixture")

local eq = helpers.assert_eq
local texts, prediction = Fixture.texts, Fixture.prediction

--- Builds a prediction from chunk texts and next words, typing `text`.
local function diff(text, chunk_texts, nw)
	local chunks = {}
	for index, value in ipairs(chunk_texts) do chunks[index] = { type = "insert", text = value } end
	return { to_type = text, chunks = chunks, nw = nw }
end

helpers.describe("streaming handler: which answers are taken", function()
	for _, case in ipairs({
		{ name = "an intermediate answer in all-at-once mode", multi = false, taken = false },
		{ name = "a progressive batch in all-at-once mode", multi = false, progressive = true, taken = true },
		{ name = "the final answer in all-at-once mode", multi = false, final = true, taken = true },
		{ name = "an intermediate answer in multi mode", multi = true, taken = true },
	}) do
		helpers.it((case.taken and "takes " or "drops ") .. case.name, function()
			Fixture.with_handler({ context = { is_streaming_multi_enabled = case.multi } }, function(f)
				f.success({ prediction(" one") }, 5, case.final or false, case.progressive or false)
				eq(#f.raw_logs, case.taken and 1 or 0)
				eq(#f.shows, case.taken and 1 or 0)
			end)
		end)
	end

	helpers.it("ignores a stale answer and says which request is live", function()
		Fixture.with_handler(nil, function(f)
			f.supersede()
			f.success({ prediction(" one") }, 5, true)
			eq(#f.raw_logs, 0)
			eq(#f.shows, 0)
			eq(f.logged("debug", "Stale LLM callback ignored (expected 7, current 8)."), 1)
		end)
	end)

	helpers.it("stays silent once the runtime is closed", function()
		Fixture.with_handler(nil, function(f)
			f.runtime = false
			f.success({ prediction(" one") }, 5, true)
			eq(#f.raw_logs, 0)
			eq(#f.logs, 0, "a closed runtime must not even be logged about")
		end)
	end)

	helpers.it("records the raw answers with the application typed in", function()
		Fixture.with_handler(nil, function(f)
			local raw = { prediction(" one") }
			f.success(raw, 5, true)
			eq(f.raw_logs[1].n, 3)
			eq(f.raw_logs[1][1], "typed buffer")
			eq(f.raw_logs[1][2], raw)
			eq(f.raw_logs[1][3], "FixtureApp")
			eq(f.suggested[1][1], "FixtureApp")
			eq(f.suggested[1][2], 1)
		end)
	end)

	helpers.it("delivers without a frontmost application", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.frontmost = function() return nil end
			f.success({ prediction(" one") }, 5, true)
			eq(f.raw_logs[1][3], nil)
			eq(texts(f.pending.value), " one")
		end)
	end)

	helpers.it("records nothing when naming the application handed over", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.frontmost = function() f.supersede(); return nil end
			f.success({ prediction(" one") }, 5, true)
			eq(#f.raw_logs, 0)
			eq(#f.shows, 0)
		end)
	end)
end)

helpers.describe("streaming handler: filtering answers", function()
	helpers.it("drops answers without text, noise and undrawable diffs", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.noise = function(text) return text == " noise" end
			f.hooks.diff = function(chunks) return chunks[1].text ~= " undrawable" end
			local kept = prediction(" kept", { nw = "next" })
			f.success({ { chunks = {} }, prediction(" noise"), prediction(" undrawable"), kept }, 5, true)
			eq(texts(f.pending.value), " kept")
			eq(#f.noise, 3)
			eq(f.noise[3].prediction, f.pending.value[1])
			eq(#f.diffs, 2, "noise is refused before its diff is styled")
			eq(f.diffs[2].chunks, kept.chunks)
			eq(f.diffs[2].nw, "next")
		end)
	end)

	helpers.it("offers copies, so the raw answers stay as recorded", function()
		Fixture.with_handler(nil, function(f)
			local raw = prediction(" one", { deletes = 4 })
			f.success({ raw }, 5, true)
			eq(rawequal(f.pending.value[1], raw), false)
			eq(helpers.deep_equal(f.pending.value[1], raw), true)
		end)
	end)

	for _, case in ipairs({
		{ name = "spacing only", first = diff("a", { "  one   two" }), second = diff("b", { "one two " }), kept = 1 },
		{ name = "the chunk boundary", first = diff("a", { "one ", "two" }), second = diff("b", { "one two" }), kept = 1 },
		{ name = "a word break inside the chunks", first = diff("a", { "one", " two" }), second = diff("b", { "onetwo" }), kept = 2 },
		{ name = "where the next words start", first = diff("a", { "one" }, "two"), second = diff("b", { "one two" }), kept = 1 },
		{ name = "next words with their own space", first = diff("a", { "one" }, " two"), second = diff("b", { "one" }, "two"), kept = 1 },
		{ name = "next words after a spaced chunk", first = diff("a", { "one " }, "two"), second = diff("b", { "one" }, "two"), kept = 1 },
		{ name = "a joined word", first = diff("a", { "one" }, "two"), second = diff("b", { "onetwo" }), kept = 2 },
		{ name = "next words alone", first = diff("a", {}, "one"), second = diff("b", { "one" }), kept = 1 },
		{ name = "different next words", first = diff("a", { "one" }, "two"), second = diff("b", { "one" }, "three"), kept = 2 },
		{ name = "an empty diff", first = diff("a", {}), second = diff("b", { "" }, ""), kept = 2 },
		{ name = "a last chunk of several words", first = diff("a", { "one a" }, "two"), second = diff("b", { "one a two" }), kept = 1 },
		{ name = "an empty last chunk", first = diff("a", { "one", "" }, "two"), second = diff("b", { "one two" }), kept = 1 },
		{ name = "a foreign chunk list", first = { to_type = "a", chunks = 5, nw = "one" }, second = diff("b", { "one" }), kept = 1 },
		{ name = "a chunk without text", first = { to_type = "a", chunks = { {}, { text = "one" } } }, second = diff("b", { "one" }), kept = 1 },
	}) do
		helpers.it("compares two answers by " .. case.name, function()
			Fixture.with_handler(nil, function(f)
				f.success({ case.first, case.second }, 5, true)
				eq(texts(f.pending.value), case.kept == 1 and "a" or "a|b")
			end)
		end)
	end
end)

helpers.describe("streaming handler: merging with the rows on offer", function()
	helpers.it("leads with the new batch and keeps older distinct answers", function()
		Fixture.with_handler(nil, function(f)
			f.visible.value = true
			f.pending.value = {
				prediction(" old"), prediction(" new", { marker = true }),
				prediction(" streaming", { _is_stream_placeholder = true }), prediction(" old", { marker = true }),
			}
			f.success({ prediction(" new") }, 5, false)
			eq(texts(f.pending.value), " new| old")
			eq(f.pending.value[1].marker, nil, "the new answer replaces its older twin")
			eq(f.pending.value[2].marker, nil, "the first of two older twins stays")
		end)
	end)

	helpers.it("keeps every answer whose diff is empty", function()
		Fixture.with_handler(nil, function(f)
			f.visible.value = true
			f.pending.value = { diff("old a", {}), diff("old b", {}) }
			f.success({ diff("new a", {}), diff("new b", {}) }, 5, false)
			eq(texts(f.pending.value), "new a|new b|old a|old b")
		end)
	end)

	helpers.it("ignores older rows that are not on screen", function()
		Fixture.with_handler(nil, function(f)
			f.pending.value = { prediction(" old") }
			f.success({ prediction(" new") }, 5, false)
			eq(texts(f.pending.value), " new")
		end)
	end)

	helpers.it("replaces everything with the final batch", function()
		Fixture.with_handler(nil, function(f)
			f.visible.value = true
			f.pending.value = { prediction(" old") }
			f.success({ prediction(" new") }, 5, true)
			eq(texts(f.pending.value), " new")
		end)
	end)

	helpers.it("repaints the older rows when a batch brings nothing new", function()
		Fixture.with_handler(nil, function(f)
			f.visible.value = true
			f.pending.value = { prediction(" old") }
			f.success({}, 5, false)
			eq(texts(f.pending.value), " old")
			eq(#f.shows, 1)
		end)
	end)
end)

helpers.describe("streaming handler: a batch without any valid answer", function()
	helpers.it("waits when more batches may come", function()
		Fixture.with_handler(nil, function(f)
			f.success({}, 5, false)
			eq(#f.hides, 0)
			eq(#f.shows, 0)
			eq(f.terminals, 0)
			eq(#f.logs, 0)
		end)
	end)

	helpers.it("dismisses the loading surface of its own session at the end", function()
		Fixture.with_handler(nil, function(f)
			f.success({}, 5, true)
			eq(#f.hides, 1)
			eq(f.hides[1].session_id, 7)
			eq(f.hides[1].guard(), true)
			f.supersede()
			eq(f.hides[1].guard(), false)
			eq(f.terminals, 1)
			eq(f.logged("warn", "No valid predictions after filtering (final batch)."), 1)
		end)
	end)

	helpers.it("leaves visible rows on screen", function()
		Fixture.with_handler({ without = { "on_request_terminal" } }, function(f)
			f.visible.value = true
			f.success({}, 5, true)
			eq(#f.hides, 0)
			eq(f.logged("warn", "No valid predictions"), 1)
		end)
	end)

	for _, case in ipairs({
		{ name = "refused", hide = function() return false end, detail = "false" },
		{ name = "raised", hide = function() error("hide broke") end, detail = "hide broke" },
	}) do
		helpers.it("does not end the request when the hide is " .. case.name, function()
			Fixture.with_handler(nil, function(f)
				f.hooks.hide = case.hide
				f.success({}, 5, true)
				eq(f.terminals, 0)
				eq(#f.ui_failures, 1)
				eq(f.ui_failures[1].stage, "empty-result hide")
				helpers.assert_contains(tostring(f.ui_failures[1].detail), case.detail)
				eq(f.logged("warn", "No valid predictions"), 0)
			end)
		end)
	end

	helpers.it("does not end a request the hide handed over", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.hide = function() f.supersede(); return true end
			f.success({}, 5, true)
			eq(f.terminals, 0)
			eq(f.logged("warn", "No valid predictions"), 0)
		end)
	end)
end)

helpers.describe("streaming handler: the view of an answer", function()
	helpers.it("paints the final batch and commits everything once", function()
		Fixture.with_handler(nil, function(f)
			local order = {}
			for _, name in ipairs({ "show", "reset", "mark", "suggested" }) do
				f.hooks[name] = function()
					order[#order + 1] = name .. ":" .. tostring(f.visible.value)
					return true
				end
			end
			f.success({ prediction(" one"), prediction(" two") }, 25, true)
			local view = f.last_show()
			eq(texts(view.predictions), " one| two")
			eq(view.current_index, 1)
			eq(view.enabled, "preview")
			eq(view.info_bar, "final bar")
			eq(view.shortcut_modifier, "cmd+shift")
			eq(view.indent, 4)
			eq(view.navigation_modifiers, f.context.navigation_mods)
			eq(view.background_color, "tint:ai_prediction")
			eq(view.loading_text, nil)
			eq(view.reserved_count, 2, "a final batch reserves only the rows it has")
			eq(view.session_id, 7)
			eq(view.commit_guard(), true)
			eq(table.concat(order, " "), "show:false reset:false mark:false suggested:true")
			eq(f.pending.value, view.predictions)
			eq(f.visible.value, true)
			eq(f.suggested[1][2], 2)
			eq(f.terminals, 1)
			eq(#f.finals, 1)
			eq(f.finals[1], f.pending.value)
			eq(f.logged("success", "2 prediction(s) received in 25ms from 'asked-model'."), 1)
			eq(f.logged("debug", "partial batch"), 0)
		end)
	end)

	helpers.it("delivers a final batch without hooks or elapsed time", function()
		Fixture.with_handler({ without = { "on_request_terminal", "on_final_predictions" } }, function(f)
			f.success({ prediction(" one") }, nil, true)
			eq(f.logged("success", "1 prediction(s) received in 0ms"), 1)
		end)
	end)

	helpers.it("paints an intermediate batch without ending the request", function()
		Fixture.with_handler(nil, function(f)
			f.success({ prediction(" one") }, 25, false)
			eq(f.last_show().reserved_count, 3)
			eq(f.resets, 0)
			eq(f.marks, 0)
			eq(f.terminals, 0)
			eq(#f.finals, 0)
			eq(f.suggested[1][2], 1)
			eq(f.visible.value, true)
			eq(f.logged("debug", "Streaming — 1 prediction(s) received (partial batch)."), 1)
			eq(f.logged("success", "received"), 0)
		end)
	end)

end)

helpers.describe("streaming handler: the spinner, shortcut and selection of an answer", function()
	for _, case in ipairs({
		{ epoch = 0, frame = "◐" }, { epoch = 0.2, frame = "◓" }, { epoch = 0.34, frame = "◑" },
		{ epoch = 0.5, frame = "◒" }, { epoch = 0.7, frame = "◐" }, { epoch = 1, frame = "◑" },
	}) do
		helpers.it("turns the spinner six frames a second at " .. case.epoch .. "s", function()
			Fixture.with_handler(nil, function(f)
				f.epoch = case.epoch
				f.success({ prediction(" one") }, 25, false)
				eq(f.last_show().loading_text, case.frame .. " Enrichissement… 1/3")
			end)
		end)
	end

	helpers.it("stops the spinner once every slot is filled", function()
		Fixture.with_handler({ context = { num_predictions = 2 } }, function(f)
			f.success({ prediction(" one"), prediction(" two") }, 25, false)
			eq(f.last_show().loading_text, nil)
			eq(f.last_show().reserved_count, 2)
		end)
	end)

	for _, case in ipairs({
		{ mods = { "none" }, shown = "none" }, { mods = {}, shown = "\226\128\139" },
		{ mods = { "cmd" }, shown = "cmd" }, { mods = { "none", "alt" }, shown = "none+alt" },
	}) do
		helpers.it("shows the validation shortcut " .. table.concat(case.mods, "+"), function()
			Fixture.with_handler({ context = { validation_mods = case.mods } }, function(f)
				f.success({ prediction(" one") }, 25, true)
				eq(f.last_show().shortcut_modifier, case.shown)
			end)
		end)
	end

	for _, case in ipairs({
		{ index = false, shown = 1 }, { index = 0, shown = 1 }, { index = 2, shown = 2 },
		{ index = 2.9, shown = 2 }, { index = 9, shown = 3 },
	}) do
		helpers.it("keeps the selection in range from index " .. tostring(case.index), function()
			Fixture.with_handler(nil, function(f)
				f.index = case.index or nil
				f.success({ prediction(" one"), prediction(" two"), prediction(" three") }, 25, true)
				eq(f.last_show().current_index, case.shown)
			end)
		end)
	end
end)

helpers.describe("streaming handler: the information bar of an answer", function()
	for _, case in ipairs({
		{ name = "the request's own names", without = {}, model = "Display model", profile = "Named profile" },
		{ name = "the active names", without = { "llm_display_name", "profile_name" }, model = "current-model", profile = "Active profile" },
		{ name = "no profile", without = { "profile_name" }, active = false, model = "Display model" },
	}) do
		helpers.it("is built from " .. case.name, function()
			Fixture.with_handler({ without = case.without }, function(f)
				if case.active == false then f.hooks.profile = function() return nil end end
				f.success({ prediction(" one") }, 25, true)
				eq(#f.info_bars, 1)
				eq(f.info_bars[1][1], case.model)
				eq(f.info_bars[1][2], 25)
				eq(f.info_bars[1][3], "Backend label")
				eq(f.info_bars[1][4], case.profile)
			end)
		end)
	end

	helpers.it("is not built when it is switched off", function()
		Fixture.with_handler({ context = { show_info_bar = false } }, function(f)
			f.success({ prediction(" one") }, 25, true)
			eq(#f.info_bars, 0)
			eq(f.last_show().info_bar, nil)
		end)
	end)
end)

helpers.describe("streaming handler: an answer commits only while its request is live", function()
	for _, case in ipairs({
		{ final = true, stage = "final render" }, { final = false, stage = "stream render" },
	}) do
		helpers.it("publishes nothing after a refused " .. case.stage, function()
			Fixture.with_handler(nil, function(f)
				f.hooks.show = function() return false end
				f.success({ prediction(" one") }, 25, case.final)
				eq(f.ui_failures[1].stage, case.stage)
				eq(#f.pending.value, 0)
				eq(f.visible.value, false)
				eq(f.resets, 0)
				eq(#f.suggested, 0)
			end)
		end)
	end

	for _, case in ipairs({
		{ hook = "reset", stage = "dismiss timer reset", marks = 0 },
		{ hook = "mark", stage = "timing update", marks = 1 },
	}) do
		for _, outcome in ipairs({ "refused", "raised", "superseded" }) do
			helpers.it("publishes nothing when the " .. case.stage .. " is " .. outcome, function()
				Fixture.with_handler(nil, function(f)
					f.hooks[case.hook] = function()
						if outcome == "raised" then error("native refusal") end
						if outcome == "superseded" then f.supersede(); return true end
						return "accepted"
					end
					f.success({ prediction(" one") }, 25, true)
					eq(f.marks, case.marks)
					eq(#f.pending.value, 0)
					eq(f.visible.value, false)
					eq(#f.suggested, 0)
					eq(f.terminals, 0)
					if outcome == "superseded" then
						eq(#f.ui_failures, 0)
					else
						eq(f.ui_failures[1].stage, case.stage)
						helpers.assert_contains(tostring(f.ui_failures[1].detail),
							outcome == "raised" and "native refusal" or "accepted")
					end
				end)
			end)
		end
	end

	helpers.it("does not end a request the suggestion telemetry handed over", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.suggested = function() f.supersede() end
			f.success({ prediction(" one") }, 25, true)
			eq(f.terminals, 0)
			eq(#f.finals, 0)
			eq(f.logged("success", "received"), 0)
		end)
	end)

	helpers.it("paints nothing when the raw telemetry handed over", function()
		Fixture.with_handler(nil, function(f)
			f.hooks.log_llm = function() f.supersede() end
			f.success({ prediction(" one") }, 25, true)
			eq(#f.shows, 0)
			eq(#f.pending.value, 0)
		end)
	end)
end)
