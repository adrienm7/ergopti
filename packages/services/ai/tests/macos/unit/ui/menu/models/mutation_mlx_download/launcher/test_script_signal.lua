--- tests/unit/ai/ui/menu/models/mutation_mlx_download/launcher/test_script_signal.lua

--- ==============================================================================
--- MODULE: MLX Download Signal Command
--- DESCRIPTION:
--- Runs the identity-checked signal command with fake kill and ps: only a process
--- that still runs the exact script receives a signal.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local scratch = require("tests.support.ai.models_mutation.downloads.mlx_download_scratch")
local quote = require("core.text.engine.utils_core").shell_quote
local run = world_support.run
local eq = helpers.assert_eq
local read = scratch.read
local write = scratch.write
local shell = scratch.shell
local in_scratch = scratch.in_scratch
local ARGS = "/venv/bin/python3 -u /tmp/hs_mlx_dl_4321.py"

--- Runs one captured signal command with fake kill and ps.
--- @param command string Command the driver built.
--- @param root string Scratch folder.
--- @param facts table { alive = 0-2 successful probes, comm, args, refuse = boolean }.
--- @return number code
--- @return string signals Signals sent.
local function signal(command, root, facts)
	local prelude = "echo 0 > " .. quote(root .. "/probes") .. "\n"
		.. "kill() {\n"
		.. "	if [ \"$1\" = -0 ]; then\n"
		.. "		n=$(/bin/cat " .. quote(root .. "/probes") .. "); echo $((n + 1)) > " .. quote(root .. "/probes") .. "\n"
		.. "		[ \"$n\" -lt " .. facts.alive .. " ] && return 0\n"
		.. "		echo gone >&2; return 1\n"
		.. "	fi\n"
		.. "	echo \"$*\" >> " .. quote(root .. "/signals") .. "\n"
		.. (facts.refuse and "	echo refused >&2; return 1\n" or "")
		.. "}\n"
	write(root .. "/ps", "#!/bin/sh\necho \"$*\" >> " .. quote(root .. "/ps_calls") .. "\necho noise >&2\n"
		.. "[ \"$2\" = comm= ] && printf '%s' " .. quote(facts.comm) .. "\n"
		.. "[ \"$2\" = args= ] && printf '%s' " .. quote(facts.args) .. "\nexit 0\n")
	shell("/bin/chmod +x " .. quote(root .. "/ps"))
	-- The fake answers a rewritten copy: the driver's own command stays absolute.
	local rewritten = command:gsub("/bin/ps", function() return root .. "/ps" end)
	write(root .. "/signal.sh", prelude .. rewritten .. "\n")
	os.remove(root .. "/signals")
	os.remove(root .. "/ps_calls")
	local code = shell("/bin/sh " .. quote(root .. "/signal.sh") .. " > " .. quote(root .. "/noise") .. " 2>&1")
	eq(read(root .. "/noise"), "", "the probe stays silent")
	return code, read(root .. "/signals") or ""
end

--- Captures the signal command a canceled download issues.
--- @return string command
local function signal_command()
	local command
	run({}, function(world)
		world.downloading()
		world.window.on_cancel()
		for _, candidate in ipairs(world.commands) do
			if candidate:find("^MLX_EXPECTED_SCRIPT") then command = candidate end
		end
	end)
	helpers.assert_type(command, "string", "a canceled download signals its process")
	return command
end





-- ==================================
-- ==================================
-- ======= 1/ Signal Identity =======
-- ==================================
-- ==================================

helpers.describe("MLX download signal command", function()
	helpers.it("signals the process that still runs the exact script", function()
		in_scratch(function(root)
			for _, comm in ipairs({ "/venv/bin/python3", "/Frameworks/PYTHON/x" }) do
				local code, signals = signal(signal_command(), root, { alive = 1, comm = comm, args = ARGS })
				eq(code, 0)
				eq(signals, "-TERM -- 4242\n")
				eq(read(root .. "/ps_calls"), "-o comm= -p 4242\n-o args= -p 4242\n")
			end
		end)
	end)

	helpers.it("tells a gone, a foreign, an unreadable and a refusing process apart", function()
		in_scratch(function(root)
			local command = signal_command()
			local cases = {
				{ 72, { alive = 0, comm = "python3", args = ARGS } },
				{ 72, { alive = 1, comm = "", args = ARGS } },
				{ 74, { alive = 2, comm = "", args = ARGS } },
				{ 74, { alive = 2, comm = "python3", args = "" } },
				{ 73, { alive = 2, comm = "bash", args = ARGS } },
				{ 73, { alive = 2, comm = "python3", args = "python3 -u /tmp/hs_mlx_dl_4321xpy" } },
			}
			for index, case in ipairs(cases) do
				local code, signals = signal(command, root, case[2])
				eq(code, case[1], "case " .. index)
				eq(signals, "", "case " .. index .. " receives no signal")
			end
			local code, signals = signal(command, root, { alive = 1, comm = "python3", args = ARGS, refuse = true })
			eq(code, 75)
			eq(signals, "-TERM -- 4242\n")
		end)
	end)
end)
