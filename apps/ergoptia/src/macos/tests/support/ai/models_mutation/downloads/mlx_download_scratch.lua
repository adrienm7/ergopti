--- tests/support/ai/models_mutation/downloads/mlx_download_scratch.lua

--- ==============================================================================
--- MODULE: MLX Download Scratch Folder
--- DESCRIPTION:
--- Runs the scripts a download writes: a scratch folder with its own home, and
--- the generated files moved into it so no two runs share a path below /tmp.
--- ==============================================================================

local helpers = require("tests.helpers")
local World   = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local quote   = require("core.text.engine.utils_core").shell_quote

local M = {}

--- Reads one file, or returns nil when it is absent.
--- @param path string
--- @return string|nil content
function M.read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local content = handle:read("*a")
	handle:close()
	return content
end

--- Writes one file.
--- @param path string
--- @param content string
function M.write(path, content)
	local handle = assert(io.open(path, "wb"))
	handle:write(content)
	handle:close()
end

--- Runs one shell command in a clean environment.
--- @param command string
--- @return number code Exit code.
function M.shell(command)
	local _, _, code = os.execute(command)
	return code
end

--- Runs a check in its own scratch folder, removed afterwards.
--- @param check function Receives the folder path.
function M.in_scratch(check)
	local root = os.tmpname()
	os.remove(root)
	helpers.assert_eq(M.shell("/bin/mkdir -p " .. quote(root .. "/home")), 0)
	local ok, detail = pcall(check, root)
	M.shell("/bin/rm -rf " .. quote(root))
	if not ok then error(detail, 0) end
end

--- Returns the scripts one download writes, moved from /tmp to a scratch folder.
--- @param plan table World plan.
--- @param root string Scratch folder.
--- @param prepare function|nil Receives the world before the download.
--- @return string launcher Bash launcher path.
--- @return string downloader Python downloader path.
function M.generate(plan, root, prepare)
	local launcher, downloader
	World.run(plan, function(world)
		if prepare then prepare(world) end
		helpers.assert_eq(world.pull(), true)
		launcher = world.files[World.SH]
		downloader = world.files[World.PY]
	end)
	local function moved(text)
		return (text:gsub("/tmp/hs_mlx_dl_4321", function() return root .. "/download" end))
	end
	M.write(root .. "/download.sh", moved(launcher))
	M.write(root .. "/download.py", moved(downloader))
	return root .. "/download.sh", root .. "/download.py"
end

return M
