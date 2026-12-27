--- tests/unit/keyboard/engine/legacy_release/test_legacy_release_fixtures_rules.lua

--- ==============================================================================
--- MODULE: The Rules Each Older Release Deployed
--- DESCRIPTION:
--- An old block of karabiner.json is only removed when it is exactly what the
--- release that wrote it deployed from the same settings, so each replayed rule
--- is stated here in full, and each release by what sets it apart.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Releases = require("keyboard.engine.runtime.legacy_release_fixtures")
local World    = require("tests.unit.keyboard.engine.generator_build.world")

local FIRST = "v0.0.0-dev.1-v0.0.0-dev.44"
local LAST  = "v0.0.0-dev.75-v0.0.0-dev.107"

local KEYS = { World.key("left_command", "Command"), World.key("tab", "Tab key"), World.key("spacebar", "Space") }

--- What a release was given besides the settings.
--- @param fields table|nil Fields to change.
--- @return table context
local function context(fields)
	local files = World.files()
	local actions = World.actions()
	actions[#actions + 1] = { id = "typed", label = "Typed", karabiner_to = {}, logical_char = "é",
		karabiner_modifiers = {} }
	actions[#actions + 1] = { id = "typed_cmd", label = "Typed Cmd", karabiner_to = {}, logical_char = "c",
		karabiner_modifiers = { "left_command" } }
	actions[#actions + 1] = { id = "untyped", label = "Untyped", karabiner_to = { { key_code = "u" } }, logical_char = "" }
	local result = { available_actions = actions, tap_hold_keys = KEYS, non_canonical = {},
		mod_combos = { World.pair("Pair", "left_command", "tab") }, capsword = files["capsword.json"],
		layer_keys = files["legacy_layer_keys.json"], combos = files["combos.json"],
		physical_log_path = "/config/metrics/karabiner_kc.log", script_control_slots = {
			{ from_key = "return_or_enter", sentinel = "f13" }, { from_key = "escape", sentinel = "f15" } } }
	for field, value in pairs(fields or {}) do result[field] = value end
	return result
end

--- The rules a release deployed.
--- @param release string
--- @param keys table Key id -> binding.
--- @param slots table|nil The pair's binding.
--- @param fields table|nil See context().
--- @param symmetric boolean|nil
--- @return table rules
local function rules(release, keys, slots, fields, symmetric)
	return assert(Releases.build_normal_candidate(release, { tap_hold_config = keys, mod_combos_config = { Pair = slots } },
		symmetric == true, context(fields)))
end

--- The lines of the rules that start with a name.
--- @param from table Rules.
--- @param name string
--- @return table lines
local function named(from, name)
	local found = {}
	for _, line in ipairs(World.lines(from, true)) do
		if line:sub(1, #name) == name then found[#found + 1] = line end
	end
	return found
end

local BOUND = {
	left_command = { tap = "escape", hold = "cmd_shift", timeout_ms = 300 },
	tab = { tap = "copy" },
}
local SLOTS = { tap = "escape", hold = "open", combo = "open" }

helpers.describe("the whole graph of an older release", function()
	helpers.it("is what the first one deployed", function()
		World.expect(World.lines(rules(FIRST, BOUND, SLOTS), true), {
			"CapsWord",
			"  caps_lock if BARE capsword=1 -> BARE capsword=0",
			"  caps_lock [right_option!] -> BARE capsword=1",
			"Pair: Open [chord]",
			"  left_command+tab strict after:  -> run(open) | up: run(close)",
			"Pair (left_command→tab): Escape (tap) / Open (hold) [var-based]",
			"  tab [left_command! any?] if BARE @left_command=1 -> run(open) | alone: escape | up: run(close)",
			"Script control: physical rcmd + return_or_enter → f13",
			"  return_or_enter [any?] if BARE @right_command=1 -> f13",
			"Script control: physical rcmd + escape → f15",
			"  escape [any?] if BARE @right_command=1 -> f15",
			"Old layer",
			"  j -> left_arrow",
			"Remaps",
			"  z [left_option!] -> o",
			"Command: Escape (tap) / Cmd Shift (hold)",
			"  left_command [any?] -> BARE @left_command=1, log(left_command), left_shift+left_command | alone: escape | up: BARE @left_command=0, log(U:left_command)",
			"Tab key: Copy (tap) / Nothing (hold)",
			"  tab [any?] -> BARE @tab=1, log(tab), tab | alone: left_command+c | up: BARE @tab=0, log(U:tab)",
			"Space: passthrough (variable tracked)",
			"  spacebar [any?] -> BARE @spacebar=1, spacebar | up: BARE @spacebar=0",
		})
	end)

	helpers.it("is what the last one deployed", function()
		World.expect(World.lines(rules(LAST, BOUND, SLOTS), true), {
			"CapsWord",
			"  caps_lock if BARE capsword=1 -> BARE capsword=0",
			"  caps_lock [right_option!] -> BARE capsword=1",
			"Pair: Open [chord]",
			"  left_command+tab [left_command! any?] strict after:  -> run(open) | up: run(close)",
			"Pair (left_command→tab): Escape (tap) / Open (hold) [var-based]",
			"  tab [left_command! any?] if BARE @left_command=1 -> run(open) | alone: escape | up: run(close)",
			"Script control: physical rcmd + return_or_enter → f13",
			"  return_or_enter [any?] if BARE @right_command=1 -> left_control+left_shift+f13",
			"Script control: physical rcmd + escape → f15",
			"  escape [any?] if BARE @right_command=1 -> left_control+left_shift+f15",
			"Old layer",
			"  j -> left_arrow",
			"Remaps",
			"  z [left_option!] -> o",
			"Command: Escape (tap) / Cmd Shift (hold)",
			"  left_command [any?] -> BARE @left_command=1, log(left_command), left_shift+left_command | alone: escape | up: BARE @left_command=0, log(U:left_command) | tap=300",
			"Tab key: Copy (tap) / Nothing (hold)",
			"  tab [any?] -> BARE @tab=1, log(tab), tab | alone: left_command+c | up: BARE @tab=0, log(U:tab)",
			"Space: passthrough (variable tracked)",
			"  spacebar [any?] -> BARE @spacebar=1, spacebar | up: BARE @spacebar=0",
		})
	end)

	helpers.it("is refused for a release that never was", function()
		local built, err = Releases.build_normal_candidate("v9", {}, false, context())
		helpers.assert_nil(built)
		helpers.assert_eq(err, "unknown legacy release fixture: v9")
		helpers.assert_eq(select(2, Releases.build_normal_candidate(nil, {}, false, context())),
			"unknown legacy release fixture: nil")
	end)

	helpers.it("leaves what it was given as it was", function()
		local given = context()
		Releases.build_normal_candidate(LAST, { tap_hold_config = BOUND, mod_combos_config = { Pair = SLOTS } }, true, given)
		helpers.assert_true(helpers.deep_equal(given, context()))
	end)
end)

-- Release, whether a key's own delay was deployed, whether a chord consumed the
-- modifier keys it is made of, whether the log path was quoted for the shell.
local TRAITS = {
	{ FIRST, false, false, false }, { "v0.0.0-dev.45-v0.0.0-dev.64", false, false, false },
	{ "v0.0.0-dev.65", false, false, true }, { "v0.0.0-dev.66-v0.0.0-dev.68", false, false, true },
	{ "v0.0.0-dev.69-v0.0.0-dev.70", true, false, true }, { "v0.0.0-dev.71", true, false, true },
	{ "v0.0.0-dev.72-v0.0.0-dev.74", true, false, true }, { LAST, true, true, true },
}

helpers.describe("what sets each release apart", function()
	for _, traits in ipairs(TRAITS) do
		helpers.it(traits[1], function()
			local built = rules(traits[1], BOUND, SLOTS, { physical_log_path = "/O'Neil/kc.log" })
			local key = built[#built - 2].manipulators[1]
			helpers.assert_eq(key.parameters ~= nil, traits[2], "a key's own delay")
			helpers.assert_eq(named(built, "Pair: ")[1]:find("[left_command! any?]", 1, true) ~= nil, traits[3], "a chord")
			helpers.assert_eq(key.to[2].shell_command, traits[4]
				and "echo 'left_command' >> '/O'\\''Neil/kc.log'" or "echo 'left_command' >> '/O'Neil/kc.log'")
			helpers.assert_eq(key.to_after_key_up[2].shell_command, traits[4]
				and "echo 'U:left_command' >> '/O'\\''Neil/kc.log'" or "echo 'U:left_command' >> '/O'Neil/kc.log'")
		end)
	end
end)

helpers.describe("a tap-hold key of an older release", function()
	-- name, the binding of Space, the rule.
	for _, case in ipairs({
		{ "types itself with neither", {}, {
			"Space: passthrough (variable tracked)",
			"  spacebar [any?] -> BARE @spacebar=1, spacebar | up: BARE @spacebar=0",
		} },
		{ "types itself on release under a hold alone", { hold = "open" }, {
			"Space: Nothing (tap) / Open (hold)",
			"  spacebar [any?] -> BARE @spacebar=1, log(spacebar), run(open) | alone: spacebar | up: BARE @spacebar=0, log(U:spacebar), run(close)",
		} },
		{ "holds itself under a tap alone", { tap = "open" }, {
			"Space: Open (tap) / Nothing (hold)",
			"  spacebar [any?] -> BARE @spacebar=1, log(spacebar), spacebar | alone: run(open) | up: BARE @spacebar=0, log(U:spacebar)",
		} },
		{ "needs no release when both are one", { tap = "tab", hold = "tab" }, {
			"Space: Tab (tap) / Tab (hold)",
			"  spacebar [any?] -> BARE @spacebar=1, log(spacebar), tab | up: BARE @spacebar=0, log(U:spacebar)",
		} },
		{ "is typed by the letter of the layout", { tap = "typed", hold = "typed_cmd" }, {
			"Space: Typed (tap) / Typed Cmd (hold)",
			"  spacebar [any?] -> BARE @spacebar=1, log(spacebar), left_command+__ergopti_release_layout_key__c | alone: __ergopti_release_layout_key__é | up: BARE @spacebar=0, log(U:spacebar)",
		} },
		{ "takes no letter from an empty one", { tap = "untyped", hold = "shift" }, {
			"Space: Untyped (tap) / Shift (hold)",
			"  spacebar [any?] -> BARE @spacebar=1, log(spacebar), left_shift | alone: u | up: BARE @spacebar=0, log(U:spacebar)",
		} },
		{ "names the empty action for one that is gone", { tap = "escape", hold = "gone" }, {
			"Space: Escape (tap) / Nothing (hold)",
			"  spacebar [any?] -> BARE @spacebar=1, log(spacebar), spacebar | alone: escape | up: BARE @spacebar=0, log(U:spacebar)",
		} },
		{ "does nothing for an action that is gone", { tap = "gone", hold = "gone" }, {
			"Space: passthrough (variable tracked)",
			"  spacebar [any?] -> BARE @spacebar=1, spacebar | up: BARE @spacebar=0",
		} },
		{ "takes a delay written as a text", { tap = "escape", hold = "shift", timeout_ms = "250" }, {
			"Space: Escape (tap) / Shift (hold)",
			"  spacebar [any?] -> BARE @spacebar=1, log(spacebar), left_shift | alone: escape | up: BARE @spacebar=0, log(U:spacebar) | tap=250",
		} },
		{ "takes no delay of nothing", { tap = "escape", hold = "shift", timeout_ms = 0 }, {
			"Space: Escape (tap) / Shift (hold)",
			"  spacebar [any?] -> BARE @spacebar=1, log(spacebar), left_shift | alone: escape | up: BARE @spacebar=0, log(U:spacebar)",
		} },
		{ "takes the shortest delay", { tap = "escape", hold = "shift", timeout_ms = 1 }, {
			"Space: Escape (tap) / Shift (hold)",
			"  spacebar [any?] -> BARE @spacebar=1, log(spacebar), left_shift | alone: escape | up: BARE @spacebar=0, log(U:spacebar) | tap=1",
		} },
	}) do
		helpers.it(case[1], function()
			World.expect(named(rules(LAST, { spacebar = case[2] }), "Space: "), case[3])
		end)
	end
end)

helpers.describe("a pair of an older release", function()
	-- name, the pair's slots, the binding of its first key, the rules.
	for _, case in ipairs({
		{ "has no rule with nothing", {}, {}, {} },
		{ "runs a tap alone at once", { tap = "escape" }, {}, {
			"Pair (left_command→tab): Escape (tap) / Nothing (hold) [var-based]",
			"  tab [any?] if BARE @left_command=1 -> escape",
		} },
		{ "runs a hold alone, undone at the release", { hold = "open" }, {}, {
			"Pair (left_command→tab): Nothing (tap) / Open (hold) [var-based]",
			"  tab [any?] if BARE @left_command=1 -> run(open) | up: run(close)",
		} },
		{ "runs a hold alone that needs no undoing", { hold = "shift" }, {}, {
			"Pair (left_command→tab): Nothing (tap) / Shift (hold) [var-based]",
			"  tab [any?] if BARE @left_command=1 -> left_shift",
		} },
		{ "waits for nothing when both are one", { tap = "tab", hold = "tab" }, {}, {
			"Pair (left_command→tab): Tab (tap) / Tab (hold) [var-based]",
			"  tab [any?] if BARE @left_command=1 -> tab",
		} },
		{ "tells a tap from a hold that needs no undoing", { tap = "escape", hold = "shift" }, {}, {
			"Pair (left_command→tab): Escape (tap) / Shift (hold) [var-based]",
			"  tab [any?] if BARE @left_command=1 -> left_shift | alone: escape",
		} },
		{ "keeps the condition its tap has", { tap = "guarded" }, {}, {
			"Pair (left_command→tab): Guarded (tap) / Nothing (hold) [var-based]",
			"  tab [any?] if BARE @left_command=1 & not BARE capsword=1 -> g",
		} },
		{ "consumes the modifier its first key holds", { tap = "escape" }, { hold = "altgr" }, {
			"Pair (left_command→tab): Escape (tap) / Nothing (hold) [var-based]",
			"  tab [right_option! any?] if BARE @left_command=1 -> escape",
		} },
		{ "leaves fn alone, which counted for no modifier", { tap = "escape" }, { hold = "fn" }, {
			"Pair (left_command→tab): Escape (tap) / Nothing (hold) [var-based]",
			"  tab [any?] if BARE @left_command=1 -> escape",
		} },
		{ "does nothing for actions that are gone", { tap = "gone", hold = "gone", combo = "gone" }, {}, {} },
	}) do
		helpers.it(case[1], function()
			World.expect(named(rules(LAST, { left_command = case[3] }, case[2]), "Pair"), case[4])
		end)
	end

	helpers.it("had a name for nothing in a catalogue without it", function()
		local built = rules(LAST, {}, { tap = "escape" },
			{ available_actions = { { id = "escape", label = "Escape", karabiner_to = { { key_code = "escape" } } } } })
		helpers.assert_contains(named(built, "Pair (")[1], "Escape (tap) / none (hold)")
	end)

	helpers.it("was left to Hammerspoon when hidden, and needs two keys", function()
		local hidden = World.pair("Pair", "left_command", "tab")
		hidden.menu_hidden = true
		for _, pair in ipairs({ hidden, { id = "Pair", label = "Pair" }, { id = "Pair", label = "Pair", from = {} },
			{ id = "Pair", label = "Pair", from = { simultaneous = {} } },
			{ id = "Pair", label = "Pair", from = { simultaneous = { {}, { key_code = "a" } } } },
			{ id = "Pair", label = "Pair", from = { simultaneous = { { key_code = "a" } } } },
			{ id = "Pair", label = "Pair", from = { simultaneous = { [2] = { key_code = "a" } } } } }) do
			World.expect(named(rules(LAST, {}, SLOTS, { mod_combos = { pair } }), "Pair"), {})
		end
	end)

	helpers.it("gives its chord to the first half when the halves are one", function()
		local second = { non_canonical = { Pair = true } }
		helpers.assert_eq(#named(rules(LAST, {}, SLOTS, second, true), "Pair: "), 0)
		helpers.assert_eq(#named(rules(LAST, {}, SLOTS, second, true), "Pair ("), 1)
		helpers.assert_eq(#named(rules(LAST, {}, SLOTS, second, false), "Pair: "), 1)
		helpers.assert_eq(#named(rules(LAST, {}, SLOTS, nil, true), "Pair: "), 1)
	end)
end)

--- The raw `from` of the pair's chord.
--- @param release string
--- @param from table Its declared one.
--- @param symmetric boolean
--- @return table from
local function chord_from(release, from, symmetric)
	local built = rules(release, {}, { combo = "tab" }, { mod_combos = { { id = "Pair", label = "Pair", from = from } } }, symmetric)
	return built[2].manipulators[1].from
end

helpers.describe("the keys of a chord of an older release", function()
	local keys = { { key_code = "left_command" }, { key_code = "tab" } }
	local any = { optional = { "any" }, mandatory = { "left_command" } }
	local ordered = { key_down_order = "strict", key_up_when = "all" }

	-- name, release, declared options and modifiers, symmetric, expected options and modifiers.
	for _, case in ipairs({
		{ "were deployed as declared at first", FIRST, ordered, { optional = { "fn" } }, false, ordered, { optional = { "fn" } } },
		{ "lost their order alone in a symmetric pair", FIRST, ordered, { optional = { "fn" } }, true,
			{ key_up_when = "all" }, { optional = { "fn" } } },
		{ "lost their options when the order was all", FIRST, { key_down_order = "strict" }, nil, true, nil, nil },
		{ "had no options to lose", FIRST, nil, nil, true, nil, nil },
		{ "then consumed the modifier key among them", LAST, ordered, nil, false, ordered, any },
		{ "without their order in a symmetric pair", LAST, ordered, nil, true, { key_up_when = "all" }, any },
		{ "without options when the order was all", LAST, { key_down_order = "strict" }, nil, true, nil, any },
		{ "with no options to lose", LAST, nil, nil, true, nil, any },
		{ "with the modifiers the pair required", LAST, nil, { mandatory = { "left_shift" }, optional = { "fn" } }, false, nil,
			{ mandatory = { "left_shift" }, optional = { "any" } } },
		{ "with both keys' own when it required none", LAST, nil, { optional = { "fn" } }, false, nil, any },
	}) do
		helpers.it(case[1], function()
			local built = chord_from(case[2], { simultaneous = keys, simultaneous_options = case[3], modifiers = case[4] }, case[5])
			helpers.assert_true(helpers.deep_equal(built,
				{ simultaneous = keys, simultaneous_options = case[6], modifiers = case[7] }), helpers.inspect(built))
		end)
	end

	helpers.it("consume every modifier key but fn, and none for plain keys", function()
		for _, side in ipairs({ "left", "right" }) do
			for _, name in ipairs({ "option", "command", "control", "shift" }) do
				local key = side .. "_" .. name
				helpers.assert_true(helpers.deep_equal(chord_from(LAST, { simultaneous = { { key_code = "a" }, { key_code = key } } },
					false).modifiers, { optional = { "any" }, mandatory = { key } }), key)
			end
		end
		for _, key in ipairs({ "fn", "caps_lock", "b" }) do
			helpers.assert_true(helpers.deep_equal(chord_from(LAST, { simultaneous = { { key_code = "a" }, { key_code = key } } },
				false).modifiers, { optional = { "any" } }), key)
		end
		helpers.assert_true(helpers.deep_equal(chord_from(LAST, { simultaneous = { { key_code = "a" }, { key_code = "b" } },
			modifiers = {} }, false).modifiers, { optional = { "any" } }))
	end)
end)
