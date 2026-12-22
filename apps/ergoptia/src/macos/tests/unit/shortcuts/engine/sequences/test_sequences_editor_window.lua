--- tests/unit/shortcuts/engine/sequences/test_sequences_editor_window.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Editor Window Test (macOS)
--- DESCRIPTION:
--- The host over a real config.toml and the driver's real writer: a pick in the
--- shared picker is written, the running shortcuts read it again and the page
--- gets the result; an action that needs a value is greyed; a window closed
--- while it records gives the keys back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.lua.shortcuts.sequence_window_contract")
local Fixture = require("tests.support.session_window_fixture")

--- The owners behind the window: the action picker, the tap-holds, the gestures.
--- @param host table Receives picker.
--- @return table stubs Module name → stand-in.
local function owners(host)
	return {
		["gestures.engine"] = Contract.ACTIONS,
		["layouts.ui.menu.keyboard_slots"] = { build_action_items = Contract.picker_items },
		["shortcuts.ui.menu.utils"] = { picker_parameter_fields = function() return {} end },
		["shortcuts.ui.action_picker"] = { open = function(options, confirm)
			host.picker = { items = options.items, confirm = confirm }
			return true
		end },
		["keyboard.engine"] = {
			claims_tap = function(id) return id == "left_shift" end, get_tap_action = function() return "copy" end,
		},
		["tap_hold.ui.menu_tap_holds"] = { action_label = function(_, tap) return "tap " .. tap end },
	}
end

--- Runs one case over a config.toml body, then restores every module.
--- @param body string
--- @param run function (host) with send(message), state(), file(), closed_by_user().
local function with_window(body, run)
	local host, _, finish = Contract.host(body)
	local options = { size = { width = 720, height = 720 }, stubs = owners(host) }
	local ok, detail = pcall(Fixture.with_window, "shortcuts.ui.sequences_editor", options, host, function(window)
		helpers.assert_eq(window.open(), true)
		helpers.assert_eq(host.bridge, "shortcut_sequences_bridge")
		helpers.assert_eq(host.geometry, "shortcut_sequences_editor", "the shared manifest sizes the window")
		function host.send(message) host.callbacks[#host.callbacks]({ body = message }) end
		function host.closed_by_user() host.options.on_close() end
		run(host)
	end)
	finish()
	if not ok then error(detail, 0) end
end

Contract.register(helpers, "macos", with_window)
