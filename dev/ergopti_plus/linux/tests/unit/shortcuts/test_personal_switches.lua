--- tests/unit/shortcuts/test_personal_switches.lua

--- ==============================================================================
--- MODULE: Personal Part Switches (Linux)
--- DESCRIPTION:
--- The shortcuts manager owns the switches of the personal parts the user's
--- personal_shortcuts.lua registers ([shortcuts.personal], as on Windows): a
--- switch saved through it reads back at the next start, the Shortcuts scope
--- carries the switches in its candidate and applies them, and the unused-key
--- cleanup counts every saved switch as read.
---
--- ROOT CAUSE ENCODED:
--- Only Windows let the personal file register parts with a tray switch; the
--- Linux file had no way to be switched part by part.
--- ==============================================================================

local helpers = require("tests.helpers")
local sandbox = require("tests.lua.settings.unused_keys_contract").sandbox

helpers.describe("personal part switches (Linux shortcuts manager)", function()
	helpers.it("saves a switch and reads it back at the next start (personal-switch-round-trip)", function()
		sandbox.with_config('[shortcuts]\nenabled = true\n[foreign]\nvalue = "keep"\n', function(path)
			local manager = helpers.load_module("shortcuts.engine.manager")
			manager.init({ persist = true, config_path = path })
			helpers.assert_eq(next(manager.personal_switches()), nil, "no switch is saved yet")
			helpers.assert_eq(manager.set_personal_switch("lock_screen", true), true)
			local bytes = sandbox.read_bytes(path)
			helpers.assert_true(bytes:find("[shortcuts.personal]", 1, true) ~= nil, "the switch has its table")
			helpers.assert_true(bytes:find('value = "keep"', 1, true) ~= nil, "foreign rows are kept")
			local restarted = helpers.load_module("shortcuts.engine.manager")
			restarted.init({ persist = true, config_path = path })
			helpers.assert_eq(restarted.personal_switches().lock_screen, true, "the switch reads back")
		end)
	end)

	helpers.it("reads a malformed table as every part off", function()
		sandbox.with_config('[shortcuts]\nenabled = true\n[shortcuts.personal]\nlock_screen = "yes"\n', function(path)
			local manager = helpers.load_module("shortcuts.engine.manager")
			manager.init({ persist = true, config_path = path })
			helpers.assert_eq(next(manager.personal_switches()), nil, "nothing is read from a malformed table")
		end)
	end)

	helpers.it("carries the switches through a scope candidate and its apply", function()
		sandbox.with_config('[shortcuts]\nenabled = true\n', function(path)
			local manager = helpers.load_module("shortcuts.engine.manager")
			manager.init({ persist = true, config_path = path })
			local candidate = manager.configuration_candidate({ shortcuts = { personal = { music = true } } })
			helpers.assert_eq(candidate.personal.music, true, "the candidate holds the document's switches")
			local owner = {}
			helpers.assert_eq(manager.acquire_configuration(owner), true)
			helpers.assert_eq(manager.set_personal_switch("music", false), false, "a transaction blocks a direct write")
			helpers.assert_eq(manager.apply_configuration(owner, candidate), true)
			helpers.assert_eq(manager.configuration_snapshot(owner).personal.music, true)
			helpers.assert_eq(manager.release_configuration(owner), true)
			helpers.assert_eq(manager.personal_switches().music, true, "the applied switch is live")
			helpers.assert_true(not pcall(manager.configuration_candidate, { shortcuts = { personal = { music = 1 } } }),
				"a non-boolean switch is refused")
		end)
	end)

	helpers.it("marks every saved switch as read for the unused-key cleanup", function()
		local manager = helpers.load_module("shortcuts.engine.manager")
		local marked = {}
		manager.mark_config_reads({ shortcuts = { personal = { lock_screen = true, music = false } } },
			function(...) marked[#marked + 1] = table.concat({ ... }, ".") end)
		table.sort(marked)
		helpers.assert_eq(table.concat(marked, ","), "shortcuts.personal.lock_screen,shortcuts.personal.music")
	end)
end)
