--- tests/unit/keyboard/engine/generator_rules/test_generator_rules_refusals.lua

--- ==============================================================================
--- MODULE: Refused Rule Graphs
--- DESCRIPTION:
--- A malformed rule graph is never deployed: each refusal names the rule, the
--- manipulator and the condition at fault, and leaves the graph it was given
--- untouched. The graph tested is the one of the paused script chords, which
--- meets the same checks as every deployed rule.
--- ==============================================================================

local helpers = require("tests.helpers")
local RuleBench = require("tests.unit.keyboard.engine.generator_rules.rule_bench")
local when, set, copy_of = RuleBench.when, RuleBench.set, RuleBench.copy_of

local bench = RuleBench.new()

--- Asks the generator to deploy one paused rule graph.
--- @return table|nil rules, string|nil error
local function deploy(graph)
	bench.Chords.paused = function() return graph end
	return bench.Generator.build_paused_script_control_rules(RuleBench.TOKEN)
end

--- A well-formed manipulator.
local function manipulator(fields)
	local built = { type = "basic", from = { key_code = "a" }, to = { { key_code = "b" } } }
	for name, value in pairs(fields or {}) do built[name] = value end
	return built
end

--- A well-formed rule holding the given manipulators.
local function rule(...) return { description = "Fine", manipulators = { ... } } end

local SAME_RULE, SAME_MANIPULATOR, SAME_CONDITIONS = rule(manipulator()), manipulator(), { when("x", 1) }

-- What is wrong, the graph, the reason given.
local DENSE = "managed rules must be a dense array"
local REFUSED = {
	{ "a text", "rules", DENSE },
	{ "nothing", nil, DENSE },
	{ "a named entry", { rule(manipulator()), extra = rule(manipulator()) }, DENSE },
	{ "a hole", { [1] = rule(manipulator()), [3] = rule(manipulator()) }, DENSE },
	{ "an entry before the first", { [0] = rule(manipulator()), [2] = rule(manipulator()) }, DENSE },
	{ "an entry between two places", { [1.5] = rule(manipulator()), [2] = rule(manipulator()) }, DENSE },
	{ "a rule that is a text", { rule(manipulator()), "rule" }, "managed rule 2 must be a table" },
	{ "one rule twice", { SAME_RULE, rule(manipulator()), SAME_RULE },
		"managed rule 3 is the same table as an earlier rule" },
	{ "no description", { rule(manipulator()), { manipulators = { manipulator() } } },
		"managed rule 2 must have a non-empty description" },
	{ "a numeric description", { { description = 7, manipulators = { manipulator() } } },
		"managed rule 1 must have a non-empty description" },
	{ "an empty description", { { description = "", manipulators = { manipulator() } } },
		"managed rule 1 must have a non-empty description" },
	{ "no manipulators", { rule(manipulator()), { description = "Bare" } },
		"managed rule 2 must contain manipulators" },
	{ "an empty manipulator list", { rule() }, "managed rule 1 must contain manipulators" },
	{ "a manipulator list with a hole",
		{ { description = "Holed", manipulators = { [1] = manipulator(), [3] = manipulator() } } },
		"managed rule 1 must contain manipulators" },
	{ "a manipulator that is a text", { rule(manipulator()), rule(manipulator(), "a") },
		"managed rule 2 manipulator 2 must be a table" },
	{ "conditions that are a text", { rule(manipulator()), rule(manipulator(), manipulator({ conditions = "x" })) },
		"managed rule 2 manipulator 2 conditions must be a table" },
	{ "conditions with a name", { rule(manipulator({ conditions = { type = "variable_if" } })) },
		"managed rule 1 manipulator 1 conditions must be a table" },
	{ "one manipulator in two rules", { rule(SAME_MANIPULATOR), rule(manipulator(), SAME_MANIPULATOR) },
		"managed rule 2 manipulator 2 shares a table with an earlier manipulator" },
	{ "one condition list in two manipulators",
		{ rule(manipulator({ conditions = SAME_CONDITIONS }), manipulator({ conditions = SAME_CONDITIONS })) },
		"managed rule 1 manipulator 2 shares a table with an earlier manipulator" },
	{ "a condition that is a text", { rule(manipulator()), rule(manipulator(), manipulator({
		conditions = { when("x", 1), when("y", 1), "z" } })) },
		"managed rule 2 manipulator 2 condition 3 must be a table" },
	{ "a condition on the lease's own variable", { rule(manipulator()), rule(manipulator(),
		manipulator({ conditions = { when("x", 1), when(RuleBench.MODE_NAME, 1) } })) },
		"managed rule 2 manipulator 2 already uses a reserved generation variable" },
}

helpers.describe("a malformed rule graph is refused with its reason", function()
	for _, case in ipairs(REFUSED) do
		local what, graph, reason = case[1], case[2], case[3]
		helpers.it("refuses " .. what, function()
			local before = copy_of(graph)
			local rules, err = deploy(graph)
			helpers.assert_nil(rules)
			helpers.assert_eq(err, reason)
			helpers.assert_eq(graph, before, "a refused graph keeps its descriptions and conditions")
			helpers.assert_eq(bench.lines[#bench.lines],
				"error karabiner: Cannot gate paused script-control rules: " .. reason .. ".")
		end)
	end

	helpers.it("refuses an output that sets the lease's own variable", function()
		local rules, err = deploy({ rule(manipulator({ to = { set(RuleBench.REVOKED_NAME, 0) } })) })
		helpers.assert_nil(rules)
		helpers.assert_eq(err, "rules.1.manipulators.1.to.1.set_variable already claims reserved generation variable '"
			.. RuleBench.REVOKED_NAME .. "'")
	end)
end)

helpers.describe("a well-formed rule graph is tagged and gated", function()
	local TAG = "[" .. require("keyboard.adapters.karabiner.lease_contract").MANAGED_TAG_LABEL .. ":" .. RuleBench.TOKEN .. ":"

	helpers.it("accepts a graph without a rule", function()
		local rules, err = deploy({})
		helpers.assert_nil(err)
		helpers.assert_eq(rules, {})
	end)

	helpers.it("accepts a dense graph whatever order its places are visited in", function()
		-- Named places are kept apart from the list part, where Lua visits the third first.
		local rules, err = deploy({ [1] = rule(manipulator()), [2] = rule(manipulator()), [3] = rule(manipulator()) })
		helpers.assert_nil(err)
		helpers.assert_eq(#rules, 3)
	end)

	helpers.it("gates every paused rule on the paused mode, after its own conditions", function()
		local gates = { when(RuleBench.MODE_NAME, 2), when(RuleBench.REVOKED_NAME, 0) }
		local rules = deploy({ rule(manipulator(), manipulator({ conditions = { when("x", 1) } })), rule(manipulator()) })
		helpers.assert_eq(rules, {
			{ description = TAG .. "pause] Fine", manipulators = {
				manipulator({ conditions = gates }),
				manipulator({ conditions = { when("x", 1), gates[1], gates[2] } }),
			} },
			{ description = TAG .. "pause] Fine", manipulators = { manipulator({ conditions = gates }) } },
		})
	end)

	helpers.it("gates each timed output too, which can start after the pause", function()
		local gates = { when(RuleBench.MODE_NAME, 2), when(RuleBench.REVOKED_NAME, 0) }
		local rules = deploy({ rule(manipulator({ to_if_held_down = {
			{ key_code = "c" }, { key_code = "d", conditions = { when("x", 1) } } } })) })
		helpers.assert_eq(rules[1].manipulators[1].to_if_held_down, {
			{ key_code = "c", conditions = gates },
			{ key_code = "d", conditions = { when("x", 1), gates[1], gates[2] } },
		})
	end)

	helpers.it("refuses a lease token of another shape, and says so", function()
		local reason = "lease token must be exactly 32 lowercase hexadecimal characters, got short"
		local rules, err = bench.Generator.build_paused_script_control_rules("short")
		helpers.assert_nil(rules)
		helpers.assert_eq(err, reason)
		helpers.assert_eq(bench.lines[#bench.lines],
			"error karabiner: Cannot build paused script-control rules: " .. reason .. ".")
	end)
end)
