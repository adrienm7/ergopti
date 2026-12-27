--- tests/unit/menu/shortcuts/test_wrap_symbol_family_names.lua

--- ==============================================================================
--- MODULE: Names Of The Wrap Symbol Families (Linux)
--- DESCRIPTION:
--- A family of the wrap symbols submenu is named by its locale key. One without
--- a key, or with an empty one, takes the title of the submenu and leaves the
--- rest of the menu as it is.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.menu.shortcuts.shortcuts_menu_world")
local T = World.T

--- Opens the submenu with one family, whose locale key is given.
local function with_family(key, body)
	World.open({ setup = function(w)
		w.sc.get_wrap_groups = function() return { { i18n = key, pairs = { World.PAREN } } } end
	end }, body)
end

helpers.describe("wrap symbol families (Linux)", function()
	helpers.it("take the submenu's title when they have no name of their own (empty-wrap-family-name)", function()
		for _, case in ipairs({ {}, { key = "" }, { key = 5 } }) do
			with_family(case.key, function(w)
				helpers.assert_true(type(w.rows) == "table" and #w.rows > 0, "the menu is built")
				local found = false
				local function look(rows)
					for _, row in ipairs(rows) do
						if (row.title or ""):find(T("menu.shortcuts.wrap_symbols_title") .. " (1)", 1, true) then found = true end
						if type(row.menu) == "table" then look(row.menu) end
					end
				end
				look(w.rows)
				helpers.assert_true(found, "key " .. tostring(case.key))
			end)
		end
	end)

	helpers.it("keep the name their key gives", function()
		with_family("wrap.brackets", function(w)
			local names = {}
			local function look(rows)
				for _, row in ipairs(rows) do
					names[#names + 1] = row.title or ""
					if type(row.menu) == "table" then look(row.menu) end
				end
			end
			look(w.rows)
			helpers.assert_contains(table.concat(names, "|"), T("wrap.brackets") .. " (1)")
		end)
	end)
end)
