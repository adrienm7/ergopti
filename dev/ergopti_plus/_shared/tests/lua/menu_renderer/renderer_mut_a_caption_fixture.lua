--- _shared/tests/lua/menu_renderer/renderer_mut_a_caption_fixture.lua

--- ==============================================================================
--- MODULE: Renderer Caption Fixture
--- DESCRIPTION:
--- The template and refusal checks both caption contracts share.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local answers, with = Fixture.answers, Fixture.with

--- The helpers of the running driver, handed over by use().
local h

--- @param helpers table The driver's test helpers.
local function use(helpers) h = helpers end

--- A table that answers when called: not the function a reader must be.
--- @param value any
--- @return table
local function callable(value) return setmetatable({}, { __call = function() return value end }) end

-- An empty table with a metatable: a record only a native owner could supply.
local function owned(fields) return setmetatable(fields or {}, {}) end

local function noop() end

--- Supplies one item as a child template of its own.
--- @return table|nil rows, table lines
local function template(item, getters, options)
	local renderer, lines = Fixture.bind({ menu = { item } }, options)
	return renderer.template_rows("menu", { go = noop }, getters, { go = { { label = "child" } } }), lines
end

--- The label of one item, or nil with nothing logged when it is refused.
local function label(item, getters, options)
	local rows, lines = template(item, getters, options)
	h.assert_eq(lines, {})
	return rows and rows[1].label
end

--- A copy of a declaration whose prefix comes from its metatable: the raw
--- reads see none, the caption rule still refuses it.
local function inheriting(item) return setmetatable(with(item), { __index = { label_prefix = "> " } }) end

--- Asserts that a parent row carrying a caption refuses an inherited prefix.
local function refuses_inherited(item, getters, options)
	local renderer, lines = Fixture.bind({ menu = { inheriting(item) } }, options)
	h.assert_nil(renderer.group_row("menu", "go", {}, getters))
	h.assert_eq(lines, {})
end

local command_item = { type = "command", id = "go", i18n = "k", caption_getters = { "a", "b" } }

local command_getters = { a = answers("1%s"), b = answers("2"), word = callable("text") }

local command_options = { texts = { k = "%s of %s, 100%%", one = "%s", three = "%s %s %s", bad = "%s %d", tail = "%s %s %",
	number = 5, words = "Words %s" } }

--- The label of the command row alone, past any template preflight.
local function command_label(changes, readers)
	local renderer, lines = Fixture.bind({ menu = { with(command_item, changes) } }, command_options)
	local row = renderer.command_row("menu", "go", { go = noop }, readers or command_getters)
	h.assert_eq(lines, {})
	return row and row.label
end

return {
	use = use,
	command_item = command_item,
	command_getters = command_getters,
	command_options = command_options,
	command_label = command_label,
	callable = callable,
	owned = owned,
	noop = noop,
	template = template,
	label = label,
	inheriting = inheriting,
	refuses_inherited = refuses_inherited,
}
