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
local Json = require("core.text.engine.json")

--- Runs one case over a config.toml body, then restores every module.
--- @param body string
--- @param run function (host) with send(message), state(), file(), closed_by_user().
local function with_window(body, run)
	local path = os.tmpname()
	local file = assert(io.open(path, "wb"))
	file:write(body)
	file:close()
	local host, saved = { scripts = {}, reloads = 0, suspended = {} }, {}
	local function replace(name, value)
		-- A fake for a module that does not exist hides a require that fails for real.
		assert(package.searchpath(name, package.path), "no module to replace: " .. name)
		saved[#saved + 1] = { name, package.loaded[name] }
		package.loaded[name] = value
	end
	replace("settings.engine.paths", { config = function() return path end, get = function() return path end })
	replace("shortcuts.engine.sequences", nil)
	local real = require("shortcuts.engine.sequences")
	package.loaded["shortcuts.engine.sequences"] = {
		read_config = real.read_config, modifiers = real.modifiers,
		reload = function() host.reloads = host.reloads + 1 end,
		suspend = function(on) host.suspended[#host.suspended + 1] = on end,
	}
	replace("shortcuts.engine.keyboard_shortcuts", { get_assignments = function() return { primary_g = "x" } end })
	replace("shortcuts.ui.sequences_editor", nil)
	--- The state last pushed to the page.
	function host.state()
		return Json.decode(host.scripts[#host.scripts]:match("receiveShortcutSequences%((.*)%)$"))
	end
	--- The bytes of config.toml.
	function host.file()
		local handle = assert(io.open(path, "rb"))
		local text = handle:read("*a")
		handle:close()
		return text
	end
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
	replace("gestures.engine", {
		get_action_label = function(action) return "<" .. action .. ">" end,
		get_action_parameter_spec = function(action) return action == "send_text" and "text" or nil end,
	})
	replace("layouts.ui.menu.keyboard_slots", { build_action_items = function()
		return { { type = "action", id = "select_line" }, { type = "action", id = "send_text" } }
	end })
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
	for index = #saved, 1, -1 do package.loaded[saved[index][1]] = saved[index][2] end
	os.remove(path)
	if not ok then error(detail, 0) end
end

helpers.describe("shortcut sequence editor window (macOS)", function()
	helpers.it("(sequence-editor-window) a pick is written to config.toml, reloaded and shown", function()
		with_window('[script]\nlog_level = "INFO"\n', function(host)
			host.send("ready")
			local state = host.state()
			helpers.assert_eq(state.platform, "macos")
			helpers.assert_eq(state.bindings[1].trigger, "double-shift")
			helpers.assert_eq(state.claimed, { { role = "shift", key = "left_shift", label = "tap copy" } })
			helpers.assert_eq(state.slots, { "primary_g" })
			host.send({ action = "assign", session = state.session, trigger = "tap3-primary_c" })
			helpers.assert_nil(host.picker.items[1].disabled)
			helpers.assert_true(host.picker.items[2].disabled == true, "an action that needs a value is greyed")
			helpers.assert_true(host.picker.confirm("send_text") == false, "and refused if it comes anyway")
			helpers.assert_true(host.picker.confirm("select_line") == true)
			helpers.assert_eq(host.reloads, 1)
			helpers.assert_true(host.file():find('tap3-primary_c = "select_line"', 1, true) ~= nil, host.file())
			helpers.assert_true(host.file():find('log_level = "INFO"', 1, true) ~= nil, "the rest of the file stays")
			helpers.assert_eq(host.state().notice, "saved")
			helpers.assert_eq(host.state().bindings[1].label, "<select_line>")
			host.send({ action = "options", session = state.session, trigger = "tap3-primary_c", swallow = true,
				scope = "only", apps = { "code" } })
			helpers.assert_eq(host.state().bindings[1].apps, { "code" }, "the options are read back from the file")
			host.send({ action = "remove", session = state.session, trigger = "double-shift" })
			helpers.assert_true(host.file():find('double-shift = "none"', 1, true) ~= nil, host.file())
		end)
	end)

	helpers.it("(sequence-editor-window) closing the window while it records gives the keys back", function()
		with_window("", function(host)
			host.send("ready")
			host.send({ action = "recording", session = host.state().session, on = true })
			host.closed_by_user()
			helpers.assert_eq(host.suspended, { true, false })
		end)
	end)
end)
