--- tests/unit/hotstrings/engine/matcher/test_delay_and_plan_rules.lua

--- ==============================================================================
--- MODULE: Delays, Injection Plan and Action Entries (shared)
--- DESCRIPTION:
--- The boundaries of the timing rules (expansion delay, complex keystroke, idle
--- reset), the erase count and replay of an expansion, and the fields and edit of
--- an entry that runs an action, with every refusal.
--- ==============================================================================

local helpers = require("tests.helpers")
local Delay = require("hotstrings.engine.matcher.delay_rules")
local Plan = require("hotstrings.engine.matcher.injection_plan")
local Action = require("hotstrings.engine.matcher.action_entry")

local function within(gap, delay, resolution, multiplier)
	return Delay.within_expansion_delay({ expander_gap_ms = gap }, delay, resolution, multiplier)
end

local function refuses(body, needle)
	local ok, failure = pcall(body)
	helpers.assert_eq(ok, false, "expected a refusal mentioning " .. needle)
	helpers.assert_contains(tostring(failure), needle)
end

helpers.describe("shared.delay_rules: an expansion soon enough after its last letter", function()
	helpers.it("expires only a pause longer than the delay and the clock resolution", function()
		helpers.assert_eq(within(750, 0.75, 0), true)
		helpers.assert_eq(within(751, 0.75, 0), false)
		helpers.assert_eq(within(1750, 0.75, 1000), true)
		helpers.assert_eq(within(1751, 0.75, 1000), false)
		helpers.assert_eq(within(1005, 1.005, 0), true)
		helpers.assert_eq(within("20", "0.02", 0), true)
	end)

	helpers.it("widens the allowed delay for a complex keystroke", function()
		helpers.assert_eq(within(1500, 0.75, 0, 2), true)
		helpers.assert_eq(within(1501, 0.75, 0, 2), false)
		helpers.assert_eq(within(751, 0.75, 0, 1), false)
	end)

	helpers.it("never expires a disabled delay and fails closed without a timestamp", function()
		for _, delay in ipairs({ 0, -1, "none" }) do helpers.assert_eq(within(99999, delay, 0), true) end
		helpers.assert_eq(within(nil, 1, 0), false)
		helpers.assert_eq(Delay.within_expansion_delay(nil, 1, 0), false)
		helpers.assert_eq(Delay.within_expansion_delay(nil, 0, 0), true)
	end)

	helpers.it("refuses a clock resolution or a factor that means nothing", function()
		refuses(function() within(1, 1, -1) end, "clock resolution")
		refuses(function() within(1, 1, nil) end, "clock resolution")
		refuses(function() within(1, 1, 0, 0.5) end, "multiplier")
		refuses(function() within(1, 1, 0, "2") end, "multiplier")
	end)

end)

helpers.describe("shared.delay_rules: slower keystrokes and pauses", function()
	helpers.it("picks the factor of a complex or just-released keystroke", function()
		local factor = Delay.complex_delay_multiplier
		helpers.assert_eq(factor(true, false, nil, 3, 100), 3)
		helpers.assert_eq(factor(false, true, 100, 3, 100), 3)
		helpers.assert_eq(factor(false, true, 101, 3, 100), 1)
		helpers.assert_eq(factor(false, true, nil, 3, 100), 1)
		helpers.assert_eq(factor(false, false, 1, 3, 100), 1)
		helpers.assert_eq(factor("yes", "yes", 1, 3, 100), 1)
		helpers.assert_eq(factor(true, true, 1, 3, 100, false), 1)
		helpers.assert_eq(factor(true, true, 1, 3, 100, true), 3)
		helpers.assert_eq(factor(false, true, 0, 1, 0), 1)
		refuses(function() factor(true, true, 1, 0.9, 100) end, "multiplier")
		refuses(function() factor(true, true, 1, nil, 100) end, "multiplier")
		refuses(function() factor(true, true, 1, 2, -1) end, "carry")
		refuses(function() factor(true, true, 1, 2, nil) end, "carry")
	end)

	helpers.it("accepts only a finite non-negative idle delay", function()
		for _, value in ipairs({ 0, 1, 2.5 }) do helpers.assert_eq(Delay.valid_idle_reset_seconds(value), true) end
		for _, value in ipairs({ -1, 0 / 0, math.huge, "3", false }) do
			helpers.assert_eq(Delay.valid_idle_reset_seconds(value), false)
		end
	end)

	helpers.it("starts a new word once a pause still reaches the delay", function()
		helpers.assert_eq(Delay.idle_resets_word(1000, 3000, 2, 0), true)
		helpers.assert_eq(Delay.idle_resets_word(1000, 2999, 2, 0), false)
		helpers.assert_eq(Delay.idle_resets_word(1000, 4000, 2, 1000), true)
		helpers.assert_eq(Delay.idle_resets_word(1000, 3999, 2, 1000), false)
		helpers.assert_eq(Delay.idle_resets_word(1000, 2500, 1.5, 0), true)
		helpers.assert_eq(Delay.idle_resets_word(1000, 999999, 0, 0), false)
		helpers.assert_eq(Delay.idle_resets_word(nil, 999999, 2, 0), false)
		-- A huge delay must not wrap round to a short one.
		helpers.assert_eq(Delay.idle_resets_word(0, 1000000, 9223372036854776, 0), false)
		refuses(function() Delay.idle_resets_word(0, 1, -1, 0) end, "idle delay")
		refuses(function() Delay.idle_resets_word(0, 1, 1, -1) end, "clock resolution")
		refuses(function() Delay.idle_resets_word(0, 1, 1, "0") end, "clock resolution")
	end)
end)

local function count(fields)
	local spec = { path = "auto", trigger_len = 3, event_len = 1, event_on_screen = true }
	for key, value in pairs(fields) do spec[key] = value end
	return Plan.erase_count(spec)
end

helpers.describe("shared.injection_plan: what is erased, typed and replayed", function()
	helpers.it("erases the trigger, less an event the application never saw", function()
		helpers.assert_eq(count({}), 3)
		helpers.assert_eq(count({ event_on_screen = false }), 2)
		helpers.assert_eq(count({ event_on_screen = false, trigger_len = 1, event_len = 2 }), 0)
		helpers.assert_eq(count({ trigger_len = 0 }), 0)
		helpers.assert_eq(count({ nbsp_stripped = true }), 3)
	end)

	helpers.it("erases the end character and a stripped no-break space with the trigger", function()
		helpers.assert_eq(count({ path = "terminator" }), 4)
		helpers.assert_eq(count({ path = "terminator", event_on_screen = false }), 3)
		helpers.assert_eq(count({ path = "terminator", nbsp_stripped = true }), 5)
		helpers.assert_eq(count({ path = "terminator", nbsp_stripped = "yes" }), 4)
	end)

	helpers.it("refuses a malformed request", function()
		refuses(function() Plan.erase_count(nil) end, "spec table")
		refuses(function() count({ trigger_len = -1 }) end, "trigger_len")
		refuses(function() count({ trigger_len = 1.5 }) end, "trigger_len")
		refuses(function() count({ trigger_len = "3" }) end, "trigger_len")
		refuses(function() count({ event_len = -1 }) end, "event_len")
		refuses(function() count({ event_len = 0.5 }) end, "event_len")
		refuses(function() count({ event_len = "1" }) end, "event_len")
		refuses(function() count({ event_on_screen = 1 }) end, "event_on_screen")
		refuses(function() count({ path = "other" }) end, "other")
		refuses(function() Plan.build(nil) end, "spec table")
		refuses(function() Plan.build({ replacement = 1 }) end, "replacement")
	end)

end)

helpers.describe("shared.injection_plan: the replay and the whole plan", function()
	helpers.it("replays only the end character of the end-character path", function()
		helpers.assert_eq(Plan.tail("terminator", false, " "), " ")
		helpers.assert_nil(Plan.tail("terminator", true, " "))
		helpers.assert_nil(Plan.tail("auto", false, " "))
		helpers.assert_nil(Plan.tail("terminator", false, ""))
		helpers.assert_nil(Plan.tail("terminator", false, nil))
	end)

	helpers.it("replays Enter and Tab as keys and the rest as text", function()
		for _, chars in ipairs({ "\r", "\n" }) do
			local spec = Plan.replay_spec(chars)
			helpers.assert_eq(spec.kind, "key")
			helpers.assert_eq(spec.key, "return")
			helpers.assert_eq(spec.chars, chars)
		end
		helpers.assert_eq(Plan.replay_spec("\t").key, "tab")
		helpers.assert_eq(Plan.replay_spec("\t").kind, "key")
		helpers.assert_eq(Plan.replay_spec("\t").chars, "\t")
		local text = Plan.replay_spec(".")
		helpers.assert_eq(text.kind, "text")
		helpers.assert_eq(text.chars, ".")
		helpers.assert_nil(text.key)
	end)

	helpers.it("builds the plan of a single expansion", function()
		local plan = Plan.build({ path = "terminator", trigger_len = 3, event_len = 1, event_on_screen = true,
			replacement = "out", terminator = "\n" })
		helpers.assert_eq(plan.erase, 4)
		helpers.assert_eq(plan.text, "out")
		helpers.assert_eq(plan.tail, "\n")
		helpers.assert_eq(plan.replay.key, "return")
		helpers.assert_eq(plan.buffer_suffix, "out\n")
		helpers.assert_eq(plan.final_result, false)
		local auto = Plan.build({ path = "auto", trigger_len = 3, event_len = 1, event_on_screen = true,
			replacement = "out", final_result = true })
		helpers.assert_nil(auto.tail)
		helpers.assert_nil(auto.replay)
		helpers.assert_eq(auto.buffer_suffix, "out")
		helpers.assert_eq(auto.final_result, true)
	end)

	helpers.it("lets a chain replace the first step's text, length, tail and finality", function()
		local plan = Plan.build({ path = "terminator", trigger_len = 3, event_len = 1, event_on_screen = false,
			replacement = "first", terminator = " ", final_result = true,
			cascade = { replacement = "last", trigger_len = 6, tail = "!" } })
		helpers.assert_eq(plan.erase, 6)
		helpers.assert_eq(plan.text, "last")
		helpers.assert_eq(plan.tail, "!")
		helpers.assert_eq(plan.replay.chars, " ")
		helpers.assert_eq(plan.final_result, false)
		local final = Plan.build({ path = "auto", trigger_len = 1, event_len = 1, event_on_screen = true,
			replacement = "a", cascade = { replacement = "b", trigger_len = 2, final_result = true } })
		helpers.assert_eq(final.final_result, true)
		helpers.assert_nil(final.tail)
	end)
end)

helpers.describe("shared.action_entry: an entry that runs an action", function()
	local function refusal(entry)
		local fields, why = Action.fields(entry)
		helpers.assert_nil(fields)
		return why
	end

	helpers.it("reads an action with its erase choice", function()
		local fields = Action.fields({ action = "select_all" })
		helpers.assert_eq(fields.action, "select_all")
		helpers.assert_eq(fields.erase_trigger, true)
		helpers.assert_nil(fields.workflow)
		helpers.assert_eq(Action.fields({ action = "a", erase_trigger = false }).erase_trigger, false)
		helpers.assert_eq(Action.fields({ action = "a", erase_trigger = true }).erase_trigger, true)
		local flow = Action.fields({ action = "run_workflow", workflow = "wf_3-F" })
		helpers.assert_eq(flow.workflow, "wf_3-F")
		helpers.assert_eq(Action.fields({ action = string.rep("a", 64) }).action, string.rep("a", 64))
		helpers.assert_eq(Action.fields({ action = "run_workflow", workflow = string.rep("a", 64) }).workflow,
			string.rep("a", 64))
	end)

	helpers.it("reads a text entry as no action and no refusal", function()
		for _, entry in ipairs({ {}, { erase_trigger = false }, { erase_trigger = true } }) do
			local fields, why = Action.fields(entry)
			helpers.assert_nil(fields)
			helpers.assert_nil(why)
		end
	end)

	helpers.it("names why it refuses an entry", function()
		helpers.assert_eq(refusal({ workflow = "wf" }), "workflow_without_action")
		helpers.assert_eq(refusal({ action = "select_all", workflow = "wf" }), "workflow_without_action")
		helpers.assert_eq(refusal({ erase_trigger = "no" }), "bad_erase_trigger")
		helpers.assert_eq(refusal({ action = "a", erase_trigger = "no" }), "bad_erase_trigger")
		for _, action in ipairs({ 3, "", "Select", "1a", "a-b", string.rep("a", 65) }) do
			helpers.assert_eq(refusal({ action = action }), "bad_action", tostring(action))
		end
		for _, workflow in ipairs({ 3, "", "a b", string.rep("a", 65) }) do
			helpers.assert_eq(refusal({ action = "run_workflow", workflow = workflow }), "bad_workflow")
		end
		helpers.assert_eq(refusal({ action = "run_workflow" }), "bad_workflow")
		refuses(function() Action.fields("x") end, "needs an entry")
	end)

end)

helpers.describe("shared.action_entry: the edit and the action of an entry", function()
	helpers.it("answers whether an action entry erases its trigger", function()
		helpers.assert_nil(Action.erase_of({ erase_trigger = false }))
		helpers.assert_eq(Action.erase_of({ action = "a" }), true)
		helpers.assert_eq(Action.erase_of({ action = "a", erase_trigger = false }), false)
	end)

	helpers.it("erases and types like a text entry, or keeps what was typed", function()
		local spec = { path = "terminator", trigger_len = 3, event_len = 1, event_on_screen = false,
			event_text = " ", terminator = " ", output = "" }
		local erased = Action.plan(spec)
		helpers.assert_eq(erased.erase, 3)
		helpers.assert_eq(erased.tail, " ")
		helpers.assert_eq(erased.final_result, true)
		spec.consume_terminator = true
		helpers.assert_nil(Action.plan(spec).tail)
		spec.nbsp_stripped, spec.event_on_screen = true, true
		helpers.assert_eq(Action.plan(spec).erase, 5)
		spec.erase_trigger, spec.output = false, "+"
		local kept = Action.plan(spec)
		helpers.assert_eq(kept.erase, 0)
		helpers.assert_eq(kept.text, "+")
		helpers.assert_eq(kept.buffer_suffix, "+")
		helpers.assert_eq(kept.final_result, true)
		helpers.assert_nil(kept.tail)
		spec.event_on_screen = false
		helpers.assert_eq(Action.plan(spec).text, " +")
		spec.event_text = nil
		helpers.assert_eq(Action.plan(spec).text, "+")
		refuses(function() Action.plan({}) end, "output")
		refuses(function() Action.plan(nil) end, "output")
	end)

	helpers.it("runs a workflow or a parameterless action through the driver", function()
		local calls = {}
		local ports = {
			run_workflow = function(request) calls[#calls + 1] = "flow " .. request.id return true end,
			execute = function(action) calls[#calls + 1] = action end,
			parameter_spec = function(action) return action == "open" and "url" or nil end,
		}
		helpers.assert_eq(Action.dispatch({ action = "run_workflow", workflow = "w1" }, ports), true)
		helpers.assert_eq(Action.dispatch({ action = "select_all" }, ports), true)
		local ran, why = Action.dispatch({ action = "open" }, ports)
		helpers.assert_eq(ran, false)
		helpers.assert_eq(why, "parameterised_action")
		helpers.assert_eq(table.concat(calls, ","), "flow w1,select_all")
		ports.execute = function() return false end
		ports.run_workflow = function() return nil end
		helpers.assert_eq(Action.dispatch({ action = "select_all" }, ports), false)
		helpers.assert_eq(Action.dispatch({ action = "run_workflow", workflow = "w1" }, ports), false)
		refuses(function() Action.dispatch({}, ports) end, "needs an action")
		refuses(function() Action.dispatch(nil, ports) end, "needs an action")
	end)
end)
