--- tests/unit/diagnostics/adapters/field_probe_ports/test_field_probe_ports_launcher_behaviour.lua

--- ==============================================================================
--- MODULE: Field Run Probe Ports Launcher Roles
--- DESCRIPTION:
--- The bounded stdin task, the launcher resolution and the loopback server of the
--- field probe ports.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.diagnostics.field_probe_ports_world")

local with_ports = World.with_ports
local manual_timers = World.manual_timers





-- =================================
-- =================================
-- ======= 1/ Launcher roles =======
-- =================================
-- =================================

--- Drives exec_input over a scripted task.
--- @param script table { settled, set_input, start }
local function exec_input(script)
	local timer, timers, cancelled = manual_timers()
	local run = { answers = {}, terminated = 0, started = 0, timers = timers, cancelled = cancelled }
	local world = { modules = {
		["core.events.timer_scheduler"] = timer,
		["core.process.adapters.shell_runner"] = { spawn = function(executable, args, done, chunk, environment)
			run.spawned = { executable, args, chunk, environment }
			run.done = done
			return {
				isSettled = function() return script.settled == true end,
				set_input = function(data) run.input = data; return script.set_input ~= false end,
				start = function() run.started = run.started + 1; return script.start ~= false end,
				terminate = function() run.terminated = run.terminated + 1 end,
			}
		end },
	} }
	with_ports(world, function(ports)
		ports.exec_input("/bin/x", { "-a" }, "payload", 12, function(...)
			run.answers[#run.answers + 1] = { ... }
		end)
		if script.drive then script.drive(run) end
	end)
	return run
end

helpers.describe("field probe ports: bounded stdin task", function()
	helpers.it("spawns through the shell runner and settles once with the task's result", function()
		local run = exec_input({ drive = function(run)
			run.done(3, "out", "err")
			run.done(0, "again", "")
			run.timers[1].fn()
		end })
		helpers.assert_eq(run.spawned, { "/bin/x", { "-a" } })
		helpers.assert_eq(run.input, "payload")
		helpers.assert_eq(run.timers[1].seconds, 12)
		helpers.assert_eq(run.answers, { { 3, "out", "err" } })
		helpers.assert_eq(#run.cancelled, 1)
		helpers.assert_true(run.cancelled[1] == run.timers[1])
	end)

	helpers.it("answers empty strings for a task without output", function()
		local run = exec_input({ drive = function(run) run.done(0) end })
		helpers.assert_eq(run.answers, { { 0, "", "" } })
	end)

	helpers.it("terminates and answers nothing at the deadline", function()
		local run = exec_input({ drive = function(run)
			run.timers[1].fn()
			run.done(9, "late", "late")
		end })
		helpers.assert_eq(run.terminated, 1)
		helpers.assert_eq(run.answers, { { nil, "", "" } })
		helpers.assert_eq(#run.cancelled, 0, "a fired timer is not cancelled")
	end)

	helpers.it("never starts a task that is settled or refuses its input", function()
		for _, script in ipairs({ { settled = true }, { set_input = false } }) do
			local run = exec_input(script)
			helpers.assert_eq(run.started, 0)
			helpers.assert_eq(run.terminated, 1)
			helpers.assert_eq(run.answers, { { nil, "", "" } })
			helpers.assert_eq(#run.timers, 0)
		end
	end)

	helpers.it("answers nothing for a task that does not start", function()
		local run = exec_input({ start = false })
		helpers.assert_eq(run.answers, { { nil, "", "" } })
		helpers.assert_eq(#run.timers, 0)
	end)

	helpers.it("resolves the launcher with its environment", function()
		with_ports({ modules = { ["keyboard.adapters.karabiner.lease_helper"] = {
			resolve = function() return "/app/launcher", "ignored", { A = "1" } end,
		} } }, function(ports)
			helpers.assert_eq({ ports.launcher() }, { "/app/launcher", { A = "1" } })
		end)
	end)
end)

--- Runs loopback_server over scripted HTTP servers.
--- @param behaviours table One of "ok", "raise", "no_start", "other_port" per attempt.
local function loopback(behaviours)
	local run = { servers = {}, warned = {}, answers = 0, draws = {} }
	local world = {
		modules = { ["core.logger.engine.logger"] = { warn = function(...) run.warned[#run.warned + 1] = { ... } end } },
		hs = { httpserver = { new = function(ssl, bonjour)
			local behaviour = behaviours[#run.servers + 1] or "no_start"
			local server = { created = { ssl, bonjour }, stopped = 0 }
			run.servers[#run.servers + 1] = server
			if behaviour == "raise" then error("refused") end
			server.setInterface = function(_, value) server.interface = value end
			server.setPort = function(_, value) server.port = value end
			server.setCallback = function(_, fn) server.handler = fn end
			server.start = function() if behaviour == "no_start" then return nil end return server end
			server.getPort = function() return behaviour == "other_port" and server.port + 1 or server.port end
			server.stop = function()
				server.stopped = server.stopped + 1
				if behaviour == "ok" then error("stop raised") end
			end
			return server
		end } },
		globals = { { math, "random", function(low, high)
			run.draws[#run.draws + 1] = { low, high }
			return 50000 + #run.draws
		end } },
	}
	with_ports(world, function(ports)
		ports.loopback_server("/probe", function(server)
			run.answers = run.answers + 1
			run.answer = server
		end)
		if run.answer then
			local handler = run.servers[#run.servers].handler
			run.before = run.answer.hits()
			run.hit = { handler("GET", "/probe") }
			run.miss = { handler("GET", "/other") }
			handler("GET", "/probe")
			run.after = run.answer.hits()
			run.stop_ok = pcall(run.answer.stop)
		end
	end)
	return run
end

helpers.describe("field probe ports: loopback server", function()
	helpers.it("answers one path with 204 on a loopback port and counts its hits", function()
		local run = loopback({ "ok" })
		local server = run.servers[1]
		helpers.assert_eq(server.created, { false, false })
		helpers.assert_eq(server.interface, "loopback")
		helpers.assert_eq(server.port, 50001)
		helpers.assert_eq(run.draws, { { 49152, 65535 } })
		helpers.assert_eq(run.answer.port, 50001)
		helpers.assert_eq(run.hit, { "", 204, {} })
		helpers.assert_eq(run.miss, { "", 404, {} })
		helpers.assert_eq(run.before, 0)
		helpers.assert_eq(run.after, 2)
		helpers.assert_eq(server.stopped, 1)
		helpers.assert_true(run.stop_ok, "a failing stop stays inside the port")
		helpers.assert_eq(run.answers, 1)
	end)

	helpers.it("retries past a port that raises, does not start or binds elsewhere", function()
		local run = loopback({ "raise", "no_start", "other_port", "ok" })
		helpers.assert_eq(#run.servers, 4)
		helpers.assert_eq(run.servers[2].stopped, 1, "a half-started server is stopped")
		helpers.assert_eq(run.servers[3].stopped, 1)
		helpers.assert_eq(run.answer.port, 50004)
		helpers.assert_eq(#run.warned, 0)
	end)

	helpers.it("gives up after five ports, warns and answers nil", function()
		local run = loopback({ "no_start", "no_start", "no_start", "no_start", "no_start", "ok" })
		helpers.assert_eq(#run.servers, 5)
		helpers.assert_eq(run.answers, 1)
		helpers.assert_nil(run.answer)
		helpers.assert_eq(run.warned, { { "diagnostics.adapters.field_probe_ports",
			"No loopback port could be bound for the HTTP worker check." } })
	end)
end)
