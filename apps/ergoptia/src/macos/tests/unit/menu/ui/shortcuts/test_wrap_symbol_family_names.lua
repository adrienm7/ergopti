--- tests/unit/menu/ui/shortcuts/test_wrap_symbol_family_names.lua

--- ==============================================================================
--- MODULE: Names Of The Wrap Symbol Families (macOS)
--- DESCRIPTION:
--- A family of the wrap symbols submenu is named by its locale key. One without
--- a key, or with an empty one, takes the title of the submenu and leaves the
--- rest of the menu as it is.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Renders the submenu with one family, whose locale key is given.
--- @param key any The family's locale key.
--- @return table titles The titles of the rows that open a family.
local function family_titles(key)
	local shortcuts = helpers.load_with_stubs("shortcuts.ui.menu.shortcuts")
	local ManifestMenu = require("menu.engine.manifest_menu")
	local text = require("shortcuts.engine.actions.text")
	local shipped = text.WRAP_GROUPS
	text.WRAP_GROUPS = { { i18n = key, pairs = shipped[1].pairs } }
	local item = shortcuts.build({
		state      = { shortcuts = true },
		save_prefs = function() return true end,
		updateMenu = function() end,
		shortcuts  = {
			list_shortcuts        = function() return {} end,
			is_enabled            = function() return true end,
			set_wrap_pairs_getter = function() end,
		},
	})
	local titles = {}
	for _, entry in ipairs(ManifestMenu.render_rows({ item }, "top_level")[1].menu) do
		if type(entry.title) == "string" and entry.title:find("Wrapping symbols (", 1, true) == 1 then
			for _, row in ipairs(entry.menu) do
				if row.menu ~= nil then titles[#titles + 1] = row.title end
			end
		end
	end
	text.WRAP_GROUPS = shipped
	return titles
end

helpers.describe("wrap symbol families (macOS)", function()
	helpers.it("take the submenu's title when they have no name of their own (empty-wrap-family-name)", function()
		for _, case in ipairs({ {}, { key = "" }, { key = 5 } }) do
			local titles = family_titles(case.key)
			helpers.assert_eq(#titles, 1, "one family is drawn for key " .. tostring(case.key))
			local own = require("core.i18n.engine.i18n").get("menu.shortcuts.wrap_symbols_title")
			helpers.assert_eq(titles[1]:find(own .. " (", 1, true), 1, titles[1])
		end
	end)

	helpers.it("keep the name their key gives", function()
		local key = require("shortcuts.engine.actions.text").WRAP_GROUPS[1].i18n
		local titles = family_titles(key)
		helpers.assert_eq(#titles, 1)
		helpers.assert_eq(titles[1]:find(require("core.i18n.engine.i18n").get(key) .. " (", 1, true), 1, titles[1])
	end)
end)
