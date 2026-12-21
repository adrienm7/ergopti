--- tests/unit/menu/shortcuts/test_extension_and_wrap_family_counts.lua

--- ==============================================================================
--- MODULE: Extension And Wrap-Family Submenus Count Their Entries (Linux)
--- DESCRIPTION:
--- The maintainer asked (2026-12-21) that more Shortcuts submenus name how
--- many entries they hold: each extension's submenu reads « <name> (n) », the
--- entries its menu file added with separators aside, and each family of
--- « Symboles encadrants » reads « <family> (n) », its symbols switched on.
--- Windows and macOS show the same counts.
--- ==============================================================================

package.loaded["tests.support.hotstrings.engine.menu.shortcuts_menu_dispatch_fixture"] = nil
local Fixture = require("tests.support.hotstrings.engine.menu.shortcuts_menu_dispatch_fixture")
local helpers, shortcuts_menu, find_row_prefix = Fixture.helpers, Fixture.shortcuts_menu, Fixture.find_row_prefix

helpers.describe("Shortcuts: extension and wrap-family submenus count their entries", function()
	helpers.it("an extension submenu counts its entries, separators aside", function()
		local lfs, Paths = require("lfs"), require("core.fs.engine.paths")
		local directory = os.tmpname(); assert(os.remove(directory)); assert(lfs.mkdir(directory))
		local pack = directory .. "/count-demo"
		assert(lfs.mkdir(pack)); assert(lfs.mkdir(pack .. "/shortcuts"))
		local function write(path, bytes)
			local file = assert(io.open(path, "wb")); assert(file:write(bytes)); assert(file:close())
		end
		write(pack .. "/manifest.toml", '[extension]\nname = "Count Demo"\n')
		write(pack .. "/shortcuts/menu.lua", table.concat({
			'add_item({ title = "One", fn = function() end })',
			'add_item({ title = "-" })',
			'add_item({ title = "Two", fn = function() end })',
		}, "\n") .. "\n")
		local original_roots = Paths.extension_roots
		local ok, detail = xpcall(function()
			Paths.extension_roots = function() return { directory } end
			local row = find_row_prefix(shortcuts_menu(), "Count Demo")
			helpers.assert_true(row ~= nil, "the extension row is drawn")
			helpers.assert_eq(row.title, "Count Demo (2)", "two entries, the separator is not one")
		end, debug.traceback)
		Paths.extension_roots = original_roots
		assert(os.remove(pack .. "/manifest.toml")); assert(os.remove(pack .. "/shortcuts/menu.lua"))
		assert(lfs.rmdir(pack .. "/shortcuts")); assert(lfs.rmdir(pack)); assert(lfs.rmdir(directory))
		if not ok then error(detail, 0) end
	end)

	helpers.it("a wrap family counts its symbols switched on", function()
		local i18n = require("core.i18n.engine.i18n")
		local family = i18n.get("menu.shortcuts.wrap_symbols_title")
		local wrap = assert(find_row_prefix(shortcuts_menu(), i18n.get("menu.shortcuts.wrap_symbols") .. " ("))
		local row = find_row_prefix(wrap.menu, family .. " (")
		helpers.assert_true(row ~= nil and type(row.menu) == "table", "a family submenu carries its count")
		local ticked = 0
		for _, item in ipairs(row.menu) do
			if item.checked == true and item.menu == nil then ticked = ticked + 1 end
		end
		helpers.assert_eq(row.title:sub(1, #family + #tostring(ticked) + 3), family .. " (" .. ticked .. ")",
			"the count is the symbols the family ticks: " .. row.title)
	end)
end)
