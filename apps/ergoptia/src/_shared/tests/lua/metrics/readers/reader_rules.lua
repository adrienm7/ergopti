--- _shared/tests/lua/metrics/readers/reader_rules.lua

--- ==============================================================================
--- MODULE: Statistics Reader Rules
--- DESCRIPTION:
--- Registers the contracts of the application categories, media keys, Studio
--- n-grams, system events, slow segments and views, the same for both Lua
--- drivers.
--- ==============================================================================

local M = {}

--- The shipped catalogue of the media keys.
local function catalogue()
	local path = require("core.fs.engine.paths").shared("layouts/data/keycodes/metrics_media_keys.json")
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return require("core.text.engine.json").decode(text)
end

--- Registers every contract.
--- @param helpers table Test helpers of the driver suite.
function M.register(helpers)
	require("tests.lua.metrics.readers.category_store_contract").register(helpers)
	require("tests.lua.metrics.readers.media_rules_contract").register(helpers, { catalogue = catalogue })
	require("tests.lua.metrics.readers.media_sql_contract").register(helpers)
	require("tests.lua.metrics.readers.perf_rules_contract").register(helpers)
	require("tests.lua.metrics.readers.studio_rules_contract").register(helpers)
	require("tests.lua.metrics.readers.system_events_contract").register(helpers)
	require("tests.lua.metrics.readers.view_rules_contract").register(helpers)
end

return M
