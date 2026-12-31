--- tests/unit/metrics/engine/collector/test_odd_names.lua

--- ==============================================================================
--- MODULE: Odd but Ordinary Names (Linux)
--- DESCRIPTION:
--- A window title and an application name are the user's words: whatever they
--- say, short, numeric or a word the program itself might use, they are kept
--- through a locked screen and counted in the switches like any other.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.metrics.keystats_world")

local APP, LOCKED_MS = "editor", 60000
local NAMES = { "0", "nil", "false", "unknown", "mutated", " ", "été", "a.b.c" }

helpers.describe("an ordinary name, however odd", function()
	for _, name in ipairs(NAMES) do
		World.it(("keeps the title %q reported behind a locked screen"):format(name), function(w)
			w.kl.on_app_focus(APP, w.advance(10))
			w.kl.on_screen_lock(true, w.advance(1000))
			w.kl.set_window_title(APP, name, w.advance(10))
			w.kl.on_screen_lock(false, w.advance(LOCKED_MS))
			w.kl.set_window_title(APP, "next", w.advance(3000))
			w.kl.flush()
			local rows = w.raw("windows")
			helpers.assert_eq(#rows, 1)
			helpers.assert_eq({ rows[1].prev_title, rows[1].next_title, rows[1].duration_ms }, { name, "next", 3000 })
		end)

		World.it(("counts the switch to the application %q"):format(name), function(w)
			w.kl.on_app_focus(APP, w.advance(10))
			w.kl.on_app_focus(name, w.advance(1000))
			w.kl.flush()
			local switches = w.upserts("switch_to")
			helpers.assert_eq(#switches, 1)
			local row = switches[1][1]
			helpers.assert_eq({ row.app_from, row.app_to, row.count }, { APP, name, 1 })
		end)
	end
end)
