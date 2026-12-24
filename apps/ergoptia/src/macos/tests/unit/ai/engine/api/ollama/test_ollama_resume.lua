--- tests/unit/ai/engine/api/ollama/test_ollama_resume.lua

--- ==============================================================================
--- MODULE: Ollama Pause and Resume
--- DESCRIPTION:
--- Pins what a pause owes to its resume (the warmup, the daemon start, both or
--- none), the short staging timer that commits it, and the recovery after each
--- refused or late settlement.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

local COMMIT_DELAY = 0.05
local OK = { status = 200 }

--- Pauses one warmup in flight and reports it paused to the script owner.
--- @param world table
local function pause_warm(world)
	world.api.warmup("phi")
	helpers.assert_eq(world.api.pause_warmup(), true)
	world.paused = true
	world.logs = {}
end

--- Stages the resume while the script is still paused, then reports it resumed.
--- @param world table
local function stage(world)
	pause_warm(world)
	helpers.assert_eq(world.api.resume_warmup(), true)
	world.paused = false
end

--- How many warmups were posted.
--- @param world table
--- @return number
local function posts(world) return #world.warmup.requests end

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
			world.warmup.active = false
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
		end)
	end)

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

helpers.describe("Ollama resume", function()
	helpers.it("stages the resume until the script reports it resumed", function()
		World.run(nil, function(world)
			stage(world)
			helpers.assert_eq({ posts(world), #world.timers, world.timers[1].delay }, { 1, 1, COMMIT_DELAY })
			world.fire()
			helpers.assert_eq({ posts(world), #world.timers }, { 2, 1 })
			world.warmup.answer(OK)
			helpers.assert_eq(world.api.migration_idle(), true)
		end)
	end)

	helpers.it("drops a staged resume that a later state replaced", function()
		local cases = {
			{ function(world) world.epoch = 2 end, timers = 1 },
			{ function(world) world.api.reset_ready() end, timers = 1 },
			{ function(world) world.paused = true end, timers = 2 },
			{ function(world) world.paused = "unknown" end, timers = 2 },
			{ function(world) world.epoch = "unknown" end, timers = 2 },
		}
		for index, case in ipairs(cases) do
			World.run(nil, function(world)
				stage(world)
				case[1](world)
				world.fire()
				helpers.assert_eq({ posts(world), #world.timers }, { 1, case.timers }, "case " .. index)
			end)
		end
		World.run(nil, function(world)
			stage(world)
			local handle = world.timers[1]
			world.api.stop_warmup()
			helpers.assert_eq(handle.cancels, 1)
			handle.callback()
			helpers.assert_eq(posts(world), 1, "a cancelled timer resumes nothing")
		end)
	end)

	helpers.it("replaces a staged timer by a direct resume", function()
		World.run(nil, function(world)
			stage(world)
			helpers.assert_eq({ world.api.resume_warmup(), posts(world), world.timers[1].cancels }, { true, 2, 1 })
		end)
	end)

	helpers.it("waits while any earlier owner refuses to settle", function()
		local refusals = {
			function(world) world.on_timer_cancel = function() return false end end,
			function(world) world.on_timer_cancel = function() error("timer") end end,
			function(world) world.warmup.on_cancel = function() return false, "pending" end end,
			function(world) world.warmup.on_cancel = function() error("http") end end,
		}
		for index, refuse in ipairs(refusals) do
			World.run(nil, function(world)
				stage(world)
				refuse(world)
				world.logs = {}
				helpers.assert_eq({ world.api.resume_warmup(), posts(world) }, { false, 1 }, "refusal " .. index)
				world.expect_logs({ "error: Ollama warmup resume is waiting for prior cancellation" })
				world.on_timer_cancel, world.warmup.on_cancel = nil, nil
				helpers.assert_eq({ world.api.resume_warmup(), posts(world) }, { true, 2 })
			end)
		end
	end)

	helpers.it("resumes nothing on an unreadable pause state", function()
		World.run(nil, function(world)
			pause_warm(world)
			world.paused = "unknown"
			helpers.assert_eq({ world.api.resume_warmup(), posts(world), #world.timers }, { false, 1, 0 })
		end)
	end)

	helpers.it("reports a staging timer that would not commit", function()
		local refusals = {
			{ function(handle) handle.timer = nil; return handle, false end },
			{ function() return nil, false end },
			{ function() return {}, true end },
			{ function() error("no timer") end, "no timer" },
		}
		for _, refusal in ipairs(refusals) do
			World.run(nil, function(world)
				pause_warm(world)
				world.on_after = refusal[1]
				helpers.assert_eq(world.api.resume_warmup(), false)
				helpers.assert_eq(#world.logs, 1)
				helpers.assert_true(world.logs[1].text:find("Ollama warmup resume staging failed: ", 1, true) == 1
					and world.logs[1].text:find(refusal[2] or "", 1, true) ~= nil, world.logs[1].text)
				helpers.assert_eq(world.logs[1].level, "error")
				world.on_after = nil
				world.paused = false
				helpers.assert_eq({ world.api.resume_warmup(), posts(world) }, { true, 2 })
			end)
		end
	end)

	helpers.it("retries a staging timer retained uncommitted once it settles", function()
		World.run(nil, function(world)
			pause_warm(world)
			world.on_after = function(handle) return handle, false end
			helpers.assert_eq({ world.api.resume_warmup(), #world.timers[1].observers }, { false, 1 })
			world.on_after = nil
			world.paused = false
			world.settle_timer(1)
			helpers.assert_eq({ #world.timers, posts(world) }, { 2, 1 })
			world.fire()
			helpers.assert_eq(posts(world), 2)
		end)
		local replaced = {
			function(world) world.api.reset_ready() end, function(world) world.epoch = 2 end,
			function(world) world.paused = true end, function(world) world.paused = "unknown" end,
		}
		for index, replace in ipairs(replaced) do
			World.run(nil, function(world)
				pause_warm(world)
				world.on_after = function(handle) return handle, false end
				world.api.resume_warmup()
				world.on_after = nil
				world.paused = false
				replace(world)
				world.settle_timer(1)
				helpers.assert_eq({ #world.timers, posts(world) }, { 1, 1 }, "replacement " .. index)
			end)
		end
	end)

	helpers.it("waits for a fired timer that kept its native handle", function()
		World.run(nil, function(world)
			stage(world)
			local handle = world.timers[1]
			handle.callback()
			handle.callback()
			helpers.assert_eq({ posts(world), #handle.observers, world.api.migration_idle() }, { 1, 1, false })
			world.settle_timer(1)
			helpers.assert_eq({ #world.timers, posts(world) }, { 2, 1 })
			world.fire()
			helpers.assert_eq(posts(world), 2)
		end)
	end)

	helpers.it("resumes directly when no timer can be armed after a settlement", function()
		World.run(nil, function(world)
			pause_warm(world)
			world.on_after = function(handle) return handle, false end
			world.api.resume_warmup()
			world.on_after = function() return nil, false end
			world.paused = false
			world.settle_timer(1)
			helpers.assert_eq({ #world.timers, posts(world) }, { 3, 2 }, "two refused stagings, then the direct resume")
		end)
	end)

	helpers.it("waits for the HTTP owner after a refused warmup, then stages again", function()
		World.run(nil, function(world)
			pause_warm(world)
			world.paused = false
			world.warmup.on_send = function() return true, false end
			helpers.assert_eq({ world.api.resume_warmup(), posts(world), #world.warmup.observers }, { true, 2, 1 })
			helpers.assert_eq({ world.api.migration_idle(), world.api.is_ready() }, { false, false })
			helpers.assert_eq(#world.warmup.observers, 1, "a readiness read adds no second recovery")
			world.warmup.on_send = nil
			world.warmup.settle()
			helpers.assert_eq({ #world.timers, posts(world) }, { 1, 2 })
			world.fire()
			helpers.assert_eq(posts(world), 3)
			world.warmup.answer(OK)
			helpers.assert_eq(world.api.migration_idle(), true)
		end)
	end)

	helpers.it("ignores a late HTTP settlement whose resume was replaced", function()
		local replaced = {
			function(world) world.api.reset_ready() end, function(world) world.epoch = 2 end,
			function(world) world.paused = true end, function(world) world.paused = "unknown" end,
			function(world) world.api.stop_warmup() end,
		}
		for index, replace in ipairs(replaced) do
			World.run(nil, function(world)
				pause_warm(world)
				world.paused = false
				world.warmup.on_send = function() return true, false end
				world.api.resume_warmup()
				replace(world)
				world.warmup.settle()
				helpers.assert_eq({ #world.timers, posts(world) }, { 0, 2 }, "replacement " .. index)
			end)
		end
	end)

	helpers.it("stages at once when the HTTP owner cannot report its settlement", function()
		for _, register in ipairs({ false, function() return false end, function() error("x") end }) do
			World.run(nil, function(world)
				pause_warm(world)
				world.paused = false
				world.warmup.on_send = function() return true, false end
				world.warmup.onSettled = register or nil
				helpers.assert_eq({ world.api.resume_warmup(), #world.timers }, { true, 1 })
				world.warmup.on_send = nil
				world.fire()
				helpers.assert_eq(posts(world), 3)
			end)
		end
	end)

	helpers.it("recovers an owed resume from a readiness read", function()
		World.run(nil, function(world)
			pause_warm(world)
			world.api.is_ready()
			helpers.assert_eq({ #world.warmup.observers, #world.timers }, { 0, 0 }, "not while paused")
			world.paused = "unknown"
			world.api.is_ready()
			helpers.assert_eq({ #world.warmup.observers, #world.timers }, { 0, 0 })
			world.paused = false
			world.api.is_ready()
			world.api.is_ready()
			helpers.assert_eq({ #world.warmup.observers, #world.timers }, { 1, 0 })
			world.warmup.settle()
			helpers.assert_eq(#world.timers, 1)
			world.fire()
			helpers.assert_eq(posts(world), 2)
		end)
		World.run(nil, function(world)
			world.paused = true
			world.api.ensure_running()
			world.paused = false
			world.api.is_ready()
			helpers.assert_eq({ #world.warmup.observers, #world.timers, #world.daemons }, { 0, 1, 0 })
			world.api.is_ready()
			helpers.assert_eq(#world.timers, 1, "a staged resume is kept")
			world.fire()
			helpers.assert_eq(#world.daemons, 1)
		end)
	end)

	helpers.it("starts the owed daemon before the owed warmup", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			pause_warm(world)
			world.paused = false
			world.warmup.on_send = function() helpers.assert_eq(#world.daemons, 2); return true, true end
			helpers.assert_eq({ world.api.resume_warmup(), #world.daemons, posts(world) }, { true, 2, 2 })
		end)
	end)

	helpers.it("stages again when the owed daemon does not start", function()
		World.run(nil, function(world)
			world.paused = true
			world.api.ensure_running()
			world.paused = false
			world.command = nil
			world.logs = {}
			helpers.assert_eq({ world.api.resume_warmup(), #world.timers }, { true, 1 })
			world.expect_logs({ "error: server command creation did not commit", "error: ensure_running() did not commit",
				"error: Ollama resumed daemon start did not commit: false." })
			world.command = "exec /fixture/owner"
			world.fire()
			helpers.assert_eq({ #world.daemons, #world.timers }, { 1, 1 })
			world.daemons[1].ready()
			helpers.assert_eq(world.api.startup_idle(), true)
		end)
	end)

	helpers.it("logs a resumed warmup that raises", function()
		World.run(nil, function(world)
			pause_warm(world)
			world.paused = false
			local warmup = world.api.warmup
			world.api.warmup = function() error("broken") end
			helpers.assert_eq({ world.api.resume_warmup(), #world.warmup.observers }, { true, 1 })
			world.expect_logs({ "error: Ollama resumed warmup raised: " })
			world.api.warmup = warmup
			world.warmup.settle()
			world.fire()
			helpers.assert_eq(posts(world), 2)
		end)
	end)

	helpers.it("releases a retained staging timer that settles after a stop", function()
		World.run(nil, function(world)
			stage(world)
			world.timers[1].callback()
			world.on_timer_cancel = function() return false end
			helpers.assert_eq({ world.api.stop_warmup(), world.api.migration_idle() }, { false, false })
			world.settle_timer(1)
			helpers.assert_eq({ world.api.migration_idle(), #world.timers }, { true, 1 })
		end)
	end)

	helpers.it("watches a retained timer only when its scheduler accepts the observer", function()
		local scheduler
		for _, register in ipairs({ function() return false end, function() error("x") end, false }) do
			World.run(nil, function(world)
				pause_warm(world)
				scheduler = package.loaded["core.events.timer_scheduler"]
				scheduler.onSettled = register or nil
				world.on_after = function(handle) return handle, false end
				helpers.assert_eq(world.api.resume_warmup(), false)
				world.api.stop_warmup()
				helpers.assert_eq(world.api.migration_idle(), true, "no observer is left waiting")
			end)
		end
	end)

	helpers.it("keeps a staging another owner made while the daemon start failed", function()
		World.run(nil, function(world)
			world.paused = true
			world.api.ensure_running()
			world.paused = false
			world.command = nil
			world.on_log = function() world.on_log = nil; world.api.is_ready() end
			helpers.assert_eq({ world.api.resume_warmup(), #world.timers, world.timers[1].cancels }, { true, 1, 0 })
		end)
	end)

	helpers.it("asks for no warmup when only the daemon was owed", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			world.api.pause_warmup()
			world.api.resume_warmup()
			world.daemons[2].ready()
			helpers.assert_eq({ posts(world), #world.warmup.observers }, { 0, 0 })
		end)
	end)

	helpers.it("starts no daemon while the interrupted acquisition is still running", function()
		World.run(nil, function(world)
			world.on_after = function() return nil, false end
			world.on_prepare = function(daemon)
				world.on_prepare = nil
				world.api.pause_warmup()
				world.logs = {}
				world.api.is_ready()
				world.expect_logs({ "error: staging failed", "error: staging failed" })
				return daemon
			end
			world.api.ensure_running()
			helpers.assert_eq(world.daemons[1].starts, 0)
		end)
	end)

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
				world.warmup.on_send = function() return true, false end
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
end)
