--- tests/unit/shortcuts/engine/text_actions/wrap/test_text_owner_admission.lua

--- ==============================================================================
--- MODULE: Text Owner Admission
--- DESCRIPTION:
--- Which action may start, under which parent, and what a timer the scheduler
--- refuses leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local function scheduler()
	return package.loaded["core.events.timer_scheduler"]
end

helpers.describe("text owner: parents", function()
	helpers.it("treats no parent and an empty one as the shortcut bindings", function()
		for _, parent in ipairs({ false, "" }) do
			World.run(nil, function(w)
				w.text.pause_text_actions(parent or nil)
				helpers.assert_eq(w.text.is_text_actions_paused("shortcut_bindings"), true)
				helpers.assert_eq(w.text.is_text_actions_paused("another_feature"), false)
			end)
		end
	end)

	helpers.it("signs its log lines with its module name", function()
		World.run(nil, function(w)
			local logger, sources = package.loaded["core.logger.engine.logger"], {}
			logger.trace = function(source) sources[#sources + 1] = source end
			w.text.toggle_uppercase()
			helpers.assert_eq(sources, { "shortcuts.actions.text" })
		end)
	end)

	helpers.it("waits for its own unfinished action without blaming another borrower", function()
		World.run(nil, function(w)
			helpers.assert_eq(w.text.wrap_selection("ab", "(", ")"), true)
			helpers.assert_eq(w.text.paste_as_plain_text(), false)
			helpers.assert_eq(World.logged(w, "info", "borrows the clipboard"), false)
		end)
	end)

	helpers.it("stays silent when paused while the destination is read", function()
		World.run(nil, function(w)
			local capture = w.destination.capture_text_destination
			w.destination.capture_text_destination = function()
				w.text.pause_text_actions()
				return capture()
			end
			helpers.assert_eq(w.text.paste_as_plain_text(), false)
			helpers.assert_eq(World.logged(w, "error", "snapshot failed"), false)
			helpers.assert_eq(w.calls.set, 0)
		end)
	end)
end)

--- Drives a transform whose failsafe stop is refused, which keeps a closed owner.
local function leave_cleanup_debt(w)
	helpers.assert_eq(w.text.toggle_uppercase(), true)
	w.count, w.clipboard = w.count + 1, { [World.PLAIN_UTI] = "ab" }
	w.plan.cancel = { "false" }
	for _ = 1, 8 do
		local tx = w.transactions[#w.transactions]
		if tx and not tx.done then w.complete("complete") end
		if w.calls.restore > 0 then break end
		w.fire()
	end
	helpers.assert_eq(w.text.has_pending_text_action(), true)
end

helpers.describe("text owner: a finished action that still owes cleanup", function()
	helpers.it("refuses every late publication of that action", function()
		World.run(nil, function(w)
			leave_cleanup_debt(w)
			local publication = w.transactions[1].publication
			helpers.assert_eq(publication.cached(), false)
			helpers.assert_eq(publication.current(), false)
		end)
	end)

	helpers.it("settles the leftover and starts the next action", function()
		World.run(nil, function(w)
			leave_cleanup_debt(w)
			helpers.assert_eq(w.text.surround_with_parens(), true)
			helpers.assert_eq(#w.armed(), 0, "the refused timer is stopped first")
		end)
	end)
end)

--- Each way the scheduler can fail to hand out a usable one-shot.
--- `never` is a reason the log must not give for that failure.
local REFUSALS = {
	{ name = "a retained timer that never committed", cancels = 1, never = "refused: true.",
		arm = function(w) w.plan.after = { function(timer) return timer.handle end } end },
	{ name = "no native timer at all", cancels = 0, never = "refused: true.",
		arm = function(w) w.plan.after = { function() return { observers = {} } end } end },
	{ name = "a scheduler that raises", cancels = 0, reason = "scripted after failure",
		arm = function(w) w.plan.after = { "throw" } end },
	{ name = "a commit without a native timer", cancels = 1,
		arm = function()
			scheduler().after = function() return { observers = {} }, true end
		end },
	{ name = "a pause while the timer is being acquired", cancels = 1,
		arm = function(w)
			local after = scheduler().after
			scheduler().after = function(delay, callback)
				w.text.pause_text_actions()
				return after(delay, callback)
			end
		end },
}

helpers.describe("text owner: a refused one-shot", function()
	helpers.it("starts nothing and leaves no timer behind", function()
		for _, case in ipairs(REFUSALS) do
			World.run(nil, function(w)
				case.arm(w)
				helpers.assert_eq(w.text.toggle_uppercase(), false, case.name)
				helpers.assert_eq(w.calls.cancel, case.cancels, case.name)
				helpers.assert_eq(#w.armed(), 0, case.name)
				helpers.assert_eq(w.calls.clear, 0, case.name)
				helpers.assert_eq(w.text.has_pending_text_action(), false, case.name)
				helpers.assert_true(World.logged(w, "error", "failsafe timer was refused: "), case.name)
				if case.reason then helpers.assert_true(World.logged(w, "error", case.reason), case.name) end
				if case.never then helpers.assert_eq(World.logged(w, "error", case.never), false, case.name) end
			end)
		end
	end)

	helpers.it("marks a payload transient only when the pasteboard took it", function()
		World.run(nil, function(w)
			w.plan.set = { "false" }
			helpers.assert_eq(w.text.paste_as_plain_text(), false)
			helpers.assert_eq(#w.markers, 0)
		end)
	end)
end)
