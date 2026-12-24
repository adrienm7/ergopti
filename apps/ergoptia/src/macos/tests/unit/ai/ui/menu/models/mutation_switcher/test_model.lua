--- tests/unit/ai/ui/menu/models/mutation_switcher/test_model.lua

--- ==============================================================================
--- MODULE: Model Switcher Model Transaction
--- DESCRIPTION:
--- Pins the model switch and the "No Model" transition: the order of their
--- boundaries, and every reason that refuses them before anything changes.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")
local Transitions = require("tests.support.ai.models_mutation.switcher_transitions")

local GATE = Transitions.GATE
local NONE = Transitions.NONE
local TRANSITIONS = Transitions.TRANSITIONS
local TRANSITION_NAMES = Transitions.NAMES
local raised = Transitions.raised
local CHECK = 'check_requirements("new", {configuration_only=false, is_current=<function>, requirement_owner=<owner>})'
local OLD_IDENTITY = "old/1/old-mlx/old-ollama/basic"





-- ============================
-- ============================
-- ======= 1/ Admission =======
-- ============================
-- ============================

helpers.describe("switcher model transaction: admission", function()
	helpers.it("switches runtime, display, preferences and menu, in that order", function()
		local fx = Fixture.ready()
		fx.infos.new = { params = 4 }
		helpers.assert_eq(fx.switcher.switch_model("new"), true)
		fx.expect_calls({ GATE, CHECK })
		fx.expect_logs({ "DEBUG Executing switch_model('new')…" })
		helpers.assert_eq(fx.probes[1].ok(), true)
		fx.expect_calls({
			GATE, 'set_llm_model("actual:new")', 'set_llm_display_model_name("new")',
			"save[new/3/old-mlx/new/basic]", GATE, "menu[new/3/old-mlx/new/basic]",
		})
		fx.expect_logs({
			"DEBUG Recommended profile: batch_advanced (currently: basic).",
			"DEBUG Automatic profile is off; the profile stays basic.",
			"INFO Model successfully switched to new.",
			"DEBUG Model power cached: 3.",
		})
		helpers.assert_eq(fx.switcher.scope_idle(), true)
	end)

	helpers.it("records an MLX model beside the Ollama one and releases its lock", function()
		local fx = Fixture.ready({ state = { llm_backend = "mlx" } })
		fx.switcher.switch_model("new")
		fx.clear()
		helpers.assert_eq(fx.probes[1].ok(), true)
		fx.expect_calls({
			GATE, 'set_llm_model("actual:new")', 'set_llm_display_model_name("new")',
			"save[new/1/new/old-ollama/basic]", GATE, "menu[new/1/new/old-ollama/basic]", "locks.release(<lease>)",
		})
	end)

	helpers.it("reports a committed model whose lock could not be released", function()
		local fx = Fixture.ready({ state = { llm_backend = "mlx" } })
		fx.switcher.switch_model("new")
		fx.script("locks.release", { false })
		helpers.assert_eq(fx.probes[1].ok(), false)
		fx.expect_identity("new/1/new/old-ollama/basic")
	end)

	helpers.it("lets the profile follow the model inside the same transaction", function()
		local fx = Fixture.ready({ state = { llm_auto_profile_for_model = true } })
		fx.infos.new = { params = 4 }
		fx.switcher.switch_model("new")
		fx.clear()
		helpers.assert_eq(fx.probes[1].ok(), true)
		fx.expect_calls({
			GATE, 'set_llm_model("actual:new")', 'set_llm_display_model_name("new")',
			"save[new/3/old-mlx/new/basic]",
			GATE, GATE, 'set_active_profile("batch_advanced")',
			"save[new/3/old-mlx/new/batch_advanced]", "menu[new/3/old-mlx/new/batch_advanced]",
			"menu[new/3/old-mlx/new/batch_advanced]",
		})
	end)

	helpers.it("keeps a newer explicit profile", function()
		local fx = Fixture.ready({ state = { llm_auto_profile_for_model = true } })
		fx.infos.new = { params = 4 }
		fx.switcher.switch_model("new")
		fx.switcher.set_llm_profile("raw")
		fx.clear()
		helpers.assert_eq(fx.probes[1].ok(), true)
		fx.expect_calls({
			GATE, 'set_llm_model("actual:new")', 'set_llm_display_model_name("new")',
			"save[new/3/old-mlx/new/raw]", "menu[new/3/old-mlx/new/raw]",
		})
		helpers.assert_eq(fx.logs[1], "INFO Skipping the automatic profile recommendation for new "
			.. "because a newer explicit profile committed.")
	end)
end)

helpers.describe("switcher model transaction: modes", function()
	helpers.it("commits the configuration at once while predictions are off", function()
		local fx = Fixture.ready({ state = { llm_enabled = false } })
		helpers.assert_eq(fx.switcher.switch_model("new"), true)
		helpers.assert_eq(#fx.probes, 0)
		fx.expect_identity("new/1/old-mlx/new/basic")
	end)

	helpers.it("names a missing model in its trace", function()
		local fx = Fixture.ready()
		fx.switcher.switch_model(nil)
		fx.probes[1].fail()
		fx.expect_logs({
			"DEBUG Executing switch_model('nil')…",
			"WARN switch_model('nil') failed — restoring predictions.",
		})
	end)

	helpers.it("disables the model and keeps the per-backend choices", function()
		local fx = Fixture.ready()
		helpers.assert_eq(fx.switcher.disable_model(), true)
		fx.expect_calls({ GATE, 'set_llm_model("")', 'set_llm_display_model_name("")', "save" .. NONE, "menu" .. NONE })
		fx.expect_logs({ "INFO Model disabled; runtime and preferences now have no active model." })
		helpers.assert_eq(fx.switcher.scope_idle(), true)
	end)

	helpers.it("fences a pending switch and releases its lock when the model is disabled", function()
		local fx = Fixture.ready({ state = { llm_backend = "mlx" } })
		fx.switcher.switch_model("new")
		fx.clear()
		helpers.assert_eq(fx.switcher.disable_model(), true)
		fx.expect_calls({
			GATE, "locks.release(<lease>)", 'set_llm_model("")', 'set_llm_display_model_name("")',
			"save" .. NONE, "menu" .. NONE,
		})
		fx.probes[1].ok()
		fx.expect_calls({})
		fx.expect_identity("/nil/old-mlx/old-ollama/basic")
	end)

	helpers.it("keeps the model when the lock of a pending switch cannot be released", function()
		local fx = Fixture.ready({ state = { llm_backend = "mlx" } })
		fx.switcher.switch_model("new")
		fx.clear()
		fx.script("locks.release", { false })
		helpers.assert_eq(fx.switcher.disable_model(), false)
		fx.expect_calls({ GATE, "locks.release(<lease>)" })
		helpers.assert_eq(fx.probes[1].opts.is_current(), false)
	end)
end)





-- ===========================
-- ===========================
-- ======= 2/ Refusals =======
-- ===========================
-- ===========================

helpers.describe("switcher model transaction: refusals", function()
	helpers.it("refuses a model change made inside a boundary", function()
		for _, name in ipairs(TRANSITION_NAMES) do
			local transition = TRANSITIONS[name]
			local fx = Fixture.ready()
			local nested = {}
			fx.script("save", { function()
				fx.clear()
				nested = {
					fx.switcher.switch_model("other"), fx.switcher.disable_model(), fx.switcher.scope_idle(),
				}
				fx.expect_calls({})
				return true
			end })
			helpers.assert_eq(transition.run(fx), true)
			helpers.assert_eq(nested, { false, false, false })
			helpers.assert_eq(fx.logs[1], "WARN Model switch refused inside an active model boundary.")
			helpers.assert_eq(fx.logs[2], "WARN No Model transition refused inside an active model boundary.")
		end
	end)

	for _, gate in ipairs({ false, "yes", Fixture.THROW }) do
		helpers.it("refuses both transitions when the runtime gate answers "
			.. (gate == Fixture.THROW and "an exception" or tostring(gate)), function()
			local fx = Fixture.ready()
			fx.script("runtime_gate", { gate, gate })
			helpers.assert_eq(fx.switcher.switch_model("new"), false)
			local logs = {
				"DEBUG Executing switch_model('new')…",
				"ERROR Model switch refused while script control is paused.",
			}
			if gate == Fixture.THROW then
				table.insert(logs, 2, raised("Model-switch preflight runtime gate", "runtime_gate"))
			end
			fx.expect_logs(logs)
			helpers.assert_eq(fx.switcher.disable_model(), false)
			logs = { "ERROR No Model transition refused while script control is paused." }
			if gate == Fixture.THROW then
				table.insert(logs, 1, raised("No Model preflight runtime gate", "runtime_gate"))
			end
			fx.expect_logs(logs)
			fx.expect_calls({})
		end)
	end

	helpers.it("refuses while the profile registry is unsettled", function()
		local fx = Fixture.ready()
		fx.script("profile_gate", { false, false, Fixture.OK, false })
		helpers.assert_eq(fx.switcher.switch_model("new"), false)
		helpers.assert_eq(fx.logs[2],
			"ERROR Model switch refused while a profile registry rollback remains unsettled.")
		fx.clear()
		helpers.assert_eq(fx.switcher.disable_model(), false)
		fx.expect_logs({ "ERROR No Model transition refused while a profile registry rollback remains unsettled." })
		fx.expect_calls({ GATE })

		fx.switcher.switch_model("new")
		fx.clear()
		helpers.assert_eq(fx.probes[1].ok(), false)
		fx.expect_calls({ GATE })
		fx.expect_logs({
			"ERROR Model switch continuation refused while a profile registry rollback remains unsettled.",
		})
	end)
end)

helpers.describe("switcher model transaction: earlier debts", function()
	helpers.it("settles a retained profile rollback first, or refuses", function()
		local SET_PROFILE = 'set_active_profile("basic")'
		local function with_debt(prepare)
			local fx = Fixture.ready()
			if prepare then prepare(fx) end
			fx.script("set_active_profile", { false, false, false })
			fx.switcher.set_llm_profile("advanced")
			fx.clear()
			return fx
		end
		local fx = with_debt()
		helpers.assert_eq(fx.switcher.switch_model("new"), false)
		fx.expect_calls({ GATE, SET_PROFILE })
		helpers.assert_eq(fx.switcher.switch_model("new"), true)
		fx.expect_calls({ GATE, SET_PROFILE, CHECK })

		fx = with_debt()
		helpers.assert_eq(fx.switcher.disable_model(), false)
		fx.expect_calls({ GATE, SET_PROFILE })

		fx = with_debt(function(instance) instance.switcher.switch_model("new") end)
		helpers.assert_eq(fx.probes[1].ok(), false)
		fx.expect_calls({ GATE, SET_PROFILE }, "an unsettled profile stops the answered switch")

		fx = with_debt(function(instance) instance.switcher.switch_model("new") end)
		fx.script("set_active_profile", {})
		helpers.assert_eq(fx.probes[1].ok(), true)
		helpers.assert_eq(fx.calls[2], SET_PROFILE)
	end)

	helpers.it("cancels a pending restart with its own reason, or refuses", function()
		for reason, act in pairs({
			model_switch = function(fx) return fx.switcher.switch_model("new") end,
			model_disabled = function(fx) return fx.switcher.disable_model() end,
		}) do
			for _, answer in ipairs({ true, false }) do
				local fx = Fixture.ready()
				local seen
				fx.switcher.dispatch_resumable_requirements("old", nil, function(cause)
					seen = cause
					return answer
				end)
				fx.clear()
				helpers.assert_eq(act(fx), answer)
				helpers.assert_eq(seen, reason)
				if not answer then fx.expect_calls({ GATE }) end
			end
		end
	end)
end)

helpers.describe("switcher model transaction: missing identities", function()
	for _, name in ipairs(TRANSITION_NAMES) do
		local transition = TRANSITIONS[name]
		for _, setter in ipairs({ "set_llm_model", "set_llm_display_model_name" }) do
			helpers.it(name .. " refuses a keymap without " .. setter, function()
				local fx = Fixture.ready()
				fx.keymap[setter] = nil
				helpers.assert_eq(transition.run(fx), false)
				fx.expect_calls({ GATE })
				fx.expect_logs({ name == "switch"
					and "ERROR Cannot switch model: required keymap setters are unavailable."
					or "ERROR Cannot select No Model: keymap model setters are unavailable." })
			end)
		end

		helpers.it(name .. " refuses without a keymap", function()
			local fx = Fixture.ready({ ctx = function(ctx) ctx.keymap = nil end })
			helpers.assert_eq(transition.run(fx), false)
			fx.expect_calls({ GATE })
			helpers.assert_eq(#fx.logs, 1)
			helpers.assert_eq(fx.logs[1]:match("setters are unavailable%.$"), "setters are unavailable.",
				"a missing keymap is reported, not raised")
		end)

		for _, answer in ipairs({ 42, Fixture.THROW }) do
			helpers.it(name .. " refuses without the previous identity: "
				.. (answer == 42 and "42" or "an exception"), function()
				local fx = Fixture.ready()
				fx.script("get_actual_model_name", { answer })
				helpers.assert_eq(transition.run(fx), false)
				fx.expect_calls({ GATE })
				local logs = { "ERROR Cannot snapshot the current model identity for rollback." }
				if answer == Fixture.THROW then
					table.insert(logs, 1, raised("Previous model identity resolution", "get_actual_model_name"))
				end
				fx.expect_logs(logs)
			end)
		end
	end

	for _, answer in ipairs({ 42, Fixture.THROW }) do
		helpers.it("refuses without the candidate identity: " .. (answer == 42 and "42" or "an exception"), function()
			local fx = Fixture.ready()
			fx.script("get_actual_model_name", { Fixture.OK, answer })
			helpers.assert_eq(TRANSITIONS.switch.run(fx), false)
			fx.expect_calls({ GATE })
			local logs = { "ERROR Cannot resolve the candidate model identity." }
			if answer == Fixture.THROW then
				table.insert(logs, 1, raised("Candidate model identity resolution", "get_actual_model_name"))
			end
			fx.expect_logs(logs)
		end)
	end

	helpers.it("releases the lock when the answered switch raises", function()
		local fx = Fixture.ready({ state = { llm_backend = "mlx" } })
		fx.script("get_model_info", { Fixture.THROW })
		helpers.assert_eq(TRANSITIONS.switch.run(fx), false)
		fx.expect_calls({ GATE, "locks.release(<lease>)" })
		helpers.assert_eq(fx.logs[1], raised("Model-switch success callback", "get_model_info"))
		fx.expect_identity(OLD_IDENTITY)
	end)
end)
