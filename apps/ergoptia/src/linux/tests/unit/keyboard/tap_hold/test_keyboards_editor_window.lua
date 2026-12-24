--- tests/unit/keyboard/tap_hold/test_keyboards_editor_window.lua

--- ==============================================================================
--- MODULE: Keyboards Editor Window Test (Linux)
--- DESCRIPTION:
--- The host over a real tap_hold.toml, the tray's real writer and the running
--- engine: a pick in the shared picker is saved and the key runs it at once.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.keyboard.tap_dance_session")

local PAD, KEY_A = "046d_c31c", 30
local REPLACED = { "core.ui.ui.webview_manager", "shortcuts.ui.action_picker.bridge",
	"keyboard.ui.typed_layout", "tap_hold.engine.writer", "tap_hold.engine.manager", "tap_hold.ui.keyboards_editor",
	"gestures.engine.manager", "core.ui.ui.session_window" }

--- Runs body(host, drive) with the editor open on the session's file.
local function with_editor(text, body)
	Session.with_session(Session.HEAD .. text, function(drive, s)
		local saved = {}
		for _, name in ipairs(REPLACED) do saved[name] = package.loaded[name] end
		local host = { scripts = {} }
		-- The tray defines it before it can open any window (menu/ui/builder/builder.lua).
		local tray_text = rawget(_G, "i18n_safe")
		rawset(_G, "i18n_safe", require("core.i18n.engine.i18n").get)
		package.loaded["core.ui.ui.webview_manager"] = {
			show = function() return true end, current_epoch = function() return 7 end,
			eval_js = function(_, script) host.scripts[#host.scripts + 1] = script return true end,
		}
		package.loaded["shortcuts.ui.action_picker.bridge"] = { open = function(options, confirm)
			host.picker = { options = options, confirm = confirm }
			return true
		end }
		-- The finder the hook reads its sources from stays the one it knows.
		package.loaded["hotstrings.engine.device_finder"].connected_keyboards = function() return { { id = PAD, name = "Pad" } } end
		package.loaded["keyboard.ui.typed_layout"] = { now = function() return "Test", { base = { KeyA = "q" } } end }
		package.loaded["gestures.engine.manager"] = { get_action_label = function(id) return "label " .. id end,
			get_action_parameter_spec = function(id) return id == "cut" and {} or nil end }
		package.loaded["tap_hold.engine.manager"] = s.manager
		package.loaded["tap_hold.engine.writer"] = Session.writer(s)
		package.loaded["tap_hold.ui.keyboards_editor"], package.loaded["core.ui.ui.session_window"] = nil, nil
		local ok, detail = xpcall(function()
			local Window = require("tap_hold.ui.keyboards_editor")
			helpers.assert_eq(Window.bridge_name, require("core.ui.ui.webkit_host").APP_BRIDGES.keyboards_editor)
			helpers.assert_eq(Window.open(), true)
			local context = { epoch = 7, close_owned_window = function() return true end }
			function host.state()
				local json = host.scripts[#host.scripts]:match("receiveKeyboards%((.*)%)")
				return require("core.text.engine.json").decode(json)
			end
			Window.on_message("ready", nil, context)
			host.token = host.state().session
			function host.send(message)
				message.session = host.token
				Window.on_message(message, nil, context)
			end
			body(host, drive)
			Window._reset()
		end, debug.traceback)
		for _, name in ipairs(REPLACED) do package.loaded[name] = saved[name] end
		rawset(_G, "i18n_safe", tray_text)
		if not ok then error(detail, 0) end
	end, nil, { b = PAD })
end

helpers.describe("the window of the keyboards editor (keyboards-editor-window)", function()
	helpers.it("adds the pad, sets a key and the key runs it at once", function()
		with_editor("", function(host, drive)
			helpers.assert_eq(host.state().connected, { { id = PAD, name = "Pad" } })
			helpers.assert_eq(host.state().levels, { base = { KeyA = "q" } })
			host.send({ action = "add", keyboard = PAD })
			host.send({ action = "assign", keyboard = PAD, key = "KeyA" })
			helpers.assert_eq(host.picker.confirm("copy"), true)
			local state = host.state()
			helpers.assert_eq(state.notice, "saved")
			helpers.assert_eq(state.keyboards[1].keys[1].code, "KeyA")
			local _, actions = drive({ { KEY_A, 1, 100, "b" }, { KEY_A, 0, 140, "b" } })
			helpers.assert_eq(actions, "copy")
			helpers.assert_eq(package.loaded["hotstrings.engine.device_finder"].apart, { PAD }, "every key node of the pad is read")
			host.send({ action = "clear", keyboard = PAD, key = "KeyA" })
			helpers.assert_eq((drive({ { KEY_A, 1, 1000, "b" }, { KEY_A, 0, 1040, "b" } })), "30:1 30:0")
		end)
	end)

	helpers.it("names a key no window hears, from the hook, with the modifiers held (keyboards-apart-usage)", function()
		with_editor("[keyboards." .. PAD .. "]\nname = \"Pad\"\n", function(host)
			local Hook = require("platform.input.keyboard_hook")
			local capture, cancel, receive, cancelled = Hook.capture_position, Hook.cancel_position, nil, 0
			Hook.capture_position = function(current, heard) helpers.assert_eq(current(), true); receive = heard; return {} end
			Hook.cancel_position = function() cancelled = cancelled + 1 return true end
			local ok, detail = pcall(function()
				host.send({ action = "listen", on = true })
				local before = #host.scripts
				helpers.assert_eq(receive({ native_code = KEY_A, mods = {} }), true)
				helpers.assert_eq(#host.scripts, before, "the page hears a letter itself")
				host.send({ action = "listen", on = true })
				helpers.assert_eq(receive({ native_code = 0x1a5, mods = { shift = true, ctrl = true } }), true)
				helpers.assert_eq(host.state().heard, "ctrl_shift_usage_000c_0184")
				host.send({ action = "listen", on = true })
				host.send({ action = "listen", on = false })
				helpers.assert_eq(cancelled, 1)
			end)
			Hook.capture_position, Hook.cancel_position = capture, cancel
			if not ok then error(detail, 0) end
		end)
	end)

	helpers.it("greys an action that needs a value, and refuses it", function()
		with_editor("[keyboards." .. PAD .. "]\nname = \"Pad\"\n", function(host)
			host.send({ action = "assign", keyboard = PAD, key = "ctrl_KeyA" })
			local by_id = {}
			for _, item in ipairs(host.picker.options.items) do by_id[item.id] = item end
			helpers.assert_eq(by_id.cut.disabled, true)
			helpers.assert_nil(by_id.copy.disabled)
			helpers.assert_true(by_id.lookup.disabled and #by_id.lookup.hint > 0, "an action of the other systems says why")
			helpers.assert_eq(host.picker.confirm("lookup"), false)
			helpers.assert_eq(host.picker.confirm("cut"), false)
			helpers.assert_eq(host.state().keyboards[1].chords, {})
		end)
	end)

	helpers.it("offers the holds of the tray's own list", function()
		with_editor("", function(host)
			local kinds = {}
			for _, hold in ipairs(host.state().holds) do
				helpers.assert_true(hold.label ~= "", hold.id)
				kinds[hold.kind .. ":" .. hold.id] = true
			end
			helpers.assert_true(kinds["modifier:ctrl"] and kinds["layer:nav"] and not kinds["none:"], "the modifiers and the layer")
		end)
	end)
end)
