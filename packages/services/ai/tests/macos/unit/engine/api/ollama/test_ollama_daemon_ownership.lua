--- tests/unit/ai/engine/api/ollama/test_ollama_daemon_ownership.lua

--- ==============================================================================
--- MODULE: Ollama Daemon Ownership
--- DESCRIPTION:
--- Pins which daemon task stays owned after an exit, a revoked authority, a
--- superseded start or a pause.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.unit.ai.engine.api.ollama.world"] = nil
local World = require("tests.unit.ai.engine.api.ollama.world")
package.loaded["tests.support.ai.ollama.ollama_daemon_fixture"] = nil
local Fixture = require("tests.support.ai.ollama.ollama_daemon_fixture")

local supervised = Fixture.supervised
local outcome = Fixture.outcome

helpers.describe("Ollama daemon early exits", function()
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
			local reason = require("diagnostics._generated.adapter_errors").OLLAMA_SERVER_EXITED_BEFORE_PUBLICATION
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
end)

helpers.describe("Ollama daemon retained debt", function()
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
end)

helpers.describe("Ollama daemon start around a pause", function()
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
