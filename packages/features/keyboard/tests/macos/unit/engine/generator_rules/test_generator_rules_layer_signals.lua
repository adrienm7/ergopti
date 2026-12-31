--- tests/unit/keyboard/engine/generator_rules/test_generator_rules_layer_signals.lua

--- ==============================================================================
--- MODULE: Entry and Exit of the Navigation Layer
--- DESCRIPTION:
--- Every action that turns the navigation layer on or off tells the driver so,
--- by a key of its own right before the variable changes; no other action does.
--- The catalogue the caller keeps for the next build is never changed.
--- ==============================================================================

local helpers = require("tests.helpers")
local RuleBench = require("tests.unit.keyboard.engine.generator_rules.rule_bench")
local action, key, set, when, unless = RuleBench.action, RuleBench.key, RuleBench.set, RuleBench.when, RuleBench.unless

-- A layer that binds a repeat count, and one that does not.
local COUNTING = { bindings = { q = { kind = "repeat_count", count = 2 } }, registry = { keys = { q = { karabiner = { key_code = "q" } } } } }
local PLAIN_LAYER = { bindings = {}, registry = { keys = { q = { karabiner = { key_code = "q" } } } } }

local ENTER, LEAVE = set("layer_active", 1), set("layer_active", 0)
local ENTRY, EXIT = key("f20"), key("f19")
local RESET = set("nav_repeat_count", 1)

--- What Caps Lock sends for an action on its tap alone, the signals as built.
--- @return table events, table bench, table actions The catalogue given.
local function sent(events, nav_layer, fields)
	local bench = RuleBench.new()
	local actions = { action("tested", events, fields), action("other", { key("a") }) }
	local _, historical = bench:rules({ actions = actions, keys = { RuleBench.key_def("caps_lock") },
		taps = { caps_lock = { tap = "tested" } }, state = { nav_layer = nav_layer } })
	-- The deployed rule marks its signals further: the entry is read on the
	-- historical one, which keeps the catalogue's events.
	local down = {}
	for index = 3, #historical[4].manipulators[1].to do down[#down + 1] = historical[4].manipulators[1].to[index] end
	return down, bench, actions
end

--- What the same key is deployed with, without its two tracking events.
local function deployed(events, fields, heard)
	local rules = RuleBench.new():rules({ actions = { action("tested", events, fields) },
		keys = { RuleBench.key_def("caps_lock") }, taps = { caps_lock = { tap = "tested" } },
		state = { control_signals_heard = heard } })
	local manipulator = rules[1].manipulators[1]
	local down, up = {}, {}
	for index = 3, #manipulator.to do down[#down + 1] = manipulator.to[index] end
	for index = 3, #manipulator.to_after_key_up do up[#up + 1] = manipulator.to_after_key_up[index] end
	return down, up
end

helpers.describe("the entry signal of the navigation layer", function()
	-- What the action does, its events, the events sent, the actions it signals.
	local CASES = {
		{ "enters", { ENTER }, { ENTRY, ENTER }, 1 },
		{ "types, then enters", { key("a"), ENTER }, { ENTRY, key("a"), ENTER }, 1 },
		{ "enters, then types", { ENTER, key("a") }, { ENTRY, ENTER, key("a") }, 1 },
		{ "signals already", { ENTRY, ENTER }, { ENTRY, ENTER }, 0 },
		{ "sets the layer to another value", { set("layer_active", 2) }, { set("layer_active", 2) }, 0 },
		{ "sets another variable", { set("capsword", 1), key("a") }, { set("capsword", 1), key("a") }, 0 },
	}
	for _, case in ipairs(CASES) do
		helpers.it("an action that " .. case[1], function()
			local events, bench = sent(case[2])
			helpers.assert_eq(events, case[3])
			helpers.assert_eq(bench:logged("prepended F20 sentinel"), case[4] == 1
				and { "debug karabiner: Action 'tested': prepended F20 sentinel to nav-layer activation." } or {})
			helpers.assert_eq(bench:logged("Prepended F20 sentinel"), case[4] == 1
				and { "info karabiner: Prepended F20 sentinel to 1 nav-layer-activating action(s)." } or {})
		end)
	end

	helpers.it("counts every action it signals", function()
		local bench = RuleBench.new()
		bench:rules({ actions = { action("one", { ENTER }), action("two", { ENTER }), action("three", { key("a") }) } })
		helpers.assert_eq(bench:logged("Prepended"),
			{ "info karabiner: Prepended F20 sentinel to 2 nav-layer-activating action(s)." })
	end)

	helpers.it("puts the repeat count back to rest first when the layer counts", function()
		helpers.assert_eq(sent({ ENTER }, COUNTING), { ENTRY, RESET, ENTER })
		helpers.assert_eq(sent({ key("a"), ENTER, ENTER }, COUNTING), { ENTRY, key("a"), RESET, ENTER, ENTER })
		helpers.assert_eq(sent({ ENTRY, ENTER }, COUNTING), { ENTRY, RESET, ENTER })
		helpers.assert_eq(sent({ RESET, ENTER }, COUNTING), { ENTRY, RESET, ENTER })
		helpers.assert_eq(sent({ set("nav_repeat_count", 3), ENTER }, COUNTING), { ENTRY, set("nav_repeat_count", 3), ENTER })
		helpers.assert_eq(sent({ set("capsword", 0), ENTER }, COUNTING), { ENTRY, set("capsword", 0), RESET, ENTER })
		helpers.assert_eq(sent({ ENTER }, PLAIN_LAYER), { ENTRY, ENTER })
	end)
end)

helpers.describe("the exit signal of the navigation layer", function()
	-- What the action does, its events, the events deployed, the lists it signals.
	local CASES = {
		{ "leaves", { LEAVE }, { EXIT, LEAVE }, 1 },
		{ "types, then leaves", { key("a"), LEAVE }, { key("a"), EXIT, LEAVE }, 1 },
		{ "leaves twice", { LEAVE, LEAVE }, { EXIT, LEAVE, LEAVE }, 1 },
		{ "signals already", { key("a"), EXIT, LEAVE }, { key("a"), EXIT, LEAVE }, 0 },
		{ "clears another variable", { set("nav_repeat_count", 0) }, { set("nav_repeat_count", 0) }, 0 },
	}
	for _, case in ipairs(CASES) do
		helpers.it("an action that " .. case[1], function()
			local down, up = deployed(case[2])
			helpers.assert_eq(down, case[3])
			helpers.assert_eq(up, {})
			down, up = deployed({ key("b") }, { karabiner_to_after_key_up = case[2] })
			helpers.assert_eq(down, { key("b") })
			helpers.assert_eq(up, case[3], "the same at the release")
			local events, bench = sent(case[2])
			local without = {}
			for _, event in ipairs(case[3]) do
				if event.key_code ~= "f19" then without[#without + 1] = event end
			end
			helpers.assert_eq(events, without, "no older release sent the exit signal")
			helpers.assert_eq(bench:logged("exit sentinel"), case[4] == 1 and { "info karabiner: Inserted the F19 exit "
				.. "sentinel into 1 nav-layer-deactivating event list(s)." } or {})
		end)
	end

	helpers.it("counts every list it signals", function()
		local bench = RuleBench.new()
		bench:rules({ actions = { action("one", { LEAVE }, { karabiner_to_after_key_up = { LEAVE } }),
			action("two", { LEAVE }) } })
		helpers.assert_eq(bench:logged("exit sentinel"),
			{ "info karabiner: Inserted the F19 exit sentinel into 3 nav-layer-deactivating event list(s)." })
	end)

	helpers.it("no signal is deployed when nothing hears it", function()
		local down, up = deployed({ ENTER }, { karabiner_to_after_key_up = { LEAVE } }, false)
		helpers.assert_eq(down, { ENTER })
		helpers.assert_eq(up, { LEAVE })
	end)
end)

helpers.describe("the catalogue of actions", function()
	local function catalogue()
		return {
			action("enter", { ENTER }, { karabiner_to_after_key_up = { LEAVE } }),
			action("plain", { key("a") }),
			action("stock_variable", { set("system.temporarily", 1) }),
			action("capsword", { set("capsword", 1) }),
			action("stock_then_own", { set("system.temporarily", 1), set("capsword", 1) }),
			action("no_output", nil),
			action("text_output", "nothing"),
			action("odd_events", { "text", { set_variable = "layer_active" }, { set_variable = {} } }),
		}
	end

	helpers.it("keeps its actions as they were, and builds the same graph again", function()
		local bench, actions = RuleBench.new(), catalogue()
		local request = { actions = actions, keys = { RuleBench.key_def("caps_lock") },
			taps = { caps_lock = { tap = "plain", hold = "enter" } }, state = { nav_layer = COUNTING } }
		local first = bench:deployed(request)
		helpers.assert_eq(actions, catalogue())
		helpers.assert_eq(bench:deployed(request), first)
	end)

	helpers.it("an output that is no list is no layer", function()
		local rules = RuleBench.new():rules({ actions = { action("esc", { key("escape") }), action("text", "nothing") },
			keys = { RuleBench.key_def("caps_lock") }, taps = { caps_lock = { tap = "esc", hold = "text" } } })
		helpers.assert_nil(rules[1].manipulators[1].conditions)
	end)

	helpers.it("copies only the actions a build changes", function()
		local actions = catalogue()
		local _, err, _, context = RuleBench.new():build({ actions = actions })
		helpers.assert_nil(err)
		local shared = {}
		for index, given in ipairs(actions) do
			local prepared = context.available_actions[index + 1]
			helpers.assert_eq(prepared.id, given.id)
			if rawequal(prepared, given) then shared[#shared + 1] = given.id end
		end
		helpers.assert_eq(shared, { "plain", "stock_variable", "no_output", "text_output", "odd_events" })
	end)
end)

helpers.describe("a pair's tap runs out of the layer its first key holds", function()
	--- The rule of the pair Caps Lock then Q, Caps Lock holding the given action.
	local function pair(hold, slots)
		local rules = RuleBench.new():rules({
			actions = { action("nav", { ENTER }, { karabiner_to_after_key_up = { LEAVE } }), action("esc", { key("escape") }),
				action("cmd", { key("left_command") }), action("typed", { key("a"), key("b") }),
				action("start", { set("capsword", 1) }) },
			keys = { RuleBench.key_def("caps_lock") }, taps = { caps_lock = { hold = hold } },
			pairs = { RuleBench.pair_def("pair", "caps_lock", "q") }, slots = { pair = slots },
			state = { control_signals_heard = false } })
		helpers.assert_eq(#rules, 2)
		helpers.assert_eq(rules[1].manipulators[1].conditions, { when("ke_held_caps_lock", 1) })
		return rules[1].manipulators[1]
	end
	local ON, LIFTED = when("layer_active", 1), "ke_held_q_pair_layer_lifted"
	local LIFT, BACK = set("layer_active", 0, ON), set("layer_active", 1, ON)

	helpers.it("until the second key comes up when its last key repeats", function()
		for tap, events in pairs({ esc = { key("escape") }, typed = { key("a"), key("b") } }) do
			local manipulator = pair("nav", { tap = tap })
			local expected = { set(LIFTED, 1, ON), LIFT }
			for _, event in ipairs(events) do expected[#expected + 1] = event end
			helpers.assert_eq(manipulator.to, expected)
			helpers.assert_eq(manipulator.to_after_key_up,
				{ set("layer_active", 1, when(LIFTED, 1), when("ke_held_caps_lock", 1)), set(LIFTED, 0) })
		end
	end)

	helpers.it("for the action alone when nothing repeats", function()
		local manipulator = pair("nav", { tap = "start" })
		helpers.assert_eq(manipulator.to, { LIFT, set("capsword", 1), BACK })
		helpers.assert_nil(manipulator.to_after_key_up)
	end)

	helpers.it("for the tap alone when the pair has a hold", function()
		local manipulator = pair("nav", { tap = "esc", hold = "cmd" })
		local STILL_HELD, LONG_ENOUGH = when("ke_held_caps_lock", 1), when("ke_held_q_tap_min", 1)
		helpers.assert_eq(manipulator.to, { set("ke_held_q_tap_min", 0), key("left_command") })
		helpers.assert_eq(manipulator.to_if_alone, { set("layer_active", 0, ON, STILL_HELD, LONG_ENOUGH),
			{ key_code = "escape", conditions = { STILL_HELD, LONG_ENOUGH } }, set("layer_active", 1, ON, STILL_HELD, LONG_ENOUGH) })
	end)

	helpers.it("not when the first key holds no layer", function()
		local manipulator = pair("esc", { tap = "esc" })
		helpers.assert_eq(manipulator.to, { key("escape") })
		helpers.assert_nil(manipulator.to_after_key_up)
	end)

	helpers.it("with its signals when they are heard", function()
		local rules = RuleBench.new():rules({
			actions = { action("nav", { ENTER }, { karabiner_to_after_key_up = { LEAVE } }), action("esc", { key("escape") }) },
			keys = { RuleBench.key_def("caps_lock") }, taps = { caps_lock = { hold = "nav" } },
			pairs = { RuleBench.pair_def("pair", "caps_lock", "q") }, slots = { pair = { tap = "esc" } } })
		local GIVEN_BACK = { when(LIFTED, 1), when("ke_held_caps_lock", 1) }
		local first = rules[1].manipulators[1]
		helpers.assert_eq(first.to, { set(LIFTED, 1, ON), { key_code = "f19", conditions = { ON } }, LIFT, key("escape") })
		helpers.assert_eq(first.to_after_key_up, {
			{ key_code = "f20", ["repeat"] = false, conditions = GIVEN_BACK },
			set("layer_active", 1, GIVEN_BACK[1], GIVEN_BACK[2]), set(LIFTED, 0) })
		helpers.assert_eq(rules[2].manipulators[1].conditions, { unless("layer_active", 1) })
	end)
end)
