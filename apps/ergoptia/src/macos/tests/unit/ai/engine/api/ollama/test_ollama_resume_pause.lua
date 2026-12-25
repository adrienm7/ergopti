--- tests/unit/ai/engine/api/ollama/test_ollama_resume_pause.lua

--- ==============================================================================
--- MODULE: Ollama Pause
--- DESCRIPTION:
--- Pins what a pause owes to its resume: the warmup, the daemon start, both or
--- none.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")
package.loaded["tests.support.ai.ollama.ollama_resume_fixture"] = nil
local Fixture = require("tests.support.ai.ollama.ollama_resume_fixture")

local OK = Fixture.OK
local pause_warm = Fixture.pause_warm
local posts = Fixture.posts

local COMMIT_DELAY = 0.05

helpers.describe("Ollama pause", function()
	helpers.it("owes the warmup it interrupted, and nothing else", function()
		World.run(nil, function(world)
			helpers.assert_eq({ world.api.pause_warmup(), world.api.resume_warmup(), posts(world), #world.daemons },
				{ true, true, 0, 0 })
			pause_warm(world)
			helpers.assert_eq(world.api.pause_warmup(), true, "a second pause keeps the intent")
			world.paused = false
			helpers.assert_eq({ world.api.resume_warmup(), posts(world) }, { true, 2 })
			helpers.assert_eq(World.decode(world.warmup.requests[2].body).model, "phi")
			world.warmup.answer(OK)
			helpers.assert_eq({ world.api.is_ready(), world.api.migration_idle() }, { true, true })
			helpers.assert_eq({ world.api.pause_warmup(), world.api.resume_warmup(), posts(world) }, { true, true, 2 },
				"a finished warmup is not owed")
		end)
	end)

	helpers.it("owes a warmup only its HTTP owner still reports", function()
		for _, probe in ipairs({ { function() return true end, true }, { function() return "yes" end, false },
			{ function() error("x") end, false }, { false, false } }) do
			World.run(nil, function(world)
				world.api.warmup("phi")
				world.warmup.answer(OK)
				world.warmup.isActive = probe[1] or nil
				world.api.pause_warmup()
				helpers.assert_eq(world.api.migration_idle(), not probe[2])
			end)
		end
	end)

	helpers.it("owes nothing after an explicit stop", function()
		World.run(nil, function(world)
			pause_warm(world)
			world.api.stop_warmup()
			world.warmup.active = true
			world.api.pause_warmup()
			world.warmup.active, world.warmup.settled = false, true
			world.paused = false
			helpers.assert_eq({ world.api.resume_warmup(), posts(world), world.api.migration_idle() }, { true, 1, true })
			world.api.warmup("phi")
			world.api.pause_warmup()
			helpers.assert_eq({ world.api.resume_warmup(), posts(world) }, { true, 3 }, "a new warmup is owed again")
		end)
	end)

	helpers.it("quiesces a daemon still starting, and owes its start", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			local daemon = world.daemons[1]
			helpers.assert_eq({ world.api.pause_warmup(), daemon.terminations, world.api.startup_idle() }, { true, 1, false })
			daemon.ready()
			helpers.assert_eq(daemon.terminations, 1, "its late READY reaches nobody")
			world.logs = {}
			helpers.assert_eq({ world.api.resume_warmup(), #world.daemons, posts(world) }, { true, 2, 0 })
			world.daemons[2].ready()
			helpers.assert_eq(world.api.startup_idle(), true)
			world.api.pause_warmup()
			helpers.assert_eq({ world.daemons[2].terminations, world.api.startup_idle() }, { 0, true }, "a published daemon stays")
			helpers.assert_eq({ world.api.resume_warmup(), #world.daemons }, { true, 2 })
			helpers.assert_eq(world.api.ensure_running(), true)
			helpers.assert_eq(world.daemons[2].terminations, 0)
		end)
	end)
end)

helpers.describe("Ollama pause of a starting daemon", function()
	helpers.it("is unsettled while the starting daemon is, and restarts it after its exit", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			local daemon = world.daemons[1]
			daemon.on_terminate = function() return true, "pending" end
			helpers.assert_eq({ world.api.pause_warmup(), daemon.terminations }, { false, 1 })
			world.logs = {}
			helpers.assert_eq(world.api.resume_warmup(), false)
			world.expect_logs({ "error: Ollama warmup resume is waiting for prior cancellation: true." })
			daemon.exit()
			helpers.assert_eq({ #world.timers, world.timers[1].delay, #world.daemons }, { 1, COMMIT_DELAY, 1 })
			world.fire()
			helpers.assert_eq({ #world.daemons, world.api.startup_idle() }, { 2, false })
			world.daemons[2].ready()
			helpers.assert_eq(world.api.startup_idle(), true)
		end)
	end)

	helpers.it("restarts nothing after the exit while the script is paused or unreadable", function()
		for _, state in ipairs({ true, "unknown" }) do
			World.run(nil, function(world)
				world.api.ensure_running()
				world.daemons[1].on_terminate = function() return true, "pending" end
				world.api.pause_warmup()
				world.paused = state
				world.daemons[1].exit()
				helpers.assert_eq({ #world.timers, #world.daemons }, { 0, 1 })
			end)
		end
		World.run(nil, function(world)
			world.api.ensure_running()
			world.daemons[1].on_terminate = function() world.daemons[1].exit(); return true, "settled" end
			helpers.assert_eq({ world.api.pause_warmup(), #world.timers }, { true, 0 }, "an exit inside the pause waits")
		end)
	end)
end)

helpers.describe("Ollama pause ownership", function()
	helpers.it("leaves the service generation of a settled daemon alone", function()
		World.run(nil, function(world)
			local before = world.api.capture_service_owner()
			world.api.pause_warmup()
			helpers.assert_eq(before(), true)
			world.api.resume_warmup()
			world.api.ensure_running()
			world.daemons[1].ready()
			local running = world.api.capture_service_owner()
			world.api.pause_warmup()
			helpers.assert_eq({ running(), before() }, { true, false })
			world.api.stop_owned_server()
			helpers.assert_eq(before(), false, "a retired start never restores the earlier generation")
		end)
		World.run(nil, function(world)
			local before = world.api.capture_service_owner()
			world.api.ensure_running()
			world.api.pause_warmup()
			helpers.assert_eq(before(), false)
		end)
	end)

	helpers.it("accepts a daemon that exits inside a refused termination", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			world.daemons[1].on_terminate = function() world.daemons[1].exit(); return false end
			helpers.assert_eq(world.api.pause_warmup(), true)
			world.expect_logs({ "debug: stop_warmup()" })
		end)
	end)

	helpers.it("keeps the owed daemon through a second pause", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			world.api.pause_warmup()
			world.api.pause_warmup()
			helpers.assert_eq({ world.api.resume_warmup(), #world.daemons }, { true, 2 })
		end)
	end)

	helpers.it("owes a warmup whose answer is pending although its owner reads idle", function()
		World.run(nil, function(world)
			world.api.warmup("phi")
			world.warmup.active = false
			world.api.pause_warmup()
			helpers.assert_eq({ world.api.resume_warmup(), posts(world) }, { true, 2 })
		end)
	end)

	helpers.it("refuses a start while the paused daemon is not joined", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			world.daemons[1].on_terminate = function() return true, "pending" end
			world.api.pause_warmup()
			helpers.assert_eq({ world.api.ensure_running(), #world.daemons }, { false, 1 })
		end)
	end)
end)
