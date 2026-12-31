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

	--- Opens a first window the system keeps, then logs a second error while the
	--- native close of the first answers `answer`, its closing notice included.
	--- @param answer boolean|nil What the native delete returns.
	--- @return table world
	local function reopened(answer)
		local seen
		Fixture.with_dialog({ html_nothing = true, delete_answer = false }, function(Dialog, world)
			Fixture.open(Dialog, world)
			helpers.assert_eq(world.windows, 1)
			local close = world.window_callback
			world.view.delete = function()
				close("closing")
				return answer
			end
			world.setup.html_nothing = nil
			Dialog.on_error("n", "u %s", "u y")
			Fixture.fire(world)
			seen = { windows = world.windows, alerts = #world.alerts }
		end)
		return seen
	end

	helpers.it("opens the next window only when the close was not refused", function()
		helpers.assert_eq(reopened(false), { windows = 1, alerts = 2 }, "refused, though the window went away")
		helpers.assert_eq(reopened(nil), { windows = 2, alerts = 1 }, "accepted, the window already gone")
	end)
end)
