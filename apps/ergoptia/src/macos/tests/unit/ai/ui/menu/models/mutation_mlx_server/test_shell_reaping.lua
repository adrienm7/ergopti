--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_shell_reaping.lua

--- ==============================================================================
--- MODULE: MLX Launcher Child Reaping
--- DESCRIPTION:
--- Interrupts the bash launcher around the birth of its Python child. Asserts the
--- signals it sends, their order, the files it removes and its exit status.
--- ==============================================================================

local helpers = require("tests.helpers")
local Launcher = require("tests.support.ai.models_mutation.server.mlx_server_launcher")





-- ================================
-- ================================
-- ======= 1/ Child Reaping =======
-- ================================
-- ================================

-- The child waits until the wrapper mirrors its output, signals it, then keeps
-- running: only the wrapper's handler can end it before the test does.
local function interrupted_by(signal)
	return "echo up; for try in {1..500}; do [ -s \"$ROOT/today.log\" ] && break; /bin/sleep 0.02; done; "
		.. "builtin kill -" .. signal .. " $PPID; exec /bin/sleep 5"
end
local UP = "12:34:56 [MLX-SERVER] up\n"

helpers.describe("MLX launcher ownership of its Python child", function()
	helpers.it("does not record a group the child shares with Hammerspoon or the shell", function()
		for _, group in ipairs({ "700", "600", "" }) do
			-- The answer also leaves a group file behind, as a launch racing this one would.
			local answer = "!echo 900 > \"$ROOT/tmp/mlx_server.pgid\"; printf '%s\\n' '" .. group .. "'"
			Launcher.launch({ python = "exit 0", answers = { ["ps -o pgid= -p PYTHON"] = answer } }, function(root, run)
				helpers.assert_true(run.output:find("[MLX] ⚠️  set -m did not isolate python (MLX_PGID=" .. group
					.. ", own=700, parent=600) — NOT persisting PGID. Will rely on PID-only kill on next switch.\n",
					1, true) ~= nil, run.output)
				helpers.assert_true(run.output:find("Persisted", 1, true) == nil)
				helpers.assert_eq(Launcher.leftovers(root), "mlx_server.pid ")
			end)
		end
	end)

	for _, signal in ipairs({ "TERM", "INT", "HUP" }) do
		helpers.it("reaps the child group and reports 15 on " .. signal, function()
			Launcher.launch({ python = interrupted_by(signal), answers = { ["alive -800"] = "!return 1" } }, function(root, run)
				helpers.assert_eq(run.status, 15)
				local parent = Launcher.split_calls(run.calls)
				helpers.assert_eq(parent:sub(parent:find("kill", 1, true), -1),
					"kill -0 PYTHON\nkill -TERM -- -800\nkill -0 -- -800\nkill -0 -- -800\n")
				helpers.assert_eq(Launcher.leftovers(root), "mlx_server.pgid mlx_server.pid ")
				helpers.assert_eq(run.output, Launcher.HEAD .. Launcher.FRESH_START .. UP)
			end)
		end)
	end

	helpers.it("escalates to a hard kill after twenty waits", function()
		Launcher.launch({ python = interrupted_by("TERM"), env = "STUBBORN=1", answers = { ["alive -800"] = "!return 0" } },
			function(_, run)
				local expected = "kill -0 PYTHON\nkill -TERM -- -800\n"
				for _ = 1, 20 do expected = expected .. "kill -0 -- -800\nsleep 0.1\n" end
				expected = expected .. "kill -0 -- -800\nkill -0 -- -800\nkill -KILL -- -800\n"
				local parent = Launcher.split_calls(run.calls)
				helpers.assert_eq(parent:sub(parent:find("kill", 1, true), -1), expected)
				helpers.assert_eq(run.status, 15)
				helpers.assert_true(run.output:find("noise", 1, true) == nil, run.output)
			end)
	end)

	for _, signal in ipairs({ "TERM", "INT", "HUP" }) do
		helpers.it("finishes its reaping through a second " .. signal, function()
			Launcher.launch({ python = interrupted_by("TERM"), env = "STUBBORN=1 WAIT_SIGNAL=" .. signal,
				answers = { ["alive -800"] = "!return 0" } }, function(_, run)
				local parent = Launcher.split_calls(run.calls)
				helpers.assert_eq(parent:sub(-19), "kill -KILL -- -800\n")
				helpers.assert_eq(run.status, 15)
			end)
		end)
	end

	helpers.it("signals the child alone when its group is not isolated", function()
		for _, group in ipairs({ "700", "600", "" }) do
			Launcher.launch({ python = interrupted_by("TERM"), answers = { ["ps -o pgid= -p PYTHON"] = group,
				["alive PYTHON"] = { "!return 0", "!return 1" } } }, function(_, run)
				local parent = Launcher.split_calls(run.calls)
				local at = parent:find("kill -TERM", 1, true)
				helpers.assert_eq(parent:sub(at, at + 20), "kill -TERM -- PYTHON\n")
				helpers.assert_eq(run.status, 15)
			end)
		end
	end)

	for _, signal in ipairs({ "TERM", "INT", "HUP" }) do
		helpers.it("honours a " .. signal .. " that arrived before the child existed", function()
			Launcher.launch({ python = "exec /bin/sleep 5", env = "MLX_PGID=999 MKDIR_SIGNAL=" .. signal }, function(root, run)
				helpers.assert_eq(run.status, 15)
				helpers.assert_eq(run.output, Launcher.HEAD .. Launcher.PORT_FREE .. Launcher.LOCAL_SNAPSHOT .. Launcher.WROTE_REFS)
				local parent = Launcher.split_calls(run.calls)
				helpers.assert_eq(parent:sub(parent:find("kill", 1, true), -1):sub(1, 36),
					"kill -0 PYTHON\nkill -TERM -- PYTHON\n")
				helpers.assert_eq(Launcher.leftovers(root), "")
			end)
		end)
	end
end)
