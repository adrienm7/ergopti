--- tests/unit/diagnostics/ui/test_permission_and_display_rows.lua

--- ==============================================================================
--- MODULE: Permission Rows Without An Answer (macOS)
--- DESCRIPTION:
--- A permission no query can answer reads as unknown, never as an empty row.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "diagnostics.ui.healthcheck.helpers", "platform.system.screen_capture", "keyboard.engine",
	"core.logger.engine.logger" }

helpers.describe("diagnostics permissions: no answer", function()
	helpers.it("reads unknown for every permission nothing answers", function()
		helpers.with_stub_scope(MODULES, function()
			package.loaded[MODULES[4]] = helpers.make_logger_stub()
			package.loaded[MODULES[2]] = { permission_state = function() return nil, "no query" end }
			package.loaded[MODULES[3]] = {}
			package.loaded[MODULES[1]] = nil
			local H = require(MODULES[1])
			for _, id in ipairs({ "screen_recording", "input_monitoring", "login_items" }) do
				helpers.assert_eq(H.read_permission(id), { id = id, state = "unknown" })
			end
		end)
	end)
end)
