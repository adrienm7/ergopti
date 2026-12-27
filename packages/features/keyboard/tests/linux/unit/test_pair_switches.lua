--- tests/unit/keyboard/test_pair_switches.lua

--- ==============================================================================
--- MODULE: When the Pairs Follow Their Switches
--- DESCRIPTION:
--- The pairs stop with the proof of their owner, with the connection of the
--- keyboard and with the AI switch. A switch turned while a key is down applies
--- once every key is up: rebuilding the pairs under a held key would lose the
--- release it owes. A keyboard that is unplugged releases what the pairs held.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.combination_engine_fixture")

local COPY, PREDICT = "caps_lock_then_tab", "left_shift_then_space"
local PREDICT_ACTION = "llm_generate_prediction"
local UP, DOWN, REPEAT = 0, 1, 2
local KEY_A, KEY_Q, KEY_5 = 30, 16, 6

local function session(spec)
	spec = spec or {}
	spec.tap_holds = spec.tap_holds or {}
	spec.taps = { [COPY] = "copy", [PREDICT] = PREDICT_ACTION }
	return Fixture.new(spec)
end

--- What the AI pair runs, struck and released.
local function ai_pair(state, at_ms)
	state:settle("left_shift", DOWN, at_ms)
	local _, action = state:settle("space", DOWN, at_ms + 10)
	state:settle("space", UP, at_ms + 20)
	state:settle("left_shift", UP, at_ms + 30)
	return action
end

--- Turns the AI on while `hold` keeps something down, then releases it.
local function switched_while(hold, release)
	local during, after
	Fixture.with_ai(false, function(switch)
		local state = session({ tap_holds = { delete = { hold_modifier = "ctrl", time_activation_seconds = 0.3 } } })
		helpers.assert_nil(ai_pair(state, 0), "the AI is off")
		hold(state)
		switch.enabled = true
		during = ai_pair(state, 200)
		release(state)
		after = ai_pair(state, 400)
	end)
	return during, after
end




helpers.describe("pairs and the AI switch: applied with every key up", function()

	helpers.it("follows the switch both ways with no reload", function()
		Fixture.with_ai(true, function(switch)
			local state = session()
			helpers.assert_eq(ai_pair(state, 0), PREDICT_ACTION)
			switch.enabled = false
			helpers.assert_nil(ai_pair(state, 100))
			switch.enabled = true
			helpers.assert_eq(ai_pair(state, 200), PREDICT_ACTION)
		end)
	end)

	helpers.it("runs a pair of another kind whatever the switch says", function()
		for _, enabled in ipairs({ true, false }) do
			Fixture.with_ai(enabled, function()
				local state = session()
				state:send("caps_lock", DOWN, 0)
				helpers.assert_eq(select(2, state:send("tab", DOWN, 10)), "copy")
			end)
		end
	end)

	helpers.it("builds pairs that only hold", function()
		Fixture.with_ai(false, function()
			local state = Fixture.new({ tap_holds = {}, holds = { [COPY] = "shift" } })
			state:send("caps_lock", DOWN, 0)
			helpers.assert_eq(state:send("tab", DOWN, 10), "42:1")
		end)
	end)

	local function virtual(value)
		return function(state)
			state.native:process(Fixture.CODES.delete, value, 100, { ready = true, physical = false,
				source = Fixture.SOURCE, generation = Fixture.GENERATION })
		end
	end
	for name, case in pairs({
		["a letter"] = { function(state) state:send(KEY_A, DOWN, 100) end, function(state) state:send(KEY_A, UP, 300) end },
		["a letter that repeats"] = { function(state)
			state:send(KEY_A, DOWN, 100)
			state:send(KEY_A, REPEAT, 110)
		end, function(state) state:send(KEY_A, UP, 300) end },
		["a key of a pair"] = { function(state) state:send("caps_lock", DOWN, 100) end,
			function(state) state:send("caps_lock", UP, 300) end },
		["a hold pressed by no keyboard"] = { virtual(DOWN), virtual(UP) },
		["one of two keys whose keyboards end alike"] = { function(state)
			state:send(KEY_Q, DOWN, 100, "kbd")
			state:send(KEY_5, DOWN, 110, "kbd1")
			state:send(KEY_5, UP, 120, "kbd1")
		end, function(state) state:send(KEY_Q, UP, 300, "kbd") end },
	}) do
		helpers.it("waits for the release of " .. name, function()
			local during, after = switched_while(case[1], case[2])
			helpers.assert_nil(during, "the pairs stay as they were while it is down")
			helpers.assert_eq(after, PREDICT_ACTION, "and follow the switch after")
		end)
	end

	helpers.it("reads the switch when the pairs are first allowed", function()
		Fixture.with_ai(false, function(switch)
			local state = session()
			state.runtime = nil
			state:send(KEY_A, DOWN, 0)
			switch.enabled = true
			state.runtime = true
			helpers.assert_eq(ai_pair(state, 100), PREDICT_ACTION, "the letter is still down")
			switch.enabled = false
			helpers.assert_eq(ai_pair(state, 200), PREDICT_ACTION, "and keeps the pairs as built")
		end)
	end)

end)




helpers.describe("pairs and their owner's proof", function()

	helpers.it("types plain tap-holds while the proof is refused", function()
		for _, refused in ipairs({ false, "yes", 1 }) do
			local state = session({ tap_holds = { caps_lock = Fixture.caps_lock() } })
			state.runtime = refused
			helpers.assert_eq(state:send("caps_lock", DOWN, 0), "29:1")
			local text, action, frame = state:send("tab", DOWN, 10)
			helpers.assert_eq(text, "pass")
			helpers.assert_nil(action)
			helpers.assert_nil(frame)
		end
	end)

	helpers.it("trusts only a function that answered without an error", function()
		local yes = function() return true end
		for name, capture in pairs({
			["a callable object"] = function() return setmetatable({}, { __call = yes }) end,
			["a function thrown as an error"] = function() error(yes) end,
			["a proof that raises"] = function() return function() error("the source is gone") end end,
		}) do
			local state = session({ capture = capture })
			state:send("caps_lock", DOWN, 0)
			helpers.assert_nil(select(2, state:send("tab", DOWN, 10)), name)
			local acting = session({ capture_action = capture })
			acting:send("caps_lock", DOWN, 0)
			helpers.assert_nil(select(2, acting:send("tab", DOWN, 10)), name .. " for the action")
		end
	end)

	helpers.it("releases everything once the proof is withdrawn", function()
		local state = session({ tap_holds = { caps_lock = Fixture.caps_lock() } })
		state:send("caps_lock", DOWN, 0)
		state.runtime = false
		local text, action, frame = state:send(KEY_A, DOWN, 10)
		helpers.assert_eq(text, "29:0")
		helpers.assert_nil(action)
		helpers.assert_true(frame.replay, "the letter is typed after the release")
		helpers.assert_true(frame.ack(true))
		helpers.assert_eq(state:send(KEY_A, DOWN, 20), "pass")
	end)

	helpers.it("lets a second keyboard press a key the first let go under a refused proof", function()
		local state = session({ tap_holds = { caps_lock = Fixture.caps_lock() } })
		state.runtime = nil
		state:send("caps_lock", DOWN, 0, "first")
		state:send("caps_lock", UP, 10, "first")
		helpers.assert_eq(state:send("caps_lock", DOWN, 20, "second"), "29:1")
	end)

	helpers.it("still sees a key on two keyboards under a refused proof", function()
		local state = session({ tap_holds = { delete = { hold_modifier = "shift", time_activation_seconds = 0.3 } }, roll_keys = { "delete" } })
		state.runtime = nil
		state:send("caps_lock", DOWN, 0, "first")
		state:send("delete", DOWN, 10, "first")
		state:send("caps_lock", DOWN, 20, "second")
		helpers.assert_eq((state:send("delete", UP, 30, "first")):find("111:1", 1, true), nil, "Delete was used with another key")
	end)

end)




helpers.describe("pairs and a keyboard that connects again", function()

	local LATER = Fixture.GENERATION + 1

	helpers.it("retires what the earlier connection holds", function()
		local state = session({ tap_holds = { caps_lock = Fixture.caps_lock() } })
		state:send("caps_lock", DOWN, 0)
		local text, _, frame = state:send(KEY_A, DOWN, 10, nil, LATER)
		helpers.assert_eq(text, "29:0")
		helpers.assert_true(frame.replay)
	end)

	helpers.it("follows the connection with roll ports even while the pairs are refused", function()
		local state = session({ buffered = true, roll = true })
		state.runtime = nil
		for at_ms = 0, 10, 10 do helpers.assert_eq(state:send(KEY_A, at_ms == 0 and DOWN or UP, at_ms), "pass") end
		local text, _, frame = state:send(KEY_A, DOWN, 20, nil, LATER)
		helpers.assert_eq(text, "")
		helpers.assert_true(frame ~= nil and frame.owned, "the later connection retires the engine")
	end)

	helpers.it("types on without roll ports while the pairs are refused", function()
		local state = session()
		state.runtime = nil
		state:send(KEY_A, DOWN, 0)
		local text, _, frame = state:send(KEY_A, UP, 10, nil, LATER)
		helpers.assert_eq(text ~= nil and frame == nil, true, "nothing was held for the earlier connection")
	end)

end)
