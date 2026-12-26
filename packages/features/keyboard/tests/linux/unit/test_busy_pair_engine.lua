--- tests/unit/keyboard/test_busy_pair_engine.lua

--- ==============================================================================
--- MODULE: Keys While The Pair Engine Is Busy
--- DESCRIPTION:
--- Rows on their way, an action running, a retirement nobody acknowledged: what
--- happens to a key struck meanwhile, and to the clock. The AI switch is another
--- moment the pairs change without a reload.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.keyboard.combination_engine_desk")

local assert_eq = helpers.assert_eq
local CAPS, TAB, SPACE, RCTRL, A = Desk.CAPS, Desk.TAB, Desk.SPACE, Desk.RCTRL, Desk.A
local LATE = Desk.THRESHOLD + 1

-- Right Ctrl holds Shift only past 50 ms, which the clock presses.
local function slow_engine()
	return { keys = { right_ctrl = { tap_action = "one_shot_shift", time_activation_seconds = 0.05 },
		space = { tap_action = "", hold_modifier = "ctrl", time_activation_seconds = 0.3 } }, roll_keys = { "space" },
		key_text = function() end, plan_text = function() end, one_shot_result = function() end }
end

--- @return table What the caller reads of an answer.
local function read(answer)
	return { answer.text, answer.action, answer.frame and answer.frame.replay, answer.frame and #(answer.frame.orphans or {}) }
end

local function key_cases()
	helpers.it("lets go of everything for a key struck before the last rows are acknowledged", function()
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 0)
			desk.key(TAB, 1, 40)
			assert_eq(read(desk.key(TAB, 0, 50)), { "", nil, false, 2 })
		end)
		Desk.with({ options = { chords = { tab_then_caps_lock = "copy" } } }, function(desk)
			desk.key(TAB, 1, 0)
			assert_eq(desk.key(A, 1, LATE).text, "15:1")
			assert_eq(Desk.spell(desk.pairs:release_all()), "15:0", "a row that may be out is let go of")
		end)
	end)

	helpers.it("lets go of everything for a key struck while rows are on their way", function()
		Desk.with({}, function(desk)
			assert_eq(type(desk.pairs:begin_delivery()), "table")
			assert_eq(read(desk.key(CAPS, 1, 0)), { "", nil, false, 0 })
			assert_eq(#desk.tokens, 0, "the key is not kept waiting")
		end)
	end)

	helpers.it("lets go of everything for a key that moves while the action runs", function()
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 0)
			local frame, inside = desk.key(TAB, 1, 40).frame, nil
			frame.ack(true)
			frame.run(function() inside = read(desk.key(TAB, 0, 50)) end, Desk.receipt())
			assert_eq(inside, { "", nil, false, 2 })
		end)
	end)

	helpers.it("answers the same rows until the retirement is acknowledged, then lets keys through", function()
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 0)
			local rows = desk.pairs:release_all()
			local answer = desk.key(TAB, 1, 40)
			assert_eq({ rawequal(answer.rows, rows), read(answer) }, { true, { "", nil, false, 1 } })
			assert_eq(answer.frame.ack(true), true)
			for _, event in ipairs({ { CAPS, 1 }, { TAB, 1 }, { TAB, 0 }, { CAPS, 0 } }) do
				local after = desk.key(event[1], event[2], 100)
				assert_eq({ after.action, after.frame }, { nil, nil })
			end
			assert_eq(#desk.tokens, 1, "no pair until the engine is activated again")
			desk.pairs:activate()
			desk.key(CAPS, 1, 200)
			assert_eq(desk.key(TAB, 1, 210).action, "copy")
		end)
	end)
end

local function key_more_cases()
	helpers.it("lets go of everything when a key arrives from inside the hook's own look", function()
		Desk.with({}, function(desk)
			local inside
			desk.on_capture = function()
				desk.on_capture = nil
				inside = read(desk.key(A, 1, 0))
			end
			local answer = desk.key(CAPS, 1, 0)
			assert_eq({ inside, read(answer) }, { { "", nil, false, 0 }, { "", nil, false, 0 } })
			assert_eq(answer.frame.ack(true), true)
		end)
	end)

	helpers.it("does not wait for a key whose look changed what it was struck under", function()
		for name, change in pairs({
			settings = function(desk) desk.settings = false end,
			["the key went up"] = function(desk) desk.up[CAPS] = true end,
		}) do
			Desk.with({}, function(desk)
				desk.options.capture = function() return function() change(desk) return true end end
				assert_eq(desk.key(CAPS, 1, 0).text, "29:1", name)
				assert_eq(desk.key(TAB, 1, 40).action, nil, name)
			end)
		end
	end)

	helpers.it("types both keys when one comes up while the pair is looked at", function()
		Desk.with({}, function(desk)
			desk.options.capture_chord = function() return function() desk.up[TAB] = true return true end end
			desk.key(CAPS, 1, 0)
			local answer = desk.key(TAB, 1, 40)
			assert_eq({ answer.text, answer.action, answer.frame.replay }, { "29:1", nil, true })
		end)
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 0)
			desk.up[CAPS] = true
			assert_eq({ desk.key(TAB, 1, 40).action, #desk.tokens }, { nil, 1 }, "the partner is not kept for nothing")
		end)
	end)

	helpers.it("lets the pair's keys come up while its window is still in front", function()
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 0)
			desk.key(TAB, 1, 40).frame.ack(true)
			desk.up[CAPS] = true
			assert_eq(read(desk.key(CAPS, 0, 50)), { "" })
			desk.up[TAB] = true
			assert_eq(read(desk.key(TAB, 0, 60)), { "" })
		end)
	end)

	helpers.it("starts no pair while a key is held on a second keyboard", function()
		Desk.with({}, function(desk)
			desk.key(TAB, 1, 0)
			desk.key(TAB, 1, 10, Desk.receipt({ source = "usb" }))
			desk.key(TAB, 0, 20)
			desk.key(CAPS, 1, 30)
			assert_eq(desk.key(TAB, 1, 40).action, nil)
		end)
	end)
end

--- Presses Right Ctrl, whose Shift is due at 51 ms, then `body`.
local function due(body, over)
	local setup = { engine = slow_engine(), options = { chords = false, taps = { caps_lock_then_tab = "copy" } } }
	for name, value in pairs(over or {}) do setup[name] = value end
	Desk.with(setup, function(desk)
		desk.key(RCTRL, 1, 0)
		body(desk)
		assert_eq(Desk.spell(desk.pairs:tick(60)), "42:1", "once the engine is free")
	end)
end

local function clock_cases()
	helpers.it("brings nothing while the engine is busy, and what is due after", function()
		due(function(desk)
			desk.key(CAPS, 1, 10)
			local frame = desk.key(TAB, 1, 20).frame
			assert_eq(desk.pairs:tick(60), {}, "rows not acknowledged")
			assert_eq(frame.ack(true), true)
			frame.run(function() assert_eq(desk.pairs:tick(60), {}, "an action running") end, Desk.receipt())
			local delivery = desk.pairs:begin_delivery()
			assert_eq(desk.pairs:tick(60), {}, "rows on their way")
			desk.pairs:end_delivery(delivery)
		end)
		due(function(desk)
			local inside
			desk.on_capture = function() inside = desk.pairs:tick(60) end
			desk.key(SPACE, 1, 10)
			desk.key(SPACE, 0, 20).frame.abort()
			assert_eq(inside, {}, "a key being decided")
			desk.key(A, 1, 30).frame.ack(true)
			desk.pairs:activate()
			desk.key(RCTRL, 1, 0)
		end, { rolls = true })
	end)

	helpers.it("brings nothing while a retirement is not acknowledged", function()
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 0)
			desk.pairs:release_all()
			assert_eq(desk.pairs:tick(LATE), {})
		end)
	end)

	helpers.it("asks a new engine nothing but its clock", function()
		Desk.with({ altered = true }, function(desk)
			assert_eq(desk.pairs:tick(5), {})
			desk.pairs:release_all()
			assert_eq(desk.pairs:ack_retirement(true), true)
			local rows = { { roll_journal = {} } }
			desk.due = function() return rows end
			assert_eq(rawequal(desk.pairs:tick(10), rows), true, "a retired one adds nothing to it")
		end)
	end)

	helpers.it("lets go of everything when two answers come where one decides", function()
		Desk.with({ altered = true, rolls = true, engine = Desk.UNDECIDED, options = { chords = false } }, function(desk)
			desk.key(SPACE, 1, 0)
			desk.due = function(due) due[2] = { code = 42, value = 1 } return due end
			local rows = desk.pairs:tick(60)
			assert_eq({ #rows, rows[1].owned_rows, rows[2] }, { 2, nil, { code = 42, value = 1 } })
		end)
	end)
end

--- Runs a body with the AI switch in hand.
local function with_ai(options, body)
	local name = "ai.engine.prediction.engine"
	local previous, switch = package.loaded[name], { on = true }
	package.loaded[name] = { is_enabled = function() return switch.on end }
	local ok, failure = pcall(Desk.with, { options = options }, function(desk) body(desk, switch) end)
	package.loaded[name] = previous
	if not ok then error(failure, 0) end
end

--- Strikes CapsLock and Tab together and lets go. @return string|nil action
local function together(desk, at_ms, between)
	desk.key(CAPS, 1, at_ms)
	if between then between() end
	local answer = desk.key(TAB, 1, at_ms + 10)
	if answer.frame then
		assert_eq(answer.frame.ack(true), true)
		if answer.frame.replay then desk.key(TAB, 1, at_ms + 10) end
	end
	desk.key(TAB, 0, at_ms + 20)
	desk.key(CAPS, 0, at_ms + 30)
	return answer.action
end

local AI = { chords = { caps_lock_then_tab = "llm_generate_prediction", caps_lock_then_space = "copy" } }

local function ai_cases()
	helpers.it("judges a pair by the AI switch as it was at the first key", function()
		with_ai(AI, function(desk, switch)
			assert_eq(together(desk, 0, function() switch.on = false end), "llm_generate_prediction")
		end)
	end)

	helpers.it("gives an AI pair to no one while the AI is off", function()
		with_ai(AI, function(desk, switch)
			switch.on = false
			assert_eq(together(desk, 0), nil)
		end)
	end)

	helpers.it("follows the AI switch once an ordinary key was struck", function()
		with_ai(AI, function(desk, switch)
			switch.on = false
			desk.key(CAPS, 1, 0)
			local copied = desk.key(SPACE, 1, 10)
			assert_eq({ copied.action, copied.frame.ack(true) }, { "copy", true }, "another action does not need the AI")
			desk.key(SPACE, 0, 20)
			desk.key(CAPS, 0, 30)
			switch.on = true
			desk.key(A, 1, 40)
			desk.key(A, 0, 50)
			assert_eq(together(desk, 100), "llm_generate_prediction")
			switch.on = false
			desk.key(A, 1, 200)
			desk.key(A, 0, 210)
			assert_eq(together(desk, 300), nil)
		end)
	end)
end

helpers.describe("busy pair engine: a key", key_cases)
helpers.describe("busy pair engine: a key that changes during the look", key_more_cases)
helpers.describe("busy pair engine: the clock", clock_cases)
helpers.describe("pair engine: the AI switch", ai_cases)
