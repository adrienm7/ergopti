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

--- @param helpers table The driver's test helpers.
--- @param driver string "linux" or "macos".
function M.register(helpers, driver)
	helpers.describe("ordered key pair owner (" .. driver .. ") (key-pair-owner)", function()
		admission_cases(helpers)
		pair_cases(helpers)
		choice_cases(helpers)
	end)
end

return M
