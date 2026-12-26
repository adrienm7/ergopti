--- tests/unit/ai/ui/menu/models/mutation_mlx_server/test_shell_listener.lua

--- ==============================================================================
--- MODULE: MLX Listener Shell Proof
--- DESCRIPTION:
--- Runs the two listener commands of the MLX server lifecycle in a real shell:
--- the synchronous proof that a port is free, and the hard kill of a quit. The
--- fake lsof answers as Apple's 4.91 does, so each verdict is one it really gives.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")
local Shell = require("tests.support.ai.models_mutation.server.mlx_server_shell")

local QUERY = "lsof -nP -tiTCP:3460 -sTCP:LISTEN"

--- Captures the synchronous proof command of a detached stop.
--- @return string command
local function proof_command()
	local command
	F.run(function(world)
		helpers.assert_eq(world.obj.stop_server_if_needed(), true)
		command = world.commands[1]
	end)
	return command
end

--- Declares one case that runs the proof under one lsof behaviour.
--- @param name string
--- @param answers table|nil Successive lsof behaviours.
--- @param expected table { status, calls = ordered program calls }
--- @param options table|nil
local function proves(name, answers, expected, options)
	helpers.it(name, function()
		helpers.assert_true(Shell.POSIX, "this suite runs shell commands and needs a POSIX host")
		local root = Shell.new_root()
		local ok, err = xpcall(function()
			options = options or {}
			options.answers = { [QUERY] = answers }
			local run = Shell.run(root, proof_command(), options)
			helpers.assert_eq(run.calls, table.concat(expected.calls, "\n") .. (expected.calls[1] and "\n" or ""))
			helpers.assert_eq(run.status, expected.status)
			helpers.assert_eq(run.output, "")
			helpers.assert_eq(Shell.shell("/bin/ls -A " .. Shell.quote(root .. "/tmp")), "",
				"the proof leaves no file behind")
		end, debug.traceback)
		Shell.dispose(root)
		if not ok then error(err, 0) end
	end)
end

local ABSENT = "!return 1"





-- ================================
-- ================================
-- ======= 1/ Absence Proof =======
-- ================================
-- ================================

helpers.describe("MLX listener absence proof", function()
	proves("accepts Apple's silent status 1 as an absent listener", { ABSENT },
		{ status = 0, calls = { QUERY, QUERY } })

	proves("kills every listener, then proves the port free",
		{ "!printf '11\\n12\\n'", ABSENT },
		{ status = 0, calls = { QUERY, "kill -9 11 12", QUERY } })

	proves("refuses when a listener survives the kill", { "11", "11" },
		{ status = 1, calls = { QUERY, "kill -9 11", QUERY } })

	proves("refuses when the kill is refused", { "11", ABSENT },
		{ status = 1, calls = { QUERY, "kill -9 11" } }, { env = "KILL_STATUS=1" })

	proves("refuses a silent failure that is not status 1", { "!return 3" },
		{ status = 1, calls = { QUERY } })

	proves("refuses a failure status that still printed a listener", { "!echo 11; return 1" },
		{ status = 1, calls = { QUERY } })

	proves("refuses a query that wrote a diagnostic, whatever its status",
		{ "!echo 'lsof: unknown option' >&2; return 0" }, { status = 1, calls = { QUERY } })

	proves("refuses a second query that wrote a diagnostic",
		{ "11", "!echo 'lsof: failed' >&2; return 1" }, { status = 1, calls = { QUERY, "kill -9 11", QUERY } })

	proves("refuses when lsof is not installed", { ABSENT },
		{ status = 1, calls = {} }, { no_lsof = true })

	proves("accepts a silent success as an absent listener", { "!return 0" },
		{ status = 0, calls = { QUERY, QUERY } })

	helpers.it("refuses when its diagnostic file is lost between the queries", function()
		helpers.assert_true(Shell.POSIX, "this suite runs shell commands and needs a POSIX host")
		local root = Shell.new_root()
		local ok, err = xpcall(function()
			local run = Shell.run(root, proof_command(), { answers = {
				[QUERY] = { "!/bin/rm -rf \"$ROOT/tmp\"; return 1", ABSENT } } })
			helpers.assert_eq(run.status, 1)
			helpers.assert_eq(run.calls, QUERY .. "\n")
		end, debug.traceback)
		Shell.dispose(root)
		if not ok then error(err, 0) end
	end)

	for _, signal in ipairs({ "TERM", "INT", "HUP" }) do
		proves("still reaches a verdict and cleans up through a " .. signal,
			{ ABSENT, "!builtin kill -" .. signal .. " $$; return 1" }, { status = 0, calls = { QUERY, QUERY } })
	end

	helpers.it("refuses when its diagnostic file cannot be created", function()
		helpers.assert_true(Shell.POSIX, "this suite runs shell commands and needs a POSIX host")
		local root = Shell.new_root()
		local ok, err = xpcall(function()
			Shell.shell("/bin/rmdir " .. Shell.quote(root .. "/tmp"))
			local run = Shell.run(root, proof_command(), { answers = { [QUERY] = ABSENT } })
			helpers.assert_eq(run.status, 1)
			helpers.assert_eq(run.calls, "")
			helpers.assert_true(run.output:find("^[^\n]+\n$") ~= nil, "only mktemp speaks: " .. run.output)
		end, debug.traceback)
		Shell.dispose(root)
		if not ok then error(err, 0) end
	end)
end)





-- ============================
-- ============================
-- ======= 2/ Quit Kill =======
-- ============================
-- ============================

helpers.describe("MLX listener quit kill", function()
	helpers.it("sends each listener of the port to one hard kill", function()
		helpers.assert_true(Shell.POSIX, "this suite runs shell commands and needs a POSIX host")
		local spawned
		F.run(function(world)
			F.launch_ready(world, "Model-A")
			world.obj.stop_server_if_needed(nil, { kind = "shutdown" })
			world.servers[1].complete(15)
			spawned = world.spawns[1]
		end)
		local root = Shell.new_root()
		local ok, err = xpcall(function()
			local run = Shell.run(root, spawned.args[2], { answers = { [QUERY] = "!printf '11\\n12\\n'" } })
			helpers.assert_eq(run.calls, QUERY .. "\nxargs kill -9 11 12\n")
			helpers.assert_eq(run.output, "")
		end, debug.traceback)
		Shell.dispose(root)
		if not ok then error(err, 0) end
	end)
end)
