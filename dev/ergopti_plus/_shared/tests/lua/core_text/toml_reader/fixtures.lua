--- _shared/tests/lua/core_text/toml_reader/fixtures.lua

--- ==============================================================================
--- MODULE: TOML Reader Contract Fixtures
--- DESCRIPTION:
--- The checks every contract of the hotstring reader makes of a whole document:
--- accepted as a whole, or refused without a partial result.
--- ==============================================================================

local M = {}

--- Builds the document of a refused or empty source.
--- @return table document
function M.empty_document()
	return {
		meta = { description = "", sections = {}, sections_order = {}, section_delays = {} },
		sections_order = {}, source_entries = {}, sections = {},
	}
end

--- Builds the two verdicts on a source, bound to one driver's helpers.
--- @param helpers table The driver's test helpers.
--- @return function accepted (text, label) -> the committed document.
--- @return function assert_refused (text) checks that nothing of it is kept.
function M.verdicts(helpers)
	local Reader = require("core.text.engine.toml_codec.reader")

	--- Reads an accepted document.
	--- @param text string
	--- @param label string|nil
	--- @return table document
	local function accepted(text, label)
		local document, committed = Reader.parse_text(text)
		helpers.assert_eq(committed, true, "accepted: " .. (label or text))
		return document
	end

	--- Checks that a source is refused as a whole.
	--- @param text any
	local function assert_refused(text)
		local document, committed = Reader.parse_text(text)
		helpers.assert_eq(committed, false, "refused: " .. tostring(text))
		helpers.assert_eq(document, M.empty_document(), "a refusal gives no partial document: " .. tostring(text))
	end

	return accepted, assert_refused
end

return M
