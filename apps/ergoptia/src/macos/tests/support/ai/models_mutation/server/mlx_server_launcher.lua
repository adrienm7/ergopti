--- tests/support/ai/models_mutation/server/mlx_server_launcher.lua

--- ==============================================================================
--- MODULE: MLX Server Launcher Runs
--- DESCRIPTION:
--- Emits the bash launcher of the MLX server lifecycle for one model and runs it
--- in a sandbox. Holds the text every successful launch prints, so each test
--- spells only what its own case adds.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.ai.models_mutation.server.mlx_server_world")
local Shell = require("tests.support.ai.models_mutation.server.mlx_server_shell")

local M = {}

M.SNAPSHOTS = "/home/.cache/huggingface/hub/models--Org--Model-A/snapshots/"

-- What a launch prints: before it looks at older servers, then once the port is
-- free, for the local snapshot, for a missing revision, and once Python runs.
M.HEAD = "[MLX] Python utilisé: ROOT/bin/my python\n"
M.PORT_FREE = "[MLX] Port 3460 free — starting server.\n"
M.LOCAL_SNAPSHOT = "[MLX] Using local snapshot path: ROOT" .. M.SNAPSHOTS .. "abc123\n"
M.WROTE_REFS = "[MLX] Wrote refs/main = abc123 (was missing — required by HF offline mode).\n"
M.STARTED = "[MLX] Server started with PID PYTHON PGID 800.\n"
	.. "[MLX] Persisted PGID 800 (isolated from Hammerspoon group 600).\n"
M.FRESH_START = M.PORT_FREE .. M.LOCAL_SNAPSHOT .. M.WROTE_REFS .. M.STARTED

--- Runs one launch in a sandbox and hands its result to the assertions.
--- @param options table Shell options plus { prepare, log_name }.
--- @param assertions function Receives root, run.
function M.launch(options, assertions)
	helpers.assert_true(Shell.POSIX, "this suite runs the bash launcher and needs a POSIX host")
	local root = Shell.new_root()
	local ok, err = xpcall(function()
		if options.no_snapshot ~= true then
			Shell.shell("/bin/mkdir -p " .. Shell.quote(root .. M.SNAPSHOTS .. "abc123"))
		end
		if options.prepare then options.prepare(root) end
		local script
		F.run(function(world)
			script = F.launch(world, "Model-A").args[2]
		end, function(world)
			world.log_file = root .. "/" .. (options.log_name or "today.log")
			world.model_file = root .. "/active 'model'.txt"
			world.python = root .. "/bin/my python"
		end)
		assertions(root, Shell.run(root, script, options))
	end, debug.traceback)
	Shell.dispose(root)
	if not ok then error(err, 0) end
end

--- Sorts the concurrent child lines out of a call log.
--- @param calls string
--- @return string parent
--- @return string child
function M.split_calls(calls)
	local parent, child = {}, {}
	for line in calls:gmatch("[^\n]+") do
		local list = (line:find("^python ") or line:find("^env ")) and child or parent
		list[#list + 1] = line .. "\n"
	end
	return table.concat(parent), table.concat(child)
end

--- Lists what a sandbox keeps in its temporary folder.
--- @param root string
--- @return string
function M.leftovers(root)
	return (Shell.shell("/bin/ls -A " .. Shell.quote(root .. "/tmp")):gsub("\n", " "))
end

return M
