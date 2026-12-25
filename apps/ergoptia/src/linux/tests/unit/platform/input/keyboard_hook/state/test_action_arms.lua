--- tests/unit/platform/input/keyboard_hook/state/test_action_arms.lua

--- ==============================================================================
--- MODULE: One-Shot Modifiers Armed By An Action
--- DESCRIPTION:
--- A gesture or a pointer button may arm the one-shot Shift or sticky modifiers
--- for the next key. The arm belongs to the engine installed at that moment, on
--- a running, intercepting hook, at the time the keyboard events carry; anything
--- else is refused with a reason the caller can log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Engine = require("tests.support.platform.input.keyboard_hook.keyboard_hook_state_engine")
local Lease = require("tests.support.platform.input.keyboard_hook.keyboard_hook_state_lease")
local Session = require("tests.support.core.input_owner_fixture")

local KEY_A, SHIFT, CTRL = 30, 42, 29
local EV_SYN, SYN_DROPPED = 0, 3
local HOOK = "platform.input.keyboard_hook"

-- The two arms, called the same way: { name, ask(hook) }.
local ARMS = {
	{ "one_shot", function(hook) return hook.arm_action_one_shot() end },
	{ "sticky", function(hook) return hook.arm_action_sticky({ SHIFT, CTRL }) end },
}

--- Checks a refusal: false, with a reason naming the cause.
local function assert_refused(ask, hook, cause)
	local armed, reason = ask(hook)
	helpers.assert_eq(armed, false, "refused: " .. cause)
	helpers.assert_contains(tostring(reason), cause)
end

--- Asks for an arm in the middle of a stream, right after key A went down.
--- @return table answer { armed, reason }
local function arm_mid_stream(hook, engine, ask, observe)
	local answer
	hook.set_remapper(engine, function() end)
	Engine.drive(hook, { { KEY_A, 1, 1000 }, { KEY_A, 0, 1010 } }, { onPhysical = function()
		if not answer then answer = { ask(hook) } end
	end }, observe)
	return assert(answer, "the arm was asked for")
end

helpers.describe("keyboard hook: an action arms modifiers on the installed engine", function()

	helpers.it("hands the engine the events' own time, never ahead of it", function()
		for _, arm in ipairs(ARMS) do
			for _, case in ipairs({ { 0, 1000 }, { 4, 1000 }, { 30, 1025 } }) do
				Engine.with_hook(function(hook, clock)
					clock.now_ms, clock.resolution_ms = 70, 5
					local engine = Engine.new()
					local answer = arm_mid_stream(hook, engine, function(kh)
						clock.now_ms = 70 + case[1]
						return arm[2](kh)
					end)
					helpers.assert_eq(answer[1], true, arm[1])
					helpers.assert_eq(answer[2], nil, "an accepted arm gives no reason")
					helpers.assert_eq(engine.arms[1].kind, arm[1])
					helpers.assert_eq(engine.arms[1].at_ms, case[2],
						"the key's stamp plus the time read since, less the clock's resolution")
				end)
			end
		end
	end)

	helpers.it("names the sticky modifiers it was given", function()
		Engine.with_hook(function(hook)
			local engine = Engine.new()
			arm_mid_stream(hook, engine, ARMS[2][2])
			helpers.assert_eq(engine.arms[1].codes, { SHIFT, CTRL })
		end)
	end)

	helpers.it("keeps the arm only while that engine stays installed on a running hook", function()
		for _, arm in ipairs(ARMS) do
			Engine.with_hook(function(hook)
				local engine, checks = Engine.new(), {}
				local answer = arm_mid_stream(hook, engine, function(kh)
					local result = { arm[2](kh) }
					local guard = engine.arms[1].guard
					checks.running = guard()
					Lease.with_field(package.loaded, HOOK, {}, function() checks.other_hook = guard() end)
					checks.again = guard()
					kh.set_remapper(engine, function() end)
					checks.reinstalled = guard()
					return unpack(result)
				end)
				helpers.assert_eq(answer[1], true)
				helpers.assert_eq(checks, { running = true, other_hook = false, again = true, reinstalled = false }, arm[1])
			end)
			Engine.with_hook(function(hook)
				local engine = Engine.new()
				arm_mid_stream(hook, engine, arm[2])
				helpers.assert_eq(engine.arms[1].guard(), false, arm[1] .. ": the hook no longer runs")
			end)
		end
	end)

end)

helpers.describe("keyboard hook: an action's arm is refused with its cause", function()

	helpers.it("needs a running, intercepting hook with an engine", function()
		for _, arm in ipairs(ARMS) do
			Engine.with_hook(function(hook)
				assert_refused(arm[2], hook, "no tap-hold engine")
				hook.set_remapper(Engine.new(), function() end)
				assert_refused(arm[2], hook, "no tap-hold engine")
				local answer = arm_mid_stream(hook, Engine.new(), arm[2], true)
				helpers.assert_eq(answer[1], false, arm[1] .. " without the grab")
				answer = arm_mid_stream(hook, nil, arm[2])
				helpers.assert_eq(answer[1], false, arm[1] .. " with no engine")
			end)
		end
	end)

	helpers.it("needs a key event to know the engine's time", function()
		for _, arm in ipairs(ARMS) do
			Engine.with_hook(function(hook)
				local engine, asked = Engine.new(), false
				hook.set_remapper(engine, function() end)
				Engine.drive(hook, { { SYN_DROPPED, 0, nil, EV_SYN } }, { onDesync = function()
					asked = true
					assert_refused(arm[2], hook, "no keyboard event")
				end })
				helpers.assert_true(asked)
				helpers.assert_eq(#engine.arms, 0)
			end)
		end
	end)

	helpers.it("needs an engine that owns its input and accepts", function()
		local function failing() error("the engine failed") end
		local cases = {
			{ { arm_one_shot = false, arm_sticky = false }, "no input owner" },
			{ { has_combinations = failing, begin_delivery = function() return {} end, end_delivery = function() return true end,
				ack_retirement = function() return true end }, "no input owner" },
			{ { arm_one_shot = function() return false end, arm_sticky = function() return false end }, "refused the arm" },
			{ { arm_one_shot = function() return "armed" end, arm_sticky = function() return "armed" end }, "refused the arm" },
			{ { arm_one_shot = failing, arm_sticky = failing }, "refused the arm" },
		}
		for _, arm in ipairs(ARMS) do
			for _, case in ipairs(cases) do
				Engine.with_hook(function(hook)
					local answer = arm_mid_stream(hook, Engine.new(case[1]), arm[2])
					helpers.assert_eq(answer[1], false, arm[1])
					helpers.assert_contains(tostring(answer[2]), case[2])
				end)
			end
		end
	end)

	helpers.it("leaves a Shift a key already armed alone", function()
		Lease.after_arm(nil, function(s)
			assert_refused(ARMS[1][2], s.hook, "already holds a one-shot Shift")
			helpers.assert_eq(s.base:input_arm_state(), "armed", "the key's own arm stands")
		end)
	end)

end)

helpers.describe("keyboard hook: an action's arm on an engine with key combinations", function()

	local function typed_after(ask)
		local rows
		Session.with_session(nil, function(s)
			s.edge("a", 48, 1, 0)
			s.edge("a", 48, 0, 10)
			helpers.assert_eq({ ask(s.hook) }, { true })
			local before = #s.rows
			s.edge("a", KEY_A, 1, 20)
			s.edge("a", KEY_A, 0, 30)
			rows = {}
			for index = before + 1, #s.rows do rows[#rows + 1] = s.rows[index][1] .. ":" .. s.rows[index][2] end
		end)
		return table.concat(rows, " ")
	end

	helpers.it("goes through the engine's input owner and reaches the next key", function()
		helpers.assert_eq(typed_after(ARMS[1][2]), "42:1 30:1 30:0 42:0")
		local sticky = typed_after(function(hook) return hook.arm_action_sticky({ CTRL }) end)
		helpers.assert_contains(sticky, "29:1 30:1")
	end)

	helpers.it("is refused once that owner is no longer the engine's", function()
		for _, arm in ipairs(ARMS) do
			Session.with_session(nil, function(s)
				s.edge("a", 48, 1, 0)
				s.edge("a", 48, 0, 10)
				Lease.with_field(s.engine, "tick", function() return {} end, function()
					assert_refused(arm[2], s.hook, "refused the arm")
				end)
				helpers.assert_eq(arm[2](s.hook), true, "the original back, the arm is accepted")
			end)
		end
	end)

end)
