--- tests/unit/ai/engine/mlx/server/test_mlx_process_group_guard.lua

--- ==============================================================================
--- MODULE: MLX controller — process-group guard and stray-server sweep
--- DESCRIPTION:
--- Runs the sweep the controller spawns against fake ps, lsof and kill programs,
--- so what it kills is proven by the PIDs it signals. Pins the 15-second guard
--- of a cold launch and what an endpoint reset clears or refuses to clear.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.mlx_adapter_world")





-- ==================================
-- ==================================
-- ======= 1/ Sweep Behaviour =======
-- ==================================
-- ==================================

--- Runs one captured sweep with a modelled process table.
--- @param script string The bash script given to ShellRunner.
--- @param processes table[] { pid, pgid, comm, args, listens }.
--- @return string output What the sweep printed, on one line.
--- @return string killed The arguments kill received, on one line.
local function run_sweep(script, processes)
	local directory = os.tmpname()
	os.remove(directory)
	assert(os.execute("/bin/mkdir -p '" .. directory .. "'"))
	local function write(name, text)
		local file = assert(io.open(directory .. "/" .. name, "w"))
		file:write(text)
		file:close()
	end
	local listing, groups, listeners = {}, {}, {}
	for _, process in ipairs(processes) do
		listing[#listing + 1] = string.format("echo '%d %s %s'", process.pid, process.comm, process.args)
		groups[#groups + 1] = string.format("[ \"$4\" = %d ] && echo ' %d'", process.pid, process.pgid)
		if process.listens then listeners[#listeners + 1] = "echo " .. process.pid end
	end
	write("ps", "if [ \"$1\" = -axo ]; then\n[ \"$2\" = pid=,ucomm=,args= ] || exit 1\n"
		.. table.concat(listing, "\n") .. "\nexit 0\nfi\n"
		.. "[ \"$1 $2 $3\" = '-o pgid= -p' ] || exit 1\n" .. table.concat(groups, "\n") .. "\nexit 0\n")
	write("lsof", "[ \"$1 $2\" = '-ti TCP:3460' ] || exit 1\n" .. table.concat(listeners, "\n") .. "\nexit 0\n")
	write("kill", "echo \"$@\" > '" .. directory .. "/killed'\n")
	for path, name in pairs({ ["/bin/ps"] = "ps", ["/usr/sbin/lsof"] = "lsof", ["/bin/kill"] = "kill" }) do
		script = script:gsub(path, "/bin/bash " .. directory .. "/" .. name)
	end
	write("sweep", script)
	local pipe = assert(io.popen("/bin/bash '" .. directory .. "/sweep'"))
	local output = pipe:read("*a")
	pipe:close()
	local file = io.open(directory .. "/killed", "r")
	local killed = file and file:read("*a") or ""
	if file then file:close() end
	os.execute("/bin/rm -rf '" .. directory .. "'")
	return (output:gsub("%s+$", ""):gsub("\n", " ")), (killed:gsub("%s+$", ""))
end

--- Captures the sweep one PGID report spawns and runs it.
local function sweep(processes)
	local output, killed
	World.run(nil, function(world, api)
		api.set_active_server_pgid("400")
		local task = world.tasks[1]
		helpers.assert_eq({ task.executable, task.args[1], #task.args, task.start_calls },
			{ "/bin/bash", "-c", 2, 1 })
		helpers.assert_nil(task.on_chunk, "the sweep streams nothing")
		output, killed = run_sweep(task.args[2], processes)
	end)
	return output, killed
end

helpers.describe("MLX stray-server sweep", function()
	helpers.it("kills servers and port holders of other groups, never its own", function()
		local output, killed = sweep({
			{ pid = 401, pgid = 400, comm = "python3.11", args = "python -m mlx_lm server", listens = true },
			{ pid = 501, pgid = 500, comm = "python3.11", args = "python -m mlx_lm server", listens = true },
			{ pid = 502, pgid = 502, comm = "Python", args = "Python -m mlx_lm server" },
			{ pid = 503, pgid = 503, comm = "relinked", args = "server", listens = true },
			{ pid = 504, pgid = 504, comm = "bash", args = "bash -c python -m mlx_lm" },
			{ pid = 505, pgid = 505, comm = "python3.11", args = "python manage.py" },
		})
		helpers.assert_eq(output, "killed: 501 502 503")
		helpers.assert_eq(killed, "-9 501 502 503")
	end)

	helpers.it("reports none when only its own group runs", function()
		local output, killed = sweep({
			{ pid = 401, pgid = 400, comm = "python3.11", args = "python -m mlx_lm server", listens = true },
		})
		helpers.assert_eq({ output, killed }, { "none", "" })
	end)

	helpers.it("reports none when nothing runs", function()
		local output, killed = sweep({ { pid = 9, pgid = 9, comm = "zsh", args = "zsh" } })
		helpers.assert_eq({ output, killed }, { "none", "" })
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Sweep Schedule =======
-- =================================
-- =================================

helpers.describe("MLX sweep schedule", function()
	helpers.it("sweeps at every PGID report, however close", function()
		World.run(nil, function(world, api)
			api.set_active_server_pgid(400)
			api.set_active_server_pgid(500)
			helpers.assert_eq(#world.tasks, 2)
			helpers.assert_contains(world.tasks[2].args[2], '!= "500"')
			helpers.assert_eq(world.logged("debug", "Active server PGID guard set to 500."), 1)
			helpers.assert_eq(world.logged("debug", "(excluding PGID 500)"), 1)
		end)
	end)

	helpers.it("never sweeps without a group to protect", function()
		World.run(nil, function(world, api)
			api.set_active_server_pgid(nil)
			api.set_active_server_pgid("unknown")
			helpers.assert_eq(#world.tasks, 0)
			helpers.assert_eq(world.logged("warn", "no active PGID guard available"), 2)
			helpers.assert_eq(world.logged("debug", "(excluding PGID none)"), 2)
		end)
	end)

	helpers.it("honours the three-second floor on a clock that just started", function()
		for now, sweeps in pairs({ [2.5] = 0, [3] = 1 }) do
			World.run(nil, function(world, api)
				world.now = now
				api.set_active_server_pgid(400)
				helpers.assert_eq(#world.tasks, sweeps)
				helpers.assert_eq(world.logged("debug", "last attempt was 2.5s ago (min interval 3.0s)"), 1 - sweeps)
			end)
		end
	end)

	helpers.it("warns on one line about killed processes and only about them", function()
		World.run(nil, function(world, api)
			api.set_active_server_pgid(400)
			local task = world.tasks[1]
			task.complete(0, "killed: 501\n502\n")
			helpers.assert_eq(world.logged("warn", "outside the active PGID 400: killed: 501 502 "), 1)
			task.complete(0, "none\n")
			helpers.assert_eq(world.logged("debug", "found no stray mlx_lm process"), 1)
			task.complete(3, "killed: 1")
			helpers.assert_eq(world.logged("debug", "Zombie kill exit 3."), 1)
			helpers.assert_eq(world.logged("warn", ""), 1)
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ Launch Window =======
-- ================================
-- ================================

local AWAITING = { awaiting_pgid = true }

helpers.describe("MLX cold-launch window, part 1", function()
	helpers.it("opens only for an explicit true and refuses other options", function()
		World.run(nil, function(world, api)
			helpers.assert_eq(api.reset_endpoints(), true)
			helpers.assert_eq(api.reset_endpoints({}), true)
			helpers.assert_eq(api.reset_endpoints({ awaiting_pgid = "yes" }), true)
			helpers.assert_eq(#world.live(), 0)
			helpers.assert_eq(world.logged("info", "no server launch follows"), 3)
			helpers.assert_eq(api.reset_endpoints(AWAITING), true)
			helpers.assert_eq(#world.live(15), 1)
			helpers.assert_eq(world.logged("info", "awaiting the new server's PGID"), 1)
			local ok, detail = pcall(function() api.reset_endpoints("cold") end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "reset_endpoints: options must be a table or nil, got string")
			helpers.assert_contains(detail, "test_mlx_process_group_guard", "the error names its caller")
		end)
	end)

	helpers.it("warns once after 15 seconds without a report", function()
		World.run(nil, function(world, api)
			api.reset_endpoints(AWAITING)
			local entry = world.fire(15)
			helpers.assert_eq(world.logged("warn", "PGID pending timeout (15s)"), 1)
			entry.fn()
			helpers.assert_eq(world.logged("warn", "PGID pending timeout"), 1)
			local cancels = world.cancel_calls
			helpers.assert_eq(api.reset_endpoints(), true)
			helpers.assert_eq(world.cancel_calls, cancels, "a fired guard leaves no handle behind")
		end)
	end)

	helpers.it("ignores the guard of an earlier launch", function()
		World.run(nil, function(world, api)
			api.reset_endpoints(AWAITING)
			local first = world.live(15)[1]
			api.reset_endpoints(AWAITING)
			helpers.assert_eq(#world.live(15), 1)
			first.fn()
			helpers.assert_eq(world.logged("warn", "PGID pending timeout"), 0)
			world.fire(15)
			helpers.assert_eq(world.logged("warn", "PGID pending timeout"), 1)
		end)
	end)

	helpers.it("keeps the window open while its fired timer holds cleanup debt", function()
		World.run(nil, function(world, api)
			api.reset_endpoints(AWAITING)
			world.live(15)[1].fn()
			helpers.assert_eq(world.logged("error", "PGID guard fired with exact timer cleanup debt retained"), 1)
			helpers.assert_eq(world.logged("warn", "PGID pending timeout"), 0)
			world.fire(15)
			helpers.assert_eq(world.logged("warn", "PGID pending timeout"), 1)
		end)
	end)

	for _, outcome in ipairs({ "false", "nil", "throw" }) do
		helpers.it("refuses a new launch while the old guard cancellation answers " .. outcome, function()
			World.run(nil, function(world, api)
				api.reset_endpoints(AWAITING)
				world.cancel_outcomes = { outcome }
				helpers.assert_eq(api.reset_endpoints(AWAITING), false)
				helpers.assert_eq(world.logged("error", "PGID pending timeout cleanup was refused"), 1)
				helpers.assert_eq(world.logged("error", "warmup=true, pgid=false"), 1)
				helpers.assert_eq(#world.live(15), 1)
				world.fire(15)
				helpers.assert_eq(world.logged("warn", "PGID pending timeout"), 0,
					"the guard of a superseded launch must stay silent")
				helpers.assert_eq(api.reset_endpoints(AWAITING), true)
				helpers.assert_eq(#world.live(15), 1)
			end)
		end)
	end
end)

helpers.describe("MLX cold-launch window, part 2", function()
	helpers.it("closes at the PGID report", function()
		World.run(nil, function(world, api)
			api.reset_endpoints(AWAITING)
			api.set_active_server_pgid(400)
			helpers.assert_eq(#world.live(), 0)
		end)
	end)

	helpers.it("never revives a reported guard for the next launch", function()
		World.run(nil, function(world, api)
			api.reset_endpoints(AWAITING)
			world.cancel_outcomes = { "false", "false" }
			api.set_active_server_pgid(400)
			helpers.assert_eq(api.reset_endpoints(AWAITING), false)
			world.fire(15)
			helpers.assert_eq(world.logged("warn", "PGID pending timeout"), 0)
		end)
	end)

	helpers.it("stays silent when a reported PGID could not cancel its guard", function()
		World.run(nil, function(world, api)
			api.reset_endpoints(AWAITING)
			world.cancel_outcomes = { "false" }
			api.set_active_server_pgid(400)
			helpers.assert_eq(#world.tasks, 1, "the sweep does not depend on the timer")
			world.fire(15)
			helpers.assert_eq(world.logged("warn", "PGID pending timeout"), 0)
		end)
	end)

	helpers.it("releases a guard that settled without its callback", function()
		World.run(nil, function(world, api)
			api.reset_endpoints(AWAITING)
			world.settle_timer(world.live(15)[1].handle)
			local cancels = world.cancel_calls
			helpers.assert_eq(api.reset_endpoints(), true)
			helpers.assert_eq(world.cancel_calls, cancels)
		end)
	end)

	for _, outcome in ipairs({ "refuse", "throw", "nil", "debt" }) do
		helpers.it("refuses the launch when its guard timer answers " .. outcome, function()
			World.run(nil, function(world, api)
				api.mark_load_failed("m", false)
				world.after_outcomes = { outcome }
				helpers.assert_eq(api.reset_endpoints(AWAITING), false)
				helpers.assert_eq(world.logged("error", "PGID pending timeout did not commit"), 1)
				helpers.assert_eq(world.logged("error", "SCRIPTED_AFTER"), outcome == "throw" and 1 or 0)
				local answered = outcome == "refuse" or outcome == "debt"
				helpers.assert_eq(world.logged("error", "fail-closed: table"), answered and 1 or 0)
				helpers.assert_eq(api.is_load_failed(), true, "a refused launch gives no fresh verdict")
				helpers.assert_eq(#world.live(15), outcome == "debt" and 1 or 0)
				helpers.assert_eq(api.reset_endpoints(), true)
				helpers.assert_eq(#world.live(15), 0, "a partially armed guard stays owned")
				helpers.assert_eq(api.is_load_failed(), false)
			end)
		end)
	end
end)





-- =================================
-- =================================
-- ======= 4/ Endpoint Reset =======
-- =================================
-- =================================

local refusals = {
	["false"] = function() return false end,
	["nil"] = function() return nil end,
	["throw"] = function() error("SCRIPTED") end,
	["missing"] = false,
}

helpers.describe("MLX endpoint reset", function()
	for name, refusal in pairs(refusals) do
		helpers.it("is false while the discovery reset answers " .. name, function()
			local double = World.known_discovery()
			World.run({ discovery = double }, function(world, api)
				double.reset = refusal or nil
				helpers.assert_eq(api.reset_endpoints({ awaiting_pgid = true }), false)
				helpers.assert_eq(#world.live(), 0)
				helpers.assert_nil(double.calls.resume)
				helpers.assert_eq(world.logged("error", "warmup=true, pgid=true"), 1)
			end)
		end)

		helpers.it("is false when discovery reopening answers " .. name, function()
			local double = World.known_discovery()
			World.run({ discovery = double }, function(world, api)
				double.resume = refusal or nil
				helpers.assert_eq(api.reset_endpoints({ awaiting_pgid = true }), false)
				helpers.assert_eq(#world.live(), 0)
				helpers.assert_eq(world.logged("error", "could not reopen discovery admission"), 1)
			end)
		end)
	end

	helpers.it("is false while the warmup client keeps its request", function()
		World.run(nil, function(world, api)
			world.warmup_client.cancel_outcomes = { "false" }
			helpers.assert_eq(api.reset_endpoints(), false)
			helpers.assert_eq(world.logged("error", "discovery=true, warmup=false, pgid=true"), 1)
			helpers.assert_eq(api.reset_endpoints(), true)
		end)
	end)

	helpers.it("reopens discovery only for a readable, running and enabled script", function()
		local cases = {
			{ expected = 1, prepare = function() end },
			{ expected = 0, prepare = function(world) world.paused = true end },
			{ expected = 0, prepare = function(_, api) api.stop_warmup() end },
			{ expected = 0, prepare = function() package.loaded["shortcuts.engine.script_control"] = nil end },
			{ expected = 0, prepare = function()
				package.loaded["shortcuts.engine.script_control"].get_pause_epoch = nil
			end },
		}
		for _, case in ipairs(cases) do
			local double = World.known_discovery()
			World.run({ discovery = double }, function(world, api)
				case.prepare(world, api)
				helpers.assert_eq(api.reset_endpoints(), true)
				helpers.assert_eq(double.calls.resume or 0, case.expected)
			end)
		end
	end)
end)
