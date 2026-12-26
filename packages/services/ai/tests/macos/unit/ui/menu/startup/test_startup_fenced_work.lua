--- tests/unit/ai/ui/menu/startup/test_startup_fenced_work.lua

--- ==============================================================================
--- MODULE: Startup Fenced Work
--- DESCRIPTION:
--- Delivers late or re-entrant work to the real startup controller: a timer that
--- waited for its stop, a terminal that a pause interrupts, an offer that boots
--- again. What was fenced must not run, and what was taken must be given back.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_startup = Fixture.with_startup

--- Counts one port in a journal.
local function count(calls, name)
	local found = 0
	for _, call in ipairs(calls) do if call == name then found = found + 1 end end
	return found
end





-- ================================
-- ================================
-- ======= 1/ Fenced Timers =======
-- ================================
-- ================================

helpers.describe("startup timers: work fenced before it was delivered", function()
	helpers.it("drops the reattachment that waited for its stop when the AI goes off", function()
		with_startup(function(f)
			Fixture.boot_reattachment(f)
			f.answers["timer.cancel"] = false
			f.fire(0.5)
			f.answers["timer.cancel"] = nil
			f.forget()
			helpers.assert_eq(f.switch.disarm(), true)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5" }, "the session is never read")
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("runs no timer of the first boot once a second one is deferred", function()
		with_startup(function(f)
			Fixture.boot_reattachment(f)
			f.paused = true
			helpers.assert_eq(f.check(), true)
			f.forget()
			f.fire(0.5)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5" }, "the session is never read")
		end)
	end)

	helpers.it("defers a boot whose resume authority is forged", function()
		with_startup(function(f)
			f.paused = true
			f.build()
			f.forget()
			helpers.assert_eq(f.check({}, f.epoch), true)
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.idle(), false, "the boot still waits for the resume")
		end)
	end)
end)





-- ===================================
-- ===================================
-- ======= 2/ Fenced Terminals =======
-- ===================================
-- ===================================

helpers.describe("startup terminals: a pause or a boot that crosses them", function()
	helpers.it("numbers the check a pause made stale", function()
		with_startup(function(f)
			local check = Fixture.dispatch_check(f, "mlx")
			helpers.assert_eq(f.pause(), true)
			f.forget()
			helpers.assert_eq(check.on_ok(), true)
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.take_lines(),
				{ "debug Startup primary check: stale success discarded (gen 0 != 1)." })
		end)
	end)

	helpers.it("gives back the lock a retried pause took after the check had finished", function()
		with_startup(function(f)
			local check = Fixture.dispatch_check(f, "mlx")
			f.fire(0.5)
			f.arguments.reattach[2].on_terminal()
			local during
			f.answers.pause_requirements = function()
				f.answers.pause_requirements = nil
				during = f.owner.pause()
				return true
			end
			helpers.assert_eq(check.on_ok(), true)
			helpers.assert_eq(during, false, "the terminal is still on the stack")
			f.forget()
			helpers.assert_eq(f.owner.pause(), true)
			helpers.assert_eq(f.take_calls(), { "pause_requirements", "lock.ensure" })
			f.answers["lock.release"] = false
			helpers.assert_eq(f.owner.resume(), false, "predictions are still locked")
			f.answers["lock.release"] = nil
			f.forget()
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.take_calls(), { "lock.release" })
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("saves no switch-off beside a sibling timer that will not stop", function()
		with_startup(function(f)
			local check = Fixture.dispatch_check(f, "ollama")
			f.answers["timer.cancel"] = false
			helpers.assert_eq(check.on_fail("exit 3"), false)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", "timer.cancel 3", "pause_requirements" })
			f.answers["timer.cancel"] = nil
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(count(f.take_calls(), "save"), 1, "the retry finishes the switch-off")
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("offers the fix once when the offer itself boots again", function()
		with_startup(function(f)
			f.state.llm_backend = "ollama"
			f.answers.runtime = false
			local again
			f.answers.offer = function()
				if again == nil then
					again = false
					again = f.check()
				end
				return true
			end
			f.boot()
			f.fire(1)
			helpers.assert_eq(again, true)
			helpers.assert_eq(count(f.take_calls(), "offer"), 1)
			helpers.assert_eq(f.idle(), true)
		end)
	end)
end)

helpers.describe("startup resume: a boot replayed from inside a pause", function()
	helpers.it("keeps predictions locked while the replayed MLX server loads", function()
		with_startup(function(f)
			f.state.llm_backend = "mlx"
			f.build()
			f.answers.backend_name = function()
				f.answers.backend_name = nil
				f.pause()
				return true
			end
			f.check()
			f.forget()
			helpers.assert_eq(f.resume(), true)
			local calls = f.take_calls()
			helpers.assert_eq(count(calls, "lock.acquire"), 1, "the replay locks again")
			helpers.assert_eq(count(calls, "lock.release"), 0, "nothing unlocks the loading server")
		end)
	end)
end)
