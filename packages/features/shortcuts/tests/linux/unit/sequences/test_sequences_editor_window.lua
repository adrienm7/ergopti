--- tests/unit/shortcuts/sequences/test_sequences_editor_window.lua

--- ==============================================================================
--- MODULE: Shortcut Sequence Editor Window Test (Linux driver)
--- DESCRIPTION:
--- The host over a real config.toml and the driver's real writer: a pick in the
--- shared picker is written, the running shortcuts read it again and the page
--- gets the result; an action that needs a value is grayed; a window closed
--- while it records gives the keys back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Contract = require("tests.lua.shortcuts.sequence_window_contract")

--- Runs one case over a config.toml body, then restores every module.
--- @param body string
--- @param run function (host) with send(message), state(), file(), closed_by_user().
local function with_window(body, run)
	local host, replace, finish = Contract.host(body)
	local context = { epoch = 7, close_owned_window = function() return true end }
	replace("core.ui.ui.webview_manager", {
		show = function() return true end, current_epoch = function() return 7 end,
		eval_js = function(_, script) host.scripts[#host.scripts + 1] = script return true end,
	})
	replace("gestures.engine.manager", {
		get_action_label = Contract.ACTIONS.get_action_label,
		get_action_parameter_spec = Contract.ACTIONS.get_action_parameter_spec,
		get_picker_items = Contract.picker_items,
	})
	replace("menu.ui.builder.dialogs", { open_action_picker = function(_, _, _, confirm, items)
		host.picker = { items = items, confirm = confirm }
		return true
	end })
	replace("tap_hold.engine.manager", {
		is_initialized = function() return true end, get_tap_action = function() return "copy" end,
		claims_tap = function(id) return id == "left_shift" end, set_release_pairs = function() end,
	})
	replace("shortcuts.engine.layout_switch", { current = function() return { { "left_ctrl", "left_shift" } } end })
	replace("tap_hold.ui.menu_tap_holds", { _tap_hold_action_label = function(tap) return "tap " .. tap end })
	local ok, detail = xpcall(function()
		local Window = require("shortcuts.ui.sequences_editor")
		helpers.assert_eq(Window.bridge_name, require("core.ui.ui.webkit_host").APP_BRIDGES.shortcut_sequences_editor,
			"the manager opens no page whose host names another bridge")
		helpers.assert_true(Window.open())
		Window.on_message("ready", nil, { epoch = 3 })
		helpers.assert_eq(#host.scripts, 0, "a message of another page is ignored")
		function host.send(message) Window.on_message(message, nil, context) end
		function host.closed_by_user() Window.on_window_closed(7) end
		run(host)
	end, debug.traceback)
	finish()
	if not ok then error(detail, 0) end
end

Contract.register(helpers, "linux", with_window)

helpers.describe("shortcut sequence editor window (Linux): the test seam", function()
	helpers.it("forgets the page it had", function()
		with_window("", function(host)
			host.send("ready")
			local answered = #host.scripts
			helpers.assert_true(answered > 0, "the page is answered")
			require("shortcuts.ui.sequences_editor")._reset()
			host.send("ready")
			helpers.assert_eq(#host.scripts, answered)
		end)
	end)
end)
