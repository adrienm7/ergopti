--- tests/unit/shortcuts/sequences/test_sequences_adapter.lua

--- ==============================================================================
--- MODULE: Double-tap and chord-sequence adapter (Linux)
--- DESCRIPTION:
--- Drives shortcuts/engine/sequences.lua as the keyboard hook does: what the
--- consumption callback reports for a key press, what the physical-key
--- callback reports for a modifier, over a real config.toml in a temporary
--- file. The action runs on the next loop tick, a swallowed chord is replayed
--- on uinput, a sequence's steps never reach the application and an ordinary
--- key is never claimed.
--- ==============================================================================

local helpers = require("tests.helpers")
local EvdevCodes = require("platform.input.evdev_codes")

local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()
local config_path = nil

--- The English catalogue, the one the notices are checked in.
local EN = require("core.text.engine.json").decode(assert(io.open(
	helpers.driver_root() .. "/../common/core/i18n/data/locales/en.json", "rb")):read("*a"))

local function restore()
	local Sequences = package.loaded["shortcuts.engine.sequences"]
	if Sequences then Sequences.stop() end
	package.loaded["shortcuts.engine.sequences"] = nil
	put_back()
	if config_path then os.remove(config_path) config_path = nil end
end

--- Starts the adapter over a config.toml body, with a recording world.
--- @param body string The config.toml text.
--- @param world table|nil { active = boolean, app = string, tap_actions = { key_id = tap } }.
--- @return table Sequences, table seen
local function fixture(body, world)
	-- A failed case never reached its restore(): start from a clean module.
	restore()
	world = world or {}
	local seen = { executed = {}, pressed = {}, notices = {}, queue = {}, now = 1000 }
	config_path = World.config_file(body)
	replace("settings.engine.paths", { config = function() return config_path end })
	replace("core.i18n.engine.i18n", { get = function(name) return EN[name] or name end })
	replace("core.logger.engine.monotonic", { now_ms = function() return seen.now end })
	replace("shortcuts.engine.keyboard_shortcuts", {
		get_assignments = function() return world.slots or {} end,
		collision_identity = function(key)
			local map = { [" "] = "space", ["."] = "period", [","] = "comma", ["\r"] = "enter" }
			return map[key] or key:lower()
		end,
	})
	replace("shortcuts.engine.caps_word_auto_off", {
		tell_action = function(action) seen.told = (seen.told or "") .. " action:" .. action end,
		tell_chord = function(modifiers) seen.told = (seen.told or "") .. " chord:" .. table.concat(modifiers, "+") end,
	})
	local tap_actions = world.tap_actions or {}
	replace("tap_hold.engine.manager", {
		is_initialized = function() return true end,
		is_active = function() return next(tap_actions) ~= nil end,
		lone_tap_max_ms = function() return 500 end,
		claims_tap = function(id) return tap_actions[id] ~= nil end,
		set_release_pairs = function(list, shortcuts_on) seen.release_pairs, seen.pairs_live = list, shortcuts_on() end,
	})
	local Sequences = require("shortcuts.engine.sequences")
	Sequences.start({
		defer = function(fn, delay) seen.queue[#seen.queue + 1] = { at = seen.now + (delay or 0), fn = fn } return true end,
		execute = function(action, binding) seen.executed[#seen.executed + 1] = action .. "@" .. binding end,
		press = function(combo) seen.pressed[#seen.pressed + 1] = combo return true end,
		notify = function(message, opts) seen.notices[#seen.notices + 1] = (opts and opts.title or "") .. "|" .. message end,
		app = function() return world.app end,
		active = function() return world.active ~= false end,
		enabled = function() return world.enabled ~= false end,
		action_label = function(action) return "<" .. action .. ">" end,
	})
	function seen.advance(to) World.advance(seen, to) end
	return Sequences, seen
end

--- What the hook's consumption callback reports for a press.
local function key(char, code, mods)
	return { key = char, char = char, code = code, physical = true, mods = mods or {} }
end

local KEY_C, KEY_K, KEY_S, KEY_V, KEY_X = 46, 37, 31, 47, 45

--- Presses left Shift then left Ctrl and lets both go, `between` run while both are down.
local function press_both(Sequences, seen, at, between)
	seen.advance(at)
	Sequences.on_physical(EvdevCodes.KEY_LEFTSHIFT, 1)
	seen.advance(at + 30)
	Sequences.on_physical(EvdevCodes.KEY_LEFTCTRL, 1)
	if between then between() end
	seen.advance(at + 90)
	Sequences.on_physical(EvdevCodes.KEY_LEFTSHIFT, 0)
	seen.advance(at + 110)
	Sequences.on_physical(EvdevCodes.KEY_LEFTCTRL, 0)
end

helpers.describe("shortcut sequences: Linux adapter: what CapsWord is told (capsword-sequences)", function()
	helpers.it("(capsword-sequences) the action, before it runs, never the swallowed steps", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "ctrl_backspace"\n')
		helpers.assert_eq(Sequences.on_key(key("k", KEY_K, { ctrl = true })), true)
		helpers.assert_eq(Sequences.on_key(key("s", KEY_S)), true)
		helpers.assert_eq(seen.told, nil, "both keys were swallowed")
		seen.advance(1100)
		helpers.assert_eq(seen.executed[1], "ctrl_backspace@sequence__seq-primary_k-s")
		helpers.assert_eq(seen.told, " action:ctrl_backspace")
		restore()
	end)

	helpers.it("(capsword-sequences) a swallowed first press that is replayed", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-primary_c" = { action = "copy", swallow = true }\n')
		helpers.assert_eq(Sequences.on_key(key("c", KEY_C, { ctrl = true })), true)
		seen.advance(5000)
		helpers.assert_eq(seen.pressed, { "ctrl+c" })
		helpers.assert_eq(seen.told, " chord:ctrl")
		restore()
	end)
end)

helpers.describe("shortcut sequences: Linux adapter: what the user is told", function()
	helpers.it("(sequences-linux) the which-key notice names the keys and the actions", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		Sequences.on_key(key("k", KEY_K, { ctrl = true }))
		seen.advance(1400)
		helpers.assert_eq(#seen.notices, 1)
		helpers.assert_true(seen.notices[1]:find("<select_line>", 1, true) ~= nil, seen.notices[1])
		helpers.assert_true(seen.notices[1]:find("K", 1, true) ~= nil, seen.notices[1])
		restore()
	end)

	helpers.it("(sequences-linux) an unknown second key is told by a notice when the user asked for one", function()
		local Sequences, seen = fixture('[shortcuts.sequence_settings]\nunknown_continuation = "report"\n'
			.. '[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		Sequences.on_key(key("k", KEY_K, { ctrl = true }))
		seen.advance(1100)
		Sequences.on_key(key("x", KEY_X))
		helpers.assert_eq(#seen.notices, 1)
		local title, message = seen.notices[1]:match("^(.-)|(.*)$")
		helpers.assert_eq(title, EN["menu.shortcuts.sequences"])
		helpers.assert_true(message:find("X", 1, true) ~= nil, message)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)
end)

helpers.describe("shortcut sequences: Linux adapter: chords and sequences", function()
	helpers.it("(sequences-linux) names a chord by its neutral slot and a bare key by its id", function()
		local Sequences = fixture("")
		helpers.assert_eq(Sequences.step_of(key("c", KEY_C, { ctrl = true })), "primary_c")
		helpers.assert_eq(Sequences.step_of(key("C", KEY_C, { ctrl = true, shift = true })), "primary_shift_c")
		helpers.assert_eq(Sequences.step_of(key(" ", 57, { meta = true })), "meta_space")
		helpers.assert_eq(Sequences.step_of(key("s", KEY_S)), "s")
		helpers.assert_eq(Sequences.step_of(key("\27", EvdevCodes.KEY_ESC)), "escape")
		helpers.assert_eq(Sequences.combo_of("primary_shift_c"), "ctrl+shift+c")
		helpers.assert_eq(Sequences.combo_of("meta_enter"), "super+Return")
		restore()
	end)

	helpers.it("(sequences-linux) Ctrl+K then S runs the action and swallows both", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		helpers.assert_true(Sequences.on_key(key("k", KEY_K, { ctrl = true })))
		seen.advance(1200)
		helpers.assert_true(Sequences.on_key(key("s", KEY_S)))
		helpers.assert_eq(seen.executed, {}, "never inside the hook's callback")
		seen.advance(1201)
		helpers.assert_eq(seen.executed, { "select_line@sequence__seq-primary_k-s" })
		helpers.assert_true(not Sequences.on_key(key("s", KEY_S)), "an ordinary S is typed")
		restore()
	end)

	helpers.it("(sequences-linux) Ctrl+C twice runs the action and keeps the first copy", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-primary_c" = "select_line"\n')
		helpers.assert_true(not Sequences.on_key(key("c", KEY_C, { ctrl = true })), "the first press copies")
		seen.advance(1200)
		helpers.assert_true(Sequences.on_key(key("c", KEY_C, { ctrl = true })))
		seen.advance(1201)
		helpers.assert_eq(seen.executed, { "select_line@sequence__double-primary_c" })
		restore()
	end)

	helpers.it("(sequences-linux) a swallowed Ctrl+C alone is replayed on uinput", function()
		local Sequences, seen = fixture(
			'[shortcuts.sequences]\n"double-primary_c" = { action = "select_line", swallow = true }\n')
		helpers.assert_true(Sequences.on_key(key("c", KEY_C, { ctrl = true })))
		seen.advance(1400)
		helpers.assert_eq(seen.pressed, { "ctrl+c" })
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(sequences-linux) typing between the two presses is no double tap", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-primary_c" = "select_line"\n')
		Sequences.on_key(key("c", KEY_C, { ctrl = true }))
		seen.advance(1100)
		helpers.assert_true(not Sequences.on_key(key("x", KEY_X)))
		seen.advance(1200)
		helpers.assert_true(not Sequences.on_key(key("c", KEY_C, { ctrl = true })))
		seen.advance(1500)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)
end)

helpers.describe("shortcut sequences: Linux adapter: an unknown second key", function()
	helpers.it("(sequences-linux) a second key no sequence knows is reported, once asked for, with the keys typed", function()
		-- X ends another sequence, so the adapter listens to it.
		local Sequences, seen = fixture(
			'[shortcuts.sequence_settings]\nunknown_continuation = "report"\n'
			.. '[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n"seq-primary_j-x" = "select_line"\n')
		Sequences.on_key(key("k", KEY_K, { ctrl = true }))
		seen.advance(1200)
		Sequences.on_key(key("x", KEY_X))
		seen.advance(1201)
		helpers.assert_eq(seen.executed, {})
		helpers.assert_eq(seen.notices, { EN["menu.shortcuts.sequences"] .. "|"
			.. (EN["shortcut_sequences.unknown"]:gsub("{keys}", "Ctrl + K, X")) })
		restore()
	end)
end)

helpers.describe("shortcut sequences: Linux adapter: two modifiers released together", function()
	helpers.it("(sequences-linux) an empty configuration opens the hotstring search when left Ctrl and left Shift are let go", function()
		local Sequences, seen = fixture("", { tap_actions = { left_shift = "copy", left_ctrl = "paste" } })
		helpers.assert_eq(seen.release_pairs, { { "left_ctrl", "left_shift" } }, "the tap-holds know the pair")
		press_both(Sequences, seen, 1000)
		seen.advance(1300)
		helpers.assert_eq(seen.executed, { "hotstring_palette@sequence__release-left_ctrl-left_shift" })
		restore()
		helpers.assert_eq(seen.release_pairs, {}, "stopped, the tap-holds tap again")
	end)

	helpers.it("(sequences-linux) a letter or a click under left Ctrl and left Shift is a chord of its own", function()
		local Sequences, seen = fixture("")
		press_both(Sequences, seen, 1000, function() Sequences.on_physical(KEY_S, 1) end)
		press_both(Sequences, seen, 2000, function() Sequences.on_pointer() end)
		press_both(Sequences, seen, 3000, function() Sequences.on_physical(EvdevCodes.KEY_RIGHTALT, 1) end)
		seen.advance(4000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(sequences-linux) with Shortcuts off the tap-holds keep the taps of the two keys", function()
		for _, enabled in ipairs({ true, false }) do
			local _, seen = fixture("", { enabled = enabled })
			helpers.assert_eq(seen.pairs_live, enabled)
			restore()
		end
	end)

	helpers.it("(sequences-linux) none switches the shipped release off", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\nrelease-left_ctrl-left_shift = "none"\n')
		helpers.assert_eq(Sequences.release_pairs(), {})
		press_both(Sequences, seen, 1000)
		seen.advance(2000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)
end)

helpers.describe("shortcut sequences: Linux adapter: modifiers tapped alone", function()
	helpers.it("(sequences-linux) Shift tapped alone twice runs its action", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-shift" = "select_line"\n')
		for _, at in ipairs({ 1000, 1200 }) do
			seen.advance(at)
			Sequences.on_physical(EvdevCodes.KEY_LEFTSHIFT, 1)
			seen.advance(at + 60)
			Sequences.on_physical(EvdevCodes.KEY_LEFTSHIFT, 0)
		end
		seen.advance(1300)
		helpers.assert_eq(seen.executed, { "select_line@sequence__double-shift" })
		restore()
	end)

	helpers.it("(sequences-linux) a capital typed under Shift is no Shift tap", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-shift" = "select_line"\n')
		for _, at in ipairs({ 1000, 1200 }) do
			seen.advance(at)
			Sequences.on_physical(EvdevCodes.KEY_LEFTSHIFT, 1)
			Sequences.on_physical(KEY_S, 1)
			Sequences.on_physical(KEY_S, 0)
			seen.advance(at + 60)
			Sequences.on_physical(EvdevCodes.KEY_LEFTSHIFT, 0)
		end
		seen.advance(1500)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(sequences-linux) a Shift whose tap-hold types something is no Shift tap", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-shift" = "select_line"\n',
			{ tap_actions = { left_shift = "one_shot_shift" } })
		for _, at in ipairs({ 1000, 1200 }) do
			seen.advance(at)
			Sequences.on_physical(EvdevCodes.KEY_LEFTSHIFT, 1)
			seen.advance(at + 60)
			Sequences.on_physical(EvdevCodes.KEY_LEFTSHIFT, 0)
		end
		seen.advance(1500)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(sequences-linux) Left Shift copying between two Right Shift taps acts once", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-shift" = "select_line"\n', { tap_actions = { left_shift = "copy" } })
		for index, code in ipairs({ EvdevCodes.KEY_RIGHTSHIFT, EvdevCodes.KEY_LEFTSHIFT, EvdevCodes.KEY_RIGHTSHIFT }) do
			local at = 1000 + 100 * index
			seen.advance(at)
			Sequences.on_physical(code, 1)
			seen.advance(at + 40)
			Sequences.on_physical(code, 0)
		end
		seen.advance(2000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)
end)

helpers.describe("shortcut sequences: Linux adapter: what lets a key through", function()
	helpers.it("(sequences-linux) a sequence scoped to another application lets its chord through", function()
		local Sequences, seen = fixture(
			'[shortcuts.sequences]\n"seq-primary_k-s" = { action = "select_line", scope = "only", apps = ["code"] }\n',
			{ app = "firefox" })
		helpers.assert_true(not Sequences.on_key(key("k", KEY_K, { ctrl = true })))
		seen.advance(2000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(sequences-linux) a pause or the shortcuts switch lets every key through", function()
		local Sequences = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n', { active = false })
		helpers.assert_true(not Sequences.on_key(key("k", KEY_K, { ctrl = true })))
		restore()
	end)

	helpers.it("(sequences-linux) an assigned keyboard slot keeps its chord", function()
		local Sequences = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n',
			{ slots = { primary_k = "open_downloads" } })
		helpers.assert_true(not Sequences.on_key(key("k", KEY_K, { ctrl = true })))
		restore()
	end)

	helpers.it("(sequences-linux) an ordinary key while nothing waits is never claimed", function()
		local Sequences = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		helpers.assert_true(not Sequences.on_key(key("v", KEY_V, { ctrl = true })))
		helpers.assert_true(not Sequences.on_key(key("s", KEY_S)))
		restore()
	end)

	helpers.it("(sequences-linux) a second start is refused", function()
		local Sequences = fixture("")
		helpers.assert_true(not pcall(Sequences.start, {}))
		restore()
	end)
end)

require("tests.lua.shortcuts.sequence_listing_adapter_contract")(helpers, fixture, restore)
