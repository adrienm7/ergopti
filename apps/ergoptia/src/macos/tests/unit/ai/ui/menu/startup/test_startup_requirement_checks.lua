--- tests/unit/ai/ui/menu/startup/test_startup_requirement_checks.lua

--- ==============================================================================
--- MODULE: Startup Requirement Checks
--- DESCRIPTION:
--- Fires the 1 s primary check and the 3 s backup check of the real startup
--- controller and asserts what each terminal publishes: the retries over an
--- empty model cache, the exact dispatch options and the lock release.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_startup = Fixture.with_startup
local join, dispatch = Fixture.join, Fixture.dispatch_check
local SETTLED = { "timer.cancel 0.5", "timer.cancel 3", "pause_requirements" }





-- ================================
-- ================================
-- ======= 1/ Primary Check =======
-- ================================
-- ================================

helpers.describe("startup requirements: the primary check (1 of 3)", function()
	for _, case in ipairs({
		{ backend = "mlx", port = "mlx_check", lines = { "debug Startup MLX: forcing requirements check for model-a." } },
		{ backend = "ollama", port = "check", lines = {}, reports_unreachable = true },
	}) do
		helpers.it("dispatches the exact " .. case.backend .. " check", function()
			with_startup(function(f)
				f.state.llm_backend = case.backend
				f.boot()
				f.fire(1)
				helpers.assert_eq(f.take_calls(),
					{ "timer.cancel 1", "runtime " .. case.backend, "installed", case.port .. " model-a" })
				helpers.assert_eq(f.take_lines(),
					join({ "debug Startup installed-models cache count: 1." }, case.lines))
				local opts = f.arguments[case.port][4]
				helpers.assert_eq(opts.silent_notifications, false)
				helpers.assert_eq(opts.reports_unreachable, case.reports_unreachable)
				helpers.assert_true(rawequal(opts.requirement_owner, f.requirement_owner))
				helpers.assert_eq(opts.is_current(), true)
				f.epoch = 1
				helpers.assert_eq(opts.is_current(), false)
				f.epoch = 0
				f.paused = true
				helpers.assert_eq(opts.is_current(), false)
				f.paused = false
				f.arguments[case.port][2]()
				helpers.assert_eq(opts.is_current(), false, "a settled check is current no more")
			end)
		end)
	end

	helpers.it("uses the ordinary check when MLX has no forced one", function()
		with_startup(function(f)
			f.models.force_mlx_check = nil
			f.boot()
			f.fire(1)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 1", "runtime mlx", "installed", "check model-a" })
			helpers.assert_eq(#f.take_lines(), 1)
		end)
	end)

	helpers.it("never forces an MLX check for another backend", function()
		with_startup(function(f)
			dispatch(f, "ollama")
			f.fire(3)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 3" })
			helpers.assert_eq(f.take_lines(), {})
		end)
	end)

	helpers.it("verifies MLX, joins the losing work and gives the predictions back", function()
		with_startup(function(f)
			local check = dispatch(f, "mlx")
			helpers.assert_eq(check.on_ok(), true)
			helpers.assert_eq(f.take_calls(), join(SETTLED, { "lock.release" }))
			helpers.assert_eq(f.take_lines(), {
				"info Requirements verified for model-a.", "debug Reactivating MLX predictions.",
			})
			helpers.assert_eq(f.idle(), true)
			helpers.assert_eq(f.state.llm_enabled, true)
			helpers.assert_eq(check.on_ok(), false, "a terminal is delivered once")
			helpers.assert_eq(check.on_fail("late"), false)
			helpers.assert_eq(f.take_calls(), {})
		end)
	end)
end)

helpers.describe("startup requirements: the primary check (2 of 3)", function()
	helpers.it("says when the AI was switched off during the check", function()
		with_startup(function(f)
			local check = dispatch(f, "mlx")
			f.state.llm_enabled = false
			helpers.assert_eq(check.on_ok(), true)
			helpers.assert_eq(f.take_lines(), {
				"info Requirements verified for model-a.",
				"debug MLX check succeeded but AI was turned off meanwhile — not re-enabling.",
			})
			helpers.assert_eq(f.state.llm_enabled, false)
		end)
	end)

	helpers.it("verifies Ollama without a prediction lock", function()
		with_startup(function(f)
			local check = dispatch(f, "ollama")
			helpers.assert_eq(check.on_ok(), true)
			helpers.assert_eq(f.take_calls(), SETTLED)
			helpers.assert_eq(f.take_lines(), { "info Requirements verified for model-a." })
		end)
	end)

	helpers.it("retains a success whose lock will not open", function()
		with_startup(function(f)
			local check = dispatch(f, "mlx")
			f.answers["lock.release"] = false
			helpers.assert_eq(check.on_ok(), false)
			helpers.assert_eq(f.take_lines(), {
				"error Startup-cycle settlement remains unsettled after 'primary requirements success'.",
			})
			helpers.assert_eq(f.idle(), false)
		end)
	end)

	helpers.it("discards terminals of a superseded cycle", function()
		with_startup(function(f)
			local check = dispatch(f, "mlx")
			f.epoch = 1
			helpers.assert_eq(check.on_ok(), true)
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.take_lines(),
				{ "debug Startup primary check: stale success discarded (gen 0 != 0)." })
		end)
		with_startup(function(f)
			local check = dispatch(f, "mlx")
			f.owner.pause()
			f.forget()
			helpers.assert_eq(check.on_fail("late"), false)
			helpers.assert_eq(f.state.llm_enabled, true)
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.take_lines(),
				{ "debug Startup primary failure terminal discarded after pause/supersession." })
		end)
		with_startup(function(f)
			local check = dispatch(f, "mlx")
			f.paused = true
			helpers.assert_eq(check.on_fail("late"), false)
			helpers.assert_eq(f.state.llm_enabled, true)
		end)
	end)
end)

helpers.describe("startup requirements: the primary check (3 of 3)", function()
	helpers.it("ends an API boot without any local check", function()
		with_startup(function(f)
			f.state.llm_backend = "api"
			f.boot()
			f.fire(1)
			helpers.assert_eq(f.take_calls(), join({ "timer.cancel 1" }, SETTLED))
			helpers.assert_eq(f.take_lines(), { "info API backend: no local runtime to check at startup." })
			helpers.assert_eq(f.idle(), true)
		end)
		with_startup(function(f)
			f.state.llm_backend = "api"
			f.boot()
			f.answers.pause_requirements = false
			f.answers.observe = function() return nil, false end
			f.fire(1)
			local lines = f.take_lines()
			helpers.assert_eq(lines[#lines],
				"error Startup-cycle settlement remains unsettled after 'API backend requirements'.")
		end)
	end)

	helpers.it("does nothing under another epoch or a closed gate", function()
		for _, change in ipairs({ function(f) f.epoch = 1 end, function(f) f.paused = true end }) do
			with_startup(function(f)
				f.boot()
				change(f)
				f.fire(1)
				f.fire(3)
				helpers.assert_eq(f.take_calls(), { "timer.cancel 1", "timer.cancel 3" })
				helpers.assert_eq(f.take_lines(), {
					"debug Startup MLX backup check: primary chain already resolved (gen 0 != 0) — skipping.",
				})
			end)
		end
	end)

	helpers.it("drops the check when the gate closes while the cache is read", function()
		for _, change in ipairs({ function(f) f.epoch = 1 end, function(f) f.owner.pause() end }) do
			with_startup(function(f)
				f.boot()
				f.answers.installed = function()
					change(f)
					f.forget()
					return { ["model-a"] = true }
				end
				f.fire(1)
				helpers.assert_eq(f.take_calls(), {})
				helpers.assert_eq(f.take_lines(), {})
			end)
		end
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ Empty Model Cache =======
-- ====================================
-- ====================================

helpers.describe("startup requirements: an empty model cache (1 of 2)", function()
	helpers.it("asks again every second and checks anyway at the tenth attempt", function()
		with_startup(function(f)
			f.answers.installed = {}
			f.boot()
			for attempt = 1, 9 do
				f.fire(1)
				helpers.assert_eq(f.take_calls(),
					{ "timer.cancel 1", "runtime mlx", "installed", "timer.after 1" }, "attempt " .. attempt)
				helpers.assert_eq(f.take_lines(), {
					"debug Startup installed-models cache count: 0.",
					"debug Requirements deferred (attempt " .. attempt .. "/10).",
				})
			end
			f.fire(1)
			helpers.assert_eq(f.take_calls(),
				{ "timer.cancel 1", "runtime mlx", "installed", "mlx_check model-a" })
			helpers.assert_eq(f.take_lines()[2], "debug Requirements deferred (attempt 10/10).")
		end)
	end)

	helpers.it("checks as soon as the cache fills, and counts the next boot from one", function()
		with_startup(function(f)
			f.answers.installed = {}
			f.boot()
			f.fire(1)
			f.answers.installed = nil
			f.fire(1)
			helpers.assert_eq(f.take_calls()[8], "mlx_check model-a")
			f.arguments.mlx_check[2]()
			f.answers.installed = {}
			f.boot()
			f.fire(1)
			helpers.assert_eq(f.take_lines()[2], "debug Requirements deferred (attempt 1/10).")
			f.pause()
			f.resume()
			f.forget()
			f.fire(1)
			helpers.assert_eq(f.take_lines()[2], "debug Requirements deferred (attempt 1/10).",
				"a resumed cycle counts from one too")
		end)
	end)

	helpers.it("ends the cycle when the retry timer is refused", function()
		with_startup(function(f)
			f.answers.installed = {}
			f.boot()
			f.answers["timer.after"] = function(handle)
				handle.timer = nil
				return nil, false
			end
			f.fire(1)
			helpers.assert_eq(f.take_calls(), join({ "timer.cancel 1", "runtime mlx", "installed", "timer.after 1" },
				SETTLED, { "lock.release" }))
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("names the refused retry in the settlement error", function()
		with_startup(function(f)
			f.answers.installed = {}
			f.boot()
			f.answers["timer.after"] = Fixture.raises("no timer left")
			f.answers["lock.release"] = false
			f.fire(1)
			local errors = f.take_lines("error")
			helpers.assert_eq(errors, {
				"error Startup timer 'primary' could not be armed: no timer left.",
				"error Startup-cycle settlement remains unsettled after 'primary retry timer'.",
			})
		end)
	end)
end)

helpers.describe("startup requirements: an empty model cache (2 of 2)", function()
	helpers.it("ends the cycle when the check itself raises", function()
		with_startup(function(f)
			f.answers.installed = Fixture.raises("cache torn")
			f.boot()
			f.answers["lock.release"] = false
			f.fire(1)
			helpers.assert_eq(f.take_calls(), join({ "timer.cancel 1", "runtime mlx", "installed" },
				SETTLED, { "lock.release" }))
			helpers.assert_eq(f.take_lines(), {
				"error Startup timer 'primary' callback failed: cache torn.",
				"error Startup-cycle settlement remains unsettled after 'primary callback'.",
			})
		end)
		with_startup(function(f)
			f.answers.installed = {}
			f.boot()
			f.fire(1)
			f.answers.installed = Fixture.raises("cache torn")
			f.fire(1)
			helpers.assert_eq(f.live(), {}, "a raising retry ends the cycle too")
		end)
	end)
end)
