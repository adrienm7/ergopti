--- tests/unit/updater/engine/vectors/test_last_check_vectors.lua

--- ==============================================================================
--- MODULE: About Last-Check Row (Linux)
--- DESCRIPTION:
--- Replays the shared vectors of the About row that says when the automatic
--- update check last ran, and of the release named on the version row.
--- ==============================================================================

local helpers = require("tests.helpers")

require("tests.lua.updater.last_check_contract")(helpers, function(relative)
	local file = assert(io.open(require("core.fs.engine.paths").shared(relative), "rb"))
	local raw = file:read("*a")
	file:close()
	return (assert(require("core.text.engine.json").decode(raw)))
end)
