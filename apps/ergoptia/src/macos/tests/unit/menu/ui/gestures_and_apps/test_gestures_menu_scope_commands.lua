--- tests/unit/menu/ui/gestures_and_apps/test_gestures_menu_scope_commands.lua

--- ==============================================================================
--- MODULE: Gestures menu restore, clear and dialogs
--- DESCRIPTION:
--- The restore and clear rows, the notice after a restore that macOS still
--- blocks, and the information dialog with its Trackpad settings button.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.gestures_menu_fixture")

local Timings = require("core.timing.engine.timings")

local RESTORE, CLEAR, INFO = "common.restore_recommended", "common.clear_to_system", "menu.gestures.recommended_info"

local function menu(options, body)
	F.run(options or {}, function(f)
		f.build()
		body(f, function(title) return F.find(f.item.submenu, title).fn() end)
	end)
end

--- A runtime whose recommended tap_3 macOS still takes.
local function claimed(runtime)
	runtime.RECOMMENDED_GESTURES = { tap_3 = "lookup" }
	runtime.actions.tap_3 = "lookup"
	runtime.slot_states.tap_3 = "taken"
end

local function notices(f)
	local found = {}
	for _, entry in ipairs(f.deferred) do
		if entry.name == "menu_gestures.recommended_claimed" then found[#found + 1] = entry end
	end
	return found
end

helpers.describe("gestures menu: restore and clear", function()
	helpers.it("applies the matching scope", function()
		menu(nil, function(f, click)
			helpers.assert_eq(click(RESTORE), true)
			helpers.assert_eq(click(CLEAR), true)
			helpers.assert_eq(f.scopes, { "recommended", "clear" })
			helpers.assert_eq(f.saves, 0)
		end)
	end)

	helpers.it("answers false without a scope owner", function()
		menu({ context = function(ctx) ctx.apply_gesture_scope = nil end }, function(_, click)
			helpers.assert_eq(click(RESTORE), false)
			helpers.assert_eq(click(CLEAR), false)
		end)
	end)

	helpers.it("answers false unless the owner answers true, and shows no notice", function()
		menu({ setup = claimed }, function(f, click)
			f.scope_result = "pending"
			helpers.assert_eq(click(CLEAR), false)
			helpers.assert_eq(click(RESTORE), false)
			helpers.assert_eq(#notices(f), 0)
		end)
	end)

	helpers.it("is refused while a switch rollback is pending", function()
		menu({ state = { gestures = true }, setup = function(runtime)
			runtime.script.disable_all = "false"
			runtime.script.enable_all = "false"
		end }, function(f, click)
			helpers.assert_eq(click("menu.gestures.enable"), false)
			helpers.assert_eq(click(CLEAR), false)
			helpers.assert_eq(f.scopes, {})
			helpers.assert_eq(#F.logged(f, "Gesture scope refused while the previous toggle rollback remains pending."), 1)
		end)
	end)

	helpers.it("shows the notice for a restored slot macOS still takes", function()
		menu({ setup = claimed }, function(f, click)
			helpers.assert_eq(click(RESTORE), true)
			local scheduled = notices(f)
			helpers.assert_eq(#scheduled, 1)
			helpers.assert_eq(scheduled[1].delay, Timings.sec("ui", "ui_handoff_ms"))
			helpers.assert_eq(#f.dialogs, 0, "the dialog waits for the menu to close")
			f.reply = "menu.gestures.open_settings"
			scheduled[1].work()
			helpers.assert_eq(f.dialogs, { { "menu.gestures.notify_title", "menu.gestures.recommended_reason_macos",
				"menu.gestures.open_settings", "button.ok", "informational" } })
			helpers.assert_eq(#F.calls(f, "open_system_gestures"), 1)
			helpers.assert_eq(#f.logs, 0)
		end)
	end)

	helpers.it("opens nothing when the notice is only acknowledged", function()
		menu({ setup = claimed }, function(f, click)
			click(RESTORE)
			f.reply = "button.ok"
			notices(f)[1].work()
			helpers.assert_eq(#F.calls(f, "open_system_gestures"), 0)
			helpers.assert_eq(#f.logs, 0)
		end)
	end)
end)

helpers.describe("gestures menu: the notice after a restore", function()
	for _, mode in ipairs({ "false", "nil" }) do
		helpers.it("reports Trackpad settings answering " .. mode .. " after a restore", function()
			menu({ setup = function(runtime)
				claimed(runtime)
				runtime.script.open_system_gestures = mode
			end }, function(f, click)
				click(RESTORE)
				f.reply = "menu.gestures.open_settings"
				notices(f)[1].work()
				helpers.assert_eq(#F.logged(f, "Trackpad settings could not open after the recommended restore."), 1)
			end)
		end)
	end

	local silent = {
		["no recommended set"] = function(runtime) claimed(runtime); runtime.RECOMMENDED_GESTURES = nil end,
		["no system state"] = function(runtime) claimed(runtime); runtime.system_slot_state = nil end,
		["a free slot"] = function(runtime) claimed(runtime); runtime.slot_states.tap_3 = "free" end,
		["an unassigned slot"] = function(runtime) claimed(runtime); runtime.actions.tap_3 = "none" end,
		["a slot without action"] = function(runtime)
			claimed(runtime)
			local get = runtime.get_action
			runtime.get_action = function(slot) if slot ~= "tap_3" then return get(slot) end end
		end,
	}
	for title, setup in pairs(silent) do
		helpers.it("says nothing after a restore with " .. title, function()
			menu({ setup = setup }, function(f, click)
				helpers.assert_eq(click(RESTORE), true)
				helpers.assert_eq(#notices(f), 0)
			end)
		end)
	end
end)

helpers.describe("gestures menu: information dialog", function()
	local body = "menu.gestures.recommended_note\n\nmenu.gestures.recommended_reason_macos\n\n"
		.. "menu.gestures.recommended_reason_macos_two_fingers"

	helpers.it("explains the rule and offers OK then the Trackpad settings", function()
		menu(nil, function(f, click)
			f.reply = "button.ok"
			helpers.assert_eq(click(INFO), true)
			local title = require("core.ui._generated.window_titles").compose("menu.gestures.info_title_macos")
			helpers.assert_eq(f.dialogs, { { title, body, "button.ok", "menu.gestures.system_settings", "informational" } })
			helpers.assert_eq(#F.calls(f, "open_system_gestures"), 0)
		end)
	end)

	helpers.it("opens the Trackpad settings from its second button", function()
		menu(nil, function(f, click)
			f.reply = "menu.gestures.system_settings"
			helpers.assert_eq(click(INFO), true)
			helpers.assert_eq(#F.calls(f, "open_system_gestures"), 1)
			helpers.assert_eq(#f.logs, 0)
		end)
	end)

	helpers.it("reports Trackpad settings that cannot open", function()
		menu({ setup = function(runtime) runtime.script.open_system_gestures = "false" end }, function(f, click)
			f.reply = "menu.gestures.system_settings"
			helpers.assert_eq(click(INFO), true)
			helpers.assert_eq(#F.logged(f, "Trackpad settings could not open from the gesture info dialog."), 1)
		end)
	end)

	helpers.it("opens the Trackpad settings from the settings row", function()
		menu(nil, function(f, click)
			click("menu.gestures.system_settings")
			helpers.assert_eq(#F.calls(f, "open_system_gestures"), 1)
		end)
	end)
end)
