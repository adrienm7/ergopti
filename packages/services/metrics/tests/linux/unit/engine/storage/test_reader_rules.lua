--- tests/unit/metrics/engine/storage/test_reader_rules.lua

--- ==============================================================================
--- MODULE: Statistics Reader Rules (Linux)
--- DESCRIPTION:
--- Replays the shared cases of the application categories, media keys, Studio
--- n-grams, system events, slow segments and views.
--- The macOS suite runs the same cases.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Paths = require("core.fs.engine.paths")

--- The shipped catalogue of the media keys.
local function catalogue()
	local handle = assert(io.open(Paths.shared("layouts/data/keycodes/metrics_media_keys.json"), "rb"))
	local text = handle:read("*a")
	handle:close()
	return Json.decode(text)
end

require("tests.lua.metrics.readers.category_store_contract").register(helpers)
require("tests.lua.metrics.readers.media_rules_contract").register(helpers, { catalogue = catalogue })
require("tests.lua.metrics.readers.media_sql_contract").register(helpers)
require("tests.lua.metrics.readers.perf_rules_contract").register(helpers)
require("tests.lua.metrics.readers.studio_rules_contract").register(helpers)
require("tests.lua.metrics.readers.system_events_contract").register(helpers)
require("tests.lua.metrics.readers.view_rules_contract").register(helpers)
