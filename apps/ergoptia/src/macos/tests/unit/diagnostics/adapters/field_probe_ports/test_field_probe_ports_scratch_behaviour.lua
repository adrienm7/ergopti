--- tests/unit/diagnostics/adapters/field_probe_ports/test_field_probe_ports_scratch_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Scratch Typing Timing and Outcomes
--- DESCRIPTION:
--- The scratch typing port of diagnostics/adapters/field_probe_ports.lua over a
--- virtual clock: its delays and bounds, how many times it polls and asks for the
--- focus, what each outcome carries and what it closes and restores. The focus
--- and selftest rules of the port have their own file
--- (test_field_probe_ports_scratch_typing.lua).
--- ==============================================================================

local helpers = require("tests.helpers")
local Scratch = require("tests.support.diagnostics.field_probe_scratch_world")

local run, near = Scratch.run, Scratch.near
local OWN_PID, WINDOW = Scratch.OWN_PID, Scratch.WINDOW

local MODULE = "diagnostics.adapters.field_probe_ports"

helpers.describe("field run scratch typing: window and timing", function()
	helpers.it("opens a centred window, types after it settled and reports exact times", function()
		local r = run({ keys = { "a", "space" } })
		helpers.assert_eq(r.frame, { x = 290, y = 130, w = 420, h = 170 })
		helpers.assert_eq(r.preferences, { developerExtrasEnabled = false })
		helpers.assert_eq(r.bridge, "field_scratch")
		helpers.assert_eq(r.text_entry, true)
		helpers.assert_eq(r.steps, 11, "every chrome step applies")
		helpers.assert_contains(r.html, "var left=5;")
		helpers.assert_eq(r.forced[1], { true, true, 0 })
		helpers.assert_eq(#r.forced, 1)
		near(r.key_times[1], 0.6, "first key")
		near(r.key_times[2], 0.68, "second key")
		helpers.assert_eq(r.modifiers, {})
		helpers.assert_eq(r.published, WINDOW)
		helpers.assert_eq(r.retracted, 7)
		helpers.assert_eq(r.reads, { 'document.getElementById("field").value' })
		near(r.outcome.latency_ms, 560, "from the first key to the read")
		helpers.assert_eq(r.outcome.text, "aspace")
		helpers.assert_eq(r.outcome.posted, 2)
		helpers.assert_eq(r.outcome.focused, true)
		helpers.assert_eq(r.outcome.restored, true)
		helpers.assert_nil(r.outcome.aborted)
		helpers.assert_nil(r.outcome.effect_ms)
		near(r.answered_at, 1.56, "0.4 s after closing")
		helpers.assert_eq(r.deleted, 1)
		helpers.assert_true(r.channel_released)
		helpers.assert_eq(r.activated, "previous")
		helpers.assert_eq(r.cancelled, { 5 }, "the bound is cancelled")
		helpers.assert_eq(r.outcomes, 1)
	end)

	helpers.it("answers no text for a field that reads as none", function()
		local r = run({ field_text = function() return false end })
		helpers.assert_nil(r.outcome.text)
		helpers.assert_eq(r.outcomes, 1)
	end)

	helpers.it("says whether the previous application came back", function()
		helpers.assert_eq(run({ after_close = OWN_PID }).outcome.restored, false)
		helpers.assert_eq(run({ after_close = false }).outcome.restored, false)
		local r = run({ previous = false, after_close = false })
		helpers.assert_eq(r.outcome.restored, true)
		helpers.assert_nil(r.activated)
	end)
end)

helpers.describe("field run scratch typing: bound and classification", function()
	helpers.it("gives up at its bound, five seconds unless the step says otherwise", function()
		for _, case in ipairs({ { nil, 5 }, { { bound_seconds = 0.3 }, 0.3 } }) do
			local r = run({ options = case[1] and { bound_seconds = case[1].bound_seconds },
				context = function(poll) return false, poll end })
			helpers.assert_eq(r.outcome.aborted, "scratch_bound")
			helpers.assert_eq(#r.emitted, 0)
			near(r.answered_at, case[2] + 0.4, "bound")
			helpers.assert_eq(r.outcomes, 1)
			helpers.assert_nil(r.cancelled, "a fired bound is not cancelled")
			helpers.assert_eq(#r.forced, 1, "a settled run asks for the focus no more")
		end
	end)

	helpers.it("polls the classification every 50 ms until three repeats of one generation", function()
		local r = run({ context = function(poll)
			-- nil answers and a changed generation both restart the count.
			if poll <= 2 then return false, 1 end
			if poll == 3 then return nil, 1 end
			if poll == 4 then return false, 1 end
			return false, 2
		end })
		helpers.assert_eq(r.polls, 8)
		near(r.key_times[1], 0.6 + 7 * 0.05, "first key")
	end)

	helpers.it("counts an unclassified poll as no repeat", function()
		local r = run({ context = function() return nil, 1 end, options = { bound_seconds = 2 } })
		helpers.assert_eq(#r.emitted, 0)
		helpers.assert_eq(r.outcome.aborted, "scratch_bound")
	end)
end)

helpers.describe("field run scratch typing: refusals", function()
	helpers.it("waits forty polls for the focus and asks for it again every tenth", function()
		local r = run({ silent_focus = true, options = { bound_seconds = 30 } })
		helpers.assert_eq(r.outcome.aborted, "focus_unreported")
		local again = {}
		for index = 2, #r.forced do
			helpers.assert_eq(r.forced[index][2], false, "asking again does not activate")
			again[#again + 1] = math.floor((r.forced[index][3] - 0.6) / 0.05 + 0.5)
		end
		helpers.assert_eq(again, { 10, 20, 30 }, "the fortieth poll gives up instead of asking")
		near(r.answered_at, 0.6 + 40 * 0.05 + 0.4, "give up")
	end)

	helpers.it("names why the window has no focus", function()
		local cases = {
			{ { front_is_other = function() return true end }, "not_frontmost" },
			{ { focused = function() return nil end }, "ax_window_mismatch" },
			{ { no_own_window = true }, "ax_window_mismatch" },
			{ { focused = function() return 7 end }, "ax_window_mismatch" },
		}
		for _, case in ipairs(cases) do
			local r = run(case[1])
			helpers.assert_eq(r.outcome.aborted, case[2])
			helpers.assert_eq(#r.emitted, 0)
			helpers.assert_nil(r.published)
		end
	end)

	helpers.it("names a focus loss after the first key", function()
		local world = { keys = { "a", "b" } }
		world.front_is_other = function(result) return #result.emitted >= 1 end
		local r = run(world)
		helpers.assert_eq(r.outcome.aborted, "focus_lost_not_frontmost")
		helpers.assert_eq(r.outcome.posted, 1)
	end)

	helpers.it("needs both keymap taps of a started keymap before every key", function()
		local function taps(started, down, up)
			return function() return { started = started, taps = { { name = "keyDown", state = down },
				{ name = "loopbackKeyUp", state = up } } } end
		end
		for _, states in ipairs({
			taps(false, "enabled", "enabled"), taps(true, "disabled", "enabled"), taps(true, "enabled", "disabled"),
			function() return { started = true } end, function() return nil end,
		}) do
			local r = run({ tap_states = states })
			helpers.assert_eq(r.outcome.aborted, "keymap_tap_off")
			helpers.assert_eq(#r.emitted, 0)
		end
		local r = run({ keys = { "a", "b" }, tap_states = function(emitted)
			return taps(true, "enabled", emitted == 0 and "enabled" or "disabled")()
		end })
		helpers.assert_eq(r.outcome.aborted, "keymap_tap_lost")
		helpers.assert_eq(r.outcome.posted, 1)
	end)
end)

helpers.describe("field run scratch typing: injection and publication", function()
	helpers.it("stops on a refused or failing key injection", function()
		for _, emit in ipairs({ function() return false end, function() return "yes" end, function() error("tap") end }) do
			local r = run({ keys = { "a", "b" }, emit = emit })
			helpers.assert_eq(r.outcome.aborted, "injection_refused")
			helpers.assert_eq(r.outcome.posted, 0)
			helpers.assert_eq(#r.emitted, 1)
		end
	end)

	helpers.it("logs a window that cannot be published", function()
		local r = run({ publish_error = true })
		helpers.assert_eq(r.outcome.aborted, "selftest_busy")
		helpers.assert_eq(r.outcome.focused, false)
		helpers.assert_eq(r.errors, { { MODULE, "The selftest window could not be published: %s.",
			"another window is published" } })
		helpers.assert_nil(r.retracted)
	end)

	helpers.it("logs a window that could not be retracted and still closes it", function()
		local r = run({ retract_error = true })
		helpers.assert_eq(r.errors, { { MODULE, "The selftest window was not retracted: %s.", "not yours" } })
		helpers.assert_eq(r.deleted, 1)
		helpers.assert_eq(r.outcomes, 1)
	end)

	helpers.it("logs a scratch field that could not open and restores the application", function()
		for _, world in ipairs({ { open_error = true }, { no_channel = true } }) do
			local r = run(world)
			helpers.assert_eq(r.outcome.aborted, "scratch_refused")
			helpers.assert_eq({ r.errors[1][1], r.errors[1][2] }, { MODULE, "The scratch field could not open: %s." })
			helpers.assert_eq(r.activated, "previous")
			helpers.assert_eq(#r.emitted, 0)
			helpers.assert_eq(r.delays, { 0.4 }, "neither bound nor typing is scheduled")
		end
	end)

	helpers.it("keeps the gate's answer about its own publication only", function()
		local asked
		local r = run({ gate = { refusal = function(generation) asked = generation; return "other_window" end } })
		helpers.assert_eq(asked, 7)
		helpers.assert_eq(r.outcome.gate_refusal, "other_window")
		r = run({ gate = { refusal = function() error("gate") end } })
		helpers.assert_nil(r.outcome.gate_refusal)
		helpers.assert_nil(run({ gate = {} }).outcome.gate_refusal)
	end)
end)

helpers.describe("field run scratch typing: skip and page", function()
	helpers.it("ignores a page message that is not the skip and logs the skip", function()
		local r = run({ keys = { "a", "b" }, on_key = function(index, result)
			if index == 1 then result.page_message("noise") end
		end })
		helpers.assert_nil(r.outcome.aborted)
		r = run({ keys = { "a", "b" }, on_key = function(index, result)
			if index == 1 then result.page_message({}) end
		end })
		helpers.assert_eq(r.outcome.aborted, "skipped_by_person")
		helpers.assert_eq(r.infos, { { MODULE, "The person skipped the typing step." } })
		helpers.assert_eq(#r.reads, 0, "a skipped field is not read")
	end)

	helpers.it("answers once when the person presses skip twice", function()
		local r = run({ keys = { "a", "b" }, on_key = function(_, result)
			result.page_message({})
			result.page_message({})
		end })
		helpers.assert_eq(r.outcomes, 1)
		helpers.assert_eq(r.deleted, 1)
	end)

	helpers.it("drops a field read that answers after the skip", function()
		local r = run({ field_text = function(_, result)
			result.page_message({})
			return "late"
		end })
		helpers.assert_eq(r.outcome.aborted, "skipped_by_person")
		helpers.assert_nil(r.outcome.text)
		helpers.assert_nil(r.outcome.latency_ms)
		helpers.assert_eq(r.outcomes, 1)
	end)

	helpers.it("reads no field once the person skipped before the read", function()
		local r = run({ on_key = function(_, result)
			result.scheduler.after(0.2, function() result.page_message({}) end)
		end })
		helpers.assert_eq(r.outcome.aborted, "skipped_by_person")
		helpers.assert_eq(#r.reads, 0)
	end)

	helpers.it("takes the focus report only from a focus change that gained it", function()
		local r = run({ keys = { "a", "b" }, on_key = function(index, result)
			if index == 1 then result.window_callback("closing", nil, false) end
		end })
		helpers.assert_nil(r.outcome.aborted, "another window event says nothing about the focus")
	end)
end)

helpers.describe("field run scratch typing: awaited effects", function()
	helpers.it("polls the field for the whole wait, then reads it once more", function()
		for _, case in ipairs({ { 0.2, 4 }, { 0, 1 }, { nil, 8 } }) do
			local r = run({ field_text = function() return "no" end,
				options = { until_text = "yes", wait_seconds = case[1] } })
			helpers.assert_eq(#r.reads, case[2] + 1)
			near(r.outcome.latency_ms, 80 + (case[2] - 1) * 50, "one gap after the only key, then the polls")
			helpers.assert_nil(r.outcome.effect_ms)
		end
	end)

	helpers.it("times the awaited text from the last key", function()
		local r = run({ keys = { "a", "b" }, options = { until_text = "yes", wait_seconds = 1 },
			field_text = function(read) return read >= 3 and "yes" or "no" end })
		-- Last key at 0.68 s, typing ends one gap later, third poll two polls on.
		near(r.outcome.effect_ms, 80 + 2 * 50, "effect")
		helpers.assert_eq(#r.reads, 4)
	end)

	helpers.it("times a shown prediction from the last key", function()
		local asked = 0
		local engine = { is_visible = function()
			asked = asked + 1
			return asked >= 3
		end }
		local r = run({ options = { until_prediction = true, wait_seconds = 1 },
			on_key = function() package.loaded["ai.engine.prediction.engine"] = engine end })
		near(r.outcome.effect_ms, 80 + 2 * 50, "effect")
		helpers.assert_eq(#r.reads, 1)
	end)

	helpers.it("sees no prediction without a visible engine", function()
		for _, engine in ipairs({ false, {}, { is_visible = function() return "yes" end } }) do
			local r = run({ options = { until_prediction = true, wait_seconds = 0.1 },
				on_key = function() package.loaded["ai.engine.prediction.engine"] = engine or nil end })
			helpers.assert_nil(r.outcome.effect_ms)
			helpers.assert_eq(#r.reads, 1)
		end
	end)

	helpers.it("stops polling once the bound settled the run", function()
		local r = run({ options = { until_text = "never", wait_seconds = 10, bound_seconds = 1 },
			field_text = function() return "no" end })
		helpers.assert_eq(r.outcome.aborted, "scratch_bound")
		helpers.assert_true(#r.reads >= 5 and #r.reads <= 8, "reads stop at the bound: " .. #r.reads)
		helpers.assert_eq(r.outcomes, 1)
	end)
end)

helpers.describe("scratch typing ended while the focus is read (selftest-window-withdrawn)", function()
	helpers.it("types nothing more and leaves no selftest window published", function()
		local skipped = false
		local result = Scratch.run({ keys = { "a", "b" }, front_is_other = function(run)
			if #run.emitted == 1 and not skipped then
				skipped = true
				-- The person skips the step: its message arrives during the read.
				run.page_message({})
				run.published = nil
			end
			return false
		end })
		helpers.assert_eq(result.outcome.aborted, "skipped_by_person")
		helpers.assert_eq(result.emitted, { "a" })
		helpers.assert_eq(result.retracted, 7)
		helpers.assert_nil(result.published, "nothing is published after the end")
	end)

	helpers.it("reads nothing more for the next key once the step was skipped", function()
		local asked = 0
		local result = Scratch.run({ keys = { "a", "b" }, on_key = function(_, run)
			run.page_message({})
			local front = hs.application.frontmostApplication
			hs.application.frontmostApplication = function() asked = asked + 1; return front() end
		end })
		helpers.assert_eq(result.outcome.aborted, "skipped_by_person")
		helpers.assert_eq(result.emitted, { "a" })
		helpers.assert_eq(asked, 1, "only the check of the application that came back")
	end)
end)
