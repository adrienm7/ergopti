--- tests/unit/keyboard/engine/generator_build/test_generator_build_chords.lua

--- ==============================================================================
--- MODULE: What Two Keys Pressed Together Do
--- DESCRIPTION:
--- The chord of a pair takes the press of both keys, so it must also leave the
--- key pressed first as held as that key's own rule would have: these cases
--- state the whole rule for each kind of first key and each kind of action.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

--- The chord rules of one pair.
--- @param case table { keys = first and second key, bindings, slots, options, symmetric, from }.
--- @return table lines
local function chord_rules(case)
	local first, second = case.keys[1], case.keys[2]
	local pair = World.pair("Pair", first, second, case.options)
	for field, value in pairs(case.from or {}) do pair.from[field] = value end
	return World.rules_named({
		keys = { World.key(first, "First"), World.key(second, "Second") }, pairs = { pair },
		state = World.state({ tap_hold_config = case.bindings or {}, mod_combos_config = { Pair = case.slots },
			combo_symmetric = case.symmetric == true }),
	}, "Pair: ")
end

local COMMAND_TAB = { "left_command", "tab" }
local TAB_COMMAND = { "tab", "left_command" }

local CASES = {
	{ name = "a first key that holds a layer keeps it on; the action's key repeats",
		keys = COMMAND_TAB, bindings = { left_command = { hold = "layer" } }, slots = { combo = "escape" }, lines = {
			"Pair: Escape [chord]",
			"  left_command+tab [any?] strict after: @left_command=0, layer_active=0 -> @left_command=1, layer_active=1, escape | together=100",
		} },
	{ name = "a first modifier key stays the modifier it holds after a plain key",
		keys = COMMAND_TAB, bindings = { left_command = { hold = "shift" } }, slots = { combo = "escape" }, lines = {
			"Pair: Escape [chord]",
			"  left_command+tab [any?] strict/all after: @left_command=0 -> @left_command=1, escape, left_shift | together=100",
		} },
	{ name = "a first modifier key without a rule stays itself",
		keys = COMMAND_TAB, slots = { combo = "escape" }, lines = {
			"Pair: Escape [chord]",
			"  left_command+tab [any?] strict/all after: @left_command=0 -> @left_command=1, escape, left_command | together=100",
		} },
	{ name = "a modifier action stays held in the place of the first key's own",
		keys = COMMAND_TAB, bindings = { left_command = { hold = "altgr" } }, slots = { combo = "shift" }, lines = {
			"Pair: Shift [chord]",
			"  left_command+tab [any?] strict after: @left_command=0 -> @left_command=1, left_shift | together=100",
		} },
	{ name = "what the first key holds besides a key stays on",
		keys = COMMAND_TAB, bindings = { left_command = { hold = "layer_cmd" } }, slots = { combo = "shift" }, lines = {
			"Pair: Shift [chord]",
			"  left_command+tab [any?] strict after: @left_command=0, layer_active=0 -> @left_command=1, layer_active=1, left_shift | together=100",
		} },
	{ name = "a plain action after an ordinary first key repeats",
		keys = TAB_COMMAND, bindings = { tab = { hold = "cmd" } }, slots = { combo = "escape" }, lines = {
			"Pair: Escape [chord]",
			"  tab+left_command [any?] strict after: @tab=0 -> @tab=1, escape | together=100",
		} },
	{ name = "an action that keeps no key down leaves the first key's held",
		keys = TAB_COMMAND, bindings = { tab = { hold = "cmd" } }, slots = { combo = "open" }, lines = {
			"Pair: Open [chord]",
			"  tab+left_command [any?] strict/all after: @tab=0 -> @tab=1, run(open), left_command | up: run(close) | together=100",
		} },
	{ name = "a first key that only types keeps nothing down",
		keys = TAB_COMMAND, bindings = { tab = { tap = "escape" } }, slots = { combo = "shift" }, lines = {
			"Pair: Shift [chord]",
			"  tab+left_command [any?] strict after: @tab=0 -> @tab=1, left_shift | together=100",
		} },
	{ name = "either order works when the pair is symmetric",
		keys = COMMAND_TAB, bindings = { left_command = { hold = "layer" }, tab = { hold = "shift" } },
		slots = { combo = "escape" }, symmetric = true, lines = {
			"Pair: Escape [chord]",
			"  left_command+tab [any?] strict after: @left_command=0, layer_active=0 -> @left_command=1, layer_active=1, escape | together=100",
			"  left_command+tab [any?] strict_inverse after: @tab=0 -> @tab=1, escape | together=100",
		} },
	{ name = "a pair listed second key first is pressed that way",
		keys = COMMAND_TAB, options = { key_down_order = "strict_inverse" }, slots = { combo = "escape" }, lines = {
			"Pair: Escape [chord]",
			"  left_command+tab [any?] strict_inverse after: @tab=0 -> @tab=1, escape | together=100",
		} },
	{ name = "a pair without an order of its own takes both, its options kept",
		keys = COMMAND_TAB, options = { detect_key_down_uninterruptedly = true }, slots = { combo = "escape" },
		lines = {
			"Pair: Escape [chord]",
			"  left_command+tab [any?] strict/all {detect_key_down_uninterruptedly=true} after: @left_command=0 -> @left_command=1, escape, left_command | together=100",
			"  left_command+tab [any?] strict_inverse {detect_key_down_uninterruptedly=true} after: @tab=0 -> @tab=1, escape | together=100",
		} },
	{ name = "the modifiers the pair asks for stay required",
		keys = COMMAND_TAB, from = { modifiers = { mandatory = { "left_shift" }, optional = { "caps_lock" } } },
		slots = { combo = "escape" }, lines = {
			"Pair: Escape [chord]",
			"  left_command+tab [left_shift! any?] strict/all after: @left_command=0 -> @left_command=1, escape, left_command | together=100",
		} },
	{ name = "a trigger told apart by its modifiers claims those the hand holds",
		keys = TAB_COMMAND, slots = { combo = "trigger" }, lines = {
			"Pair: Trigger [chord]",
			"  tab+left_command [caps_lock?] strict after: @tab=0 -> @tab=1, f17 | together=100",
			"  tab+left_command [left_shift! caps_lock?] strict after: @tab=0 -> @tab=1, f17 | together=100",
			"  tab+left_command [right_shift! caps_lock?] strict after: @tab=0 -> @tab=1, f17 | together=100",
			"  tab+left_command [left_control! caps_lock?] strict after: @tab=0 -> @tab=1, f17 | together=100",
			"  tab+left_command [right_control! caps_lock?] strict after: @tab=0 -> @tab=1, f17 | together=100",
			"  tab+left_command [left_option! caps_lock?] strict after: @tab=0 -> @tab=1, f17 | together=100",
			"  tab+left_command [right_option! caps_lock?] strict after: @tab=0 -> @tab=1, f17 | together=100",
			"  tab+left_command [left_command! caps_lock?] strict after: @tab=0 -> @tab=1, f17 | together=100",
			"  tab+left_command [right_command! caps_lock?] strict after: @tab=0 -> @tab=1, f17 | together=100",
			"  tab+left_command [fn! caps_lock?] strict after: @tab=0 -> @tab=1, f17 | together=100",
			"  tab+left_command [any!] strict after: @tab=0 -> @tab=1, f17 | together=100",
		} },
	{ name = "a chord that repeats the pair's own tap is not waited for",
		keys = COMMAND_TAB, bindings = { left_command = { hold = "shift" } },
		slots = { tap = "escape", combo = "escape" }, lines = {} },
	{ name = "it still answers the other order",
		keys = COMMAND_TAB, bindings = { left_command = { hold = "shift" } }, symmetric = true,
		slots = { tap = "escape", combo = "escape" }, lines = {
			"Pair: Escape [chord]",
			"  left_command+tab [any?] strict_inverse after: @tab=0 -> @tab=1, escape | together=100",
		} },
	{ name = "it stays when the first key has no hold to carry the tap",
		keys = COMMAND_TAB, bindings = { left_command = { tap = "tab" } },
		slots = { tap = "escape", combo = "escape" }, lines = {
			"Pair: Escape [chord]",
			"  left_command+tab [any?] strict after: @left_command=0 -> @left_command=1, escape | together=100",
		} },
	{ name = "a Shift given only a tap is still the Shift it holds",
		keys = { "left_shift", "tab" }, bindings = { left_shift = { tap = "escape" } }, slots = { combo = "tab" },
		lines = {
			"Pair: Tab [chord]",
			"  left_shift+tab [any?] strict/all after: @left_shift=0 -> @left_shift=1, tab, left_shift | together=100",
		} },
	{ name = "a chord with another action than the tap stays",
		keys = COMMAND_TAB, bindings = { left_command = { hold = "shift" } },
		slots = { tap = "tab", combo = "escape" }, lines = {
			"Pair: Escape [chord]",
			"  left_command+tab [any?] strict/all after: @left_command=0 -> @left_command=1, escape, left_shift | together=100",
		} },
}

helpers.describe("two keys pressed together", function()
	for _, case in ipairs(CASES) do
		helpers.it(case.name, function() World.expect(chord_rules(case), case.lines) end)
	end

	helpers.it("leaves the shared pair as it was given", function()
		World.with(function(world)
			local pair = World.pair("Pair", "left_command", "tab", { key_down_order = "strict", key_up_order = "strict" })
			world.build({ keys = { World.key("left_command", "First") }, pairs = { pair },
				state = World.state({ mod_combos_config = { Pair = { combo = "open" } } }) })
			helpers.assert_true(helpers.deep_equal(pair,
				World.pair("Pair", "left_command", "tab", { key_down_order = "strict", key_up_order = "strict" })))
		end)
	end)

	helpers.it("answers for keys no tap-hold rule covers", function()
		World.expect(World.rules_named({ pairs = { World.pair("Pair", "a", "b") },
			state = World.state({ mod_combos_config = { Pair = { combo = "open", tap = "escape" } } }) }, "Pair"),
			{
				"Pair: Open [chord]",
				"  a+b [any?] strict after: @a=0 -> @a=1, run(open) | up: run(close) | together=100",
				"Pair (a→b): Escape (tap) / Nothing (hold) [var-based]",
				"  b [any?] if @a=1 -> escape",
			})
	end)

	helpers.it("keeps a chord equal to the tap when its keys hold nothing", function()
		World.expect(World.rules_named({ pairs = { World.pair("Pair", "a", "b") },
			state = World.state({ mod_combos_config = { Pair = { combo = "escape", tap = "escape" } } }) }, "Pair: "),
			{
				"Pair: Escape [chord]",
				"  a+b [any?] strict after: @a=0 -> @a=1, escape | together=100",
			})
	end)

	helpers.it("has no rule for a pair without two keys", function()
		local pairs_without = { { id = "None", label = "None" }, { id = "Empty", label = "Empty", from = {} },
			{ id = "One", label = "One", from = { simultaneous = { { key_code = "a" } } } },
			{ id = "Bare", label = "Bare", from = { simultaneous = { {}, { key_code = "a" } } } },
			{ id = "Hollow", label = "Hollow", from = { simultaneous = {} } },
			{ id = "Second", label = "Second", from = { simultaneous = { [2] = { key_code = "a" } } } } }
		local slots = {}
		for _, pair in ipairs(pairs_without) do slots[pair.id] = { tap = "escape", combo = "tab" } end
		World.expect(World.built({ pairs = pairs_without, state = World.state({ mod_combos_config = slots }) }), {})
	end)
end)
