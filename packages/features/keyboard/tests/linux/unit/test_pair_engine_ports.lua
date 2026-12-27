--- tests/unit/keyboard/test_pair_engine_ports.lua

--- ==============================================================================
--- MODULE: A Pair Engine Missing Its Hook Or Its Manager
--- DESCRIPTION:
--- The hook keeps the presses and the tap-hold manager vouches for the settings.
--- An engine given neither keeps no key waiting; one given a manager that cannot
--- answer is not built; and a decision that does not match what the engine holds
--- back is never finished.
--- ==============================================================================

local helpers = require("tests.helpers")
local Desk = require("tests.unit.keyboard.combination_engine_desk")

local assert_eq = helpers.assert_eq
local CAPS, TAB, SPACE, A = Desk.CAPS, Desk.TAB, Desk.SPACE, Desk.A
local LATE = Desk.THRESHOLD + 1
local SPACE_FIRST = { rolls = true, altered = true, engine = Desk.UNDECIDED, options = { chords = { space_then_tab = "copy" } } }

local function hook_cases()
	helpers.it("types a key at once without a hook to keep it", function()
		for name, change in pairs({
			none = function(desk) desk.buffered = nil end,
			["no way to keep it"] = function(desk) desk.buffered.capture_buffered_input = nil end,
			["no way to ask for it"] = function(desk) desk.buffered.buffered_input_current = nil end,
		}) do
			Desk.with({ before = function(desk)
				change(desk)
			end }, function(desk)
				assert_eq({ desk.key(CAPS, 1, 0).text, desk.key(TAB, 1, 10).action }, { "29:1", nil }, name)
			end)
		end
	end)

	helpers.it("drops a waiting key when the engine is given no hook any more", function()
		Desk.with({}, function(desk)
			desk.key(CAPS, 1, 0)
			assert_eq(desk.pairs:configure(desk.options, nil), true)
			local due = desk.pairs:tick(10)
			assert_eq({ #due, Desk.spell(due[1].owned_rows), #due[1].frame.orphans }, { 1, "", 1 })
		end)
	end)
end

--- Builds an engine with these manager ports. @return string|nil refusal
local function refusal(ports)
	local ok, message = pcall(Desk.with, { before = function(desk) desk.rolls = ports(desk) end, rolls = true,
		engine = Desk.UNDECIDED }, function() end)
	return not ok and message or nil
end

local function manager_cases()
	helpers.it("is not built with a manager that cannot answer", function()
		assert_eq(refusal(function(desk) return desk.rolls end), nil)
		local cases = { ["no table"] = function() return "manager" end }
		for _, name in ipairs({ "capture_runtime", "capture_tap", "current" }) do
			cases["no " .. name] = function(desk)
				desk.rolls[name] = nil
				return desk.rolls
			end
		end
		for name, ports in pairs(cases) do
			helpers.assert_contains(refusal(ports) or "built", "roll origin capture installation refused", name)
		end
	end)

	helpers.it("is not built over a tap-hold engine already in use", function()
		helpers.assert_contains(refusal(function(desk)
			desk.base:process(A, 1, 0, Desk.receipt())
			return desk.rolls
		end) or "built", "roll origin capture installation refused")
	end)

	helpers.it("keeps its manager when another one cannot be installed", function()
		Desk.with({ rolls = true, engine = Desk.UNDECIDED, options = { chords = false } }, function(desk)
			desk.key(A, 1, 0)
			local other = {}
			for name, port in pairs(desk.rolls) do other[name] = port end
			assert_eq(desk.pairs:configure(desk.options, desk.buffered, nil, other), false, "a key is down")
			desk.key(A, 0, 10)
			assert_eq(desk.key(SPACE, 1, 20).text, "", "still held back until it is decided")
		end)
	end)
end

--- The steps of Space, struck then A over it, once `alter(steps)` changed them.
local function with_steps(alter, body)
	Desk.with({ rolls = true, altered = true, engine = Desk.UNDECIDED, options = { chords = false } }, function(desk)
		desk.key(SPACE, 1, 0)
		desk.key(A, 1, 10)
		desk.journal = alter
		local frame = desk.key(SPACE, 0, 20).frame
		desk.journal = nil
		body(frame, desk)
	end)
end

--- Delivers one step. @return boolean finished
local function deliver(step)
	assert_eq(step.ack(true), true)
	return step.finish(Desk.receipt())
end

local function match_cases()
	helpers.it("never finishes a step for a press the engine did not hold back", function()
		with_steps(function(steps)
			steps[2].origin = { window = "editor", code = A }
			return steps
		end, function(frame)
			assert_eq({ deliver(frame.next()), deliver(frame.next()) }, { true, false })
			assert_eq({ frame.next() }, { nil, "refused" })
		end)
	end)

	helpers.it("keeps the same look at the settings while a press is still held back", function()
		with_steps(function(steps) return { steps[1] } end, function(frame, desk)
			assert_eq(deliver(frame.next()), true)
			assert_eq({ frame.next() }, { nil, "done" })
			assert_eq({ desk.key(SPACE, 1, 1000).text, desk.proofs }, { "", 1 })
		end)
	end)

	helpers.it("sends the rows of a waiting key before the steps of its decision", function()
		Desk.with(SPACE_FIRST, function(desk)
			desk.key(SPACE, 1, 0)
			desk.journal = function(_, rows) rows[1] = { code = 42, value = 1 } end
			local frame = desk.pairs:tick(LATE)[1].frame
			local first = frame.next()
			assert_eq({ Desk.spell(first.rows), first.buffered.code, deliver(first) }, { "42:1", SPACE, true })
			assert_eq({ Desk.spell(frame.next().rows) }, { "29:1" })
		end)
	end)

	helpers.it("lets go of a waiting key decided twice, or that nothing vouches for once decided", function()
		for name, change in pairs({
			twice = function(desk) desk.journal = function() return {} end end,
			manager = function(desk) desk.due = function(due) desk.manager = false return due end end,
		}) do
			Desk.with(SPACE_FIRST, function(desk)
				desk.key(SPACE, 1, 0)
				change(desk)
				local answer = desk.key(A, 1, LATE)
				assert_eq({ answer.text, answer.frame.next, answer.frame.replay }, { "29:0", nil, true }, name)
			end)
		end
	end)

	helpers.it("types the key struck when the waiting one would run two actions", function()
		Desk.with({ altered = true }, function(desk)
			desk.key(CAPS, 1, 0)
			desk.due = function() return { { tap = "copy", binding = "tap_hold__win" }, { tap = "paste", binding = "tap_hold__win" } } end
			local answer = desk.key(A, 1, 40)
			assert_eq({ answer.text, answer.action, answer.frame.replay }, { "29:0", nil, true })
		end)
	end)
end

helpers.describe("pair engine: its hook", hook_cases)
helpers.describe("pair engine: its manager", manager_cases)
helpers.describe("pair engine: what it holds back", match_cases)
