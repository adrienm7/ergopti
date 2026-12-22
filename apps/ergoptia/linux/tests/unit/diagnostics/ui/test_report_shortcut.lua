--- tests/unit/diagnostics/ui/test_report_shortcut.lua

--- ==============================================================================
--- MODULE: Bug Report Shortcut (Linux)
--- DESCRIPTION:
--- Replays the shared contract, then holds which key of a window is the
--- shortcut: Ctrl+Shift+R exactly, whatever Caps Lock does to the letter.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.diagnostics_report_shortcut_contract")(helpers)

helpers.describe("Linux bug report shortcut (report-shortcut)", function()
	helpers.it("takes Ctrl+Shift+R of our window and leaves every other key", function()
		local saved = package.loaded["diagnostics.ui.healthcheck.report"]
		local reports = 0
		package.loaded["diagnostics.ui.healthcheck.report"] = { report_bug = function() reports = reports + 1 end }
		package.loaded["diagnostics.ui.report_shortcut"] = nil
		local Shortcut = require("diagnostics.ui.report_shortcut")
		local ok, err = pcall(function()
			local both = { CONTROL_MASK = true, SHIFT_MASK = true }
			for _, event in ipairs({
				{ keyval = 0x72, state = { CONTROL_MASK = true } },
				{ keyval = 0x72, state = { SHIFT_MASK = true } },
				{ keyval = 0x52, state = 1 },
				{ keyval = 0x74, state = both },
				{ keyval = 0x52, state = { CONTROL_MASK = true, SHIFT_MASK = true, MOD1_MASK = true } },
				{ keyval = 0x52, state = 13 },
			}) do
				helpers.assert_eq(Shortcut.on_key_press(event), false, "the page keeps this key")
			end
			helpers.assert_eq(reports, 0)
			helpers.assert_true(Shortcut.on_key_press({ keyval = 0x52, state = both }))
			helpers.assert_true(Shortcut.on_key_press({ keyval = 0x72, state = 7 }), "Caps Lock and a numeric state")
			helpers.assert_eq(reports, 1, "the repetition is taken, not reported")
		end)
		package.loaded["diagnostics.ui.healthcheck.report"] = saved
		package.loaded["diagnostics.ui.report_shortcut"] = nil
		if not ok then error(err, 0) end
	end)

	helpers.it("listens in every window of the driver", function()
		local source = helpers.read_driver_source and helpers.read_driver_source("function M.app_caption") or nil
		if source == nil then
			local file = assert(io.open("core/ui/ui/webview_manager.lua", "r"))
			source = file:read("*a")
			file:close()
		end
		helpers.assert_true(source:find("window.on_key_press_event = function(_, event)", 1, true) ~= nil,
			"the one GTK window factory hands its keys to the shortcut")
	end)
end)
