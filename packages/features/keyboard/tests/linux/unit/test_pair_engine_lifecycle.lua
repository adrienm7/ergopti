--- tests/unit/keyboard/test_pair_engine_lifecycle.lua

--- ==============================================================================
--- MODULE: Ordered Pair Engine Lifecycle
--- DESCRIPTION:
--- The manager reconfigures, pauses and restarts the running pair engine. Each
--- of these waits for a moment when nothing is held or under way, because
--- changing the tables under a held key leaves its modifier down on the desktop
--- with nobody to release it. One case per reason to wait, each alone.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.combination_engine_fixture")

local PAIR, OTHER = "caps_lock_then_tab", "left_shift_then_space"
local KEY_J, KEY_LEFT = 36, 105

--- A session whose pair owns nothing of the tap-hold engine.
local function plain_pair(spec)
	spec = spec or {}
	spec.taps, spec.tap_holds = spec.taps or { [PAIR] = "copy" }, spec.tap_holds or {}
	return Fixture.new(spec)
end

local function strike_pair(state)
	state:settle("caps_lock", 1, 0)
	return select(3, state:send("tab", 1, 10))
end

--- A session rolling Space whose replay is written but not yet declared over.
local function rolling()
	local state = Fixture.new({ tap_holds = { space = { hold_modifier = "shift", time_activation_seconds = 0.3 } },
		roll_keys = { "space" }, buffered = true, roll = true })
	state:send("space", 1, 0)
	local _, _, journal = state:send("space", 0, 50)
	local step = assert(journal.next())
	assert(step.ack(true) and step.finish(Fixture.receipt()))
	return state, journal
end

--- Each reason to wait, alone. Every builder runs `attempt` at that moment and
--- returns its answer.
local BUSY = {
	["a retirement waits for its release"] = function(attempt)
		local state = plain_pair()
		state.native:release_all()
		return attempt(state)
	end,
	["a pair's action runs"] = function(attempt)
		local state = plain_pair()
		local frame, answer = strike_pair(state), nil
		assert(frame.ack(true))
		assert(frame.run(function() answer = { attempt(state) } end, Fixture.receipt()))
		return answer[1]
	end,
	["a pair's output is not written"] = function(attempt)
		local state = plain_pair()
		strike_pair(state)
		return attempt(state)
	end,
	["an output is being written"] = function(attempt)
		local state = plain_pair()
		state.native:begin_delivery({})
		return attempt(state)
	end,
	["a key is being decided"] = function(attempt)
		local state, answer
		state = plain_pair({ capture = function()
			answer = { attempt(state) }
			return nil
		end })
		state:send("caps_lock", 1, 0)
		return answer[1]
	end,
	["a roll is being replayed"] = function(attempt)
		local state = rolling()
		return attempt(state)
	end,
	["a navigation key outlives its layer"] = function(attempt)
		local state = plain_pair({ tap_holds = { caps_lock = { hold_layer = "nav", time_activation_seconds = 0.3 } },
			nav_layer = { [KEY_J] = { mods = {}, keys = { KEY_LEFT } } } })
		state:send("caps_lock", 1, 0)
		state:send(KEY_J, 1, 10)
		state:send("caps_lock", 0, 20)
		return attempt(state)
	end,
	["a layer key is held"] = function(attempt)
		local state = plain_pair({ tap_holds = { caps_lock = { hold_layer = "nav", time_activation_seconds = 0.3 } } })
		state:send("caps_lock", 1, 0)
		return attempt(state)
	end,
}

local function activate(state) return state.native:activate() end
local function configure(state)
	return state.native:configure(state.options, state.buffered, nil, state.rolls)
end
local function switch_off(state) return state.native:set_tap_holds_enabled(false) end

--- What the pair of two keys runs, on an engine at rest.
local function pair_action(state, first, second)
	state:send(first, 1, 0)
	local _, action = state:send(second, 1, 10)
	return action
end




helpers.describe("pair engine lifecycle: it waits for a quiet moment", function()

	for reason, at_moment in pairs(BUSY) do
		helpers.it("restarts and reconfigures nothing while " .. reason, function()
			helpers.assert_eq(at_moment(activate), false, "a restart waits")
			helpers.assert_eq(at_moment(configure), false, "a configuration waits")
		end)
	end

	for _, reason in ipairs({ "a pair's action runs", "a pair's output is not written", "a roll is being replayed",
		"a navigation key outlives its layer", "a layer key is held" }) do
		helpers.it("keeps the tap-holds on while " .. reason, function()
			helpers.assert_eq(BUSY[reason](switch_off), false)
		end)
	end

	helpers.it("accepts all three once nothing is under way", function()
		for _, attempt in ipairs({ activate, configure, switch_off }) do
			helpers.assert_eq(attempt(plain_pair()), true)
			local state, journal = rolling()
			local step, reason = journal.next()
			helpers.assert_nil(step)
			helpers.assert_eq(reason, "done")
			helpers.assert_eq(attempt(state), true, "the roll is over")
		end
	end)

end)




helpers.describe("pair engine lifecycle: configuration", function()

	helpers.it("runs the new pairs and forgets the old ones", function()
		local state = plain_pair()
		local selected = Fixture.options(state, { taps = { [OTHER] = "paste" } })
		helpers.assert_true(state.native:configure(selected))
		helpers.assert_eq(pair_action(state, "left_shift", "space"), "paste")
		local again = plain_pair()
		again.native:configure(selected)
		helpers.assert_nil(pair_action(again, "caps_lock", "tab"))
	end)

	helpers.it("applies the projection given with the new pairs", function()
		local state = plain_pair()
		local selected = Fixture.options(state, { taps = { [OTHER] = "paste" } })
		helpers.assert_true(state.native:configure(selected, nil, { taps = { [OTHER] = "none" } }))
		helpers.assert_nil(pair_action(state, "left_shift", "space"))
	end)

	helpers.it("refuses an owner without its proofs and keeps the pairs", function()
		local state = plain_pair()
		local proof = function() return nil end
		local function refused(selected)
			local called, answer = pcall(state.native.configure, state.native, selected)
			return called and answer == false
		end
		helpers.assert_true(refused(nil), "no configuration")
		helpers.assert_true(refused("pairs"), "a configuration that is a text")
		helpers.assert_true(refused({ keys = {}, capture = proof }), "no action proof")
		helpers.assert_true(refused({ keys = {}, capture_action = proof }), "no runtime proof")
		helpers.assert_eq(pair_action(state, "caps_lock", "tab"), "copy")
	end)

	helpers.it("keeps the roll ports and the pairs when the new ports are missing or broken", function()
		local state = plain_pair({ buffered = true, roll = true })
		local selected = Fixture.options(state, { taps = { [OTHER] = "paste" }, capture = function() return nil end })
		helpers.assert_eq(state.native:configure(selected, state.buffered, nil, nil), false, "the ports are missing")
		helpers.assert_eq(state.native:configure(selected, state.buffered, nil, { current = function() return true end }), false,
			"the ports are broken")
		helpers.assert_eq(pair_action(state, "caps_lock", "tab"), "copy", "the old owner still answers")
	end)

end)




helpers.describe("pair engine lifecycle: tap-holds switched off and on", function()

	helpers.it("lets a key through while off and holds it again once on", function()
		local state = plain_pair({ tap_holds = { caps_lock = Fixture.caps_lock() } })
		helpers.assert_true(state.native:set_tap_holds_enabled(false))
		helpers.assert_eq(state:send("caps_lock", 1, 0), "pass")
		helpers.assert_eq(state:send("caps_lock", 0, 10), "pass")
		helpers.assert_true(state.native:set_tap_holds_enabled(true))
		helpers.assert_eq(state:send("caps_lock", 1, 100), "29:1")
	end)

	helpers.it("says which keys it may take", function()
		local state = plain_pair()
		helpers.assert_eq(state.native:handles(Fixture.CODES.caps_lock), true, "a key of the catalogue")
		helpers.assert_eq(state.native:handles(KEY_J), false, "a letter")
	end)

end)




helpers.describe("pair engine lifecycle: delivery", function()

	for _, reason in ipairs({ "an output is being written", "a pair's action runs", "a key is being decided" }) do
		helpers.it("starts no delivery while " .. reason, function()
			local token = BUSY[reason](function(state) return state.native:begin_delivery({}) or "refused" end)
			helpers.assert_eq(token, "refused")
		end)
	end

	helpers.it("delivers a retirement's own rows and no others", function()
		local state = plain_pair()
		local rows = state.native:release_all()
		helpers.assert_nil(state.native:begin_delivery({}), "foreign rows")
		local token = state.native:begin_delivery(rows)
		helpers.assert_true(token ~= nil)
		helpers.assert_eq(state.native:ack_retirement(true, rows), false, "not before the end of the delivery")
		helpers.assert_true(state.native:end_delivery(token))
		helpers.assert_true(state.native:ack_retirement(true, rows))
	end)

	helpers.it("ends a delivery with its own token only", function()
		local state = plain_pair()
		helpers.assert_eq(state.native:end_delivery({}), false, "none is under way")
		helpers.assert_eq(state.native:end_delivery(nil), false)
		local token = state.native:begin_delivery({})
		helpers.assert_eq(state.native:end_delivery({}), false, "a foreign token")
		helpers.assert_eq(state.native:end_delivery(nil), false, "no token")
		helpers.assert_eq(state.native:end_delivery(token), true)
		helpers.assert_eq(state.native:end_delivery(token), false, "it ended already")
	end)

	helpers.it("reports a delivery overtaken by a retirement", function()
		local state = plain_pair()
		local token = state.native:begin_delivery({})
		state.native:release_all()
		helpers.assert_eq(state.native:end_delivery(token), false)
	end)

end)
