--- tests/support/ai/bootstrap_unit_fixture.lua

--- ==============================================================================
--- MODULE: Bootstrap Unit Fixture
--- DESCRIPTION:
--- Shared prelude of the AI bootstrap and local-server unit tests: a logger
--- that keeps each record, and a scope that installs injected modules, loads
--- one module under test against them, and restores every cache entry and the
--- `hs` global afterwards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.ai.agt_log_fixture")

local M = {}

--- Returns the texts recorded at one level.
--- @param records table Records of the recording logger.
--- @param level string Level name.
--- @return string[] texts
function M.texts(records, level)
	local texts = {}
	for _, record in ipairs(records) do
		if record.level == level then texts[#texts + 1] = record.text end
	end
	return texts
end

--- Loads one module against injected dependencies for the length of a callback.
--- @param module_name string Module under test.
--- @param injected table Module name to replacement; `false` only clears the cache entry.
--- @param callback function fn(module, records).
function M.with_module(module_name, injected, callback)
	local names = { module_name, "core.logger.engine.logger" }
	for name in pairs(injected) do
		if name ~= "core.logger.engine.logger" then names[#names + 1] = name end
	end
	helpers.with_stub_scope(names, function()
		local logger, records = Log.new()
		package.loaded["core.logger.engine.logger"] = logger
		for name, replacement in pairs(injected) do
			package.loaded[name] = replacement or nil
		end
		callback(require(module_name), records)
	end)
end

return M
