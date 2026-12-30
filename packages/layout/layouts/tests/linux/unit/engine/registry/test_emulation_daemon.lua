--- tests/unit/layouts/engine/registry/test_emulation_daemon.lua

--- ==============================================================================
--- MODULE: Layout Emulation, the daemon's collaborators
--- DESCRIPTION:
--- The wiring the daemon starts the emulation with, each platform module
--- replaced by a double with its own surface: which chord an emulated shortcut
--- becomes, when a text goes through the clipboard, where a layout is read, and
--- that a dry run presses nothing. The key registry is the shipped file.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_modules = require("tests.support.layouts.game_focus_world").with_modules
local Codes = require("platform.input.evdev_codes")

local MODULE = "layouts.engine.registry.emulation"
local COMBO = "gestures.engine.combo_emitter"

--- Runs a body over a fresh, unstarted module and doubles of the daemon's modules.
local function with_daemon(doubles, body)
	with_modules(doubles, function()
		package.loaded[MODULE] = nil
		local Emulation = require(MODULE)
		body(Emulation)
		Emulation._reset_for_test()
	end)
end

--- The doubles of the chord output, each press kept as « modifiers > key label ».
local function chord_output(pressed, answer, level_mods)
	return {
		[COMBO] = { KEYSYM_TO_CODE = require(COMBO).KEYSYM_TO_CODE, press_codes = function(mods, keys, label)
			helpers.assert_true(type(label) == "string" and label ~= "", "the output names itself")
			pressed[#pressed + 1] = table.concat(mods, "+") .. ">" .. table.concat(keys, "+")
			return answer.pressed
		end },
		["layouts.adapters.keyboard_layout"] = {
			shortcut_keycode = function(char, code) return code, level_mods and level_mods[char] or {} end,
			resolve = function(char) return { keycode = 1, char = char } end,
		},
	}
end

local function chord_cases()
	helpers.it("presses the US key of a character, else the physical key", function()
		local pressed, answer = {}, { pressed = true }
		with_daemon(chord_output(pressed, answer, { ["1"] = { 42 } }), function(M)
			local emit = M.production_deps({}).emit_shortcut
			for _, char in ipairs({ "z", "Z", ".", ",", "1", "é", "zz" }) do helpers.assert_eq(emit(char, 99, {}), true, char) end
			helpers.assert_eq(pressed, { ">44", ">44", ">52", ">51", "42>2", ">99", ">99" })
			helpers.assert_eq(emit("z", 99), true, "a press that names no modifier")
			answer.pressed = "maybe"
			helpers.assert_eq(emit("z", 99, {}), false, "only a confirmed press counts")
		end)
	end)

	helpers.it("keeps the modifiers of the hand in the chord, but AltGr", function()
		local pressed = {}
		with_daemon(chord_output(pressed, { pressed = true }), function(M)
			M.production_deps({}).emit_shortcut("z", 99, { ctrl = true, shift = true, alt = true, meta = true, altgr = true })
			M.production_deps({}).emit_shortcut("z", 99, { ctrl = false, alt = true })
			helpers.assert_eq(pressed, { table.concat({ Codes.KEY_LEFTCTRL, Codes.KEY_LEFTSHIFT, Codes.KEY_LEFTALT,
				Codes.KEY_LEFTMETA }, "+") .. ">44", Codes.KEY_LEFTALT .. ">44" })
		end)
	end)

	helpers.it("presses a source key under exactly the modifiers it names", function()
		local pressed, answer = {}, { pressed = true }
		with_daemon(chord_output(pressed, answer), function(M)
			local emit = M.production_deps({}).emit_key
			for _, id in ipairs({ "shift", "control", "alt", "alt_right", "meta" }) do
				helpers.assert_eq(emit("KeyA", { id }), true, id)
			end
			helpers.assert_eq(emit("KeyA", { "control", "shift" }), true)
			helpers.assert_eq(pressed, { "42>30", "29>30", "56>30", "100>30", "125>30", "29+42>30" })
			helpers.assert_eq(emit("KeyA", { "hyper" }), false)
			helpers.assert_eq(emit("NoSuchKey", {}), false)
			helpers.assert_eq(emit("WheelUp", {}), false, "the wheel has no key code")
			helpers.assert_eq(#pressed, 6, "an unknown name presses nothing")
			answer.pressed = nil
			helpers.assert_eq(emit("KeyA", {}), false)
		end)
	end)

	helpers.it("presses and types nothing in a dry run", function()
		local pressed, touched = {}, 0
		local function touch() touched = touched + 1; return { ok = true } end
		with_daemon(chord_output(pressed, { pressed = true }), function(M)
			local deps = M.production_deps({ dry_run = true, injector = { type_directly = touch, inject = touch } })
			helpers.assert_eq(deps.emit_shortcut("z", 99, {}), false)
			helpers.assert_eq(deps.emit_key("KeyA", {}), false)
			helpers.assert_eq(deps.type_text("a"), false)
			helpers.assert_eq(pressed, {})
			helpers.assert_eq(touched, 0)
		end)
	end)
end

local function text_cases()
	helpers.it("types with keys, and through the clipboard only a character no key types", function()
		local direct, pasted, sent = nil, nil, {}
		with_daemon({}, function(M)
			local type_text = M.production_deps({ injector = {
				type_directly = function() return direct end,
				inject = function(...) sent[#sent + 1] = { ... }; return pasted end,
			} }).type_text
			direct = { ok = true }
			helpers.assert_eq(type_text("a"), true)
			direct = { ok = false, error = "device_lost" }
			helpers.assert_eq(type_text("a"), false)
			direct = nil
			helpers.assert_eq(type_text("a"), false)
			helpers.assert_eq(#sent, 0, "a broken output is not retried through the clipboard")
			direct = { ok = false, error = "untypable" }
			for _, case in ipairs({ { { ok = true }, true }, { { ok = false }, false }, { nil, false } }) do
				pasted = case[1]
				helpers.assert_eq(type_text("★"), case[2])
			end
			local first = sent[1]
			helpers.assert_eq({ first[1], first[2], first[3], first[7] }, { 0, "★", false, true },
				"no character erased, no key ended, the clipboard asked for")
		end)
	end)

	helpers.it("logs a character that goes through the clipboard, and no other", function()
		local Logger = require("core.logger.engine.shim")
		local debug_line, logged = Logger.debug, 0
		Logger.debug = function() logged = logged + 1 end
		local called, failure = pcall(with_daemon, {}, function(M)
			local answer = { ok = true }
			local type_text = M.production_deps({ injector = { type_directly = function() return answer end,
				inject = function() return { ok = true } end } }).type_text
			logged = 0
			type_text("a")
			helpers.assert_eq(logged, 0)
			answer = { ok = false, error = "untypable" }
			type_text("★")
			helpers.assert_eq(logged, 1)
		end)
		Logger.debug = debug_line
		if not called then error(failure, 0) end
	end)

	helpers.it("runs only outside a pause, a game's own layout and game mode", function()
		local paused, passes, gaming = false, false, false
		with_daemon({ ["layouts.engine.game_keys_focus"] = { passes_through = function() return passes end,
			gaming = function() return gaming end } }, function(M)
			local is_active = M.production_deps({ is_paused = function() return paused end }).is_active
			helpers.assert_eq(is_active(), true)
			paused = true
			helpers.assert_eq(is_active(), false)
			paused, passes = false, true
			helpers.assert_eq(is_active(), false)
			passes, gaming = false, true
			helpers.assert_eq(is_active(), false)
		end)
	end)

	helpers.it("reads the lock, the clock, the session keys and the daemon's own ports", function()
		local locked
		local doubles = chord_output({}, {})
		doubles["layouts.adapters.xkb_capture"] = { caps_locked = function() return locked end }
		doubles["core.logger.engine.monotonic"] = { now_ms = function() return 77 end }
		with_daemon(doubles, function(M)
			local dispatch, typed = function() end, function() return "x" end
			local deps = M.production_deps({ dispatch_char = dispatch, typed_text = typed })
			helpers.assert_eq(deps.caps_locked(), false, "an unknown lock is off")
			locked = true
			helpers.assert_eq(deps.caps_locked(), true)
			helpers.assert_eq(deps.now_ms(), 77)
			helpers.assert_eq(deps.resolve_key("e").char, "e")
			helpers.assert_true(deps.dispatch_char == dispatch and deps.typed_text == typed)
		end)
	end)
end

--- A registry double whose every answer names where it was read.
local function registry(changes)
	local answers = { composer = { id = "mine" }, installed = {}, settings = { ergopti_family = "ergopti" } }
	for name, value in pairs(changes or {}) do answers[name] = value end
	return {
		composer_settings = function() return answers.composer end,
		snapshot = function() return { installed = answers.installed } end,
		read_local_copy = function(id) return "installed " .. id end,
		shipped_layout = function(id) return { text = "shipped " .. id, entry = { keycode_convention = "iso", family = "f" } } end,
		composer_emulation = function() return { "table" } end,
		composer_copy = function() return { text = "composed", convention = "ansi" } end,
		settings = function() return answers.settings, answers.settings == nil and "gone" or nil end,
	}
end

local function file_cases()
	helpers.it("reads a layout from its installed copy, the composer folder or the app", function()
		local function source(id, changes)
			local found
			with_daemon({ ["layouts.engine.registry.registry"] = registry(changes) }, function(M)
				found = M.production_deps({}).source(id)
			end)
			return found
		end
		helpers.assert_eq(source("ergopti"), { id = "ergopti", text = "shipped ergopti", convention = "iso", composer = false, family = "f" })
		helpers.assert_eq(source("mine"), { id = "mine", text = "composed", convention = "ansi", composer = true, emulation = { "table" } })
		helpers.assert_eq(source("ergopti", { installed = { ergopti = { keycode_convention = "ansi", family = "g" } } }),
			{ id = "ergopti", text = "installed ergopti", convention = "ansi", composer = false, family = "g" })
		helpers.assert_eq(source("mine", { composer = false }).text, "shipped mine", "no composer settings: no composed layout")
	end)

	helpers.it("names the Ergopti family, or why it cannot", function()
		with_daemon({ ["layouts.engine.registry.registry"] = registry() }, function(M)
			helpers.assert_eq(M.production_deps({}).ergopti_family(), "ergopti")
		end)
		local broken = registry()
		broken.settings = function() return nil, "gone" end
		with_daemon({ ["layouts.engine.registry.registry"] = broken }, function(M)
			local ok, err = pcall(M.production_deps({}).ergopti_family)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "the layout registry settings are unreadable: gone")
		end)
	end)

	helpers.it("reads an absent configuration as an empty one and refuses an unreadable one", function()
		local bytes, status, asked
		with_daemon({ ["core.text.engine.toml_codec.writer"] = { read_classified = function(path)
			asked = path
			return bytes, status, "denied"
		end } }, function(M)
			local read = M.production_deps({}).read_config
			status = "absent"
			helpers.assert_eq(read(), {})
			helpers.assert_eq(asked, require("settings.engine.paths").config("config.toml"))
			bytes, status = "[layout]\nergopti_base = true\n", "ok"
			helpers.assert_eq(read().layout.ergopti_base, true)
			bytes, status = nil, "error"
			local ok, err = pcall(read)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "config.toml is unreadable: denied")
		end)
	end)

	helpers.it("starts over these collaborators and answers whether the layout loaded", function()
		local text = '[layout]\nemulated_layout = "ergopti"\nergopti_base = "yes"\n'
		local reported = {}
		local ports = { is_paused = function() return false end, dispatch_char = function() end, typed_text = function() return "" end }
		with_daemon({ ["layouts.engine.registry.registry"] = registry(),
			["settings.engine.migration.outdated"] = setmetatable({ report = function(segments, detail, sink)
				reported[#reported + 1] = { table.concat(segments, "."), type(detail), type(sink) }
			end }, { __index = require("settings.engine.migration.outdated") }),
			["core.text.engine.toml_codec.writer"] = { read_classified = function() return text, "ok" end } }, function(M)
			helpers.assert_eq(M.start(ports), false, "the text is no keylayout")
			helpers.assert_eq(M.status().id, "ergopti")
			helpers.assert_eq(reported, { { "layout.ergopti_base", "string", "table" } })
			M._reset_for_test()
			text = ""
			helpers.assert_eq(M.start(ports), true, "nothing to emulate")
		end)
	end)

	helpers.it("decodes the shipped keycodes and physical keys", function()
		with_daemon({}, function(M)
			helpers.assert_eq(M.status(), { active = false, ergopti = false, number_row = false }, "nothing runs before the start")
			local deps = M.production_deps({})
			helpers.assert_eq(deps.registry().keys.KeyA.evdev, 30)
			helpers.assert_true(require("core.text.engine.json").is_null(deps.registry().keys.WheelUp.evdev),
				"a key without a code says so, apart from one whose code is missing")
			helpers.assert_eq(type(deps.keycodes()), "table")
			helpers.assert_eq(deps.shortcut_layouts().layouts.azerty.KeyQ, "a", "another layout's shortcuts")
		end)
	end)
end

helpers.describe("layout emulation: the chords the daemon presses", chord_cases)
helpers.describe("layout emulation: the texts and the state of the daemon", text_cases)
helpers.describe("layout emulation: the files the daemon reads", file_cases)
