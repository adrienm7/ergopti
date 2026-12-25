--- tests/unit/ai/ui/menu/startup/test_startup_timer_custody.lua

--- ==============================================================================
--- MODULE: Startup Timer Custody
--- DESCRIPTION:
--- Refuses the start, the observation and the stop of the native timers of the
--- real startup controller, and asserts who still owns each timer.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_startup = Fixture.with_startup





-- ================================
-- ================================
-- ======= 1/ Timer Custody =======
-- ================================
-- ================================

helpers.describe("startup timers: exact custody (1 of 3)", function()
	helpers.it("reports each refused cancellation and retains that timer", function()
		for _, case in ipairs({
			{ answer = false, detail = "false" },
			{ answer = Fixture.silent, detail = "nil" },
			{ answer = Fixture.raises("stop failed"), detail = "stop failed" },
			{ answer = function() error(true, 0) end, detail = "true" },
		}) do
			with_startup(function(f)
				f.boot()
				f.answers["timer.cancel"] = case.answer
				helpers.assert_eq(f.pause(), false)
				local lines = {}
				for _, slot in ipairs({ "reattach", "primary", "backup" }) do
					lines[#lines + 1] = "error Startup timer '" .. slot
						.. "' cancellation remains unsettled; exact owner retained: " .. case.detail .. "."
				end
				helpers.assert_eq(f.take_lines(), lines)
				helpers.assert_eq(f.live(), { 0.5, 1, 3 })
				f.answers["timer.cancel"] = nil
				helpers.assert_eq(f.owner.pause(), true)
				helpers.assert_eq(f.live(), {})
			end)
		end
	end)

	helpers.it("runs a callback only once its timer is proven stopped", function()
		with_startup(function(f)
			f.boot()
			f.answers["timer.cancel"] = false
			local timer = f.timer(1)
			f.deliver(timer)
			timer.callback()
			helpers.assert_eq(f.arguments.mlx_check, nil)
			f.answers["timer.cancel"] = nil
			f.deliver(timer)
			f.forget()
			timer.callback()
			helpers.assert_eq(f.take_calls(), {}, "a consumed callback never repeats")
			helpers.assert_true(f.arguments.mlx_check ~= nil)
		end)
	end)

	helpers.it("drops a callback that waited for its stop across a pause", function()
		with_startup(function(f)
			f.boot()
			f.answers["timer.cancel"] = false
			local timer = f.timer(1)
			f.deliver(timer)
			f.pause()
			f.answers["timer.cancel"] = nil
			f.deliver(timer)
			helpers.assert_eq(f.arguments.mlx_check, nil)
			helpers.assert_eq(f.owner.pause(), true)
		end)
	end)
end)

helpers.describe("startup timers: exact custody (2 of 3)", function()
	helpers.it("gives a timer back when its settlement cannot be observed", function()
		for _, case in ipairs({
			{ answer = false, detail = "false" },
			{ answer = "seen", detail = "seen" },
			{ answer = Fixture.raises("observer full"), detail = "observer full" },
			{ answer = function() error(true, 0) end, detail = "true" },
		}) do
			with_startup(function(f)
				f.answers["timer.onSettled"] = case.answer
				f.build()
				f.forget()
				helpers.assert_eq(f.check(), false)
				helpers.assert_eq(f.live(), {})
				helpers.assert_eq(f.take_lines("error")[1],
					"error Startup timer 'reattach' settlement observation failed: " .. case.detail .. ".")
				helpers.assert_eq(f.idle(), true)
			end)
		end
	end)

	helpers.it("keeps an unobservable timer that will not stop", function()
		for _, stop in ipairs({ false, Fixture.raises("stuck"), function() error(true, 0) end }) do
			with_startup(function(f)
				f.state.llm_model = nil
				f.answers["timer.onSettled"] = false
				f.answers["timer.cancel"] = stop
				f.build()
				helpers.assert_eq(f.check(), true)
				helpers.assert_eq(f.idle(), false)
				helpers.assert_eq(f.live(), { 0.5 })
				f.answers["timer.cancel"] = nil
				helpers.assert_eq(f.owner.pause(), true)
				helpers.assert_eq(f.live(), {})
				helpers.assert_eq(f.idle(), true)
			end)
		end
		with_startup(function(f)
			f.state.llm_model = nil
			f.answers["timer.onSettled"] = false
			f.build()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(f.idle(), true, "a timer that did stop is owned no more")
		end)
	end)

	helpers.it("arms no sibling beside a timer of the previous boot that will not stop", function()
		with_startup(function(f)
			f.boot()
			f.answers["timer.cancel"] = false
			helpers.assert_eq(f.check(), false)
			helpers.assert_eq(#f.timers, 3)
		end)
	end)

	helpers.it("runs nothing when a timer settles without firing", function()
		with_startup(function(f)
			f.boot()
			f.scheduler.cancel(f.timer(1))
			helpers.assert_eq(f.take_calls(), { "timer.cancel 1" })
		end)
	end)
end)

helpers.describe("startup timers: exact custody (3 of 3)", function()
	helpers.it("runs nothing for an acquisition that fired before it was refused", function()
		for _, results in ipairs({ { false }, { nil }, { true } }) do
			with_startup(function(f)
				f.state.llm_model = nil
				f.answers["timer.after"] = function(handle)
					handle.callback()
					handle.timer = nil
					return results[1] == true and "timer" or handle, results[1]
				end
				f.build()
				helpers.assert_eq(f.check(), true)
				helpers.assert_eq(f.arguments.reattach, nil)
				local errors = f.take_lines("error")
				helpers.assert_eq(errors[#errors], "error Download reattachment timer could not be armed.")
				helpers.assert_eq(f.idle(), true)
			end)
		end
	end)

	helpers.it("cancels a live timer whose start was refused", function()
		with_startup(function(f)
			f.state.llm_model = nil
			f.answers["timer.after"] = function(handle) return handle, false end
			f.build()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(f.live(), {})
			helpers.assert_eq(f.idle(), true)
			f.timer(0.5).callback()
			helpers.assert_eq(f.arguments.reattach, nil)
		end)
	end)

	helpers.it("reports a scheduler that raises", function()
		with_startup(function(f)
			f.state.llm_model = nil
			f.answers["timer.after"] = Fixture.raises("no timers")
			f.build()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(f.take_lines("error"), {
				"error Startup timer 'reattach' could not be armed: no timers.",
				"error Download reattachment timer could not be armed.",
			})
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("gives back a timer acquired under a re-entrant pause", function()
		for _, stop in ipairs({ true, false }) do
			with_startup(function(f)
				local during
				f.answers["timer.after"] = function(handle)
					f.answers["timer.after"] = nil
					during = f.owner.pause()
					if not stop then f.answers["timer.cancel"] = false end
					return handle, true
				end
				f.build()
				f.forget()
				helpers.assert_eq(f.check(), false)
				helpers.assert_eq(during, false, "an acquisition in flight cannot be settled")
				helpers.assert_eq(f.take_calls(), { "timer.after 0.5", "pause_requirements", "timer.cancel 0.5" },
					"no shortcut is restored under the pause")
				helpers.assert_eq(f.live(), stop and {} or { 0.5 })
				f.answers["timer.cancel"] = nil
				helpers.assert_eq(f.owner.pause(), true)
				helpers.assert_eq(f.live(), {})
				helpers.assert_eq(f.owner.resume(), true)
				helpers.assert_eq(f.live(), { 0.5, 1, 3 }, "the interrupted boot starts over")
			end)
		end
	end)
end)

helpers.describe("startup timers: a delivery before the commit", function()
	helpers.it("runs the callback once when the acquisition commits after it", function()
		with_startup(function(f)
			f.state.llm_model = nil
			f.answers["timer.after"] = function(handle)
				handle.callback()
				handle.timer = nil
				helpers.assert_eq(f.arguments.reattach, nil, "nothing runs before the commit")
				return handle, true
			end
			f.build()
			helpers.assert_eq(f.check(), true)
			local runs = 0
			for _, call in ipairs(f.take_calls()) do if call == "reattach" then runs = runs + 1 end end
			helpers.assert_eq(runs, 1)
		end)
	end)
end)
