--- tests/unit/ai/engine/api/ollama/test_ollama_daemon.lua

--- ==============================================================================
--- MODULE: Ollama Daemon Start
--- DESCRIPTION:
--- Pins the start of the owned daemon: what is prepared, when the start counts
--- as published and what each refusal tells its supervisor.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")
package.loaded["tests.support.ai.ollama.ollama_daemon_fixture"] = nil
local Fixture = require("tests.support.ai.ollama.ollama_daemon_fixture")

local supervised = Fixture.supervised
local outcome = Fixture.outcome

helpers.describe("Ollama daemon preparation and supervisors", function()
	helpers.it("prepares one daemon with its exact command and publishes only at READY", function()
		World.run({ port_override = 12345 }, function(world)
			local acquired = World.recorder(true)
			local options = supervised({ on_acquired = acquired.fn })
			helpers.assert_eq(world.api.startup_idle(), true)
			helpers.assert_eq(world.api.ensure_running(options), true)
			local daemon = world.daemons[1]
			helpers.assert_eq({ table.unpack(world.command_args, 1, world.command_args.n) },
				{ "/fixture/ollama", "/fixture/today.log", 12345, "native_managed", World.NONCE })
			helpers.assert_eq({ daemon.command, daemon.nonce, daemon.starts }, { "exec /fixture/owner", World.NONCE, 1 })
			helpers.assert_eq({ #acquired.calls, acquired.calls[1][1] == daemon }, { 1, true })
			helpers.assert_eq({ world.api.startup_idle(), outcome(options) }, { false, nil })
			helpers.assert_eq(world.api.ensure_running(), true, "a start in flight is joined")
			helpers.assert_eq(#world.daemons, 1)
			world.expect_logs({})
			daemon.ready()
			helpers.assert_eq(outcome(options), { true, "daemon published" })
			helpers.assert_eq({ world.api.startup_idle(), world.api.migration_idle() }, { true, false })
			daemon.ready()
			helpers.assert_eq({ world.api.startup_idle(), daemon.terminations }, { true, 1 }, "a second READY is refused")
		end)
	end)

	helpers.it("tells a supervisor of a published daemon at once", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			world.daemons[1].ready()
			local options = supervised()
			helpers.assert_eq({ world.api.ensure_running(options), outcome(options) }, { true, { true, "already running" } })
			helpers.assert_eq({ world.api.ensure_running({}), #world.daemons, world.api.startup_idle() }, { false, 1, true })
		end)
	end)

	helpers.it("requires callable supervisor callbacks", function()
		local noop = function() return true end
		for _, options in ipairs({ "text", {}, { on_settled = noop }, { is_authorized = noop },
			{ on_settled = noop, is_authorized = noop, on_acquired = "text" } }) do
			World.run(nil, function(world)
				helpers.assert_eq(world.api.ensure_running(options), false)
				helpers.assert_eq({ #world.daemons, world.api.startup_idle() }, { 0, true })
				world.expect_logs({ "error: supervised options require", "error: ensure_running() did not commit: false" })
				helpers.assert_eq(world.api.ensure_running(), true, "the refusal leaves the start free")
			end)
		end
	end)

	helpers.it("admits one supervisor per start", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			local first, second = supervised(), supervised()
			helpers.assert_eq({ world.api.ensure_running(first), world.api.ensure_running(second) }, { true, false })
			world.expect_logs({ "error: another supervised startup request is already active.",
				"error: ensure_running() did not commit" })
			world.daemons[1].ready()
			helpers.assert_eq({ outcome(first), outcome(second) }, { { true, "daemon published" }, nil })
		end)
	end)

	helpers.it("contains a supervisor that raises", function()
		World.run(nil, function(world)
			local options = supervised({ on_settled = function() error("menu gone") end })
			world.api.ensure_running(options)
			world.daemons[1].ready()
			world.expect_logs({ "error: Ollama startup settlement callback raised: " })
			helpers.assert_eq(world.api.startup_idle(), true)
		end)
	end)
end)

helpers.describe("Ollama daemon refused preconditions", function()
	helpers.it("starts nothing, and says why, when a precondition is missing", function()
		local manual = require("diagnostics._generated.adapter_errors").OLLAMA_EXTERNAL_RUNTIME_MANUAL
		local cases = {
			{ function(w) w.binary = { nil, "not installed" } end, "server executable resolution", "not installed" },
			{ function(w) w.binary = { "/stock/ollama", nil, "homebrew" } end, manual, "false" },
			{ function(w) w.uuid = nil end, "caller nonce unavailable", "false" },
			{ function(w) w.uuid = "x" .. World.UUID end, "caller nonce unavailable", "false" },
			{ function(w) w.uuid = World.UUID .. "0" end, "caller nonce unavailable", "false" },
			{ function(w) w.on_uuid = function() error("native") end end, "caller nonce unavailable", "false" },
			{ function(w) w.command, w.command_error = nil, "bad port" end, "server command creation", "bad port" },
			{ function(w) w.on_prepare = function() return nil, "preparation" end end, "server task preparation", "preparation" },
			{ function(w) w.on_prepare = function() return false end end, "server task preparation", "false" },
		}
		for _, case in ipairs(cases) do
			World.run(nil, function(world)
				case[1](world)
				local options = supervised()
				helpers.assert_eq({ world.api.ensure_running(options), outcome(options) }, { false, { false, case[2] } })
				helpers.assert_eq(world.api.startup_idle(), true)
				world.expect_logs({ "error: Ollama " .. case[2] .. " did not commit (result: " .. case[3]
					.. "); launch remains retryable.", "error: ensure_running() did not commit: false" })
				for _, daemon in ipairs(world.daemons) do helpers.assert_eq(daemon.starts, 0) end
			end)
		end
		World.run({ on_prepare = function() error("native") end }, function(world)
			helpers.assert_eq({ world.api.ensure_running(), world.api.startup_idle() }, { false, true })
			world.on_prepare = nil
			helpers.assert_eq({ world.api.ensure_running(), #world.daemons }, { true, 2 }, "the start stays retryable")
		end)
	end)

	helpers.it("retires the partial transport of a failed preparation", function()
		World.run(nil, function(world)
			world.on_prepare = function(daemon) return nil, "preparation", daemon end
			helpers.assert_eq({ world.api.ensure_running(), world.daemons[1].terminations, world.api.startup_idle() },
				{ false, 1, true })
			world.on_prepare = function(daemon)
				daemon.on_terminate = function() return true, "pending" end
				return nil, "preparation", daemon
			end
			world.logs = {}
			helpers.assert_eq({ world.api.ensure_running(), world.api.startup_idle() }, { false, false })
			world.expect_logs({ "error: server task preparation left unsettled native ownership; retry fenced.",
				"error: server task preparation did not commit", "error: ensure_running() did not commit" })
			helpers.assert_eq({ world.api.ensure_running(), #world.daemons, world.daemons[2].terminations }, { false, 2, 2 })
			world.expect_logs({ "error: startup cleanup remains unsettled; sibling launch fenced.",
				"error: ensure_running() did not commit" })
			world.daemons[2].on_terminate = nil
			world.on_prepare = nil
			helpers.assert_eq({ world.api.ensure_running(), #world.daemons }, { true, 3 })
		end)
	end)

	helpers.it("keeps a refused start retryable once its daemon settled", function()
		local starts = {
			function() return false end,
			function() return "yes" end,
			function() error("native") end,
		}
		for _, start in ipairs(starts) do
			for _, settled in ipairs({ true, false }) do
				World.run({ on_prepare = function(daemon)
					daemon.on_start = function() daemon.settled = settled; return start() end
					return daemon
				end }, function(world)
					local options = supervised()
					helpers.assert_eq({ world.api.ensure_running(options), outcome(options) },
						{ false, { false, "server task start" } })
					helpers.assert_eq({ world.daemons[1].terminations, world.api.startup_idle() }, { 1, true })
				end)
			end
		end
	end)
end)

helpers.describe("Ollama daemon refused starts", function()
	helpers.it("logs a daemon that refuses to stop after a refused start", function()
		local refusals = {
			{ function() return false end, true }, { function() error("native") end, true },
			{ function() return true, "pending" end, false },
		}
		for _, refusal in ipairs(refusals) do
			World.run({ on_prepare = function(daemon)
				daemon.on_start = function() return false end
				daemon.on_terminate = refusal[1]
				return daemon
			end }, function(world)
				helpers.assert_eq({ world.api.ensure_running(), world.api.startup_idle() }, { false, false })
				local expected = { "error: left unsettled native ownership", "error: server task start did not commit",
					"error: ensure_running() did not commit" }
				if refusal[2] then table.insert(expected, 1, "error: Ollama ambiguous startup task termination did not settle") end
				world.expect_logs(expected)
				world.daemons[1].exit()
				helpers.assert_eq(world.api.startup_idle(), true, "its exit clears the debt")
			end)
		end
	end)

	helpers.it("refuses an acquisition its supervisor rejects", function()
		for _, accept in ipairs({ function() return false end, function() error("gone") end }) do
			World.run(nil, function(world)
				local options = supervised({ on_acquired = accept })
				helpers.assert_eq({ world.api.ensure_running(options), outcome(options) },
					{ false, { false, "server task acquisition refused" } })
				helpers.assert_eq({ world.daemons[1].starts, world.daemons[1].terminations, world.api.startup_idle() },
					{ 0, 1, true })
				world.expect_logs({ "error: server task acquisition refused did not commit (result: false)",
					"error: ensure_running() did not commit" })
			end)
		end
		World.run(nil, function(world)
			local options = supervised({ on_acquired = function()
				world.api.stop_owned_server()
				return world.api.ensure_running()
			end })
			helpers.assert_eq(world.api.ensure_running(options), false)
			helpers.assert_eq({ #world.daemons, world.daemons[1].starts, world.daemons[2].starts, world.daemons[2].terminations },
				{ 2, 0, 1, 0 }, "the replaced daemon is never started")
		end)
	end)
end)

helpers.describe("Ollama daemon start authority", function()
	helpers.it("asks the supervisor's authority at each boundary", function()
		-- The nth authority read is refused; what already happened must be undone
		local cases = {
			{ 1, "runtime authority superseded", daemons = 0 },
			{ 2, "server task creation superseded", daemons = 1, starts = 0 },
			{ 3, "server task start superseded", daemons = 1, starts = 1 },
		}
		for _, case in ipairs(cases) do
			for _, answer in ipairs({ function() return false end, function() return "yes" end, function() error("gone") end }) do
				World.run(nil, function(world)
					local reads = 0
					local options = supervised({ is_authorized = function()
						reads = reads + 1
						if reads == case[1] then return answer() end
						return true
					end })
					helpers.assert_eq({ world.api.ensure_running(options), outcome(options) }, { false, { false, case[2] } })
					helpers.assert_eq({ #world.daemons, world.api.startup_idle() }, { case.daemons, true })
					local refused = world.logs[#world.logs - 1].text
					if case[1] > 1 then
						helpers.assert_true(refused:find(case[2] .. " did not commit (result: false)", 1, true) ~= nil, refused)
					end
					if case.daemons == 1 then
						helpers.assert_eq({ world.daemons[1].starts, world.daemons[1].terminations }, { case.starts, 1 })
					end
				end)
			end
		end
		World.run(nil, function(world)
			local options = supervised({ is_authorized = function() error("gone") end })
			world.api.ensure_running(options)
			world.expect_logs({ "error: Ollama startup authority check raised: ",
				"debug: Ollama startup stopped at a superseded runtime boundary.", "error: ensure_running() did not commit" })
		end)
	end)

	helpers.it("refuses READY without a live authority", function()
		World.run(nil, function(world)
			local allowed = true
			local options = supervised({ is_authorized = function() return allowed end })
			world.api.ensure_running(options)
			allowed = false
			world.logs = {}
			world.daemons[1].ready()
			helpers.assert_eq(outcome(options), { false, "runtime authority superseded" })
			helpers.assert_eq({ world.daemons[1].terminations, world.api.startup_idle() }, { 1, true })
			world.expect_logs({ "debug: superseded runtime boundary" })
		end)
	end)

	helpers.it("publishes nothing when the authority read itself paused or retired the daemon", function()
		for _, action in ipairs({ "pause_warmup", "stop_owned_server" }) do
			for _, settles in ipairs({ true, false }) do
				World.run(nil, function(world)
					local react = false
					local options = supervised({ is_authorized = function()
						if react then react = false; world.api[action]() end
						return true
					end })
					world.api.ensure_running(options)
					if not settles then world.daemons[1].on_terminate = function() return true, "pending" end end
					react = true
					world.daemons[1].ready()
					helpers.assert_eq(outcome(options), { false, action == "pause_warmup" and "startup quiesced"
						or "owned server retirement" })
					world.daemons[1].exit()
					helpers.assert_eq({ world.api.migration_idle(), world.daemon_exits }, { action ~= "pause_warmup", 0 })
				end)
			end
		end
	end)
end)
