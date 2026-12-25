--- tests/unit/ai/ui/menu/startup/test_startup_settlement.lua

--- ==============================================================================
--- MODULE: Startup Settlement
--- DESCRIPTION:
--- Follows the capabilities the real startup controller must not lose: a failed
--- cycle whose requirement tasks retire later, and the observer that waits for
--- them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_startup = Fixture.with_startup





-- =====================================
-- =====================================
-- ======= 1/ Unsettled Terminal =======
-- =====================================
-- =====================================

--- Boots Ollama and fails its check while the requirement task cannot retire.
local function fail_unsettled(f)
	f.state.llm_backend = "ollama"
	f.boot()
	f.fire(1)
	f.forget()
	f.answers.pause_requirements = false
	return f.arguments.check[3]("exit 3")
end

helpers.describe("startup settlement: a requirement task that retires later (1 of 4)", function()
	helpers.it("observes the retirement and finishes from a new timer turn", function()
		with_startup(function(f)
			helpers.assert_eq(fail_unsettled(f), false)
			helpers.assert_eq(f.take_calls(),
				{ "timer.cancel 0.5", "timer.cancel 3", "pause_requirements", "observe" })
			helpers.assert_eq(f.take_lines(), {
				"error Disabling LLM (requirements check failed: exit 3).",
				"info Startup-cycle settlement after 'failed requirements terminal' waits for its requirement tasks to retire.",
			})
			helpers.assert_true(rawequal(f.arguments.observe[1], f.requirement_owner))
			helpers.assert_eq(f.idle(), false)
			f.answers.pause_requirements = nil
			f.retired()
			helpers.assert_eq(f.take_calls(), { "unobserve", "timer.after 0" })
			f.fire(0)
			helpers.assert_eq(f.take_calls(), {
				"timer.cancel 0", "pause_requirements", "lock.preference false", "save", "disarm", "menu",
			})
			helpers.assert_eq(f.idle(), true)
			f.retired()
			helpers.assert_eq(f.take_calls(), {}, "a second retirement event is inert")
			helpers.assert_eq(f.take_lines(), {})
		end)
	end)

	helpers.it("observes once however often the settlement is retried", function()
		with_startup(function(f)
			fail_unsettled(f)
			f.forget()
			helpers.assert_eq(f.check(), false)
			helpers.assert_eq(f.take_calls(), { "pause_requirements" })
			helpers.assert_eq(f.take_lines(), {
				"error LLM startup refused while prior abort cleanup remains unsettled.",
			})
		end)
	end)

	helpers.it("keeps the predictions locked until the task retired", function()
		with_startup(function(f)
			f.boot()
			f.fire(1)
			f.forget()
			f.answers.pause_requirements = false
			f.arguments.mlx_check[3]("exit 3")
			helpers.assert_eq(f.take_calls(),
				{ "timer.cancel 0.5", "timer.cancel 3", "pause_requirements", "observe" })
			f.answers.pause_requirements = nil
			f.retired()
			f.answers["lock.release"] = Fixture.raises("lease lost")
			f.forget()
			f.fire(0)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0", "pause_requirements", "lock.release" })
			helpers.assert_eq(f.take_lines(),
				{ "error Startup timer 'settlement' callback failed: lease lost." })
		end)
	end)
end)

helpers.describe("startup settlement: a requirement task that retires later (2 of 4)", function()
	helpers.it("postpones the switch-off of a pause that lands in the lock release", function()
		with_startup(function(f)
			f.boot()
			f.fire(1)
			f.forget()
			f.answers["lock.release"] = function()
				f.owner.pause()
				return true
			end
			helpers.assert_eq(f.arguments.mlx_check[3]("exit 3"), false)
			for _, call in ipairs(f.take_calls()) do
				helpers.assert_true(call ~= "save" and call ~= "lock.preference false", "nothing is published under a pause")
			end
			f.answers["lock.release"] = nil
			helpers.assert_eq(f.owner.resume(), true)
			local saved = 0
			for _, call in ipairs(f.take_calls()) do if call == "save" then saved = saved + 1 end end
			helpers.assert_eq(saved, 1)
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("cancels the handoff timer of a pause, and finishes on resume", function()
		with_startup(function(f)
			fail_unsettled(f)
			f.answers.pause_requirements = nil
			f.retired()
			f.forget()
			helpers.assert_eq(f.owner.pause(), true)
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0", "pause_requirements" })
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("arms no handoff for a retirement that lands under a pause", function()
		with_startup(function(f)
			fail_unsettled(f)
			f.answers.unobserve = false
			helpers.assert_eq(f.owner.pause(), false)
			f.answers.unobserve = nil
			f.forget()
			f.retired()
			helpers.assert_eq(f.take_calls(), { "unobserve" })
			helpers.assert_eq(f.take_lines(), {})
		end)
	end)

	helpers.it("refuses a pause that re-enters an observation in flight", function()
		with_startup(function(f)
			fail_unsettled(f)
			f.owner.pause()
			local during
			f.answers.observe = function()
				f.answers.pause_requirements = nil
				during = f.owner.pause()
				return { cancel = f.port("unobserve", true) }, true
			end
			helpers.assert_eq(f.owner.resume(), false)
			helpers.assert_eq(during, false, "the lease in flight is not removed yet")
			helpers.assert_eq(f.owner.pause(), true)
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.idle(), true)
		end)
	end)
end)

helpers.describe("startup settlement: a requirement task that retires later (3 of 4)", function()
	helpers.it("drops the observer when a retry settles first", function()
		with_startup(function(f)
			fail_unsettled(f)
			f.forget()
			f.answers.pause_requirements = nil
			f.owner.pause()
			helpers.assert_eq(f.take_calls(), { "unobserve", "pause_requirements" })
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.idle(), true)
			f.forget()
			f.retired()
			helpers.assert_eq(f.take_calls(), {})
		end)
	end)

	helpers.it("reports an observer it cannot remove and keeps it", function()
		for _, case in ipairs({
			{ answer = false, errors = {} },
			{ answer = "removed", errors = {} },
			{
				answer = function() error(true, 0) end,
				errors = { "error Callback 'Startup settlement unregistration' raised: true." },
			},
		}) do
			with_startup(function(f)
				fail_unsettled(f)
				f.forget()
				f.answers.unobserve = case.answer
				f.answers.pause_requirements = nil
				f.retired()
				case.errors[#case.errors + 1] = "error Startup settlement unregistration remains unsettled."
				helpers.assert_eq(f.take_lines("error"), case.errors)
				helpers.assert_eq(f.live(), {})
				helpers.assert_eq(f.owner.pause(), false)
				f.answers.unobserve = nil
				helpers.assert_eq(f.owner.pause(), true)
				helpers.assert_eq(f.owner.resume(), true)
				helpers.assert_eq(f.idle(), true)
			end)
		end
	end)

	helpers.it("reports a manager that cannot observe the retirement", function()
		local refused = "error Startup requirement settlement observation was refused."
		local unsettled = "error Startup-cycle settlement remains unsettled after 'failed requirements terminal'."
		for _, case in ipairs({
			{ observe = function() return { cancel = true }, true end, errors = { refused, unsettled } },
			{ observe = function() return true, true end, errors = { refused, unsettled } },
			{
				observe = Fixture.raises("registry closed"),
				errors = {
					"error Callback 'Startup requirement settlement observation' raised: registry closed.", refused, unsettled,
				},
			},
		}) do
			with_startup(function(f)
				f.answers.observe = case.observe
				helpers.assert_eq(fail_unsettled(f), false)
				local errors = f.take_lines("error")
				helpers.assert_eq({ table.unpack(errors, 2) }, case.errors)
			end)
		end
		with_startup(function(f)
			f.models.when_requirements_settled = nil
			helpers.assert_eq(fail_unsettled(f), false)
			helpers.assert_eq({ table.unpack(f.take_lines("error"), 2) },
				{ "error Startup requirement settlement observation is unavailable.", unsettled })
		end)
	end)
end)

helpers.describe("startup settlement: a requirement task that retires later (4 of 4)", function()
	helpers.it("removes a lease the manager did not commit", function()
		with_startup(function(f)
			f.answers.observe = function() return { cancel = f.port("unobserve", true) }, false end
			fail_unsettled(f)
			helpers.assert_eq(f.take_calls(),
				{ "timer.cancel 0.5", "timer.cancel 3", "pause_requirements", "observe", "unobserve" })
			f.retired()
			helpers.assert_eq(f.live(), {})
		end)
	end)

	helpers.it("does not loop on a snapshot that was already idle", function()
		with_startup(function(f)
			f.answers.observe = function(_, retired)
				retired()
				return { cancel = f.port("unobserve", true) }, true
			end
			fail_unsettled(f)
			helpers.assert_eq(f.take_calls(),
				{ "timer.cancel 0.5", "timer.cancel 3", "pause_requirements", "observe", "unobserve" })
			helpers.assert_eq(f.live(), {})
			f.answers.pause_requirements = nil
			f.owner.pause()
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("settles a pause that lands inside the observation", function()
		with_startup(function(f)
			local during
			f.answers.observe = function()
				during = f.owner.pause()
				return { cancel = f.port("unobserve", true) }, true
			end
			fail_unsettled(f)
			helpers.assert_eq(during, false)
			local calls = f.take_calls()
			helpers.assert_eq(calls[#calls], "unobserve", "the lease acquired under the pause is given back")
			f.answers.pause_requirements = nil
			helpers.assert_eq(f.owner.pause(), true)
			helpers.assert_eq(f.take_calls(), { "pause_requirements" })
		end)
	end)

	helpers.it("reports a handoff timer that is refused", function()
		with_startup(function(f)
			fail_unsettled(f)
			f.forget()
			f.answers["timer.after"] = function(handle)
				handle.timer = nil
				return nil, false
			end
			f.retired()
			helpers.assert_eq(f.take_lines(), {
				"error Startup timer 'settlement' could not be armed: false.",
				"error Startup original settlement handoff was refused.",
			})
			helpers.assert_eq(f.idle(), false)
		end)
	end)

	helpers.it("finishes the terminal of the failed cycle before a new boot", function()
		with_startup(function(f)
			fail_unsettled(f)
			f.answers.pause_requirements = nil
			f.forget()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(f.take_calls(), {
				"pause_requirements", "unobserve", "lock.preference false", "save", "disarm", "menu",
			})
			helpers.assert_eq(f.idle(), true)
		end)
	end)
end)
