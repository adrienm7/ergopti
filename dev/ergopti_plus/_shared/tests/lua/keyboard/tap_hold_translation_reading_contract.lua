--- _shared/tests/lua/keyboard/tap_hold_translation_reading_contract.lua

--- ==============================================================================
--- MODULE: Shared Tap-Hold File Reading Contract
--- DESCRIPTION:
--- What tap_hold.engine.shared_file makes of the shared layout data, of a
--- tap_hold.toml and of config.toml: the layout it refuses, the macOS context,
--- the Karabiner model of a file and the leaves it cannot run, each named.
--- ==============================================================================

local SharedFile = require("tap_hold.engine.shared_file")
local Fixture = require("tests.lua.keyboard.tap_hold_translation_fixture")

local MOVED = "kept in config.toml since schema v22; this copy is not read"
local SPEC = "shared tap-hold file spec: "

local M = {}

--- The message a call raises.
local function refusal(helpers, fn)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, "the call is refused")
	return err
end

--- One broken layout per rule, with what the refusal says.
local function broken_layouts()
	local sections = "[layout] does not name the sections this reader writes"
	local cases = {
		{ sections, function(d) d.layout = nil end },
		{ sections, function(d) d.layout.file_name = "other.toml" end },
		{ sections, function(d) d.layout.tap_hold_section = "x" end },
		{ sections, function(d) d.layout.combos_section = "x" end },
		{ sections, function(d) d.layout.karabiner_section = "x" end },
		{ sections, function(d) d.layout.meta_section = "x" end },
		{ "[modifiers] needs an order", function(d) d.modifiers = nil end },
		{ "[modifiers] needs an order", function(d) d.modifiers.order = "ctrl" end },
		{ "[modifiers] needs an order", function(d) d.modifiers.order = {} end },
		{ "[modifiers] order needs distinct names", function(d) d.modifiers.order[2] = 4 end },
		{ "[modifiers] order needs distinct names", function(d) d.modifiers.order[2] = "" end },
		{ "[modifiers] order needs distinct names", function(d) d.modifiers.order[2] = "ctrl" end },
		{ "[modifiers] needs hs_names", function(d) d.modifiers.hs_names = nil end },
		{ "[modifiers] needs hs_hold_actions", function(d) d.modifiers.hs_hold_actions = "altgr" end },
		{ "[modifiers] hs_names.5 names no modifier", function(d) d.modifiers.hs_names = { [5] = "ctrl" } end },
		{ "[modifiers] hs_names.option names no modifier", function(d) d.modifiers.hs_names = { option = "meta" } end },
		{ "[thumb_positions] is missing", function(d) d.thumb_positions = nil end },
	}
	local mapping = "[thumb_positions] maps distinct key ids to distinct key ids"
	for _, positions in ipairs({ { [1] = "left_alt" }, { left_command = 3 }, { tab = "tab" },
		{ left_command = "left_alt", right_command = "left_alt" } }) do
		cases[#cases + 1] = { mapping, function(d) d.thumb_positions = positions end }
	end
	return cases
end

local function layout_cases(helpers)
	helpers.it("reads the order, the macOS names and the thumb positions", function()
		local spec = Fixture.spec()
		helpers.assert_eq(spec.order, { "ctrl", "shift", "alt", "alt_gr", "cmd" })
		helpers.assert_eq(spec.rank, { ctrl = 1, shift = 2, alt = 3, alt_gr = 4, cmd = 5 })
		helpers.assert_eq(spec.hs_names, Fixture.layout().modifiers.hs_names)
		helpers.assert_eq(spec.hs_hold_actions, { altgr = "alt_gr" })
		helpers.assert_eq(spec.thumb_positions, { left_command = "left_alt" })
		helpers.assert_eq(spec.tap_dance.max_count, 3)
		helpers.assert_eq(SharedFile.positional_key(spec, "left_command"), "left_alt")
		helpers.assert_eq(SharedFile.positional_key(spec, "tab"), "tab")
	end)

	helpers.it("refuses a layout that breaks a rule, and says which", function()
		helpers.assert_eq(refusal(helpers, function() SharedFile.parse_spec("x") end),
			SPEC .. "[layout] does not name the sections this reader writes")
		for index, case in ipairs(broken_layouts()) do
			local data = Fixture.layout()
			case[2](data)
			helpers.assert_eq(refusal(helpers, function() SharedFile.parse_spec(data) end), SPEC .. case[1], "case " .. index)
		end
	end)

	helpers.it("spells a hold modifier one way, or not at all", function()
		local spec = Fixture.spec()
		local aliases = { lctrl = "ctrl" }
		helpers.assert_eq(SharedFile.canonical_modifier(spec, "Cmd + Ctrl"), "ctrl+cmd")
		helpers.assert_eq(SharedFile.canonical_modifier(spec, "alt+alt_gr+shift"), "shift+alt+alt_gr")
		helpers.assert_eq(SharedFile.canonical_modifier(spec, "shift+shift"), "shift")
		for _, spelled in ipairs({ "ctrl+shift+alt_gr+alt+cmd", "ctrl+shift+cmd+alt+alt_gr" }) do
			helpers.assert_eq(SharedFile.canonical_modifier(spec, spelled), "ctrl+shift+alt+alt_gr+cmd")
		end
		helpers.assert_eq(SharedFile.canonical_modifier(spec, "LCtrl", aliases), "ctrl")
		helpers.assert_eq(SharedFile.canonical_modifier(spec, "lctrl"), nil)
		helpers.assert_eq(SharedFile.canonical_modifier(spec, "ctrl+"), nil)
		helpers.assert_eq(SharedFile.canonical_modifier(spec, ""), nil)
	end)
end

local function context_cases(helpers)
	helpers.it("maps the keys, pairs, holds and spellings of macOS", function()
		local context = Fixture.context()
		helpers.assert_eq(context.key_of_hs, { caps_lock = "caps_lock", left_command = "left_alt",
			left_control = "left_ctrl", escape = "escape" })
		helpers.assert_eq(context.hs_of_key, { caps_lock = "caps_lock", left_alt = "left_command",
			left_command = "left_command", left_ctrl = "left_control", escape = "escape" })
		helpers.assert_eq(context.pair_of_combo, { caps_and_control = "caps_lock_then_left_ctrl",
			command_and_caps = "left_alt_then_caps_lock" })
		helpers.assert_eq(context.combo_of_pair, { caps_lock_then_left_ctrl = "caps_and_control",
			left_alt_then_caps_lock = "command_and_caps" })
		helpers.assert_eq(context.hold_of_action, {
			nav = { field = "hold_layer", value = "nav" }, nav_twin = { field = "hold_layer", value = "nav" },
			ctrl = { field = "hold_modifier", value = "ctrl" }, ctrl_twin = { field = "hold_modifier", value = "ctrl" },
			hyper = { field = "hold_modifier", value = "shift+alt+cmd" },
			altgr = { field = "hold_modifier", value = "alt_gr" } })
		helpers.assert_eq(context.action_of_modifier, { ctrl = "ctrl", ["shift+alt+cmd"] = "hyper", alt_gr = "altgr" })
		helpers.assert_eq(context.action_of_layer, { nav = "nav" })
		helpers.assert_eq(context.shared_of_action, { mac_copy = "copy" })
		helpers.assert_eq(context.hs_of_action, { copy = "mac_copy" })
		helpers.assert_eq(context.aliases, { lctrl = "ctrl" })
		helpers.assert_true(context.catalogue_ids.tab and context.catalogue_ids.alt_gr)
		local bare = Fixture.data()
		bare.spellings = nil
		helpers.assert_eq(SharedFile.hs_context(Fixture.spec(), bare).hs_of_action, {})
	end)

	helpers.it("refuses data it cannot place, never guessing", function()
		local function refused(break_it)
			local data = Fixture.data()
			break_it(data)
			return refusal(helpers, function() SharedFile.hs_context(Fixture.spec(), data) end)
		end
		helpers.assert_contains(refusal(helpers, function() SharedFile.hs_context(Fixture.spec(), nil) end), "needs its data")
		helpers.assert_contains(refused(function(d) d.catalogue_ids = nil end), "needs every catalogue id")
		helpers.assert_eq(refused(function(d) d.catalogue_ids = { "caps_lock" } end),
			"[thumb_positions] places 'left_command' on 'left_alt', which is no catalogue key")
		helpers.assert_eq(refused(function(d) d.spellings = { one = "copy", two = "copy" } end),
			"two macOS actions are spelled 'copy' in the file")
		helpers.assert_eq(refused(function(d) d.tap_hold_keys[1].from = nil end),
			"macOS tap-hold key 'caps_lock' binds no key code")
		helpers.assert_eq(refused(function(d) d.tap_hold_keys[1].from = { key_code = 4 } end),
			"macOS tap-hold key 'caps_lock' binds no key code")
		local two = "macOS key combination 'caps_and_control' is not two simultaneous keys"
		helpers.assert_eq(refused(function(d) d.mod_combos[1].from = nil end), two)
		helpers.assert_eq(refused(function(d) table.remove(d.mod_combos[1].from.simultaneous) end), two)
		helpers.assert_eq(refused(function(d) d.mod_combos[1].from.simultaneous[2] = { key_code = "tab" } end),
			"macOS key combination 'caps_and_control' names key 'tab', which no catalogue key binds")
		helpers.assert_eq(refused(function(d) d.actions[3].modifiers = { "meta" } end),
			"macOS action 'ctrl' holds modifier 'meta', which the spec does not name")
	end)
end

--- The model and notes of one shared key entry.
local function read_key(entry)
	return SharedFile.key_binding(entry, Fixture.context(), "where")
end

local function key_cases(helpers)
	helpers.it("reads the tap, the delay and the fields it does not own", function()
		local model, notes = read_key({ tap_action = "copy", time_activation_seconds = 0.2, mine = "kept",
			tap = "stray", hold = "stray", timeout_ms = 9 })
		helpers.assert_eq(model, { tap = "mac_copy", timeout_ms = 200, mine = "kept" })
		helpers.assert_eq(notes, {})
		helpers.assert_eq(read_key({ tap_action = "" }), {})
		helpers.assert_eq(read_key({ tap_action = "enter" }), { tap = "enter" })
		local bad, why = read_key({ tap_action = 3 })
		helpers.assert_eq(bad, {})
		helpers.assert_eq(why, { { path = "where.tap_action", detail = "a tap is an action id" } })
	end)

	helpers.it("turns seconds into milliseconds, whole when they are", function()
		for _, case in ipairs({ { 0.35, 350 }, { 0.0015, 1.5 }, { 0.2999999999999, 300 }, { 0.2000001, 200.0001 },
			{ 0.1999999, 199.9999 }, { 1e-9, 1e-6 }, { "soon", "soon" } }) do
			local ms = read_key({ time_activation_seconds = case[1] }).timeout_ms
			if type(ms) == "number" then
				-- Only a delay closer than a millionth of a millisecond is taken for a whole one.
				helpers.assert_true(math.abs(ms - case[2]) < 1e-9 and (ms == 0) == (case[2] == 0),
					"delay " .. tostring(case[1]) .. " gave " .. ms)
			else
				helpers.assert_eq(ms, case[2])
			end
		end
		-- A hair from a whole millisecond is that millisecond, exactly.
		for _, seconds in ipairs({ 0.2999999999999, 0.3000000000001 }) do
			helpers.assert_true(read_key({ time_activation_seconds = seconds }).timeout_ms == 300, tostring(seconds))
		end
		-- Exactly a millionth of a millisecond from zero is not zero.
		local millionth = tonumber("9.9999999999999985549e-10")
		helpers.assert_true(read_key({ time_activation_seconds = millionth }).timeout_ms > 0)
	end)

	helpers.it("reads nothing of a key switched off but the fields it does not own", function()
		helpers.assert_eq(read_key({ enabled = false, tap_action = "copy", hold_modifier = "ctrl", mine = 1,
			tap_action_2 = "copy" }), { mine = 1 })
		helpers.assert_eq(read_key({ enabled = true, tap_action = "enter" }), { tap = "enter" })
	end)
end

local function hold_reading_cases(helpers)
	helpers.it("reads one hold: the macOS action, else the layer, else the modifier", function()
		local function held(entry) local model, notes = read_key(entry); return model.hold, notes end
		for _, entry in ipairs({ { hold_layer = "nav" }, { hold_modifier = "ctrl" }, { hold_modifier = "" },
			{ hold_action = "enter", hold_layer = "nav", hold_modifier = "ctrl" } }) do
			local model, notes = read_key(entry)
			helpers.assert_eq(notes, {})
			helpers.assert_eq({ model.hold_layer, model.hold_modifier, model.hold_action }, {},
				"the file's hold fields become the one hold of the model")
		end
		helpers.assert_eq(held({ hold_action = "copy", hold_layer = "nav", hold_modifier = "ctrl" }), "mac_copy")
		helpers.assert_eq(held({ hold_layer = "nav", hold_modifier = "ctrl" }), "nav")
		helpers.assert_eq(held({ hold_layer = "", hold_modifier = "lctrl" }), "ctrl")
		helpers.assert_eq(held({ hold_modifier = "Cmd+Alt+Shift" }), "hyper")
		helpers.assert_eq(held({ hold_modifier = "" }), nil)
		helpers.assert_eq(held({ hold_modifier = 4 }), nil)
		helpers.assert_eq(held({ hold_layer = 4 }), nil)
		for _, bad in ipairs({ "", 4 }) do
			local hold, notes = held({ hold_action = bad, hold_modifier = "ctrl" })
			helpers.assert_nil(hold)
			helpers.assert_eq(notes, { { path = "where.hold_action", detail = "a hold action is an action id" } })
		end
		local _, layer_notes = held({ hold_layer = "fn" })
		helpers.assert_eq(layer_notes, { { path = "where.hold_layer", detail = "macOS has no hold for layer 'fn'" } })
	end)

	helpers.it("tells a modifier no driver knows from one only another driver holds", function()
		for _, case in ipairs({ { "alt" }, { "Maj", "Maj" } }) do
			local model, notes = read_key({ hold_modifier = case[1] })
			helpers.assert_nil(model.hold)
			helpers.assert_eq(notes, { { path = "where.hold_modifier",
				detail = "macOS has no hold for '" .. case[1] .. "'; the key holds nothing", unknown_hold = case[2] } })
		end
	end)

	helpers.it("reads each tap-dance slot under its own name, and refuses the others", function()
		local model, notes = read_key({ tap_action_2 = "copy", tap_action_3 = "", hold_after_taps_1 = "ctrl",
			hold_after_taps_2 = "nav" })
		helpers.assert_eq(model, { tap_action_2 = "mac_copy", hold_after_taps_1 = "ctrl", hold_after_taps_2 = "nav" })
		helpers.assert_eq(notes, {})
		helpers.assert_eq(read_key({ hold_after_taps_1 = "copy" }), { hold_after_taps_1 = "mac_copy" })
		-- A tap slot is an action id, even one that names a modifier.
		helpers.assert_eq(read_key({ tap_action_2 = "alt" }), { tap_action_2 = "alt" })
		local none, unheld = read_key({ hold_after_taps_1 = "alt" })
		helpers.assert_eq(none, {})
		helpers.assert_eq(unheld, { { path = "where.hold_after_taps_1", detail = "macOS has no hold for 'alt'" } })
		local refused, why = read_key({ tap_action_4 = "copy" })
		helpers.assert_eq(refused, {})
		helpers.assert_eq(why, { { path = "where.tap_action_4", dance_limit = "tap_action_4",
			detail = "a tap dance counts at most 3 taps; this slot is refused" } })
		local typed, untyped = read_key({ tap_action_2 = 7 })
		helpers.assert_eq(typed, {})
		helpers.assert_eq(untyped, { { path = "where.tap_action_2", detail = "a tap-dance slot is an action id" } })
	end)
end

--- The model and notes of one decoded file.
local function read_file(document)
	return SharedFile.to_karabiner(document, Fixture.context(), Fixture.is_table)
end

--- The notes as "path detail" lines, sorted: their order follows the table's.
local function lines(notes)
	local out = {}
	for _, note in ipairs(notes) do out[#out + 1] = note.path .. " | " .. note.detail end
	table.sort(out)
	return out
end

local function file_cases(helpers)
	helpers.it("makes the Karabiner model of a file, keeping what it does not own", function()
		local karabiner, other = { runtime = "x" }, { kept = true }
		local model, notes = read_file({ karabiner = karabiner, other = other, tap_holds = { stray = 1 },
			tap_hold = { inherit_defaults = true, time_activation_seconds = 0.25, mine = "kept",
				timeout_ms = 1, config = 1, keys = { left_alt = { tap_action = "enter" }, alt_gr = { tap_action = "enter" },
					caps_lock = "scalar" } } })
		helpers.assert_eq(model, { karabiner = karabiner, other = other, tap_holds = { mine = "kept", timeout_ms = 250,
			config = { left_command = { tap = "enter" }, caps_lock = "scalar" } } })
		helpers.assert_true(model.karabiner == karabiner and model.other == other, "handed on by reference")
		helpers.assert_eq(notes, {})
	end)

	helpers.it("names each leaf of the file macOS does not read", function()
		local model, notes = read_file({ mod_combos = { enabled = true }, tap_hold = { enabled = true,
			sticky_timeout_ms = 1, lone_modifier_tap_max_ms = 2,
			keys = { ghost = {}, left_command = { tap_action = "copy" }, left_alt = { tap_action = "enter" } } } })
		helpers.assert_eq(model, { tap_holds = { config = { left_command = { tap = "enter" } } } })
		helpers.assert_eq(lines(notes), {
			"mod_combos | " .. MOVED,
			"tap_hold.enabled | " .. MOVED,
			"tap_hold.keys.ghost | no driver has this tap-hold key",
			"tap_hold.keys.left_command | the key at its place, 'left_alt', is read instead",
			"tap_hold.lone_modifier_tap_max_ms | " .. MOVED,
			"tap_hold.sticky_timeout_ms | " .. MOVED,
		})
		local _, alone = read_file({ tap_hold = { keys = { ghost = {} } } })
		helpers.assert_eq(lines(alone), { "tap_hold.keys.ghost | no driver has this tap-hold key" })
		local _, placed = read_file({ tap_hold = { keys = { left_command = {}, left_alt = {} } } })
		helpers.assert_eq(lines(placed), {
			"tap_hold.keys.left_command | the key at its place, 'left_alt', is read instead" })
		local _, where = read_file({ tap_hold = { keys = { caps_lock = { tap_action = 2 } } } })
		helpers.assert_eq(lines(where), { "tap_hold.keys.caps_lock.tap_action | a tap is an action id" })
		helpers.assert_eq(read_file({ tap_hold = {} }), { tap_holds = {} })
		helpers.assert_eq(read_file({ tap_hold = { enabled = true, timeout_ms = 1, config = 1, inherit_defaults = true,
			sticky_timeout_ms = 1, lone_modifier_tap_max_ms = 1, keys = {} } }), { tap_holds = { config = {} } })
		local thumb = read_file({ tap_hold = { keys = { left_command = { tap_action = "copy" } } } })
		helpers.assert_eq(thumb.tap_holds.config, { left_command = { tap = "mac_copy" } })
		local _, numbered = read_file({ tap_hold = { keys = { "scalar" } } })
		helpers.assert_eq(#numbered, 0, "an array of keys is not a table of keys")
	end)

	helpers.it("hands on a value of the wrong shape for the model to report", function()
		local section = { "array" }
		helpers.assert_eq(read_file({ tap_hold = section }).tap_holds, section)
		helpers.assert_eq(read_file({ tap_hold = "scalar" }).tap_holds, "scalar")
		helpers.assert_eq(read_file({ tap_hold = { keys = "scalar" } }).tap_holds, { config = "scalar" })
		helpers.assert_eq(read_file({}), {})
	end)
end

local function config_cases(helpers)
	local function read(document) return SharedFile.config_to_karabiner(document, Fixture.context(), Fixture.is_table) end

	helpers.it("takes from config.toml the master switch, the timings and the combinations", function()
		local part, notes = read({ category_enabled = { key_combinations = false, other = true },
			tap_holds = { enabled = true, sticky_timeout_ms = 5, lone_modifier_tap_max_ms = 6, foreign = 1 },
			mod_combos = { enabled = true, extra = "kept", config = {
				caps_lock_then_left_ctrl = { combo = "copy", tap = "copy", hold = "copy", note = "copy" },
				left_alt_then_caps_lock = "scalar", tab_then_caps_lock = { tap = "enter" } } } })
		helpers.assert_eq(part, { category_enabled = { key_combinations = false },
			tap_holds = { enabled = true, sticky_timeout_ms = 5, lone_modifier_tap_max_ms = 6 },
			mod_combos = { enabled = true, extra = "kept", config = {
				caps_and_control = { combo = "mac_copy", tap = "mac_copy", hold = "mac_copy", note = "copy" },
				command_and_caps = "scalar" } } })
		helpers.assert_eq(notes, {})
	end)

	helpers.it("leaves out what config.toml does not set", function()
		helpers.assert_eq(read({}), {})
		helpers.assert_eq(read({ category_enabled = {}, tap_holds = { foreign = 1 } }), {})
		helpers.assert_eq(read({ mod_combos = {} }), { mod_combos = {} })
	end)

	helpers.it("names a section of the wrong shape and a combination no driver has", function()
		local part, notes = read({ category_enabled = "x", tap_holds = { "a" },
			mod_combos = { config = { ghost_then_tab = {}, tab_then_ghost = {}, nonsense = {} } } })
		helpers.assert_eq(part, { mod_combos = { config = {} } })
		helpers.assert_eq(lines(notes), {
			"category_enabled | it must be a table; the neutral settings are used",
			"mod_combos.config.ghost_then_tab | no driver has this key combination",
			"mod_combos.config.nonsense | no driver has this key combination",
			"mod_combos.config.tab_then_ghost | no driver has this key combination",
			"tap_holds | it must be a table; the neutral settings are used",
		})
		local _, one = read({ tap_holds = { "a" } })
		helpers.assert_eq(lines(one), { "tap_holds | it must be a table; the neutral settings are used" })
		helpers.assert_eq(#one, 1)
		helpers.assert_eq(read({ mod_combos = "x" }), { mod_combos = "x" })
		helpers.assert_eq(read({ mod_combos = { config = "x" } }), { mod_combos = { config = "x" } })
	end)
end

--- Registers the contract in a driver suite.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("tap-hold file translation: reading (tap-hold-translation-reading)", function()
		layout_cases(helpers)
		context_cases(helpers)
		key_cases(helpers)
		hold_reading_cases(helpers)
		file_cases(helpers)
		config_cases(helpers)
	end)
end

return M
