--- tests/unit/shortcuts/actions/test_catalogue_parity.lua
---
--- ==============================================================================
--- MODULE: Linux Action Catalogue Parity (action-catalogue-parity)
--- DESCRIPTION:
--- The Linux picker lists exactly what this driver can run, grouped under
--- localized headings, the tray no longer inlines the whole catalogue under
--- every slot, and a binding naming an id the catalogue does not offer is
--- refused.
---
--- ROOT CAUSES ENCODED:
--- 1. The picker listed a hard-coded table of 42 ids, alphabetically, without a
---    heading and without the platform filter. It hid 38 actions the driver
---    runs (tab_new, open_*, screenshots, script_*, …) and offered bindings that
---    did nothing (select_line and tab fell through to "Unknown action" at
---    DEBUG). The old gate passed anyway: it counted an id as handled whenever
---    it appeared as a quoted literal anywhere in the tree, and "select_line"
---    and "tab" do. This compares the generated catalogue with the executor's
---    own tables, both ways, and drives every listed action through the real
---    dispatcher.
--- 2. The tray inlined about 640 rows under each gesture and keyboard slot.
--- 3. set_action warned about an unknown id and stored it anyway.
--- ==============================================================================

local helpers = require("tests.helpers")
local NoNativePrograms = require("tests.support.core.no_native_programs")

local MANAGER = "gestures.engine.manager"

--- Loads a fresh manager whose logger records every warning and error.
--- @return table manager, table warnings
local function recording_manager()
	local warnings = {}
	local logger = helpers.make_logger_stub()
	logger.warn = function(_, fmt, ...) warnings[#warnings + 1] = string.format(fmt, ...) end
	logger.error = function(_, fmt, ...) warnings[#warnings + 1] = string.format(fmt, ...) end
	local saved = package.loaded["core.logger.engine.shim"]
	package.loaded["core.logger.engine.shim"] = logger
	package.loaded[MANAGER] = nil
	-- The workspace provider captures its shell and display dependencies when
	-- required. Earlier native fixtures may have replaced either table.
	package.loaded["gestures.adapters.workspace_switcher"] = nil
	local ok, manager = pcall(require, MANAGER)
	package.loaded["core.logger.engine.shim"] = saved
	if not ok then error(manager, 0) end
	return manager, warnings
end

--- The handlers the daemon injects, built by the same composer it calls: the
--- script-control actions, the shortcuts manager's text actions and the
--- prediction engine's manual trigger.
--- @return table
local function daemon_handlers()
	local ScriptActions = helpers.load_module("shortcuts.engine.script_actions")
	local ActionHandlers = helpers.load_module("shortcuts.engine.action_handlers")
	local Shortcuts = helpers.load_module("shortcuts.engine.manager")
	local Prediction = helpers.load_module("ai.engine.prediction.engine")
	local noop = function() end
	return ActionHandlers.compose(
		ScriptActions.new({ reset = noop, reload = noop, quit = noop }).handlers, Shortcuts, Prediction)
end

--- Runs `body` with every tool probe answering "absent", without a shell.
--- The compositor sockets are hidden too: the workspace requirement reads
--- them, so a developer running the suite from sway or Hyprland would see
--- that compositor instead of the session the test scripts.
--- @param body function
local function without_tools(body)
	local Shell = require("core.process.adapters.shell_runner")
	local real_getenv = os.getenv
	os.getenv = function(name)
		if name == "HYPRLAND_INSTANCE_SIGNATURE" or name == "SWAYSOCK" then return nil end
		return real_getenv(name)
	end
	Shell._set_runner(function() return false end)
	-- No tool is present: the trusted resolver finds none, whatever the host has.
	local ok, err = pcall(helpers.with_available_programs, function() return nil end, body)
	Shell._reset_runner()
	os.getenv = real_getenv
	if not ok then error(err, 0) end
end

--- Runs `body` with os.execute and io.popen recorded instead of run.
--- @param body function
--- @param native_webview table|nil Controlled native show edge for this fixture.
local function with_recorded_shell(body, native_webview)
	local real_execute, real_popen = os.execute, io.popen
	os.execute = function() return true end
	io.popen = function() return nil end
	local saved_webview = package.loaded["core.ui.ui.webview_manager"]
	package.loaded["core.ui.ui.webview_manager"] = native_webview or { show = function() return true end, toggle = function() return true end }
	local ok, err = pcall(body)
	os.execute, io.popen = real_execute, real_popen
	package.loaded["core.ui.ui.webview_manager"] = saved_webview
	if not ok then error(err, 0) end
end





-- =====================================================
-- =====================================================
-- ======= 1/ Catalogue <-> executor, both ways ========
-- =====================================================
-- =====================================================

helpers.describe("action catalogue parity (Linux)", function()

	helpers.it("linux-picker-native-capabilities: builds the actual catalogue without a shell process per tool", function()
		local manager = recording_manager()
		local original_execute, original_popen = os.execute, io.popen
		local probes, executions, captures = 0, 0, 0
		os.execute = function(command, ...)
			executions = executions + 1
			if command:find("command -v ", 1, true) then probes = probes + 1 end
			return original_execute(command, ...)
		end
		io.popen = function(...) captures = captures + 1; return original_popen(...) end
		local ok, items = pcall(manager.get_picker_items)
		os.execute, io.popen = original_execute, original_popen
		helpers.assert_true(ok, tostring(items))
		helpers.assert_true(#items > 100, "measure the complete real picker, including modifier chords")
		helpers.assert_eq(probes, 0, "external capability discovery must not fork the keyboard event loop per tool")
		helpers.assert_true(executions <= 1, "only the native GNU timeout admission may execute a command")
		helpers.assert_eq(captures, 0, "an exit-status-only capability must not create stdout receipt processes")
	end)

	helpers.it("declares tap actions before the daemon registers their handlers", function()
		-- TapHold.init reads this catalogue before the daemon calls Gestures.init.
		-- Handler registration must not make valid persisted taps look unsupported.
		local M = recording_manager()
		local available = {}
		for _, id in ipairs(M.get_executable_action_names()) do available[id] = true end
		for _, id in ipairs({ "script_pause_toggle", "selection_lowercase", "open_today_log" }) do
			helpers.assert_true(M.is_assignable(id), id .. " must be a declared fixture action")
			helpers.assert_true(available[id] == true, id .. " must be known during tap-hold startup")
		end
		helpers.assert_nil(available.none, "the no-op is not an executable tap action")
	end)

	helpers.it("lists every action it can run, and runs every action it lists (action-catalogue-parity)", function()
		local M = recording_manager()
		M.init({ enabled = false, persist = false, action_handlers = daemon_handlers() })
		local listed = M.get_action_names()
		helpers.assert_true(#listed >= 600,
			"the picker lists only " .. #listed .. " action(s) — the catalogue walk collapsed")
		local listed_set, dead = {}, {}
		for _, id in ipairs(listed) do
			listed_set[id] = true
			if not M.is_runnable(id) then dead[#dead + 1] = id end
		end
		local hidden = {}
		for _, id in ipairs(M.runnable_action_ids()) do
			if not listed_set[id] then hidden[#hidden + 1] = id end
		end
		helpers.assert_eq(#dead, 0, "listed but not runnable on Linux: " .. table.concat(dead, ", "))
		helpers.assert_eq(#hidden, 0, "runnable on Linux but never listed: " .. table.concat(hidden, ", "))
		for _, id in ipairs({ "tab", "select_line", "tab_new", "open_config", "screenshot_region_save",
			"script_quit", "desktop_prev", "app_window_previous" }) do
			helpers.assert_true(listed_set[id] == true, id .. " must be offered on Linux")
		end
	end)

	helpers.it("drives every listed action through the real dispatcher without an unknown one", function()
		local M, warnings = recording_manager()
		M.init({ enabled = false, persist = false, action_handlers = daemon_handlers() })
		local driven, refused = 0, nil
		with_recorded_shell(function()
			refused = NoNativePrograms.run(function()
				for _, id in ipairs(M.get_action_names()) do
					M.execute_action(id, "parity__slot")
					driven = driven + 1
				end
			end)
		end)
		helpers.assert_true(#refused > 0, "an action that owns its process asks for it, and the test starts none")
		helpers.assert_true(driven >= 600, "only " .. driven .. " action(s) driven — the catalogue walk collapsed")
		local unknown = {}
		for _, message in ipairs(warnings) do
			if message:find("Unknown action", 1, true) then unknown[#unknown + 1] = message end
		end
		helpers.assert_eq(#unknown, 0, "the dispatcher does not know: " .. table.concat(unknown, " | "))
	end)

end)





-- ===============================================================
-- ===============================================================
-- ======= 2/ The picker follows the catalogue's structure =======
-- ===============================================================
-- ===============================================================

helpers.describe("action picker items (Linux)", function()

	helpers.it("sends real, localized headings in catalogue order", function()
		-- infra.locale re-creates the shared locale core when it loads, so an
		-- i18n captured by an earlier test may read another core instance.
		-- Reload the chain, and the manager on top of it, so this test switches
		-- the very core the headings are read from.
		local saved = {}
		for _, name in ipairs({ "core.i18n.engine.i18n", "core.i18n.engine.locale", "core.i18n.engine.core", MANAGER }) do
			saved[name] = package.loaded[name] or false
		end
		package.loaded["core.i18n.engine.i18n"] = nil
		package.loaded["core.i18n.engine.locale"] = nil
		local i18n = require("core.i18n.engine.i18n")
		local Locale = require("core.i18n.engine.core")
		recording_manager()
		local ok, err = pcall(function()
			for _, code in ipairs({ "de", "en" }) do
				Locale.set_locale(code)
				local Bridge = helpers.load_module("shortcuts.ui.action_picker.bridge")
				local items
				without_tools(function() items = Bridge.build_init_payload({}).items end)
				local headings, actions = 0, {}
				-- The group names its modifiers in the locale's words: « Strg » in German.
				local ctrl_name = i18n.get("key_name.ctrl")
				local ctrl_title = (i18n.get("sg_actions.sg_order.header.modifier_chord_group")
					:gsub("{1}", function() return ctrl_name end))
				local found_ctrl = false
				-- 2026-11-03: the chords read « Ctrl + Shift + Enter » in every locale;
				-- each key is now named from the key name table.
				local chord = { de = "Strg + Umschalt + Eingabe", en = "Ctrl + Shift + Enter" }
				local found_chord = false
				for _, item in ipairs(items) do
					if item.type == "heading" then
						headings = headings + 1
						helpers.assert_true(not item.text:find("Raccourcis", 1, true),
							code .. ": a heading is still French: " .. item.text)
						helpers.assert_true(not item.text:find("sg_actions.", 1, true),
							code .. ": a heading shows its raw key: " .. item.text)
						helpers.assert_true(item.level == 1 or item.level == 2, "heading level 1 or 2")
						found_ctrl = found_ctrl or (item.level == 2 and item.text == ctrl_title)
					else
						actions[#actions + 1] = item.id
						if item.id == "ctrl_shift_enter" then
							helpers.assert_eq(item.label, chord[code], code .. ": a chord names its keys in the user's language")
							found_chord = true
						end
					end
				end
				helpers.assert_true(found_chord, code .. ": the Ctrl + Shift + Enter chord reached the page")
				helpers.assert_true(headings >= 15, code .. ": only " .. headings .. " heading(s) reached the page")
				helpers.assert_true(found_ctrl, code .. ": the Ctrl chord group must read " .. ctrl_title)
				local expected = {}
				for _, id in ipairs(require(MANAGER).get_action_names()) do
					if id ~= "none" then expected[#expected + 1] = id end
				end
				helpers.assert_eq(table.concat(actions, ","), table.concat(expected, ","),
					code .. ": the page must list the catalogue's actions in the catalogue's order")
			end
		end)
		for name, module in pairs(saved) do package.loaded[name] = module or nil end
		if not ok then error(err, 0) end
	end)

	helpers.it("greys an action whose requirement is proven absent, with the reason", function()
		local Display = require("core.ui.engine.display_server")
		local M = recording_manager()
		Display._set_for_test(Display.WAYLAND, "gnome")
		local ok, items
		without_tools(function() ok, items = pcall(M.get_picker_items) end)
		Display._set_for_test(nil, nil)
		helpers.assert_true(ok, tostring(items))
		local by_id = {}
		for _, item in ipairs(items) do if item.type == "action" then by_id[item.id] = item end end
		helpers.assert_eq(by_id.left_click_toggle.disabled, true,
			"/usr/bin/xdotool cannot hold a button under Wayland, so the row is greyed")
		helpers.assert_eq(by_id.left_click_toggle.hint,
			require("core.i18n.engine.i18n").get("dialog.action_picker.requires_x11"))
		helpers.assert_eq(by_id.open_url.disabled, true, "no xdg-open on PATH, nothing to open a URL with")
		helpers.assert_eq(by_id.open_url.hint,
			(require("core.i18n.engine.i18n").get("dialog.action_picker.requires_tool"):gsub("{1}", "xdg-open")))
		helpers.assert_eq(by_id.enter.disabled, nil, "an action with no requirement stays enabled")
		-- GNOME under Wayland lets no process read its workspaces: the plain
		-- step presses its own shortcut, which stops at the edges, but nothing
		-- can tell where the edge is to wrap past it.
		helpers.assert_eq(by_id.desktop_next.disabled, nil, "the plain step works on every desktop")
		helpers.assert_eq(by_id.desktop_next_wrap.disabled, true, "GNOME cannot wrap its workspaces")
		helpers.assert_eq(by_id.desktop_next_wrap.hint,
			require("core.i18n.engine.i18n").get("dialog.action_picker.requires_workspaces"))
		helpers.assert_eq(by_id.desktop_prev_wrap.disabled, true)
	end)

	helpers.it("greys the folder actions with the reason when no file manager publishes its folder", function()
		local Display = require("core.ui.engine.display_server")
		local Shell = require("core.process.adapters.shell_runner")
		local M = recording_manager()
		local function rows(nautilus)
			Display._set_for_test(Display.X11, "xfce")
			Shell._set_runner(function() return true end)
			local ok, items = pcall(helpers.with_available_programs,
				function(name) return nautilus or name ~= "nautilus" end, M.get_picker_items)
			Shell._reset_runner()
			Display._set_for_test(nil, nil)
			helpers.assert_true(ok, tostring(items))
			local by_id = {}
			for _, item in ipairs(items) do if item.type == "action" then by_id[item.id] = item end end
			return by_id
		end
		local reason = require("core.i18n.engine.i18n").get("platform_reason.action_file_manager_folder_is_unreadable_on_linux")
		local without = rows(false)
		for _, id in ipairs({ "open_terminal_here", "new_text_file_here" }) do
			helpers.assert_eq(without[id].disabled, true, id .. ": Thunar or Dolphin alone cannot tell their folder")
			helpers.assert_eq(without[id].hint, reason, id)
		end
		local with = rows(true)
		for _, id in ipairs({ "open_terminal_here", "new_text_file_here" }) do
			helpers.assert_eq(with[id].disabled, nil, id .. ": offered with Nautilus installed")
		end
	end)

	helpers.it("greys the agent's manual actions with the AI notice while the AI is off (ai-off-picker)", function()
		local engine = "ai.engine.prediction.engine"
		local previous, switch = package.loaded[engine], { enabled = false }
		package.loaded[engine] = { is_enabled = function() return switch.enabled end }
		local ok, err = pcall(function()
			local M = recording_manager()
			local function rows()
				local by_id = {}
				for _, item in ipairs(M.get_picker_items()) do if item.type == "action" then by_id[item.id] = item end end
				return by_id
			end
			local notice = require("core.i18n.engine.i18n").get("dialog.action_picker.requires_ai")
			helpers.assert_true(notice ~= require("core.i18n.engine.i18n").get("llm.manual_prediction.disabled"),
				"the greyed row has its own AI-off hint, not the suggestions notice")
			local off = rows()
			for _, id in ipairs({ "llm_agent_selection", "llm_agent_command" }) do
				helpers.assert_eq(off[id].disabled, true, id .. ": greyed while the AI is off")
				helpers.assert_eq(off[id].hint, notice, id .. ": with the reason")
			end
			switch.enabled = true
			local on = rows()
			for _, id in ipairs({ "llm_agent_selection", "llm_agent_command" }) do
				helpers.assert_eq(on[id].disabled, nil, id .. ": offered again with the AI on, no reload")
			end
		end)
		package.loaded[engine] = previous
		if not ok then error(err, 0) end
	end)

	helpers.it("names the missing tool when a desktop could wrap without it", function()
		local Display = require("core.ui.engine.display_server")
		local M = recording_manager()
		Display._set_for_test(Display.X11, "xfce")
		local ok, items
		without_tools(function() ok, items = pcall(M.get_picker_items) end)
		Display._set_for_test(nil, nil)
		helpers.assert_true(ok, tostring(items))
		local by_id = {}
		for _, item in ipairs(items) do if item.type == "action" then by_id[item.id] = item end end
		helpers.assert_eq(by_id.desktop_prev_wrap.disabled, true, "X11 without wmctrl cannot list its desktops")
		helpers.assert_eq(by_id.desktop_prev_wrap.hint,
			(require("core.i18n.engine.i18n").get("dialog.action_picker.requires_tool"):gsub("{1}", "wmctrl")))
	end)

	helpers.it("does not borrow tool availability from an earlier workspace fixture", function()
		local name = "gestures.adapters.workspace_switcher"
		local saved = package.loaded[name]
		local Display = require("core.ui.engine.display_server")
		Display._set_for_test(Display.X11, "xfce")
		local ok, err = pcall(function()
			local stale = helpers.load_module_with_dependency(name, "core.process.adapters.shell_runner", {
				has_command = function() return true end,
			})
			helpers.assert_eq(stale.detect().name, "wmctrl", "the earlier fixture captured a different tool provider")
			local M = recording_manager()
			without_tools(function()
				local by_id = {}
				for _, item in ipairs(M.get_picker_items()) do
					if item.type == "action" then by_id[item.id] = item end
				end
				helpers.assert_eq(by_id.desktop_prev_wrap.disabled, true,
					"this fixture must inspect its own absent wmctrl provider")
				helpers.assert_eq(by_id.desktop_prev_wrap.hint,
					(require("core.i18n.engine.i18n").get("dialog.action_picker.requires_tool"):gsub("{1}", "wmctrl")))
			end)
		end)
		package.loaded[name] = saved
		Display._set_for_test(nil, nil)
		if not ok then error(err, 0) end
	end)

end)





-- ==============================================
-- ==============================================
-- ======= 3/ The tray does not inline it =======
-- ==============================================
-- ==============================================

helpers.describe("gesture slots in the tray (Linux)", function()

	helpers.it("offers the picker under each slot instead of the whole catalogue", function()
		local M = recording_manager()
		M.init({ enabled = false, persist = false })
		M._test_begin_reading({})
		helpers.assert_true(M.enable(), "the test reader must permit enabling gestures")
		local menu_builder = helpers.load_module("menu.ui.builder.builder")
		local items, opened = nil, 0
		-- Building a tray does not open a GTK window. Use the same owned native
		-- webview edge as the dispatcher cases, even when real lgi is installed.
		with_recorded_shell(function()
			items = menu_builder.build({ _version = "3.0.0", gestures = M })
		end, {show = function() opened = opened + 1; return false end})
		helpers.assert_eq(opened, 0, "menu construction must not open a native window")
		M.disable()
		M.stop_reading()

		local slot_rows = 0
		-- « È → raccourcis de Z » names an accented key's letter, not a slot's
		-- action: its submenu is the alphabet.
		local accented = "^" .. require("core.i18n.engine.i18n").get("shortcuts.accented_row")
			:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"):gsub("{[12]}", ".+") .. "$"
		local function walk(rows)
			for _, row in ipairs(rows or {}) do
				if type(row) == "table" then
					if type(row.title) == "string" and row.title:find(" → ", 1, true)
						and not row.title:match(accented) and type(row.menu) == "table" then
						slot_rows = slot_rows + 1
						-- The picker rows, plus a swipe's mode and step groups
						-- (each a submenu of its own), never the whole catalogue.
						helpers.assert_true(#row.menu <= 4,
							row.title .. " inlines " .. #row.menu .. " row(s); the picker is the list")
					end
					walk(row.menu)
				end
			end
		end
		walk(items)
		helpers.assert_true(slot_rows >= 30, "only " .. slot_rows .. " slot row(s) found — the walk missed the gestures submenu")
	end)

end)





-- ==========================================
-- ==========================================
-- ======= 4/ Unknown ids are refused =======
-- ==========================================
-- ==========================================

helpers.describe("gesture assignment validation (Linux)", function()

	helpers.it("refuses an id the catalogue does not offer and keeps the binding", function()
		local M = recording_manager()
		M.init({ enabled = false, persist = false })
		helpers.assert_true(M.set_action("tap_3", "enter"), "a catalogue id is accepted")
		helpers.assert_eq(M.set_action("tap_3", "no_such_action"), false,
			"an unknown id must be refused, as Windows refuses it")
		helpers.assert_eq(M.set_action("tap_3", "mission_control"), false,
			"a macOS-only id is not assignable on Linux")
		helpers.assert_eq(M.get_action("tap_3"), "enter", "a refused id must not replace the binding")
		helpers.assert_true(M.set_action("tap_3", "ctrl_shift_a"), "a modifier chord is assignable")
		helpers.assert_true(M.set_action("tap_3", "none"), "none clears a binding")
	end)

	helpers.it("ignores an unknown id found in config.toml, loudly", function()
		-- set_action refuses such an id, so config.toml can only carry one from a
		-- hand edit or another OS. The loader used to bind it anyway, and the
		-- gesture then dispatched a no-op every time it fired.
		local path = os.tmpname()
		local fh = assert(io.open(path, "w"))
		fh:write('[gestures]\ntap_3 = "no_such_action"\ntap_4 = "enter"\n')
		fh:close()
		local M, warnings = recording_manager()
		local ok, err = pcall(function()
			M.init({ enabled = false, persist = true, config_path = path })
			helpers.assert_eq(M.get_action("tap_4"), "enter", "a catalogue id still loads")
			helpers.assert_eq(M.get_action("tap_3"), "none", "an unknown id must not be bound")
		end)
		os.remove(path)
		if not ok then error(err, 0) end
		local named = false
		for _, message in ipairs(warnings) do
			named = named or message:find("no_such_action", 1, true) ~= nil
		end
		helpers.assert_true(named, "the ignored id must be named in a warning")
	end)

end)

helpers.describe("Cursor-window native picker admission", function()
	for _, receipt in ipairs({ "supported", "refused", "unknown", "numeric", "text", "throw" }) do
		helpers.it("uses actual GNU timeout admission in the picker: " .. receipt, function()
			local Display = require("core.ui.engine.display_server")
			local Runner = require("core.process.adapters.program_runner")
			local Shell = require("core.process.adapters.shell_runner")
			local previous = Display.kind()
			local cached_switch = package.loaded["shortcuts.adapters.window_switch"]
			local supported, has_command, run = Runner.supported, Shell.has_command, Shell.run
			local probes = 0
			Display._set_for_test(Display.X11, "native picker fixture")
			Runner.supported = function() return true end
			Shell.has_command = function() return true end
			Shell.run = function(command)
				probes = probes + 1
				helpers.assert_eq(command, "/usr/bin/timeout --foreground 1 /bin/sh -c ':' >/dev/null 2>&1")
				if receipt == "throw" then error("controlled native capability refusal") end
				if receipt == "supported" then return true, "" end
				if receipt == "refused" then return false, "" end
				if receipt == "numeric" then return 0, "" end
				if receipt == "text" then return "true", "" end
				return nil
			end
			local ok, err = pcall(function()
				-- Earlier fixtures may replace the dependency tables captured by the adapter.
				helpers.load_module("shortcuts.adapters.window_switch")
				local manager = recording_manager()
				local window
				for _, item in ipairs(manager.get_picker_items()) do
					if item.type == "action" and item.id == "alt_tab_monitor" then window = item end
				end
				helpers.assert_true(window ~= nil)
				helpers.assert_eq(window.disabled == true, receipt ~= "supported")
				helpers.assert_eq(probes, 1)
				if receipt ~= "supported" then
					local hint = require("core.i18n.engine.i18n").get("dialog.action_picker.requires_tool")
					helpers.assert_eq(window.hint, (hint:gsub("{1}", "GNU timeout")))
				end
			end)
			package.loaded["shortcuts.adapters.window_switch"] = cached_switch
			Runner.supported, Shell.has_command, Shell.run = supported, has_command, run
			Display._set_for_test(previous, "restored")
			if not ok then error(err, 0) end
		end)
	end
end)
