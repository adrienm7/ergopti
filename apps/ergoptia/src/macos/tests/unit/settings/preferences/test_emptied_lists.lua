--- tests/unit/settings/preferences/test_emptied_lists.lua

--- ==============================================================================
--- MODULE: Emptied List Settings (macOS)
--- DESCRIPTION:
--- A list the user empties is a choice like any other. The sparse save skipped
--- every empty table that was neither a manifest map nor a nested settings
--- table, so emptying a list setting reported a successful save, left the file
--- unchanged and brought the old value back at the next load. An emptied list
--- now deletes its override when empty is the default, and is written as an
--- empty list when the default holds members.
--- ==============================================================================

local helpers   = require("tests.helpers")
local TomlCodec = require("core.text.engine.toml_codec")
local Manifest  = require("menu.engine.manifest_reader")
local load_fixture_preferences = require("tests.support.settings.preferences_keeps_unowned_sections_fixture").load_preferences

local PATH = "/virtual/emptied_lists/config.toml"
local SCOPE = { "settings.engine.preferences.preferences", "core.fs.adapters.file_system" }

--- Every list setting of the flat state: its state key, its table on disk, its
--- leaf, a stored member the loader admits and the value left once emptied.
local LISTS = {
	{ state = "typed_languages", section = "hotstrings", leaf = "typed_languages", member = "de" },
	{ state = "disabled_entries", section = "hotstrings", leaf = "disabled_entries", member = "autocorrection/brands/github" },
	{ state = "hotstrings_disabled_apps", section = "hotstrings", leaf = "disabled_apps", member = "com.apple.Terminal" },
	{ state = "hotstrings_personal_only_apps", section = "hotstrings", leaf = "personal_only_apps", member = "com.apple.Notes" },
	{ state = "dictionary_languages", section = "hotstrings.dictionary", leaf = "languages", member = "fr" },
	{ state = "dictionary_disabled_apps", section = "hotstrings.dictionary", leaf = "disabled_apps", member = "com.apple.Terminal" },
	{ state = "layout_emulated_layout_recents", section = "layout", leaf = "emulated_layout_recents", member = "ergopti" },
	{ state = "caps_word_terminators", section = "shortcuts.caps_word", leaf = "terminators", member = "tab" },
	{ state = "llm_val_modifiers", section = "llm.navigation", leaf = "val_modifiers", member = "alt" },
}

--- Reads one dotted path of a decoded document.
local function value_at(document, path)
	local node = document
	for segment in path:gmatch("[^.]+") do node = type(node) == "table" and node[segment] or nil end
	return node
end

helpers.describe("an emptied list setting is saved (emptied-lists-2026-12-24)", function()
	for _, list in ipairs(LISTS) do
		local path = list.section .. "." .. list.leaf
		helpers.it("saves " .. path .. " once emptied, and loads it empty", function()
			helpers.with_stub_scope(SCOPE, function()
				local disk = { [PATH] = string.format('[%s]\n%s = ["%s"]\n\n[another_reader]\nkept = 1\n',
					list.section, list.leaf, list.member) }
				local preferences = load_fixture_preferences(disk)
				local state, status = preferences.load(PATH)
				helpers.assert_eq(status, "ok")
				helpers.assert_eq(state[list.state], { list.member }, "the stored list is admitted")

				state[list.state] = {}
				helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)

				local saved = TomlCodec.decode(disk[PATH])
				-- An empty default is stored by its absence; any other default would
				-- come back unless the empty list itself is on disk.
				local expected = next(Manifest.default_for(path)) ~= nil and {} or nil
				helpers.assert_eq(value_at(saved, path), expected, disk[PATH])
				helpers.assert_eq(saved.another_reader.kept, 1, "the neighbours are untouched")

				local reloaded = preferences.load(PATH)
				helpers.assert_eq(reloaded[list.state], expected, "the emptied list never comes back")
			end)
		end)
	end

	helpers.it("adds nothing for a list that was never set", function()
		helpers.with_stub_scope(SCOPE, function()
			local disk = { [PATH] = "[another_reader]\nkept = 1\n" }
			local preferences = load_fixture_preferences(disk)
			local state = preferences.load(PATH)
			state.typed_languages, state.disabled_entries = {}, {}
			helpers.assert_eq(preferences.save(PATH, state, {}, {}), true)
			local hotstrings = TomlCodec.decode(disk[PATH]).hotstrings or {}
			helpers.assert_nil(hotstrings.typed_languages, "an empty default stays sparse")
			helpers.assert_nil(hotstrings.disabled_entries, "an empty default stays sparse")
		end)
	end)
end)

return true
