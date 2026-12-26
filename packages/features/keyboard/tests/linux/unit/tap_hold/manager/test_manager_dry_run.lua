--- tests/unit/keyboard/tap_hold/manager/test_manager_dry_run.lua

--- ==============================================================================
--- MODULE: A Dry Run Of The Tap-Holds (Linux)
--- DESCRIPTION:
--- A dry run keeps the physical remaps and runs no catalogue action that
--- carries data: only keys the engine types itself, emitted keys, the script's
--- own actions and the one-shot Shift stay bound. It starts no clipboard
--- watcher either.
--- ==============================================================================

local helpers = require("tests.helpers")
local Config = require("tests.support.keyboard.tap_hold_fixture")

local DEFAULTS = require("core.fs.engine.paths").shared("tap_hold/data/defaults.toml")

local BINDINGS = { caps_lock = "open_chatgpt", tab = "caps_word", left_alt = "one_shot_shift",
	right_ctrl = "script_reload", left_ctrl = "paste", alt_gr = "enter" }

--- Starts a manager over those bindings on a Wayland or X11 session, and counts
--- the clipboard watchers it starts.
local function session(dry_run, wayland, body)
	local text = "[tap_hold]\nenabled = true\ninherit_defaults = true\n"
	for id, action in pairs(BINDINGS) do
		text = text .. "[tap_hold.keys." .. id .. "]\ntap_action = \"" .. action .. "\"\n"
	end
	local path = os.tmpname()
	Config.write(path, text)
	local saved = {}
	local function double(name, value)
		saved[name] = { package.loaded[name] }
		package.loaded[name] = value
	end
	local started, stopped = 0, 0
	double("core.ui.engine.display_server", { is_wayland = function() return wayland end })
	double("clipboard.adapters.wayland_selection_counter", {
		start = function() started = started + 1 end, stop = function() stopped = stopped + 1 end })
	helpers.load_module("keyboard.engine.layers.nav_layer")
	local manager = helpers.load_module("tap_hold.engine.manager")
	local hook = {}
	for _, name in ipairs({ "set_remapper", "key_text", "held_modifiers", "held_text_modifier_codes",
		"held_shortcut_modifier_codes" }) do
		hook[name] = function() end
	end
	local ok, why = pcall(function()
		assert(manager.init({ keyboard_hook = hook, execute_action = function() return true end,
			action_names = require("gestures.engine.manager").get_executable_action_names,
			on_text_injected = function() end, defaults_path = DEFAULTS, user_path = path,
			config_path = Config.config_path(path), dry_run = dry_run }))
		body(manager, function() return started, stopped end)
	end)
	manager._reset_for_test()
	for name, value in pairs(saved) do package.loaded[name] = value[1] end
	os.remove(path)
	os.remove(Config.config_path(path))
	if not ok then error(why, 0) end
end

local function cases()
	helpers.it("unbinds only what a dry run may not do", function()
		session(true, false, function(manager)
			local bound = {}
			for id in pairs(BINDINGS) do bound[id] = manager.get_tap_action(id) end
			helpers.assert_eq(bound, { caps_lock = "", tab = "caps_word", left_alt = "one_shot_shift",
				right_ctrl = "script_reload", left_ctrl = "paste", alt_gr = "enter" })
			helpers.assert_eq(manager.keys().caps_lock.tap_action, "open_chatgpt", "the settings keep the choice")
		end)
		session(false, false, function(manager)
			helpers.assert_eq(manager.get_tap_action("caps_lock"), "open_chatgpt")
		end)
	end)

	helpers.it("watches the Wayland selection only where a copy is checked", function()
		for _, case in ipairs({ { false, true, 1 }, { false, false, 0 }, { true, true, 0 } }) do
			session(case[1], case[2], function(manager, counts)
				helpers.assert_eq((counts()), case[3], tostring(case[1]) .. " " .. tostring(case[2]))
				manager._reset_for_test()
				local _, stopped = counts()
				helpers.assert_eq(stopped, 1)
			end)
		end
	end)
end

helpers.describe("tap-hold manager: a dry run (manager-dry-run)", cases)
