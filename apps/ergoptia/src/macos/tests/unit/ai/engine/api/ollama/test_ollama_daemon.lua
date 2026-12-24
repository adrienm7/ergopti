--- tests/unit/ai/engine/api/ollama/test_ollama_daemon.lua

--- ==============================================================================
--- MODULE: Ollama Daemon Start
--- DESCRIPTION:
--- Pins the start of the owned daemon: what is prepared, when the start counts
--- as published, what each refusal tells its supervisor, and which task stays
--- owned after a refusal, an exit or a revoked authority.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")

--- A supervised start request.
--- @param overrides table|nil
--- @return table options { on_settled, is_authorized, on_acquired, settled }.
local function supervised(overrides)
	local settled = World.recorder()
	local options = { on_settled = settled.fn, settled = settled, is_authorized = function() return true end }
	for key, value in pairs(overrides or {}) do options[key] = value end
	return options
end

--- The settlement a supervisor received, as { committed, reason }.
--- @param options table
--- @return table|nil outcome nil when it received none.
local function outcome(options)
	helpers.assert_true(#options.settled.calls <= 1, "a supervisor is settled once")
	local call = options.settled.calls[1]
	return call and { call[1], call[2] } or nil
end

helpers.describe("Ollama daemon start", function()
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

	helpers.it("starts nothing, and says why, when a precondition is missing", function()
		local manual = require("diagnostics.engine.adapter_errors").OLLAMA_EXTERNAL_RUNTIME_MANUAL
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

	helpers.it("leaves a daemon that exits during the authority read alone", function()
		World.run(nil, function(world)
			local react = false
			local options = supervised({ is_authorized = function()
				if react then react = false; world.daemons[1].exit() end
				return true
			end })
			world.api.ensure_running(options)
			react = true
			world.logs = {}
			world.daemons[1].ready()
			helpers.assert_eq({ world.daemons[1].terminations, world.api.startup_idle(), #world.logs }, { 0, true, 1 })
		end)
	end)

	helpers.it("refuses a stranger's receipts", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			local callbacks = world.daemons[1].callbacks
			local stranger = { isSettled = function() return true end }
			callbacks.on_ready(stranger)
			callbacks.on_done(stranger, 0)
			callbacks.on_debt(stranger)
			callbacks.on_done(world.daemons[1], 0)
			helpers.assert_eq({ world.api.startup_idle(), world.daemons[1].terminations }, { false, 0 },
				"an unsettled completion releases nothing either")
			world.daemons[1].ready()
			helpers.assert_eq(world.api.startup_idle(), true)
		end)
	end)

	helpers.it("reports a daemon that exits before READY", function()
		World.run(nil, function(world)
			local options = supervised()
			world.api.ensure_running(options)
			world.daemons[1].exit()
			local reason = require("diagnostics.engine.adapter_errors").OLLAMA_SERVER_EXITED_BEFORE_PUBLICATION
			helpers.assert_eq({ outcome(options), world.api.startup_idle(), world.daemon_exits }, { { false, reason }, true, 0 })
			world.expect_logs({ "error: Ollama " .. reason .. " did not commit (result: false)" })
			world.daemons[1].exit()
			world.expect_logs({})
			helpers.assert_eq({ world.api.ensure_running(), #world.daemons }, { true, 2 })
		end)
	end)

	helpers.it("hands a published daemon's exit to the prediction runtime once", function()
		World.run(nil, function(world)
			world.api.ensure_running()
			world.daemons[1].ready()
			world.api.warmup("phi")
			world.warmup.answer({ status = 200 })
			helpers.assert_eq(world.api.is_ready(), true)
			world.logs = {}
			world.daemons[1].settle()
			world.daemons[1].exit()
			helpers.assert_eq({ world.api.is_ready(), world.daemon_exits, world.api.migration_idle() }, { false, 1, true })
			world.expect_logs({ "debug: readiness flag reset" })
			helpers.assert_eq({ world.api.ensure_running(), #world.daemons }, { true, 2 })
		end)
	end)

	helpers.it("logs a recovery nobody accepts", function()
		local cases = {
			{ function(w) w.recovery_result = false end, "error: recovery was not accepted: false" },
			{ function() package.loaded["ai.engine.prediction.engine"] = { on_ollama_daemon_exit = function() error("x") end } end,
				"error: recovery was not accepted: " },
			{ function() package.loaded["ai.engine.prediction.engine"] = nil end, "warn: before the prediction recovery owner" },
			{ function() package.loaded["ai.engine.prediction.engine"] = {} end, "warn: before the prediction recovery owner" },
		}
		for _, case in ipairs(cases) do
			World.run(nil, function(world)
				case[1](world)
				world.api.ensure_running()
				world.daemons[1].ready()
				world.daemons[1].exit()
				world.expect_logs({ "debug: readiness flag reset", case[2] })
			end)
		end
	end)

	helpers.it("moves a daemon whose receipt cannot settle to the retained debt", function()
		World.run(nil, function(world)
			local options = supervised()
			world.api.ensure_running(options)
			local daemon = world.daemons[1]
			daemon.on_terminate = function() return true, "pending" end
			daemon.callbacks.on_debt(daemon, "protocol")
			world.expect_logs({ "error: left unsettled native ownership",
				"error: native lifecycle receipt unsettled did not commit (result: false)" })
			helpers.assert_eq(outcome(options), { false, "native lifecycle receipt unsettled" })
			helpers.assert_eq({ world.api.startup_idle(), world.api.ensure_running(), #world.daemons }, { false, false, 1 })
			local terminations = daemon.terminations
			world.logs = {}
			daemon.ready()
			helpers.assert_eq({ daemon.terminations, #world.logs }, { terminations, 0 }, "a retained daemon has no late READY")
			daemon.exit()
			helpers.assert_eq(world.api.startup_idle(), true)
			world.logs = {}
			daemon.callbacks.on_debt(daemon, "protocol")
			world.expect_logs({})
		end)
	end)

	helpers.it("retires a daemon whose start was superseded while it was acquired", function()
		-- Each native acquisition boundary re-enters the owner before it returns
		for _, boundary in ipairs({ "prepare", "start" }) do
			for _, action in ipairs({ "pause_warmup", "stop_owned_server" }) do
				World.run(nil, function(world)
					local during
					local function reenter()
						during = { world.api[action](), world.api.startup_idle(), world.api.resume_warmup() }
					end
					world.on_prepare = function(daemon)
						if boundary == "prepare" then reenter() else
							daemon.on_start = function() reenter(); return true end
						end
						return daemon
					end
					local options = supervised()
					helpers.assert_eq(world.api.ensure_running(options), false)
					helpers.assert_eq(during, { false, false, false }, "nothing is settled while the native call runs")
					helpers.assert_eq(outcome(options), { false, action == "pause_warmup" and "startup quiesced"
						or "owned server retirement" })
					helpers.assert_eq(world.daemons[1].terminations, 1)
					helpers.assert_eq(world.daemons[1].starts, boundary == "start" and 1 or 0)
					helpers.assert_eq(#world.timers, action == "pause_warmup" and 1 or 0,
						"only a pause owes the start, staged once its daemon is joined")
					for _, line in ipairs(world.logs) do
						helpers.assert_eq(line.text:find("launch remains retryable", 1, true), nil, line.text)
					end
				end)
			end
		end
	end)

	helpers.it("stays paused: a start asked during a pause is owed, not made", function()
		for _, fence in ipairs({ "script", "warmup" }) do
			World.run(nil, function(world)
				if fence == "script" then world.paused = true else world.api.pause_warmup() end
				local options = supervised()
				helpers.assert_eq({ world.api.ensure_running(options), outcome(options) }, { true, { false, "startup paused" } })
				helpers.assert_eq({ world.api.ensure_running(), #world.daemons, world.api.startup_idle() }, { true, 0, false })
				helpers.assert_eq(world.api.ensure_running({}), false)
				world.paused = false
				helpers.assert_eq(world.api.resume_warmup(), true)
				helpers.assert_eq({ #world.daemons, world.daemons[1].starts }, { 1, 1 })
			end)
		end
	end)

	helpers.it("leaves the supervisor of a start in flight when a paused caller joins it", function()
		World.run(nil, function(world)
			local options = supervised()
			world.api.ensure_running(options)
			world.paused = true
			helpers.assert_eq({ world.api.ensure_running(), outcome(options) }, { true, nil })
			world.daemons[1].ready()
			helpers.assert_eq(outcome(options), { true, "daemon published" })
		end)
	end)

	helpers.it("launches nothing beside the start that replaced it", function()
		World.run(nil, function(world)
			world.on_resolve = function()
				world.on_resolve = nil
				world.api.stop_owned_server()
				world.api.ensure_running()
			end
			helpers.assert_eq({ world.api.ensure_running(), #world.daemons, world.daemons[1].terminations }, { false, 1, 0 })
			world.daemons[1].ready()
			helpers.assert_eq(world.api.startup_idle(), true)
		end)
	end)

	helpers.it("starts when the pause state cannot be read, or its owner is absent", function()
		local controls = { false, {}, { is_paused = function() error("x") end }, { is_paused = function() return "yes" end },
			{ is_paused = function() return true end, get_pause_epoch = function() error("x") end },
			{ is_paused = function() return true end, get_pause_epoch = function() return "1" end } }
		for _, control in ipairs(controls) do
			World.run(nil, function(world)
				package.loaded["shortcuts.engine.script_control"] = control or nil
				helpers.assert_eq({ world.api.ensure_running(), #world.daemons }, { true, 1 })
			end)
		end
	end)

	helpers.it("contains a raising start boundary", function()
		World.run(nil, function(world)
			world.on_prepare = function(daemon)
				daemon.onSettled = function() error("observer") end
				return daemon
			end
			helpers.assert_eq(world.api.ensure_running(), false)
			helpers.assert_true(world.logs[1].text:find("ensure_running() did not commit: ", 1, true) ~= nil)
		end)
	end)

	helpers.it("captures one exact daemon generation", function()
		World.run(nil, function(world)
			local before = world.api.capture_service_owner()
			helpers.assert_eq(before(), true)
			world.api.ensure_running()
			helpers.assert_eq(before(), false)
			world.daemons[1].exit()
			helpers.assert_eq(before(), false, "a start that ended does not restore the earlier generation")
			world.api.ensure_running()
			local running = world.api.capture_service_owner()
			world.daemons[2].ready()
			helpers.assert_eq(running(), true)
			world.daemons[2].exit()
			helpers.assert_eq(running(), false, "the same generation without its daemon is another service")
		end)
	end)
end)
