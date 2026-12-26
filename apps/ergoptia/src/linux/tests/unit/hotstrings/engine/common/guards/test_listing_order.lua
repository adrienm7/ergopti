--- tests/unit/hotstrings/engine/common/guards/test_listing_order.lua

--- ==============================================================================
--- MODULE: Listing Order of Extension Packs and Bound Categories
--- DESCRIPTION:
--- The menu rows keep one order on every machine, however long the listing and
--- in whatever order the file system hands it over.
--- ==============================================================================

local helpers = require("tests.helpers")
local Extensions = require("hotstrings.engine.extensions")

local COUNT = 40

--- COUNT distinct stems in name order.
local function stems()
	local out = {}
	for index = 1, COUNT do out[index] = string.format("s%02d", index) end
	return out
end

--- The same stems in a scrambled, repeatable order.
local function scrambled()
	local sorted, out = stems(), {}
	for index = 1, COUNT do out[index] = sorted[(index * 17) % COUNT + 1] end
	return out
end

--- One pack whose listing is scrambled; `bound` gives every file a binding.
local function scanned(bound)
	local paths, manifest = {}, {}
	for index, stem in ipairs(scrambled()) do
		paths[index] = "h/" .. stem .. ".toml"
		manifest[index] = "[extension.hotstring_bindings." .. stem .. "]\ncategory = \"rolls\"\n"
			.. "feature_section = \"hotstrings.rolls\"\nsource = \"common\"\n"
	end
	local packs = Extensions.scan({ { pack = "p/e" } }, {
		list_dirs = function() return {} end,
		list_files = function() return paths end,
		read_file = function() return bound and table.concat(manifest) or nil end,
	})
	local listed = {}
	for index, file in ipairs(packs[1][bound and "bound_files" or "toml_files"]) do listed[index] = file.stem end
	return listed
end

helpers.describe("common listing order", function()
	helpers.it("lists a long pack in name order", function()
		helpers.assert_eq(scanned(false), stems())
	end)

	helpers.it("lists the bound files of a long pack in name order", function()
		helpers.assert_eq(scanned(true), stems())
	end)

	helpers.it("keeps categories the menu manifest does not name in the given order", function()
		for _, names in ipairs({ stems(), scrambled() }) do
			helpers.assert_eq(Extensions.menu_order(names, {}), names)
		end
	end)

	helpers.it("puts named categories in manifest order, however they arrive", function()
		local groups = { standard = { "a", "b", "c", "d" } }
		helpers.assert_eq(Extensions.menu_order({ "d", "c", "b", "a" }, groups), { "a", "b", "c", "d" })
		helpers.assert_eq(Extensions.menu_order({ "a", "b", "z", "c" }, groups), { "a", "b", "c", "z" })
	end)
end)
