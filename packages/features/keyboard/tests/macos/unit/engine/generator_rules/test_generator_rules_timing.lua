--- tests/unit/keyboard/engine/generator_rules/test_generator_rules_timing.lua

--- ==============================================================================
--- MODULE: Delays Carried by the Generated Rules
--- DESCRIPTION:
--- Each generated manipulator carries its own delays, since the profile-wide
--- ones belong to the user: what each shape of rule receives, what it keeps,
--- and which delays are refused. The rules come from the data file every
--- release deploys as it is, so each shape is given literally.
--- ==============================================================================

local helpers = require("tests.helpers")
local RuleBench = require("tests.unit.keyboard.engine.generator_rules.rule_bench")

local ALONE, HELD = RuleBench.ALONE, RuleBench.HELD
local DELAYED, CHORD = RuleBench.DELAYED, RuleBench.CHORD

local B = { { key_code = "b" } }

--- Generates the graph of one data-file rule.
--- @return table|nil config, string|nil error, table bench
local function build(manipulators, state, without)
	local bench = RuleBench.new({ ["combos.json"] = { description = "Data", manipulators = manipulators } })
	local config, err = bench:build({ state = state, without = without })
	return config, err, bench
end

--- A manipulator on the key a.
local function on_a(fields)
	local built = { type = "basic", from = { key_code = "a" } }
	for name, value in pairs(fields) do built[name] = value end
	return built
end

helpers.describe("the delays a generated rule carries", function()
	local CHORD_FROM = { simultaneous = { { key_code = "a" }, { key_code = "s" } } }
	-- What the manipulator does, its fields, the delays it is deployed with.
	local CASES = {
		{ "a plain key has none", { to = B }, nil },
		{ "a timed hold without a tap keeps its own", { to_if_held_down = B, parameters = { [HELD] = 70 } }, { [HELD] = 70 } },
		{ "a tap takes the global delay", { to_if_alone = B }, { [ALONE] = 200 } },
		{ "a tap keeps a delay of its own", { to_if_alone = B, parameters = { [ALONE] = 1 } }, { [ALONE] = 1 } },
		{ "a chord takes the chord delay, over its own", { from = CHORD_FROM, to = B, parameters = { [CHORD] = 5 } },
			{ [CHORD] = 100 } },
		{ "a chord with a tap takes both", { from = CHORD_FROM, to_if_alone = B }, { [ALONE] = 200, [CHORD] = 100 } },
		{ "a tap with a timed hold shares its delay", { to_if_alone = B, to_if_held_down = B, parameters = { [ALONE] = 150 } },
			{ [ALONE] = 150, [HELD] = 150 } },
		{ "a rollover key cancels at the same delay",
			{ to_if_alone = B, to_if_held_down = B, to_delayed_action = { to_if_canceled = B } },
			{ [ALONE] = 200, [HELD] = 200, [DELAYED] = 200 } },
		{ "a canceled tap without a hold keeps the tap delay alone",
			{ to_if_alone = B, to_delayed_action = { to_if_canceled = B } }, { [ALONE] = 200 } },
		{ "the tap minimum keeps its own timer",
			{ to_if_alone = B, to_if_held_down = B, to_delayed_action = { to_if_invoked = B }, parameters = { [DELAYED] = 30 } },
			{ [ALONE] = 200, [HELD] = 200, [DELAYED] = 30 } },
		{ "a hold delay of its own leaves the other timers alone",
			{ to_if_alone = B, to_if_held_down = B, to_delayed_action = { to_if_canceled = B }, parameters = { [HELD] = 90 } },
			{ [ALONE] = 200, [HELD] = 90 } },
	}
	for _, case in ipairs(CASES) do
		helpers.it(case[1], function()
			local config, err = build({ on_a({ to = B }), on_a(case[2]) })
			helpers.assert_nil(err)
			local rule = config.profiles[1].complex_modifications.rules[1]
			helpers.assert_eq(rule.manipulators[2].parameters, case[3])
			helpers.assert_nil(rule.manipulators[1].parameters, "a neighbor's delays are its own")
		end)
	end
end)

helpers.describe("the delays a generated rule refuses", function()
	local TAP = "tap/hold timeout must be a positive integer"
	local SIMULTANEOUS = "simultaneous threshold must be a positive integer"
	-- The state field, the value, the reason.
	local SETTINGS = {
		{ "tap_hold_timeout_ms", 0, TAP }, { "tap_hold_timeout_ms", -200, TAP },
		{ "tap_hold_timeout_ms", -1.5, TAP }, { "tap_hold_timeout_ms", "200", TAP },
		{ "simultaneous_threshold_ms", 0, SIMULTANEOUS }, { "simultaneous_threshold_ms", -1, SIMULTANEOUS },
		{ "simultaneous_threshold_ms", 0.5, SIMULTANEOUS }, { "simultaneous_threshold_ms", "100", SIMULTANEOUS },
	}
	for _, case in ipairs(SETTINGS) do
		helpers.it(case[1] .. " = " .. tostring(case[2]), function()
			local config, err, bench = build({ on_a({ to = B }) }, { [case[1]] = case[2] })
			helpers.assert_nil(config)
			helpers.assert_eq(err, case[3])
			helpers.assert_eq(bench.lines[#bench.lines],
				"error karabiner: Cannot apply managed Karabiner timings: " .. case[3] .. ".")
		end)
	end

	helpers.it("a missing delay", function()
		for field, reason in pairs({ tap_hold_timeout_ms = TAP, simultaneous_threshold_ms = SIMULTANEOUS }) do
			local config, err = build({ on_a({ to = B }) }, nil, { field })
			helpers.assert_nil(config)
			helpers.assert_eq(err, reason)
		end
	end)

	helpers.it("a global delay between two milliseconds is the nearest whole one (global-delay-fraction)", function()
		for written, deployed in pairs({ [1.5] = 2, [1.4] = 1, [0.2] = 1 }) do
			local config, err = build({ on_a({ to_if_alone = B }) }, { tap_hold_timeout_ms = written })
			helpers.assert_nil(err)
			helpers.assert_eq(config.profiles[1].complex_modifications.rules[1].manipulators[1].parameters, { [ALONE] = deployed })
		end
	end)

	helpers.it("one millisecond is the shortest delay", function()
		local config, err = build({ on_a({ from = { simultaneous = { { key_code = "a" }, { key_code = "s" } } },
			to_if_alone = B }) }, { tap_hold_timeout_ms = 1, simultaneous_threshold_ms = 1 })
		helpers.assert_nil(err)
		helpers.assert_eq(config.profiles[1].complex_modifications.rules[1].manipulators[1].parameters,
			{ [ALONE] = 1, [CHORD] = 1 })
	end)

	helpers.it("a rule's own delays that are no list of delays, or no delay", function()
		local OWN = "managed rule 1 manipulator 2 tap/hold timeout must be a positive integer"
		for value, reason in pairs({ text = "managed rule 1 manipulator 2 parameters must be a table",
			[0] = OWN, [-1] = OWN, [2.5] = OWN }) do
			local parameters = type(value) == "number" and { [ALONE] = value } or value
			local config, err = build({ on_a({ to = B }), on_a({ to_if_alone = B, parameters = parameters }) })
			helpers.assert_nil(config)
			helpers.assert_eq(err, reason)
		end
	end)
end)

helpers.describe("the shortest tap", function()
	local Defaults = require("keyboard.engine.runtime.defaults")

	--- Generates one tap-hold key with another shortest tap in the timing registry.
	--- @return boolean built, any result What the generator answers, or its error.
	local function build_with(minimum)
		local shipped = Defaults.tap_min_duration_ms
		Defaults.tap_min_duration_ms = minimum
		local built, result = pcall(function()
			return RuleBench.new():rules({ actions = { RuleBench.action("esc", { RuleBench.key("escape") }) },
				keys = { RuleBench.key_def("left_shift") }, taps = { left_shift = { tap = "esc" } } })
		end)
		Defaults.tap_min_duration_ms = shipped
		return built, result
	end

	helpers.it("is refused unless it is a positive whole number", function()
		for _, minimum in ipairs({ 0, -50, 50.5, "50", false }) do
			local built, err = build_with(minimum)
			helpers.assert_eq(built, false)
			helpers.assert_true(tostring(err):find(
				"tap_hold.tap_min_duration_ms must be a positive whole number of milliseconds", 1, true) ~= nil, tostring(err))
		end
	end)

	helpers.it("times the tap of each key", function()
		for _, minimum in ipairs({ 1, 51 }) do
			local built, rules = build_with(minimum)
			helpers.assert_true(built, tostring(rules))
			helpers.assert_eq(rules[1].manipulators[1].parameters, { [ALONE] = 200, [DELAYED] = minimum })
		end
	end)
end)

helpers.describe("the data files of the generated rules", function()
	helpers.it("a file that is no JSON object is named with its reason, and its rules left out", function()
		for content, reason in pairs({ ["{"] = "", ["7"] = "7", ["null"] = "nil" }) do
			local bench = RuleBench.new({ ["combos.json"] = content })
			helpers.assert_eq(bench:rules({}), {})
			local lines = bench:logged("Cannot decode JSON from '/bench/combos.json': " .. reason)
			helpers.assert_eq(#lines, 1)
			helpers.assert_true(lines[1]:match("^error karabiner: .+%.$") ~= nil, lines[1])
			helpers.assert_eq(#bench:logged("Cannot open file '/bench/combos.json'"), 0)
		end
	end)

	helpers.it("a missing file is named, and its rules left out", function()
		local bench = RuleBench.new()
		helpers.assert_eq(bench:rules({}), {})
		helpers.assert_eq(bench:logged("/bench/combos.json"),
			{ "error karabiner: Cannot open file '/bench/combos.json'." })
	end)

	helpers.it("one lease token gives the generation's two gate variables", function()
		local Generator = RuleBench.new().Generator
		helpers.assert_eq(Generator.mode_variable_name(RuleBench.TOKEN), RuleBench.MODE_NAME)
		helpers.assert_eq(Generator.revoked_variable_name(RuleBench.TOKEN), RuleBench.REVOKED_NAME)
		for _, name in ipairs({ "mode_variable_name", "revoked_variable_name" }) do
			local value, err = Generator[name]("short")
			helpers.assert_nil(value)
			helpers.assert_eq(err, "lease token must be exactly 32 lowercase hexadecimal characters, got short")
		end
	end)
end)
