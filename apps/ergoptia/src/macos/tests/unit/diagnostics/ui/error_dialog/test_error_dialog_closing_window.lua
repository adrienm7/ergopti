--- tests/unit/diagnostics/ui/error_dialog/test_error_dialog_closing_window.lua

--- ==============================================================================
--- MODULE: Error Window While It Closes (macOS)
--- DESCRIPTION:
--- An error folded while the window's native close is still pending prepares
--- and sends nothing to the closing page.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.diagnostics.ui.error_dialog.fixture")

helpers.describe("error window: a window that is closing", function()
	helpers.it("encodes no message for it", function()
		Fixture.with_dialog({}, function(Dialog, world)
			Fixture.open(Dialog, world)
			-- A visible native window returns before its fade completes
			world.view.delete = function() world.deleted = world.deleted + 1 end
			world.page({ body = { action = "close" } })
			helpers.assert_eq(world.deleted, 1)
			local encoded, encode = 0, hs.json.encode
			hs.json.encode = function(...) encoded = encoded + 1; return encode(...) end
			local sent = #world.scripts
			helpers.assert_eq(Dialog.on_error("n", "u %s", "u y"), true)
			hs.json.encode = encode
			helpers.assert_eq(encoded, 0)
			helpers.assert_eq(#world.scripts, sent)
		end)
	end)
end)
