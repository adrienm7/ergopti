--- tests/unit/ai/engine/api/ollama/test_ollama_retirement.lua

--- ==============================================================================
--- MODULE: Ollama Retirement and Idle Admission
--- DESCRIPTION:
--- Pins how the owned daemon is retired for a reload or a quit, and which owner
--- alone is enough to keep a migration waiting.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

--- Starts and publishes the daemon; its termination stays pending when asked.
--- @param world table
--- @param pending boolean|nil
--- @return table daemon
local function publish(world, pending)
	world.api.ensure_running()
	local daemon = world.daemons[#world.daemons]
	daemon.ready()
	if pending then daemon.on_terminate = function() return true, "pending" end end
	world.logs = {}
	return daemon
end

helpers.describe("Ollama owned server retirement", function()
	helpers.it("stops the published daemon and the warmup, and forgets readiness", function()
		World.run(nil, function(world)
			local daemon = publish(world)
			world.api.warmup("phi")
			world.warmup.answer({ status = 200 })
			world.logs = {}
			helpers.assert_eq(world.api.stop_owned_server(), true)
			helpers.assert_eq({ daemon.terminations, world.warmup.cancels, world.api.is_ready(), world.api.migration_idle() },
				{ 1, 1, false, true })
			world.expect_logs({ "debug: Ollama readiness flag reset — next warmup must re-confirm (gen 1).",
				"debug: stop_warmup() — gen bumped to 2, in-flight warmup invalidated." })
			helpers.assert_eq({ world.api.stop_owned_server(), daemon.terminations }, { true, 1 })
		end)
	end)

	helpers.it("is unsettled while the daemon or the warmup owner is", function()
		World.run(nil, function(world)
			publish(world, true)
			helpers.assert_eq({ world.api.stop_owned_server(), world.api.startup_idle() }, { false, false })
			helpers.assert_eq({ world.api.ensure_running(), #world.daemons }, { false, 1 }, "no sibling starts beside it")
			world.daemons[1].exit()
			helpers.assert_eq({ world.api.stop_owned_server(), world.api.startup_idle(), world.daemon_exits }, { true, true, 0 })
			world.warmup.on_cancel = function() return false, "busy" end
			helpers.assert_eq(world.api.stop_owned_server(), false)
		end)
	end)

	helpers.it("owes no start after a retirement, and leaves no warmup active after an exit", function()
		World.run(nil, function(world)
			world.paused = true
			world.api.ensure_running()
			helpers.assert_eq({ world.api.startup_idle(), world.api.stop_owned_server(), world.api.startup_idle() },
				{ false, true, true })
			world.paused = false
			local daemon = publish(world)
			world.api.warmup("phi")
			daemon.exit()
			helpers.assert_eq(world.api.migration_idle(), true)
		end)
	end)

	helpers.it("refuses to nest, and refuses a start while it runs", function()
		World.run(nil, function(world)
			local daemon = publish(world)
			local during
			daemon.on_terminate = function()
				daemon.settled = true
				during = { world.api.stop_owned_server(), world.api.ensure_running(), world.api.startup_idle() }
				return true, "settled"
			end
			helpers.assert_eq(world.api.stop_owned_server(), true)
			helpers.assert_eq(during, { false, false, false })
			helpers.assert_eq({ #world.daemons, daemon.terminations }, { 1, 1 })
			helpers.assert_eq(world.api.ensure_running(), true, "the next start is free again")
		end)
	end)

	helpers.it("contains a raising retirement and stays usable", function()
		World.run(nil, function(world)
			publish(world)
			local reset = world.api.reset_ready
			world.api.reset_ready = function() error("broken") end
			helpers.assert_eq(world.api.stop_owned_server(), false)
			world.expect_logs({ "error: Owned Ollama server retirement failed: " })
			world.api.reset_ready = reset
			helpers.assert_eq(world.api.stop_owned_server(), true)
		end)
	end)
end)

helpers.describe("Ollama awaited server retirement", function()
	helpers.it("answers at once when nothing is left, and refuses without a receiver", function()
		World.run(nil, function(world)
			local settled = World.recorder()
			helpers.assert_eq({ world.api.retire_owned_server(settled.fn) }, { true, "settled" })
			helpers.assert_eq(#settled.calls, 0)
			world.logs = {}
			helpers.assert_eq({ world.api.retire_owned_server(nil) }, { false, "refused" })
			world.expect_logs({ "error: settlement callback is not callable." })
		end)
	end)

	helpers.it("waits for the exact daemon exit, then answers once", function()
		World.run(nil, function(world)
			local daemon = publish(world, true)
			local settled = World.recorder()
			helpers.assert_eq({ world.api.retire_owned_server(settled.fn) }, { true, "pending" })
			helpers.assert_eq(#settled.calls, 0)
			local observer = daemon.observers[#daemon.observers]
			world.logs = {}
			daemon.settle()
			for _, line in ipairs(world.logs) do helpers.assert_eq(line.level, "debug", line.text) end
			observer()
			helpers.assert_eq({ #settled.calls, settled.calls[1][1], settled.calls[1][2] },
				{ 1, true, "owned Ollama daemon retired" })
			helpers.assert_eq(world.api.migration_idle(), true)
		end)
	end)

	helpers.it("reports a retirement that still fails after the exit", function()
		for _, raises in ipairs({ false, true }) do
			World.run(nil, function(world)
				local daemon = publish(world, true)
				local settled = World.recorder()
				world.api.retire_owned_server(settled.fn)
				if raises then world.api.stop_owned_server = function() error("broken") end
				else world.warmup.on_cancel = function() return false, "busy" end end
				world.logs = {}
				daemon.settle()
				helpers.assert_eq({ settled.calls[1][1], settled.calls[1][2] }, { false, "owned Ollama retirement refused" })
				helpers.assert_true(world.logs[#world.logs].text:find("its retirement did not settle", 1, true) ~= nil)
			end)
		end
	end)

	helpers.it("refuses when no daemon can report its exit", function()
		local cases = {
			{ function(world) world.warmup.on_cancel = function() return false, "busy" end end, "no retained daemon task" },
			{ function(world) publish(world, true).onSettled = nil end, "no retained daemon task" },
			{ function(world) publish(world, true).onSettled = function() return false end end, "refused its exit observer" },
			{ function(world) publish(world, true).onSettled = function() error("x") end end, "refused its exit observer" },
		}
		for _, case in ipairs(cases) do
			World.run(nil, function(world)
				case[1](world)
				local settled = World.recorder()
				helpers.assert_eq({ world.api.retire_owned_server(settled.fn) }, { false, "refused" })
				helpers.assert_eq(#settled.calls, 0)
				helpers.assert_true(world.logs[#world.logs].text:find(case[2], 1, true) ~= nil, world.logs[#world.logs].text)
			end)
		end
	end)

	helpers.it("waits for a daemon moved to the retained debt too", function()
		World.run(nil, function(world)
			world.on_prepare = function(daemon)
				daemon.on_start = function() return false end
				daemon.on_terminate = function() return true, "pending" end
				return daemon
			end
			world.api.ensure_running()
			local settled = World.recorder()
			helpers.assert_eq({ world.api.retire_owned_server(settled.fn) }, { true, "pending" })
			world.daemons[1].settle()
			helpers.assert_eq({ #settled.calls, settled.calls[1][1] }, { 1, true })
		end)
	end)
end)

helpers.describe("Ollama migration admission", function()
	helpers.it("waits for each HTTP owner's own settlement", function()
		for _, name in ipairs({ "infer", "check", "warmup", "vision", "listing", "candidate1" }) do
			World.run(nil, function(world)
				world.api.fetch_parallel("f", "t", "m", 0.1, 8, 1, { system = "x" }, nil, nil, nil, false, nil,
					function() return 0.1 end)
				helpers.assert_eq(world.api.migration_idle(), true)
				local client = world[name]
				local probe = client.isSettled
				for _, broken in ipairs({ function() return false end, function() return "yes" end,
					function() error("native") end, false }) do
					client.isSettled = broken or nil
					helpers.assert_eq(world.api.migration_idle(), false, name)
				end
				client.isSettled = probe
				helpers.assert_eq(world.api.migration_idle(), true)
			end)
		end
	end)

	helpers.it("waits for a warmup, its resume intent, its timer and its recovery", function()
		World.run(nil, function(world)
			world.api.warmup("phi")
			helpers.assert_eq(world.api.migration_idle(), false, "a warmup in flight")
			world.api.pause_warmup()
			helpers.assert_eq({ world.api.migration_idle(), world.api.startup_idle() }, { false, true }, "an owed warmup")
			world.paused = true
			world.api.resume_warmup()
			world.api.stop_warmup()
			helpers.assert_eq(world.api.migration_idle(), true, "an explicit stop owes nothing")
			world.api.warmup("phi")
			world.api.pause_warmup()
			world.api.resume_warmup()
			world.on_timer_cancel = function() return false end
			world.api.stop_warmup()
			helpers.assert_eq(world.api.migration_idle(), false, "a timer that would not stop")
			world.on_timer_cancel = nil
			world.api.stop_warmup()
			helpers.assert_eq(world.api.migration_idle(), true)
		end)
	end)

	helpers.it("waits for a daemon being started, running or owed", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			helpers.assert_eq(world.api.migration_idle(), false)
			world.daemons[1].ready()
			helpers.assert_eq({ world.api.startup_idle(), world.api.migration_idle() }, { true, false })
			world.api.stop_owned_server()
			helpers.assert_eq(world.api.migration_idle(), true)
			world.api.pause_warmup()
			world.api.ensure_running()
			helpers.assert_eq({ world.api.startup_idle(), world.api.migration_idle() }, { false, false })
		end)
	end)
end)

helpers.describe("Ollama migration admission after probes", function()
	helpers.it("reads its own owners again after the foreign probes", function()
		local acquisitions = {
			function(world) world.api.ensure_running() end,
			function(world) world.api.ensure_running(); world.daemons[1].ready() end,
			function(world) world.api.warmup("phi") end,
			function(world) world.api.warmup("phi"); world.api.pause_warmup() end,
			function(world)
				world.api.fetch_batch("f", "t", "m", 0.1, 8, 1, { system = "x" }, nil, nil, nil, true, nil)
			end,
			function(world)
				world.api.fetch_parallel("f", "t", "m", 0.1, 8, 1, { system = "x" }, nil, nil, nil, true, nil,
					function() return 0.1 end)
			end,
		}
		for index, acquire in ipairs(acquisitions) do
			World.run(nil, function(world)
				world.listing.isSettled = function()
					world.listing.isSettled = function() return true end
					acquire(world)
					return true
				end
				helpers.assert_eq(world.api.migration_idle(), false, "acquisition " .. index)
			end)
		end
	end)

	helpers.it("waits for the POST acquisition itself", function()
		World.run(nil, function(world)
			local during
			world.warmup.on_send = function()
				during = world.api.migration_idle()
				return true, false
			end
			world.api.warmup("phi")
			helpers.assert_eq({ during, world.api.migration_idle() }, { false, true })
		end)
	end)
end)
