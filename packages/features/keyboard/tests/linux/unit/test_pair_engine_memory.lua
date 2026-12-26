--- tests/unit/keyboard/test_pair_engine_memory.lua

--- ==============================================================================
--- MODULE: The Pair Engine Keeps Nothing It Is Done With
--- DESCRIPTION:
--- Two private tables name what the pair engine issued: its frames and itself.
--- Their keys were weak, but each value led back to its own key, and Lua frees no
--- such pair: every typed Space with a hold kept about five kilobytes for the
--- session, and every configuration reload a whole engine. The driver runs for
--- days, so what is delivered or replaced must be freed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.combination_engine_fixture")

local PAIR = "caps_lock_then_tab"
local UP, DOWN = 0, 1

--- A set that does not keep its members.
local function watched() return setmetatable({}, { __mode = "k" }) end

local function assert_freed(seen, message)
	-- Twice: the first pass only marks what a finalizer or a weak table held.
	collectgarbage()
	collectgarbage()
	helpers.assert_nil(next(seen), message)
end

--- Types one Space through its roll and returns the frame it was delivered by.
local function type_space(state, at_ms)
	state:send("space", DOWN, at_ms)
	local _, _, journal = state:send("space", UP, at_ms + 50)
	local step = assert(journal.next())
	assert(step.ack(true) and step.finish(Fixture.receipt()))
	assert(select(2, journal.next()) == "done")
	return step
end




helpers.describe("pair engine memory: nothing delivered or replaced is kept", function()

	helpers.it("frees the frame of a typing key once it is delivered (pair-frame-leak)", function()
		local state = Fixture.new({ tap_holds = { space = { hold_modifier = "shift", time_activation_seconds = 0.3 } },
			roll_keys = { "space" }, buffered = true, roll = true })
		local seen = watched()
		for index = 1, 3 do seen[type_space(state, index * 1000)] = true end
		state.tokens = {}
		assert_freed(seen, "every Space typed would stay in memory")
	end)

	helpers.it("frees the frame of a pair once it is delivered (pair-frame-leak)", function()
		local state, seen = Fixture.new({ taps = { [PAIR] = "copy" } }), watched()
		state:settle("caps_lock", DOWN, 0)
		seen[select(3, state:settle("tab", DOWN, 10))] = true
		assert_freed(seen, "every pair struck would stay in memory")
	end)

	helpers.it("frees an engine the next configuration replaced (pair-engine-leak)", function()
		local seen = watched()
		for _ = 1, 3 do seen[Fixture.new({ taps = { [PAIR] = "copy" } }).native] = true end
		assert_freed(seen, "every reload would keep a whole engine")
	end)

	helpers.it("keeps the engine and the frame in use (pair-engine-leak)", function()
		local Native = require("keyboard.engine.keys.combination_engine")
		local state = Fixture.new({ taps = { [PAIR] = "one_shot_shift" } })
		state:settle("caps_lock", DOWN, 0)
		local _, action, frame = state:settle("tab", DOWN, 10)
		collectgarbage()
		collectgarbage()
		local receipt = Native.capture_input_owner(state.native)
		helpers.assert_true(Native.input_owner_current(receipt), "the engine in use still names itself")
		local guard
		frame.run(function() guard = Native.capture_input_guard(receipt, frame, action) end, Fixture.receipt())
		helpers.assert_eq(guard(), true, "and so does the frame under way")
	end)

end)
