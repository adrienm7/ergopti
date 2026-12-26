--- tests/unit/hotstrings/engine/template/rendering/render_probe.lua

--- ==============================================================================
--- MODULE: Template Render Probe (test helper)
--- DESCRIPTION:
--- Compiles and renders one template through the shipped registry over a fixed
--- clock and a minimal env, shared by the rendering tests of this folder.
--- ==============================================================================

local helpers = require("tests.helpers")

local M = {}

M.engine = require("hotstrings.engine.template.entry")
	.load_engine(require("core.fs.engine.paths").shared("hotstrings/data/template_variables.json"), require("core.fs.engine.file_head").read)

-- Sunday 2026-03-01 14:05:09, local time.
M.NOW = { year = 2026, month = 3, day = 1, hour = 14, min = 5, sec = 9 }

--- The env of a render, with the given fields over the defaults.
--- @param fields table|nil
--- @return table env
function M.env(fields)
	local env = {
		os = "linux", now = M.NOW, lang = "en", timestamp = 1772370309,
		provider = function() return "clip" end,
		random = function(low) return low end,
		secure_random = function(low) return low end,
		uuid = function() return "id-1" end,
		counter = function() return 7 end,
	}
	for key, value in pairs(fields or {}) do env[key] = value end
	return env
end

--- Compiles a template that must be admitted.
function M.compile(template)
	local compiled = M.engine.compile(template)
	helpers.assert_eq(compiled.reason, nil, template)
	return compiled
end

--- Renders a template with the given env fields.
--- @return table result
function M.render(template, fields)
	return M.engine.render(M.compile(template), M.env(fields))
end

--- The operations of a render that must succeed, on one line: the text as it
--- is, every other operation in brackets.
--- @return string
function M.typed(template, fields)
	local result = M.render(template, fields)
	helpers.assert_eq(result.reason, nil, template)
	local out = {}
	for index, op in ipairs(result.ops) do
		if op.text then out[index] = op.text
		elseif op.key then out[index] = "[key " .. op.key .. "]"
		elseif op.paste then out[index] = "[paste " .. op.paste .. "]"
		elseif op.wait then out[index] = "[wait " .. op.wait .. "]"
		elseif op.open then out[index] = "[open " .. op.open .. "]"
		else out[index] = "[other]" end
	end
	return table.concat(out)
end

--- Renders with a clipboard holding `value`.
--- @return string
function M.of_clipboard(template, value)
	return M.typed(template, { provider = function() return value end })
end

--- Asserts that a render is refused with a reason.
function M.render_refused(template, reason, fields)
	local result = M.render(template, fields)
	helpers.assert_eq(result.ok, false, template)
	helpers.assert_eq(result.reason, reason, template)
end

--- Asserts that a template is refused at load with a reason and, if given, a name.
function M.load_refused(template, reason, name)
	local compiled = M.engine.compile(template)
	helpers.assert_eq(compiled.ok, false, template)
	helpers.assert_eq(compiled.reason, reason, template)
	if name then helpers.assert_eq(compiled.name, name, template) end
end

return M
