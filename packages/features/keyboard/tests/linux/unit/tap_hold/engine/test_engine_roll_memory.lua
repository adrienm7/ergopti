--- tests/unit/keyboard/tap_hold/engine/test_engine_roll_memory.lua

--- ==============================================================================
--- MODULE: What the Roll Capture Keeps in Memory (Linux)
--- DESCRIPTION:
--- The pair engine gives the tap-hold engine two functions that keep the press
--- of an undecided key, and both lead back to that engine. Held in a table by
--- that same engine, they kept every engine a configuration reload replaced. The
--- engine in use must keep them, a replaced one must be freed with them, and
--- functions installed over others must free the first ones.
--- ==============================================================================

local helpers = require("tests.helpers")
local Engine = require("tap_hold.engine.engine")
local Fixture = require("tests.unit.keyboard.combination_engine_fixture")

local UP, DOWN = 0, 1
local SPACE_ROLL = { space = { hold_modifier = "shift", time_activation_seconds = 0.3 } }

local function rolling_pair()
	return Fixture.new({ tap_holds = SPACE_ROLL, roll_keys = { "space" }, buffered = true, roll = true })
end

--- An engine whose capture and proof lead back to it, as the pair engine's do.
--- `held` receives the capture without keeping it.
local function install(engine, held)
	local tokens = {}
	local function capture(code)
		tokens[#tokens + 1] = { code = code, engine = engine }
		return tokens[#tokens]
	end
	held[capture] = true
	return engine:set_roll_origin_capture(capture, function(token) return token.engine == engine end)
end

local function watched() return setmetatable({}, { __mode = "k" }) end

local function count_after_collection(seen)
	-- Twice: the first pass only marks what a weak table held.
	collectgarbage()
	collectgarbage()
	local count = 0
	for _ in pairs(seen) do count = count + 1 end
	return count
end




helpers.describe("roll capture memory: a replaced engine is freed, the one in use keeps its capture", function()

	helpers.it("frees each engine the next configuration replaced (roll-capture-leak)", function()
		local pair_engines, tap_hold_engines = watched(), watched()
		for _ = 1, 3 do
			local state = rolling_pair()
			state:send("space", DOWN, 0)
			pair_engines[state.native], tap_hold_engines[state.base] = true, true
		end
		helpers.assert_eq(count_after_collection(pair_engines), 0, "every reload would keep a pair engine")
		helpers.assert_eq(count_after_collection(tap_hold_engines), 0, "and its tap-hold engine")
	end)

	helpers.it("still keeps, types and commits a Space after two collections (roll-capture-leak)", function()
		local state = rolling_pair()
		for index = 1, 2 do
			count_after_collection({})
			helpers.assert_eq((state:send("space", DOWN, index * 1000)), "", "Space waits for its release")
			helpers.assert_eq(#state.tokens, index, "its press is captured")
			count_after_collection({})
			local _, _, journal = state:send("space", UP, index * 1000 + 50)
			local step = journal.next()
			helpers.assert_eq(Fixture.text(step.rows), "57:1 57:0")
			helpers.assert_eq(step.buffered, state.tokens[index], "it is delivered as the press captured")
			helpers.assert_true(step.ack(true))
			helpers.assert_true(step.finish(Fixture.receipt()), "and committed")
			helpers.assert_eq(select(2, journal.next()), "done")
		end
		helpers.assert_eq(state.base:take_roll_origins(), {}, "no press is owed")
	end)

	helpers.it("keeps only the last capture installed, and a refused one changes nothing (roll-capture-leak)", function()
		local engine = Engine.new({ keys = SPACE_ROLL, roll_keys = { "space" }, tap_min_ms = 0, lone_tap_max_ms = 0,
			one_shot_timeout_ms = 1000 })
		local first, second = watched(), watched()
		helpers.assert_true(install(engine, first))
		helpers.assert_true(install(engine, second))
		helpers.assert_eq(count_after_collection(first), 0, "the replaced capture is freed")
		helpers.assert_eq(engine:set_roll_origin_capture(nil, nil), false)
		helpers.assert_eq(count_after_collection(second), 1, "the capture in use is not")
		engine:process(Fixture.CODES.space, DOWN, 0)
		local _, _, _, journal = engine:process(Fixture.CODES.space, UP, 50)
		helpers.assert_eq(journal[1].origin.code, Fixture.CODES.space, "it still names the press")
	end)

end)
