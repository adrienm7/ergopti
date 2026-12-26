--- tests/unit/hotstrings/engine/template/parsing/parsing_world.lua

--- ==============================================================================
--- MODULE: Template Parsing World (test helper)
--- DESCRIPTION:
--- The shipped template engine as a user meets it: compile an entry's output,
--- render it with fixed provider values and read what would be typed, or read
--- the refusal of either step.
--- ==============================================================================

local helpers = require("tests.helpers")

local Entry = require("hotstrings.engine.template.entry")

local M = {}

M.REGISTRY_PATH = require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json")
M.engine = Entry.load_engine(M.REGISTRY_PATH, require("core.fs.engine.file_head").read)

--- An env whose clipboard holds a text; draws always take the highest value.
--- @param clipboard string|nil
--- @param lang string|nil The driver language.
--- @return table env
function M.env(clipboard, lang)
	return {
		os = "linux",
		lang = lang or "en",
		now = { year = 2026, month = 3, day = 4, hour = 5, min = 6, sec = 7 },
		provider = function() return clipboard or "clip" end,
		random = function(_, high) return high end,
		counter = function() return 4 end,
	}
end

--- Renders a template that must load and render, and returns its operations.
function M.ops(template, clipboard, lang)
	local compiled = M.engine.compile(template, { os = "linux" })
	helpers.assert_eq(compiled.reason, nil, template)
	local result = M.engine.render(compiled, M.env(clipboard, lang))
	helpers.assert_eq(result.reason, nil, template)
	return result.ops
end

--- The text a template types.
function M.typed(template, clipboard, lang)
	local out = {}
	for index, op in ipairs(M.ops(template, clipboard, lang)) do out[index] = op.text or op.paste or "" end
	return table.concat(out)
end

--- Asserts one load refusal, with the offending name and position when given.
function M.refuses(template, reason, name, position)
	local result = M.engine.compile(template, { os = "linux" })
	helpers.assert_eq(result.ok, false, template)
	helpers.assert_eq(result.reason, reason, template)
	if name then helpers.assert_eq(result.name, name, template) end
	if position then helpers.assert_eq(result.pos, position, template) end
end

--- Asserts one render refusal: the template loads, then types nothing.
function M.cancels(template, reason, clipboard, lang)
	local compiled = M.engine.compile(template, { os = "linux" })
	helpers.assert_eq(compiled.reason, nil, template)
	local result = M.engine.render(compiled, M.env(clipboard, lang))
	helpers.assert_eq(result.ok, false, template)
	helpers.assert_eq(result.reason, reason, template .. " with " .. tostring(clipboard))
end

return M
