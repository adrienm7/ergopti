--- tests/unit/shortcuts/engine/text_actions/wrap/test_text_owner_quiesce.lua

--- ==============================================================================
--- MODULE: Text Owner Quiesce
--- DESCRIPTION:
--- A pause, a resume or a failing delayed step never reports an action settled
--- while it still owes a clipboard, a timer or a native transaction.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.shortcuts.engine.text_actions.wrap.wrap_world")

local function raise_on(w, fragments)
	w.on_log = function(_, text)
		for _, fragment in ipairs(fragments) do
			if text:find(fragment, 1, true) then error("log sink exploded") end
		end
	end
end

--- Takes a replacement to its copy delay, then revokes it and fires that delay
--- with a refused restore.
local function revoke_at_copy_delay(w)
	local current = true
	w.text.replace_copied_selection("ab", "CD", nil, function() end, function() return current end)
	w.complete("complete")
	current = false
	w.plan.restore = { "false" }
end

helpers.describe("text owner: a delayed step that raises", function()
	helpers.it("logs it and settles the action it broke", function()
		World.run(nil, function(w)
			revoke_at_copy_delay(w)
			raise_on(w, { "no longer current" })
			w.fire()
			helpers.assert_true(World.logged(w, "error", "timer callback failed"))
			helpers.assert_eq(w.clipboard, w.initial)
			helpers.assert_eq(w.text.has_pending_text_action(), false)
		end)
	end)

	helpers.it("leaves a closed owner when even the error log raises", function()
		World.run(nil, function(w)
			revoke_at_copy_delay(w)
			raise_on(w, { "no longer current", "timer callback failed" })
			helpers.assert_eq(pcall(w.fire), false)
			w.on_log = nil
			helpers.assert_eq(w.text.surround_with_parens(), true, "the next action settles the leftover")
		end)
	end)
end)

helpers.describe("text owner: what a pause reports", function()
	helpers.it("cannot be resumed from inside the native write it interrupted", function()
		World.run(nil, function(w)
			local resumed
			w.plan.set = { function()
				w.text.pause_text_actions()
				resumed = w.text.resume_text_actions()
				return true
			end }
			w.text.wrap_selection("ab", "(", ")")
			helpers.assert_eq(resumed, false)
		end)
	end)

	helpers.it("keeps the owner when its cleanup hook raises", function()
		World.run(nil, function(w)
			local scheduler = package.loaded["core.events.timer_scheduler"]
			local broken = false
			scheduler.awake_time = function()
				if broken then error("clock exploded") end
				return w.now
			end
			w.text.toggle_uppercase()
			w.complete("complete")
			broken = true
			helpers.assert_eq(w.text.pause_text_actions(), false)
			helpers.assert_eq(w.text.resume_text_actions(), false)
			helpers.assert_true(World.logged(w, "error", "transform quiesce hook failed: "))
			helpers.assert_true(World.logged(w, "error", "clock exploded"))
			helpers.assert_eq(w.calls.restore, 0)
		end)
	end)

	helpers.it("stays pending and says why when the clipboard will not come back", function()
		World.run(nil, function(w)
			w.text.toggle_uppercase()
			w.complete("complete")
			w.plan.restore = { "false" }
			w.text.pause_text_actions()
			helpers.assert_true(World.logged(w, "error", "transform clipboard restore remains pending: false."))
			helpers.assert_eq(w.text.has_pending_text_action(), true)
		end)
	end)

	helpers.it("cancels no transaction once every one has ended", function()
		World.run(nil, function(w)
			w.text.toggle_uppercase()
			w.complete("complete")
			helpers.assert_eq(w.text.pause_text_actions(), true)
			helpers.assert_eq(w.calls.input_cancel, 0)
		end)
	end)

	helpers.it("frees a half-acquired transaction only once its cancel is accepted", function()
		for _, case in ipairs({
			{ answers = { "false", "false", "false", "false" }, pending = true },
			{ answers = { "false" }, pending = false },
		}) do
			World.run(nil, function(w)
				w.plan.retain, w.plan.input_cancel = { "nil" }, case.answers
				helpers.assert_eq(w.text.surround_with_parens(), false)
				helpers.assert_eq(w.text.has_pending_text_action(), case.pending)
				helpers.assert_eq(w.text.pause_text_actions(), not case.pending)
				helpers.assert_eq(w.text.resume_text_actions(), not case.pending)
			end)
		end
	end)
end)

helpers.describe("text owner: a transaction that ends out of turn", function()
	helpers.it("stays pending until the native call it ended inside returns", function()
		World.run(nil, function(w)
			local pending
			w.plan.dispatch = { function()
				w.complete("complete")
				pending = w.text.has_pending_text_action()
				return true
			end }
			w.text.surround_with_parens()
			helpers.assert_eq(pending, true)
		end)
	end)

	helpers.it("keeps an observed transaction pending after its cancel is accepted", function()
		World.run(nil, function(w)
			w.plan.key, w.plan.input_cancel = { "false" }, { function() return true end }
			helpers.assert_eq(w.text.surround_with_parens(), false)
			helpers.assert_eq(w.text.has_pending_text_action(), true)
			w.complete("cancelled")
			helpers.assert_eq(w.text.has_pending_text_action(), false)
		end)
	end)
end)
