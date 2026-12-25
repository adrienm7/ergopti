--- tests/unit/ai/ui/menu/models/mutation_switcher/test_requirements.lua

--- ==============================================================================
--- MODULE: Model Switcher Guarded Requirements
--- DESCRIPTION:
--- Pins the guarded requirements check: what reaches the manager, how a terminal
--- answered during the dispatch is delivered, and how every kind of stale answer
--- is discarded with its reason.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")

--- Records every continuation of one guarded check.
--- @param fx table Fixture instance.
--- @param opts table|nil Options of the check.
--- @param answers table|nil Continuation results by name; `Fixture.THROW` raises.
--- @return table seen Texts of the continuations, in order.
--- @return any accepted Result of the check.
local function check(fx, opts, answers)
	local seen = {}
	local function continuation(name) return Fixture.recorder(seen, name, (answers or {})[name]) end
	local accepted = fx.switcher.guarded_check_requirements("m", continuation("ok"), continuation("fail"), opts,
		continuation("stale"))
	return seen, accepted
end

--- Scripts a manager that answers during its dispatch.
--- @param fx table Fixture instance.
--- @param answer function Receives the probe.
--- @param accepted any Result of the dispatch, true by default.
local function answer_during_dispatch(fx, answer, accepted)
	fx.script("check_requirements", { function()
		answer(fx.probes[#fx.probes])
		if accepted == nil then return true end
		return accepted
	end })
end





-- ===========================
-- ===========================
-- ======= 1/ Dispatch =======
-- ===========================
-- ===========================

helpers.describe("switcher guarded requirements: dispatch", function()
	helpers.it("forwards the options with its owner and a freshness probe", function()
		local fx = Fixture.ready()
		local opts = { port = 9 }
		local seen, accepted = check(fx, opts)
		helpers.assert_eq(accepted, true)
		fx.expect_calls({
			'check_requirements("m", {is_current=<function>, port=9, requirement_owner=<owner>})',
		})
		helpers.assert_eq(opts, { port = 9 }, "the caller's options stay untouched")
		helpers.assert_eq(seen, {})
		helpers.assert_eq(fx.probes[1].opts.is_current(), true)
	end)

	helpers.it("accepts a check without options or continuations", function()
		local fx = Fixture.ready()
		helpers.assert_eq(fx.switcher.guarded_check_requirements("m", nil, nil, "none"), true)
		fx.expect_calls({ 'check_requirements("m", {is_current=<function>, requirement_owner=<owner>})' })
		helpers.assert_eq(fx.probes[1].ok(), true, "a missing continuation settles the check")
		helpers.assert_eq(fx.probes[1].ok(), false, "a settled check answers once")
	end)

	helpers.it("forwards no owner when the switcher holds none", function()
		local fx = Fixture.ready({ ctx = function(ctx) ctx.script_control = nil end })
		check(fx)
		fx.expect_calls({ 'check_requirements("m", {is_current=<function>})' })
	end)

	for _, outcome in ipairs({ false, Fixture.NIL, "yes", Fixture.THROW }) do
		local label = outcome == Fixture.NIL and "nil" or outcome == Fixture.THROW and "an exception"
			or tostring(outcome)
		helpers.it("fails once when the manager refuses with " .. label, function()
			local fx = Fixture.ready()
			fx.script("check_requirements", { outcome })
			local seen, accepted = check(fx)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(seen, { "fail" })
			helpers.assert_eq(fx.probes[1].ok(), false)
			helpers.assert_eq(fx.probes[1].fail(), false)
			helpers.assert_eq(seen, { "fail" }, "a refused dispatch ignores its late answers")
			fx.expect_logs(outcome == Fixture.THROW
				and { "ERROR Callback 'Model requirements dispatch' raised: check_requirements down" } or {})
		end)
	end

	helpers.it("logs a failure continuation that raises after a refusal", function()
		local fx = Fixture.ready()
		fx.script("check_requirements", { false })
		local _, accepted = check(fx, nil, { fail = Fixture.THROW })
		helpers.assert_eq(accepted, false)
		fx.expect_logs({ "ERROR Callback 'Model requirements dispatch failure' raised: fail down" })
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Terminal Answers =======
-- ===================================
-- ===================================

helpers.describe("switcher guarded requirements: answers", function()
	for _, kind in ipairs({ "ok", "fail" }) do
		helpers.it("delivers one late " .. kind .. " answer with its arguments", function()
			local fx = Fixture.ready()
			local seen = check(fx)
			helpers.assert_eq(fx.probes[1][kind](1, nil, nil), true)
			helpers.assert_eq(seen, { kind .. " 1 nil nil" })
			helpers.assert_eq(fx.probes[1].ok(), false)
			helpers.assert_eq(fx.probes[1].fail(), false)
			helpers.assert_eq(seen, { kind .. " 1 nil nil" }, "only the first answer counts")
			fx.expect_logs({})
		end)

		helpers.it("holds the first " .. kind .. " answered during the dispatch until it is accepted", function()
			local fx = Fixture.ready()
			local during
			answer_during_dispatch(fx, function(probe)
				during = { probe[kind](1, nil, nil), probe.ok("late"), probe.fail("late") }
			end)
			local seen, accepted = check(fx)
			helpers.assert_eq(during, { true, false, false })
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(seen, { kind .. " 1 nil nil" })
		end)

		helpers.it("drops a " .. kind .. " answered during a refused dispatch", function()
			local fx = Fixture.ready()
			answer_during_dispatch(fx, function(probe) probe[kind]("early") end, false)
			local seen, accepted = check(fx)
			helpers.assert_eq(accepted, false)
			helpers.assert_eq(seen, { "fail" }, "the refusal is the only answer")
		end)

		for _, answer in ipairs({ false, "yes", Fixture.THROW }) do
			helpers.it("reports a " .. kind .. " continuation that answers "
				.. (answer == Fixture.THROW and "an exception" or tostring(answer)), function()
				local fx = Fixture.ready()
				answer_during_dispatch(fx, function(probe) probe[kind]() end)
				local seen, accepted = check(fx, nil, { [kind] = answer })
				helpers.assert_eq(accepted, false)
				helpers.assert_eq(seen, { kind })
				local label = kind == "ok" and "success" or "failure"
				fx.expect_logs(answer == Fixture.THROW and { "ERROR Callback 'Model requirements " .. label
					.. " continuation' raised: " .. kind .. " down" } or {})
				check(fx, nil, { [kind] = answer })
				helpers.assert_eq(fx.probes[2][kind](), false, "a late answer reports the same refusal")
			end)
		end
	end
end)





-- ================================
-- ================================
-- ======= 3/ Stale Answers =======
-- ================================
-- ================================

helpers.describe("switcher guarded requirements: stale answers", function()
	local reasons = {
		{ "backend", function(fx) fx.state.llm_backend = "mlx" end },
		{ "request", function(fx) check(fx) end },
		{ "pause_epoch", function(fx) fx.epoch = 8 end },
		{ "paused", function(fx) fx.running = false end },
		{ "paused", function(fx) fx.running = "yes" end },
		{ "backend", function(fx)
			fx.epoch, fx.running, fx.state.llm_backend = 8, false, "mlx"
			check(fx)
		end },
		{ "request", function(fx)
			fx.epoch, fx.running = 8, false
			check(fx)
		end },
		{ "pause_epoch", function(fx) fx.epoch, fx.running = 8, false end },
	}
	for index, case in ipairs(reasons) do
		local reason, change = case[1], case[2]
		for _, kind in ipairs({ "ok", "fail" }) do
			helpers.it(string.format("discards a late %s for reason %s (%d)", kind, reason, index), function()
				local fx = Fixture.ready()
				local seen = check(fx)
				change(fx)
				helpers.assert_eq(fx.probes[1].opts.is_current(), false)
				fx.clear()
				helpers.assert_eq(fx.probes[1][kind]("lost"), true)
				helpers.assert_eq(seen, { "stale " .. reason })
				fx.expect_logs({ string.format("DEBUG Stale %s-callback discarded (reason=%s, model=m, "
					.. "backend=ollama, current_backend=%s).", kind, reason, fx.state.llm_backend) })
				helpers.assert_eq(fx.probes[1][kind](), false)
				helpers.assert_eq(seen, { "stale " .. reason }, "the stale continuation runs once")
			end)
		end
	end

	for _, kind in ipairs({ "ok", "fail" }) do
		helpers.it("settles a stale " .. kind .. " without a stale continuation", function()
			local fx = Fixture.ready()
			local answered = 0
			local function answer()
				answered = answered + 1
				return true
			end
			fx.switcher.guarded_check_requirements("m", answer, answer)
			fx.running = false
			helpers.assert_eq(fx.probes[1][kind](), false)
			fx.running = true
			helpers.assert_eq(fx.probes[1][kind](), false, "a stale answer cannot be delivered again")
			helpers.assert_eq(answered, 0)
		end)

		helpers.it("logs a stale continuation that raises after " .. kind, function()
			local fx = Fixture.ready()
			check(fx, nil, { stale = Fixture.THROW })
			fx.running = false
			helpers.assert_eq(fx.probes[1][kind](), false)
			helpers.assert_eq(fx.logs[2], "ERROR Callback 'Stale model-" .. (kind == "ok" and "success" or "failure")
				.. " continuation' raised: stale down")
		end)
	end
end)





-- =====================================
-- =====================================
-- ======= 4/ Configuration Only =======
-- =====================================
-- =====================================

helpers.describe("switcher guarded requirements: configuration while off", function()
	helpers.it("succeeds at once without asking the manager", function()
		local fx = Fixture.ready({ state = { llm_enabled = false } })
		local seen, accepted = check(fx, { configuration_only = true })
		helpers.assert_eq(accepted, true)
		helpers.assert_eq(seen, { "ok" })
		fx.expect_calls({})
	end)

	for _, enabled in ipairs({ true, Fixture.NIL }) do
		helpers.it("is stale when predictions are "
			.. (enabled == true and "on" or "in an unknown state"), function()
			local fx = Fixture.ready({ state = { llm_enabled = enabled } })
			fx.running = false
			local seen, accepted = check(fx, { configuration_only = true })
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(seen, { "stale enabled" })
			fx.expect_calls({})
		end)
	end

	for _, flag in ipairs({ false, "yes" }) do
		helpers.it("asks the manager when the option is " .. tostring(flag), function()
			local fx = Fixture.ready()
			local seen = check(fx, { configuration_only = flag })
			helpers.assert_eq(#fx.probes, 1)
			helpers.assert_eq(fx.probes[1].ok(), true)
			helpers.assert_eq(seen, { "ok" })
		end)
	end
end)
