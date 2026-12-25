--- tests/unit/diagnostics/ui/error_dialog/test_error_dialog_late_and_reentrant.lua

--- ==============================================================================
--- MODULE: Error Window Late And Reentrant Calls (macOS)
--- DESCRIPTION:
--- A script refused at submission is not reported twice, a close asked while
--- the window is being deleted deletes it once, a window opened from inside the
--- release of the previous one is the only successor, the window is disarmed
--- against closing itself and a folded error keeps the settings busy.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.diagnostics.ui.error_dialog.fixture")

local with_dialog, fire, open = Fixture.with_dialog, Fixture.fire, Fixture.open

local function count(world, line)
	local found = 0
	for _, entry in ipairs(world.logs) do
		if entry == line then found = found + 1 end
	end
	return found
end

helpers.describe("error window: late and reentrant calls", function()
	helpers.it("reports a refused submission once, whatever answers later", function()
		with_dialog({ evaluate = function() return {} end }, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = "ready" })
			world.completion(nil, { code = 1 })
			helpers.assert_eq(count(world, "error|Error-window JavaScript submission refused."), 1)
			helpers.assert_eq(count(world, "error|Error-window JavaScript execution failed."), 0)
		end)
	end)

	helpers.it("deletes once though the deletion asks to close again", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			local view = world.view
			view.delete = function()
				world.deleted = world.deleted + 1
				if world.deleted == 1 then world.page({ body = { action = "close" } }) end
				setmetatable(view, nil)
			end
			world.page({ body = { action = "close" } })
			helpers.assert_eq(world.deleted, 1)
		end)
	end)

	helpers.it("opens no other window over the one opened while a stuck one was released", function()
		with_dialog({ delete_answer = false }, function(Dialog, world)
			package.loaded["core.ui.ui.builder"].force_focus = function() error("focus refused", 0) end
			open(Dialog, world)
			local release = world.controller.setCallback
			world.controller.setCallback = function(self, callback)
				world.controller.setCallback = release
				package.loaded["core.ui.ui.builder"].force_focus = function() end
				Dialog.on_error("n", "u %s", "u y")
				fire(world)
				return release(self, callback)
			end
			-- The stuck window is now gone, so the next opening retires it
			setmetatable(world.view, nil)
			Dialog.on_error("o", "v %s", "v z")
			fire(world)
			helpers.assert_eq(world.windows, 2)
		end)
	end)

	helpers.it("disarms the window's own deletion on close", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			helpers.assert_eq(world.view.automatic_close, false)
		end)
	end)

	helpers.it("admits no settings transaction while a window is open", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			helpers.assert_eq(Dialog.scope_acquire({ pending = function() return false end }), false)
		end)
	end)
end)

helpers.describe("error window: one answer per script", function()
	helpers.it("ignores a failure delivered after the script already succeeded", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = "ready" })
			world.completion(nil, nil)
			world.completion(nil, { code = 1 })
			helpers.assert_eq(count(world, "error|Error-window JavaScript execution failed."), 0)
		end)
	end)

	helpers.it("deletes a rolled back window once though disabling is asked meanwhile", function()
		with_dialog({ policy_other = true }, function(Dialog, world)
			local asked = false
			local new = hs.webview.new
			hs.webview.new = function(...)
				local view = new(...)
				view.delete = function()
					world.deleted = world.deleted + 1
					if not asked then
						asked = true
						Dialog.set_enabled(false)
					end
					setmetatable(view, nil)
				end
				return view
			end
			open(Dialog, world)
			helpers.assert_eq(world.deleted, 1)
		end)
	end)
end)

helpers.describe("error window: a close asked by the action being cancelled", function()
	helpers.it("deletes once when cancelling the pending action asks to close again", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = { action = "copy" } })
			helpers.assert_eq(#world.performed, 1)
			world.on_cancel = function()
				world.on_cancel = nil
				world.page({ body = { action = "close" } })
			end
			world.page({ body = { action = "close" } })
			helpers.assert_eq(world.deleted, 1)
		end)
	end)
end)
