--- tests/unit/keyboard/engine/keyboard_menus/test_keyboard_map_window.lua

--- ==============================================================================
--- MODULE: My Keyboard, Each Switch
--- DESCRIPTION:
--- « My keyboard » shows every hold, pair, shortcut and gesture the engines
--- hold: each feature's switch and the pause turn its own rows off, a pair is
--- shown once, the names come from their owners, and the window opens the editor
--- of what the user clicks.
--- ==============================================================================

local helpers = require("tests.helpers")

local MAP = "keyboard.ui.keyboard_map"
local OWNED = { MAP, "keyboard.engine", "gestures.engine", "keyboard.ui.typed_layout", "keyboard.engine.keyboard_map",
	"shortcuts.engine.keyboard_shortcuts", "shortcuts.engine.script_control", "shortcuts.engine.tap_keys",
	"shortcuts.engine.sequences", "core.ui.ui.session_window", "core.ui.ui.window_toggle",
	"shortcuts.ui.sequences_editor", "core.i18n.engine.i18n" }

--- One combination of two keys pressed together.
local function combo(id, first, second, extra)
	local found = { id = id, from = { simultaneous = { { key_code = first }, { key_code = second } } } }
	for name, value in pairs(extra or {}) do found[name] = value end
	return found
end

-- What each switch answers unless a case says otherwise.
local SWITCHES = { tap_holds = true, combinations = true, chords = true, symmetric = false, shortcuts = true,
	gestures = true, paused = false }

--- The remap engine: two tap-hold keys and the pairs of a case.
local function remap_engine(set)
	return {
		AVAILABLE_ACTIONS = { { id = "hold_nav", label = "Navigation", hold_layer = "nav" },
			{ id = "hold_ctrl", label = "Ctrl held" } },
		TAP_HOLD_KEYS = { { id = "caps_lock" }, { id = "space" } },
		MOD_COMBOS = set.combos or {},
		NON_CANONICAL_COMBOS = { ["second first"] = true },
		get_tap_holds_enabled = function() return set.tap_holds end,
		get_key_combinations_enabled = function() return set.combinations end,
		get_mod_combos_enabled = function() return set.chords end,
		get_combo_symmetric = function() return set.symmetric end,
		get_tap_action = function(id) return id == "caps_lock" and "backspace" or "none" end,
		get_hold_action = function(id) return id == "caps_lock" and "hold_nav" or "hold_ctrl" end,
		get_dance_slot = function(id, field) return id == "space" and field == "tap_action_2" and "copy" or "none" end,
		get_nav_layer = function() return { KeyA = "left" } end,
		get_combo_tap_action = function(id) return "tap of " .. id end,
		get_combo_hold_action = function(id) return id == "first second" and "hold_nav" or "hold of " .. id end,
		get_combo_combo_action = function(id) return "chord of " .. id end,
	}
end

--- Installs every owner the window reads.
local function install(set)
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end }
	package.loaded["keyboard.engine"] = remap_engine(set)
	package.loaded["gestures.engine"] = {
		get_action_label = function(action) return "label of " .. action end,
		is_enabled = function() return set.gestures end,
		get_all_actions = function() return { swipe_3_up = "copy" } end,
	}
	package.loaded["keyboard.ui.typed_layout"] = { now = function() return "Ergopti", { base = { KeyQ = "b" } } end }
	package.loaded["shortcuts.engine.keyboard_shortcuts"] = {
		is_started = function() return set.shortcuts end,
		get_assignments = function() return { primary_g = "copy" } end,
		physical_slot_descriptor = function() return nil end,
		physical_code = function(keycode) return "Code" .. keycode end,
	}
	package.loaded["shortcuts.engine.script_control"] = {
		is_paused = function() return set.paused end,
		get_shortcut_actions = function() return { script_altgr_enter = "pause" } end,
		slots = function() return { { id = "script_altgr_enter" } } end,
		slot_runs = function(id, paused) return id == "script_altgr_enter" and paused == set.paused end,
	}
	package.loaded["shortcuts.engine.tap_keys"] = {
		keys = function() return { { id = "number_row_left", hs = { 50, 10 } } } end,
		get_action = function(id) return id == "number_row_left" and "copy" or nil end,
	}
	package.loaded["shortcuts.engine.sequences"] = { list = function()
		return { { id = "double-shift", kind = "taps", count = 2, steps = { { modifiers = { "shift" } } },
			action = "caps_word", scope = "all", apps = {}, enabled = true, refused = false } }
	end }
	package.loaded["core.ui.ui.session_window"] = { new = function(spec)
		set.spec = spec
		return {
			open = function(_, create) set.created = create() return "opened" end,
			view = function() return "the view" end,
			dismiss = function() return "dismissed" end,
		}
	end }
end

--- Runs one case.
--- @param overrides table|nil Switches, and `combos` for the pairs.
--- @param body function body(map, set)
local function with_map(overrides, body)
	local set = {}
	for name, value in pairs(SWITCHES) do set[name] = value end
	for name, value in pairs(overrides or {}) do set[name] = value end
	return helpers.with_fresh_modules(OWNED, function()
		install(set)
		return body(require(MAP), set)
	end)
end

--- The rows of one snapshot, as « family keys: what » with « off » when off.
--- @return string[] rows, table snapshot
local function rows_of(overrides, family)
	local snapshot = with_map(overrides, function(map) return map.snapshot() end)
	local rows = {}
	for _, row in ipairs(snapshot.rows) do
		if family == nil or row.family == family then
			rows[#rows + 1] = row.family .. " " .. table.concat(row.keys or { "" }, "+") .. (row.taps and " x" .. row.taps or "")
				.. (row.hold and " held" or "") .. ": " .. (row.opens or row.action or row.binding) .. (row.on and "" or " off")
		end
	end
	return rows, snapshot
end





-- ===========================
-- ===========================
-- ======= 1/ The Rows =======
-- ===========================
-- ===========================

helpers.describe("my keyboard: the rows and their switches", function()
	local COMBOS = { combo("first second", "tab", "fn") }
	local ALL = {
		"tap_hold caps_lock: backspace", "tap_hold caps_lock held: nav", "tap_hold space held: hold_ctrl",
		"tap_hold space x2: copy", "layer KeyA: left",
		"pair tab+fn: tap of first second", "pair tab+fn held: nav", "chord tab+fn: chord of first second",
		"shortcut char:g: copy", "script alt_gr+enter: pause", "key Code50: copy", "taps  x2: caps_word",
		"gesture : copy",
	}

	--- ALL with the rows whose family `off` names turned off.
	local function expect(off)
		local rows = {}
		for index, row in ipairs(ALL) do rows[index] = row .. (off[row:match("^%a+[_%a]*")] and " off" or "") end
		return rows
	end

	helpers.it("everything on: one row for each setting, in order", function()
		local rows, snapshot = rows_of({ combos = COMBOS })
		helpers.assert_eq(rows, ALL)
		helpers.assert_eq({ snapshot.os, snapshot.paused, snapshot.layout, snapshot.levels },
			{ "macos", false, "Ergopti", { base = { KeyQ = "b" } } })
	end)

	helpers.it("each switch turns its own rows off", function()
		local cases = {
			tap_holds = { tap_hold = true, layer = true }, combinations = { pair = true, chord = true },
			shortcuts = { shortcut = true, key = true }, gestures = { gesture = true },
		}
		for switch, off in pairs(cases) do
			for _, answer in ipairs({ false, "yes" }) do
				helpers.assert_eq((rows_of({ combos = COMBOS, [switch] = answer })), expect(off), switch)
			end
		end
	end)

	helpers.it("a pause turns off all but the chords that leave it and the listed sequences", function()
		local rows, snapshot = rows_of({ combos = COMBOS, paused = true })
		helpers.assert_eq(rows, expect({ tap_hold = true, layer = true, pair = true, chord = true, shortcut = true,
			key = true, gesture = true }))
		helpers.assert_eq(snapshot.paused, true)
	end)

	helpers.it("the names are the remap engine's, else the gestures' and the translations", function()
		local _, snapshot = rows_of({ combos = COMBOS })
		helpers.assert_eq({ snapshot.labels.hold_ctrl, snapshot.labels.copy }, { "Ctrl held", "label of copy" })
		helpers.assert_eq(snapshot.rows[#snapshot.rows].where, "<gesture.slots.swipe_3_up>")
	end)

	helpers.it("held modifiers are named as this Mac names them", function()
		with_map(nil, function(map)
			local Shared = require("keyboard.engine.keyboard_map")
			local new, name = Shared.new, nil
			Shared.new = function(opts)
				name = opts.hold_label("ctrl+shift")
				return new(opts)
			end
			map.snapshot()
			local get = package.loaded["core.i18n.engine.i18n"].get
			helpers.assert_eq(name, require("platform.input.keycodes.key_names").combo_label("ctrl+shift", "macos", get))
		end)
	end)
end)

helpers.describe("my keyboard: the pairs of keys", function()
	local BOTH = { combo("first second", "tab", "fn"), combo("second first", "fn", "tab") }

	helpers.it("a chord both orders share is shown once, on the order that owns it", function()
		helpers.assert_eq((rows_of({ combos = BOTH, symmetric = true }, "chord")), { "chord tab+fn: chord of first second" })
		for _, answer in ipairs({ false, "yes" }) do
			helpers.assert_eq((rows_of({ combos = BOTH, symmetric = answer }, "chord")),
				{ "chord tab+fn: chord of first second", "chord fn+tab: chord of second first" })
		end
		helpers.assert_eq(#rows_of({ combos = BOTH, symmetric = true }, "pair"), 4, "each order keeps its tap and hold")
	end)

	helpers.it("with the chords switched off only the taps and holds are shown", function()
		for _, answer in ipairs({ false, "yes" }) do
			helpers.assert_eq(rows_of({ combos = BOTH, chords = answer }, "chord"), {})
			helpers.assert_eq(#rows_of({ combos = BOTH, chords = answer }, "pair"), 4)
		end
	end)

	helpers.it("a hidden pair, or a combination that is no pair of keys, has no row", function()
		local rows = rows_of({ combos = {
			combo("hidden", "tab", "fn", { menu_hidden = true }),
			{ id = "one key", from = "tab" },
			{ id = "no list", from = { key_code = "tab" } },
			{ id = "a name", from = { simultaneous = "tab" } },
			{ id = "nothing", from = { simultaneous = {} } },
			{ id = "alone", from = { simultaneous = { { key_code = "tab" } } } },
			{ id = "without first", from = { simultaneous = { [2] = { key_code = "tab" } } } },
			combo("last", "a", "b"),
		} }, "pair")
		helpers.assert_eq(rows, { "pair a+b: tap of last", "pair a+b held: hold of last" })
	end)
end)





-- =============================
-- =============================
-- ======= 2/ The Window =======
-- =============================
-- =============================

helpers.describe("my keyboard: the window", function()
	helpers.it("is the shared page, opened, read and closed through its owner", function()
		with_map(nil, function(map, set)
			helpers.assert_eq(set.spec, { app_id = "keyboard_map", bridge = "keyboard_map_bridge", name = "keyboard map",
				receive = "receiveKeyboardMap" })
			helpers.assert_eq({ map.open(), map.window(), map.close() }, { "opened", "the view", "dismissed" })
		end)
	end)

	helpers.it("shows the settings of the moment, and opens the editor of the clicked row", function()
		with_map(nil, function(map, set)
			local opened = {}
			package.loaded["core.ui.ui.window_toggle"] = { press = function(name) opened[#opened + 1] = name end }
			package.loaded["shortcuts.ui.sequences_editor"] = { open = function() opened[#opened + 1] = "sequences" end }
			map.open()
			local session = set.created.session
			helpers.assert_eq(session:handle("ready").rows[1].on, true)
			set.tap_holds = false
			helpers.assert_eq(session:handle({ action = "refresh" }).rows[1].on, false)
			session:handle({ action = "edit", ref = { family = "layer" } })
			helpers.assert_eq(opened, { "studio_nav" })
			session:handle({ action = "edit", ref = { family = "sequences" } })
			helpers.assert_eq(opened, { "studio_nav", "sequences" })
		end)
	end)
end)
