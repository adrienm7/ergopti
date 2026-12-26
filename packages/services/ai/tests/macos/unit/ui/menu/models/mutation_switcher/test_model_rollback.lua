--- tests/unit/ai/ui/menu/models/mutation_switcher/test_model_rollback.lua

--- ==============================================================================
--- MODULE: Model Switcher Model Compensation
--- DESCRIPTION:
--- Pins what a refused model transition restores, the debt it retains when a
--- compensation is refused too, and how the next action settles that debt.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")
local Transitions = require("tests.support.ai.models_mutation.switcher_transitions")

local GATE = Transitions.GATE
local NONE = Transitions.NONE
local TRANSITIONS = Transitions.TRANSITIONS
local TRANSITION_NAMES = Transitions.NAMES
local unsettled_at = Transitions.unsettled_at
local raised = Transitions.raised
local OLD = "[old/1/old-mlx/old-ollama/basic]"
local OLD_IDENTITY = "old/1/old-mlx/old-ollama/basic"
local SET_OLD, SHOW_OLD = 'set_llm_model("actual:old")', 'set_llm_display_model_name("old")'
local RETRY = "WARN Retrying retained model-switch rollback before a new action."
-- Every answer an exact boundary refuses.
local EXACT = { false, Fixture.NIL, "yes", Fixture.THROW }

local SET_PROFILE = 'set_active_profile("basic")'

--- Lists the calls that compensate a transition refused at its last boundary.
--- @param name string Transition name.
--- @return table calls
local function full_rollback(name)
	local list = { SET_OLD, SHOW_OLD, "save" .. OLD, "menu" .. OLD }
	if name == "switch" then table.insert(list, 3, SET_PROFILE) end
	return list
end

--- Joins calls and lists of calls after the registry gate.
local function calls(...)
	local list = { GATE }
	for _, part in ipairs({ ... }) do
		for _, call in ipairs(type(part) == "table" and part or { part }) do list[#list + 1] = call end
	end
	return list
end

--- Lists every boundary of a transition with its refusals, and the calls crossed
--- until a refusal and to compensate it.
--- @param name string Transition name.
--- @return table boundaries
local function boundary_cases(name)
	local transition = TRANSITIONS[name]
	local set, show, save = transition.set, transition.show, transition.save
	local followed = name == "switch" and { GATE } or {}
	return {
		{ script = "set_llm_model", label = "set", boundary = "runtime model", answers = EXACT,
			calls = calls(set, SET_OLD) },
		{ script = "set_llm_display_model_name", label = "show", boundary = "display model",
			answers = { false, Fixture.THROW }, calls = calls(set, show, SET_OLD, SHOW_OLD) },
		{ script = "save", label = "save", boundary = transition.save_boundary, answers = EXACT,
			calls = calls(set, show, save, SET_OLD, SHOW_OLD, "save" .. OLD) },
		{ script = "menu", label = "menu", boundary = "menu refresh", answers = EXACT,
			calls = calls(set, show, save, followed, transition.menu, full_rollback(name)) },
	}
end

--- Refuses one boundary of a transition, then checks what it restored.
--- @param transition table Transition description.
--- @param case table Boundary case.
--- @param answer any Refusal of the boundary.
local function check_refusal(transition, case, answer)
	local fx = Fixture.ready()
	fx.script(case.script, { answer })
	helpers.assert_eq(transition.run(fx), false)
	fx.expect_calls(case.calls)
	fx.expect_identity(OLD_IDENTITY)
	helpers.assert_eq(fx.switcher.scope_idle(), true)
	helpers.assert_eq(fx.logs[#fx.logs], "ERROR " .. transition.failed:format(case.boundary))
	if answer == Fixture.THROW then
		helpers.assert_eq(fx.logs[#fx.logs - 1], raised(transition.labels[case.label], case.script))
	end
end





-- ===============================
-- ===============================
-- ======= 1/ Compensation =======
-- ===============================
-- ===============================

helpers.describe("switcher model transaction: compensation", function()
	for _, name in ipairs(TRANSITION_NAMES) do
		for _, case in ipairs(boundary_cases(name)) do
			for _, answer in ipairs(case.answers) do
				local label = answer == Fixture.NIL and "nil" or answer == Fixture.THROW and "an exception"
					or tostring(answer)
				helpers.it(name .. " restores the previous model when " .. case.boundary .. " answers " .. label,
					function() check_refusal(TRANSITIONS[name], case, answer) end)
			end
		end
	end
end)

helpers.describe("switcher model transaction: retained debt", function()
	for _, name in ipairs(TRANSITION_NAMES) do
		local transition = TRANSITIONS[name]
		helpers.it(name .. " accepts a display setter without a result", function()
			local fx = Fixture.ready()
			fx.script("set_llm_display_model_name", { Fixture.NIL })
			helpers.assert_eq(transition.run(fx), true)
		end)

		helpers.it(name .. " retains exactly the compensations that were refused", function()
			local fx = Fixture.ready()
			fx.script("menu", { false, "yes" })
			fx.script("set_llm_model", { Fixture.OK, "yes" })
			fx.script("set_llm_display_model_name", { Fixture.OK, false })
			fx.script("save", { Fixture.OK, "yes" })
			fx.script("set_active_profile", { "yes" })
			helpers.assert_eq(transition.run(fx), false)
			local expected = "Model-switch runtime rollback, Model-switch display rollback, "
				.. (name == "switch" and "Model-switch profile rollback, " or "")
				.. "preference rollback, Model-switch menu rollback"
			helpers.assert_eq(fx.logs[#fx.logs], unsettled_at(expected))
			helpers.assert_eq(fx.switcher.scope_idle(), false)

			fx.clear()
			fx.script("set_llm_model", { false })
			helpers.assert_eq(fx.switcher.settle_recovery_debts(), false)
			fx.expect_calls(full_rollback(name))
			fx.expect_logs({ RETRY, unsettled_at("Model-switch runtime rollback") })

			helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
			fx.expect_calls({ SET_OLD })
			fx.expect_logs({ RETRY })
			helpers.assert_eq(fx.switcher.settle_recovery_debts(), true)
			fx.expect_calls({}, "a settled rollback is not replayed")
			fx.expect_logs({})
			helpers.assert_eq(fx.switcher.scope_idle(), true)
		end)
	end
end)

helpers.describe("switcher model transaction: partial failures", function()
	helpers.it("names every compensation that raises", function()
		local fx = Fixture.ready()
		fx.script("menu", { false, Fixture.THROW })
		fx.script("set_llm_model", { Fixture.OK, Fixture.THROW })
		fx.script("set_llm_display_model_name", { Fixture.OK, Fixture.THROW })
		fx.script("save", { Fixture.OK, Fixture.THROW })
		fx.script("set_active_profile", { Fixture.THROW })
		TRANSITIONS.disable.run(fx)
		fx.expect_logs({
			"ERROR " .. TRANSITIONS.disable.failed:format("menu refresh"),
			raised("Model-switch runtime rollback", "set_llm_model"),
			raised("Model-switch display rollback", "set_llm_display_model_name"),
			raised("Model-switch preference rollback", "save"),
			raised("Model-switch menu rollback", "menu"),
			unsettled_at("Model-switch runtime rollback, Model-switch display rollback, "
				.. "preference rollback, Model-switch menu rollback"),
		})
	end)

	helpers.it("restores the model when its profile cannot follow", function()
		local fx = Fixture.ready()
		fx.infos.new = { params = 4 }
		-- The power level reads the info once; the recommendation reads it again.
		fx.script("get_model_info", { Fixture.OK, Fixture.THROW })
		helpers.assert_eq(TRANSITIONS.switch.run(fx), false)
		fx.expect_calls({
			GATE, 'set_llm_model("actual:new")', 'set_llm_display_model_name("new")', "save[new/3/old-mlx/new/basic]",
			GATE, SET_OLD, SHOW_OLD, 'set_active_profile("basic")', "save" .. OLD, "menu" .. OLD,
		})
		fx.expect_logs({
			raised("Model-switch recommended-profile follow-up", "get_model_info"),
			"ERROR " .. TRANSITIONS.switch.failed:format("profile follow-up"),
		})

		fx = Fixture.ready()
		fx.script("profile_gate", { Fixture.OK, Fixture.OK, false })
		helpers.assert_eq(TRANSITIONS.switch.run(fx), false)
		fx.expect_identity(OLD_IDENTITY)
	end)

	helpers.it("restores the profile the model had already replaced", function()
		local fx = Fixture.ready({ state = { llm_auto_profile_for_model = true, llm_active_profile = "raw" } })
		fx.infos.new = { params = 4 }
		fx.script("menu", { Fixture.OK, false })
		helpers.assert_eq(TRANSITIONS.switch.run(fx), false)
		fx.expect_identity("old/1/old-mlx/old-ollama/raw")
		helpers.assert_eq(fx.runtime_profile, "raw")
	end)
end)

helpers.describe("switcher model transaction: later actions", function()
	helpers.it("restores the per-backend model of an MLX switch", function()
		local fx = Fixture.ready({ state = { llm_backend = "mlx" } })
		fx.script("save", { false })
		helpers.assert_eq(TRANSITIONS.switch.run(fx), false)
		fx.expect_identity(OLD_IDENTITY)
	end)

	helpers.it("refuses a new model until the retained rollback settles", function()
		local fx = Fixture.ready()
		fx.script("set_llm_model", { false, false, false })
		TRANSITIONS.disable.run(fx)
		fx.clear()
		helpers.assert_eq(fx.switcher.switch_model("new"), false)
		fx.expect_calls({ GATE, SET_OLD })
		helpers.assert_eq(fx.switcher.disable_model(), true)
		fx.expect_calls({
			GATE, SET_OLD, 'set_llm_model("")', 'set_llm_display_model_name("")', "save" .. NONE, "menu" .. NONE,
		})
	end)

	helpers.it("settles the model before the profile", function()
		local fx = Fixture.ready()
		fx.script("set_active_profile", { false, false })
		fx.switcher.set_llm_profile("advanced")
		fx.script("set_active_profile", { false })
		fx.script("set_llm_model", { false, false, false })
		helpers.assert_eq(fx.switcher.settle_recovery_debts(), false)
		fx.script("set_active_profile", {})
		fx.clear()
		helpers.assert_eq(TRANSITIONS.disable.run(fx), false)
		fx.expect_calls({ GATE, 'set_active_profile("basic")', 'set_llm_model("")', SET_OLD })
	end)

	helpers.it("reports a display setter that disappeared before the rollback", function()
		local fx = Fixture.ready()
		fx.script("set_llm_display_model_name", { function()
			fx.keymap.set_llm_display_model_name = nil
			return false
		end })
		helpers.assert_eq(TRANSITIONS.disable.run(fx), false)
		fx.expect_logs({
			"ERROR " .. TRANSITIONS.disable.failed:format("display model"),
			"ERROR Model-switch boundary 'Model-switch display rollback' is unavailable.",
			unsettled_at("Model-switch display rollback"),
		})
	end)
end)
