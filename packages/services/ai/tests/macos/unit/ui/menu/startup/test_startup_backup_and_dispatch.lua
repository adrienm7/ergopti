--- tests/unit/ai/ui/menu/startup/test_startup_backup_and_dispatch.lua

--- ==============================================================================
--- MODULE: Startup Backup Check And Exact Dispatch
--- DESCRIPTION:
--- Covers the 3 s MLX backup check of the real startup controller, and the rule
--- both checks share: a terminal delivered before the manager committed the
--- dispatch is published after the commit, and dropped when it was refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_startup = Fixture.with_startup

--- Boots and fires only the backup check.
--- @return table check { on_ok, on_fail, opts }
local function dispatch_backup(f)
	f.boot()
	f.fire(3)
	f.forget()
	local arguments = f.arguments.mlx_check
	return { on_ok = arguments[2], on_fail = arguments[3], opts = arguments[4] }
end





-- ================================
-- ================================
-- ======= 1/ Backup Check ========
-- ================================
-- ================================

helpers.describe("startup backup check (1 of 3)", function()
	helpers.it("forces the MLX check with its own exact options", function()
		with_startup(function(f)
			f.boot()
			f.fire(3)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 3", "mlx_check model-a" })
			helpers.assert_eq(f.take_lines(), { "debug Startup MLX backup check fired for model-a." })
			local opts = f.arguments.mlx_check[4]
			helpers.assert_eq(opts.silent_notifications, false)
			helpers.assert_true(rawequal(opts.requirement_owner, f.requirement_owner))
			helpers.assert_eq(opts.is_current(), true)
			f.paused = true
			helpers.assert_eq(opts.is_current(), false)
			f.paused = false
			f.arguments.mlx_check[2]()
			helpers.assert_eq(opts.is_current(), false)
		end)
	end)

	helpers.it("settles the cycle when it answers first", function()
		with_startup(function(f)
			local check = dispatch_backup(f)
			helpers.assert_eq(check.on_ok(), true)
			helpers.assert_eq(f.take_calls(),
				{ "timer.cancel 0.5", "timer.cancel 1", "pause_requirements", "lock.release" })
			helpers.assert_eq(f.take_lines(), {
				"info Startup MLX backup check succeeded for model-a.",
				"debug Reactivating MLX predictions from backup check.",
			})
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("says when the AI was switched off meanwhile", function()
		with_startup(function(f)
			local check = dispatch_backup(f)
			f.state.llm_enabled = false
			helpers.assert_eq(check.on_ok(), true)
			helpers.assert_eq(f.take_lines()[2],
				"debug Backup check succeeded but AI was turned off meanwhile — not re-enabling.")
		end)
	end)

	helpers.it("retains a success whose lock will not open", function()
		with_startup(function(f)
			local check = dispatch_backup(f)
			f.answers["lock.release"] = false
			helpers.assert_eq(check.on_ok(), false)
			helpers.assert_eq(f.take_lines(), {
				"error Startup-cycle settlement remains unsettled after 'backup requirements success'.",
			})
		end)
	end)

	helpers.it("leaves the decision to the primary check when it fails", function()
		with_startup(function(f)
			local check = dispatch_backup(f)
			helpers.assert_eq(check.on_fail("exit 3"), true)
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.take_lines(), { "warn Startup MLX backup check failed for model-a." })
			helpers.assert_eq(f.state.llm_enabled, true)
			helpers.assert_eq(f.live(), { 0.5, 1 })
		end)
	end)
end)

helpers.describe("startup backup check (2 of 3)", function()
	helpers.it("discards the terminals of a superseded cycle", function()
		for _, change in ipairs({ function(f) f.epoch = 1 end, function(f) f.paused = true end }) do
			with_startup(function(f)
				local check = dispatch_backup(f)
				change(f)
				helpers.assert_eq(check.on_ok(), true)
				helpers.assert_eq(f.take_calls(), {})
				helpers.assert_eq(f.take_lines(),
					{ "debug Startup MLX backup check: stale success discarded (gen 0 != 0)." })
			end)
			with_startup(function(f)
				local check = dispatch_backup(f)
				change(f)
				helpers.assert_eq(check.on_fail("late"), false)
				helpers.assert_eq(f.take_lines(),
					{ "debug Startup backup failure terminal discarded after pause/supersession." })
			end)
		end
	end)

	helpers.it("discards a terminal the primary check already decided", function()
		for _, late in ipairs({ "on_ok", "on_fail" }) do
			with_startup(function(f)
				local check = dispatch_backup(f)
				f.fire(1)
				f.arguments.mlx_check[2]()
				f.forget()
				helpers.assert_eq(check[late](), late == "on_ok")
				helpers.assert_eq(f.take_calls(), {})
				helpers.assert_eq(f.take_lines(), { late == "on_ok"
					and "debug Startup MLX backup check: stale success discarded (gen 0 != 1)."
					or "debug Startup backup failure terminal discarded after pause/supersession." })
			end)
		end
	end)

	helpers.it("skips a backend, a model or a manager it cannot check", function()
		for name, change in pairs({
			backend = function(f) f.state.llm_backend = "ollama" end,
			switch = function(f) f.state.llm_enabled = false end,
			["no model"] = function(f) f.state.llm_model = nil end,
			["empty model"] = function(f) f.state.llm_model = "" end,
			manager = function(f) f.models.force_mlx_check = nil end,
		}) do
			with_startup(function(f)
				f.boot()
				change(f)
				f.fire(3)
				helpers.assert_eq(f.take_calls(), { "timer.cancel 3" }, name)
				helpers.assert_eq(f.take_lines(), {}, name)
			end)
		end
	end)
end)

helpers.describe("startup backup check (3 of 3)", function()
	helpers.it("ends the cycle when its dispatch is refused or raises", function()
		for _, case in ipairs({
			{ answer = false, errors = {} },
			{ answer = Fixture.silent, errors = {} },
			{
				answer = Fixture.raises("no python"),
				errors = { "error Callback 'Startup backup requirements dispatch' raised: no python." },
			},
		}) do
			with_startup(function(f)
				f.boot()
				f.answers.mlx_check = case.answer
				f.answers["lock.release"] = false
				f.fire(3)
				case.errors[#case.errors + 1] =
					"error Startup-cycle settlement remains unsettled after 'backup requirements dispatch'."
				helpers.assert_eq(f.take_lines("error"), case.errors)
				helpers.assert_eq(f.live(), {})
			end)
		end
	end)

	helpers.it("ends the cycle when the backup callback raises", function()
		with_startup(function(f)
			f.boot()
			f.state.llm_model = setmetatable({}, { __tostring = Fixture.raises("name torn") })
			f.answers["lock.release"] = false
			f.fire(3)
			helpers.assert_eq(f.take_lines("error"), {
				"error Startup timer 'backup' callback failed: name torn.",
				"error Startup-cycle settlement remains unsettled after 'backup callback'.",
			})
			helpers.assert_eq(f.live(), {})
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Exact Dispatch =========
-- ===================================
-- ===================================

helpers.describe("startup dispatch: a terminal before the commit (1 of 2)", function()
	helpers.it("publishes a buffered success once the dispatch committed", function()
		with_startup(function(f)
			local accepted, repeated
			f.answers.mlx_check = function(_, on_ok, on_fail)
				accepted = on_ok()
				repeated = on_fail("late")
				f.calls[#f.calls + 1] = "commit"
				return true
			end
			f.boot()
			f.fire(1)
			helpers.assert_eq(accepted, true)
			helpers.assert_eq(repeated, false, "one dispatch has one terminal")
			helpers.assert_eq(f.take_calls(), {
				"timer.cancel 1", "runtime mlx", "installed", "mlx_check model-a", "commit",
				"timer.cancel 0.5", "timer.cancel 3", "pause_requirements", "lock.release",
			})
			helpers.assert_eq(f.state.llm_enabled, true)
			helpers.assert_eq(f.arguments.mlx_check[2](), false)
		end)
	end)

	helpers.it("keeps the reason of a buffered failure", function()
		with_startup(function(f)
			f.answers.mlx_check = function(_, _, on_fail) return on_fail("exit 3") end
			f.boot()
			f.fire(1)
			helpers.assert_eq(f.take_lines("error"),
				{ "error Disabling LLM (requirements check failed: exit 3)." })
			helpers.assert_eq(f.state.llm_enabled, false)
		end)
	end)

	helpers.it("finishes a buffered failure whose first settlement was refused", function()
		with_startup(function(f)
			f.state.llm_backend = "ollama"
			f.answers.check = function(_, _, on_fail) return on_fail("exit 3") end
			local saves = 0
			f.answers.save = function()
				saves = saves + 1
				return saves > 1
			end
			f.boot()
			f.fire(1)
			helpers.assert_eq(saves, 2, "the abort of the dispatch carries the switch-off to its end")
			helpers.assert_eq(f.idle(), true)
			helpers.assert_eq(f.state.llm_enabled, false)
		end)
	end)

	helpers.it("drops the terminal of a refused dispatch, early or late", function()
		for _, answer in ipairs({ false, "yes", "raise" }) do
			with_startup(function(f)
				f.answers.check = function(_, on_ok)
					on_ok()
					if answer == "raise" then error("no daemon", 0) end
					return answer
				end
				f.state.llm_backend = "ollama"
				f.boot()
				f.fire(1)
				helpers.assert_eq(f.take_lines("info"), {}, "a refused dispatch verified nothing")
				helpers.assert_eq(f.idle(), true)
				helpers.assert_eq(f.arguments.check[2](), false)
				helpers.assert_eq(f.arguments.check[3]("late"), false)
				helpers.assert_eq(f.state.llm_enabled, true)
			end)
		end
	end)
end)

helpers.describe("startup dispatch: a terminal before the commit (2 of 2)", function()
	helpers.it("names the primary dispatch and terminal that raise", function()
		with_startup(function(f)
			f.answers.mlx_check = Fixture.raises("no python")
			f.boot()
			f.answers["lock.release"] = false
			f.fire(1)
			helpers.assert_eq(f.take_lines("error"), {
				"error Callback 'Startup requirements dispatch' raised: no python.",
				"error Startup-cycle settlement remains unsettled after 'requirements dispatch'.",
			})
		end)
		with_startup(function(f)
			f.boot()
			f.fire(1)
			f.forget()
			f.answers["lock.release"] = function() error(true, 0) end
			helpers.assert_eq(f.arguments.mlx_check[2](), false, "a raise is no success, whatever it carries")
			helpers.assert_eq(f.take_lines("error"),
				{ "error Callback 'Startup requirements dispatch terminal' raised: true." })
			f.answers["lock.release"] = nil
			helpers.assert_eq(f.owner.pause(), true, "the raising terminal left the stack")
		end)
	end)

	helpers.it("ends the cycle when a buffered terminal cannot settle", function()
		with_startup(function(f)
			local releases = 0
			f.answers["lock.release"] = function()
				releases = releases + 1
				return releases > 1
			end
			f.answers.mlx_check = function(_, on_ok) return on_ok() end
			f.boot()
			f.fire(1)
			helpers.assert_eq(releases, 2, "the refused terminal is compensated by the abort")
			helpers.assert_eq(f.idle(), true)
		end)
	end)
end)
