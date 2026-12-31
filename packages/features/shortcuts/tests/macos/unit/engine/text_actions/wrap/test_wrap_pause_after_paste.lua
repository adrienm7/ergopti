--- tests/unit/shortcuts/engine/text_actions/wrap/test_wrap_pause_after_paste.lua

--- ==============================================================================
--- MODULE: A Pause Right After A Wrap's Paste (macOS)
--- DESCRIPTION:
--- Pausing the driver between the paste of a wrapped selection and the end of its
--- grace delay leaves the wrapped text on the clipboard for the application still
--- reading it, then gives the user's own clipboard back, every type of it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.shortcuts.text_transform_fixture")

local PART_OF_GRACE = 0.1

helpers.describe("a pause right after a wrap's paste (macOS)", function()
	helpers.it("gives the clipboard back once the application had its time to read", function()
		Fixture.run(function(f)
			helpers.assert_true(f.text.wrap_selection("word", "(", ")"))
			f.complete()
			f.clock = f.clock + PART_OF_GRACE
			f.text.pause_text_actions()
			helpers.assert_eq(f.clipboard["public.utf8-plain-text"], "(word)", "the paste may still be reading it")
			local pending = f.live()
			helpers.assert_eq(#pending, 1, "one timer ends the grace delay")
			helpers.assert_true(math.abs(pending[1].delay - (f.RESTORE - PART_OF_GRACE)) < 1e-6,
				"it waits for what is left of the delay, not for a new one")
			f.fire(pending[1].delay)
			helpers.assert_true(f.restored(), "the user's clipboard is back")
			helpers.assert_eq(#f.live(), 0)
			helpers.assert_true(f.text.resume_text_actions())
			helpers.assert_true(f.text.wrap_selection("again", "[", "]"), "the next wrap is taken")
		end)
	end)

	helpers.it("tries again at once when macOS refuses the restore a first time", function()
		Fixture.run(function(f)
			helpers.assert_true(f.text.wrap_selection("word", "(", ")"))
			f.complete()
			f.text.pause_text_actions()
			local restore, attempts = hs.pasteboard.writeAllData, 0
			hs.pasteboard.writeAllData = function(snapshot)
				attempts = attempts + 1
				if attempts == 1 then return false end
				return restore(snapshot)
			end
			f.fire(f.live()[1].delay)
			helpers.assert_eq(attempts, 2)
			helpers.assert_true(f.restored(), "the user's clipboard is back without another key")
		end)
	end)
end)
