--- tests/unit/ai/engine/api/ollama/test_ollama_resume_retained.lua

--- ==============================================================================
--- MODULE: Ollama Retained Resume
--- DESCRIPTION:
--- Pins the resume around a retained daemon, a retained or renewed staging timer
--- and the direct fallbacks.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")
package.loaded["tests.support.ai.ollama.ollama_resume_fixture"] = nil
local Fixture = require("tests.support.ai.ollama.ollama_resume_fixture")

local OK = Fixture.OK
local pause_warm = Fixture.pause_warm
local stage = Fixture.stage
local posts = Fixture.posts

--- Owes one daemon start whose staging timer is retained uncommitted.
local function retain_staging(world)
	world.paused = true
	world.api.ensure_running()
	world.on_after = function(handle) return handle, false end
	world.api.resume_warmup()
	world.on_after = nil
	world.paused = false
end

helpers.describe("Ollama resume retained daemon", function()
	helpers.it("owes the start of a daemon retained after its failure", function()
		World.run(nil, function(world)
			world.on_prepare = function(daemon)
				daemon.on_start = function() return false end
				daemon.on_terminate = function() return true, "pending" end
				return daemon
			end
			world.api.ensure_running()
			world.on_prepare = nil
			helpers.assert_eq(world.api.pause_warmup(), false)
			world.daemons[1].exit()
			world.fire()
			helpers.assert_eq({ #world.daemons, world.daemons[2].starts }, { 2, 1 })
		end)
	end)

	helpers.it("reads an absent pause epoch as the epoch of an absent owner", function()
		World.run(nil, function(world)
			world.api.warmup("phi")
			world.api.pause_warmup()
			package.loaded["shortcuts.engine.script_control"] = nil
			world.api.is_ready()
			package.loaded["shortcuts.engine.script_control"] = { is_paused = function() return false end }
			world.warmup.settle()
			world.fire()
			helpers.assert_eq(posts(world), 2)
		end)
	end)

	helpers.it("falls back to one direct resume after a refused warmup", function()
		for _, through in ipairs({ "resume", "timer" }) do
			World.run(nil, function(world)
				world.warmup.on_send = nil
				if through == "timer" then stage(world) else pause_warm(world); world.paused = false end
				world.warmup.on_send = function() world.warmup.settled = false; return true, false end
				if through == "timer" then world.fire() else world.api.resume_warmup() end
				local armed = #world.timers
				helpers.assert_eq(posts(world), 2)
				world.on_after = function() return nil, false end
				world.warmup.settle()
				helpers.assert_eq({ posts(world), #world.timers - armed }, { 3, 2 }, through)
				world.warmup.settle()
				helpers.assert_eq({ posts(world), #world.timers - armed }, { 3, 4 }, "a refused direct resume is not repeated")
			end)
		end
	end)

	helpers.it("ignores the late delivery of a replaced staging timer", function()
		World.run(nil, function(world)
			stage(world)
			world.paused = true
			world.api.resume_warmup()
			world.paused = false
			world.timers[1].callback()
			helpers.assert_eq({ #world.timers, posts(world) }, { 2, 1 })
			world.fire()
			helpers.assert_eq(posts(world), 2)
		end)
	end)

	helpers.it("cancels a staging timer it retained uncommitted", function()
		World.run(nil, function(world)
			pause_warm(world)
			world.on_after = function(handle) return handle, false end
			world.api.resume_warmup()
			helpers.assert_eq({ world.api.migration_idle(), world.api.stop_warmup(), world.timers[1].cancels }, { false, true, 1 })
		end)
	end)
end)

helpers.describe("Ollama resume renewed staging", function()
	helpers.it("forgets a timer that ended without telling its observer", function()
		World.run(nil, function(world)
			stage(world)
			world.on_timer_cancel = function() return false end
			helpers.assert_eq(world.api.stop_warmup(), false)
			world.timers[1].timer = nil
			world.warmup.settled = true
			helpers.assert_eq({ world.api.stop_warmup(), world.api.migration_idle() }, { true, true })
		end)
	end)

	helpers.it("keeps the staging a cancelled timer's observer renewed", function()
		World.run(nil, function(world)
			world.paused = true
			world.api.ensure_running()
			world.on_after = function(handle) return handle, false end
			helpers.assert_eq(world.api.resume_warmup(), false)
			world.on_after = nil
			world.paused = false
			world.api.is_ready()
			helpers.assert_eq({ #world.timers, world.timers[1].timer, world.timers[2].cancels }, { 2, nil, 0 },
				"the renewed timer is neither replaced nor doubled")
			world.fire(2)
			helpers.assert_eq({ #world.daemons, #world.timers }, { 1, 2 })
		end)
	end)

	helpers.it("answers for the staging a cancelled timer's observer renewed", function()
		World.run(nil, function(world)
			world.paused = true
			world.api.ensure_running()
			world.on_after = function(handle) return handle, false end
			world.api.resume_warmup()
			world.on_after = nil
			world.on_timer_cancel = function(handle)
				world.on_timer_cancel = nil
				world.paused = false
				world.settle_handle(handle)
				world.paused = true
				return true
			end
			helpers.assert_eq(world.api.resume_warmup(), true)
			helpers.assert_eq(world.api.stop_warmup(), true)
			helpers.assert_eq({ #world.timers, world.timers[2].cancels }, { 2, 1 }, "no staged timer is lost")
			for _, handle in ipairs(world.timers) do helpers.assert_eq(handle.timer, nil) end
		end)
	end)
end)

helpers.describe("Ollama resume retained stagings", function()
	helpers.it("waits on the first staging that stays retained", function()
		World.run(nil, function(world)
			world.paused = true
			world.api.ensure_running()
			world.paused = false
			world.command = nil
			world.on_after = function(handle) return handle, false end
			helpers.assert_eq({ world.api.resume_warmup(), #world.timers }, { false, 1 })
		end)
		World.run(nil, function(world)
			world.paused = true
			world.api.ensure_running()
			world.paused = false
			world.command = nil
			world.on_after = function(handle)
				if #world.timers == 1 then return nil, false end
				return handle, #world.timers == 3
			end
			helpers.assert_eq({ world.api.resume_warmup(), #world.timers }, { false, 2 }, "the second one is retained")
		end)
		World.run(nil, function(world)
			world.paused = true
			world.api.ensure_running()
			world.paused = false
			world.command = nil
			world.on_after = function(handle)
				if #world.timers == 1 then return nil, false end
				return handle, true
			end
			helpers.assert_eq({ world.api.resume_warmup(), #world.timers }, { true, 2 }, "the second one is armed")
		end)
	end)

	helpers.it("resumes nothing directly once the state changed under the refused stagings", function()
		local changes = {
			function(world) world.paused = true end, function(world) world.paused = "unknown" end,
			function(world) world.epoch = 2 end, function(world) world.api.stop_owned_server() end,
		}
		for index, change in ipairs(changes) do
			World.run(nil, function(world)
				world.paused = true
				world.api.ensure_running()
				world.paused = false
				world.command = nil
				world.on_after = function()
					if #world.timers == 2 then
						world.command = "exec /fixture/owner"
						change(world)
					end
					return nil, false
				end
				helpers.assert_eq({ world.api.resume_warmup(), #world.daemons }, { false, 0 }, "change " .. index)
			end)
		end
		-- A timer that fired into a pause only stages again, whatever happens then
		for _, state in ipairs({ true, "unknown" }) do
			World.run(nil, function(world)
				stage(world)
				world.paused = state
				world.on_after = function() world.paused = false; return nil, false end
				world.fire()
				helpers.assert_eq({ posts(world), #world.timers }, { 1, 3 })
			end)
		end
	end)
end)

helpers.describe("Ollama resume direct fallbacks", function()
	helpers.it("resumes directly from an exit or a readiness read when no timer can be armed", function()
		local function refuse() return nil, false end
		World.run(nil, function(world)
			world.api.ensure_running()
			world.daemons[1].on_terminate = function() return true, "pending" end
			world.api.pause_warmup()
			world.on_after = refuse
			world.daemons[1].exit()
			helpers.assert_eq({ #world.timers, #world.daemons }, { 2, 2 })
		end)
		World.run(nil, function(world)
			world.paused = true
			world.api.ensure_running()
			world.paused = false
			world.on_after = refuse
			world.api.is_ready()
			helpers.assert_eq({ #world.timers, #world.daemons }, { 2, 1 })
		end)
		World.run(nil, function(world)
			pause_warm(world)
			world.paused = false
			world.api.is_ready()
			world.on_after = function(handle) handle.timer = nil; return handle, false end
			world.warmup.settle()
			helpers.assert_eq({ #world.timers, posts(world) }, { 2, 2 })
			world.warmup.answer(OK)
			helpers.assert_eq(world.api.migration_idle(), true, "a refused timer leaves no staged handle")
		end)
	end)

	helpers.it("lets the HTTP recovery carry a daemon exit that came first", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			world.api.warmup("phi")
			world.warmup.settled = false
			world.daemons[1].on_terminate = function() return true, "pending" end
			world.api.pause_warmup()
			world.api.is_ready()
			world.daemons[1].exit()
			helpers.assert_eq({ #world.warmup.observers, #world.timers }, { 1, 0 })
			world.warmup.settle()
			world.fire()
			helpers.assert_eq({ #world.daemons, posts(world) }, { 2, 2 })
		end)
	end)

	helpers.it("keeps the current HTTP recovery when an older one reports", function()
		World.run(nil, function(world)
			pause_warm(world)
			world.paused = false
			world.api.is_ready()
			world.api.pause_warmup()
			world.api.is_ready()
			helpers.assert_eq(#world.warmup.observers, 2)
			world.warmup.observers[1]()
			world.api.is_ready()
			helpers.assert_eq({ #world.warmup.observers, #world.timers }, { 2, 0 })
			world.warmup.on_cancel = function() return false, "busy" end
			helpers.assert_eq(world.api.pause_warmup(), false)
			world.api.is_ready()
			helpers.assert_eq(#world.warmup.observers, 2, "an unsettled stop keeps its recovery")
		end)
	end)

	helpers.it("resumes through a script owner without a pause reader", function()
		World.run(nil, function(world)
			pause_warm(world)
			package.loaded["shortcuts.engine.script_control"] = { get_pause_epoch = function() return 4 end }
			helpers.assert_eq({ world.api.resume_warmup(), posts(world) }, { true, 2 })
		end)
	end)
end)

helpers.describe("Ollama resume stopped timers", function()
	helpers.it("lifts the pause fence when nothing is owed, whatever the pause state", function()
		for _, state in ipairs({ true, false, "unknown" }) do
			World.run(nil, function(world)
				world.api.pause_warmup()
				world.paused = state
				helpers.assert_eq({ world.api.resume_warmup(), #world.timers }, { true, 0 })
				world.paused = false
				helpers.assert_eq({ world.api.ensure_running(), #world.daemons }, { true, 1 })
			end)
		end
	end)

	helpers.it("arms no second timer beside one that will not stop", function()
		World.run(nil, function(world)
			retain_staging(world)
			world.on_timer_cancel = function() return false end
			world.api.is_ready()
			helpers.assert_eq(#world.timers, 1)
		end)
	end)

	helpers.it("arms nothing once the owed start was dropped while the old timer stopped", function()
		World.run(nil, function(world)
			retain_staging(world)
			world.on_timer_cancel = function(handle)
				world.on_timer_cancel = nil
				world.api.stop_owned_server()
				world.settle_handle(handle)
				return true
			end
			world.api.is_ready()
			helpers.assert_eq({ #world.timers, world.api.migration_idle() }, { 1, true })
		end)
	end)

	helpers.it("accepts the staging renewed while a failed daemon start is recovered", function()
		World.run(nil, function(world)
			world.paused = true
			world.api.ensure_running()
			world.paused = false
			world.command = nil
			world.on_log = function()
				world.on_log = nil
				world.on_after = function(handle) return handle, false end
				world.api.is_ready()
				world.on_after = nil
			end
			helpers.assert_eq({ world.api.resume_warmup(), #world.timers, world.timers[2].cancels }, { true, 2, 0 })
		end)
	end)
end)
