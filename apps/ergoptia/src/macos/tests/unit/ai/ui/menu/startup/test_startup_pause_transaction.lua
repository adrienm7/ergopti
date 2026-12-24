--- tests/unit/ai/ui/menu/startup/test_startup_pause_transaction.lua

--- ==============================================================================
--- MODULE: Startup Pause Transaction
--- DESCRIPTION:
--- Pauses and resumes the real startup controller around every kind of work it
--- can own: deferred boots, a running check cycle, a held prediction lock, a
--- callback still on the stack, and the settlement of a cycle whose requirement
--- tasks retire later.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.menu_startup_fixture")

local with_startup = Fixture.with_startup
local PAUSED_CYCLE = {
	"timer.cancel 0.5", "timer.cancel 1", "timer.cancel 3", "pause_requirements", "lock.ensure",
}





-- ================================
-- ================================
-- ======= 1/ Deferred Boot =======
-- ================================
-- ================================

helpers.describe("startup pause: a boot asked for while paused", function()
	helpers.it("waits for the resume, then boots before the public gate opens", function()
		with_startup(function(f)
			f.paused = true
			f.build()
			f.forget()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.take_lines(), { "debug LLM startup deferred until script control resumes." })
			helpers.assert_eq(f.idle(), false, "the deferred boot is still owned")
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.take_calls(), {
				"timer.after 0.5", "silence true", "hotkeys", "silence false", "lock.acquire",
				"backend_name MLX 🚀", "timer.after 1", "timer.after 3",
			})
		end)
	end)

	helpers.it("waits as well after the owner alone was paused", function()
		with_startup(function(f)
			f.build()
			f.owner.pause()
			f.forget()
			helpers.assert_eq(f.check(), true)
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.live(), { 0.5, 1, 3 })
		end)
	end)

	helpers.it("boots when no pause state is offered or readable", function()
		for _, change in ipairs({
			function(f) f.script_control.is_paused = nil end,
			function(f) f.paused = Fixture.raises("lost") end,
			function(f) f.paused = function() error(true, 0) end end,
			function(f) f.paused = "unknown" end,
		}) do
			with_startup(function(f)
				change(f)
				f.build()
				helpers.assert_eq(f.check(), true)
				helpers.assert_eq(f.live(), { 0.5, 1, 3 })
			end)
		end
	end)

	helpers.it("defers a second boot under a pause that follows a resume", function()
		with_startup(function(f)
			f.paused = true
			f.build()
			f.check()
			f.epoch = 1
			helpers.assert_eq(f.owner.resume(), true)
			f.forget()
			helpers.assert_eq(f.check(), true, "the public gate is still closed")
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.take_lines(), { "debug LLM startup deferred until script control resumes." })
		end)
	end)

	helpers.it("keeps the deferred boot when its resume fails", function()
		with_startup(function(f)
			f.build()
			f.pause()
			f.check()
			f.answers["lock.acquire"] = false
			helpers.assert_eq(f.resume(), false)
			helpers.assert_eq(f.live(), {})
			helpers.assert_eq(f.idle(), false)
			f.answers["lock.acquire"] = nil
			f.forget()
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.live(), { 0.5, 1, 3 })
		end)
	end)

	helpers.it("boots again when a later owner rolls the resume back", function()
		with_startup(function(f)
			f.build()
			f.pause()
			f.check()
			helpers.assert_eq(f.resume(), true)
			f.fire(0.5)
			helpers.assert_eq(f.owner.pause(), true, "the rollback of the same epoch")
			f.forget()
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.take_calls()[1], "timer.after 0.5", "the whole boot is replayed")
			helpers.assert_eq(f.live(), { 0.5, 1, 3 })
		end)
	end)

	helpers.it("replays a boot a pause interrupted at each of its steps", function()
		for port, reached in pairs({
			silence = { apply = 0, hotkeys = 0, activate = 0 },
			apply = { apply = 1, hotkeys = 0, activate = 0 },
			hotkeys = { apply = 1, hotkeys = 1, activate = 1 },
			activate = { apply = 1, hotkeys = 1, activate = 1 },
		}) do
			with_startup(function(f)
				f.engine.BUILTIN_PROFILES = { { id = "basic" } }
				f.state.llm_profile_shortcuts = { basic = { mods = { "cmd" }, key = "b" } }
				f.answers.hotkeys = function() return { "hk-1", "hk-2" } end
				f.build()
				local interrupted = false
				local healthy = f.answers[port]
				f.answers[port] = function(...)
					if not interrupted then
						interrupted = true
						helpers.assert_eq(f.owner.pause(), false, "the boot is still on the stack")
					end
					return healthy and healthy(...) or true
				end
				f.forget()
				helpers.assert_eq(f.check(), false, port)
				local calls = f.take_calls()
				helpers.assert_eq(calls[#calls], "silence false",
					port .. ": the menu redraws again, and nothing else starts")
				local counted = { apply = 0, hotkeys = 0, activate = 0 }
				for _, call in ipairs(calls) do
					local name = call:match("^%a+")
					if counted[name] then counted[name] = counted[name] + 1 end
				end
				helpers.assert_eq(counted, reached, port .. ": the boot stops at the step the pause interrupted")
				helpers.assert_eq(f.live(), {}, port)
				helpers.assert_eq(f.take_lines("error"), {}, port)
				helpers.assert_eq(f.resume(), true, port)
				helpers.assert_eq(f.live(), { 0.5, 1, 3 }, port)
			end)
		end
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Running Cycle ========
-- =================================
-- =================================

helpers.describe("startup pause: a running check cycle", function()
	helpers.it("fences the timers and holds the lock, then starts a fresh cycle", function()
		with_startup(function(f)
			f.boot()
			helpers.assert_eq(f.pause(), true)
			helpers.assert_eq(f.take_calls(), PAUSED_CYCLE)
			helpers.assert_eq(f.take_lines(), {})
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.take_calls(), { "timer.after 0.5", "timer.after 1", "timer.after 3" })
			f.fire(1)
			helpers.assert_eq(f.take_calls()[4], "mlx_check model-a")
			f.arguments.mlx_check[2]()
			helpers.assert_eq(f.take_calls(),
				{ "timer.cancel 0.5", "timer.cancel 3", "pause_requirements", "lock.release" })
		end)
	end)

	helpers.it("commits a repeated resume once", function()
		with_startup(function(f)
			f.boot()
			f.pause()
			f.resume()
			f.forget()
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.take_calls(), {})
		end)
	end)

	helpers.it("has nothing to resume without a pause", function()
		with_startup(function(f)
			f.build()
			f.forget()
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.take_calls(), {})
		end)
	end)

	helpers.it("snapshots a new pause of another epoch afresh", function()
		with_startup(function(f)
			f.boot()
			f.pause()
			f.resume()
			f.fire(0.5)
			f.fire(1)
			f.arguments.mlx_check[2]()
			f.arguments.reattach[2].on_terminal()
			helpers.assert_eq(f.idle(), true)
			f.pause()
			f.forget()
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.take_calls(), {}, "the finished boot leaves nothing to restart")
		end)
	end)

	helpers.it("keeps the first snapshot across a rollback of the same epoch", function()
		with_startup(function(f)
			f.boot()
			f.pause()
			f.resume()
			f.owner.pause()
			f.forget()
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.take_calls(), { "timer.after 0.5", "timer.after 1", "timer.after 3" })
		end)
	end)

	helpers.it("keeps the first snapshot while the pause is retried", function()
		with_startup(function(f)
			f.boot()
			f.answers["timer.cancel"] = false
			helpers.assert_eq(f.pause(), false)
			helpers.assert_eq(f.owner.resume(), false, "no sibling beside a live timer")
			f.answers["timer.cancel"] = nil
			helpers.assert_eq(f.pause(), true)
			f.forget()
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.live(), { 0.5, 1, 3 })
		end)
	end)

	helpers.it("refuses the pause while one capability will not settle", function()
		for port, answers in pairs({
			["timer.cancel"] = { false },
			pause_requirements = { false, "pausing", function() error(true, 0) end },
			["lock.ensure"] = { false, "locked" },
		}) do
			for _, answer in ipairs(answers) do
				with_startup(function(f)
					f.boot()
					f.answers[port] = answer
					helpers.assert_eq(f.pause(), false, port)
					f.answers[port] = nil
					helpers.assert_eq(f.owner.pause(), true, port)
				end)
			end
		end
	end)

	helpers.it("refuses the pause when the requirement tasks cannot be joined", function()
		with_startup(function(f)
			f.models.pause_requirements = nil
			f.boot()
			helpers.assert_eq(f.pause(), false)
			helpers.assert_eq(f.take_lines(), { "error Startup requirement pause primitive is unavailable." })
		end)
		with_startup(function(f)
			f.boot()
			f.answers.pause_requirements = Fixture.raises("task alive")
			helpers.assert_eq(f.pause(), false)
			helpers.assert_eq(f.take_lines(),
				{ "error Callback 'Startup requirement-task pause' raised: task alive." })
		end)
	end)

	helpers.it("refuses to pause or resume over a callback still on the stack", function()
		with_startup(function(f)
			f.boot()
			local paused, resumed
			f.answers.installed = function()
				paused = f.owner.pause()
				f.forget()
				resumed = f.owner.resume()
				return {}
			end
			f.fire(1)
			helpers.assert_eq(paused, false)
			helpers.assert_eq(resumed, false)
			helpers.assert_eq(f.take_calls(), {})
			helpers.assert_eq(f.take_lines(),
				{ "error Startup resume refused while a prior callback remains on-stack." })
			f.answers.installed = nil
			helpers.assert_eq(f.owner.pause(), true)
			helpers.assert_eq(f.owner.resume(), true)
		end)
	end)

	helpers.it("rolls the resume back when its cycle cannot be armed", function()
		with_startup(function(f)
			f.boot()
			f.pause()
			f.forget()
			f.answers["timer.after"] = function(handle)
				if handle.delay ~= 3 then return handle, true end
				handle.timer = nil
				return nil, false
			end
			helpers.assert_eq(f.resume(), false)
			helpers.assert_eq(f.live(), {})
			local calls = f.take_calls()
			helpers.assert_eq(calls[#calls], "lock.ensure", "the paused state holds the lock again")
			f.answers["timer.after"] = nil
			helpers.assert_eq(f.owner.pause(), true)
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.live(), { 0.5, 1, 3 })
		end)
	end)

	helpers.it("rolls the resume back when the AI or its model left meanwhile", function()
		for _, change in ipairs({
			function(f) f.state.llm_enabled = false end,
			function(f) f.state.llm_model = nil end,
			function(f) f.state.llm_model = "" end,
		}) do
			with_startup(function(f)
				f.boot()
				f.pause()
				change(f)
				f.forget()
				helpers.assert_eq(f.resume(), false)
				helpers.assert_eq(f.live(), {})
				helpers.assert_eq(f.take_calls(), { "timer.after 0.5", "timer.cancel 0.5", "lock.ensure" })
			end)
		end
	end)

	helpers.it("rolls the resume back when the reattachment timer is refused", function()
		with_startup(function(f)
			f.boot()
			f.pause()
			f.answers["timer.after"] = function(handle)
				handle.timer = nil
				return nil, false
			end
			f.forget()
			helpers.assert_eq(f.resume(), false)
			helpers.assert_eq(f.take_calls(), { "timer.after 0.5", "lock.ensure" })
		end)
	end)
end)





-- =====================================
-- =====================================
-- ======= 3/ Unsettled Terminal =======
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

helpers.describe("startup settlement: a requirement task that retires later", function()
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
				"error Startup timer 'settlement' could not be armed: nil.",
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





-- ================================
-- ================================
-- ======= 4/ Timer Custody =======
-- ================================
-- ================================

helpers.describe("startup timers: exact custody", function()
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
