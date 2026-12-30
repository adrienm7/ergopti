--- tests/support/json_documents.lua

--- ==============================================================================
--- MODULE: Decoded JSON Documents
--- DESCRIPTION:
--- Suites reload modules that decode the same shared catalogues for every case.
--- A long document is parsed once per run and each call receives its own copy,
--- so nothing a case does to the decoded value reaches the next one.
--- ==============================================================================

local M = {}

local KEPT_MIN_BYTES = 2048
-- The hs stub is reloaded for each case, and a scope may drop this module too:
-- the documents live in a slot of their own.
local KEPT_MODULE = "tests.support.json_documents.kept"

--- Copies a decoded value; a table met twice stays one table in the copy, as
--- the native decoder hands it back.
--- @param value any
--- @param copies table Copies made so far, by original table.
--- @return any
local function copy_document(value, copies)
	if type(value) ~= "table" then return value end
	if copies[value] then return copies[value] end
	local copy = {}
	copies[value] = copy
	for key, child in pairs(value) do copy[key] = copy_document(child, copies) end
	return copy
end

--- Wraps a parser so that it reads each long document once.
--- @param parse function Receives JSON text, returns its value or nil.
--- @return function decode
function M.keeping(parse)
	package.loaded[KEPT_MODULE] = package.loaded[KEPT_MODULE] or {}
	local kept = package.loaded[KEPT_MODULE]
	return function(text)
		if type(text) ~= "string" or text == "" then return nil end
		if #text < KEPT_MIN_BYTES then return parse(text) end
		if kept[text] == nil then
			local parsed = parse(text)
			if parsed == nil then return nil end
			kept[text] = parsed
		end
		return copy_document(kept[text], {})
	end
end

return M
