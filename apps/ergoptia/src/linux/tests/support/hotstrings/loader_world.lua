--- tests/support/hotstrings/loader_world.lua

--- ==============================================================================
--- MODULE: Hotstring Loader World (Linux suite)
--- DESCRIPTION:
--- Loads a fresh catalogue loader over scripted parsed documents, so a test
--- states exactly what a source parsed to (or that it did not commit), and
--- records what the loader said.
--- ==============================================================================

local Seams = require("tests.support.hotstrings.seams")

local M = {}

local READER = "core.text.engine.toml.reader"
local LOADER = "hotstrings.engine.loader"

--- A parsed document holding `sections`, in the order named.
--- @param order table Section names.
--- @param sections table name -> array of entries.
--- @param meta table|nil The document's [_meta].
--- @return table document
function M.document(order, sections, meta)
	local data = { meta = meta or {}, sections_order = order, sections = {} }
	for name, entries in pairs(sections) do data.sections[name] = { entries = entries } end
	return data
end

--- A one-section document named « probe ».
--- @param ... table The entries.
--- @return table document
function M.probe(...)
	return M.document({ "probe" }, { probe = { ... } })
end

--- Runs `body` with a fresh loader whose reader answers from `documents`. A path
--- with no document, or one set to false, did not commit.
--- @param documents table path -> document, mutable by the body.
--- @param body function body(loader, run): run(action) returns the lines logged.
--- @param on_parse function|nil Called at each parse, before it answers.
function M.run(documents, body, on_parse)
	local real = require(READER)
	local reader = setmetatable({ parse = function(path)
		if on_parse then on_parse(path) end
		local document = documents[path]
		return document or {}, document ~= nil and document ~= false
	end }, { __index = real })
	local previous = package.loaded[LOADER]
	local ok, problem = pcall(Seams.with_modules, { [READER] = reader }, function()
		package.loaded[LOADER] = nil
		body(require(LOADER), Seams.logs)
	end)
	package.loaded[LOADER] = previous
	if not ok then error(problem, 0) end
end

--- The mapping of one trigger.
--- @param catalogue table
--- @param trigger string
--- @return table|nil mapping
function M.mapping(catalogue, trigger)
	for _, mapping in ipairs(catalogue.mappings) do
		if mapping.trigger == trigger then return mapping end
	end
	return nil
end

return M
