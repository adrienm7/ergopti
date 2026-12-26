--- _shared/tests/lua/keyboard/key_combination_owner_contract.lua

--- ==============================================================================
--- MODULE: Ordered Key Pair Owner Contract
--- DESCRIPTION:
--- What the ordered-pair owner does with each press, repeat and release: a pair
--- that overlaps another, a release while the hold is taken, another key under
--- it, and its retirement while keys are down.
--- ==============================================================================

local Combos = require("tap_hold.engine.key_combinations")

local M = {}

local function options_of(over)
	local options = {
		keys = { "a", "b", "c" }, thresholds = { a = 100, b = 100, c = 100 }, tap_min_ms = 10,
		taps = { a_then_b = "copy", c_then_b = "cut" }, holds = { a_then_b = "ctrl" },
		revision = 1, generation = 2, enabled = true,
	}
	for name, value in pairs(over or {}) do options[name] = value end
	return options
end

local function rig(over)
	local owner = Combos.new(options_of(over))
	local r = { owner = owner }
	--- Sends one event and spells the answer: "consumed kind:pair …".
	function r.send(key, value, at, extra)
		local event = { key = key, value = value, at_ms = at, physical = true, source = "kb", generation = 2, revision = 1 }
		for name, field in pairs(extra or {}) do event[name] = field end
		local answer = owner.process(event)
		local parts = { answer.refused and "refused" or (answer.consumed and "taken" or "passed") }
		for _, effect in ipairs(answer.effects) do parts[#parts + 1] = effect.kind .. ":" .. effect.pair_id end
		return table.concat(parts, " "), answer.effects
	end
	return r
end

local function admission_cases(helpers)
	helpers.it("names its sections, its scope and the actions no chord runs", function()
		helpers.assert_eq({ Combos.TAP_SECTION, Combos.HOLD_SECTION, Combos.BINDING_SCOPE, Combos.PAIR_SEPARATOR, Combos.NONE },
			{ "shortcuts.key_combination_taps", "shortcuts.key_combination_holds", "combination", "_then_", "none" })
		helpers.assert_eq(Combos.CHORD_REFUSED_EVERYWHERE, { one_shot_shift = true, sticky_shift = true })
		helpers.assert_eq(Combos.pair("a", "b_2"), "a_then_b_2")
		for _, pair in ipairs({ { "a", "a" }, { "A", "b" }, { "a", "2" }, { "a", "" }, { 1, "b" } }) do
			helpers.assert_eq(pcall(Combos.pair, pair[1], pair[2]), false, tostring(pair[2]))
		end
	end)

	helpers.it("needs a catalogue, thresholds, the tap minimum and its leases", function()
		for index, over in ipairs({ { keys = false }, { keys = { "a", "a" } }, { keys = { "A" } }, { thresholds = false },
			{ thresholds = { a = 1, b = 1 } }, { thresholds = { a = -1, b = 1, c = 1 } },
			{ thresholds = { a = math.huge, b = 1, c = 1 } }, { tap_min_ms = -1 }, { tap_min_ms = 0 / 0 },
			{ revision = false }, { generation = false }, { taps = { a_then_b = "Bad" } }, { holds = { a_then_b = 3 } } }) do
			helpers.assert_eq(pcall(Combos.new, options_of(over)), false, "case " .. index)
		end
		helpers.assert_eq(pcall(Combos.new, nil), false)
		helpers.assert_eq(pcall(Combos.new, options_of({ tap_min_ms = 0, thresholds = { a = 0, b = 0, c = 0 } })), true)
	end)

	helpers.it("refuses an event that is not a physical one of its source and lease", function()
		local r = rig()
		local bad = { { physical = false }, { source = "" }, { source = "a\0b" }, { source = 3 }, { generation = 1 },
			{ revision = 2 }, { at_ms = math.huge }, { at_ms = "1" }, { value = 3 }, { key = 3 } }
		for index, extra in ipairs(bad) do
			helpers.assert_eq(r.send("a", 1, 0, extra), "refused", "case " .. index)
		end
		helpers.assert_eq(r.owner.process(nil).refused, true)
		helpers.assert_eq(r.send("a", 1, 0), "passed")
	end)
end

local function pair_cases(helpers)
	helpers.it("takes the pair at its second key and gives both effects back at its release", function()
		local r = rig()
		r.send("a", 1, 0)
		local text, effects = r.send("b", 1, 10)
		helpers.assert_eq(text, "taken take_first:a_then_b take_hold:a_then_b")
		helpers.assert_eq(effects[1], { kind = "take_first", pair_id = "a_then_b", binding = "combination__a_then_b",
			first = "a", second = "b", source = "kb", tap = "copy", hold = "ctrl" })
		helpers.assert_eq(r.owner.owns("b", "kb"), true)
		helpers.assert_eq(r.owner.owns("a", "kb"), false)
		helpers.assert_eq(r.send("b", 0, 60), "taken release_hold:a_then_b tap:a_then_b")
		helpers.assert_eq(r.owner.owns("b", "kb"), false)
		helpers.assert_eq(r.send("b", 1, 100), "taken take_first:a_then_b take_hold:a_then_b", "the pair again")
	end)

	helpers.it("judges the tap between the minimum and the second key's threshold", function()
		for _, case in ipairs({ { 9, false }, { 10, true }, { 100, true }, { 101, false } }) do
			local r = rig()
			r.send("a", 1, 0); r.send("b", 1, 1000)
			local want = "taken release_hold:a_then_b" .. (case[2] and " tap:a_then_b" or "")
			helpers.assert_eq(r.send("b", 0, 1000 + case[1]), want, "held " .. case[1])
		end
	end)

	helpers.it("drops the tap of a pair another key or release disturbed", function()
		for index, disturb in ipairs({ { "c", 1 }, { "zz", 1 }, { "a", 0 }, { "a", 2 } }) do
			local r = rig({ taps = { a_then_b = "copy" } })
			r.send("a", 1, 0); r.send("b", 1, 10)
			r.send(disturb[1], disturb[2], 20)
			helpers.assert_eq(r.send("b", 0, 60), "taken release_hold:a_then_b", "case " .. index)
		end
		local r = rig()
		r.send("a", 1, 0); r.send("b", 1, 10); r.owner.activity()
		helpers.assert_eq(r.send("b", 0, 60), "taken release_hold:a_then_b")
	end)

	helpers.it("runs a pair with no hold at its second key, and again at each repeat", function()
		local r = rig()
		r.send("c", 1, 0)
		helpers.assert_eq(r.send("b", 1, 10), "taken take_first:c_then_b tap:c_then_b")
		helpers.assert_eq(r.send("b", 2, 40), "taken tap:c_then_b")
		helpers.assert_eq(r.send("c", 2, 45), "passed")
		helpers.assert_eq(r.send("b", 0, 60), "taken")
		helpers.assert_eq(r.send("c", 0, 70), "passed")
	end)

	helpers.it("repeats nothing for a held pair, and swallows a second press of a key down", function()
		local r = rig()
		r.send("a", 1, 0)
		helpers.assert_eq(r.send("a", 1, 5), "passed")
		r.send("b", 1, 10)
		helpers.assert_eq(r.send("b", 2, 40), "taken")
		helpers.assert_eq(r.send("b", 1, 45), "taken")
		helpers.assert_eq(r.send("b", 0, 50), "taken release_hold:a_then_b tap:a_then_b")
		helpers.assert_eq(r.send("zz", 1, 60), "passed")
	end)
end

local function choice_cases(helpers)
	helpers.it("picks the first key pressed earliest, on any keyboard, unless it is blocked", function()
		local r = rig()
		r.send("c", 1, 0, { source = "other" }); r.send("a", 1, 5)
		helpers.assert_eq(r.send("b", 1, 10), "taken take_first:c_then_b tap:c_then_b")
		local first = rig()
		first.send("a", 1, 0); first.send("c", 1, 5)
		helpers.assert_eq(first.send("b", 1, 10), "taken take_first:a_then_b take_hold:a_then_b")
		local blocked = rig()
		blocked.send("a", 1, 0)
		helpers.assert_eq(blocked.send("b", 1, 10, { blocked_first = { a = true } }), "passed")
		helpers.assert_eq(rig({ enabled = 1 }).send("b", 1, 10), "passed")
		local off = rig({ enabled = false })
		off.send("a", 1, 0)
		helpers.assert_eq(off.send("b", 1, 10), "passed")
	end)

	helpers.it("lets go of every held pair at its retirement, then answers nothing more", function()
		local r = rig({ holds = { a_then_b = "ctrl", a_then_c = "shift" } })
		r.send("a", 1, 0); r.send("c", 1, 5); r.send("b", 1, 10)
		local effects, token = r.owner.retire()
		local ids = {}
		for _, effect in ipairs(effects) do ids[#ids + 1] = effect.kind .. ":" .. effect.pair_id end
		helpers.assert_eq(ids, { "release_hold:a_then_b", "release_hold:a_then_c" }, "in the order of the keys' stamps")
		local again, same = r.owner.retire()
		helpers.assert_true(again == effects and same == token)
		helpers.assert_eq(r.send("b", 0, 20), "refused")
		helpers.assert_eq(r.owner.ack_retirement({}, true), false)
		helpers.assert_eq(r.owner.ack_retirement(token, false), false)
		helpers.assert_eq(r.owner.ack_retirement(token, true), true)
		helpers.assert_eq(r.owner.ack_retirement(token, true), false)
		helpers.assert_eq(r.owner.owns("b", "kb"), false)
		r.send("a", 1, 30)
		helpers.assert_eq(r.send("b", 1, 40), "passed", "retired for good")
	end)

	helpers.it("retires a pair with no hold with nothing to release", function()
		local r = rig()
		r.send("c", 1, 0); r.send("b", 1, 5)
		helpers.assert_eq((r.owner.retire()), {})
	end)
end

local function says(helpers, call, message, note)
	local ok, err = pcall(call)
	helpers.assert_true(not ok and tostring(err):find(message, 1, true) ~= nil, tostring(note) .. " " .. tostring(err))
end

local function message_cases(helpers)
	helpers.it("says what it was built without", function()
		says(helpers, function() Combos.pair("a", "a") end, "pair requires distinct catalogued keys")
		says(helpers, function() Combos.new({ keys = 3 }) end, "assertion failed")
		says(helpers, function() Combos.new(options_of({ keys = { "a", "a" } })) end, "catalogue key must be unique")
		says(helpers, function() Combos.new(options_of({ thresholds = false })) end, "native key thresholds required")
		says(helpers, function() Combos.new(options_of({ tap_min_ms = false })) end,
			"tap minimum (tap_hold.tap_min_duration_ms) required")
		says(helpers, function() Combos.new(options_of({ holds = { a_then_b = 3 } })) end, "slots must already be validated")
		says(helpers, function() Combos.new(options_of({ revision = false })) end, "configuration lease revision required")
		says(helpers, function() Combos.new(options_of({ generation = false })) end, "physical source generation required")
	end)

	helpers.it("takes no pair that sets nothing, and consumes no refused event", function()
		local r = rig()
		r.send("b", 1, 0)
		helpers.assert_eq(r.send("a", 1, 5), "passed", "b then a sets nothing")
		local answer = r.owner.process(3)
		helpers.assert_eq({ answer.consumed, answer.refused, answer.effects }, { false, true, {} })
	end)
end

local CHORD_PAIRS = { { id = "a_b", first = "a", second = "b" }, { id = "b_a", first = "b", second = "a" } }

local function chord_of(over)
	local options = { pairs = CHORD_PAIRS, chords = { a_b = "copy" },
		settings = { simultaneous_threshold_ms = 50, combo_symmetric = false } }
	for name, value in pairs(over or {}) do options[name] = value end
	return options
end

local function chord_cases(helpers)
	helpers.it("refuses a chord catalogue it cannot choose from", function()
		says(helpers, function() Combos.chord_settings(3) end, "declared chord settings required")
		says(helpers, function() Combos.chord_settings({ simultaneous_threshold_ms = 50, combo_symmetric = 1 }) end,
			"chord symmetry must be an exact boolean")
		for _, options in ipairs({ 3, { pairs = 3 } }) do
			says(helpers, function() Combos.chord_policy(options) end, "declared chord catalogue required")
		end
		local good = { id = "x", first = "a", second = "b" }
		for index, over in ipairs({ { id = "" }, { id = "a\0b" }, { id = 3 }, { first = "A" }, { second = "A" }, { second = "a" } }) do
			local entry = { id = good.id, first = good.first, second = good.second }
			for name, value in pairs(over) do entry[name] = value end
			says(helpers, function() Combos.chord_policy(chord_of({ pairs = { entry }, chords = {} })) end,
				"distinct chord pair required", index)
		end
		says(helpers, function() Combos.chord_policy(chord_of({ pairs = { 3 } })) end, "distinct chord pair required")
		says(helpers, function() Combos.chord_policy(chord_of({ pairs = { good, { id = "x", first = "b", second = "c" } } })) end,
			"distinct chord pair required")
		says(helpers, function() Combos.chord_policy(chord_of({ pairs = { good, { id = "y", first = "a", second = "b" } } })) end,
			"duplicate chord direction")
		says(helpers, function() Combos.chord_policy(chord_of({ chords = { a_b = "Bad" } })) end,
			"chord action must already be validated")
	end)

	helpers.it("chooses from no time up to its delay, and nothing for no key", function()
		local policy = Combos.chord_policy(chord_of({ chords = { a_b = "copy" } }))
		helpers.assert_eq(policy.choose("a", "b", 0).action, "copy")
		helpers.assert_eq(policy.choose("a", "b", 50).action, "copy")
		helpers.assert_eq(policy.choose("a", "b", 51), nil)
		helpers.assert_eq(policy.choose("a", "b", -1), nil)
		helpers.assert_eq(policy.choose("b", "a", 0), nil, "no action that way round")
		helpers.assert_eq(policy.choose(nil, "b", 0), nil)
		helpers.assert_eq(policy.choose("a", nil, 0), nil)
		local silent = Combos.chord_policy(chord_of({ chords = false }))
		helpers.assert_eq(silent.choose("a", "b", 0), nil)
	end)
end

local function copy_of(source, over)
	local options = { entries = { { id = "a_b" } }, settings = { simultaneous_threshold_ms = 50, combo_symmetric = false },
		is_action = function(action) return action == "copy" or action == "ctrl" end }
	for name, value in pairs(over or {}) do options[name] = value end
	return Combos.plan_chord_copy(source, options)
end

local function copy_cases(helpers)
	helpers.it("refuses a copy it cannot plan, saying why", function()
		says(helpers, function() copy_of(3) end, "exact source and declared copy catalogue required")
		says(helpers, function() Combos.plan_chord_copy("", 3) end, "exact source and declared copy catalogue required")
		says(helpers, function() copy_of("", { entries = 3 }) end, "exact source and declared copy catalogue required")
		says(helpers, function() copy_of("", { is_action = 3 }) end, "native action admission required")
		says(helpers, function() copy_of("", { is_chord_action = 3 }) end, "native chord admission must be a function")
		says(helpers, function() copy_of("", { tap_section = "other" }) end, "copy source section must be explicitly declared")
		says(helpers, function() copy_of("mod_combos = 3\n") end, "chord source has an occupied namespace")
		says(helpers, function() copy_of("[mod_combos]\nenabled = 1\n") end, "chord source gate must be an exact boolean")
		for _, entries in ipairs({ { 3 }, { { id = "" } }, { { id = "a_b" }, { id = "a_b" } } }) do
			says(helpers, function() copy_of("", { entries = entries }) end, "unique copy pair required")
		end
		says(helpers, function() copy_of('[mod_combos.config.a_b]\ntap = "zz"\n') end,
			"chord source contains an unadmitted action")
	end)

	helpers.it("copies the taps Linux keeps in their own section, with no hold", function()
		local plan = copy_of('[shortcuts.key_combination_taps]\na_b = "copy"\n[mod_combos.config.a_b]\nhold = "ctrl"\n',
			{ tap_section = Combos.TAP_SECTION })
		helpers.assert_eq(plan.mod_combos_config.a_b, { tap = "copy", hold = "none", combo = "copy" })
		helpers.assert_eq(plan.rows[1].value, "copy")
	end)
end

--- @param helpers table The driver's test helpers.
--- @param driver string "linux" or "macos".
function M.register(helpers, driver)
	helpers.describe("ordered key pair owner (" .. driver .. ") (key-pair-owner)", function()
		admission_cases(helpers)
		pair_cases(helpers)
		choice_cases(helpers)
		message_cases(helpers)
		chord_cases(helpers)
		copy_cases(helpers)
	end)
end

return M
