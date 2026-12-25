--- tests/unit/ai/ui/menu/startup/test_startup_refused_boot.lua

--- ==============================================================================
--- MODULE: Startup Refused Boot
--- DESCRIPTION:
--- Refuses each step of a boot of the real startup controller in turn, and
--- asserts what is undone, what is reported and when a new boot is admitted.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_startup = Fixture.with_startup





-- ====================================
-- ====================================
-- ======= 1/ Refused Boot Step =======
-- ====================================
-- ====================================

helpers.describe("startup controller: a refused boot step (1 of 3)", function()
	helpers.it("releases the prediction lock it could not take cleanly", function()
		for _, answer in ipairs({ false, "locked", Fixture.silent }) do
			with_startup(function(f)
				f.answers["lock.acquire"] = answer
				f.build()
				f.forget()
				helpers.assert_eq(f.check(), false)
				helpers.assert_eq(f.take_calls(), {
					"timer.after 0.5", "silence true", "hotkeys", "silence false",
					"lock.acquire", "timer.cancel 0.5", "pause_requirements", "lock.release",
				})
				helpers.assert_eq(f.take_lines("error"), { "error MLX startup prediction lock could not be acquired." })
				helpers.assert_true(rawequal(f.arguments["lock.acquire"][1], f.arguments["lock.release"][1]),
					"the released lease is the acquired one")
				helpers.assert_true(rawequal(f.arguments.pause_requirements[1], f.requirement_owner))
				helpers.assert_eq(f.idle(), true)
			end)
		end
	end)

	helpers.it("keeps booting without the reattachment timer", function()
		with_startup(function(f)
			f.answers["timer.after"] = function(handle)
				if handle.delay ~= 0.5 then return handle, true end
				handle.timer = nil
				return handle, false
			end
			f.build()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(f.live(), { 1, 3 })
			local errors = f.take_lines("error")
			helpers.assert_eq(errors[#errors], "error Download reattachment timer could not be armed.")
		end)
	end)

	for _, delay in ipairs({ 1, 3 }) do
		helpers.it("undoes the boot when the timer of " .. delay .. " s is refused", function()
			with_startup(function(f)
				f.answers["timer.after"] = function(handle)
					if handle.delay ~= delay then return handle, true end
					handle.timer = nil
					return nil, false
				end
				f.build()
				f.forget()
				helpers.assert_eq(f.check(), false)
				helpers.assert_eq(f.live(), {}, "no timer of the undone boot survives")
				local released = 0
				for _, call in ipairs(f.take_calls()) do
					if call == "lock.release" then released = released + 1 end
				end
				helpers.assert_eq(released, 1)
				helpers.assert_eq(f.take_lines("error"), {
					"error Startup timer '" .. (delay == 1 and "primary" or "backup") .. "' could not be armed: false.",
					"error LLM startup requirements cycle could not be armed.",
				})
				helpers.assert_eq(f.idle(), true)
				f.answers["timer.after"] = nil
				helpers.assert_eq(f.check(), true, "a later boot starts afresh")
			end)
		end)
	end
end)

helpers.describe("startup controller: a refused boot step (2 of 3)", function()
	helpers.it("names the refused timer while the undone boot stays unsettled", function()
		for _, case in ipairs({ { delay = 1, slot = "primary" }, { delay = 3, slot = "backup" } }) do
			with_startup(function(f)
				f.answers["timer.after"] = function(handle)
					if handle.delay ~= case.delay then return handle, true end
					handle.timer = nil
					return nil, false
				end
				f.answers["lock.release"] = false
				f.build()
				helpers.assert_eq(f.check(), false)
				helpers.assert_eq(f.take_lines("error"), {
					"error Startup timer '" .. case.slot .. "' could not be armed: false.",
					"error Startup-cycle settlement remains unsettled after '" .. case.slot .. " timer'.",
					"error LLM startup requirements cycle could not be armed.",
					"error Startup-cycle settlement remains unsettled after 'requirements cycle'.",
				})
			end)
		end
	end)

	helpers.it("refuses a new boot until the undone one is settled", function()
		with_startup(function(f)
			f.answers["lock.acquire"] = false
			f.answers["lock.release"] = false
			f.build()
			helpers.assert_eq(f.check(), false)
			helpers.assert_eq(f.idle(), false)
			local errors = f.take_lines("error")
			helpers.assert_eq(errors[2],
				"error Startup-cycle settlement remains unsettled after 'prediction lock acquisition'.")
			f.take_calls()
			helpers.assert_eq(f.check(), false)
			helpers.assert_eq(f.take_calls(), { "pause_requirements", "lock.release" })
			helpers.assert_eq(f.take_lines(),
				{ "error LLM startup refused while prior abort cleanup remains unsettled." })
			f.answers["lock.acquire"], f.answers["lock.release"] = nil, nil
			helpers.assert_eq(f.check(), true)
		end)
	end)

	helpers.it("refuses a boot entered from inside a boot", function()
		with_startup(function(f)
			local nested
			f.answers.hotkeys = function()
				nested = f.check()
				return {}
			end
			f.build()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(f.take_lines("error"), { "error Concurrent LLM startup entry was refused." })
			helpers.assert_eq(f.live(), { 0.5, 1, 3 }, "the outer boot is untouched")
			f.answers.hotkeys = nil
			helpers.assert_eq(f.check(), true, "the guard opens once the boot returned")
		end)
	end)

	helpers.it("undoes a boot that raises and gives the menu back", function()
		with_startup(function(f)
			f.answers.silence = function(value) if value then error("menu gone", 0) end end
			f.build()
			f.forget()
			helpers.assert_eq(f.check(), false)
			helpers.assert_eq(f.take_calls(), {
				"timer.after 0.5", "silence true", "silence false", "timer.cancel 0.5", "pause_requirements",
			})
			helpers.assert_eq(f.take_lines("error"), { "error LLM startup transaction raised: menu gone." })
			helpers.assert_eq(f.idle(), true)
			f.answers.silence = nil
			helpers.assert_eq(f.check(), true)
		end)
	end)
end)

helpers.describe("startup controller: a refused boot step (3 of 3)", function()
	helpers.it("reports the cleanup a raising boot could not finish", function()
		with_startup(function(f)
			f.answers.silence = Fixture.raises("menu gone")
			f.answers.pause_requirements = false
			f.answers.observe = function() return nil, false end
			f.build()
			f.forget()
			helpers.assert_eq(f.check(), false)
			helpers.assert_eq(f.take_lines("error"), {
				"error LLM startup transaction raised: menu gone.",
				"error Callback 'LLM startup silence exception rollback' raised: menu gone.",
				"error Startup requirement settlement observation was refused.",
				"error Startup-cycle settlement remains unsettled after 'startup transaction exception'.",
				"error LLM startup exception cleanup remains unsettled: false.",
			})
			helpers.assert_eq(f.idle(), false)
		end)
	end)

	helpers.it("reports a cleanup that raises itself", function()
		with_startup(function(f)
			f.answers["lock.acquire"] = Fixture.raises("lock lost")
			f.answers["lock.release"] = Fixture.raises("lease lost")
			f.build()
			f.forget()
			helpers.assert_eq(f.check(), false)
			helpers.assert_eq(f.take_lines("error"), {
				"error LLM startup transaction raised: lock lost.",
				"error LLM startup exception cleanup remains unsettled: lease lost.",
			})
		end)
	end)
end)
