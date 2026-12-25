--- tap_hold/ui/user_file.lua

--- ==============================================================================
--- MODULE: Tap-Hold File Reader (Linux windows)
--- DESCRIPTION:
--- Reads the user's tap_hold.toml for the windows that edit it, and the shared
--- files they show.
--- ==============================================================================

local M = {}

--- The file as it is now, empty when there is none.
--- @return table document
function M.read()
	local path = require("tap_hold.engine.manager").user_path()
	local text, status = require("core.text.engine.toml_codec.writer").read_classified(path)
	if status == "absent" then return {} end
	if status ~= "ok" then error("the tap-hold file cannot be read: " .. tostring(path), 0) end
	return require("core.text.engine.toml_codec").decode(text)
end

--- The text of a file of the shared tree.
--- @param path string Relative to _shared.
--- @return string
function M.read_shared(path)
	return assert(require("core.fs.adapters.file_system").read(require("core.fs.engine.paths").shared(path)), path)
end

return M
