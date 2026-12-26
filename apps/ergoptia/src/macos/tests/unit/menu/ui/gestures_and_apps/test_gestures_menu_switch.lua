--- tests/unit/menu/ui/gestures_and_apps/test_gestures_menu_switch.lua

--- ==============================================================================
--- MODULE: Gestures menu switch
--- DESCRIPTION:
--- The warning shown before gestures are switched on, what the switch publishes,
--- the errors it names, and how a retained rollback debt ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.gestures_menu_fixture")

local function switch(options, body)
	options = options or {}
	F.run({ state = { gestures = options.on == true }, paused = options.paused, setup = function(runtime, f)
		runtime.enabled = options.on == true
		f.reply = options.reply or "button.activate"
		if options.setup then options.setup(runtime, f) end
	end }, function(f)
		f.build()
		local row = F.find(f.item.submenu, "menu.gestures.enable")
		body(f, function() return row.fn() end)
	end)
end

local function one(f, text)
	local found = F.logged(f, text)
	helpers.assert_eq(#found, 1, text)
	helpers.assert_eq(found[1].module, "menu.gestures")
end

helpers.describe("gestures menu: switching on and off", function()
	helpers.it("warns before switching on, then enables, saves and announces", function()
		switch(nil, function(f, click)
			helpers.assert_eq(click(), true)
			helpers.assert_eq(f.dialogs, { { "dialog.gestures.warning_title", "dialog.gestures.warning_msg",
				"button.activate", "button.cancel", "warning" } })
			helpers.assert_eq(#F.calls(f, "enable_all"), 1)
			helpers.assert_eq(f.state.gestures, true)
			helpers.assert_eq(f.saves, 1)
			helpers.assert_eq(f.notified, { { "menu.gestures.notify_title", true } })
			helpers.assert_eq(f.updates, 1)
			helpers.assert_eq(#f.logs, 0)
		end)
	end)

	helpers.it("changes nothing when the warning is declined", function()
		switch({ reply = "button.cancel" }, function(f, click)
			helpers.assert_nil(click())
			helpers.assert_eq(#F.calls(f, "enable_all"), 0)
			helpers.assert_eq(f.state.gestures, false)
			helpers.assert_eq(f.saves, 0)
			helpers.assert_eq(#f.notified, 0)
		end)
	end)

	helpers.it("switches off without asking", function()
		switch({ on = true }, function(f, click)
			helpers.assert_eq(click(), true)
			helpers.assert_eq(#f.dialogs, 0)
			helpers.assert_eq(#F.calls(f, "disable_all"), 1)
			helpers.assert_eq(f.state.gestures, false)
			helpers.assert_eq(f.notified, { { "menu.gestures.notify_title", false } })
		end)
	end)

	helpers.it("works with a runtime that knows no suspension", function()
		switch({ setup = function(runtime) runtime.is_suspended = nil end }, function(f, click)
			helpers.assert_eq(click(), true)
			helpers.assert_eq(#F.calls(f, "enable_all"), 1)
		end)
	end)

	helpers.it("records the choice when only the engine reports the suspension", function()
		switch({ setup = function(runtime) runtime.suspended = true end }, function(f, click)
			helpers.assert_eq(click(), true)
			helpers.assert_eq(F.calls(f, "suspended"), { { "suspended", true } })
			helpers.assert_eq(#F.calls(f, "enable_all"), 0)
		end)
	end)

	helpers.it("treats a non-boolean suspension answer as not suspended", function()
		switch({ setup = function(runtime) runtime.is_suspended = function() return "yes" end end }, function(f, click)
			helpers.assert_eq(click(), true)
			helpers.assert_eq(#F.calls(f, "enable_all"), 1)
			helpers.assert_eq(#F.calls(f, "suspended"), 0)
		end)
	end)
end)

helpers.describe("gestures menu: a switch that cannot commit", function()
	helpers.it("names a missing lifecycle", function()
		switch({ setup = function(runtime) runtime.enable_all = nil end }, function(f, click)
			helpers.assert_eq(click(), false)
			one(f, "Gesture toggle refused because its lifecycle contract is incomplete.")
		end)
	end)

	helpers.it("names a refused lifecycle and stays off", function()
		switch({ setup = function(runtime) runtime.script.enable_all = "false" end }, function(f, click)
			helpers.assert_eq(click(), false)
			one(f, "Gesture runtime toggle did not commit: false.")
			helpers.assert_eq(f.state.gestures, false)
			helpers.assert_eq(f.saves, 0)
		end)
	end)

	helpers.it("names a refused rollback, refuses the next click until it settles, then moves on", function()
		switch({ setup = function(runtime)
			runtime.script.enable_all = "false"
			runtime.script.disable_all = { "false", "false" }
		end }, function(f, click)
			helpers.assert_eq(click(), false)
			one(f, "Gesture runtime rollback did not commit: false.")
			helpers.assert_eq(click(), false)
			one(f, "Gesture runtime rollback retry did not commit: false.")
			helpers.assert_eq(#f.dialogs, 1, "no warning while the debt is open")
			f.runtime.script.enable_all = nil
			helpers.assert_eq(click(), true)
			helpers.assert_eq(f.state.gestures, true)
			local disables = #F.calls(f, "disable_all")
			helpers.assert_eq(click(), true)
			helpers.assert_eq(#F.calls(f, "disable_all"), disables + 1, "the settled debt is not replayed")
		end)
	end)

	helpers.it("keeps a debt recorded while an earlier one was being settled", function()
		switch({ setup = function(runtime)
			runtime.script.enable_all = "false"
			runtime.script.disable_all = { "false" }
		end }, function(f, click)
			helpers.assert_eq(click(), false)
			local disable, nested = f.runtime.disable_all, false
			-- The retry itself is re-entered: the inner click settles the first debt
			-- and leaves a second one, which the outer retry must not erase.
			f.runtime.disable_all = function()
				local answer = disable()
				if nested then return answer end
				nested = true
				f.runtime.script.disable_all = { "true", "false" }
				click()
				return true
			end
			click()
			f.runtime.disable_all = disable
			f.runtime.script.enable_all = "true"
			local disables = #F.calls(f, "disable_all")
			click()
			helpers.assert_eq(#F.calls(f, "disable_all"), disables + 1, "the second debt is still retried")
		end)
	end)
end)

helpers.describe("gestures menu: a switch that cannot be saved", function()
	helpers.it("rolls back a refused save, naming it", function()
		switch(nil, function(f, click)
			f.save_mode = "false"
			helpers.assert_eq(click(), false)
			one(f, "Gesture preference publication did not commit: false.")
			helpers.assert_eq(f.state.gestures, false)
			helpers.assert_eq(f.runtime.enabled, false)
			helpers.assert_eq(f.updates, 0)
			helpers.assert_eq(#f.notified, 0)
		end)
	end)

	helpers.it("keeps the debt of a refused preference rollback", function()
		switch({ setup = function(runtime) runtime.script.disable_all = { "false" } end }, function(f, click)
			f.save_mode = { "false" }
			helpers.assert_eq(click(), false)
			one(f, "Gesture runtime preference rollback did not commit: false.")
			local disables = #F.calls(f, "disable_all")
			helpers.assert_eq(click(), true)
			helpers.assert_eq(#F.calls(f, "disable_all"), disables + 1, "the retry settles the debt first")
		end)
	end)
end)

helpers.describe("gestures menu: the switch under a pause", function()
	helpers.it("refuses a runtime that cannot record a choice under pause", function()
		switch({ paused = true, setup = function(runtime) runtime.set_enabled_under_suspension = nil end },
			function(f, click)
				helpers.assert_eq(click(), false)
				one(f, "Gestures switch refused: the pause contract is incomplete.")
				helpers.assert_eq(#f.dialogs, 0)
				helpers.assert_eq(f.saves, 0)
			end)
	end)

	helpers.it("does not need the recorder while running", function()
		switch({ setup = function(runtime) runtime.set_enabled_under_suspension = nil end }, function(_, click)
			helpers.assert_eq(click(), true)
		end)
	end)

	helpers.it("names a refused record and rolls back silently when it can", function()
		switch({ paused = true, setup = function(runtime)
			runtime.script.set_enabled_under_suspension = { "false" }
		end }, function(f, click)
			helpers.assert_eq(click(), false)
			one(f, "Gesture switch under pause toggle did not commit: false.")
			helpers.assert_eq(#F.logged(f, "previous posture unrestored"), 0)
			helpers.assert_eq(f.saves, 0)
		end)
	end)

	helpers.it("says when the previous posture could not be restored", function()
		switch({ paused = true, setup = function(runtime)
			runtime.script.set_enabled_under_suspension = "false"
		end }, function(f, click)
			helpers.assert_eq(click(), false)
			one(f, "Gesture switch under pause rollback did not commit: false.")
			one(f, "Gesture switch under pause left its previous posture unrestored.")
		end)
	end)

	helpers.it("keeps no lifecycle debt after a refused rollback under pause", function()
		switch({ paused = true, setup = function(runtime)
			runtime.script.set_enabled_under_suspension = { "true", "false" }
		end }, function(f, click)
			f.save_mode = { "false" }
			helpers.assert_eq(click(), false)
			helpers.assert_eq(click(), true)
			helpers.assert_eq(#F.calls(f, "enable_all") + #F.calls(f, "disable_all"), 0)
		end)
	end)
end)
