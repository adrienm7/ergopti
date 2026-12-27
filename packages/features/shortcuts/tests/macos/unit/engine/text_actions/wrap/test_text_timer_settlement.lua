--- tests/unit/shortcuts/engine/text_actions/wrap/test_text_timer_settlement.lua

--- ==============================================================================
--- MODULE: Text Timer Settlement
--- DESCRIPTION:
--- A delayed stage runs once, when its timer is both due and settled, and a
--- timer the scheduler will not stop keeps the action pending until it settles.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local function scheduler()
	return package.loaded["core.events.timer_scheduler"]
end

--- Starts an uppercase toggle and answers its copy, leaving two armed timers:
--- the ownership failsafe and the copy settle delay.
local function copied(w)
	helpers.assert_eq(w.text.toggle_uppercase(), true)
	w.count, w.clipboard = w.count + 1, { [World.PLAIN_UTI] = "ab" }
	w.complete("complete")
	helpers.assert_eq(#w.armed(), 2)
end

local function copy_timer(w)
	for _, timer in ipairs(w.armed()) do
		if timer.delay == World.DELAYS.clipboard_copy_settle_ms then return timer end
	end
	error("no copy settle timer")
end

helpers.describe("text timers: due and settled", function()
	helpers.it("runs no stage for a timer that settles without being due", function()
		World.run(nil, function(w)
			copied(w)
			for _, timer in ipairs(w.armed()) do w.settle(timer.handle) end
			helpers.assert_eq(w.calls.set, 0)
			helpers.assert_eq(World.logged(w, "error", "aborted"), false)
			helpers.assert_eq(w.text.has_pending_text_action(), true)
		end)
	end)

	helpers.it("runs a due stage only once its native timer settles", function()
		World.run(nil, function(w)
			copied(w)
			local timer = copy_timer(w)
			w.now = timer.due
			timer.callback()
			helpers.assert_eq(w.calls.set, 0)
			w.settle(timer.handle)
			helpers.assert_eq(w.calls.set, 1)
		end)
	end)

	helpers.it("ignores a callback delivered before the handle is handed out", function()
		World.run(nil, function(w)
			local after = scheduler().after
			scheduler().after = function(delay, callback)
				callback()
				return after(delay, callback)
			end
			helpers.assert_eq(w.text.toggle_uppercase(), true)
			helpers.assert_eq(World.logged(w, "error", "ownership timeout"), false)
		end)
	end)
end)

helpers.describe("text timers: a refused stop", function()
	helpers.it("names what the scheduler answered", function()
		for answer, detail in pairs({ ["false"] = "pending: false.", throw = "scripted cancel failure" }) do
			World.run(nil, function(w)
				helpers.assert_eq(w.text.paste_as_plain_text(), true)
				w.plan.cancel = { answer }
				helpers.assert_eq(w.text.pause_text_actions(), false)
				helpers.assert_true(World.logged(w, "error", "cleanup remains pending"), answer)
				helpers.assert_true(World.logged(w, "error", detail), answer)
			end)
		end
	end)

	helpers.it("watches each handle for settlement exactly once", function()
		World.run(nil, function(w)
			helpers.assert_eq(w.text.wrap_selection("ab", "(", ")"), true)
			local handle = w.armed()[1].handle
			w.plan.cancel = { "false" }
			w.text.pause_text_actions()
			helpers.assert_eq(#handle.observers, 1)
		end)
	end)

	helpers.it("subscribes again after a refused watch, then drains on settlement", function()
		for answer, detail in pairs({ ["false"] = "refused: false.", throw = "scripted observe failure" }) do
			World.run(nil, function(w)
				w.plan.observe = { answer }
				helpers.assert_eq(w.text.paste_as_plain_text(), true)
				helpers.assert_true(World.logged(w, "error", "settlement observer was refused"), answer)
				helpers.assert_true(World.logged(w, "error", detail), answer)
				local handle = w.armed()[1].handle
				w.plan.cancel = { "false" }
				helpers.assert_eq(w.text.pause_text_actions(), false)
				helpers.assert_eq(#handle.observers, 1, answer)
				w.settle(handle)
				helpers.assert_eq(w.text.has_pending_text_action(), false, answer)
			end)
		end
	end)

	helpers.it("stops no timer a sibling stop already settled", function()
		World.run(nil, function(w)
			copied(w)
			w.plan.cancel = { function()
				for _, timer in ipairs(w.armed()) do w.settle(timer.handle) end
				return true
			end }
			helpers.assert_eq(w.text.pause_text_actions(), true)
			helpers.assert_eq(w.calls.cancel, 1)
		end)
	end)

	helpers.it("reports an unclean pause when a stop fails yet settles", function()
		World.run(nil, function(w)
			copied(w)
			local function stopped_but_refused(handle) w.settle(handle); return false end
			w.plan.cancel = { stopped_but_refused, stopped_but_refused }
			helpers.assert_eq(w.text.pause_text_actions(), false)
			helpers.assert_eq(w.text.has_pending_text_action(), false)
		end)
	end)
end)

helpers.describe("text timers: a refused stop, part 2", function()
	helpers.it("keeps admission closed when a re-entrant resume overtakes a failing one", function()
		World.run(nil, function(w)
			copied(w)
			w.plan.cancel = { "false", "false" }
			helpers.assert_eq(w.text.pause_text_actions(), false)
			w.plan.cancel = { function()
				helpers.assert_eq(w.text.resume_text_actions(), true)
				return false
			end }
			helpers.assert_eq(w.text.resume_text_actions(), false)
			helpers.assert_eq(w.text.is_text_actions_paused(), true)
		end)
	end)

	helpers.it("retries the restore of a rollback whose watch had been refused", function()
		World.run(nil, function(w)
			w.plan.observe = { function() w.destination.revoke(); return false end }
			w.plan.restore = { "false", "false" }
			helpers.assert_eq(w.text.wrap_selection("ab", "(", ")"), false)
			helpers.assert_eq(#w.armed(), 1, "a restore retry is armed")
			w.fire()
			helpers.assert_eq(w.clipboard, w.initial)
			helpers.assert_eq(w.text.has_pending_text_action(), false)
		end)
	end)
end)

helpers.describe("text timers: a timer that outlives its action", function()
	helpers.it("stops a retained grace timer the scheduler would not commit", function()
		World.run(nil, function(w)
			helpers.assert_eq(w.text.wrap_selection("ab", "(", ")"), true)
			w.complete("complete")
			w.plan.after = { function(timer) return timer.handle end }
			helpers.assert_eq(w.text.pause_text_actions(), false)
			helpers.assert_eq(#w.armed(), 1, "a fresh grace timer replaces it")
			w.fire()
			helpers.assert_eq(w.clipboard, w.initial)
			helpers.assert_eq(w.text.has_pending_text_action(), false)
		end)
	end)

	helpers.it("runs no timer that fires inside a read a pause interrupted", function()
		World.run(nil, function(w)
			helpers.assert_eq(w.text.toggle_uppercase(), true)
			w.count, w.clipboard = w.count + 1, { [World.PLAIN_UTI] = "ab" }
			w.complete("complete")
			local restores_during_read
			w.plan.get = { function()
				w.text.pause_text_actions()
				-- The copy delay has already fired: the failsafe is what remains.
				w.fire()
				restores_during_read = w.calls.restore
				return "ab"
			end }
			w.fire()
			helpers.assert_eq(restores_during_read, 0)
			helpers.assert_eq(World.logged(w, "error", "ownership timeout"), false)
		end)
	end)
end)
