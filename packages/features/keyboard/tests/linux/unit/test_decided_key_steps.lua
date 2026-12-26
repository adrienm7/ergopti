--- tests/unit/keyboard/test_decided_key_steps.lua

--- ==============================================================================
--- MODULE: The Steps Of A Decided Key
--- DESCRIPTION:
--- Space is typed or holds Ctrl, which the keys struck over it decide. Once
--- decided, everything held back leaves as steps, each for the window its key was
--- struck in, each acknowledged before the next. A step someone altered, a window
--- that went or settings that changed stop the rest.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.keyboard.combination_engine_desk")

local assert_eq = helpers.assert_eq
local SPACE, WIN, A, B = Desk.SPACE, Desk.WIN, Desk.A, Desk.B

--- Runs a body with Space undecided and no simultaneous pair.
local function with(body, over)
	local setup = { rolls = true, engine = Desk.UNDECIDED, options = { chords = false } }
	for name, value in pairs(over or {}) do setup[name] = value end
	Desk.with(setup, body)
end

--- Strikes Space, then `over` over it, and lets Space go.
--- @return table frame What gives the steps.
local function decide(desk, over, at_ms)
	at_ms = at_ms or 0
	desk.up = {}
	assert_eq(desk.key(SPACE, 1, at_ms).text, "")
	assert_eq(desk.key(over or A, 1, at_ms + 10).text, "")
	desk.up[SPACE] = true
	local answer = desk.key(SPACE, 0, at_ms + 20)
	assert_eq({ answer.text, answer.action, answer.binding, answer.frame.owned }, { "", nil, nil, true })
	return answer.frame
end

--- Delivers every step left, as the hook does.
--- @return table delivered One line per step, then the last word.
local function deliver(frame)
	local lines = {}
	while true do
		local step, word = frame.next()
		if not step then
			lines[#lines + 1] = word
			return lines
		end
		assert_eq({ step.fresh(), step.delivery_current(), step.ack(true) }, { true, true, true })
		local line = Desk.spell(step.rows) .. " of " .. step.buffered.code
		if step.tap then
			local ran
			assert_eq({ step.fresh(), step.run(function(...) ran = table.concat({ ... }, " ") end, Desk.receipt()) }, { true, true })
			line = line .. " runs " .. ran
		end
		assert_eq(step.finish(Desk.receipt()), true)
		lines[#lines + 1] = line
	end
end

local function order_cases()
	helpers.it("sends its tap, then the key struck over it, each to its own window", function()
		with(function(desk)
			local frame = decide(desk)
			assert_eq(deliver(frame), { "57:1 57:0 of 57", "30:1 of 30", "done" })
			assert_eq({ frame.next() }, { nil, "refused" }, "a finished one gives nothing more")
			assert_eq(desk.key(A, 0, 30).text, "pass")
			assert_eq(desk.proofs, 1, "one look at the settings for the two keys")
			assert_eq(deliver(decide(desk, A, 1000)), { "57:1 57:0 of 57", "30:1 of 30", "done" })
			assert_eq(desk.proofs, 2, "a new look the next time")
		end)
	end)

	helpers.it("sends the hold when the key struck over it comes up first", function()
		with(function(desk)
			desk.key(SPACE, 1, 0)
			desk.key(A, 1, 10)
			local frame = desk.key(A, 0, 20).frame
			assert_eq(deliver(frame), { "29:1 of 57", "30:1 of 30", "30:0 of 30", "done" })
			assert_eq(desk.key(SPACE, 0, 30).text, "29:0")
		end)
	end)

	helpers.it("sends the hold when the clock decides", function()
		with(function(desk)
			desk.key(SPACE, 1, 0)
			desk.key(A, 1, 10)
			assert_eq(desk.pairs:tick(50), {})
			local due = desk.pairs:tick(51)
			assert_eq({ #due, due[1].owned_rows }, { 1, {} })
			assert_eq(desk.pairs:tick(52), {}, "the clock waits for the steps")
			assert_eq(deliver(due[1].frame), { "29:1 of 57", "30:1 of 30", "done" })
		end)
	end)

	helpers.it("runs the action of a key struck over it, once", function()
		with(function(desk)
			assert_eq(deliver(decide(desk, WIN)), { "57:1 57:0 of 57", " of 125 runs run_program tap_hold__win", "done" })
			assert_eq(desk.asked, { "tap_hold__win=run_program" })
		end)
	end)

	helpers.it("sends the same steps when the key first waited for a pair", function()
		with(function(desk)
			desk.key(SPACE, 1, 0)
			assert_eq(#desk.tokens, 1)
			local due = desk.pairs:tick(Desk.THRESHOLD + 1)
			assert_eq({ #due, due[1].owned_rows, due[1].tap }, { 1, {}, nil })
			assert_eq(rawequal(due[1].frame.next().buffered, desk.tokens[1]), true)
			assert_eq(#desk.tokens, 1, "the press the hook kept once is the one delivered")
		end, { options = { chords = { space_then_tab = "copy" } } })
	end)

	helpers.it("types the key that came up before its partner", function()
		with(function(desk)
			desk.key(SPACE, 1, 0)
			local early = desk.key(SPACE, 0, 40)
			assert_eq({ early.text, early.frame.replay, early.frame.ack(true) }, { "", true, true })
			assert_eq(deliver(desk.key(SPACE, 0, 40).frame), { "57:1 57:0 of 57", "done" })
		end, { options = { chords = { space_then_tab = "copy" } } })
	end)

	helpers.it("asks the caller to give it the key that decided a waiting one", function()
		with(function(desk)
			desk.key(SPACE, 1, 0)
			local answer = desk.key(A, 1, Desk.THRESHOLD + 1)
			assert_eq({ answer.text, answer.frame.replay }, { "", true })
			assert_eq(deliver(answer.frame), { "29:1 of 57", "done" })
			assert_eq(desk.key(A, 1, Desk.THRESHOLD + 1).text, "pass")
		end, { options = { chords = { space_then_tab = "copy" } } })
	end)
end

local function step_cases()
	helpers.it("gives the next step only once the last is finished", function()
		with(function(desk)
			local frame = decide(desk)
			local step = frame.next()
			assert_eq({ frame.next() }, { nil, "refused" })
			assert_eq(step.finish(Desk.receipt()), false, "not acknowledged")
			assert_eq({ step.ack(false), step.finish(Desk.receipt()) }, { false, false }, "the output refused it")
			assert_eq(step.ack(true), true)
			assert_eq({ frame.next() }, { nil, "refused" })
			assert_eq(step.finish(Desk.receipt()), true)
			assert_eq(step.finish(Desk.receipt()), false, "once")
			assert_eq(Desk.spell(frame.next().rows), "30:1")
		end)
	end)

	helpers.it("finishes a step only for the keyboard it came from", function()
		with(function(desk)
			local step = decide(desk).next()
			step.ack(true)
			for _, over in ipairs({ { source = "usb" }, { generation = 8 }, { physical = false }, { ready = false } }) do
				assert_eq(step.finish(Desk.receipt(over)), false)
			end
			assert_eq(step.finish(nil), false)
			local delivery = desk.pairs:begin_delivery()
			assert_eq(step.finish(Desk.receipt()), false, "other rows are on their way")
			assert_eq(desk.pairs:end_delivery(delivery), true)
			assert_eq(step.finish(Desk.receipt()), true)
		end)
	end)
end

local function step_more_cases()
	helpers.it("runs a step's action once, after its rows, and finishes only if it ran", function()
		local function action_step(body)
			with(function(desk)
				local frame = decide(desk, WIN)
				local first = frame.next()
				first.ack(true)
				first.finish(Desk.receipt())
				body(frame.next(), desk)
			end)
		end
		action_step(function(step)
			local runs = 0
			local function run()
				runs = runs + 1
				assert_eq(step.finish(Desk.receipt()), false, "not over while it runs")
			end
			assert_eq({ step.tap, step.binding }, { "run_program", "tap_hold__win" })
			assert_eq({ step.run(run, Desk.receipt()), runs }, { false, 0 }, "its rows are not out")
			assert_eq({ step.ack(true), step.finish(Desk.receipt()) }, { true, false }, "it has not run")
			assert_eq({ step.run(run, Desk.receipt()), step.run(run, Desk.receipt()), runs }, { true, false, 1 })
			assert_eq(step.finish(Desk.receipt()), true)
		end)
		action_step(function(step)
			step.ack(true)
			assert_eq(step.run(function() return false end, Desk.receipt()), false)
			assert_eq(step.finish(Desk.receipt()), false)
		end)
		action_step(function(step, desk)
			step.ack(true)
			desk.tap_sealed = false
			assert_eq({ step.fresh(), step.run(function() error("must not run") end, Desk.receipt()) }, { false, false })
			desk.tap_sealed = true
			assert_eq(step.run(function() end, Desk.receipt()), true, "a refusal before it ran is no attempt")
		end)
	end)

	helpers.it("lets go of the rest when told to stop, or when another key is struck", function()
		with(function(desk)
			local frame = decide(desk)
			local stopped = frame.abort()
			assert_eq({ Desk.spell(stopped.rows), stopped.frame.owned, stopped.frame.replay, #stopped.frame.orphans }, { "", true, false, 2 })
			assert_eq({ frame.next() }, { nil, "refused" })
			assert_eq(stopped.frame.ack(true), true)
		end)
		with(function(desk)
			local frame = decide(desk)
			local answer = desk.key(B, 1, 30)
			assert_eq({ answer.text, answer.frame.replay, #answer.frame.orphans }, { "", true, 2 }, "the new key is typed")
			assert_eq({ frame.next() }, { nil, "refused" })
			assert_eq(answer.frame.ack(true), true)
		end)
	end)
end

--- The first step after `change`: whether the hook may still deliver it.
local function delivered_after(change, over)
	local delivered
	with(function(desk)
		local frame = decide(desk, over)
		local step = frame.next()
		if over then
			step.ack(true)
			step.finish(Desk.receipt())
			step = frame.next()
		end
		local ack = step.ack
		change(step, desk)
		delivered = ack(true)
	end)
	return delivered
end

local function currency_cases()
	helpers.it("gives no step once its window, its settings or its engine changed", function()
		for name, change in pairs({
			window = function(desk) desk.window = "terminal" end,
			["the tap-hold settings"] = function(desk) desk.roll_sealed = false end,
			["the tap-hold manager"] = function(desk) desk.manager = false end,
			["no view"] = function(desk) desk.view = nil end,
			["a view that is no table"] = function(desk) desk.view = "laptop" end,
			["a failed view"] = function(desk) desk.buffered.buffered_input_view = function() error("gone") end end,
			["a view without keyboard"] = function(desk) desk.view = { physical_generation = Desk.GENERATION } end,
			["another generation"] = function(desk) desk.view = { source = "laptop", physical_generation = 8 } end,
			retirement = function(desk) desk.pairs:release_all() end,
		}) do
			with(function(desk)
				local frame = decide(desk)
				change(desk)
				assert_eq({ frame.next() }, { nil, "refused" }, name)
			end)
		end
	end)

	helpers.it("delivers a step only as it was given", function()
		assert_eq(delivered_after(function() end), true)
		local changes = {
			rows = function(step) step.rows = { step.rows[1], step.rows[2] } end,
			["one row more"] = function(step) step.rows[3] = { code = A, value = 1 } end,
			["one row less"] = function(step) step.rows[2] = nil end,
			["a row replaced"] = function(step) step.rows[1] = { code = SPACE, value = 1 } end,
			window = function(step) step.buffered = {} end,
			action = function(step) step.tap = "copy" end,
			binding = function(step) step.binding = "tap_hold__win" end,
			["the window closed"] = function(_, desk) desk.window = "terminal" end,
			settings = function(_, desk) desk.roll_sealed = false end,
			manager = function(_, desk) desk.manager = false end,
			retirement = function(_, desk) desk.pairs:release_all() end,
		}
		for _, method in ipairs({ "fresh", "ack", "admit", "run", "restore", "finish", "delivery_current" }) do
			changes["its " .. method] = function(step) step[method] = function() return true end end
		end
		for _, field in ipairs({ "code", "value", "physical", "holder", "handoff" }) do
			changes["a row's " .. field] = function(step) step.rows[2][field] = "changed" end
		end
		for name, change in pairs(changes) do assert_eq(delivered_after(change), false, name) end
	end)

	helpers.it("delivers an action's step only while the settings still give it", function()
		assert_eq(delivered_after(function() end, WIN), true)
		assert_eq(delivered_after(function(_, desk) desk.tap_sealed = false end, WIN), false)
	end)

	helpers.it("looks at the settings again before anything a user sees", function()
		for name, case in pairs({
			none = { true, function() end },
			settings = { false, function(desk) desk.roll = false end },
			["the action's settings"] = { false, function(desk) desk.tap = false end },
			["changed during the look"] = { false, function(desk)
				desk.on_proof = function(proof) if proof == "tap" then desk.window = "terminal" end end
			end },
			["the window"] = { false, function(desk) desk.window = "terminal" end },
		}) do
			with(function(desk)
				local frame = decide(desk, WIN)
				local step = frame.next()
				step.ack(true)
				step.finish(Desk.receipt())
				step = frame.next()
				case[2](desk)
				assert_eq(step.fresh(), case[1], name)
			end)
		end
	end)
end

helpers.describe("steps of a decided key: their order", order_cases)
helpers.describe("steps of a decided key: one at a time", step_cases)
helpers.describe("steps of a decided key: finished or stopped", step_more_cases)
helpers.describe("steps of a decided key: what they were struck under", currency_cases)
