--- tests/unit/core/ui/editors/test_my_keyboard_window.lua

--- ==============================================================================
--- MODULE: My Keyboard Window (Linux)
--- DESCRIPTION:
--- « My keyboard » opened as the tray opens it: the page receives what the
--- engines hold when it asks, a pause and each switch turn their rows off, a
--- setting's own editor opens from its row, and a closed window answers nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local dance = require("tests.lua.keyboard.keyboard_map_contract").dance

local MODULES = { "keyboard.ui.keyboard_map", "keyboard.ui.typed_layout" }

--- The engines the window reads. A case changes the world they answer from.
local function engines(world)
	return {
		["tap_hold.engine.manager"] = {
			feature_enabled = function() return world.tap_holds end,
			key_catalog = function() return { { id = "left_alt" }, { id = "caps_lock" } } end,
			keys = function() return { left_alt = { tap_action = "backspace", hold_modifier = "ctrl+shift",
				tap_action_2 = "copy", hold_after_taps_1 = "caps_word" } } end,
			hold_options = function() return { { id = "nav", kind = "layer" }, { id = "ctrl", kind = "modifier" } } end,
			nav_layer = function() return { KeyA = "copy" } end,
			tap_dance_fields = function() return dance().fields end,
		},
		["gestures.engine.manager"] = {
			get_action_label = function(action) return "<" .. action .. ">" end,
			is_enabled = function() return world.gestures end,
			get_all_actions = function() return { swipe_3_up = "copy" } end,
			slot_label = function(slot) return "gesture " .. slot end,
		},
		["shortcuts.engine.key_combinations"] = {
			is_enabled = function() return world.pairs end,
			get_action = function(pair) return pair == "left_alt_then_caps_lock" and "caps_word" or "none" end,
			get_hold = function() return "none" end, chord_pair = function() return nil end, get_chord = function() end,
		},
		["shortcuts.engine.keyboard_shortcuts"] = {
			get_assignments = function() return { primary_g = "copy" } end,
			physical_slot_descriptor = function() end,
			physical_code = function(evdev) return world.codes[evdev] end,
		},
		["shortcuts.engine.script_chords"] = {
			slots = function() return { { id = "script_altgr_enter" }, { id = "script_altgr_backspace" } } end,
			get_action = function() return "copy" end,
			-- Enter leaves the pause; the other chord runs outside of it.
			slot_runs = function(slot, paused) return (slot == "script_altgr_enter") == paused end,
		},
		["shortcuts.engine.tap_keys"] = {
			keys = function() return { { id = "number_row_left", linux = 41 } } end, get_action = function() return "copy" end,
		},
		["shortcuts.engine.sequences"] = { list = function() return {} end },
		["shortcuts.engine.manager"] = { is_enabled = function() return world.shortcuts end },
		["layouts.engine.registry.emulation"] = { levels = function() end, status = function() return {} end },
		["layouts.adapters.keyboard_layout"] = {
			base_symbol = function(evdev) return world.symbols[evdev] end, layout_name = function() return "French" end,
		},
	}
end

--- The window manager and the two editors a row opens.
local function windows(world)
	local manager = {
		show = function(app)
			world.shown[#world.shown + 1] = app
			if world.refused then return false end
			world.epoch = world.epoch or 1
			return true
		end,
		current_epoch = function(app) return app == "keyboard_map" and world.epoch or nil end,
		eval_js = function(app, script)
			world.scripts[#world.scripts + 1] = { app = app, script = script }
			return true
		end,
	}
	return {
		["core.ui.ui.webview_manager"] = manager,
		["layouts.ui.layout_manager.bridge"] = { open_editor_window = function(given, opts)
			world.layer_editor = { given == manager, opts }
		end },
		["shortcuts.ui.sequences_editor"] = { open = function() world.sequences_opened = true end },
	}
end

--- Runs one case, then puts every module back.
--- @param run function (Map, world)
local function with_world(run)
	local world = { tap_holds = true, gestures = true, pairs = true, shortcuts = true, codes = { [41] = "Backquote" },
		symbols = {}, shown = {}, scripts = {}, lines = {} }
	local logger = helpers.make_logger_stub()
	for _, level in ipairs({ "success", "error" }) do
		logger[level] = function(_, format, ...) world.lines[#world.lines + 1] = string.format(format, ...) end
	end
	local doubles = { ["core.logger.engine.shim"] = logger, ["core.ui.ui.session_window"] = false }
	for _, group in ipairs({ engines(world), windows(world) }) do
		for name, double in pairs(group) do doubles[name] = double end
	end
	local names = {}
	for _, name in ipairs(MODULES) do names[#names + 1] = name end
	for name in pairs(doubles) do names[#names + 1] = name end
	local saved = {}
	for _, name in ipairs(names) do saved[name], package.loaded[name] = package.loaded[name], doubles[name] or nil end
	local ok, failure = xpcall(function() run(require("keyboard.ui.keyboard_map"), world) end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(failure, 0) end
end

--- The state last pushed to the page.
local function pushed(world)
	local last = world.scripts[#world.scripts]
	helpers.assert_eq(last.app, "keyboard_map")
	return Json.decode(last.script:match("^if%(window%.receiveKeyboardMap%)window%.receiveKeyboardMap%((.*)%)$"))
end

--- Whether the rows of a family run, in order.
local function running(snapshot, family)
	local found = {}
	for _, row in ipairs(snapshot.rows) do if row.family == family then found[#found + 1] = row.on end end
	return found
end

helpers.describe("my keyboard window (Linux)", function()
	helpers.it("opens under the bridge its page posts to, and tells it opened", function()
		with_world(function(Map, world)
			helpers.assert_eq(Map.bridge_name, require("core.ui.ui.webkit_host").APP_BRIDGES.keyboard_map)
			helpers.assert_eq(Map.open(), true)
			helpers.assert_eq(world.shown, { "keyboard_map" })
			helpers.assert_eq(world.lines, { "The keyboard map window opened." })
		end)
	end)

	helpers.it("tells the tray when the window could not open", function()
		with_world(function(Map, world)
			world.refused = true
			helpers.assert_eq(Map.open(), false)
		end)
	end)

	helpers.it("gives the page what runs each time it asks", function()
		with_world(function(Map, world)
			Map.open()
			helpers.assert_eq(#world.scripts, 0, "nothing is read before the page asks")
			local paused = false
			local state = { is_paused = function() return paused end }
			helpers.assert_eq(Map.on_message("ready", state, { epoch = 1 }), nil)
			local first = pushed(world)
			helpers.assert_eq({ first.os, first.paused, first.layout }, { "linux", false, "French" })
			helpers.assert_eq(running(first, "shortcut"), { true })
			paused = true
			Map.on_message({ action = "refresh" }, state, { epoch = 1 })
			helpers.assert_eq({ pushed(world).paused, running(pushed(world), "shortcut")[1] }, { true, false })
		end)
	end)

	helpers.it("draws the keyboard before the daemon gave its state", function()
		with_world(function(Map, world)
			Map.open()
			Map.on_message("ready", nil, { epoch = 1 })
			helpers.assert_eq(pushed(world).paused, false)
		end)
	end)

	helpers.it("opens the layer's editor and the sequences' from their rows", function()
		with_world(function(Map, world)
			Map.open()
			Map.on_message({ action = "edit", ref = { family = "layer" } }, {}, { epoch = 1 })
			helpers.assert_eq(world.layer_editor, { true, { nav = true } })
			helpers.assert_eq(world.sequences_opened, nil)
			Map.on_message({ action = "edit", ref = { family = "sequences" } }, {}, { epoch = 1 })
			helpers.assert_eq(world.sequences_opened, true)
		end)
	end)

	helpers.it("answers nothing once its window closed, nor before one opened", function()
		with_world(function(Map, world)
			helpers.assert_eq(Map.on_message("ready", {}, { epoch = 1 }), nil)
			for _, close in ipairs({ function() Map.on_window_closed(1) end, function() Map._reset() end }) do
				Map.open()
				Map.on_window_closed(2)
				Map.on_message("ready", {}, { epoch = 1 })
				helpers.assert_eq(#world.scripts, 1, "another page's close leaves this one")
				close()
				Map.on_message("ready", {}, { epoch = 1 })
				helpers.assert_eq(#world.scripts, 1)
				world.scripts = {}
			end
		end)
	end)
end)

helpers.describe("my keyboard rows (Linux)", function()
	local FAMILIES = { "tap_hold", "layer", "pair", "shortcut", "key", "gesture" }

	--- Which families of rows run, by family.
	local function live(Map, paused)
		local snapshot = Map.snapshot({ is_paused = function() return paused end })
		local found = {}
		for _, family in ipairs(FAMILIES) do found[family] = running(snapshot, family)[1] end
		return found, snapshot
	end

	for switch, families in pairs({ tap_holds = { "tap_hold", "layer" }, pairs = { "pair" }, shortcuts = { "shortcut", "key" },
		gestures = { "gesture" } }) do
		helpers.it("turns off only what the switch of " .. switch .. " runs", function()
			with_world(function(Map, world)
				local expected = {}
				for _, family in ipairs(FAMILIES) do expected[family] = true end
				helpers.assert_eq((live(Map, false)), expected)
				world[switch] = false
				for _, family in ipairs(families) do expected[family] = false end
				helpers.assert_eq((live(Map, false)), expected)
			end)
		end)
	end

	helpers.it("turns everything off during a pause, but the chord that ends it", function()
		with_world(function(Map)
			local found, paused = live(Map, true)
			for _, family in ipairs(FAMILIES) do helpers.assert_eq(found[family], false, family) end
			helpers.assert_eq(running(paused, "script"), { true, false })
			local _, active = live(Map, false)
			helpers.assert_eq(running(active, "script"), { false, true })
		end)
	end)

	helpers.it("names held modifiers as the keyboard does, and holds an action after taps", function()
		with_world(function(Map)
			local _, snapshot = live(Map, false)
			local names = require("platform.input.keycodes.key_names")
			helpers.assert_eq(snapshot.labels["hold:ctrl+shift"], names.combo_label("ctrl+shift", "linux", require("core.i18n.engine.i18n").get))
			local held = {}
			for _, row in ipairs(snapshot.rows) do if row.hold and row.taps then held[#held + 1] = row.action end end
			helpers.assert_eq(held, { "caps_word" })
		end)
	end)
end)

helpers.describe("the layout typing uses (Linux)", function()
	helpers.it("reads every key of a keyboard, and no button of a mouse", function()
		with_world(function(_, world)
			-- The first and the last code of a key; 256 is the first mouse button.
			world.codes = { [1] = "Escape", [255] = "Last", [256] = "Button" }
			world.symbols = { [1] = { text = "e" }, [2] = { text = "unknown key" }, [255] = { text = "^", dead = true }, [256] = { text = "b" } }
			local name, levels = require("keyboard.ui.typed_layout").now()
			helpers.assert_eq(name, "French")
			helpers.assert_eq(levels, { base = { Escape = "e", Last = { dead = "^" } } })
		end)
	end)
end)

helpers.describe("my keyboard window without the remap engine (Linux)", function()
	helpers.it("opens without the tap-holds when their engine never started", function()
		with_world(function(Map, world)
			local manager = package.loaded["tap_hold.engine.manager"]
			for name in pairs(manager) do manager[name] = function() error("tap-hold manager used before init()") end end
			manager.feature_enabled = function() return nil end
			Map.open()
			Map.on_message("ready", { is_paused = function() return false end }, { epoch = 1 })
			local found = pushed(world)
			helpers.assert_eq({ #running(found, "tap_hold"), #running(found, "pair"), #running(found, "chord") }, { 0, 0, 0 })
			helpers.assert_eq(running(found, "shortcut"), { true })
		end)
	end)
end)
