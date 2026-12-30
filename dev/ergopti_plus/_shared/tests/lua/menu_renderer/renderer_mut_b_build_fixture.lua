--- _shared/tests/lua/menu_renderer/renderer_mut_b_build_fixture.lua

--- ==============================================================================
--- MODULE: Renderer Build Fixture
--- DESCRIPTION:
--- The build and skip checks both build contracts share.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local with = Fixture.with

--- The helpers of the running driver, handed over by use().
local h

--- @param helpers table The driver's test helpers.
local function use(helpers) h = helpers end

local function noop() end

-- The row that closes a menu, to prove the build went on after a case.
local END = { type = "command", id = "end", i18n = "End" }

local END_ROW = { title = "End", fn = noop }

local SEPARATOR = { title = "-" }

--- A table that answers when called: not the function an owner must be.
--- @param value any
--- @return table
local function callable(value) return setmetatable({}, { __call = function() return value end }) end

--- Builds the `menu` declaration made of the given entries.
--- @return table rows, table lines, table renderer
local function build(entries, options)
	options = options or {}
	local renderer, lines = Fixture.bind(with({ menu = entries }, options.root), options)
	local ctx = options.ctx
	if ctx == nil then
		ctx = { commands = options.commands or { x = noop, ["end"] = noop }, state_getters = options.getters,
			feature_rows = options.features, section_label = options.section_label }
	end
	return renderer.build("menu", "Menu", options.actions, options.groups, ctx, options.lists), lines, renderer
end

--- Asserts that one entry draws nothing, says exactly the given lines and
--- leaves the row after it as declared.
local function skipped(entry, expected, options, label)
	local rows, lines = build({ entry, END }, options)
	h.assert_eq(rows, { END_ROW }, label)
	h.assert_eq(lines, expected, label)
end

return {
	use = use,
	noop = noop,
	END = END,
	END_ROW = END_ROW,
	SEPARATOR = SEPARATOR,
	callable = callable,
	build = build,
	skipped = skipped,
}
