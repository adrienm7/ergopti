--- tests/unit/ai/engine/api/ollama/test_ollama_start_reentry.lua

--- ==============================================================================
--- MODULE: Ollama Re-entered Daemon Start
--- DESCRIPTION:
--- Pins a daemon start whose ports re-enter the owner: an exit, a pause, a late
--- receipt or a second start arriving before the first one has returned.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")
package.loaded["tests.support.ai.ollama.ollama_daemon_fixture"] = nil
local Fixture = require("tests.support.ai.ollama.ollama_daemon_fixture")

local supervised = Fixture.supervised
local outcome = Fixture.outcome

local SUPERSEDED = "debug: Ollama startup stopped at a superseded runtime boundary."

--- Runs one reaction at the first log line holding a fragment.
local function at_log(world, fragment, reaction)
	world.on_log = function(_, text)
		if not text:find(fragment, 1, true) then return end
		world.on_log = nil
		reaction()
	end
end

--- Scripts the next daemon before the owner receives it.
local function on_daemon(world, script)
	world.on_prepare = function(daemon)
		world.on_prepare = nil
		script(daemon)
		return daemon
	end
end

helpers.describe("Ollama superseded start receipts", function()
	helpers.it("tells the supervisor the start was superseded when a late READY arrives first", function()
		World.run(nil, function(world)
			local options = supervised()
			world.api.ensure_running(options)
			at_log(world, "readiness flag reset", function() world.daemons[1].ready() end)
			world.api.stop_owned_server()
			helpers.assert_eq(outcome(options), { false, "startup superseded" })
		end)
	end)

	helpers.it("stages nothing for a pause that arrived while the binary was resolved", function()
		World.run(nil, function(world)
			world.on_resolve = function()
				world.on_resolve = nil
				world.api.pause_warmup()
			end
			helpers.assert_eq({ world.api.ensure_running(), #world.timers, #world.daemons }, { false, 0, 0 })
			helpers.assert_eq({ world.api.resume_warmup(), #world.daemons }, { true, 1 }, "the start is still owed")
		end)
	end)

	helpers.it("stages the owed start at once when a paused daemon exits inside its own start", function()
		World.run(nil, function(world)
			on_daemon(world, function(daemon)
				daemon.on_terminate = function() return true, "pending" end
				daemon.on_start = function()
					world.api.pause_warmup()
					daemon.exit()
					return true
				end
			end)
			world.api.ensure_running()
			helpers.assert_eq(#world.timers, 1)
		end)
	end)

	helpers.it("reports an exit inside the start call without claiming retained ownership", function()
		World.run(nil, function(world)
			on_daemon(world, function(daemon)
				daemon.on_start = function() daemon.exit(); return true end
			end)
			world.api.ensure_running()
			local reason = require("diagnostics._generated.adapter_errors").OLLAMA_SERVER_EXITED_BEFORE_PUBLICATION
			world.expect_logs({ "error: Ollama " .. reason .. " did not commit" })
			helpers.assert_eq(world.api.startup_idle(), true)
		end)
	end)
end)

helpers.describe("Ollama READY outside a live start", function()
	helpers.it("treats a second READY as a superseded boundary", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			world.daemons[1].ready()
			world.logs = {}
			world.daemons[1].ready()
			world.expect_logs({ SUPERSEDED })
		end)
	end)

	helpers.it("asks no authority for a READY that arrives after its start failed", function()
		World.run(nil, function(world)
			local reads, at_ready = 0, nil
			local options = supervised({ is_authorized = function() reads = reads + 1; return true end })
			on_daemon(world, function(daemon)
				daemon.on_start = function() daemon.settled = true; return false end
				daemon.on_terminate = function()
					local before = reads
					daemon.ready()
					at_ready = reads - before
					return true, "settled"
				end
			end)
			helpers.assert_eq(world.api.ensure_running(options), false)
			helpers.assert_eq(at_ready, 0)
		end)
	end)

	helpers.it("never starts a daemon whose receipt failed while it was acquired", function()
		World.run(nil, function(world)
			local options = supervised({ on_acquired = function(daemon)
				daemon.callbacks.on_debt(daemon, "protocol")
				return true
			end })
			helpers.assert_eq(world.api.ensure_running(options), false)
			helpers.assert_eq(world.daemons[1].starts, 0)
		end)
	end)
end)

helpers.describe("Ollama refused start custody", function()
	helpers.it("launches no sibling beside a failed daemon that will not stop", function()
		World.run(nil, function(world)
			on_daemon(world, function(daemon)
				daemon.on_start = function() daemon.settled = true; return false end
				daemon.on_terminate = function() return true, "pending" end
			end)
			helpers.assert_eq(world.api.ensure_running(), false)
			helpers.assert_eq({ world.api.ensure_running(), #world.daemons }, { false, 1 })
		end)
	end)

	helpers.it("names the unpublished serve task that refuses to stop", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			world.daemons[1].on_terminate = function() return false end
			world.logs = {}
			helpers.assert_eq(world.api.pause_warmup(), false)
			helpers.assert_eq({ world.logs[1].level, world.logs[1].text },
				{ "error", "Ollama unpublished serve task termination did not settle: false." })
		end)
	end)

	helpers.it("refuses the outer start when stopping the old daemon started another", function()
		World.run(nil, function(world)
			on_daemon(world, function(daemon)
				daemon.on_start = function() return false end
				daemon.on_terminate = function() return true, "pending" end
			end)
			world.api.ensure_running()
			local first = world.daemons[1]
			first.on_terminate = function()
				first.on_terminate = nil
				first.exit()
				world.api.ensure_running()
				return true, "settled"
			end
			helpers.assert_eq({ world.api.ensure_running(), #world.daemons }, { false, 2 })
		end)
	end)

	helpers.it("retains nothing from a preparation that hands back no task", function()
		World.run(nil, function(world)
			world.on_prepare = function() return nil, "preparation", "not a task" end
			helpers.assert_eq(world.api.ensure_running(), false)
			helpers.assert_eq(world.api.startup_idle(), true)
		end)
	end)

	helpers.it("keeps a failing start's own reason when a paused caller joins during it", function()
		World.run(nil, function(world)
			world.command = nil
			local options = supervised()
			at_log(world, "server command creation did not commit", function()
				world.api.pause_warmup()
				world.api.ensure_running()
			end)
			world.api.ensure_running(options)
			helpers.assert_eq(outcome(options), { false, "server command creation" })
		end)
	end)
end)

return true
