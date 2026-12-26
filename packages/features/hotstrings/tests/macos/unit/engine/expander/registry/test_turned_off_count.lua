--- tests/unit/hotstrings/engine/expander/registry/test_turned_off_count.lua

--- ==============================================================================
--- MODULE: Count of a Section with Turned-Off Entries (macOS)
--- DESCRIPTION:
--- The menus show how many entries of a section can fire. An entry the personal
--- editor turned off (`enabled = false`) registers nothing, but was still counted.
--- ==============================================================================

local helpers = require("tests.helpers")

--- The groups after the registry loaded one parsed file.
--- @param entries table The entries of its one section.
--- @return table groups
local function groups_of(entries)
	local Registry = helpers.load_with_stubs("hotstrings.engine.expander.registry")
	local reader_name = "core.text.engine.toml.reader"
	local previous = package.loaded[reader_name]
	package.loaded[reader_name] = { parse = function()
		return { meta = {}, sections_order = { "words" }, sections = { words = { entries = entries } } }, true
	end }
	local state = { groups = {}, mappings = {}, mappings_lookup = {}, mappings_by_tail_char = {}, seq_counter = 0,
		mappings_by_star_tail_char = {}, SECTION_DELAYS = {}, magic_key = "★", recompute_word_timeout = function() end }
	Registry.init(state)
	local ok, loaded = pcall(Registry.load_toml, "counted", "counted.toml")
	package.loaded[reader_name] = previous
	assert(ok and loaded, loaded)
	return state.groups
end

helpers.describe("Registry — count of turned-off personal entries (personal-enabled-count)", function()
	helpers.it("a section counts the entries that can fire (personal-enabled-count)", function()
		local groups = groups_of({
			{ trigger = "off", output = "never", enabled = false },
			{ trigger = "on", output = "always", enabled = true },
			{ trigger = "plain", output = "p" },
		})
		helpers.assert_eq(groups.counted.sections[1].count, 2, "the entry turned off is not counted")
	end)
end)
