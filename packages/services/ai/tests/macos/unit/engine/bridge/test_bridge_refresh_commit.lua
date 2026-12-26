--- tests/unit/ai/engine/bridge/test_bridge_refresh_commit.lua

--- ==============================================================================
--- MODULE: What a drawn, refused or absent preview leaves behind
--- DESCRIPTION:
--- Only a surface that reached the screen may lease the magic key, count as a
--- suggestion or time the AI after it. These tests pin the state, the timers
--- and the records after each outcome of a draw, and after no match at all.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_refresh_fixture")

local action, ledger = Fixture.action, Fixture.ledger

local recorded = Fixture.recorded

--- A world where one suggestion was already shown and a hotstring without deadline is next.
local function after_a_suggestion(options, scenario)
	Fixture.after_a_suggestion(options, function(world)
		world.resolution = ledger({ action("literal_auto", "hello") })
		scenario(world)
	end)
end

--- Refuses exactly the next timer, then runs `reaction`.
local function refuse_next_timer(world, reaction)
	world.timer_refusal = function()
		world.timer_refusal = nil
		return reaction()
	end
end


--- Draws one row at its own buffer and lets its record be written.
local function show(world, row, buffer)
	world.resolution = ledger({ row })
	world.type(buffer)
	world.tick()
end


helpers.describe("preview commit: a draw that fails", function()
	helpers.it("revokes the surface when the tooltip refuses or raises", function()
		for _, case in ipairs({
			{ paint = false, text = "Hotstring preview did not commit (result: false)." },
			{ paint = function() error("canvas lost", 0) end,
				text = "Hotstring preview callback raised — visible surface revoked: canvas lost", traced = true },
		}) do
			after_a_suggestion({ llm_enabled = true }, function(world)
				world.paint = case.paint
				world.type("word")
				world.tick()
				local errors = world.logged("error", "")
				helpers.assert_eq(#errors, 1)
				helpers.assert_contains(errors[1], case.text)
				if case.traced then helpers.assert_contains(errors[1], "traceback") end
				helpers.assert_eq(world.count("reset"), 2)
				helpers.assert_eq(world.armed(), "")
				helpers.assert_eq(recorded(world), { "dismissed:earlier" })
			end)
		end
	end)

	helpers.it("leaves a newer request alone when an older draw fails", function()
		for _, raises in ipairs({ false, true }) do
			after_a_suggestion(nil, function(world)
				world.paint = function()
					world.bridge.reset_predictions(true)
					if raises then error("canvas lost", 0) end
					return false
				end
				world.type("word")
				world.tick()
				helpers.assert_eq(#world.logged("error", ""), 1)
				helpers.assert_eq(world.count("reset"), 2)
				helpers.assert_eq(recorded(world), {})
			end)
		end
	end)

	helpers.it("contains a revocation that raises too", function()
		after_a_suggestion(nil, function(world)
			world.paint = function()
				world.epoch_error = "epoch unreadable"
				error("canvas lost", 0)
			end
			world.type("word")
			world.tick()
			local errors = world.logged("error", "Hotstring preview failure cleanup raised: epoch unreadable")
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "traceback")
		end)
	end)
end)


helpers.describe("preview commit: a draw that cannot be scheduled", function()
	helpers.it("closes the surface when the draw cannot be scheduled", function()
		for _, case in ipairs({
			{ reaction = function() return "<handle>" end, text = "(result: <handle>)." },
			{ reaction = function() error("no runloop", 0) end, text = "(result: no runloop" },
		}) do
			after_a_suggestion({ llm_enabled = true }, function(world)
				refuse_next_timer(world, case.reaction)
				world.type("word")
				local errors = world.logged("error", "")
				helpers.assert_eq(#errors, 1, "a revocation that succeeds adds no record")
				helpers.assert_contains(errors[1], "Hotstring preview render could not be scheduled")
				helpers.assert_contains(errors[1], case.text)
				helpers.assert_eq(world.count("reset"), 2)
				helpers.assert_eq(recorded(world), { "dismissed:earlier" })
				helpers.assert_eq(#world.draws, 0)
				helpers.assert_eq(world.armed(), "")
			end)
		end
	end)

	helpers.it("does not reset a request that replaced it while scheduling was refused", function()
		after_a_suggestion(nil, function(world)
			refuse_next_timer(world, function() world.bridge.reset_predictions(true); return nil end)
			world.type("word")
			helpers.assert_eq(world.count("reset"), 2)
			helpers.assert_eq(recorded(world), {})
		end)
	end)

	helpers.it("contains a revocation that raises after a refused schedule", function()
		after_a_suggestion(nil, function(world)
			refuse_next_timer(world, function() world.epoch_error = "epoch unreadable"; return nil end)
			world.type("word")
			local errors = world.logged("error", "Hotstring preview schedule-failure cleanup raised: epoch unreadable")
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "traceback")
		end)
	end)
end)


helpers.describe("preview commit: a draw overtaken by a newer request", function()
	helpers.it("drops a queued draw once the predictions were reset", function()
		after_a_suggestion(nil, function(world)
			world.type("word")
			world.bridge.reset_predictions(true)
			world.tick()
			helpers.assert_eq(#world.draws, 0)
			helpers.assert_eq(world.count("reset"), 2)
		end)
	end)

	helpers.it("publishes nothing for a surface replaced while it was drawn", function()
		local mapping = {}
		after_a_suggestion({ llm_enabled = true }, function(world)
			world.resolution = ledger({ action("literal_auto", "hello", mapping) })
			world.paint = function() world.bridge.reset_predictions(true); return true end
			world.type("word")
			world.tick()
			helpers.assert_eq(#world.draws, 1)
			helpers.assert_eq(world.bridge.owns_visible_magic_action(mapping, "word"), false)
			helpers.assert_eq(world.armed(), "")
			helpers.assert_eq(recorded(world), {})
		end)
	end)

	helpers.it("waits out the draw window only after a preview reached the screen", function()
		Fixture.with({ resolution = ledger({ action("star", "hello") }), paint = false }, function(world)
			world.type("word")
			world.tick()
			world.type("words")
			helpers.assert_eq(world.timers[1].delay, 0, "a refused draw opens no window")
			world.paint = nil
			world.tick()
			world.type("wordy")
			helpers.assert_true(world.timers[#world.timers].delay > 0)
		end)
	end)
end)


helpers.describe("preview commit: the suggestion record", function()
	helpers.it("records the trigger, the raw replacement and the kind, behind the draw", function()
		for _, case in ipairs({ { kind = "star", recorded = "star" }, { kind = "autocorrect", recorded = "autocorrect" },
			{ kind = "literal_auto", recorded = "autocorrect" } }) do
			Fixture.with(nil, function(world)
				show(world, action(case.kind, "plain", {}, { typed = "trig", eff_repl = "{raw}" }), "word")
				helpers.assert_eq(world.telemetry, {}, "no file is written while the row is drawn")
				world.tick()
				world.bridge.reset_predictions()
				world.tick()
				helpers.assert_eq(world.telemetry, {
					{ name = "suggested", trigger = "trig", replacement = "{raw}", kind = case.recorded },
					{ name = "dismissed", trigger = "trig", replacement = "{raw}", kind = case.recorded },
				})
			end)
		end
	end)

	helpers.it("counts one trigger once while it stays offered, and another one apart", function()
		Fixture.with(nil, function(world)
			show(world, action("star", "a", { star_base = "one" }), "one")
			show(world, action("star", "a", { star_base = "one" }), "one")
			world.tick()
			show(world, action("star", "b", { star_base = "two" }), "two")
			helpers.assert_eq(recorded(world), { "suggested:one", "suggested:two" })
		end)
	end)

	helpers.it("knows a provider's row by the word before the key, or the whole text without one", function()
		for _, case in ipairs({ { buffer = "two words", trigger = "words" }, { buffer = "word ", trigger = "word " },
			{ buffer = "", trigger = "" } }) do
			Fixture.with({ state = { preview_providers = { function() return "given" end } } }, function(world)
				world.type(case.buffer)
				world.tick()
				world.state.preview_providers = {}
				show(world, action("star", "a", { star_base = case.trigger }), case.buffer)
				helpers.assert_eq(recorded(world), {}, "the same trigger is not a second suggestion")
				show(world, action("star", "a", { star_base = "other" }), case.buffer)
				helpers.assert_eq(recorded(world), { "suggested:other" })
			end)
		end
	end)
end)


helpers.describe("preview commit: a record withheld or lost", function()
	helpers.it("records nothing of a private row, shown or dismissed", function()
		Fixture.with(nil, function(world)
			show(world, action("star", "FR76", { is_private = true, star_base = "iban" }), "iban")
			helpers.assert_eq(#world.draws, 1)
			world.bridge.reset_predictions()
			helpers.assert_eq(recorded(world), {})
		end)
	end)

	helpers.it("contains a record that cannot be written", function()
		Fixture.with({ telemetry_error = "disk full" }, function(world)
			show(world, action("star", "a", { star_base = "one" }), "one")
			helpers.assert_eq(recorded(world), { "suggested:one" })
		end)
	end)

	helpers.it("keeps the row on screen and reports a record that cannot be scheduled", function()
		for _, case in ipairs({
			{ reaction = function() return "<handle>" end, text = "(result: <handle>)." },
			{ reaction = function() error("no runloop", 0) end, text = "(result: no runloop" },
		}) do
			local mapping = {}
			Fixture.with({ resolution = ledger({ action("literal_auto", "a", mapping) }) }, function(world)
				world.paint = function() refuse_next_timer(world, case.reaction); return true end
				world.type("word")
				world.tick()
				local errors = world.logged("error", "")
				helpers.assert_eq(#errors, 1)
				helpers.assert_contains(errors[1], "Hotstring suggestion telemetry could not be scheduled")
				helpers.assert_contains(errors[1], case.text)
				if case.text:find("runloop", 1, true) then helpers.assert_contains(errors[1], "traceback") end
				helpers.assert_eq(world.bridge.owns_visible_magic_action(mapping, "word"), true)
				helpers.assert_eq(world.count("reset"), 1)
			end)
		end
	end)

	helpers.it("schedules the record without a delay and without an error when accepted", function()
		Fixture.with(nil, function(world)
			show(world, action("star", "a"), "word")
			helpers.assert_eq(#world.timers, 1)
			helpers.assert_eq(world.timers[1].delay, 0)
			helpers.assert_eq(world.logged("error", ""), {})
		end)
	end)

	helpers.it("names the pending record when teardown cannot cancel it", function()
		Fixture.with(nil, function(world)
			show(world, action("star", "a"), "word")
			world.cancel_refused = true
			helpers.assert_eq(world.bridge.reset_for_teardown(), false)
			helpers.assert_eq(world.logged("error", ""),
				{ "Deferred prediction timer 'hotstring suggestion telemetry' remains owned: false" })
		end)
	end)

	helpers.it("keeps the earlier suggestion's record while the next one is prepared", function()
		after_a_suggestion(nil, function(world)
			world.type("word")
			helpers.assert_eq(recorded(world), {}, "being replaced is not a dismissal")
		end)
	end)
end)


local INFINITE_SEC = 86400
local function timed(seconds) return action("literal_auto", "a", {}, { remaining_delay = seconds }) end

-- What one drawn or hidden row arms for the AI.
local ARMED_AFTER_A_ROW = {
	{ name = "arms nothing while the AI is off", world = { llm_enabled = false }, armed = "" },
	{ name = "arms nothing inside a word", world = { ai_text = "one wo" }, armed = "",
		log = "Matched hotstring inside a word: no LLM timer armed." },
	{ name = "chains shortly after a row that does not time out", armed = "chain:0.0500/1",
		log = "LLM chain scheduled in 0.05s." },
	{ name = "chains when a timed row closes", row = timed(0.5), armed = "chain:0.5500/1",
		log = "LLM chain scheduled in 0.55s." },
	{ name = "does not wait for a row that outlives every tooltip", row = timed(INFINITE_SEC), armed = "chain:0.0500/1" },
	{ name = "keeps the word's own delay when both are shown together", world = { shown_together = true },
		armed = "word_end/0" },
	{ name = "keeps the word's own delay when the chain is off", world = { chain = false }, armed = "word_end/0" },
	{ name = "chains shortly after a hidden row", armed = "chain:0.0500/1",
		world = { keymap = { preview_star_enabled = false } }, hidden = true },
}

helpers.describe("preview commit: the AI after a hotstring", function()
	for _, case in ipairs(ARMED_AFTER_A_ROW) do
		helpers.it(case.name, function()
			local options = { llm_enabled = true, resolution = ledger({ case.row or action("star", "a") }) }
			for name, value in pairs(case.world or {}) do options[name] = value end
			Fixture.with(options, function(world)
				world.type("word")
				if not case.hidden then helpers.assert_eq(world.armed(), "", "the row is not on screen yet") end
				world.tick()
				helpers.assert_eq(world.armed(), case.armed)
				helpers.assert_eq(world.count("reset"), 1)
				if case.log then helpers.assert_eq(world.logged("debug", "LLM"), { case.log }) end
				helpers.assert_eq(world.logged("error", ""), {})
			end)
		end)
	end
end)


helpers.describe("preview commit: the AI timer refused or not needed", function()
	helpers.it("arms nothing over a prediction that could not be reset", function()
		Fixture.with({ llm_enabled = true, engine = { reset = false },
			resolution = ledger({ action("star", "a") }) }, function(world)
			world.type("word")
			world.tick()
			helpers.assert_eq(#world.draws, 1, "the hotstring itself is still offered")
			helpers.assert_eq(world.armed(), "")
		end)
	end)

	helpers.it("closes the engine state when a hidden row's timer is refused", function()
		for _, case in ipairs({ { chain = true, call = "start_timer", label = "Hotstring-chain LLM timer" },
			{ chain = false, call = "start_timer_word_end", label = "Matched word-end LLM timer" } }) do
			for _, script in ipairs({ false, function() error("timer lost", 0) end }) do
				after_a_suggestion({ llm_enabled = true, chain = case.chain, engine = { [case.call] = true } },
					function(world)
						world.engine[case.call] = script
						world.section_config = { show_tooltip = false }
						world.resolution = ledger({ action("star", "a", { group = "rolls" }) })
						world.type("word")
						local errors = world.logged("error", case.label .. " did not commit (result: "
							.. (script == false and "false)." or "timer lost"))
						helpers.assert_eq(#errors, 1)
						if script then helpers.assert_contains(errors[1], "traceback") end
						helpers.assert_eq(world.logged("debug", "LLM chain scheduled"), {})
						helpers.assert_eq(world.count("reset"), 2)
						helpers.assert_eq(recorded(world), {}, "nothing was dismissed by the user")
					end)
			end
		end
	end)

	helpers.it("undoes nothing for a hidden row that needs no timer", function()
		for _, options in ipairs({ { llm_enabled = false }, { llm_enabled = true, ai_text = "one wo" } }) do
			options.keymap = { preview_star_enabled = false }
			options.resolution = ledger({ action("star", "a") })
			Fixture.with(options, function(world)
				world.type("word")
				helpers.assert_eq(world.count("reset"), 1)
			end)
		end
	end)
end)


helpers.describe("preview commit: no hotstring at all", function()
	helpers.it("arms the word-end prediction only after a completed word", function()
		for _, case in ipairs({ { text = "one word ", armed = "word_end/0" }, { text = "one wo", armed = "" } }) do
			after_a_suggestion({ llm_enabled = true, ai_text = case.text }, function(world)
				world.resolution = nil
				world.type("one word")
				helpers.assert_eq(world.armed(), case.armed)
				helpers.assert_eq(world.logged("debug", "LLM timer armed"), case.armed ~= ""
					and { "No hotstring for 'word' — LLM timer armed." } or {})
				helpers.assert_eq(world.count("reset"), 1)
				helpers.assert_eq(recorded(world), { "dismissed:earlier" })
			end)
		end
	end)

	helpers.it("arms nothing while the AI is off or could not be reset", function()
		for _, options in ipairs({ { llm_enabled = false }, { llm_enabled = true, engine = { reset = false } } }) do
			Fixture.with(options, function(world)
				world.type("word")
				helpers.assert_eq(world.armed(), "")
			end)
		end
	end)

	helpers.it("reports a refused word-end timer and does not claim it armed", function()
		Fixture.with({ llm_enabled = true, engine = { start_timer_word_end = false } }, function(world)
			world.type("word")
			helpers.assert_eq(world.logged("error", ""),
				{ "No-match word-end LLM timer did not commit (result: false)." })
			helpers.assert_eq(world.logged("debug", "LLM timer armed"), {})
		end)
	end)

	helpers.it("clears the predictions of an emptied buffer and arms nothing", function()
		after_a_suggestion({ llm_enabled = true }, function(world)
			world.resolution = nil
			world.type("")
			helpers.assert_eq(world.logged("debug", ""), { "Empty buffer — predictions cleared." })
			helpers.assert_eq(world.count("reset"), 1)
			helpers.assert_eq(world.armed(), "")
			helpers.assert_eq(recorded(world), { "dismissed:earlier" })
		end)
	end)
end)

return true
