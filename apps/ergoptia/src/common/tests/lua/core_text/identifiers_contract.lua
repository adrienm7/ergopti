--- common/tests/lua/core_text/identifiers_contract.lua

--- ==============================================================================
--- MODULE: Generated Identifiers Contract
--- DESCRIPTION:
--- Holds the names the Lua drivers load (common/core/text/_generated/identifiers.lua)
--- to the declarations they are generated from: core/text/data/identifiers.json
--- and the product names of manifest/products.json. A stale or edited
--- projection would point a driver at a bundle, a host or a device that the
--- other languages of the project no longer name.
--- ==============================================================================

local M = {}

--- Reads a whole file.
local function read_all(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

--- The declaration with each folder id resolved, as the generator resolves it.
--- @param text string A data file that names folders by id.
--- @return string text
local function with_folders(text)
	local ids = require("core.text._generated.repo_paths").ids
	return (text:gsub("{([%w_.]+)}", ids))
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
--- @param shared function Resolves a path under common.
function M.register(helpers, shared)
	local Json = require("core.text.engine.json")
	local Identifiers = require("core.text._generated.identifiers")

	-- The group only AutoHotkey reads, and the one that comes from the products.
	local WINDOWS_GROUP, PRODUCTS_GROUP = "windows_vendor", "product_names"
	-- The products manifest lies beside the paths manifest.
	local PRODUCTS = require("core.text.engine.repo_root").from_tree(
		(require("core.text._generated.repo_paths").manifest_rel:gsub("[^/]+$", "products.json")))

	helpers.describe("generated identifiers", function()
		helpers.it("hold every declared group, name for name", function()
			local declared, groups = Json.decode(with_folders(read_all(shared("core/text/data/identifiers.json")))), 0
			helpers.assert_type(declared[WINDOWS_GROUP], "table")
			-- The name the user reads is declared in the products manifest alone.
			helpers.assert_nil(declared.app.display_name, "the declaration stores a second display name")
			declared.app.display_name = Json.decode(read_all(shared(PRODUCTS))).products.app.current.display
			for group, names in pairs(declared) do
				if type(names) == "table" and group ~= WINDOWS_GROUP then
					helpers.assert_eq(Identifiers[group], names, group)
					groups = groups + 1
				end
			end
			helpers.assert_true(groups > 0, "the declaration holds groups")
			for group in pairs(Identifiers) do
				if group ~= PRODUCTS_GROUP then helpers.assert_type(declared[group], "table", group) end
			end
		end)

		helpers.it("hold the current name behind every {@NAME} placeholder", function()
			local manifest, expected = Json.decode(read_all(shared(PRODUCTS))), {}
			for placeholder, reference in pairs(manifest.text_placeholders) do
				if placeholder ~= "_comment" then
					local product, field = reference:match("^([%w_]+)%.([%w_]+)$")
					expected[placeholder] = manifest.products[product].current[field]
				end
			end
			helpers.assert_type(expected.app, "string")
			helpers.assert_eq(Identifiers[PRODUCTS_GROUP], expected)
		end)
	end)
end

return M
