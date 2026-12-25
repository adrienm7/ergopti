--- tests/unit/diagnostics/ui/test_report_shortcut_mutants.lua

--- ==============================================================================
--- MODULE: Bug Report Shortcut Modifier Bits (Linux)
--- DESCRIPTION:
--- Alt and Super are read at their exact GDK bits, whatever higher bits the
--- state also carries.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")

local SHIFT_AND_CONTROL = 1 + 4
local ALT, SUPER, RELEASE = 8, 0x4000000, 0x40000000

helpers.describe("bug report shortcut modifier bits", function()
	helpers.it("reads Alt and Super at their own bit beside higher bits", function()
		Doubles.with({
			["diagnostics.engine.report_shortcut"] = { new = function() return function() end end },
			["core.timing.engine.timings"] = { ms = function() return 1 end },
			["core.logger.engine.monotonic"] = { now_ms = function() return 0 end },
		}, { "diagnostics.ui.report_shortcut" }, function()
			local Shortcut = require("diagnostics.ui.report_shortcut")
			local function press(extra)
				return Shortcut.on_key_press({ keyval = 0x72, state = SHIFT_AND_CONTROL + extra })
			end
			helpers.assert_eq(press(ALT + 64), false, "Alt held")
			helpers.assert_eq(press(64), true, "Alt not held")
			helpers.assert_eq(press(SUPER + RELEASE), false, "Super held")
			helpers.assert_eq(press(RELEASE), true, "Super not held")
		end)
	end)
end)
