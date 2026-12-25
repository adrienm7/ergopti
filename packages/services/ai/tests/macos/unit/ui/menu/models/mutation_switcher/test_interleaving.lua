--- tests/unit/ai/ui/menu/models/mutation_switcher/test_interleaving.lua

--- ==============================================================================
--- MODULE: Model Switcher Interleaved Actions
--- DESCRIPTION:
--- Pins what an old answer, a late timer or a collaborator that calls back into
--- the switcher may do once a newer action took over.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")
local Resumable = require("tests.support.ai.models_mutation.switcher_resumable")

local dispatch = Resumable.dispatch
local waiting_replay = Resumable.waiting_replay
local ARM = "timer.after(0, <function>)"





-- =====================================
-- =====================================
-- ======= 1/ Superseded Answers =======
-- =====================================
-- =====================================

helpers.describe("switcher interleaving: superseded answers", function()
	helpers.it("never revives a switch that a pause or No Model fenced", function()
		for _, fence in ipairs({
			function(fx) fx.owner.pause() fx.owner.resume() end,
			function(fx) fx.switcher.disable_model() end,
		}) do
			local fx = Fixture.ready()
			fx.switcher.switch_model("first")
			fence(fx)
			helpers.assert_eq(fx.switcher.switch_model("second"), true)
			helpers.assert_eq(fx.probes[1].opts.is_current(), false)
			fx.probes[1].ok()
			helpers.assert_eq(fx.state.llm_model ~= "first", true)
			helpers.assert_eq(fx.probes[2].ok(), true)
			helpers.assert_eq(fx.state.llm_model, "second")
		end
	end)

	helpers.it("lets no answer of a parked restart settle its replay", function()
		local fx, seen = waiting_replay()
		Resumable.deliver(fx.timers[1])
		helpers.assert_eq(fx.probes[1].ok(), false)
		helpers.assert_eq(seen, {})
		helpers.assert_eq(fx.probes[2].ok(), true)
		helpers.assert_eq(seen, { "ok" })
	end)

	helpers.it("cancels a replayed restart whose answer is stale", function()
		local fx, seen = waiting_replay()
		Resumable.deliver(fx.timers[1])
		fx.state.llm_backend = "mlx"
		helpers.assert_eq(fx.probes[2].ok(), true)
		helpers.assert_eq(seen, { "cancel backend" })
	end)

	helpers.it("redraws the menu but keeps the explicit profile when a model is refused", function()
		local fx = Fixture.ready()
		fx.switcher.switch_model("new")
		fx.switcher.set_llm_profile("raw")
		fx.clear()
		fx.script("menu", { false })
		helpers.assert_eq(fx.probes[1].ok(), false)
		helpers.assert_eq(fx.calls[#fx.calls], "menu[old/1/old-mlx/old-ollama/raw]")
		helpers.assert_eq(#fx.calls, 9, "the explicit profile needs no compensation")
	end)
end)





-- ==============================
-- ==============================
-- ======= 2/ Late Timers =======
-- ==============================
-- ==============================

helpers.describe("switcher interleaving: late timers", function()
	helpers.it("still replays the restart whose timer a refused newcomer could not cancel", function()
		local fx, seen = waiting_replay()
		fx.script("timer.cancel", { false })
		dispatch(fx)
		Resumable.deliver(fx.timers[1])
		helpers.assert_eq(#fx.probes, 2, "the replay dispatches its requirements again")
		helpers.assert_eq(fx.probes[2].ok(), true)
		helpers.assert_eq(seen, { "ok" })
	end)

	helpers.it("ignores a replaced timer and still owns the new one", function()
		local fx = waiting_replay()
		fx.paused = true
		fx.owner.resume()
		fx.clear()
		fx.timers[1].fire()
		fx.expect_calls({})
		fx.owner.pause()
		helpers.assert_eq(fx.calls[1], "timer.cancel(<timer 2>)")
	end)

	helpers.it("owns the timer until it fires although its restart was cancelled", function()
		local fx, seen = waiting_replay()
		fx.state.llm_model = "other"
		helpers.assert_eq(fx.owner.resume(), true)
		helpers.assert_eq(seen, { "cancel identity_changed" })
		helpers.assert_eq(fx.switcher.scope_idle(), false)
		Resumable.deliver(fx.timers[1])
		fx.expect_calls({})
		helpers.assert_eq(seen, { "cancel identity_changed" })
		helpers.assert_eq(fx.switcher.scope_idle(), true)
	end)

	helpers.it("releases a cancelled or an ended timer with its restart", function()
		for _, ended in ipairs({ false, true }) do
			local fx = waiting_replay()
			if ended then fx.timers[1].timer = nil end
			helpers.assert_eq(fx.switcher.disable_model(), true)
			helpers.assert_eq(fx.switcher.scope_idle(), true)
		end
	end)

	helpers.it("does not replay without a readable pause state", function()
		local fx = waiting_replay()
		fx.control.is_paused = nil
		Resumable.deliver(fx.timers[1])
		fx.expect_calls({})
		fx.expect_logs({})
	end)

	helpers.it("keeps the timer a cancellation started", function()
		local fx = waiting_replay()
		fx.script("timer.cancel", { function()
			fx.timers[1].timer, fx.paused = nil, true
			helpers.assert_eq(fx.owner.resume(), true)
			return true
		end })
		fx.owner.pause()
		fx.expect_calls({ "timer.cancel(<timer 1>)", ARM, "pause_requirements(<owner>)" })
		fx.owner.pause()
		helpers.assert_eq(fx.calls[1], "timer.cancel(<timer 2>)")
	end)
end)





-- ==========================================
-- ==========================================
-- ======= 3/ Reentrant Collaborators =======
-- ==========================================
-- ==========================================

helpers.describe("switcher interleaving: reentrant collaborators", function()
	helpers.it("refuses a switch asked by the model lookup of another", function()
		local fx = Fixture.ready()
		local nested
		fx.script("get_model_info", { function(default, name)
			nested = fx.switcher.switch_model("other")
			return default(name)
		end })
		fx.switcher.switch_model("new")
		helpers.assert_eq(fx.probes[1].ok(), true)
		helpers.assert_eq(nested, false, "the boundary stays closed between its inner ones")
		helpers.assert_eq(fx.switcher.switch_model("next"), true)
	end)

	helpers.it("parks a restart paused while the manager refused it", function()
		local fx = Fixture.ready({ state = { llm_model = "m" } })
		fx.script("check_requirements", { function()
			Resumable.pause(fx)
			return false
		end })
		local seen, accepted = dispatch(fx)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(seen, {}, "a parked restart is not cancelled")
		helpers.assert_eq(Resumable.resume(fx), true)
		Resumable.publish_resumed(fx)
		Resumable.deliver(fx.timers[1])
		helpers.assert_eq(fx.probes[2].ok(), true)
		helpers.assert_eq(seen, { "ok" })
	end)

	helpers.it("drops a restart superseded while its pause state was read", function()
		local fx = Fixture.ready({ state = { llm_model = "m" } })
		local inner
		fx.script("is_paused", { function()
			inner = dispatch(fx)
			return false
		end })
		local seen, accepted = dispatch(fx)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(seen, { "cancel superseded" })
		helpers.assert_eq(#fx.probes, 1)
		helpers.assert_eq(fx.probes[1].ok(), true)
		helpers.assert_eq(inner, { "ok" })
	end)

	helpers.it("refuses a boundary whose guard raises, whatever the trace says", function()
		local fx = Fixture.ready()
		fx.guard_raises = "No Model display update"
		helpers.assert_eq(fx.switcher.disable_model(), false)
		helpers.assert_eq(fx.state.llm_model, "old")
		fx.guard_raises = "Previous model identity resolution"
		fx.clear()
		helpers.assert_eq(fx.switcher.disable_model(), false)
		fx.expect_calls({ "profile_gate(<recovery capability>)" })
	end)

	helpers.it("restores the absence of a stored profile", function()
		local fx = Fixture.ready({ state = { llm_active_profile = Fixture.NIL } })
		fx.script("menu", { false })
		fx.switcher.switch_model("new")
		helpers.assert_eq(fx.probes[1].ok(), false)
		helpers.assert_eq(fx.calls[#fx.calls - 2], "set_active_profile(nil)")
	end)
end)
