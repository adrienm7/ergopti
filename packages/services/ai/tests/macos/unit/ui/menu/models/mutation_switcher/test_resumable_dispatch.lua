--- tests/unit/ai/ui/menu/models/mutation_switcher/test_resumable_dispatch.lua

--- ==============================================================================
--- MODULE: Model Switcher Resumable Dispatch
--- DESCRIPTION:
--- Pins the requirements intent of a port restart: what reaches the manager, its
--- single terminal, the restart it supersedes, and every reason it is refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.models_mutation.switcher_fixture")
local Resumable = require("tests.support.ai.models_mutation.switcher_resumable")
local DISPATCH = Resumable.DISPATCH
local ready = Resumable.ready
local dispatch = Resumable.dispatch
local pause = Resumable.pause
local resume = Resumable.resume
local publish_resumed = Resumable.publish_resumed
local deliver = Resumable.deliver





-- ===========================
-- ===========================
-- ======= 1/ Dispatch =======
-- ===========================
-- ===========================

helpers.describe("switcher resumable requirements: dispatch", function()
	for _, kind in ipairs({ "ok", "fail" }) do
		helpers.it("settles once on a late " .. kind, function()
			local fx = ready()
			local seen, accepted = dispatch(fx)
			helpers.assert_eq(accepted, true)
			fx.expect_calls({ DISPATCH })
			helpers.assert_eq(fx.switcher.scope_idle(), false, "a pending restart owns the scope")
			helpers.assert_eq(fx.probes[1][kind](1, nil), true)
			helpers.assert_eq(seen, { (kind == "ok" and "ok" or "cancel") .. " 1 nil" })
			helpers.assert_eq(fx.switcher.scope_idle(), true)
			fx.expect_logs({})
		end)
	end

	helpers.it("needs no terminal callbacks nor options", function()
		local fx = ready()
		helpers.assert_eq(fx.switcher.dispatch_resumable_requirements("m", nil, nil, "none"), true)
		fx.expect_calls({ 'check_requirements("m", {is_current=<function>, requirement_owner=<owner>})' })
		helpers.assert_eq(fx.probes[1].ok(), true)
		helpers.assert_eq(fx.switcher.scope_idle(), true)
	end)

	for _, answer in ipairs({ false, "yes", Fixture.THROW }) do
		helpers.it("reports a terminal that answers "
			.. (answer == Fixture.THROW and "an exception" or tostring(answer)), function()
			local fx = ready()
			dispatch(fx, answer)
			helpers.assert_eq(fx.probes[1].ok(), false)
			helpers.assert_eq(fx.switcher.scope_idle(), true)
			fx.expect_logs(answer == Fixture.THROW
				and { "ERROR Callback 'Resumable requirement terminal' raised: ok down" } or {})
		end)
	end

	helpers.it("captures the options when it is called", function()
		local fx = ready()
		local opts = { port = 9 }
		fx.switcher.dispatch_resumable_requirements("m", nil, nil, opts)
		opts.port = 10
		pause(fx)
		resume(fx)
		publish_resumed(fx)
		fx.clear()
		deliver(fx.timers[1])
		fx.expect_calls({ DISPATCH })
	end)
end)

helpers.describe("switcher resumable requirements: succession", function()
	helpers.it("refuses a missing model and keeps the pending restart", function()
		local fx = ready()
		local seen = dispatch(fx)
		helpers.assert_eq(fx.switcher.dispatch_resumable_requirements(""), false)
		helpers.assert_eq(fx.switcher.dispatch_resumable_requirements(42), false)
		helpers.assert_eq(seen, {})
		helpers.assert_eq(#fx.probes, 1)
	end)

	helpers.it("cancels the restart it supersedes and fences its native answer", function()
		local fx = ready()
		local first = dispatch(fx)
		local fenced
		local second
		fx.script("check_requirements", { function()
			fenced = fx.probes[1].opts.is_current()
			return true
		end })
		second = dispatch(fx)
		helpers.assert_eq(first, { "cancel superseded" })
		helpers.assert_eq(fenced, false)
		helpers.assert_eq(fx.probes[1].ok(), false)
		helpers.assert_eq(first, { "cancel superseded" })
		helpers.assert_eq(second, {})
		helpers.assert_eq(fx.probes[2].ok(), true)
		helpers.assert_eq(second, { "ok" })
	end)

	helpers.it("fences the native answer before it tells the superseded caller", function()
		local fx = ready()
		local current
		fx.switcher.dispatch_resumable_requirements("m", nil, function()
			current = fx.probes[1].opts.is_current()
			return true
		end)
		dispatch(fx)
		helpers.assert_eq(current, false)
	end)

	helpers.it("keeps the restart a superseded caller started, and refuses the one it overtook", function()
		local fx = ready()
		local newest, newest_accepted
		fx.switcher.dispatch_resumable_requirements("m", nil, function()
			newest, newest_accepted = dispatch(fx)
			return true
		end)
		local overtaken, accepted = dispatch(fx)
		helpers.assert_eq({ newest_accepted, accepted }, { true, false })
		helpers.assert_eq(#fx.probes, 2, "the overtaken restart checks nothing")
		helpers.assert_eq(fx.probes[2].ok(), true)
		helpers.assert_eq(newest, { "ok" })
		helpers.assert_eq(overtaken, {})
		helpers.assert_eq(fx.switcher.scope_idle(), true)
	end)
end)

helpers.describe("switcher resumable requirements: refusals", function()
	helpers.it("does not start a successor when the superseded caller refuses", function()
		local fx = ready()
		dispatch(fx, false)
		local seen, accepted = dispatch(fx)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(seen, {})
		helpers.assert_eq(#fx.probes, 1)
	end)

	helpers.it("cancels when the manager refuses", function()
		local fx = ready()
		fx.script("check_requirements", { false })
		local seen, accepted = dispatch(fx)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(seen, { "cancel" })
		helpers.assert_eq(fx.switcher.scope_idle(), true)
	end)

	helpers.it("cancels with the reason of a stale answer", function()
		local fx = ready()
		local seen = dispatch(fx)
		fx.state.llm_backend = "mlx"
		helpers.assert_eq(fx.probes[1].ok(), true)
		helpers.assert_eq(seen, { "cancel backend" })
		helpers.assert_eq(fx.switcher.scope_idle(), true)
	end)

	helpers.it("cancels when the runtime is unavailable", function()
		local fx = ready()
		fx.running = false
		local seen, accepted = dispatch(fx)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(seen, { "cancel runtime_unavailable" })
		helpers.assert_eq(fx.switcher.scope_idle(), true)
		fx.expect_calls({})
	end)
end)

helpers.describe("switcher resumable requirements: runtime lost", function()
	helpers.it("cancels a first dispatch whose runtime goes away between its two checks", function()
		local fx = ready()
		fx.script("runtime_gate", { Fixture.OK, false })
		local seen, accepted = dispatch(fx)
		helpers.assert_eq(accepted, false)
		helpers.assert_eq(seen, { "cancel runtime_unavailable" })
		helpers.assert_eq(fx.switcher.scope_idle(), true)
		fx.expect_calls({})
	end)

	helpers.it("keeps a replay whose runtime goes away between its two checks for the next RESUME", function()
		local fx, seen = Resumable.waiting_replay()
		fx.script("runtime_gate", { Fixture.OK, false })
		deliver(fx.timers[1])
		helpers.assert_eq(seen, {})
		helpers.assert_eq(fx.switcher.scope_idle(), false)
		pause(fx)
		helpers.assert_eq(resume(fx), true)
		publish_resumed(fx)
		deliver(fx.timers[2])
		helpers.assert_eq(fx.probes[2].ok(), true)
		helpers.assert_eq(seen, { "ok" })
	end)

	helpers.it("names both runtime gates when they raise", function()
		local fx = ready()
		fx.script("runtime_gate", { Fixture.THROW })
		local _, accepted = dispatch(fx)
		helpers.assert_eq(accepted, false)
		fx.expect_logs({
			"ERROR Callback 'Resumable requirement preflight runtime gate' raised: runtime_gate down",
		})
		fx.script("runtime_gate", { Fixture.OK, Fixture.THROW })
		_, accepted = dispatch(fx)
		helpers.assert_eq(accepted, false)
		fx.expect_logs({
			"ERROR Callback 'Resumable requirement dispatch runtime gate' raised: runtime_gate down",
		})
		helpers.assert_eq(fx.owner.resume(), true, "a restart that was never parked has nothing to replay")
		fx.expect_calls({})
	end)

	for _, published in ipairs({ Fixture.NIL, "yes", Fixture.THROW }) do
		helpers.it("dispatches when the published pause state is "
			.. (published == Fixture.THROW and "an exception" or published == Fixture.NIL and "nil" or published),
			function()
				local fx = ready()
				fx.script("is_paused", { published })
				local _, accepted = dispatch(fx)
				helpers.assert_eq(accepted, true)
				fx.expect_calls({ DISPATCH })
			end)
	end
end)

helpers.describe("switcher resumable requirements: coordinator", function()
	helpers.it("dispatches when the coordinator publishes no pause state", function()
		local fx = ready({ ctx = function(_, instance) instance.control.is_paused = nil end })
		local _, accepted = dispatch(fx)
		helpers.assert_eq(accepted, true)
		fx.expect_calls({ DISPATCH })
		fx.expect_logs({})
	end)

	local REFUSED = "ERROR Resumable requirements refused without an exact registered owner."
	helpers.it("refuses without a pause coordinator", function()
		local fx = ready({ ctx = function(ctx) ctx.script_control = nil end })
		local _, accepted = dispatch(fx)
		helpers.assert_eq(accepted, false)
		fx.expect_calls({})
		fx.expect_logs({ REFUSED })
	end)

	helpers.it("refuses when its pause owner was not registered", function()
		local fx = ready({ before = function(instance)
			instance.script("register_pause_owner", { false })
		end })
		local _, accepted = dispatch(fx)
		helpers.assert_eq(accepted, false)
		fx.expect_calls({})
		fx.expect_logs({ REFUSED })
	end)
end)
