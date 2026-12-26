--- tests/unit/keyboard/test_undecided_key_refusals.lua

--- ==============================================================================
--- MODULE: Undecided Keys Nobody Can Vouch For
--- DESCRIPTION:
--- A key held back needs its window and the settings it was struck under. Without
--- them it is typed at once, as if it had no hold; when they are lost before it is
--- decided, or when the decision itself makes no sense, everything is let go of
--- and nothing held back is sent.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.keyboard.combination_engine_desk")

local assert_eq = helpers.assert_eq
local CAPS, TAB, SPACE, WIN, A = Desk.CAPS, Desk.TAB, Desk.SPACE, Desk.WIN, Desk.A

--- Runs a body with Space undecided and no simultaneous pair.
local function with(body, over)
	local setup = { rolls = true, engine = Desk.UNDECIDED, options = { chords = false } }
	for name, value in pairs(over or {}) do setup[name] = value end
	Desk.with(setup, body)
end

--- Delivers every step left. @return string "rows of key" joined, then the last word.
local function deliver(frame)
	local lines = {}
	while true do
		local step, word = frame.next()
		if not step then
			lines[#lines + 1] = word
			return table.concat(lines, ", ")
		end
		step.ack(true)
		if step.tap then step.run(function() end, Desk.receipt()) end
		assert_eq(step.finish(Desk.receipt()), true)
		lines[#lines + 1] = Desk.spell(step.rows) .. " of " .. step.buffered.code
	end
end

--- Strikes Space, then A over it.
local function strike(desk)
	assert_eq(desk.key(SPACE, 1, 0).text, "")
	assert_eq(desk.key(A, 1, 10).text, "")
end

local function capture_cases()
	helpers.it("types the key at once when nothing vouches for it, and holds it back again after", function()
		for name, case in pairs({
			["the settings changed"] = { function(desk) desk.roll = false end, function(desk) desk.roll = true end, 1 },
			["an answer that is not yes"] = { function(desk) desk.roll = 1 end, function(desk) desk.roll = true end, 1 },
			["the manager changed"] = { function(desk) desk.manager = false end, function(desk) desk.manager = true end, 0 },
			["the manager does not say yes"] = { function(desk) desk.manager = 1 end, function(desk) desk.manager = true end, 0 },
			["the manager fails"] = { function(desk) desk.on_manager = function() error("gone") end end,
				function(desk) desk.on_manager = nil end, 0 },
			["the hook does not keep it"] = { function(desk) desk.no_token = SPACE end, function(desk) desk.no_token = nil end, 1 },
			["the key is already up"] = { function(desk) desk.on_capture = function(code) desk.up[code] = true end end,
				function(desk) desk.on_capture = nil end, 1 },
			["the hook fails"] = { function(desk) desk.on_capture = function() error("gone") end end,
				function(desk) desk.on_capture = nil end, 1 },
		}) do
			with(function(desk)
				case[1](desk)
				assert_eq({ desk.key(SPACE, 1, 0).text, desk.key(SPACE, 0, 10).text }, { "pass", "pass" }, name)
				assert_eq(desk.proofs, case[3], name)
				case[2](desk)
				strike(desk)
				assert_eq(desk.proofs, case[3] + 1, name .. ": the settings are looked at anew")
				assert_eq(deliver(desk.key(SPACE, 0, 20).frame), "57:1 57:0 of 57, 30:1 of 30, done", name)
			end)
		end
	end)

	helpers.it("types the key at once when the settings change while they are looked at", function()
		with(function(desk)
			desk.on_proof = function() desk.manager = false end
			assert_eq(desk.key(SPACE, 1, 0).text, "pass")
			desk.on_proof, desk.manager = nil, true
			assert_eq({ desk.key(SPACE, 0, 10).text, desk.key(SPACE, 1, 20).text, desk.proofs }, { "pass", "", 2 })
		end)
	end)

	helpers.it("refuses a manager whose own functions were replaced, before or during its answer", function()
		for _, name in ipairs({ "capture_runtime", "capture_tap", "current" }) do
			with(function(desk)
				local original = desk.rolls[name]
				local function replacement() return true end
				local asked = 0
				desk.on_manager = function() asked = asked + 1 end
				desk.rolls[name] = replacement
				assert_eq({ desk.key(SPACE, 1, 0).text, desk.key(SPACE, 0, 10).text }, { "pass", "pass" }, name)
				assert_eq(asked, 0, "it is not even asked")
				desk.rolls[name] = original
				desk.on_manager = function() desk.rolls[name] = replacement end
				assert_eq({ desk.key(SPACE, 1, 20).text, desk.key(SPACE, 0, 30).text }, { "pass", "pass" }, name .. " during")
				desk.on_manager, desk.rolls[name] = nil, original
				assert_eq(desk.key(SPACE, 1, 40).text, "")
			end)
		end
	end)
end

local function capture_more_cases()
	helpers.it("lets go of everything when a key struck over it cannot be kept", function()
		for name, change in pairs({
			hook = function(desk) desk.no_token = A end,
			settings = function(desk) desk.roll = false end,
		}) do
			with(function(desk)
				desk.key(SPACE, 1, 0)
				change(desk)
				local answer = desk.key(A, 1, 10)
				assert_eq({ answer.text, answer.frame.replay, #answer.frame.orphans }, { "", true, 1 }, name)
				assert_eq(answer.frame.ack(true), true)
			end)
		end
	end)

	helpers.it("gives the waiting press to no other key, no other time and no other window", function()
		for name, case in pairs({ itself = { SPACE, 0, true }, key = { A, 0, false }, time = { SPACE, 5, false },
			window = { SPACE, 0, false, "terminal" } }) do
			with(function(desk)
				desk.key(SPACE, 1, 0)
				desk.during = function()
					desk.window = case[4] or desk.window
					desk.given = desk.capture(case[1], case[2])
				end
				desk.pairs:tick(Desk.THRESHOLD + 1)
				assert_eq(rawequal(desk.given, desk.tokens[1]), case[3], name)
			end, { altered = true, options = { chords = { space_then_tab = "copy" } } })
		end
		with(function(desk)
			desk.key(SPACE, 1, 0)
			desk.key(CAPS, 1, 10)
			assert_eq(desk.capture(SPACE, 0) == desk.tokens[1], false, "nor once it was given back")
		end, { altered = true, options = { chords = { space_then_tab = "copy" } } })
	end)
end

local function decision_cases()
	helpers.it("sends nothing held back once its window or the settings went", function()
		for name, change in pairs({
			window = function(desk) desk.window = "terminal" end,
			["one window"] = function(desk) desk.tokens[2].window = "closed" end,
			settings = function(desk) desk.roll_sealed = false end,
			manager = function(desk) desk.manager = false end,
			["the manager, during the look"] = function(desk) desk.on_check = function() desk.manager = false end end,
			["the settings, during the look"] = function(desk) desk.on_check = function() desk.roll_sealed = false end end,
		}) do
			with(function(desk)
				strike(desk)
				change(desk)
				-- A's release would press Ctrl and A: "" says nothing was pressed.
				local answer = desk.key(A, 0, 20)
				assert_eq({ answer.text, answer.frame.next, answer.frame.replay, #answer.frame.orphans }, { "", nil, true, 2 }, name)
			end)
			with(function(desk)
				strike(desk)
				change(desk)
				local due = desk.pairs:tick(60)
				assert_eq({ #due, Desk.spell(due[1].owned_rows), due[1].frame.next, due[1].frame.replay }, { 1, "", nil, false }, name)
			end)
		end
	end)

	helpers.it("sends nothing of a waiting key when the settings went", function()
		with(function(desk)
			desk.key(SPACE, 1, 0)
			desk.roll_sealed = false
			local due = desk.pairs:tick(Desk.THRESHOLD + 1)
			assert_eq({ Desk.spell(due[1].owned_rows), due[1].frame.next, due[1].frame.replay }, { "", nil, true })
		end, { options = { chords = { space_then_tab = "copy" } } })
	end)
end

--- What a decision becomes once `alter(steps, desk)` changed it.
--- @return string "refused" or what was delivered.
local function altered(alter)
	local word
	with(function(desk)
		strike(desk)
		desk.journal = function(steps) return alter(steps, desk) end
		local frame = desk.key(SPACE, 0, 20).frame
		word = frame.next and deliver(frame) or "refused"
		if not frame.next then assert_eq(frame.replay, true) end
	end, { altered = true })
	return word
end

--- The same, with an action added to the first step.
local function with_action(tap, binding, change)
	local asked
	local word = altered(function(steps, desk)
		steps[1].tap, steps[1].binding = tap, binding
		if change then change(desk) end
		asked = desk.asked
		return steps
	end)
	return word, asked
end

local TYPED = "57:1 57:0 of 57, 30:1 of 30, done"

local function shape_cases()
	helpers.it("refuses a decision that is not a list of steps with rows and a window", function()
		assert_eq(altered(function(steps) return steps end), TYPED)
		for name, alter in pairs({
			text = function() return "steps" end,
			empty = function() return {} end,
			["step that is a number"] = function(steps) return { steps[1], 5 } end,
			["no rows"] = function(steps) steps[2].rows = nil return steps end,
			["row that is a number"] = function(steps) steps[2].rows[1] = 5 return steps end,
			["window that went"] = function(steps) steps[2].origin.window = "closed" return steps end,
			["no window"] = function(steps, desk) desk.vouches, steps[2].origin = true, nil return steps end,
			["changed manager"] = function(steps, desk) desk.manager = false return steps end,
			["refused"] = function(steps) steps.refused = true return steps end,
		}) do
			assert_eq(altered(alter), "refused", name)
		end
	end)

	helpers.it("refuses a decision it held nothing back for", function()
		with(function(desk)
			desk.journal = function() return { { rows = {}, origin = { window = "editor" } } } end
			local answer = desk.key(A, 1, 0)
			assert_eq({ answer.frame.next, answer.frame.replay }, { nil, true })
		end, { altered = true })
	end)

	helpers.it("runs an action only from the source its binding names", function()
		local word, asked = with_action("copy", "tap_hold__space")
		assert_eq({ word, asked }, { TYPED, { "tap_hold__space=copy" } })
		word, asked = with_action("copy", "combination__caps_lock_then_tab")
		assert_eq({ word, asked }, { TYPED, { "combination__caps_lock_then_tab=copy" } })
		for _, binding in ipairs({ "gesture__swipe", "my_tap_hold__space", "my_combination__a", "", false }) do
			word, asked = with_action("copy", binding or nil)
			assert_eq({ word, asked }, { "refused", {} }, tostring(binding))
		end
	end)

	helpers.it("refuses an action its settings no longer give", function()
		assert_eq((with_action("copy", "tap_hold__space", function(desk) desk.tap = false end)), "refused")
		assert_eq((with_action("copy", "combination__caps_lock_then_tab", function(desk) desk.action = false end)), "refused")
		assert_eq((with_action("copy", "tap_hold__space", function(desk) desk.rolls.capture_tap = nil end)), "refused")
		assert_eq((with_action("copy", "combination__caps_lock_then_tab", function(desk)
			desk.options.capture_action = function() return nil end
		end)), "refused")
	end)

	helpers.it("checks a pair's action again before it runs", function()
		with(function(desk)
			strike(desk)
			desk.journal = function(steps)
				steps[1].tap, steps[1].binding = "copy", "combination__caps_lock_then_tab"
				return steps
			end
			local step = desk.key(SPACE, 0, 20).frame.next()
			assert_eq({ step.ack(true), step.fresh() }, { true, true })
			desk.action = false
			assert_eq(step.fresh(), false)
		end, { altered = true })
	end)

	helpers.it("types a text as it was decided, never one changed since", function()
		with(function(desk)
			strike(desk)
			local text = { type_text = "é" }
			desk.journal = function(steps) steps[1].tap = text return steps end
			local step = desk.key(SPACE, 0, 20).frame.next()
			assert_eq({ step.ack(true), step.fresh(), desk.asked }, { true, true, {} })
			text.type_text = "changed"
			assert_eq(step.fresh(), false)
			text.type_text = "é"
			assert_eq(step.run(function() end, Desk.receipt()), true)
		end, { altered = true })
	end)
end

helpers.describe("undecided keys: held back or not", capture_cases)
helpers.describe("undecided keys: whose press is given back", capture_more_cases)
helpers.describe("undecided keys: what went before the decision", decision_cases)
helpers.describe("undecided keys: a decision that makes no sense", shape_cases)
