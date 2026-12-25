--- tests/unit/diagnostics/ui/error_dialog/test_error_dialog_window_ownership.lua

--- ==============================================================================
--- MODULE: Error Window Ownership (macOS)
--- DESCRIPTION:
--- The window's own errors carry its tag, its readiness is logged truthfully, a
--- settings transaction is admitted only while it is quiet and no second window
--- opens over one whose close has not been confirmed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.diagnostics.ui.error_dialog.fixture")

local with_dialog, fire, open = Fixture.with_dialog, Fixture.fire, Fixture.open

helpers.describe("error window: what it says about itself", function()
	helpers.it("announces an enabled window as enabled", function()
		with_dialog({ stored = true }, function(Dialog, world)
			Dialog.init()
			helpers.assert_true(Fixture.logged(world, "success|Error window ready (enabled)."))
		end)
	end)

	helpers.it("logs its own failures under its own tag, which the policy knows", function()
		with_dialog({ no_controller = true }, function(Dialog, world)
			local logger, tags = package.loaded["core.logger.engine.logger"], {}
			local record = logger.error
			logger.error = function(tag, ...)
				tags[#tags + 1] = tag
				return record(tag, ...)
			end
			open(Dialog, world)
			helpers.assert_eq(tags, { "error_dialog" })
		end)
	end)
end)

helpers.describe("error window: ownership", function()
	local function admitted(Dialog)
		return Dialog.scope_acquire({ pending = function() return false end })
	end

	helpers.it("admits a settings transaction only once no window is pending or open", function()
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			Dialog.on_error("m", "t %s", "t x")
			helpers.assert_eq(admitted(Dialog), false, "a window is about to open")
			fire(world)
			helpers.assert_eq(admitted(Dialog), false, "a window is open")
			world.page({ body = { action = "close" } })
			helpers.assert_eq(admitted(Dialog), true)
		end)
	end)

	helpers.it("opens no second window over one whose close is still unconfirmed", function()
		with_dialog({ delete_answer = false }, function(Dialog, world)
			package.loaded["core.ui.ui.builder"].force_focus = function() error("focus refused", 0) end
			open(Dialog, world)
			helpers.assert_eq(world.windows, 1)
			world.view.delete = function() world.deleted = world.deleted + 1 end
			Dialog.on_error("other", "u %s", "u later")
			fire(world)
			helpers.assert_eq(world.windows, 1)
		end)
	end)
end)
