--- tests/unit/ai/ui/menu/startup/test_startup_pause_transaction.lua

--- ==============================================================================
--- MODULE: Startup Pause Transaction
--- DESCRIPTION:
--- Pauses and resumes the real startup controller around every kind of work it
--- can own: deferred boots, a running check cycle, a held prediction lock and a
--- callback still on the stack. The settlement of a failed cycle is covered by
--- test_startup_settlement.lua.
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

helpers.describe("startup pause: a boot asked for while paused (1 of 2)", function()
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
end)

helpers.describe("startup pause: a boot asked for while paused (2 of 2)", function()
	helpers.it("boots again when a later owner rolls the resume back", function()
		with_startup(function(f)
			f.build()
			f.pause()
			f.check()
			helpers.assert_eq(f.resume(), true)
			f.fire(0.5)
			f.forget()
			helpers.assert_eq(f.owner.pause(), true, "the rollback of the same epoch")
			helpers.assert_eq(f.take_calls(), {
				"timer.cancel 1", "timer.cancel 3", "pause_requirements", "lock.ensure",
			}, "the lock the resumed boot took is held")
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

helpers.describe("startup pause: a running check cycle (1 of 4)", function()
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
end)

helpers.describe("startup pause: a running check cycle (2 of 4)", function()
	helpers.it("keeps the first snapshot while the pause is retried", function()
		with_startup(function(f)
			f.boot()
			f.answers["timer.cancel"] = false
			helpers.assert_eq(f.pause(), false)
			f.forget()
			helpers.assert_eq(f.owner.resume(), false, "no sibling beside a live timer")
			helpers.assert_eq(f.take_calls(), { "timer.cancel 0.5", "timer.cancel 1", "timer.cancel 3" })
			f.answers["timer.cancel"] = nil
			helpers.assert_eq(f.pause(), true)
			f.forget()
			helpers.assert_eq(f.resume(), true)
			helpers.assert_eq(f.live(), { 0.5, 1, 3 })
		end)
	end)

	helpers.it("never revives a check an earlier fence ended", function()
		with_startup(function(f)
			f.boot()
			f.fire(3)
			local backup = f.arguments.mlx_check[4]
			f.fire(1)
			f.arguments.mlx_check[2]()
			f.owner.pause()
			helpers.assert_eq(backup.is_current(), false, "ended by the primary check, then paused")
		end)
		with_startup(function(f)
			f.boot()
			f.fire(1)
			local primary = f.arguments.mlx_check[4]
			f.owner.pause()
			f.answers["timer.after"] = Fixture.raises("no timers")
			helpers.assert_eq(f.owner.resume(), false)
			helpers.assert_eq(primary.is_current(), false, "paused, then paused again by the failed resume")
		end)
	end)

	helpers.it("releases on resume the lock a finished check could not open", function()
		with_startup(function(f)
			f.boot()
			f.fire(0.5)
			f.arguments.reattach[2].on_terminal()
			f.fire(1)
			f.answers["lock.release"] = false
			f.arguments.mlx_check[2]()
			helpers.assert_eq(f.owner.pause(), true)
			f.answers["lock.release"] = nil
			f.forget()
			helpers.assert_eq(f.owner.resume(), true)
			helpers.assert_eq(f.take_calls(), { "pause_requirements", "lock.release" })
			helpers.assert_eq(f.idle(), true)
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
end)

helpers.describe("startup pause: a running check cycle (3 of 4)", function()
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
end)

helpers.describe("startup pause: a running check cycle (4 of 4)", function()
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

helpers.describe("startup pause: what a finished boot leaves behind", function()
	helpers.it("forgets a deferred boot once it finished", function()
		with_startup(function(f)
			f.paused = true
			f.build()
			f.check()
			helpers.assert_eq(f.resume(), true)
			f.fire(0.5)
			f.arguments.reattach[2].on_terminal()
			f.fire(1)
			f.arguments.mlx_check[2]()
			helpers.assert_eq(f.idle(), true)
		end)
	end)

	helpers.it("releases the lock a rolled-back resume took again", function()
		with_startup(function(f)
			f.boot()
			f.pause()
			f.resume()
			f.fire(1)
			f.arguments.mlx_check[2]()
			helpers.assert_eq(f.owner.pause(), true, "the rollback of the same epoch")
			helpers.assert_eq(f.owner.resume(), true)
			f.fire(1)
			f.forget()
			helpers.assert_eq(f.arguments.mlx_check[2](), true)
			helpers.assert_eq(f.take_calls(),
				{ "timer.cancel 0.5", "timer.cancel 3", "pause_requirements", "lock.release" })
		end)
	end)
end)
