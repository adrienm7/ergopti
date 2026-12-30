--- tests/unit/shortcuts/engine/text_actions/transform/test_s1_transform_reentrant_settle.lua

--- ==============================================================================
--- MODULE: Transform Re-entrant Settlement
--- DESCRIPTION:
--- A native call may run other work before it returns. A transform that PAUSE, the
--- ownership failsafe or a RESUME reaches that way starts nothing further, asks
--- for no second recovery and leaves no action running past the resume. A restore
--- refused as the paste grace ends is retried at once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.text_transform_fixture")

helpers.describe("text transform: work reached from inside a native call", function()
	helpers.it("starts no transaction when PAUSE meets a stage timer that settles while armed", function()
		Fixture.run(function(f)
			local scheduler = package.loaded["core.events.timer_scheduler"]
			f.text.toggle_uppercase()
			f.advance("read", "ab")
			f.fire(f.PASTE)
			local native_after = scheduler.after
			scheduler.after = function(delay, callback)
				scheduler.after = native_after
				f.text.pause_text_actions()
				local handle = native_after(delay, callback)
				scheduler.cancel(handle)
				return handle, true
			end
			f.complete()
			helpers.assert_eq(#f.transactions, 2, "nothing is reselected after PAUSE")
			helpers.assert_eq(f.logged("clipboard restore dispatch"), 0)
			local grace = assert(f.live()[1], "the paste grace stays armed")
			f.clock = f.clock + 1
			grace.callback()
			helpers.assert_true(f.restored())
			helpers.assert_eq(f.text.has_pending_text_action(), false)
		end)
	end)

	helpers.it("asks for no recovery once the failsafe gave the clipboard back", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("reselect", "ab")
			local failsafe = f.live(f.FAILSAFE)[1]
			local native_write, refused = hs.pasteboard.writeAllData, false
			hs.pasteboard.writeAllData = function(snapshot)
				if refused then return native_write(snapshot) end
				refused = true
				f.clock = f.clock + f.FAILSAFE
				failsafe.callback()
				return false
			end
			f.fire(f.RESTORE)
			helpers.assert_true(f.restored())
			helpers.assert_eq(#f.deferred, 0, "the returned clipboard owes no retry")
			helpers.assert_eq(#f.live(), 0)
		end)
	end)

	helpers.it("drops an action admitted while a RESUME is still settling", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("reselect", "ab")
			f.text.pause_text_actions()
			f.clock = f.clock + 5
			local native_clock, entered, started = hs.timer.absoluteTime, false, nil
			hs.timer.absoluteTime = function()
				if not entered then
					entered = true
					f.text.resume_text_actions()
					started = f.text.toggle_uppercase()
				end
				return native_clock()
			end
			helpers.assert_true(f.text.resume_text_actions())
			helpers.assert_true(started, "the inner resume had admitted it")
			f.complete()
			f.app_copies("cd")
			helpers.assert_eq(f.live(f.COPY), {}, "the revoked action reads no selection")
			helpers.assert_eq(f.text.has_pending_text_action(), false)
		end)
	end)

end)

helpers.describe("text transform: a restore that meets another settlement", function()
	helpers.it("asks for no recovery once a PAUSE met mid-restore gave the clipboard back", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("reselect", "ab")
			local native_clock, native_write = hs.timer.absoluteTime, hs.pasteboard.writeAllData
			local entered, writes = false, 0
			hs.pasteboard.writeAllData = function(snapshot)
				writes = writes + 1
				if writes == 1 then return native_write(snapshot) end
				return false
			end
			local restore = f.live(f.RESTORE)[1]
			f.clock = f.clock + f.RESTORE
			hs.timer.absoluteTime = function()
				if not entered and restore.live == false then
					entered = true
					f.text.pause_text_actions()
				end
				return native_clock()
			end
			restore.callback()
			helpers.assert_true(entered, "PAUSE reached the restore")
			helpers.assert_true(f.restored())
			helpers.assert_eq(#f.deferred, 0, "the returned clipboard owes no retry")
			helpers.assert_eq(f.text.has_pending_text_action(), false)
		end)
	end)

	helpers.it("retries at once a restore refused when the paste grace ends", function()
		Fixture.run(function(f)
			f.text.toggle_uppercase()
			f.advance("reselect", "ab")
			f.text.pause_text_actions()
			local native_write, refused = hs.pasteboard.writeAllData, false
			hs.pasteboard.writeAllData = function(snapshot)
				if refused then return native_write(snapshot) end
				refused = true
				return false
			end
			local grace = assert(f.live()[1], "the paste grace stays armed")
			f.clock = f.clock + 1
			grace.callback()
			helpers.assert_true(f.restored())
			helpers.assert_eq(f.text.has_pending_text_action(), false)
		end)
	end)
end)
