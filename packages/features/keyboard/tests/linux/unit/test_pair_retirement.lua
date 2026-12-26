--- tests/unit/keyboard/test_pair_retirement.lua

--- ==============================================================================
--- MODULE: Retiring the Pair Engine
--- DESCRIPTION:
--- Whatever interrupts the pairs (a pause, a source that changed, an event at
--- the wrong moment) ends in one retirement: every key the engine holds goes up
--- once, the original presses it kept are handed back, and nothing runs until
--- the hook says the releases are written. The engine then lets every key
--- through, with no pair, until it is started again.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.combination_engine_fixture")

local PAIR, OTHER = "caps_lock_then_tab", "left_shift_then_space"
local UP, DOWN = 0, 1
local KEY_A = 30
local CHORD_DELAY_MS = 50

local function session(spec)
	spec = spec or {}
	spec.taps = spec.taps or { [PAIR] = "copy" }
	return Fixture.new(spec)
end

--- Runs `body` on an engine where CapsLock and Tab struck together copy.
local function with_chord(body, spec)
	Fixture.with_chord_settings(function(module)
		spec = spec or {}
		spec.module, spec.buffered, spec.chords = module, true, { [PAIR] = "copy" }
		spec.chord_settings = { simultaneous_threshold_ms = CHORD_DELAY_MS, combo_symmetric = false }
		body(Fixture.new(spec))
	end)
end

--- Retires the engine and says the releases are written.
local function retire(state)
	local rows = state.native:release_all()
	assert(state.native:ack_retirement(true, rows) == true, "the retirement must be acknowledged")
	return Fixture.text(rows)
end




helpers.describe("pair retirement: an event at the wrong moment", function()

	--- What an event does when it arrives at that moment.
	local function assert_retired(state, text, frame)
		helpers.assert_eq(text, "29:0", "Ctrl goes up")
		helpers.assert_true(frame.owned)
		helpers.assert_eq(frame.replay, false, "the event is not typed again")
		helpers.assert_eq(frame.orphans, {}, "no press was kept")
		helpers.assert_eq(state.native:activate(), false, "nothing restarts before the release is written")
	end

	helpers.it("retires on a key read while the pair's output is not written", function()
		local state = session()
		state:send("caps_lock", DOWN, 0)
		state:send("tab", DOWN, 10)
		local text, _, frame = state:send(KEY_A, DOWN, 20)
		assert_retired(state, text, frame)
	end)

	helpers.it("retires on a key read while the pair's action runs", function()
		local state = session({ holds = { [PAIR] = "shift" } })
		state:send("caps_lock", DOWN, 0)
		state:settle("tab", DOWN, 10)
		local _, _, frame = state:settle("tab", UP, 50)
		local text, inner
		assert(frame.run(function() text, _, inner = state:send(KEY_A, DOWN, 60) end, Fixture.receipt()))
		helpers.assert_eq(text, "", "Shift and Ctrl were lifted for the action")
		helpers.assert_true(inner.owned)
		helpers.assert_eq(select(2, frame.restore(Fixture.receipt())), nil, "and do not come back")
	end)

	helpers.it("retires on a key read while an output is being written", function()
		local state = session()
		state:send("caps_lock", DOWN, 0)
		state.native:begin_delivery({})
		local text, _, frame = state:send(KEY_A, DOWN, 20)
		assert_retired(state, text, frame)
	end)

end)




helpers.describe("pair retirement: its acknowledgment", function()

	helpers.it("accepts one acknowledgment of its own rows", function()
		local state = session()
		state:send("caps_lock", DOWN, 0)
		helpers.assert_eq(state.native:ack_retirement(true), false, "nothing is retired")
		local rows = state.native:release_all()
		helpers.assert_eq(state.native:release_all(), rows, "asked twice, the same rows")
		helpers.assert_eq(state.native:ack_retirement(false, rows), false)
		helpers.assert_eq(state.native:ack_retirement(nil, rows), false)
		helpers.assert_eq(state.native:ack_retirement(true, {}), false, "foreign rows")
		helpers.assert_eq(state.native:ack_retirement(true, rows), true)
		helpers.assert_eq(state.native:ack_retirement(true, rows), false, "once")
	end)

	helpers.it("waits for the action and the event under way before it is settled", function()
		local state = session({ tap_holds = {} })
		state:send("caps_lock", DOWN, 0)
		local _, _, frame = state:settle("tab", DOWN, 10)
		local during
		frame.run(function()
			state.native:release_all()
			during = state.native:ack_retirement(true)
		end, Fixture.receipt())
		helpers.assert_eq(during, false)
		helpers.assert_eq(state.native:ack_retirement(true), true)
		local nested
		local deciding
		deciding = session({ capture = function()
			deciding.native:release_all()
			nested = deciding.native:ack_retirement(true)
		end })
		deciding:send("caps_lock", DOWN, 0)
		helpers.assert_eq(nested, false)
	end)

	helpers.it("settles through the frame it gave", function()
		local state = session()
		state:send("caps_lock", DOWN, 0)
		state.runtime = false
		local _, _, frame = state:send(KEY_A, DOWN, 10)
		local rows, successor = frame.restore(Fixture.receipt())
		helpers.assert_eq(rows, {}, "a retired engine restores nothing")
		helpers.assert_nil(successor)
		helpers.assert_eq(frame.ack(false), false)
		helpers.assert_eq(frame.ack(true), true)
	end)

	helpers.it("takes no key until its release is written", function()
		local state = session()
		state.native:release_all()
		helpers.assert_eq((state:send("caps_lock", DOWN, 0)), "")
		helpers.assert_true(state.native:ack_retirement(true))
		helpers.assert_eq(state.native:activate(), true, "the key was not held in secret")
	end)

end)




helpers.describe("pair retirement: afterwards", function()

	helpers.it("keeps the tap-holds and runs no pair until it starts again", function()
		local state = session()
		retire(state)
		helpers.assert_eq((state:send("caps_lock", DOWN, 0)), "29:1", "the tap-hold still works")
		local text, action = state:send("tab", DOWN, 10)
		helpers.assert_eq(text, "pass")
		helpers.assert_nil(action)
		state:send("tab", UP, 20)
		state:send("caps_lock", UP, 30)
		helpers.assert_true(state.native:activate())
		state:send("caps_lock", DOWN, 100)
		helpers.assert_eq(select(2, state:send("tab", DOWN, 110)), "copy")
	end)

	helpers.it("forgets which keyboard held what", function()
		local state = session({ taps = { [PAIR] = "copy", [OTHER] = "paste" } })
		state:send("caps_lock", DOWN, 0, "first")
		state:send("caps_lock", DOWN, 10, "second")
		state:send("tab", DOWN, 20, "first")
		retire(state)
		helpers.assert_true(state.native:activate())
		state:send("left_shift", DOWN, 100, "second")
		helpers.assert_eq(select(2, state:send("space", DOWN, 110, "second")), "paste")
	end)

	helpers.it("lifts once a key both the engine and the unwritten output hold", function()
		local state = session({ holds = { [PAIR] = "shift" }, taps = {} })
		state:send("caps_lock", DOWN, 0)
		state:send("tab", DOWN, 10)
		helpers.assert_eq(Fixture.text(state.native:release_all()), "42:0 29:0")
	end)

	helpers.it("lifts a key whose release was not written", function()
		local state = session()
		state:send("caps_lock", DOWN, 0)
		helpers.assert_eq((state:send("tab", DOWN, 10)), "29:0")
		helpers.assert_eq(Fixture.text(state.native:release_all()), "29:0")
	end)

end)




helpers.describe("pair retirement: the presses it kept", function()

	helpers.it("hands back the first key of a chord still waiting", function()
		with_chord(function(state)
			helpers.assert_eq((state:send("caps_lock", DOWN, 0)), "", "CapsLock waits for Tab")
			local _, _, frame = state:send(KEY_A, DOWN, 10, nil, Fixture.GENERATION + 1)
			helpers.assert_eq(#frame.orphans, 1)
			helpers.assert_eq(frame.orphans[1], state.tokens[1])
		end)
	end)

	helpers.it("hands back both keys of a chord, each once", function()
		with_chord(function(state)
			state:send("caps_lock", DOWN, 0)
			local _, action = state:settle("tab", DOWN, 10)
			helpers.assert_eq(action, "copy")
			state.token_current = false
			local _, _, frame = state:send("tab", UP, 60)
			helpers.assert_eq(#frame.orphans, 2)
			helpers.assert_true(frame.orphans[1] == state.tokens[1] and frame.orphans[2] == state.tokens[2])
		end)
	end)

	helpers.it("hands back the keys of a typing roll", function()
		local state = Fixture.new({ tap_holds = { space = { hold_modifier = "shift", time_activation_seconds = 0.3 } },
			roll_keys = { "space" }, buffered = true, roll = true })
		state:send("space", DOWN, 0)
		state:send(KEY_A, DOWN, 10)
		state.native:begin_delivery({})
		local _, _, frame = state:send(KEY_A, UP, 20)
		local handed = {}
		for _, token in ipairs(frame.orphans) do handed[token] = true end
		helpers.assert_eq(#frame.orphans, 2)
		helpers.assert_true(handed[state.tokens[1]] and handed[state.tokens[2]])
	end)

	helpers.it("hands back once a press that served a chord and a roll", function()
		with_chord(function(state)
			local shared = {}
			state.buffered.capture_buffered_input = function() return shared end
			state:send("caps_lock", DOWN, 0)
			state:settle("tab", DOWN, 10)
			state:send("space", DOWN, 20)
			helpers.assert_true(state.base.undecided ~= nil, "Space is kept by the roll")
			state.native:begin_delivery({})
			local _, _, frame = state:send(KEY_A, DOWN, 30)
			helpers.assert_eq(#frame.orphans, 1)
		end, { roll = true, tap_holds = { space = { hold_modifier = "shift", time_activation_seconds = 0.3 } }, roll_keys = { "space" } })
	end)

	helpers.it("forgets a roll retired in the middle of its replay", function()
		local state = Fixture.new({ tap_holds = { space = { hold_modifier = "shift", time_activation_seconds = 0.3 } },
			roll_keys = { "space" }, buffered = true, roll = true })
		state:send("space", DOWN, 0)
		local _, _, journal = state:send("space", UP, 50)
		helpers.assert_true(journal.next() ~= nil, "a step is out")
		retire(state)
		helpers.assert_eq(state.native:activate(), true, "nothing of the roll is left")
		helpers.assert_eq((state:send("space", DOWN, 100)), "", "and the next Space rolls")
	end)

end)




helpers.describe("pair retirement: a chord or a letter it interrupted", function()

	helpers.it("forgets a waiting chord when the engine starts again or is configured", function()
		for _, restart in ipairs({ "activate", "configure" }) do
			with_chord(function(state)
				state:send("caps_lock", DOWN, 0)
				helpers.assert_eq(state.native[restart](state.native, state.options, state.buffered), true)
				if restart == "activate" then
					helpers.assert_eq((state:send(KEY_A, DOWN, 10)), "pass", "the letter ends no old chord")
				end
			end)
		end
	end)

	helpers.it("starts a chord once a letter held at the retirement is forgotten", function()
		with_chord(function(state)
			state:send(KEY_A, DOWN, 0)
			helpers.assert_eq((state:send("caps_lock", DOWN, 10)), "29:1", "no chord under a letter")
			retire(state)
			helpers.assert_true(state.native:activate())
			helpers.assert_eq((state:send("caps_lock", DOWN, 100)), "", "CapsLock waits for Tab again")
		end)
	end)

end)




helpers.describe("pointer activity under the pairs", function()

	helpers.it("ends a waiting chord at once, and its key taps nothing", function()
		with_chord(function(state)
			state:send("caps_lock", DOWN, 100)
			helpers.assert_eq(state.native:tick(100), {}, "the chord still has its delay")
			state.native:activity()
			local due = state.native:tick(100)
			helpers.assert_eq(#due, 1)
			helpers.assert_eq(Fixture.text(due[1].owned_rows), "29:1", "CapsLock is held under the click")
			helpers.assert_true(due[1].frame.ack(true))
			helpers.assert_eq((state:settle("caps_lock", UP, 150)), "29:0", "no Enter after a click")
		end)
	end)

	helpers.it("makes a held pair a hold", function()
		local state = session({ holds = { [PAIR] = "shift" } })
		state:send("caps_lock", DOWN, 0)
		state:settle("tab", DOWN, 10)
		state.native:activity()
		helpers.assert_nil(select(2, state:send("tab", UP, 50)), "Shift was held for the click")
	end)

	helpers.it("makes a held first key a hold, before any pair and during one", function()
		for _, runtime in ipairs({ true, false }) do
			local state = session()
			state.runtime = runtime
			state:send("caps_lock", DOWN, 0)
			state.native:activity()
			helpers.assert_eq((state:send("caps_lock", UP, 50)), "29:0")
		end
	end)

end)
