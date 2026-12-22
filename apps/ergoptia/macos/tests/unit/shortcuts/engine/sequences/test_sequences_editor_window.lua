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

--- Runs one case over a config.toml body, then restores every module.
--- @param body string
--- @param run function (host) with send(message), state(), file(), closed_by_user().
local function with_window(body, run)
	local host, replace, finish = Contract.host(body)
	local current_hs = _G.hs
	_G.hs = setmetatable({ webview = { windowMasks = { titled = 1, closable = 2, resizable = 8 },
		usercontent = { new = function(name)
			host.bridge = name
			return { setCallback = function(self, callback)
				if callback then host.callback = callback end
				return self
			end }
		end } } }, { __index = current_hs })
	replace("core.ui.ui.builder", {
		get_app_geometry = function(app_id) host.geometry = app_id return { width = 720, height = 720 } end,
		get_centered_frame = function(width, height) return { x = 0, y = 0, w = width, h = height } end,
		show_webview = function(options)
			local view = {}
			function view:delete() return true end
			function view:evaluateJavaScript(script) host.scripts[#host.scripts + 1] = script return self end
			host.options = options
			options.on_webview_created(view)
			return view
		end,
	})
	replace("gestures.engine", Contract.ACTIONS)
	replace("layouts.ui.menu.keyboard_slots", { build_action_items = Contract.picker_items })
	replace("shortcuts.ui.menu.utils", { picker_parameter_fields = function() return {} end })
	replace("shortcuts.ui.action_picker", { open = function(options, confirm)
		host.picker = { items = options.items, confirm = confirm }
		return true
	end })
	replace("keyboard.engine", {
		claims_tap = function(id) return id == "left_shift" end, get_tap_action = function() return "copy" end,
	})
	replace("tap_hold.ui.menu_tap_holds", { action_label = function(_, tap) return "tap " .. tap end })
	local ok, detail = xpcall(function()
		helpers.assert_eq(require("shortcuts.ui.sequences_editor").open(), true)
		helpers.assert_eq(host.bridge, "shortcut_sequences_bridge")
		helpers.assert_eq(host.geometry, "shortcut_sequences_editor", "the shared manifest sizes the window")
		function host.send(message) host.callback({ body = message }) end
		function host.closed_by_user() host.options.on_close() end
		run(host)
	end, debug.traceback)
	_G.hs = current_hs
	finish()
	if not ok then error(detail, 0) end
end

Contract.register(helpers, "macos", with_window)
