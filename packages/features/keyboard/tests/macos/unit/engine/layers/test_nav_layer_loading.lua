--- tests/unit/keyboard/engine/layers/test_nav_layer_loading.lua

--- ==============================================================================
--- MODULE: Navigation Layer Loading (macOS)
--- DESCRIPTION:
--- What a load says about the user's layers.toml: an absent file binds nothing,
--- a file that cannot be read or used is never taken for an absent one, and
--- each refused line is named by its layer, section and key.
---
--- COVERAGE:
--- 1. A read that fails, or is not acknowledged, on a shipped or user file.
--- 2. The folders a load needs, given or its own.
--- 3. The warnings, the outcome and the layer handed back.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.support.keyboard.nav_layer_world")

local PATHS, CONFIG = "core.fs.engine.paths", "settings.engine.paths"





-- ===============================
-- ===============================
-- ======= 1/ Failed reads =======
-- ===============================
-- ===============================

helpers.describe("Navigation layer reads", function()
	helpers.it("names a file it could not read, and why", function()
		local silent = "source read was not acknowledged"
		local cases = {
			{ { nil, "error", "disk fault" }, "disk fault" }, { { nil, "error" }, silent },
			{ { nil, "ok" }, silent }, { { 5, "ok" }, silent }, { { "text", "absent" }, silent },
			{ { "text", "error" }, silent },
		}
		for _, path in ipairs({ World.REGISTRY_PATH, World.VOCABULARY_PATH, World.USER_PATH }) do
			for _, case in ipairs(cases) do
				World.with(function(_, world, log)
					world.files[path] = case[1]
					local ok, err = pcall(world.load)
					helpers.assert_eq({ ok, err }, { false, "nav_layer: cannot read " .. path .. ": " .. case[2] })
					helpers.assert_eq(log.count("success"), 0)
				end)
			end
		end
	end)

	helpers.it("takes an absent user file for an empty layer, but no absent shipped file", function()
		World.with(function(_, world, log)
			helpers.assert_eq(world.load().bindings, {})
			helpers.assert_eq(world.user_opts.os, "macos")
			helpers.assert_eq(world.user_opts.config_dir, "/config")
			helpers.assert_nil(world.user_opts.read_file(World.USER_PATH))
			world.files[World.USER_PATH] = { "text", "ok" }
			helpers.assert_eq(world.user_opts.read_file(World.USER_PATH), "text")
			log.clear()
			world.files[World.REGISTRY_PATH] = nil
			local ok, err = pcall(world.load)
			helpers.assert_eq({ ok, err }, { false,
				"nav_layer: cannot read " .. World.REGISTRY_PATH .. ": source is absent" })
			helpers.assert_eq(log.count("start"), 0, "a broken shipped copy is no started load")
		end)
	end)

	helpers.it("needs its two folders, given or its own", function()
		World.with(function(layer)
			local saved = { package.loaded[PATHS], package.loaded[CONFIG] }
			package.loaded[PATHS] = { shared_root = function() return nil end }
			package.loaded[CONFIG] = { get_config_dir = function() return nil end }
			local function refusal(opts)
				local ok, err = pcall(function()
					local loaded = layer.load(opts)
					return loaded
				end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), "test_nav_layer_loading", "the message points at the caller")
				return tostring(err)
			end
			local messages = { refusal(nil), refusal({ config_dir = "/config" }), refusal({ shared_root = World.ROOT }) }
			package.loaded[PATHS] = { shared_root = function() return World.ROOT end }
			package.loaded[CONFIG] = { get_config_dir = function() return "/config" end }
			local own = layer.load()
			package.loaded[PATHS], package.loaded[CONFIG] = saved[1], saved[2]
			helpers.assert_contains(messages[1], "nav_layer: the _shared tree is unreachable")
			helpers.assert_contains(messages[2], "nav_layer: the _shared tree is unreachable")
			helpers.assert_contains(messages[3], "nav_layer: the configuration folder is unknown")
			helpers.assert_eq(own.bindings, {}, "its own folders serve a load without options")
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ The answer =======
-- =============================
-- =============================

helpers.describe("Navigation layer load answer", function()
	helpers.it("names each refused line, down to what the loader knows of it", function()
		World.with(function(_, world, log)
			world.bindings = { KeyA = { kind = "none" } }
			world.errors = {
				{ code = "unknown_action", layer = "nav", section = "all", key = "KeyB", detail = "format_disk" },
				{ code = "unknown_section", layer = "nav", section = "beos" }, { code = "no_layer", key = "KeyC" },
				{ code = "invalid_toml", detail = "line 3" },
			}
			world.load()
			helpers.assert_eq(log.text("warn"), table.concat({
				"/config/layers.toml: unknown_action (nav.all.KeyB) — format_disk.",
				"/config/layers.toml: unknown_section (nav.beos) — nil.",
				"/config/layers.toml: no_layer (KeyC) — nil.",
				"/config/layers.toml: invalid_toml (the whole file) — line 3.",
			}, "\n"))
		end)
	end)

	helpers.it("binds what is sound of a layer with errors, and nothing of a file refused whole", function()
		World.with(function(_, world, log)
			world.ok, world.bindings = false, { KeyA = { kind = "none" }, KeyB = { kind = "none" } }
			world.written = { KeyA = "none" }
			local loaded = world.load()
			helpers.assert_eq(loaded, { bindings = world.bindings, registry = world.registry, written = { KeyA = "none" },
				wheel = { vertical = {}, horizontal = {} } })
			helpers.assert_contains(log.text("start"), "'/config'")
			helpers.assert_contains(log.text("success"), "2 key(s) bound")
			helpers.assert_eq(log.lines[1].channel, "karabiner.nav_layer")
			log.clear()
			world.layers = {}
			local refused, observation = world.load()
			helpers.assert_eq(refused, { bindings = {}, registry = world.registry, written = {},
				wheel = { vertical = {}, horizontal = {} } })
			helpers.assert_nil(observation)
			helpers.assert_eq(log.count("success"), 0)
			helpers.assert_contains(log.text("error"), "'/config/layers.toml' could not be used as a whole")
		end)
	end)

	helpers.it("names the layers no macOS key enters, and binds none of their keys", function()
		World.with(function(_, world, log)
			world.layers, world.written = { gaming = { KeyA = { kind = "none" } } }, nil
			local loaded = world.load()
			helpers.assert_eq({ loaded.bindings, loaded.written }, { {}, {} })
			helpers.assert_eq(log.count("warn"), 1)
			helpers.assert_contains(log.text("warn"), "Layer 'gaming' in '/config/layers.toml'")
			helpers.assert_contains(log.text("warn"), "only 'nav' does")
			helpers.assert_contains(log.text("success"), "0 key(s) bound")
			log.clear()
			world.layers = { nav = {} }
			world.load()
			helpers.assert_eq(log.count("warn"), 0, "the navigation layer has its key")
		end)
	end)
end)





-- ============================
-- ============================
-- ======= 3/ The wheel =======
-- ============================
-- ============================

--- A registry with the four wheel directions and the keys they send.
local function wheel_registry()
	local function wheel(axis, direction) return { kind = "wheel", axis = axis, direction = direction } end
	return { keys = {
		Up = wheel("vertical", 1), Down = wheel("vertical", -1), Left = wheel("horizontal", -1), Odd = wheel("depth", 1),
		KeyA = { kind = "key", hs = 0 }, KeyB = { kind = "key", hs = 11 }, Bare = { kind = "key" },
		AudioVolumeUp = { kind = "key", hs = 72 }, AudioVolumeDown = { kind = "key", hs = 73 },
		AudioVolumeMute = { kind = "key", hs = 74 },
		Section = { kind = "key", hs = 10, macos_iso = { hs = 50 }, macos_ansi = "same" },
	} }
end

local function chord(key, ...) return { key = key, mods = { ... } } end
local function send(...) return { kind = "keystroke", chords = { ... } } end

helpers.describe("Navigation layer wheel slots", function()
	helpers.it("gives each direction the strokes Hammerspoon posts", function()
		World.with(function(layer, _, log)
			local cases = {
				{ { kind = "none" }, {} },
				{ { kind = "call", handler = "brightness_up" }, { { system = "BRIGHTNESS_UP" } } },
				{ { kind = "call", handler = "brightness_down" }, { { system = "BRIGHTNESS_DOWN" } } },
				{ send(chord("AudioVolumeUp"), chord("AudioVolumeDown"), chord("AudioVolumeMute")),
					{ { system = "SOUND_UP" }, { system = "SOUND_DOWN" }, { system = "MUTE" } } },
				{ send(chord("AudioVolumeUp", "shift")), { { mods = { "shift" }, keycode = 72 } } },
				{ send(chord("KeyA", "ctrl", "alt", "shift", "meta", "fn"), chord("KeyB")),
					{ { mods = { "ctrl", "alt", "shift", "cmd", "fn" }, keycode = 0 }, { mods = {}, keycode = 11 } } },
			}
			for _, case in ipairs(cases) do
				helpers.assert_eq(layer.wheel_slots({ Up = case[1], KeyA = send(chord("KeyB")) }, wheel_registry(), "ansi"),
					{ vertical = { [1] = { code = "Up", strokes = case[2] } }, horizontal = {} })
			end
			local none = { kind = "none" }
			local slots = layer.wheel_slots({ Up = none, Down = none, Left = none }, wheel_registry(), "ansi")
			helpers.assert_eq({ slots.vertical[1].code, slots.vertical[-1].code, slots.horizontal[-1].code },
				{ "Up", "Down", "Left" })
			helpers.assert_eq(log.count("warn"), 0)
		end)
	end)

	helpers.it("sends the key code of the layout form, its own unless one is given", function()
		World.with(function(layer)
			local Layout = require("layouts.engine.layout")
			local form, asked = Layout.keyboard_form, 0
			Layout.keyboard_form = function() asked = asked + 1; return "iso" end
			local function code(given)
				return layer.wheel_slots({ Up = send(chord("Section")), Down = send(chord("Section")) }, wheel_registry(),
					given).vertical[1].strokes[1].keycode
			end
			local codes = { code("ansi"), code("iso"), code(nil) }
			layer.wheel_slots({ KeyA = { kind = "none" }, Ghost = { kind = "none" } }, wheel_registry())
			Layout.keyboard_form = form
			helpers.assert_eq(codes, { 10, 50, 50 })
			helpers.assert_eq(asked, 1, "asked once, and only for a wheel binding")
			local ok, err = pcall(layer.wheel_slots, {}, wheel_registry(), "jis")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "wheel output requires the declared virtual keyboard convention")
		end)
	end)

	helpers.it("leaves out what a wheel turn cannot send, and says why", function()
		World.with(function(layer, _, log)
			local cases = {
				{ "Up", { kind = "repeat_count", count = 2 }, "a repeat_count resolution is no stroke a wheel turn can send" },
				{ "Up", { kind = "call", handler = "tap_escape_hold_option_shift" }, "a call resolution is no stroke" },
				{ "Down", send(chord("KeyA"), chord("Bare")), "Bare has no macOS keycode to send for Down" },
				{ "Left", send(chord("Ghost")), "Ghost has no macOS keycode to send for Left" },
				{ "Odd", { kind = "none" }, "nil" },
			}
			for _, case in ipairs(cases) do
				log.clear()
				helpers.assert_eq(layer.wheel_slots({ [case[1]] = case[2] }, wheel_registry(), "ansi"),
					{ vertical = {}, horizontal = {} })
				helpers.assert_contains(log.text("warn"), "The wheel binding " .. case[1] .. " is left out: " .. case[3])
			end
		end)
	end)
end)
