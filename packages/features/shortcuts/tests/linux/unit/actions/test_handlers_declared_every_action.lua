--- tests/unit/shortcuts/actions/test_handlers_declared_every_action.lua

---
--- ==============================================================================
--- MODULE: Regression — actions the shared catalogue declares for Linux must
---         actually do something (linux-declared-actions-unhandled)
--- DESCRIPTION:
--- `_shared/shortcuts/data/actions/actions.toml` declared 79 actions for Linux and the
--- driver implemented 40 of them. The other 39 were not broken in a way anyone
--- could see: the picker offers every DECLARED action as bindable, so the user
--- bound one, the assignment was stored, the chord fired — and `_execute_action`
--- fell through to `Logger.debug("Unknown action")`. No error at bind time, none
--- at fire time, and DEBUG is not where a user looks.
---
--- ROOT CAUSE ENCODED: a catalogue is a promise. Ten of the first eleven closed
--- were not missing code at all — the shared row described the chord for
--- AutoHotkey and Hammerspoon and had no `emit_linux` column, so the generator
--- emitted no row for it. A driver-shaped gap is worth checking in the DATA
--- before it is checked in the driver.
---
--- These tests drive the REAL dispatcher with a recording shell so what is
--- asserted is the command that would run, not the presence of a table key.
--- ==============================================================================

package.loaded["tests.support.shortcuts.action_handlers_declared_fixture"] = nil
local Fixture = require("tests.support.shortcuts.action_handlers_declared_fixture")
local helpers, with_recorded_shell, with_unavailable_webview, joined, run_every_action =
	Fixture.helpers, Fixture.with_recorded_shell, Fixture.with_unavailable_webview, Fixture.joined, Fixture.run_every_action




helpers.describe("linux actions: every action this driver declares runs", function()

	helpers.it("runs every action the catalogue declares for Linux, and every one it offers", function()
		local Gestures = helpers.load_module("gestures.engine.manager")
		local ids = Gestures.get_executable_action_names()
		helpers.assert_true(#Gestures.LINUX_DECLARED_ACTIONS > 70,
			"the shared catalogue must be read, or this loop proves nothing")
		helpers.assert_true(#ids >= #Gestures.LINUX_DECLARED_ACTIONS)
		local unknown = run_every_action(Gestures, ids, function(Gestures)
			local noop = function() end
			local script = require("shortcuts.engine.script_actions").new({ reset = noop, reload = noop, quit = noop })
			local handlers = require("shortcuts.engine.action_handlers").compose(script.handlers,
				require("shortcuts.engine.manager"), require("ai.engine.prediction.engine"))
			Gestures.init({ enabled = false, persist = false, action_handlers = handlers })
		end)
		helpers.assert_eq(unknown, {},
			"declared or offered for Linux, and nothing runs: a tap, gesture or shortcut that does nothing")
	end)

	helpers.it("sends the edit chords Windows had alone", function()
		local Gestures = helpers.load_module("gestures.engine.manager")
		local chords = { select_all = "ctrl+a", undo = "ctrl+z", redo = "ctrl+shift+z", find = "ctrl+f" }
		local ids = {}
		for id in pairs(chords) do ids[#ids + 1] = id end
		local unknown, pressed = run_every_action(Gestures, ids)
		helpers.assert_eq(unknown, {})
		helpers.assert_eq(pressed, chords, "each one is its chord, pressed on the virtual keyboard")
		local Emitter = helpers.load_module("gestures.engine.combo_emitter")
		for id, chord in pairs(chords) do
			helpers.assert_not_nil(Emitter.parse(chord), id .. ": the emitter can press " .. chord)
		end
	end)

	helpers.it("warns, not in DEBUG, when an action has nothing to run", function()
		local Gestures = helpers.load_module("gestures.engine.manager")
		local Logger = require("core.logger.engine.shim")
		local real_warn, warned = Logger.warn, {}
		Logger.warn = function(_, fmt, ...) warned[#warned + 1] = string.format(fmt, ...) end
		local ok, err = pcall(Gestures.execute_action, "open_window_spy", "tap_hold")
		Logger.warn = real_warn
		if not ok then error(err, 0) end
		helpers.assert_eq(#warned, 1, "one warning")
		helpers.assert_contains(warned[1], "open_window_spy")
	end)

end)




-- =========================================================
-- =========================================================
-- ======= 2/ The driver's own windows and files ===========
-- =========================================================
-- =========================================================

helpers.describe("linux actions: the driver's own surfaces", function()

	local Gestures = helpers.load_module("gestures.engine.manager")

	helpers.it("opening a config file reaches xdg-open with a real path", function()
		with_recorded_shell(function(commands)
			Gestures.execute_action("open_config", "test__slot")
			local text = joined(commands)
			helpers.assert_true(text:find("xdg-open", 1, true) ~= nil,
				"open_config must actually open something — it used to reach the 'Unknown action' branch and log at DEBUG")
			helpers.assert_true(text:find("config.toml", 1, true) ~= nil,
				"and the thing it opens must be the config file, not a directory or an empty string")
		end)
	end)

	helpers.it("opening the script source resolves the Linux driver entry point", function()
		with_recorded_shell(function(commands)
			Gestures.execute_action("open_script_source", "test__slot")
			local text = joined(commands)
			helpers.assert_true(text:find("xdg-open", 1, true) ~= nil,
				"open_script_source must reach the desktop opener")
			helpers.assert_true(text:find("ergopti_hotstrings.lua", 1, true) ~= nil,
				"the action must open the actual Linux entry point")
		end)
	end)

	helpers.it("daemon-owned actions call their injected lifecycle handlers", function()
		local calls = {}
		Gestures.init({
			enabled = false,
			action_handlers = {
				script_pause_toggle = function() calls[#calls + 1] = "pause" end,
				script_reload = function() calls[#calls + 1] = "reload" end,
				script_save_reload = function() calls[#calls + 1] = "save_reload" end,
				script_quit = function() calls[#calls + 1] = "quit" end,
			},
		})
		for _, id in ipairs({
			"script_pause_toggle", "script_reload", "script_save_reload", "script_quit",
		}) do
			Gestures.execute_action(id, "test__slot")
		end
		helpers.assert_eq(calls, { "pause", "reload", "save_reload", "quit" },
			"each lifecycle action must reach exactly one daemon-owned callback")
	end)

	helpers.it("today's log path comes from the sink, not from a second copy of the name", function()
		with_recorded_shell(function(commands)
			Gestures.execute_action("open_today_log", "test__slot")
			local Sink = require("core.logger.engine.sink")
			local expected = Sink.main_log_path()
			helpers.assert_true(joined(commands):find(expected, 1, true) ~= nil,
				"the action must open exactly the file the sink is writing to. Rebuilding the name from a local copy of the 'Ergoptia_' prefix opens the wrong file the day the constant changes — and xdg-open on a missing path fails silently")
		end)
	end)

	helpers.it("the three personal files each resolve to their own path", function()
		-- The recorded shell fakes mkdir, and the Lua source is created before
		-- it opens: the scratch configuration folder must really exist.
		local made = os.execute(helpers.program("mkdir") .. " -p '" .. require("settings.engine.paths").config() .. "'")
		helpers.assert_true(made == true or made == 0, "scratch configuration folder")
		with_recorded_shell(function(commands)
			for _, id in ipairs({ "open_personal_info", "open_personal_hotstrings", "open_personal_shortcuts" }) do
				Gestures.execute_action(id, "test__slot")
			end
			local text = joined(commands)
			helpers.assert_true(text:find("personal_info.toml", 1, true) ~= nil, "personal_info.toml")
			helpers.assert_true(text:find("personal_hotstrings.toml", 1, true) ~= nil, "personal_hotstrings.toml")
			helpers.assert_true(text:find("personal_shortcuts.lua", 1, true) ~= nil, "personal_shortcuts.lua, the programmable source")
		end)
	end)

	helpers.it("a window action shells out to nothing — it asks the webview", function()
		with_unavailable_webview(function(Webview)
			-- Exercise the real logical owner through an explicitly unavailable SDK,
			-- independently of any genuine GTK dependency captured by earlier cases.
			local create = Webview._create_gtk_window
			local attempts = {}
			Webview._create_gtk_window = function(app_name, html, handler)
				attempts[#attempts + 1] = app_name
				return create(app_name, html, handler)
			end
			with_recorded_shell(function(commands)
				Gestures.execute_action("open_metrics_typing", "test__slot")
				helpers.assert_true(not joined(commands):find("xdg-open", 1, true),
					"the metrics window is a webview this driver owns, not a file for the desktop to open. Routing it through xdg-open would open the HTML in a browser instead of the driver's own window")
				helpers.assert_eq(attempts, { "metrics_typing" },
					"the action must reach the actual owner's native acquisition boundary")
				helpers.assert_eq(Webview.is_visible("metrics_typing"), false,
					"an unavailable native owner must retain no fictional visible page")
			end)
		end)
	end)

	helpers.it("restores exact native owners after the controlled window fixture raises", function()
		local previous_webview = package.loaded["core.ui.ui.webview_manager"]
		local previous_lgi = package.loaded["lgi"]
		local previous_preload = package.preload["lgi"]
		local ok, err = pcall(with_unavailable_webview, function(Webview)
			helpers.assert_eq(package.loaded["core.ui.ui.webview_manager"], Webview,
				"the callback must receive the exact acquired page owner")
			error("Controlled window fixture callback refusal", 0)
		end)
		helpers.assert_eq(ok, false, "the callback refusal must reach its caller")
		helpers.assert_eq(err, "Controlled window fixture callback refusal", "preserve the callback failure")
		helpers.assert_eq(package.loaded["core.ui.ui.webview_manager"], previous_webview, "restore the exact page owner")
		helpers.assert_eq(package.loaded["lgi"], previous_lgi, "restore the exact native SDK cache")
		helpers.assert_eq(package.preload["lgi"], previous_preload, "restore the exact native SDK loader")
	end)

	helpers.it("the paths action opens the dedicated paths editor", function()
		local previous_webview = package.loaded["core.ui.ui.webview_manager"]
		local opened = nil
		package.loaded["core.ui.ui.webview_manager"] = {
			toggle = function(app_name)
				opened = app_name
				return true
			end,
		}

		local ok, err = pcall(Gestures.execute_action, "open_paths_editor", "test__slot")
		package.loaded["core.ui.ui.webview_manager"] = previous_webview

		helpers.assert_true(ok, "opening the paths editor must not throw: " .. tostring(err))
		helpers.assert_eq(opened, "paths_editor",
			"open_paths_editor must not redirect to the unrelated hotstring settings page")
	end)

end)





-- =========================================================
-- =========================================================
-- ======= 3/ Screenshots, which no one binary takes =======
-- =========================================================
-- =========================================================

helpers.describe("linux actions: screenshots", function()

	local Gestures = helpers.load_module("gestures.engine.manager")

	helpers.it("tries a Wayland tool before an X11 one", function()
		with_recorded_shell(function(commands)
			Gestures.execute_action("screenshot_fullscreen_clipboard", "test__slot")
			local text = joined(commands)
			local grim = text:find("grim", 1, true)
			local maim = text:find("maim", 1, true)
			helpers.assert_true(grim ~= nil, "a Wayland candidate must be in the cascade")
			helpers.assert_true(maim ~= nil, "and an X11 one, for sessions that have no grim")
			helpers.assert_true(grim < maim,
				"Wayland FIRST. Under Wayland the X11 tools talk to nothing and exit ZERO, so a cascade that tried them first would report success and capture nothing — on exactly the desktops this driver targets")
		end)
	end)

	helpers.it("a save variant names a real destination file", function()
		with_recorded_shell(function(commands)
			Gestures.execute_action("screenshot_region_save", "test__slot")
			local text = joined(commands)
			helpers.assert_true(text:find("%.png") ~= nil,
				"the save variants write a file, so the command must carry a path")
			helpers.assert_true(text:find("ergopti_reg_", 1, true) ~= nil,
				"stamped with the capture kind and the time: two captures in the same minute must not overwrite each other, and the file that vanishes is the one the user wanted")
		end)
	end)

	helpers.it("a clipboard variant names no destination file", function()
		with_recorded_shell(function(commands)
			Gestures.execute_action("screenshot_region_clipboard", "test__slot")
			helpers.assert_true(not joined(commands):find("ergopti_reg_", 1, true),
				"a clipboard capture writes no file — passing one would leave a stray screenshot on disk every time the user copied a region")
		end)
	end)

	helpers.it("every screenshot action produces a command", function()
		local ids = {
			"screenshot_window_clipboard", "screenshot_window_save",
			"screenshot_region_clipboard", "screenshot_region_save",
			"screenshot_fullscreen_clipboard", "screenshot_fullscreen_save",
		}
		for _, id in ipairs(ids) do
			with_recorded_shell(function(commands)
				Gestures.execute_action(id, "test__slot")
				helpers.assert_true(#commands > 0,
					id .. " must run something. Five of six working is the shape this whole file exists to prevent")
			end)
		end
	end)

end)




-- =========================================================
-- =========================================================
-- ======= 4/ Click toggles, which must let go =============
-- =========================================================
-- =========================================================

helpers.describe("linux actions: click toggles", function()

	helpers.it("click-toggle: the second fire releases what the first held", function()
		-- Regression: both branches ran `xdotool mousedown` with no state and
		-- no mouseup, so firing twice held the button twice and never let go —
		-- a stuck drag selecting everything until a manual mouseup.
		with_recorded_shell(function(commands)
			local G = helpers.load_module("gestures.engine.manager")
			G.execute_action("left_click_toggle", "test__slot")
			G.execute_action("left_click_toggle", "test__slot")
			helpers.assert_eq(#commands, 2,
				"two fires must run exactly two commands")
			helpers.assert_true(commands[1]:find("mousedown 1", 1, true) ~= nil,
				"the first fire holds the left button down")
			helpers.assert_true(commands[2]:find("mouseup 1", 1, true) ~= nil,
				"the second fire must release it — repeating mousedown sticks the button down in a drag")
		end)
	end)

	helpers.it("click-toggle: left and right buttons toggle independently", function()
		with_recorded_shell(function(commands)
			local G = helpers.load_module("gestures.engine.manager")
			G.execute_action("left_click_toggle", "test__slot")
			G.execute_action("right_click_toggle", "test__slot")
			G.execute_action("left_click_toggle", "test__slot")
			G.execute_action("right_click_toggle", "test__slot")
			helpers.assert_eq(#commands, 4,
				"four fires must run exactly four commands")
			helpers.assert_true(commands[1]:find("mousedown 1", 1, true) ~= nil,
				"left goes down first")
			helpers.assert_true(commands[2]:find("mousedown 3", 1, true) ~= nil,
				"right goes down independently of left")
			helpers.assert_true(commands[3]:find("mouseup 1", 1, true) ~= nil,
				"left goes back up on its own second fire")
			helpers.assert_true(commands[4]:find("mouseup 3", 1, true) ~= nil,
				"and so does right")
		end)
	end)

end)




-- =========================================================
-- =========================================================
-- ======= 5/ Modifier chords go through uinput ============
-- =========================================================
-- =========================================================

-- Every modifier chord the shared catalogue offers (Ctrl+A, the only Select
-- All on Linux, down to Super+.) ran as a background `xdotool key`, which is
-- X11 only: under Wayland it talks to nothing and exits zero, so the chord did
-- nothing and nothing said so. They go through the uinput combo emitter like
-- the catalogue's own combos (modifier-chord-uinput-2026-09-25).
helpers.describe("linux actions: modifier chords", function()

	-- Kernel ABI values (input-event-codes.h) at their US positions, spelled
	-- here so a wrong table in the emitter cannot agree with itself.
	local MODIFIER_CODE = { ctrl = 29, shift = 42, alt = 56, super = 125 }
	local KEY_CODE = {
		a = 30, b = 48, c = 46, d = 32, e = 18, f = 33, g = 34, h = 35, i = 23, j = 36, k = 37, l = 38,
		m = 50, n = 49, o = 24, p = 25, q = 16, r = 19, s = 31, t = 20, u = 22, v = 47, w = 17, x = 45,
		y = 21, z = 44,
		["1"] = 2, ["2"] = 3, ["3"] = 4, ["4"] = 5, ["5"] = 6, ["6"] = 7, ["7"] = 8, ["8"] = 9,
		["9"] = 10, ["0"] = 11,
		space = 57, enter = 28, period = 52, comma = 51,
	}

	--- Every chord the shared catalogue declares for Linux, read from the
	--- catalogue itself: { id, mods = {combo names}, key = key id }.
	local function declared_chords()
		local path = require("core.fs.engine.paths").shared("shortcuts/data/actions/modifier_chords.json")
		local fh = assert(io.open(path, "r"), "the shared modifier chords must be readable")
		local catalogue = require("core.text.engine.json").decode(fh:read("*a"))
		fh:close()
		local modifiers = catalogue.platforms.linux.modifiers
		local chords = {}
		for mask = 1, 2 ^ #modifiers - 1 do
			local ids, names = {}, {}
			for index, modifier in ipairs(modifiers) do
				if math.floor(mask / 2 ^ (index - 1)) % 2 == 1 then
					ids[#ids + 1] = modifier.id
					names[#names + 1] = modifier.xdotool
				end
			end
			for _, key in ipairs(catalogue.keys) do
				chords[#chords + 1] = { id = table.concat(ids, "_") .. "_" .. key.id, mods = names, key = key.id }
			end
		end
		return chords
	end

	--- Runs `body` with a fake open uinput device, a hook holding nothing and
	--- a layout answering `shortcut_keycode`, and restores all three.
	local function with_fake_device(shortcut_keycode, body)
		local names = { "platform.input.uinput_writer", "platform.input.keyboard_hook", "layouts.adapters.keyboard_layout",
			"gestures.engine.combo_emitter", "gestures.engine.manager" }
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		local writer = helpers.load_module("tests.fakes").uinput_writer()
		writer.open()
		package.loaded["platform.input.uinput_writer"] = writer
		package.loaded["platform.input.keyboard_hook"] = {
			held_text_modifier_codes = function() return {} end,
			held_shortcut_modifier_codes = function() return {} end,
		}
		package.loaded["layouts.adapters.keyboard_layout"] = { shortcut_keycode = shortcut_keycode }
		helpers.load_module("gestures.engine.combo_emitter")
		local Gestures = helpers.load_module("gestures.engine.manager")
		local ok, err = pcall(body, writer, Gestures)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not ok then error(err, 0) end
	end

	local function us_position(_, us_code) return us_code end

	local function trail(events)
		local parts = {}
		for _, ev in ipairs(events) do parts[#parts + 1] = ev.code .. ":" .. ev.value end
		return table.concat(parts, " ")
	end

	helpers.it("emits every declared chord through uinput, never xdotool (modifier-chord-uinput)", function()
		local chords = declared_chords()
		helpers.assert_true(#chords >= 15 * 40, string.format(
			"only %d chord(s) read from the catalogue; this check would prove nothing", #chords))
		-- One device and one manager serve the whole sweep, as one daemon serves
		-- every chord; each chord starts from an empty event trail.
		with_fake_device(us_position, function(writer, Gestures)
			for _, chord in ipairs(chords) do
				writer.events = {}
				with_recorded_shell(function(commands)
					Gestures.execute_action(chord.id, "tap_hold")
					helpers.assert_eq(#commands, 0, chord.id .. " must not shell out: `xdotool key` "
						.. "does nothing under Wayland; ran " .. joined(commands))
				end)
				local down, up = {}, {}
				for _, name in ipairs(chord.mods) do down[#down + 1] = MODIFIER_CODE[name] .. ":1" end
				for index = #chord.mods, 1, -1 do up[#up + 1] = MODIFIER_CODE[chord.mods[index]] .. ":0" end
				local key = KEY_CODE[chord.key]
				helpers.assert_true(key ~= nil, "no expected code for the catalogue key " .. chord.key)
				helpers.assert_eq(trail(writer.events),
					table.concat(down, " ") .. " " .. key .. ":1 " .. key .. ":0 " .. table.concat(up, " "),
					chord.id .. " must hold its modifiers across the key on the uinput device")
			end
		end)
	end)

	helpers.it("falls back to xdotool with keysym names it accepts (modifier-chord-uinput)", function()
		-- Only when the uinput device cannot be written. `xdotool key ctrl+.`
		-- fails: xdotool takes X keysym names, and "." is `period`.
		local Logger = require("core.logger.engine.shim")
		local real_error = Logger.error
		Logger.error = function() end
		-- One unopened device and one manager serve the whole sweep.
		local writer = helpers.load_module("tests.fakes").uinput_writer()
		local saved = package.loaded["platform.input.uinput_writer"]
		local saved_emitter = package.loaded["gestures.engine.combo_emitter"]
		local saved_manager = package.loaded["gestures.engine.manager"]
		package.loaded["platform.input.uinput_writer"] = writer
		local ok, err = pcall(function()
			helpers.load_module("gestures.engine.combo_emitter")
			local Gestures = helpers.load_module("gestures.engine.manager")
			for _, chord in ipairs(declared_chords()) do
				with_recorded_shell(function(commands)
					Gestures.execute_action(chord.id, "tap_hold")
					helpers.assert_eq(#commands, 1, chord.id .. " with no uinput device runs xdotool once")
					local keys = commands[1]:match("^/usr/bin/xdotool key (%S+)")
					helpers.assert_not_nil(keys, chord.id .. " falls back to `xdotool key`: " .. commands[1])
					local parts = 0
					for part in keys:gmatch("[^+]+") do
						parts = parts + 1
						helpers.assert_true(part:match("^[%w_]+$") ~= nil, string.format(
							"%s: '%s' is no X keysym name, xdotool rejects it", chord.id, part))
					end
					helpers.assert_true(parts >= 2, chord.id .. " sends a modifier and a key: " .. keys)
				end)
			end
		end)
		package.loaded["gestures.engine.combo_emitter"] = saved_emitter
		package.loaded["gestures.engine.manager"] = saved_manager
		package.loaded["platform.input.uinput_writer"] = saved
		Logger.error = real_error
		if not ok then error(err, 0) end
	end)

	helpers.it("presses a chord's character where the live layout types it (modifier-chord-uinput)", function()
		-- Applications match Ctrl+A by the symbol the key types, so on Ergopti,
		-- where KEY_V types a comma, Ctrl+, is Ctrl+KEY_V.
		local LIVE = { a = 101, ["1"] = 102, ["."] = 103, [","] = 104 }
		local Gestures = helpers.load_module("gestures.engine.manager")
		for _, case in ipairs({ { "ctrl_a", "a" }, { "ctrl_1", "1" }, { "ctrl_period", "." }, { "ctrl_comma", "," } }) do
			with_fake_device(function(char, us_code) return LIVE[char] or us_code end, function(writer, Gestures)
				Gestures.execute_action(case[1], "tap_hold")
				helpers.assert_eq(trail(writer.events), string.format("29:1 %d:1 %d:0 29:0", LIVE[case[2]],
					LIVE[case[2]]), case[1] .. " must press the key the layout types " .. case[2] .. " on")
			end)
		end
	end)

end)




-- =========================================================
-- =========================================================
-- ======= 6/ Workspaces: plain and wrapping ===============
-- =========================================================
-- =========================================================

-- desktop_prev / desktop_next wrapped around on this driver (the wmctrl pick
-- was modulo) while Windows and macOS stop at the edge, and nothing else could
-- wrap. The plain pair now stops, the _wrap pair wraps, through the real
-- dispatcher and the workspace switcher it hands the step to.
helpers.describe("linux actions: workspace switch", function()

	local THREE = "0  - DG: x\n1  - DG: x\n2  * DG: x\n"

	--- Runs one workspace action in an X11 session with wmctrl on the PATH.
	--- @param action string Action id.
	--- @param listing string|false What `wmctrl -d` prints, or false when it fails.
	--- @param uinput_ok boolean Whether the virtual keyboard accepts a combo.
	--- @return table switched The `wmctrl -s` commands run.
	--- @return table pressed The combos pressed on the virtual keyboard.
	--- @return table commands Every other command run (xdotool fallbacks).
	local function switch(action, listing, uinput_ok)
		local Display = require("core.ui.engine.display_server")
		local Shell = require("core.process.adapters.shell_runner")
		local saved = package.loaded["gestures.engine.combo_emitter"]
		local saved_writer = package.loaded["platform.input.uinput_writer"]
		if not uinput_ok then
			-- The false branch means a genuinely closed controlled Writer, not a
			-- failed native send. Admit the issuer only after that actual owner.
			package.loaded["platform.input.uinput_writer"] = require("tests.fakes").uinput_writer()
		end
		local unavailable_emitter = helpers.load_module("gestures.engine.combo_emitter")
		local pressed, switched, commands = {}, {}, {}
		package.loaded["gestures.engine.combo_emitter"] = {
			press = function(combo)
				pressed[#pressed + 1] = combo
				if uinput_ok then return true end
				return unavailable_emitter.press(combo)
			end,
			can_fallback = unavailable_emitter.can_fallback,
		}
		Display._set_for_test(Display.X11, "xfce")
		-- Every tool the probes ask for is present for the trusted resolver.
		require("core.process.engine.system_commands")._set_available(function() return true end)
		Shell._set_runner(function(cmd)
			if cmd:find("/usr/bin/wmctrl -d", 1, true) then return listing end
			if cmd:find("/usr/bin/wmctrl -s", 1, true) then switched[#switched + 1] = cmd; return true end
			return nil
		end)
		local real = os.execute
		os.execute = function(cmd) commands[#commands + 1] = tostring(cmd); return true end
		package.loaded["gestures.adapters.workspace_switcher"] = nil
		local ok, err = pcall(function()
			helpers.load_module("gestures.engine.manager").execute_action(action, "tap_hold")
		end)
		os.execute = real
		Shell._reset_runner()
		require("core.process.engine.system_commands")._set_available(nil)
		Display._set_for_test(nil, nil)
		package.loaded["gestures.engine.combo_emitter"] = saved
		package.loaded["platform.input.uinput_writer"] = saved_writer
		if not ok then error(err, 0) end
		return switched, pressed, commands
	end

	helpers.it("wraps from the last desktop to the first only with a _wrap action", function()
		local switched, pressed = switch("desktop_next", THREE, true)
		helpers.assert_eq(switched, {}, "desktop_next must stop at the last desktop")
		helpers.assert_eq(pressed, {}, "and must not press the desktop's shortcut either")
		switched, pressed = switch("desktop_next_wrap", THREE, true)
		helpers.assert_eq(switched, { "/usr/bin/timeout 1 /usr/bin/wmctrl -s '0' >/dev/null 2>&1" },
			"desktop_next_wrap goes from the last desktop to the first")
		helpers.assert_eq(pressed, {})
	end)

	helpers.it("gives each of the four ids its own direction and wrap at both edges", function()
		-- The dispatcher's table is the only place an id gets its direction and
		-- its wrap flag: every id is run from the first and the last desktop.
		local FIRST = "0  * DG: x\n1  - DG: x\n2  - DG: x\n"
		local function to(desktop) return { "/usr/bin/timeout 1 /usr/bin/wmctrl -s '" .. desktop .. "' >/dev/null 2>&1" } end
		for _, case in ipairs({
			{ "desktop_prev", FIRST, {} }, { "desktop_prev", THREE, to(1) },
			{ "desktop_next", FIRST, to(1) }, { "desktop_next", THREE, {} },
			{ "desktop_prev_wrap", FIRST, to(2) }, { "desktop_prev_wrap", THREE, to(1) },
			{ "desktop_next_wrap", FIRST, to(1) }, { "desktop_next_wrap", THREE, to(0) },
		}) do
			local switched, pressed = switch(case[1], case[2], true)
			local edge = case[2] == FIRST and "first" or "last"
			helpers.assert_eq(switched, case[3], case[1] .. " from the " .. edge .. " desktop")
			helpers.assert_eq(pressed, {}, case[1] .. " from the " .. edge .. " desktop presses nothing")
		end
	end)

	helpers.it("steps inside the row with the plain actions", function()
		local switched = switch("desktop_prev", THREE, true)
		helpers.assert_eq(switched, { "/usr/bin/timeout 1 /usr/bin/wmctrl -s '1' >/dev/null 2>&1" })
		switched = switch("desktop_prev_wrap", THREE, true)
		helpers.assert_eq(switched, { "/usr/bin/timeout 1 /usr/bin/wmctrl -s '1' >/dev/null 2>&1" })
	end)

	helpers.it("presses the desktop's combo through uinput when wmctrl cannot list (workspace-uinput)", function()
		-- Under Wayland wmctrl has no desktop to ask, and `xdotool key` talks to
		-- nothing: the uinput device is the one path that reaches the compositor.
		for action, combo in pairs({ desktop_prev = "ctrl+alt+Left", desktop_next = "ctrl+alt+Right" }) do
			local switched, pressed, commands = switch(action, false, true)
			helpers.assert_eq(switched, {})
			helpers.assert_eq(pressed, { combo }, action .. " presses " .. combo .. " on the virtual keyboard")
			for _, command in ipairs(commands) do
				helpers.assert_nil(command:find("xdotool", 1, true), action .. " ran " .. command)
			end
		end
	end)

	helpers.it("uses xdotool only when the uinput device cannot be written either (workspace-uinput)", function()
		local _, _, commands = switch("desktop_next", false, false)
		helpers.assert_contains(commands[#commands], "/usr/bin/xdotool key ctrl+alt+Right")
	end)

end)





-- ===========================================================
-- ===========================================================
-- ======= 6b/ Media keys: the tool, then the keyboard =======
-- ===========================================================
-- ===========================================================

-- Volume, brightness and track fell back to `xdotool key XF86...` when
-- pactl, brightnessctl or playerctl was missing or refused, and under Wayland
-- that exits zero and presses nothing: the action did nothing and no error
-- said so. They fall back to the same key on the uinput device instead
-- (media-keys-uinput-2026-09-26).
helpers.describe("linux actions: media and brightness keys", function()

	-- Kernel ABI values (input-event-codes.h), spelled here so a wrong table
	-- in the emitter cannot agree with itself.
	local MEDIA = {
		vol_up = { tool = "pactl", key = "XF86AudioRaiseVolume", code = 115 },
		vol_down = { tool = "pactl", key = "XF86AudioLowerVolume", code = 114 },
		mute = { tool = "pactl", key = "XF86AudioMute", code = 113 },
		brightness_up = { tool = "brightnessctl", key = "XF86MonBrightnessUp", code = 225 },
		brightness_down = { tool = "brightnessctl", key = "XF86MonBrightnessDown", code = 224 },
		track_play = { tool = "playerctl", key = "XF86AudioPlay", code = 164 },
		track_next = { tool = "playerctl", key = "XF86AudioNext", code = 163 },
		track_prev = { tool = "playerctl", key = "XF86AudioPrev", code = 165 },
		track_stop = { tool = "playerctl", key = "XF86AudioStop", code = 166 },
	}

	--- Runs a media action with its tool and the uinput emitter each
	--- succeeding or not.
	--- @return table commands The shell commands run.
	--- @return table pressed The combos pressed on the virtual keyboard.
	local function run(action, tool_ok, uinput_ok)
		local saved = package.loaded["gestures.engine.combo_emitter"]
		local saved_writer = package.loaded["platform.input.uinput_writer"]
		if not uinput_ok then package.loaded["platform.input.uinput_writer"] = require("tests.fakes").uinput_writer() end
		local unavailable_emitter = helpers.load_module("gestures.engine.combo_emitter")
		local pressed, commands = {}, {}
		package.loaded["gestures.engine.combo_emitter"] = {
			press = function(combo)
				pressed[#pressed + 1] = combo
				if uinput_ok then return true end
				return unavailable_emitter.press(combo)
			end,
			can_fallback = unavailable_emitter.can_fallback,
		}
		local real = os.execute
		os.execute = function(cmd)
			commands[#commands + 1] = tostring(cmd)
			if tostring(cmd):find(MEDIA[action].tool, 1, true) and not tool_ok then return nil, "exit", 1 end
			return true
		end
		local ok, err = pcall(function()
			helpers.load_module("gestures.engine.manager").execute_action(action, "tap_hold")
		end)
		os.execute = real
		package.loaded["gestures.engine.combo_emitter"] = saved
		package.loaded["platform.input.uinput_writer"] = saved_writer
		if not ok then error(err, 0) end
		return commands, pressed
	end

	helpers.it("runs the tool alone and presses nothing when it worked (media-keys-uinput)", function()
		for action, media in pairs(MEDIA) do
			local commands, pressed = run(action, true, true)
			helpers.assert_eq(#commands, 1, action .. " runs " .. media.tool .. " alone")
			helpers.assert_contains(commands[1], media.tool)
			if action == "brightness_up" or action == "brightness_down" then
				helpers.assert_contains(commands[1], "brightnessctl --class=backlight set ",
					"a screen brightness request may never select keyboard LEDs")
			end
			helpers.assert_nil(commands[1]:find("xdotool", 1, true), action .. ": " .. commands[1])
			helpers.assert_eq(pressed, {}, action .. ": the tool worked, no keystroke on top")
		end
	end)

	helpers.it("presses the media key through uinput when the tool fails (media-keys-uinput)", function()
		for action, media in pairs(MEDIA) do
			local commands, pressed = run(action, false, true)
			helpers.assert_eq(pressed, { media.key }, action .. " presses " .. media.key .. " on the virtual keyboard")
			for _, command in ipairs(commands) do
				helpers.assert_nil(command:find("xdotool", 1, true), action .. " ran " .. command)
			end
		end
	end)

	helpers.it("uses xdotool only when the uinput device cannot be written either (media-keys-uinput)", function()
		for action, media in pairs(MEDIA) do
			local commands = run(action, false, false)
			helpers.assert_contains(commands[#commands], "/usr/bin/xdotool key " .. media.key)
		end
	end)

	helpers.it("knows the evdev key of every media keysym (media-keys-uinput)", function()
		local Emitter = helpers.load_module("gestures.engine.combo_emitter")
		for action, media in pairs(MEDIA) do
			local parsed, unknown = Emitter.parse(media.key)
			helpers.assert_true(parsed ~= nil, action .. ": " .. tostring(unknown))
			helpers.assert_eq(parsed.keys, { media.code }, media.key .. " is evdev code " .. media.code)
			helpers.assert_eq(parsed.mods, {}, media.key .. " is a lone key")
		end
	end)

end)

