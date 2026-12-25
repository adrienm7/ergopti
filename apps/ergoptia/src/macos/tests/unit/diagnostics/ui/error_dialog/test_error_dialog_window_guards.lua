--- tests/unit/diagnostics/ui/error_dialog/test_error_dialog_window_guards.lua

--- ==============================================================================
--- MODULE: Error Window Guards (macOS)
--- DESCRIPTION:
--- What a person must not see: a second report from one failing script, a
--- message sent into a closing window, a warning about something that worked,
--- and a window that keeps answering after it could not close.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.diagnostics.ui.error_dialog.fixture")

local with_dialog, fire, open, messages = Fixture.with_dialog, Fixture.fire, Fixture.open, Fixture.messages

local function count(world, line)
	local total = 0
	for _, entry in ipairs(world.logs) do
		if entry:find(line, 1, true) == 1 then total = total + 1 end
	end
	return total
end

helpers.describe("error window: script failures and messages", function()
	helpers.it("reports a failed script once, and not after the script answered", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = "ready" })
			world.completion(nil, { code = 1 })
			helpers.assert_eq(count(world, "error|Error-window JavaScript execution failed."), 1)
			world.page({ body = "ready" })
			world.completion(nil, nil)
			world.completion(nil, { code = 1 })
			helpers.assert_eq(count(world, "error|Error-window JavaScript execution failed."), 1)
		end)
	end)

	helpers.it("answers whether it is enabled once initialised", function()
		with_dialog({ stored = false }, function(Dialog)
			Dialog.init()
			helpers.assert_eq(Dialog.is_enabled(), false)
		end)
	end)

	helpers.it("sends nothing into a window that is fading closed", function()
		with_dialog({}, function(Dialog, world)
			world.setup.delete_answer = nil
			open(Dialog, world)
			world.view.delete = function() world.deleted = world.deleted + 1 end
			world.page({ body = { action = "close" } })
			local sent = #world.scripts
			Dialog.on_error("m", "t %s", "t y")
			helpers.assert_eq(#world.scripts, sent)
		end)
	end)

	helpers.it("stays inert when a shown window refuses to close", function()
		with_dialog({ delete_answer = false }, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = { action = "close" } })
			helpers.assert_eq(count(world, "error|The error window could not be closed; exact owner retained"), 1)
			world.page({ body = { action = "copy" } })
			helpers.assert_eq(#world.performed, 0)
			helpers.assert_eq(world.deleted, 1)
		end)
	end)

	helpers.it("disables native recursive deletion and logs nothing about a clean close", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			helpers.assert_eq(world.view.automatic_close, false)
			world.page({ body = { action = "close" } })
			helpers.assert_eq(count(world, "error|The error window's message handler could not be released"), 0)
		end)
	end)

	helpers.it("shares the report only for the actions that send it", function()
		with_dialog({}, function(Dialog, world)
			open(Dialog, world)
			world.page({ body = { action = "open_log" } })
			helpers.assert_nil(world.shared_from)
		end)
	end)

	helpers.it("warns only about the chrome step that failed", function()
		with_dialog({ chrome_fails = true }, function(Dialog, world)
			open(Dialog, world)
			helpers.assert_eq(count(world, "warn|shadow() failed:"), 1)
			helpers.assert_eq(count(world, "warn|level() failed:"), 0)
		end)
	end)
end)

helpers.describe("error window: what stands in for a window", function()
	helpers.it("alerts without a warning, and alerts when an old window still has a debt", function()
		with_dialog({ no_webview = true }, function(Dialog, world)
			open(Dialog, world)
			helpers.assert_eq(#world.alerts, 1)
			helpers.assert_eq(count(world, "warn|The error window failure could not be shown"), 0)
		end)
		with_dialog({}, function(Dialog, world)
			-- A close whose cleanup could neither be scheduled nor completed stays owed
			open(Dialog, world)
			local scheduler = require("core.events.timer_scheduler")
			local after = scheduler.after
			scheduler.after = function(delay, fn)
				if delay == 0 then return nil, false end
				return after(delay, fn)
			end
			world.setup.delete_answer = false
			world.window_callback("closing")
			scheduler.after = after
			Dialog.on_error("other", "u %s", "u later")
			fire(world)
			helpers.assert_eq({ world.windows, #world.alerts }, { 1, 1 })
		end)
	end)

	helpers.it("releases exactly the held error whose recovery time ended", function()
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			local template = "Karabiner lease %s failed; fencing before publishing failure: %s"
			Dialog.on_error("karabiner.lease", template, "Karabiner lease a failed")
			Dialog.on_error("karabiner.lease", template, "Karabiner lease b failed")
			local first, second = world.timers[1], world.timers[2]
			world.timers = {}
			second.fn()
			Dialog._reset()
			helpers.assert_eq(#world.cancelled, 1)
			helpers.assert_true(world.cancelled[1] == first.handle, "the other error is still held")
			Dialog._reset()
			helpers.assert_eq(#world.cancelled, 1, "a released hold is not cancelled twice")
		end)
	end)

	helpers.it("hands the report port the window's own redaction context", function()
		with_dialog({}, function(Dialog, world)
			Dialog.init()
			local record = require("core.ui.engine.error_dialog_core").error_record("m", "boom")
			Dialog.report(record, function() end, function() return true end)
			helpers.assert_eq(world.performed[1].context, { context = true })
		end)
	end)
end)
