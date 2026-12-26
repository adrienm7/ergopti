--- tests/unit/diagnostics/ui/test_report_shortcut_bind_options.lua

--- ==============================================================================
--- MODULE: Bug Report Shortcut Binding
--- DESCRIPTION:
--- The bug report chord binds without the Accessibility permission: a user who
--- never granted it still needs a way to report that.
--- ==============================================================================

local helpers = require("tests.helpers")

local REGISTRAR = "platform.input.hotkey_registrar"
local TARGET = "diagnostics.ui.report_shortcut"

helpers.describe("bug report shortcut binding", function()
	helpers.it("asks the registrar for a chord that needs no Accessibility", function()
		local options
		helpers.with_stub_scope({ REGISTRAR, TARGET }, function()
			package.loaded[REGISTRAR] = {
				bind = function(_, _, given) options = given; return "handle" end,
				unbind = function() return true end,
			}
			package.loaded[TARGET] = nil
			local Shortcut = require(TARGET)
			helpers.assert_true(Shortcut.start(function() end, {
				own_bundle = "org.example.own",
				watch = function() return { stop = function() end } end,
				frontmost = function() return true, "org.example.own" end,
				now = function() return 0 end,
				repeat_ms = 1,
			}))
			Shortcut.stop()
		end)
		helpers.assert_eq(options, { without_accessibility = true })
	end)
end)
