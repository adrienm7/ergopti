--- tests/unit/shortcuts/engine/text_actions/transform/test_transform_restore_retry.lua

--- ==============================================================================
--- MODULE: Transform Clipboard Restore Retry
--- DESCRIPTION:
--- A refused restore keeps the transform's owner and is retried once at a time,
--- through a timer or, when no timer can be armed, a deferred callback, until the
--- user's clipboard is back. Nothing is pasted or reported done before that.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.text_transform_fixture")

local DONE = "done: Text transformation completed after clipboard retry."
local UNARMED = "error: Text transform clipboard restore retry could not be armed:"

--- Brings a transform to its final restore, with the restore refused.
local function refused_at_the_end(f, arrange)
	f.text.toggle_uppercase()
	f.advance("reselect", "ab")
	f.restore_mode = "false"
	if arrange then arrange() end
	f.fire(f.RESTORE)
end

--- Asserts the owner is still held and refuses a successor.
local function held(f)
	helpers.assert_eq(f.restored(), false)
	helpers.assert_eq(f.text.has_pending_text_action(), true)
	helpers.assert_eq(f.text.toggle_uppercase(), false)
	helpers.assert_eq(f.logged(DONE), 0)
end

local function released(f)
	helpers.assert_eq(f.restored(), true)
	helpers.assert_eq(f.text.has_pending_text_action(), false)
	helpers.assert_eq(#f.live(), 0)
end

helpers.describe("text transform restore: retried by timer", function()
	helpers.it("retries until the clipboard is back", function()
		Fixture.run(function(f)
			refused_at_the_end(f)
			helpers.assert_eq(f.logged("error: Text transform clipboard restore refused:"), 1)
			for attempt = 1, 2 do
				held(f)
				helpers.assert_eq(#f.live(f.RESTORE), 1, "one retry at a time")
				f.fire(f.RESTORE)
				helpers.assert_eq(f.logged("error: Text transform clipboard restore retry refused:"), attempt)
			end
			f.restore_mode = nil
			f.fire(f.RESTORE)
			helpers.assert_eq(f.logged(DONE), 1)
			released(f)
		end)
	end)

	helpers.it("names the native reason of a refused restore", function()
		Fixture.run(function(f)
			refused_at_the_end(f, function() f.restore_mode = "raise" end)
			helpers.assert_eq(f.logged("restore exploded"), 1, table.concat(f.logs, "\n"))
			held(f)
		end)
	end)

	helpers.it("reports no abort when the completed message itself fails", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			local failsafe = f.live(f.FAILSAFE)[1]
			failsafe.refuse_stop = true
			f.advance("reselect", "ab")
			f.raising_log = "done: Text transformation completed."
			f.fire(f.RESTORE)
			helpers.assert_eq(f.logged("error: Text transform clipboard restore callback failed:"), 1)
			helpers.assert_eq(f.logged("error: Text transform aborted"), 0)
			helpers.assert_eq(f.restored(), true)
		end)
	end)

	helpers.it("arms one retry when a second refusal follows the first", function()
		Fixture.run(function(f)
			local current = true
			f.text.read_copied_selection(nil, function() end, nil, function() return current end)
			-- The failsafe expires while Cmd+C is still pending.
			f.fire(f.FAILSAFE)
			helpers.assert_eq(#f.live(f.RESTORE), 1)
			local armed = f.live(f.RESTORE)[1]
			current, f.restore_mode = false, "false"
			f.complete()
			helpers.assert_eq(#f.live(f.RESTORE), 1, "the armed retry is not doubled")
			helpers.assert_true(f.live(f.RESTORE)[1] == armed, "nor is its delay started over")
			f.restore_mode = nil
			f.fire(f.RESTORE)
			released(f)
			helpers.assert_eq(f.logged(DONE), 1, "a cleanup timer ignores the revoked continuation")
		end)
	end)
end)

helpers.describe("text transform restore: retried by timer, part 2", function()
	helpers.it("pastes nothing once the failsafe abandoned the pipeline", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.fire(f.FAILSAFE)
			f.complete()
			f.app_copies("ab")
			if f.live(f.COPY)[1] then f.fire(f.COPY) end
			for _, event in ipairs(f.events) do
				helpers.assert_nil(event:find("write:", 1, true))
			end
			helpers.assert_eq(#f.live(f.RESTORE), 1)
			f.fire(f.RESTORE)
			released(f)
			helpers.assert_eq(f.logged("error: Text transform aborted at"), 1, "one abort is reported")
		end)
	end)

	helpers.it("reports one abort when a failed terminal follows the failsafe", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.fire(f.FAILSAFE)
			f.complete("failed")
			helpers.assert_eq(f.logged("error: Text transform aborted at"), 1)
		end)
	end)

	helpers.it("waits for refusing timers, then arms exactly one retry", function()
		Fixture.run(function(f)
			f.write_mode, f.restore_mode = "false", "false"
			f.on_timer_start = function(timer)
				timer.refuse_stop = timer.delay == f.FAILSAFE or timer.delay == f.PASTE
			end
			f.text.toggle_uppercase()
			f.advance("read", "ab")
			f.on_timer_start = nil
			held(f)
			helpers.assert_eq(#f.live(f.RESTORE), 0, "no retry while a business timer is live")
			local stuck = { f.live(f.FAILSAFE)[1], f.live(f.PASTE)[1] }
			for _, timer in ipairs(stuck) do timer.refuse_stop = false end
			stuck[1].callback()
			helpers.assert_eq(#f.live(), 1)
			helpers.assert_eq(#f.live(f.RESTORE), 1)
			f.restore_mode = nil
			f.fire(f.RESTORE)
			released(f)
		end)
	end)
end)

helpers.describe("text transform restore: retried by timer, part 3", function()
	helpers.it("keeps a retry timer the scheduler could not stop", function()
		Fixture.run(function(f)
			refused_at_the_end(f, function()
				f.refused_delays[f.RESTORE] = true
				f.on_read = nil
			end)
			-- The retry was refused and retained nothing: the deferred path owns it.
			helpers.assert_eq(#f.deferred, 1)
		end)
		Fixture.run(function(f)
			local retained
			refused_at_the_end(f, function()
				local native = _G.hs.timer.new
				_G.hs.timer.new = function(delay, callback)
					local timer = native(delay, callback)
					if delay == f.RESTORE and not retained then
						retained = timer
						timer.refuse_stop = true
						function timer:start() self.live = true; return false end
					end
					return timer
				end
			end)
			helpers.assert_not_nil(retained)
			helpers.assert_eq(#f.deferred, 0, "a retained timer is the only retry owner")
			held(f)
			retained.refuse_stop = false
			retained.callback()
			helpers.assert_eq(#f.live(f.RESTORE), 1)
			f.restore_mode = nil
			f.fire(f.RESTORE)
			released(f)
		end)
	end)
end)

--- Refuses every further restore timer so only the deferred path remains.
local function deferred_at_the_end(f, mode)
	f.defer_mode = mode
	refused_at_the_end(f, function() f.refused_delays[f.RESTORE] = true end)
end

helpers.describe("text transform restore: retried by deferred callback", function()
	helpers.it("retries from the deferred callback until the clipboard is back", function()
		Fixture.run(function(f)
			deferred_at_the_end(f)
			helpers.assert_eq(#f.deferred, 1)
			helpers.assert_eq(f.deferred[1].label, "text transform clipboard restore recovery")
			helpers.assert_eq(f.logged(UNARMED), 0)
			held(f)
			f.deferred[1].callback()
			helpers.assert_eq(#f.deferred, 2, "a refused deferred retry is deferred again")
			f.restore_mode = nil
			f.deferred[2].callback()
			helpers.assert_eq(f.logged(DONE), 1)
			helpers.assert_eq(f.logged("deferred restore callback failed"), 0)
			released(f)
		end)
	end)

	helpers.it("does not defer twice for one pending retry", function()
		Fixture.run(function(f)
			local current = true
			f.text.read_copied_selection(nil, function() end, nil, function() return current end)
			f.refused_delays[f.RESTORE] = true
			f.fire(f.FAILSAFE)
			current, f.restore_mode = false, "false"
			f.complete()
			helpers.assert_eq(#f.deferred, 1)
		end)
	end)

	helpers.it("reports a retry that no path can arm", function()
		for _, mode in ipairs({ "false", "raise", "inline" }) do
			Fixture.run(function(f)
				deferred_at_the_end(f, mode)
				helpers.assert_eq(f.logged(UNARMED), 1, mode)
				helpers.assert_eq(f.restore_attempts, 1, mode .. " restores nothing during installation")
				held(f)
			end)
		end
		Fixture.run(function(f)
			refused_at_the_end(f, function()
				f.refused_delays[f.RESTORE] = true
				f.synthetic.defer_after_callback = nil
			end)
			helpers.assert_eq(f.logged(UNARMED), 1)
			held(f)
		end)
	end)

	helpers.it("ignores a deferred retry that arrives while paused", function()
		Fixture.run(function(f)
			deferred_at_the_end(f)
			helpers.assert_eq(f.text.pause_text_actions(), false)
			local attempts = f.restore_attempts
			f.deferred[1].callback()
			helpers.assert_eq(f.restore_attempts, attempts)
			f.restore_mode = nil
			helpers.assert_eq(f.text.pause_text_actions(), true)
			helpers.assert_eq(f.restored(), true)
		end)
	end)

	helpers.it("reports a deferred retry that raises", function()
		Fixture.run(function(f)
			deferred_at_the_end(f)
			f.restore_mode, f.raising_log = nil, DONE
			f.deferred[1].callback()
			helpers.assert_eq(f.logged("error: Text transform deferred restore callback failed:"), 1)
			helpers.assert_eq(f.restored(), true)
		end)
	end)
end)

helpers.describe("text transform restore: refused before any paste", function()
	helpers.it("runs no empty or decline callback until the clipboard is back", function()
		for _, selection in ipairs({ "", "word" }) do
			Fixture.run(function(f)
				local calls = 0
				local function called() calls = calls + 1 end
				f.text.read_copied_selection(nil, called, called)
				f.restore_mode = "false"
				f.advance("read", selection)
				helpers.assert_eq(calls, 0, "selection '" .. selection .. "'")
				helpers.assert_eq(f.logged("error: Text transform clipboard restore refused:"), 1)
				held(f)
				f.restore_mode = nil
				f.fire(f.RESTORE)
				released(f)
			end)
		end
	end)
end)
