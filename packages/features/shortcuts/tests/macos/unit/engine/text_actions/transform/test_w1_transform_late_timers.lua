--- tests/unit/shortcuts/engine/text_actions/transform/test_w1_transform_late_timers.lua

--- ==============================================================================
--- MODULE: Transform Late Timers And Revoked Owners
--- DESCRIPTION:
--- What a transform may still arm, retry or emit once its business work is over:
--- a late stage timer, a second restore request, a revoked continuation and a
--- completion callback that starts the next transform.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.text_transform_fixture")

local UNARMED = "error: Text transform clipboard restore retry could not be armed:"
local IGNORED = "debug: Text transform ignored — a previous one still owns the clipboard."

--- Native restore timers created so far, live or not.
local function restore_timers(f)
	local count = 0
	for _, timer in ipairs(f.timers) do
		if timer.delay == f.RESTORE then count = count + 1 end
	end
	return count
end

helpers.describe("text transform: a restore no path could arm", function()
	helpers.it("reports it once, also when a later stage timer settles", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.refused_delays[f.RESTORE], f.defer_mode, f.restore_mode = true, "false", "false"
			f.fire(f.FAILSAFE)
			helpers.assert_eq(f.logged(UNARMED), 1)
			-- Cmd+C completes afterwards and its settle delay elapses.
			f.complete()
			f.app_copies("ab")
			f.fire(f.COPY)
			helpers.assert_eq(f.logged(UNARMED), 1)
			helpers.assert_eq(#f.live(), 0)
		end)
	end)
end)

helpers.describe("text transform: a second restore request", function()
	helpers.it("arms one retry when the refused stop is accepted by then", function()
		Fixture.run(function(f)
			f.on_timer_start = function(timer) timer.refuse_stop = timer.delay == f.FAILSAFE end
			-- A refused Cmd+C whose cancellation is still pending.
			f.emit_mode, f.cancel_mode = "false", "hold"
			helpers.assert_eq(f.text.toggle_uppercase(), false)
			helpers.assert_eq(#f.live(f.RESTORE), 0, "the failsafe is still live")
			f.on_timer_start = nil
			f.live(f.FAILSAFE)[1].refuse_stop = false
			f.destination.revoke()
			f.restore_mode = "false"
			f.complete()
			helpers.assert_eq(#f.live(f.RESTORE), 1)
			f.restore_mode = nil
			f.fire(f.RESTORE)
			helpers.assert_eq(f.restored(), true)
		end)
	end)
end)

helpers.describe("text transform: an owner revoked during the paste grace", function()
	helpers.it("arms no business timer for it", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("paste", "ab")
			-- The focus moves before the reselection, within the paste grace, while
			-- the restore timer is refused and the log sink fails once.
			f.destination.revoke()
			f.refused_delays[f.RESTORE] = true
			f.raising_log = "info: Text transform stopped"
			f.fire(f.RESELECT)
			f.raising_log, f.refused_delays = nil, {}
			helpers.assert_eq(f.logged("error: Text transform reselection timer callback failed:"), 1)
			local before = restore_timers(f)
			f.deferred[1].callback()
			helpers.assert_eq(restore_timers(f), before, "a revoked owner arms only its grace")
			f.clock = f.clock + 1
			f.deferred[2].callback()
			helpers.assert_eq(f.restored(), true)
			helpers.assert_eq(f.text.has_pending_text_action(), false)
		end)
	end)
end)

helpers.describe("text transform: a continuation revoked just before Cmd+C", function()
	helpers.it("emits no key and gives the clipboard back", function()
		Fixture.run(function(f)
			local asked = 0
			-- Current for the entry check and both checks around the clipboard clear.
			local function current()
				asked = asked + 1
				return asked <= 3
			end
			helpers.assert_eq(f.text.read_copied_selection(nil, function() end, nil, current), false)
			helpers.assert_eq(f.events, { "clear", "restore" })
			helpers.assert_eq(f.text.has_pending_text_action(), false)
		end)
	end)
end)

helpers.describe("text transform: a callback that starts the next one", function()
	helpers.it("leaves the successor marked as owning the clipboard", function()
		Fixture.run(function(f)
			local started
			f.text.read_copied_selection(nil, function() end, function()
				started = f.text.toggle_uppercase()
			end)
			f.advance("read", "")
			helpers.assert_eq(started, true)
			helpers.assert_eq(f.text.toggle_uppercase(), false)
			helpers.assert_eq(f.logged(IGNORED), 1)
		end)
	end)
end)

helpers.describe("text transform: a clipboard write raising a non-string", function()
	helpers.it("pastes nothing and gives the clipboard back", function()
		Fixture.run(function(f)
			_G.hs.pasteboard.setContents = function() error(true) end
			f.text.toggle_uppercase()
			f.advance("read", "ab")
			helpers.assert_eq(f.logged("error: Text transform aborted at clipboard write:"), 1)
			helpers.assert_eq(#f.live(f.PASTE), 0)
			helpers.assert_eq(f.restored(), true)
		end)
	end)
end)

helpers.describe("text transform: the shared case table", function()
	helpers.it("is loaded once, by the first case action", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("restore", "ab")
			package.loaded["core.text.engine.unicode_case"] = {
				toggle_upper = function() error("loaded a second time") end,
			}
			f.step = 0
			f.text.toggle_uppercase()
			f.advance("restore", "cd")
			helpers.assert_eq(f.logged("error:"), 0)
		end)
	end)
end)
