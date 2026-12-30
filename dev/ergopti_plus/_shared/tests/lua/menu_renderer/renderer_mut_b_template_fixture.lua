--- _shared/tests/lua/menu_renderer/renderer_mut_b_template_fixture.lua

--- ==============================================================================
--- MODULE: Renderer Template Fixture
--- DESCRIPTION:
--- The template and refusal checks both template contracts share.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

--- The helpers of the running driver, handed over by use().
local h

--- @param helpers table The driver's test helpers.
local function use(helpers) h = helpers end

local function noop() end

-- The row that closes a template, to prove the rows around a case were drawn.
local END = { type = "label", id = "end", i18n = "End" }

local END_ROW = { label = "End", disabled = true }

--- A table that answers when called: not the function a provider must be.
--- @param value any
--- @return table
local function callable(value) return setmetatable({}, { __call = function() return value end }) end

--- Supplies the rows of the `menu` template of one manifest.
local function template(root, options)
	options = options or {}
	local renderer, lines = Fixture.bind(root, options)
	return renderer.template_rows("menu", options.commands, options.getters, options.children), lines, renderer
end

--- Asserts that one row, then the closing one, refuses the whole template.
local function refused(item, message, options)
	local rows, lines = template({ menu = { item, END } }, options)
	h.assert_nil(rows)
	h.assert_eq(lines, message and { message } or {})
end

return {
	use = use,
	noop = noop,
	END = END,
	END_ROW = END_ROW,
	callable = callable,
	template = template,
	refused = refused,
}
