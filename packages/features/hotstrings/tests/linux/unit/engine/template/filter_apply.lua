--- tests/unit/hotstrings/engine/template/filter_apply.lua

--- ==============================================================================
--- MODULE: Template Filter Application (test helper)
--- DESCRIPTION:
--- One filter node applied to a text through the shipped registry, shared by the
--- filter tests.
--- ==============================================================================

local Filters = require("hotstrings.engine.template.filters")

local M = {}

M.engine = require("hotstrings.engine.template.entry")
	.load_engine(require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"), require("core.fs.engine.file_head").read)

--- Applies one filter node to a text.
--- @param name string Filter name.
--- @param value string Input text.
--- @param node table|nil Extra fields of the filter node.
--- @return any
function M.apply(name, value, node)
	local filter = { name = name }
	for key, field in pairs(node or {}) do filter[key] = field end
	return Filters.apply(M.engine.registry, filter, value, { lang = "en" })
end

return M
