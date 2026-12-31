--- tests/unit/keyboard/engine/generator_build/test_generator_build_pair_slots.lua

--- ==============================================================================
--- MODULE: What a Pair Does While Its First Key Is Held
--- DESCRIPTION:
--- « Hold 1 + tap 2 » and « Hold 1 + hold 2 »: which rule a pair deploys for each
--- mix of a tap, a hold and what the first key itself holds.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.unit.keyboard.engine.generator_build.world")

-- The first key, held; the second one, pressed under it.
local KEYS = { World.key("left_command", "Command key"), World.key("tab", "Tab key") }

--- The rules of the pair of Command and Tab.
--- @param slots table The pair's tap and hold.
--- @param first_key table|nil The tap and hold of the Command key itself.
--- @return table lines
local function pair_rules(slots, first_key)
	return World.rules_named({
		keys = KEYS, pairs = { World.pair("Pair", "left_command", "tab") },
		state = World.state({ tap_hold_config = { left_command = first_key }, mod_combos_config = { Pair = slots } }),
	}, "Pair")
end

-- name, the pair's slots, the first key's own binding, the rules expected.
local CASES = {
	{ "a tap and a hold are told apart by the release",
		{ tap = "escape", hold = "open" }, { hold = "altgr" }, {
			"Pair (left_command→tab): Escape (tap) / Open (hold) [var-based]",
			"  tab [right_option! any?] if @left_command=1 -> @tab_tap_min=0, run(open) | alone: escape if @left_command=1 & @tab_tap_min=1 | up: run(close) | later: @tab_tap_min=1 | delay=50 | tap=200",
			"  tab [any?] if @left_command=1 -> @tab_tap_min=0, run(open) | alone: escape if @left_command=1 & @tab_tap_min=1 | up: run(close) | later: @tab_tap_min=1 | delay=50 | tap=200",
		} },
	{ "a hold with nothing to undo at the release",
		{ tap = "escape", hold = "shift" }, { hold = "altgr" }, {
			"Pair (left_command→tab): Escape (tap) / Shift (hold) [var-based]",
			"  tab [right_option! any?] if @left_command=1 -> @tab_tap_min=0, left_shift | alone: escape if @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
			"  tab [any?] if @left_command=1 -> @tab_tap_min=0, left_shift | alone: escape if @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
		} },
	{ "a hold alone runs at once and is undone at the release",
		{ hold = "open" }, { hold = "altgr" }, {
			"Pair (left_command→tab): Nothing (tap) / Open (hold) [var-based]",
			"  tab [right_option! any?] if @left_command=1 -> run(open) | up: run(close)",
			"  tab [any?] if @left_command=1 -> run(open) | up: run(close)",
		} },
	{ "a hold alone that needs no undoing",
		{ hold = "shift" }, { hold = "altgr" }, {
			"Pair (left_command→tab): Nothing (tap) / Shift (hold) [var-based]",
			"  tab [right_option! any?] if @left_command=1 -> left_shift",
			"  tab [any?] if @left_command=1 -> left_shift",
		} },
	{ "a tap that repeats the hold waits for nothing",
		{ tap = "tab", hold = "tab" }, { hold = "altgr" }, {
			"Pair (left_command→tab): Tab (tap) / Tab (hold) [var-based]",
			"  tab [right_option! any?] if @left_command=1 -> tab",
			"  tab [any?] if @left_command=1 -> tab",
		} },
	{ "a tap alone runs at once",
		{ tap = "escape" }, { hold = "altgr" }, {
			"Pair (left_command→tab): Escape (tap) / Nothing (hold) [var-based]",
			"  tab [right_option! any?] if @left_command=1 -> escape",
			"  tab [any?] if @left_command=1 -> escape",
		} },
	{ "a tap keeps the condition its action has",
		{ tap = "guarded" }, { hold = "altgr" }, {
			"Pair (left_command→tab): Guarded (tap) / Nothing (hold) [var-based]",
			"  tab [right_option! any?] if @left_command=1 & not capsword=1 -> g",
			"  tab [any?] if @left_command=1 & not capsword=1 -> g",
		} },
	{ "a first key that holds two modifiers lifts both",
		{ tap = "escape" }, { hold = "cmd_shift" }, {
			"Pair (left_command→tab): Escape (tap) / Nothing (hold) [var-based]",
			"  tab [left_command! left_shift! any?] if @left_command=1 -> escape",
			"  tab [any?] if @left_command=1 -> escape",
		} },
	{ "a Caps Lock flag its hold carries is not lifted, which would toggle it",
		{ tap = "escape" }, { hold = "cmd_locked" }, {
			"Pair (left_command→tab): Escape (tap) / Nothing (hold) [var-based]",
			"  tab [left_command! any?] if @left_command=1 -> escape",
			"  tab [any?] if @left_command=1 -> escape",
		} },
	{ "a first key without a rule of its own is held as itself",
		{ tap = "escape" }, nil, {
			"Pair (left_command→tab): Escape (tap) / Nothing (hold) [var-based]",
			"  tab [left_command! any?] if @left_command=1 -> escape",
			"  tab [any?] if @left_command=1 -> escape",
		} },
	{ "a first key that types keeps nothing down",
		{ tap = "escape" }, { tap = "tab" }, {
			"Pair (left_command→tab): Escape (tap) / Nothing (hold) [var-based]",
			"  tab [any?] if @left_command=1 -> escape",
		} },
	{ "a first key that holds the layer leaves it while the tap's key is down",
		{ tap = "escape" }, { hold = "layer" }, {
			"Pair (left_command→tab): Escape (tap) / Nothing (hold) [var-based]",
			"  tab [any?] if @left_command=1 -> @tab_pair_layer_lifted=1 if layer_active=1, layer_active=0 if layer_active=1, escape | up: layer_active=1 if @tab_pair_layer_lifted=1 & @left_command=1, @tab_pair_layer_lifted=0",
		} },
	{ "a tap that ends with no key leaves the layer only for its own events",
		{ tap = "open" }, { hold = "layer" }, {
			"Pair (left_command→tab): Open (tap) / Nothing (hold) [var-based]",
			"  tab [any?] if @left_command=1 -> layer_active=0 if layer_active=1, run(open), layer_active=1 if layer_active=1",
		} },
	{ "a tap beside a hold leaves the layer only for its own events",
		{ tap = "escape", hold = "open" }, { hold = "layer" }, {
			"Pair (left_command→tab): Escape (tap) / Open (hold) [var-based]",
			"  tab [any?] if @left_command=1 -> @tab_tap_min=0, run(open) | alone: layer_active=0 if layer_active=1 & @left_command=1 & @tab_tap_min=1, escape if @left_command=1 & @tab_tap_min=1, layer_active=1 if layer_active=1 & @left_command=1 & @tab_tap_min=1 | up: run(close) | later: @tab_tap_min=1 | delay=50 | tap=200",
		} },
	{ "a hold runs inside the layer the first key holds",
		{ hold = "shift" }, { hold = "layer" }, {
			"Pair (left_command→tab): Nothing (tap) / Shift (hold) [var-based]",
			"  tab [any?] if @left_command=1 -> left_shift",
		} },
	{ "a tap told apart by its modifiers alone claims those the hand holds",
		{ tap = "trigger" }, { hold = "altgr" }, {
			"Pair (left_command→tab): Trigger (tap) / Nothing (hold) [var-based]",
			"  tab [right_option! caps_lock?] if @left_command=1 -> f17",
			"  tab [right_option! left_shift! caps_lock?] if @left_command=1 -> f17",
			"  tab [right_option! right_shift! caps_lock?] if @left_command=1 -> f17",
			"  tab [right_option! left_control! caps_lock?] if @left_command=1 -> f17",
			"  tab [right_option! right_control! caps_lock?] if @left_command=1 -> f17",
			"  tab [right_option! left_option! caps_lock?] if @left_command=1 -> f17",
			"  tab [right_option! left_command! caps_lock?] if @left_command=1 -> f17",
			"  tab [right_option! right_command! caps_lock?] if @left_command=1 -> f17",
			"  tab [right_option! fn! caps_lock?] if @left_command=1 -> f17",
			"  tab [any!] if @left_command=1 -> f17",
		} },
	{ "a hold told apart by its modifiers alone claims them too",
		{ tap = "escape", hold = "trigger" }, { hold = "layer" }, {
			"Pair (left_command→tab): Escape (tap) / Trigger (hold) [var-based]",
			"  tab [caps_lock?] if @left_command=1 -> @tab_tap_min=0, f17 | alone: layer_active=0 if layer_active=1 & @left_command=1 & @tab_tap_min=1, escape if @left_command=1 & @tab_tap_min=1, layer_active=1 if layer_active=1 & @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
			"  tab [left_shift! caps_lock?] if @left_command=1 -> @tab_tap_min=0, f17 | alone: layer_active=0 if layer_active=1 & @left_command=1 & @tab_tap_min=1, escape if @left_command=1 & @tab_tap_min=1, layer_active=1 if layer_active=1 & @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
			"  tab [right_shift! caps_lock?] if @left_command=1 -> @tab_tap_min=0, f17 | alone: layer_active=0 if layer_active=1 & @left_command=1 & @tab_tap_min=1, escape if @left_command=1 & @tab_tap_min=1, layer_active=1 if layer_active=1 & @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
			"  tab [left_control! caps_lock?] if @left_command=1 -> @tab_tap_min=0, f17 | alone: layer_active=0 if layer_active=1 & @left_command=1 & @tab_tap_min=1, escape if @left_command=1 & @tab_tap_min=1, layer_active=1 if layer_active=1 & @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
			"  tab [right_control! caps_lock?] if @left_command=1 -> @tab_tap_min=0, f17 | alone: layer_active=0 if layer_active=1 & @left_command=1 & @tab_tap_min=1, escape if @left_command=1 & @tab_tap_min=1, layer_active=1 if layer_active=1 & @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
			"  tab [left_option! caps_lock?] if @left_command=1 -> @tab_tap_min=0, f17 | alone: layer_active=0 if layer_active=1 & @left_command=1 & @tab_tap_min=1, escape if @left_command=1 & @tab_tap_min=1, layer_active=1 if layer_active=1 & @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
			"  tab [right_option! caps_lock?] if @left_command=1 -> @tab_tap_min=0, f17 | alone: layer_active=0 if layer_active=1 & @left_command=1 & @tab_tap_min=1, escape if @left_command=1 & @tab_tap_min=1, layer_active=1 if layer_active=1 & @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
			"  tab [left_command! caps_lock?] if @left_command=1 -> @tab_tap_min=0, f17 | alone: layer_active=0 if layer_active=1 & @left_command=1 & @tab_tap_min=1, escape if @left_command=1 & @tab_tap_min=1, layer_active=1 if layer_active=1 & @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
			"  tab [right_command! caps_lock?] if @left_command=1 -> @tab_tap_min=0, f17 | alone: layer_active=0 if layer_active=1 & @left_command=1 & @tab_tap_min=1, escape if @left_command=1 & @tab_tap_min=1, layer_active=1 if layer_active=1 & @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
			"  tab [fn! caps_lock?] if @left_command=1 -> @tab_tap_min=0, f17 | alone: layer_active=0 if layer_active=1 & @left_command=1 & @tab_tap_min=1, escape if @left_command=1 & @tab_tap_min=1, layer_active=1 if layer_active=1 & @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
			"  tab [any!] if @left_command=1 -> @tab_tap_min=0, f17 | alone: layer_active=0 if layer_active=1 & @left_command=1 & @tab_tap_min=1, escape if @left_command=1 & @tab_tap_min=1, layer_active=1 if layer_active=1 & @left_command=1 & @tab_tap_min=1 | later: @tab_tap_min=1 | delay=50 | tap=200",
		} },
	{ "a pair with nothing to do has no rule", { tap = "none", hold = "none" }, { hold = "altgr" }, {} },
}

helpers.describe("a pair while its first key is held", function()
	for _, case in ipairs(CASES) do
		helpers.it(case[1], function() World.expect(pair_rules(case[2], case[3]), case[4]) end)
	end
end)
