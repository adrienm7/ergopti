--- tests/unit/keyboard/engine/rule_modules/test_tap_dance_builder_parts.lua

--- ==============================================================================
--- MODULE: The Rule Of A Key With A Tap Dance
--- DESCRIPTION:
--- Which slots of a binding make a dance, what each of its presses is built
--- with, in which order they stand, and where the rule stands among the others.
--- The generator's ports are doubles that keep what they were asked to build.
--- ==============================================================================

local helpers = require("tests.helpers")
local Defaults = require("keyboard.engine.runtime.defaults")
local TableUtil = require("core.text.engine.table_util")

local BUILDER, RULES = "keyboard.engine.runtime.tap_dance_builder", "keyboard.engine.runtime.tap_dance_rules"

--- An action that types these keys.
local function action(id, ...)
	local events = {}
	for index, code in ipairs({ ... }) do events[index] = { key_code = code } end
	return { id = id, label = id:upper(), karabiner_to = events }
end

local NONE = action("none")
local COPY, CUT, PASTE = action("copy", "c"), action("cut", "x"), action("paste", "v")
local CTRL, ALT = action("ctrl", "left_control"), action("alt", "left_option")
local KEY = { id = "caps_lock", from = { key_code = "caps_lock" } }

--- Loads the builder with what it logs and each press it rewrites kept.
--- @param body function Receives the builder and `{ said, presses, builds, timeouts }`.
local function with_builder(body)
	helpers.with_fresh_modules({ BUILDER, "core.logger.engine.logger" }, function()
		local seen = { said = {}, presses = {}, builds = {}, timeouts = {} }
		local logger = helpers.make_logger_stub()
		logger.warn = function(tag, fmt, ...) seen.said[#seen.said + 1] = tag .. " " .. fmt:format(...) end
		package.loaded["core.logger.engine.logger"] = logger
		local Rules = require(RULES)
		local press, set_tap_timeout = Rules.press, Rules.set_tap_timeout
		Rules.press = function(manipulator, facts)
			seen.presses[#seen.presses + 1] = TableUtil.deep_copy_with_keys(facts)
			manipulator.pressed = facts.count
		end
		Rules.set_tap_timeout = function(manipulator, ms) manipulator.timeout = ms end
		local ok, err = pcall(body, require(BUILDER), seen)
		Rules.press, Rules.set_tap_timeout = press, set_tap_timeout
		if not ok then error(err, 0) end
	end)
end

--- The generator's ports. Each rule has a manipulator that stands down under
--- another key, one that taps and one that does not.
local function ports(seen)
	return {
		flag_keys = { left_shift = true },
		native_event = function(from) return { key_code = from.key_code, consumer_key_code = from.consumer_key_code } end,
		held_var_name = function(code) return "ke_held_" .. code end,
		same_output = function(left, right) return TableUtil.deep_equal(left, right) end,
		stands_down = function(manipulator) return manipulator.down == true end,
		marked_tap = function(events, marked) return { { marked = marked }, table.unpack(events) } end,
		build_rule = function(key_def, tap, hold, timeout, priority, one_shot, options)
			seen.builds[#seen.builds + 1] = { key = key_def.id, tap = tap, hold = hold, timeout = timeout, priority = priority,
				one_shot = one_shot, options = options }
			return { description = "rule of " .. tap.id, manipulators = { { down = true, to_if_alone = {} }, { to_if_alone = {} },
				{ to_if_held_down = {} } } }
		end,
	}
end

--- Builds one key and answers the rule beside what was seen.
local function built(options, body)
	with_builder(function(Builder, seen)
		local timing = { tap = options.tap or COPY, hold = options.hold or CTRL, term_ms = 200, first_tap_max_ms = 500,
			one_shot_key_taps_shift = options.one_shot, own_count = options.own_count }
		body(Builder.build(ports(seen), options.key or KEY, options.dance, timing), seen)
	end)
end

local function choice_cases()
	helpers.it("reads the slots of a binding that hold an action", function()
		with_builder(function(Builder, seen)
			local index = { copy = COPY, cut = CUT, alt = ALT, empty = NONE, bare = { id = "bare" } }
			local function of(cfg) return Builder.of({ id = "tab" }, cfg, index) end
			helpers.assert_eq(of({ tap = "copy", tap_action_2 = "cut", hold_after_taps_2 = "alt", tap_action_5 = "none" }),
				{ last = 3, taps = { [2] = CUT }, holds = { [3] = ALT } })
			helpers.assert_eq(of({ tap_action_4 = "cut", hold_after_taps_1 = "alt" }), { last = 4, taps = { [4] = CUT }, holds = { [2] = ALT } })
			helpers.assert_eq({ of({ tap = "copy", hold = "alt" }), of({ tap_action_2 = "none" }) }, {})
			helpers.assert_eq(seen.said, {})
			for _, id in ipairs({ "nose", "empty", "bare" }) do helpers.assert_nil(of({ tap_action_3 = id })) end
			local line = "keyboard.engine.runtime.tap_dance_builder Unknown tap-dance action '%s' for key 'tab' (tap_action_3) — this slot is ignored."
			helpers.assert_eq(seen.said, { line:format("nose"), line:format("empty"), line:format("bare") })
		end)
	end)

	helpers.it("puts the dances before the first tap-hold rule, in their order", function()
		with_builder(function(Builder)
			local a, hold, first, b, second = { "a" }, { "hold" }, { "first" }, { "b" }, { "second" }
			local rules = { a, hold, first, b, second }
			local ordered = Builder.first(rules, { [first] = true, [second] = true }, { [hold] = true, [first] = true, [second] = true })
			for index, rule in ipairs({ a, first, second, hold, b }) do helpers.assert_true(ordered[index] == rule, "place " .. index) end
			helpers.assert_eq(#ordered, 5)
			helpers.assert_true(Builder.first(rules, {}, { [hold] = true }) == rules)
			helpers.assert_eq(Builder.wait_ms(150), 300)
		end)
	end)
end

local function build_cases()
	helpers.it("builds the last press first, each with its own tap and hold", function()
		built({ dance = { last = 3, taps = { [2] = CUT }, holds = { [3] = ALT } }, one_shot = "shift" }, function(rule, seen)
			local thrice = { id = "copy", label = "COPY", karabiner_to = { { key_code = "c" }, { key_code = "c" }, { key_code = "c" } } }
			local function build(tap, hold, waits)
				return { key = "caps_lock", tap = tap, hold = hold, one_shot = "shift", options = { waits = waits } }
			end
			helpers.assert_eq(seen.builds, { build(thrice, ALT, false),
				build(CUT, { id = "none", label = "None", karabiner_to = {} }, true), build(COPY, CTRL, true) })
			-- What stands down under another key is kept once, from the first press.
			helpers.assert_eq(rule, { description = "rule of copy ×3", manipulators = {
				{ to_if_alone = {}, pressed = 3, timeout = 200 }, { to_if_held_down = {}, pressed = 3 },
				{ to_if_alone = {}, pressed = 2, timeout = 200 }, { to_if_held_down = {}, pressed = 2 },
				{ down = true, to_if_alone = {} }, { to_if_alone = {}, pressed = 1, timeout = 500 }, { to_if_held_down = {}, pressed = 1 } } })
		end)
	end)

	--- The facts of one press.
	local function facts(count, changes)
		local out = { names = require(RULES).names("ke_held_caps_lock"), count = count, term_ms = 200, waits = true, has_hold = false,
			at_once = false, early = false, first_tap_from_ms = Defaults.tap_min_duration_ms, holds_at_term = false }
		for field, value in pairs(changes or {}) do out[field] = value end
		return out
	end

	helpers.it("says of each press what follows it and how its hold is taken", function()
		built({ dance = { last = 2, taps = { [2] = PASTE }, holds = { [2] = ALT } } }, function(_, seen)
			helpers.assert_eq(seen.presses, { facts(2, { waits = false, has_hold = true }), facts(2, { waits = false, has_hold = true, holds_at_term = true }),
				facts(1, { has_hold = true }), facts(1, { has_hold = true, holds_at_term = true }) })
		end)
	end)

	helpers.it("counts a dance of one keyboard apart, and names a key without a key code", function()
		built({ dance = { last = 2, taps = { [2] = PASTE }, holds = {} }, own_count = "_2" }, function(_, seen)
			helpers.assert_eq(seen.presses[1].names, require(RULES).names("ke_held_caps_lock_2"))
		end)
		built({ key = { id = "play", from = { consumer_key_code = "play" } }, dance = { last = 2, taps = { [2] = PASTE }, holds = {} } },
			function(_, seen) helpers.assert_eq(seen.presses[1].names, require(RULES).names("ke_held_play")) end)
	end)

	helpers.it("runs a tap early when the ones after it leave no trace of it", function()
		-- Cut supersedes Copy, whatever id the same ordinary hold has.
		local same_hold = { id = "control", karabiner_to = { { key_code = "left_control" } } }
		for _, case in ipairs({ { { [2] = CUT }, {}, true }, { { [2] = PASTE }, {}, false }, { { [2] = CUT }, { [2] = same_hold }, true },
			{ { [2] = CUT }, { [2] = ALT }, false } }) do
			built({ dance = { last = 2, taps = case[1], holds = case[2] } }, function(_, seen)
				helpers.assert_eq({ seen.presses[1].early, seen.presses[3].early }, { false, case[3] })
			end)
		end
		built({ hold = NONE, dance = { last = 2, taps = { [2] = CUT }, holds = { [2] = ALT } } }, function(_, seen)
			helpers.assert_eq(seen.presses[3].early, false, "a hold only the second press has could lose the tap")
		end)
	end)
end

local function tap_cases()
	helpers.it("types the taps before an ordinary hold that comes again, unless they ran", function()
		built({ dance = { last = 3, taps = { [2] = PASTE }, holds = { [2] = CTRL, [3] = CTRL } } }, function(_, seen)
			helpers.assert_eq(seen.presses[1].earlier_tap, { { marked = true }, { key_code = "v" } })
			helpers.assert_eq(seen.presses[3].earlier_tap, { { marked = true }, { key_code = "c" } })
			helpers.assert_nil(seen.presses[5].earlier_tap)
		end)
		for _, holds in ipairs({ { [2] = ALT }, {} }) do
			built({ dance = { last = 2, taps = { [2] = PASTE }, holds = holds } }, function(_, seen)
				helpers.assert_nil(seen.presses[1].earlier_tap)
			end)
		end
		built({ dance = { last = 2, taps = { [2] = CUT }, holds = { [2] = CTRL } } }, function(_, seen)
			helpers.assert_eq({ seen.presses[3].early, seen.presses[1].earlier_tap }, { true, nil })
		end)
	end)

	helpers.it("types the key itself when the single tap has no action", function()
		built({ tap = NONE, dance = { last = 3, taps = {}, holds = { [2] = CTRL, [3] = CTRL } } }, function(_, seen)
			helpers.assert_eq(seen.builds[1].tap.karabiner_to, { { key_code = "caps_lock" }, { key_code = "caps_lock" }, { key_code = "caps_lock" } })
			helpers.assert_eq(seen.presses[1].earlier_tap, { { marked = true }, { key_code = "caps_lock" }, { key_code = "caps_lock" } })
			helpers.assert_eq(seen.presses[3].earlier_tap, { { marked = true }, { key_code = "caps_lock" } })
			helpers.assert_eq(seen.builds[3].tap, NONE)
		end)
	end)

	helpers.it("types no earlier tap that is the hold itself", function()
		built({ tap = action("ctrl_tap", "left_control"), dance = { last = 2, taps = { [2] = PASTE }, holds = { [2] = CTRL } } }, function(_, seen)
			helpers.assert_eq(seen.presses[1].earlier_tap, {})
		end)
	end)

	helpers.it("repeats a tap as fresh events, with what its action declares", function()
		local tap = { id = "chord", label = "CHORD", exact_modifiers = true, karabiner_to = { { key_code = "a", modifiers = { "left_shift" } }, { key_code = "b" } } }
		built({ tap = tap, dance = { last = 2, taps = {}, holds = { [2] = ALT } } }, function(_, seen)
			local twice = seen.builds[1].tap
			local first, second = tap.karabiner_to[1], tap.karabiner_to[2]
			helpers.assert_eq(twice, { id = "chord", label = "CHORD", exact_modifiers = true, karabiner_to = { first, second, first, second } })
			helpers.assert_true(twice.karabiner_to[1] ~= first and twice.karabiner_to[1] ~= twice.karabiner_to[3])
		end)
	end)

	helpers.it("keeps a modifier key that has only taps the modifier it is", function()
		local shift = { id = "left_shift", from = { key_code = "left_shift" } }
		local dance = { last = 2, taps = { [2] = PASTE }, holds = {} }
		built({ key = shift, hold = NONE, dance = dance }, function(_, seen)
			helpers.assert_eq(seen.builds[2].hold, { id = "none", label = "NONE", karabiner_to = { { key_code = "left_shift" } } })
			helpers.assert_eq(seen.presses[3].has_hold, true)
		end)
		built({ key = shift, hold = CTRL, dance = dance }, function(_, seen) helpers.assert_true(seen.builds[2].hold == CTRL) end)
		built({ hold = NONE, dance = dance }, function(_, seen)
			helpers.assert_true(seen.builds[2].hold == NONE)
			helpers.assert_eq(seen.presses[3].has_hold, false)
		end)
	end)

	helpers.it("runs a deletion key's single tap at each press, waiting for none", function()
		built({ key = { id = "delete_or_backspace", from = { key_code = "delete_or_backspace" } },
			dance = { last = 3, taps = { [3] = CUT }, holds = { [2] = CTRL } } }, function(_, seen)
			helpers.assert_eq({ seen.builds[1].tap, seen.builds[2].tap, seen.builds[3].tap }, { CUT, COPY, COPY })
			for index, build in ipairs(seen.builds) do helpers.assert_eq(build.options, { waits = false }, "press " .. index) end
			helpers.assert_eq({ seen.presses[3].at_once, seen.presses[3].earlier_tap }, { true, nil })
		end)
	end)
end

helpers.describe("Tap dance builder: which keys (tap-dance-builder-parts)", choice_cases)
helpers.describe("Tap dance builder: the rule (tap-dance-builder-parts)", build_cases)
helpers.describe("Tap dance builder: its taps and holds (tap-dance-builder-parts)", tap_cases)
