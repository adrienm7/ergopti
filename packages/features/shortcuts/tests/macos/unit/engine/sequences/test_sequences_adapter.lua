--- tests/unit/shortcuts/engine/sequences/test_sequences_adapter.lua

--- ==============================================================================
--- MODULE: Double-tap and chord-sequence adapter (macOS)
--- DESCRIPTION:
--- Drives shortcuts/engine/sequences.lua as the keymap event taps do: a keyDown
--- with its keycode and flags, a flagsChanged edge for a modifier, over a real
--- config.toml in a temporary file. The action runs on a zero-delay timer, a
--- swallowed chord is replayed as a keystroke, a sequence's steps never reach
--- the application and an ordinary key is never claimed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")

local replace, put_back = World.replacements()
local config_path = nil
local saved_hs = {}

--- The English catalogue, the one the texts are checked in.
local EN = require("core.text.engine.json").decode(assert(io.open(
	helpers.driver_root() .. "/../_shared/core/i18n/data/locales/en.json", "rb")):read("*a"))

local function restore()
	local Sequences = package.loaded["shortcuts.engine.sequences"]
	if Sequences then Sequences.stop() end
	package.loaded["shortcuts.engine.sequences"] = nil
	put_back()
	for key, value in pairs(saved_hs) do hs.timer[key] = value end
	saved_hs = {}
	if config_path then os.remove(config_path) config_path = nil end
end

-- keycode -> what hs.keycodes.map names it under the test layout.
local MAP = { [8] = "c", [40] = "k", [1] = "s", [9] = "v", [7] = "x", [53] = "escape" }
local KEY_C, KEY_K, KEY_S, KEY_V, KEY_X = 8, 40, 1, 9, 7

--- Starts the adapter over a config.toml body, with a recording world.
local function fixture(body, world)
	restore()
	world = world or {}
	local seen = { executed = {}, pressed = {}, notices = {}, shown = {}, queue = {}, now = 1000, regenerated = 0 }
	config_path = World.config_file(body)
	replace("settings.engine.paths", { get = function() return config_path end })
	replace("core.i18n.engine.i18n", { get = function(name) return EN[name] or name end })
	replace("core.ui.ui.tooltip", {
		show = function(text) seen.shown[#seen.shown + 1] = text return true end,
		capture_cleanup = function() return function() seen.hidden = (seen.hidden or 0) + 1 end end,
	})
	replace("shortcuts.engine.keyboard_shortcuts", { get_assignments = function() return world.slots or {} end })
	-- The shortcuts start before the keyboard module is initialized at boot:
	-- asking it for the lone-tap window there logged an ERROR (hs-e2e boot).
	replace("keyboard.engine", {
		claims_tap = function(id) return (world.tap_actions or {})[id] ~= nil end,
		get_enabled = function() return true end,
		regenerate = function() seen.regenerated = seen.regenerated + 1 end,
		get_lone_modifier_tap_max_ms = function() error("asked the keyboard module before its init") end,
	})
	replace("keyboard.engine.capsword_reports", {
		running = function() return world.capsword ~= false end,
		action = function(action) seen.told = (seen.told or "") .. " action:" .. action end,
		key = function() seen.told = (seen.told or "") .. " key" end,
		chord = function(modifiers) seen.told = (seen.told or "") .. " chord:" .. table.concat(modifiers, "+") end,
	})
	replace("core.timing.engine.deferred_work", { after = function(delay, fn, label)
		assert(type(label) == "string" and label ~= "", "deferred work names its owner")
		seen.queue[#seen.queue + 1] = { at = seen.now + delay * 1000, fn = fn }
		return true
	end })
	saved_hs.absoluteTime = hs.timer.absoluteTime
	hs.timer.absoluteTime = function() return seen.now * 1000000 end
	local Sequences = require("shortcuts.engine.sequences")
	Sequences.start({
		execute = function(action, binding) seen.executed[#seen.executed + 1] = action .. "@" .. binding end,
		press = function(key, modifiers) seen.pressed[#seen.pressed + 1] = table.concat(modifiers, "+") .. "+" .. key end,
		notify = function(title, message) seen.notices[#seen.notices + 1] = title .. "|" .. message end,
		app = function() return world.app end,
		active = function() return world.active ~= false end,
		action_label = function(action) return "<" .. action .. ">" end,
	})
	function seen.advance(to) World.advance(seen, to) end
	--- Changes config.toml under the running adapter.
	function seen.rewrite(text)
		local file = assert(io.open(config_path, "wb"))
		file:write(text)
		file:close()
	end
	return Sequences, seen
end

--- A keyDown of the test layout.
local function down(Sequences, keycode, flags, is_repeat)
	local saved = hs.keycodes.map
	hs.keycodes.map = MAP
	local consumed = Sequences.on_key_down(keycode, flags or {}, is_repeat)
	hs.keycodes.map = saved
	return consumed
end

--- Presses left Shift then left Ctrl and lets both go, `between` run while both are down.
local function press_both(Sequences, seen, at, between)
	seen.advance(at)
	Sequences.on_flags_changed(56, { shift = true })
	seen.advance(at + 30)
	Sequences.on_flags_changed(59, { shift = true, ctrl = true })
	if between then between() end
	seen.advance(at + 90)
	Sequences.on_flags_changed(56, { ctrl = true })
	seen.advance(at + 110)
	Sequences.on_flags_changed(59, {})
end

--- A keyDown event of the test layout, as the keymap tap hands it.
local function event(Sequences, keycode, flags)
	local saved = hs.keycodes.map
	hs.keycodes.map = MAP
	local consumed = Sequences.on_event({ getFlags = function() return flags or {} end,
		getProperty = function() return 0 end }, keycode)
	hs.keycodes.map = saved
	return consumed
end

helpers.describe("shortcut sequences: macOS adapter: what CapsWord is told (capsword-sequences)", function()
	helpers.it("(capsword-sequences) the action, never the swallowed steps", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "ctrl_backspace"\n')
		helpers.assert_eq(event(Sequences, KEY_K, { cmd = true }), true)
		helpers.assert_eq(event(Sequences, KEY_S), true)
		helpers.assert_eq(seen.told, nil, "both keys were swallowed")
		seen.advance(1100)
		helpers.assert_eq(seen.executed[1], "ctrl_backspace@sequence__seq-primary_k-s")
		helpers.assert_eq(seen.told, " action:ctrl_backspace", "told before its action runs")
		restore()
	end)

	helpers.it("(capsword-sequences) the key it lets through once, and only the ones it had to decide", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "copy"\n')
		helpers.assert_eq(event(Sequences, KEY_K, { ctrl = true }), false, "Ctrl+K starts nothing")
		helpers.assert_eq(seen.told, " key")
		helpers.assert_eq(event(Sequences, KEY_C, { cmd = true }), false)
		helpers.assert_eq(seen.told, " key", "the watcher judges Cmd+C itself")
		local hs_map = hs.keycodes.map
		hs.keycodes.map = MAP
		helpers.assert_eq(Sequences.decides(KEY_K, { cmd = true }), true)
		helpers.assert_eq(Sequences.decides(KEY_C, { cmd = true }), false)
		hs.keycodes.map = hs_map
		restore()
	end)

	helpers.it("(capsword-sequences) nothing is told of a key while no CapsWord runs", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "copy"\n', { capsword = false })
		event(Sequences, KEY_K, { ctrl = true })
		helpers.assert_eq(seen.told, nil)
		restore()
	end)

	helpers.it("(capsword-sequences) a swallowed first press that is replayed", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-primary_c" = { action = "copy", swallow = true }\n')
		helpers.assert_eq(event(Sequences, KEY_C, { cmd = true }), true)
		seen.advance(5000)
		helpers.assert_eq(seen.pressed, { "cmd+c" })
		helpers.assert_eq(seen.told, " chord:cmd")
		restore()
	end)
end)

helpers.describe("shortcut sequences: macOS adapter: chords and sequences", function()
	helpers.it("(sequences-macos) reads the lone-tap window from config.toml, not from the keyboard module", function()
		local Sequences, seen = fixture('[tap_holds]\nlone_modifier_tap_max_ms = 100\n[shortcuts.sequences]\n"double-shift" = "select_line"\n')
		for _, at in ipairs({ 1000, 1200 }) do
			seen.advance(at)
			Sequences.on_flags_changed(56, { shift = true })
			seen.advance(at + 150)
			Sequences.on_flags_changed(56, {})
		end
		seen.advance(1500)
		helpers.assert_eq(seen.executed, {}, "a 150 ms press is past a 100 ms lone-tap window")
		restore()
	end)

	helpers.it("(sequences-macos) names a chord by its neutral slot and replays it as a keystroke", function()
		local Sequences = fixture("")
		helpers.assert_eq(Sequences.step_of(8, { cmd = true }, "c"), "primary_c")
		helpers.assert_eq(Sequences.step_of(8, { ctrl = true }, "c"), "secondary_c")
		helpers.assert_eq(Sequences.step_of(8, { cmd = true, alt = true }, "c"), "primary_alt_c")
		helpers.assert_eq(Sequences.step_of(49, { cmd = true }, "space"), "primary_space")
		helpers.assert_eq(Sequences.step_of(1, {}, "s"), "s")
		helpers.assert_eq(Sequences.step_of(53, {}, "escape"), "escape")
		helpers.assert_eq(Sequences.replay_of("primary_shift_c"), { modifiers = { "cmd", "shift" }, key = "c" })
		helpers.assert_eq(Sequences.replay_of("primary_alt_enter"), { modifiers = { "cmd", "alt" }, key = "return" })
		restore()
	end)

	helpers.it("(sequences-macos) Cmd+K then S runs the action and swallows both", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		helpers.assert_true(down(Sequences, KEY_K, { cmd = true }))
		seen.advance(1200)
		helpers.assert_true(down(Sequences, KEY_S))
		helpers.assert_eq(seen.executed, {}, "never inside the event tap")
		seen.advance(1201)
		helpers.assert_eq(seen.executed, { "select_line@sequence__seq-primary_k-s" })
		helpers.assert_true(not down(Sequences, KEY_S), "an ordinary S is typed")
		restore()
	end)

	helpers.it("(sequences-macos) the which-key tooltip shows after its delay and goes", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		down(Sequences, KEY_K, { cmd = true })
		seen.advance(1400)
		helpers.assert_eq(#seen.shown, 1)
		helpers.assert_true(seen.shown[1]:find("<select_line>", 1, true) ~= nil, seen.shown[1])
		down(Sequences, KEY_S)
		helpers.assert_eq(seen.hidden, 1)
		restore()
	end)
end)

helpers.describe("shortcut sequences: macOS adapter: cancelling and repeated chords", function()
	helpers.it("(sequences-macos) Escape cancels a waiting sequence", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		down(Sequences, KEY_K, { cmd = true })
		helpers.assert_true(down(Sequences, 53))
		helpers.assert_true(not down(Sequences, KEY_S))
		seen.advance(3000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(sequences-macos) Cmd+C twice runs the action and keeps the first copy", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-primary_c" = "select_line"\n')
		helpers.assert_true(not down(Sequences, KEY_C, { cmd = true }), "the first press copies")
		seen.advance(1200)
		helpers.assert_true(down(Sequences, KEY_C, { cmd = true }))
		seen.advance(1201)
		helpers.assert_eq(seen.executed, { "select_line@sequence__double-primary_c" })
		restore()
	end)

	helpers.it("(sequences-macos) a held Cmd+C that auto-repeats is no double tap", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-primary_c" = "select_line"\n')
		down(Sequences, KEY_C, { cmd = true })
		seen.advance(1100)
		helpers.assert_true(not down(Sequences, KEY_C, { cmd = true }, true))
		seen.advance(1150)
		helpers.assert_true(not down(Sequences, KEY_C, { cmd = true }))
		seen.advance(2000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(sequences-macos) a swallowed Cmd+C alone is replayed", function()
		local Sequences, seen = fixture(
			'[shortcuts.sequences]\n"double-primary_c" = { action = "select_line", swallow = true }\n')
		helpers.assert_true(down(Sequences, KEY_C, { cmd = true }))
		seen.advance(1400)
		helpers.assert_eq(seen.pressed, { "cmd+c" })
		restore()
	end)

	helpers.it("(sequences-macos) typing between the two presses is no double tap", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-primary_c" = "select_line"\n')
		down(Sequences, KEY_C, { cmd = true })
		helpers.assert_true(not down(Sequences, KEY_X))
		helpers.assert_true(not down(Sequences, KEY_C, { cmd = true }))
		seen.advance(2000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)
end)

helpers.describe("shortcut sequences: macOS adapter: two modifiers released together", function()
	helpers.it("(sequences-macos) an empty configuration opens the hotstring search when left Ctrl and left Shift are let go", function()
		local Sequences, seen = fixture("", { tap_actions = { left_shift = "copy" } })
		helpers.assert_eq(Sequences.release_pairs(), { { "left_ctrl", "left_shift" } }, "the Karabiner rules know the pair")
		press_both(Sequences, seen, 1000)
		seen.advance(1300)
		helpers.assert_eq(seen.executed, { "hotstring_palette@sequence__release-left_ctrl-left_shift" })
		restore()
	end)

	helpers.it("(sequences-macos) a letter or a click under left Ctrl and left Shift is a chord of its own", function()
		local Sequences, seen = fixture("")
		press_both(Sequences, seen, 1000, function() down(Sequences, KEY_S, { ctrl = true, shift = true }) end)
		press_both(Sequences, seen, 2000, function() Sequences.on_pointer() end)
		seen.advance(4000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(sequences-macos) both Shifts are told apart while one flag stays set", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\nrelease-left_shift-right_shift = "select_line"\n')
		for index, edge in ipairs({ { 56, { shift = true } }, { 60, { shift = true } }, { 56, { shift = true } }, { 60, {} } }) do
			seen.advance(1000 + 40 * index)
			Sequences.on_flags_changed(edge[1], edge[2])
		end
		seen.advance(2000)
		helpers.assert_eq(seen.executed, { "select_line@sequence__release-left_shift-right_shift" })
		restore()
	end)

	helpers.it("(sequences-macos) the Karabiner rules are built again when the pairs change, and only then", function()
		local Sequences, seen = fixture("")
		seen.advance(1100)
		helpers.assert_eq(seen.regenerated, 0, "the boot deploys them itself")
		Sequences.pairs_for_rules()
		Sequences.reload()
		seen.advance(1200)
		helpers.assert_eq(seen.regenerated, 0, "nothing changed")
		seen.rewrite('[shortcuts.sequences]\nrelease-left_ctrl-left_shift = "none"\n')
		Sequences.reload()
		seen.advance(1300)
		helpers.assert_eq(seen.regenerated, 1)
		helpers.assert_eq(Sequences.release_pairs(), {})
		restore()
	end)

	helpers.it("(sequences-macos) with Shortcuts off the rules give the two keys their taps back", function()
		local Sequences, seen = fixture("")
		helpers.assert_eq(#Sequences.pairs_for_rules(), 1)
		-- Applying another setting turns the switch off and on again at once.
		Sequences.set_feature(false)
		Sequences.set_feature(true)
		seen.advance(1100)
		helpers.assert_eq(seen.regenerated, 0, "nothing changed in the end")
		Sequences.set_feature(false)
		seen.advance(1200)
		helpers.assert_eq({ seen.regenerated, #Sequences.pairs_for_rules() }, { 1, 0 })
		Sequences.set_feature(true)
		seen.advance(1300)
		helpers.assert_eq({ seen.regenerated, #Sequences.pairs_for_rules() }, { 2, 1 })
		restore()
	end)
end)

helpers.describe("shortcut sequences: macOS adapter: modifiers tapped alone", function()
	helpers.it("(sequences-macos) Shift tapped alone twice runs its action", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-shift" = "select_line"\n')
		for _, at in ipairs({ 1000, 1200 }) do
			seen.advance(at)
			Sequences.on_flags_changed(56, { shift = true })
			seen.advance(at + 60)
			Sequences.on_flags_changed(56, {})
		end
		seen.advance(1300)
		helpers.assert_eq(seen.executed, { "select_line@sequence__double-shift" })
		restore()
	end)

	helpers.it("(sequences-macos) a capital typed under Shift is no Shift tap", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-shift" = "select_line"\n')
		for _, at in ipairs({ 1000, 1200 }) do
			seen.advance(at)
			Sequences.on_flags_changed(56, { shift = true })
			down(Sequences, KEY_S, { shift = true })
			seen.advance(at + 60)
			Sequences.on_flags_changed(56, {})
		end
		seen.advance(1500)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(sequences-macos) a Shift whose tap-hold types something is no Shift tap", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-shift" = "select_line"\n',
			{ tap_actions = { left_shift = "escape" } })
		for _, at in ipairs({ 1000, 1200 }) do
			seen.advance(at)
			Sequences.on_flags_changed(56, { shift = true })
			seen.advance(at + 60)
			Sequences.on_flags_changed(56, {})
		end
		seen.advance(1500)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)

	helpers.it("(sequences-macos) Left Shift copying between two Right Shift taps acts once", function()
		local Sequences, seen = fixture('[shortcuts.sequences]\n"double-shift" = "select_line"\n', { tap_actions = { left_shift = "copy" } })
		for index, code in ipairs({ 60, 56, 60 }) do
			local at = 1000 + 100 * index
			seen.advance(at)
			Sequences.on_flags_changed(code, { shift = true })
			seen.advance(at + 40)
			Sequences.on_flags_changed(code, {})
		end
		seen.advance(2000)
		helpers.assert_eq(seen.executed, {})
		restore()
	end)
end)

helpers.describe("shortcut sequences: macOS adapter: what lets a key through", function()
	helpers.it("(sequences-macos) a sequence excluded from an application lets its chord through", function()
		local Sequences = fixture(
			'[shortcuts.sequences]\n"seq-primary_k-s" = { action = "select_line", scope = "except", apps = ["com.apple.Terminal"] }\n',
			{ app = "com.apple.Terminal" })
		helpers.assert_true(not down(Sequences, KEY_K, { cmd = true }))
		restore()
	end)

	helpers.it("(sequences-macos) an ordinary key while nothing waits is never claimed", function()
		local Sequences = fixture('[shortcuts.sequences]\n"seq-primary_k-s" = "select_line"\n')
		helpers.assert_true(not down(Sequences, KEY_V, { cmd = true }))
		helpers.assert_true(not down(Sequences, KEY_S))
		restore()
	end)
end)

require("tests.lua.shortcuts.sequence_listing_adapter_contract")(helpers, fixture, restore)
