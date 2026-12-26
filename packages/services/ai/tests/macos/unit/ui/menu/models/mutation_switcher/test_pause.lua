--- tests/unit/ai/ui/menu/models/mutation_switcher/test_pause.lua

--- ==============================================================================
--- MODULE: Model Switcher Ownership and Pause
--- DESCRIPTION:
--- Pins what the switcher acquires at construction, what it refuses without it,
--- and how its pause owner fences checks and holds the MLX prediction lock
--- across PAUSE, RESUME and a rollback.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")

local CREATE = 'create_requirement_owner("model_switcher")'
local REGISTER = 'register_pause_owner("llm_model_switcher", <pause owner>)'
local JOIN = "pause_requirements(<owner>)"
local HOLD, RELEASE = "locks.ensure_locked(<lease>)", "locks.release(<lease>)"

--- Builds a switcher whose MLX switch waits with the prediction lock held.
--- @return table fx
local function locked_switch()
	local fx = Fixture.ready({ state = { llm_backend = "mlx" } })
	helpers.assert_eq(fx.switcher.switch_model("new"), true)
	fx.clear()
	return fx
end





-- ===============================
-- ===============================
-- ======= 1/ Construction =======
-- ===============================
-- ===============================

helpers.describe("switcher ownership: construction", function()
	helpers.it("acquires its requirement owner, then registers its pause owner", function()
		local fx = Fixture.new()
		fx.expect_calls({ CREATE, REGISTER })
		fx.expect_logs({})
		helpers.assert_eq(fx.switcher.scope_idle(), true)
	end)

	helpers.it("builds the shared lock registry when none is given", function()
		local fx = Fixture.new({
			state = { llm_backend = "mlx" },
			ctx = function(ctx) ctx.prediction_locks = nil end,
		})
		fx.expect_calls({ "PredictionLockRegistry.new({keymap=<keymap>, state=<state>})", CREATE, REGISTER })
		fx.switcher.switch_model("new")
		helpers.assert_eq(fx.calls[2], "locks.acquire(<lease>)")
	end)

	helpers.it("works without coordinator, gates or epoch", function()
		local fx = Fixture.new({ ctx = function(ctx)
			ctx.script_control, ctx.prediction_locks = "none", "none"
			ctx.runtime_gate, ctx.pause_epoch, ctx.profile_mutation_gate = "none", "none", nil
		end })
		fx.expect_calls({ "PredictionLockRegistry.new({keymap=<keymap>, state=<state>})" })
		fx.expect_logs({})
		helpers.assert_eq(fx.switcher.switch_model("new"), true)
		helpers.assert_eq(fx.probes[1].ok(), true)
		helpers.assert_eq(fx.state.llm_model, "new")
	end)

	local NO_OWNER = "ERROR Model switching has no exact requirement-task owner."
	local NO_FACTORY = "ERROR Model-switch requirement-owner factory is unavailable."
	local REFUSED_OWNER = "ERROR Model-switch requirement-owner creation was refused."
	local NO_API = "ERROR Script-control pause-owner registration API is unavailable for model switching."
	local REFUSED_PAUSE = "ERROR Model-switch pause-owner registration was refused."
	local function script(name, outcome)
		return { before = function(fx) fx.script(name, { outcome }) end }
	end
	local refusals = {
		{ "no owner factory", { before = function(fx) fx.manager.create_requirement_owner = nil end },
			{}, { NO_FACTORY, NO_OWNER } },
		{ "a refused owner", script("create_requirement_owner", false), { CREATE }, { REFUSED_OWNER, NO_OWNER } },
		{ "an owner factory that raises", script("create_requirement_owner", Fixture.THROW), { CREATE },
			{
				"ERROR Callback 'Model-switch requirement-owner creation' raised: create_requirement_owner down",
				REFUSED_OWNER, NO_OWNER,
			} },
		{ "no registration", { before = function(fx) fx.control.register_pause_owner = nil end },
			{ CREATE }, { NO_API } },
		{ "a refused registration", script("register_pause_owner", false), { CREATE, REGISTER }, { REFUSED_PAUSE } },
		{ "an ambiguous registration", script("register_pause_owner", "yes"), { CREATE, REGISTER },
			{ REFUSED_PAUSE } },
		{ "a registration that raises", script("register_pause_owner", Fixture.THROW), { CREATE, REGISTER },
			{
				"ERROR Callback 'Model-switch pause-owner registration' raised: register_pause_owner down",
				REFUSED_PAUSE,
			} },
	}
	for _, case in ipairs(refusals) do
		helpers.it("refuses every model change after " .. case[1], function()
			local fx = Fixture.new(case[2])
			fx.expect_calls(case[3])
			fx.expect_logs(case[4])
			helpers.assert_eq(fx.switcher.switch_model("new"), false)
			fx.expect_logs({
				"DEBUG Executing switch_model('new')…",
				"ERROR Model switch refused because its pause owner is not registered.",
			})
			helpers.assert_eq(fx.switcher.disable_model(), false)
			fx.expect_logs({ "ERROR No Model transition refused because its pause owner is not registered." })
			fx.expect_calls({})
			fx.expect_identity("old/1/old-mlx/old-ollama/basic")
		end)
	end
end)





-- ==============================
-- ==============================
-- ======= 2/ Pause Owner =======
-- ==============================
-- ==============================

helpers.describe("switcher ownership: pause owner", function()
	helpers.it("fences a pending check and joins its native task", function()
		local fx = Fixture.ready()
		fx.switcher.switch_model("new")
		fx.clear()
		helpers.assert_eq(fx.owner.pause(), true)
		fx.expect_calls({ JOIN })
		helpers.assert_eq(fx.probes[1].opts.is_current(), false)
		helpers.assert_eq(fx.owner.resume(), true)
		fx.expect_calls({}, "a switch without a lock has nothing to restore")
		fx.probes[1].ok()
		fx.expect_identity("old/1/old-mlx/old-ollama/basic")
	end)

	for _, outcome in ipairs({ false, Fixture.NIL, "yes", Fixture.THROW }) do
		helpers.it("refuses the pause when the join answers " .. (outcome == Fixture.THROW and "an exception"
			or outcome == Fixture.NIL and "nil" or tostring(outcome)), function()
			local fx = locked_switch()
			fx.script("pause_requirements", { outcome })
			helpers.assert_eq(fx.owner.pause(), false)
			fx.expect_calls({ JOIN, HOLD }, "the lock is held although the join failed")
			fx.expect_logs(outcome == Fixture.THROW and {
				"ERROR Callback 'Model-switch requirement-task pause' raised: pause_requirements down",
			} or {})
		end)
	end

	helpers.it("refuses the pause without a join primitive", function()
		local fx = Fixture.ready()
		fx.manager.pause_requirements = nil
		helpers.assert_eq(fx.owner.pause(), false)
		fx.expect_logs({ "ERROR Model-switch requirement pause primitive is unavailable." })
	end)

	helpers.it("holds the prediction lock across the pause and releases it at RESUME", function()
		local fx = locked_switch()
		fx.running = false
		helpers.assert_eq(fx.owner.pause(), true)
		fx.expect_calls({ JOIN, HOLD })
		fx.epoch = fx.epoch + 1
		helpers.assert_eq(fx.owner.resume(), true, "the pause owner restores before the runtime gate opens")
		fx.expect_calls({ RELEASE })
		fx.expect_logs({ "DEBUG MLX model switch: predictions unlocked." })
		helpers.assert_eq(fx.switcher.scope_idle(), true)
		helpers.assert_eq(fx.owner.resume(), true)
		fx.expect_calls({}, "a released lock is not released twice")
	end)

	for _, answer in ipairs({ false, "yes" }) do
		helpers.it("refuses the pause when the lock answers " .. tostring(answer), function()
			local fx = locked_switch()
			fx.script("locks.ensure_locked", { answer })
			helpers.assert_eq(fx.owner.pause(), false)
		end)

		helpers.it("keeps the lock when RESUME cannot release it: " .. tostring(answer), function()
			local fx = locked_switch()
			fx.owner.pause()
			fx.clear()
			fx.script("locks.release", { answer })
			helpers.assert_eq(fx.owner.resume(), false)
			fx.expect_logs({ "ERROR MLX prediction unlock was refused; exact owner retained for retry." })
			helpers.assert_eq(fx.switcher.scope_idle(), false)
			fx.clear()
			helpers.assert_eq(fx.owner.resume(), true)
			fx.expect_calls({ RELEASE })
		end)
	end
end)

helpers.describe("switcher ownership: pause owner across epochs", function()
	helpers.it("takes the lock back when a resume of the same epoch rolls back", function()
		local fx = locked_switch()
		fx.owner.pause()
		fx.epoch = fx.epoch + 1
		fx.owner.resume()
		fx.clear()
		helpers.assert_eq(fx.owner.pause(), true)
		fx.expect_calls({ JOIN, HOLD })
		helpers.assert_eq(fx.switcher.scope_idle(), false, "the lock is owned again")
		helpers.assert_eq(fx.owner.resume(), true)
		fx.expect_calls({ RELEASE })
	end)

	helpers.it("reads the lock again for a pause of another epoch", function()
		local fx = locked_switch()
		fx.owner.pause()
		fx.owner.resume()
		fx.epoch = fx.epoch + 1
		fx.clear()
		helpers.assert_eq(fx.owner.pause(), true)
		fx.expect_calls({ JOIN }, "no switch holds the lock any more")

		fx.owner.resume()
		fx.epoch = fx.epoch + 1
		fx.switcher.switch_model("newer")
		fx.clear()
		fx.owner.pause()
		fx.expect_calls({ JOIN, HOLD })
	end)

	helpers.it("takes the lock back when a refused pause of one epoch is retried", function()
		local fx = locked_switch()
		fx.script("pause_requirements", { false })
		helpers.assert_eq(fx.owner.pause(), false)
		-- The abandoned switch gives its lock back between the two attempts.
		fx.state.llm_backend = "ollama"
		fx.probes[1].fail()
		helpers.assert_eq(fx.switcher.scope_idle(), true)
		fx.clear()
		helpers.assert_eq(fx.owner.pause(), true)
		fx.expect_calls({ JOIN, HOLD })
	end)

	helpers.it("leaves the lock of a switch started after an unlocked pause", function()
		local fx = Fixture.ready({ state = { llm_backend = "mlx" } })
		fx.owner.pause()
		fx.switcher.switch_model("new")
		fx.clear()
		helpers.assert_eq(fx.owner.resume(), true)
		fx.expect_calls({}, "the running switch still needs its lock")
		helpers.assert_eq(fx.switcher.scope_idle(), false)
	end)

	helpers.it("resumes before any pause", function()
		local fx = Fixture.ready()
		helpers.assert_eq(fx.owner.resume(), true)
		fx.expect_calls({})
	end)

	helpers.it("still replays a parked restart when the lock cannot be released", function()
		local fx = Fixture.ready({ state = { llm_backend = "mlx" } })
		fx.switcher.dispatch_resumable_requirements("old")
		-- A switch that failed to release keeps the lock without superseding.
		fx.switcher.switch_model("new")
		fx.switcher.dispatch_resumable_requirements("old")
		fx.owner.pause()
		fx.paused = true
		fx.clear()
		fx.script("locks.release", { false })
		helpers.assert_eq(fx.owner.resume(), false)
		fx.expect_calls({ RELEASE, "timer.after(0, <function>)" })
	end)
end)





-- ==================================
-- ==================================
-- ======= 3/ Prediction Lock =======
-- ==================================
-- ==================================

helpers.describe("switcher ownership: prediction lock", function()
	helpers.it("locks predictions only for an enabled MLX switch", function()
		local fx = Fixture.ready({ state = { llm_backend = "mlx" } })
		helpers.assert_eq(fx.switcher.switch_model("new"), true)
		helpers.assert_eq(fx.calls[2], "locks.acquire(<lease>)")
		helpers.assert_eq(fx.logs[2], "DEBUG MLX model switch: predictions locked during server restart.")
		helpers.assert_eq(fx.switcher.scope_idle(), false)

		fx = Fixture.ready()
		fx.switcher.switch_model("new")
		helpers.assert_eq(#fx.calls, 2)
		helpers.assert_eq(fx.switcher.scope_idle(), true)

		for _, enabled in ipairs({ false, Fixture.NIL }) do
			fx = Fixture.ready({ state = { llm_backend = "mlx", llm_enabled = enabled } })
			fx.switcher.switch_model("new")
			helpers.assert_eq(fx.calls[2]:match("^locks"), nil)
			helpers.assert_eq(fx.switcher.scope_idle(), true)
		end
	end)

	for _, answer in ipairs({ false, "yes" }) do
		helpers.it("refuses the switch when the lock answers " .. tostring(answer), function()
			local fx = Fixture.ready({ state = { llm_backend = "mlx" } })
			fx.script("locks.acquire", { answer })
			helpers.assert_eq(fx.switcher.switch_model("new"), false)
			fx.expect_calls({ "profile_gate(<recovery capability>)", "locks.acquire(<lease>)", RELEASE })
			fx.expect_logs({
				"DEBUG Executing switch_model('new')…",
				"ERROR MLX prediction lock was refused; exact recovery ownership retained.",
				"DEBUG MLX model switch: predictions unlocked.",
			})
			helpers.assert_eq(fx.switcher.scope_idle(), true)
		end)
	end

	helpers.it("keeps the lock while the runtime gate is closed", function()
		for _, gate in ipairs({ false, "yes", Fixture.THROW }) do
			local fx = locked_switch()
			-- The freshness probe of the answer reads the gate first.
			fx.script("runtime_gate", { Fixture.OK, gate })
			helpers.assert_eq(fx.probes[1].fail(), false)
			fx.expect_calls({})
			fx.expect_logs(gate == Fixture.THROW and {
				"WARN switch_model('new') failed — restoring predictions.",
				"ERROR Callback 'MLX model-switch runtime gate' raised: runtime_gate down",
			} or { "WARN switch_model('new') failed — restoring predictions." })
			helpers.assert_eq(fx.switcher.scope_idle(), false)
		end
	end)
end)

helpers.describe("switcher ownership: prediction lock release", function()
	helpers.it("keeps the lock of a finished or abandoned switch while the gate is closed", function()
		local fx = locked_switch()
		fx.script("runtime_gate", { Fixture.OK, false })
		helpers.assert_eq(fx.probes[1].ok(), false)
		helpers.assert_eq(fx.calls[#fx.calls]:match("^locks"), nil)
		helpers.assert_eq(fx.switcher.scope_idle(), false)

		fx = locked_switch()
		fx.state.llm_backend, fx.running = "ollama", false
		helpers.assert_eq(fx.probes[1].ok(), false)
		fx.expect_calls({})

		fx = locked_switch()
		fx.script("runtime_gate", { Fixture.OK, false })
		helpers.assert_eq(fx.switcher.disable_model(), false)
		fx.expect_calls({ "profile_gate(<recovery capability>)" })

		fx = Fixture.ready({ state = { llm_backend = "mlx" } })
		fx.script("locks.acquire", { false })
		fx.script("runtime_gate", { Fixture.OK, false })
		helpers.assert_eq(fx.switcher.switch_model("new"), false)
		helpers.assert_eq(fx.calls[#fx.calls], "locks.acquire(<lease>)")
	end)

	helpers.it("releases the lock when the requirements fail", function()
		local fx = locked_switch()
		helpers.assert_eq(fx.probes[1].fail(), true)
		fx.expect_calls({ RELEASE })
		fx.expect_logs({
			"WARN switch_model('new') failed — restoring predictions.",
			"DEBUG MLX model switch: predictions unlocked.",
		})
		fx.expect_identity("old/1/old-mlx/old-ollama/basic")
	end)

	helpers.it("releases the lock of a switch whose backend changed", function()
		local fx = locked_switch()
		fx.state.llm_backend = "ollama"
		helpers.assert_eq(fx.probes[1].ok(), true)
		fx.expect_calls({ RELEASE })
		helpers.assert_eq(fx.switcher.scope_idle(), true)
	end)

	helpers.it("leaves the lock to the switch that superseded it", function()
		local fx = locked_switch()
		fx.switcher.switch_model("newer")
		fx.clear()
		helpers.assert_eq(fx.probes[1].ok(), true)
		fx.expect_calls({})
		helpers.assert_eq(fx.switcher.scope_idle(), false)
		helpers.assert_eq(fx.probes[2].fail(), true)
		fx.expect_calls({ RELEASE })
	end)
end)
