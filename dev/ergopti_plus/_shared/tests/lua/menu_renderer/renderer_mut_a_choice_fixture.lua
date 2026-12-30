--- _shared/tests/lua/menu_renderer/renderer_mut_a_choice_fixture.lua

--- ==============================================================================
--- MODULE: Renderer Choice Fixture
--- DESCRIPTION:
--- The recorder and item readers both choice contracts share.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local answers = Fixture.answers

--- A function that records what it is called with and answers its first value.
--- @param calls table
--- @return function
local function recorder(calls)
	return function(...)
		calls[#calls + 1] = { ... }
		return "ran", ...
	end
end

local item = { type = "choice", id = "size", i18n = "Size", path = "ui.size",
	choices = { { value = 1, i18n = "One" }, { value = 2, label = "Two" }, { value = 3, i18n = "Three", label_prefix = "+" } } }

local check = { type = "check", id = "go", i18n = "Go", checked_when = { "on" } }

local function build(item, options)
	options = options or {}
	local renderer, lines = Fixture.bind({ menu = { item } },
		{ texts = options.texts, command_unavailable = options.command_unavailable })
	local method = item.type == "check" and renderer.check_row or renderer.command_row
	local calls = {}
	local row = method("menu", "go", options.commands or { go = recorder(calls) },
		options.getters or { on = answers(true) })
	return row, lines, calls, renderer
end

return {
	recorder = recorder,
	item = item,
	check = check,
	build = build,
}
