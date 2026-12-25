--- tests/unit/keyboard/engine/generator/test_tap_dance_rules.lua

--- ==============================================================================
--- MODULE: Tap Dance In Generated Karabiner Rules
--- DESCRIPTION:
--- Generates the rules of a key with a tap dance, plays every scenario of the
--- cross-driver corpus on them through the pinned Karabiner model, and compares
--- what an application reads with what the shared decision machine decides at
--- the same instants: the same taps, in the same order around the other keys,
--- under the same held modifiers. What Karabiner decides at another instant is
--- pinned apart, in test_tap_dance_instants.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.support.keyboard.engine.tap_dance_rig")
local Machine = require("tap_hold.engine.tap_dance")
local Defaults = require("keyboard.engine.runtime.defaults")
local FIELDS, TAP_MIN_MS, TERM_MS = Defaults.tap_dance_fields, Defaults.tap_min_duration_ms, Rig.TERM_MS

-- The scenarios Karabiner cannot play as written, each with why.
local NOT_PLAYED = {
	cancel_releases_a_hold = "a suspension stops the lease, which releases the whole keyboard",
	cancel_in_the_gap_drops_the_pending_tap = "a suspension stops the lease, which releases the whole keyboard",
	at_once_auto_repeat_runs_the_tap_again_and_ends_the_dance = "macOS repeats the key Karabiner holds down",
	a_press_of_exactly_the_term_is_still_a_tap = "to_if_alone excludes its timeout itself, for every macOS key",
	a_press_alone_past_the_term_still_taps = "to_if_alone excludes its timeout itself; played just before it in test_tap_dance_instants.lua",
	a_count_after_an_early_one_still_waits = "no shipped pair has a third tap that supersedes; the machine alone counts it",
	a_long_press_without_hold_still_counts_a_tap = "its one timer ends the dance; pinned in test_tap_dance_instants.lua",
}

--- The key that plays a scenario: a typing key when another key types its
--- tap, a deletion key when its taps run at once, CapsLock otherwise.
local function key_of(dance)
	if dance.at_once then return "delete_or_backspace" end
	return dance.interrupt == "tap" and "spacebar" or "caps_lock"
end

--- The binding of a scenario, and the same dance for the machine.
local function binding_of(dance)
	local binding = { tap = "tap_1", hold = "none" }
	local spec = { taps = {}, holds = {}, term_ms = TERM_MS, interrupt = dance.interrupt, at_once = dance.at_once,
		max_count = FIELDS.max_count, lone_tap_ms = dance.lone_tap_ms, tap_min_ms = 0 }
	local same = {}
	for _, count in ipairs(dance.same_hold or {}) do same[count] = true end
	for _, count in ipairs(dance.taps) do
		binding[FIELDS.taps[count]], spec.taps[count] = "tap_" .. count, "tap_" .. count
	end
	for _, count in ipairs(dance.holds) do
		local hold = "hold_" .. (same[count] and 1 or count)
		if count == 1 then binding.hold = hold else binding[FIELDS.holds[count]] = hold end
		spec.holds[count] = hold
	end
	-- An early count is one whose later taps supersede it: Copy, then Cut.
	if dance.early then
		spec.early = { [1] = true }
		binding.tap, binding[FIELDS.taps[2]] = "copy", "cut"
	end
	-- The brush: only a hold taken at key-down has one (generator.lua).
	if dance.interrupt == "hold" then spec.tap_min_ms = TAP_MIN_MS end
	return binding, spec
end

--- Plays the presses of a scenario on the machine and on the model.
--- @return table expected, table actual
local function play(case)
	local dance = case.dance
	local key = key_of(dance)
	local binding, spec = binding_of(dance)
	local engine = Rig.engine_of({ [key] = binding }, { key }, dance.lone_tap_ms)
	local machine, shape = Machine.new(spec), Machine.shape(spec)
	local expected, holding = {}, nil
	local function decided(decisions)
		for _, decision in ipairs(decisions) do
			if decision.kind == "tap" then
				local slot, times = Machine.tap_plan(shape, decision.count)
				for _ = 1, times do expected[#expected + 1] = tostring(slot) end
			elseif decision.kind == "hold" then
				holding = Rig.HOLD_KEYS[tonumber(spec.holds[decision.count]:match("%d+$"))]
			else
				holding = nil
			end
		end
	end
	-- The machine is told each deadline as it falls, whatever the steps say.
	local function machine_at(now)
		while machine:deadline() and machine:deadline() <= now do decided(machine:tick(machine:deadline())) end
	end
	local others, down_at, taken = 0, nil, nil
	local function model_at(now) engine:advance(now - engine.now) end
	for _, step in ipairs(case.steps) do
		local op, now = step[1], step[2]
		machine_at(now)
		model_at(now)
		if op == "down" and not down_at then
			decided(machine:down(now))
			taken, down_at = engine:down(key), now
		elseif op == "up" then
			decided(machine:up(now))
			Rig.release(engine, key, taken, now - down_at)
			down_at = nil
		elseif op == "other_down" then
			others = others + 1
			local letter = ("abcdef"):sub(others, others)
			decided(machine:other_down(now))
			expected[#expected + 1] = letter .. (holding and "+" .. holding or "")
			engine:down(letter)
			engine:up(letter, true)
		end
	end
	local last = case.steps[#case.steps][2] + 10 * TERM_MS
	-- A key the scenario leaves down comes up at once: only its release is missing.
	if down_at then
		local now = case.steps[#case.steps][2] + 1
		machine_at(now)
		model_at(now)
		decided(machine:up(now))
		Rig.release(engine, key, taken, now - down_at)
	end
	machine_at(last)
	model_at(last)
	return expected, Rig.typed(engine), engine
end

helpers.describe("the macOS tap dance decides as the shared machine", function()
	local corpus
	local fh = assert(io.open(helpers.driver_root() .. "../_shared/tests/corpus/tap_dance/vectors.json", "r"))
	corpus = require("core.fs.adapters.json_codec").decode(fh:read("*a"))
	fh:close()
	local played = 0
	for _, case in ipairs(corpus.cases) do
		if case.is_dance and not NOT_PLAYED[case.id] then
			played = played + 1
			helpers.it("tap-dance-rules " .. case.id, function()
				local expected, actual, engine = play(case)
				helpers.assert_eq(actual, expected)
				helpers.assert_eq(engine:pressed(), {}, "nothing stays held")
			end)
		end
	end
	helpers.it("tap-dance-rules plays every dance of the corpus but the named ones", function()
		local excluded = 0
		for _ in pairs(NOT_PLAYED) do excluded = excluded + 1 end
		local dances = 0
		for _, case in ipairs(corpus.cases) do if case.is_dance then dances = dances + 1 end end
		helpers.assert_eq(played, dances - excluded)
		helpers.assert_true(played > 0)
	end)
end)
