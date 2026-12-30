--- tap_hold/engine/refused_change.lua

--- ==============================================================================
--- MODULE: Refused Tap-Hold Change (Linux)
--- DESCRIPTION:
--- Takes a change the tap-hold engine refused back out of the file that holds it,
--- so that the file and the engine agree again, as macOS does.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.shim")

local LOG = "tap_hold.engine.refused_change"

--- Puts the former content back, unless another program wrote there since: that
--- text is not ours to undo.
--- @param files table The owner's TOML writer: { publish_if_unchanged, remove_if_unchanged }.
--- @param what string For the logs.
--- @param path string The file the change was saved in.
--- @param published string|nil The text the change wrote.
--- @param before table The source it replaced: { status, content }.
--- @return boolean put_back True when the file is as it was before the change.
function M.put_back(files, what, path, published, before)
	local ours = { status = "ok", content = published }
	local called, done, detail
	if before.status == "absent" then
		called, done, detail = pcall(files.remove_if_unchanged, path, nil, ours)
	else
		called, done, detail = pcall(files.publish_if_unchanged, path, before.content, nil, ours)
	end
	if called and done == true then
		Logger.warn(LOG, "The engine refused tap-hold change '%s': '%s' holds its former content again.", what, path)
		return true
	end
	Logger.error(LOG, "The engine refused tap-hold change '%s', which stays in '%s' for the next start: %s.",
		what, path, tostring(called and detail or done))
	return false
end

return M
