--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_shell_launcher.lua

--- ==============================================================================
--- MODULE: MLX Server Launcher Script
--- DESCRIPTION:
--- Runs the bash launcher the MLX server lifecycle emits, for real, with a fake
--- Python server. Asserts the whole printed output, every process query and
--- signal in order, the files it leaves, and its exit status: the four things
--- the driver and the next launch depend on.
--- ==============================================================================

local helpers = require("tests.helpers")
local Shell = require("tests.support.ai.models_mutation.server.mlx_server_shell")
local Launcher = require("tests.support.ai.models_mutation.server.mlx_server_launcher")

local PORT_QUERY = "lsof -ti TCP:3460"
local PROCESS_LIST = "ps -axo pid=,ucomm=,args="
local OWN_GROUPS = "ps -o pgid= -p SELF\nps -o pgid= -p PARENT\n"
local PYTHON_RUN = "python <-m> <mlx_lm> <server> <--model> <%s> <--port> <3460> <--decode-concurrency> <1>"
	.. " <--prompt-concurrency> <1>\nenv 1|1|1|1|/opt/homebrew/bin:/usr/local/bin\nenv leads its own group\n"





-- ===============================
-- ===============================
-- ======= 1/ Clean Launch =======
-- ===============================
-- ===============================

helpers.describe("MLX launcher on a clean machine", function()
	helpers.it("serves the local snapshot and mirrors its output until it exits", function()
		Launcher.launch({ python = "echo 'hello  world'; echo 'back\\slash' >&2; /bin/sleep 0.2; printf '  padded\\n'; exit 5" },
			function(root, run)
				local lines = "12:34:56 [MLX-SERVER] hello  world\n12:34:56 [MLX-SERVER] back\\slash\n"
					.. "12:34:56 [MLX-SERVER]   padded\n"
				helpers.assert_eq(run.output, Launcher.HEAD .. Launcher.FRESH_START .. lines)
				helpers.assert_eq(run.status, 5)
				local parent, child = Launcher.split_calls(run.calls)
				helpers.assert_eq(parent, PROCESS_LIST .. "\nsleep 3\n" .. PORT_QUERY .. "\n" .. OWN_GROUPS
					.. "ps -o pgid= -p PYTHON\ndate +%H:%M:%S\ndate +%H:%M:%S\ndate +%H:%M:%S\nkill -0 PYTHON\n")
				helpers.assert_eq(child, (PYTHON_RUN:format("ROOT" .. Launcher.SNAPSHOTS .. "abc123")))
				helpers.assert_eq(Shell.read(root .. "/today.log"), lines)
				helpers.assert_eq(Shell.read(root .. "/active 'model'.txt"), root .. Launcher.SNAPSHOTS .. "abc123\n")
				helpers.assert_eq(Shell.read(root .. Launcher.SNAPSHOTS .. "../refs/main"), "abc123\n")
				helpers.assert_eq(Launcher.leftovers(root), "mlx_server.pgid mlx_server.pid ")
				helpers.assert_eq(Shell.read(root .. "/tmp/mlx_server.pgid"), "800\n")
				helpers.assert_true(Shell.read(root .. "/tmp/mlx_server.pid"):match("^%d+\n$") ~= nil)
			end)
	end)

	helpers.it("reports a clean exit as status 0", function()
		Launcher.launch({ python = "exit 0" }, function(_, run) helpers.assert_eq(run.status, 0) end)
	end)

	helpers.it("picks the newest snapshot and keeps an existing revision", function()
		Launcher.launch({ python = "exit 0", prepare = function(root)
			local base = Shell.quote(root .. Launcher.SNAPSHOTS)
			Shell.shell("/bin/mkdir -p " .. base .. "aaa " .. base .. "zzz " .. base .. "../refs"
				.. " && echo kept > " .. base .. "../refs/main"
				.. " && /usr/bin/touch -t 202001010000 " .. base .. "aaa " .. base .. "zzz")
		end }, function(root, run)
			helpers.assert_eq(run.output, Launcher.HEAD .. Launcher.PORT_FREE .. Launcher.LOCAL_SNAPSHOT .. Launcher.STARTED)
			helpers.assert_eq(Shell.read(root .. Launcher.SNAPSHOTS .. "../refs/main"), "kept\n")
		end)
	end)

	helpers.it("falls back to the repository name without a snapshot", function()
		Launcher.launch({ python = "exit 0", no_snapshot = true }, function(root, run)
			helpers.assert_eq(run.output, Launcher.HEAD .. Launcher.PORT_FREE
				.. "[MLX] No local snapshot found for Org/Model-A — falling back to repo id.\n" .. Launcher.STARTED)
			local _, child = Launcher.split_calls(run.calls)
			helpers.assert_eq(child, (PYTHON_RUN:format("Org/Model-A")))
			helpers.assert_eq(Shell.read(root .. "/active 'model'.txt"), "Org/Model-A\n")
		end)
	end)

	helpers.it("stops at once without its own Python", function()
		Launcher.launch({}, function(root, run)
			helpers.assert_eq(run.output, "[MLX] ❌ venv introuvable : ROOT/bin/my python\n")
			helpers.assert_eq(run.status, 1)
			helpers.assert_eq(run.calls, "")
			helpers.assert_eq(Launcher.leftovers(root), "")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 2/ Older Servers =======
-- ================================
-- ================================

--- Runs a launch over a recorded PID and returns what it printed and called
--- before the process sweep.
--- @param recorded string Contents of the PID file.
--- @param answers table
--- @param expected_output string
--- @param expected_calls string
local function over_pid(recorded, answers, expected_output, expected_calls)
	Launcher.launch({ python = "exit 0", answers = answers, prepare = function(root)
		Shell.write(root .. "/tmp/mlx_server.pid", recorded)
	end }, function(root, run)
		helpers.assert_eq(run.output, Launcher.HEAD .. expected_output .. Launcher.FRESH_START)
		local parent = Launcher.split_calls(run.calls)
		local sweep = assert(parent:find(PROCESS_LIST, 1, true))
		helpers.assert_eq(parent:sub(1, sweep - 1), expected_calls)
		helpers.assert_true(Shell.read(root .. "/tmp/mlx_server.pid") ~= recorded)
	end)
end
local LOOKUP = "kill -0 910\nps -o ucomm= -p 910\nps -o args= -p 910\n"
local ALIVE = "!return 0"

helpers.describe("MLX launcher cleanup of older servers", function()
	helpers.it("kills the recorded server once it is proved to be ours", function()
		over_pid(" 910 \n", { ["alive 910"] = ALIVE, ["ps -o ucomm= -p 910"] = " Python3.12 ",
			["ps -o args= -p 910"] = "/venv/python -m mlx_lm server" },
			"[MLX] Killing previous server PID 910 (verified python+mlx_lm)…\n", LOOKUP .. "kill -9 910\n")
	end)

	helpers.it("spares a recorded number that now belongs to another program", function()
		for _, case in ipairs({ { "Hammerspoon", "mlx_lm" }, { "python3", "python3 other.py" } }) do
			over_pid("910\n", { ["alive 910"] = ALIVE, ["ps -o ucomm= -p 910"] = case[1],
				["ps -o args= -p 910"] = case[2] },
				"[MLX] ⚠️  PID 910 is alive but not a python+mlx_lm process (comm='" .. case[1]
					.. "') — refusing to kill (PID was recycled, likely Hammerspoon).\n", LOOKUP)
		end
	end)

	helpers.it("forgets a recorded process that is gone", function()
		over_pid("910\n", {}, "[MLX] PID file stale (PID 910 not running).\n", "kill -0 910\n")
		over_pid("\n", { ["alive "] = ALIVE }, "[MLX] PID file stale (PID  not running).\n", "")
	end)

	helpers.it("goes on when the recorded server cannot be killed", function()
		Launcher.launch({ python = "exit 0", env = "KILL_STATUS=1", answers = { ["alive 910"] = ALIVE,
			["ps -o ucomm= -p 910"] = "python3", ["ps -o args= -p 910"] = "mlx_lm" }, prepare = function(root)
			Shell.write(root .. "/tmp/mlx_server.pid", "910\n")
		end }, function(_, run) helpers.assert_eq(run.status, 0) end)
	end)

	helpers.it("drops a recorded process group without signalling it", function()
		Launcher.launch({ python = "exit 0", answers = { ["ps -o pgid= -p PYTHON"] = "!return 1" }, prepare = function(root)
			Shell.write(root .. "/tmp/mlx_server.pgid", " 555 \n")
		end }, function(root, run)
			helpers.assert_eq(run.output:sub(#Launcher.HEAD + 1, run.output:find("macOS.\n", 1, true) + 6),
				"[MLX] Skipping PGID-kill of 555 — PID-based kill is safer on macOS.\n")
			helpers.assert_true(run.calls:find("555", 1, true) == nil, run.calls)
			helpers.assert_nil(Shell.read(root .. "/tmp/mlx_server.pgid"))
		end)
	end)

	helpers.it("sweeps every python that serves mlx_lm, and nothing else", function()
		Launcher.launch({ python = "exit 0", answers = { [PROCESS_LIST] = "11 python3.12 /v/python -m mlx_lm server\n"
			.. "12 Python Python -m mlx_lm.server\n13 bash /bin/bash -c python -m mlx_lm\n"
			.. "14 python3 other.py\n15 ruby mlx_lm" } }, function(_, run)
			helpers.assert_eq(run.output, Launcher.HEAD
				.. "[MLX] mlx_lm process(es) still alive (PIDs: 11\n12) — killing…\n"
				.. Launcher.FRESH_START)
			helpers.assert_eq(run.calls:sub(1, #PROCESS_LIST + 34),
				PROCESS_LIST .. "\nxargs kill -9 11 12\nsleep 1\nsleep")
		end)
	end)

	helpers.it("frees the port before it starts", function()
		Launcher.launch({ python = "exit 0", answers = { [PORT_QUERY] = { "21\n22", "23", "!return 1" } } }, function(_, run)
			helpers.assert_eq(run.output, Launcher.HEAD
				.. "[MLX] Port 3460 still occupied attempt 1 (PIDs: 21\n22) — killing…\n"
				.. "[MLX] Port 3460 still occupied attempt 2 (PIDs: 23) — killing…\n"
				.. Launcher.FRESH_START)
			local parent = Launcher.split_calls(run.calls)
			helpers.assert_eq(parent:sub(1, parent:find(OWN_GROUPS, 1, true) - 1), PROCESS_LIST .. "\nsleep 3\n"
				.. PORT_QUERY .. "\nxargs kill -9 21 22\nsleep 0.5\n" .. PORT_QUERY .. "\nxargs kill -9 23\nsleep 0.5\n"
				.. PORT_QUERY .. "\n")
		end)
	end)
end)

helpers.describe("MLX launcher cleanup of older servers (2)", function()
	helpers.it("gives up on a port that ten kills did not free", function()
		Launcher.launch({ python = "exit 0", answers = { [PORT_QUERY] = "21" }, env = "LSOF_ATTEMPTS=7",
			prepare = function(root)
				Shell.write(root .. "/tmp/mlx_server.pid", "910\n")
				Shell.write(root .. "/tmp/mlx_server.pgid", "555\n")
			end }, function(root, run)
			local expected = Launcher.HEAD .. "[MLX] Skipping PGID-kill of 555 — PID-based kill is safer on macOS.\n"
				.. "[MLX] PID file stale (PID 910 not running).\n"
			local calls = "kill -0 910\n" .. PROCESS_LIST .. "\nsleep 3\n"
			for attempt = 1, 10 do
				expected = expected .. "[MLX] Port 3460 still occupied attempt " .. attempt .. " (PIDs: 21) — killing…\n"
				calls = calls .. PORT_QUERY .. "\nxargs kill -9 21\n" .. (attempt < 10 and "sleep 0.5\n" or "")
			end
			helpers.assert_eq(run.output, expected .. "[MLX] ❌ Port 3460 still occupied after 10 attempts — giving up.\n")
			helpers.assert_eq(run.calls, calls)
			helpers.assert_eq(run.status, 1)
			helpers.assert_eq(Launcher.leftovers(root), "")
		end)
	end)
end)
