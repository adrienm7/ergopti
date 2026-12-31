--- common/core/i18n/engine/product_names.lua

--- ==============================================================================
--- MODULE: Product Names In User Texts
--- DESCRIPTION:
--- A locale value names a product through a placeholder, never typed (maintainer
--- decision 2026-12-17: a name is not translated): {@app}, {@layout},
--- {@layout_plus}, {@lab}... Every catalogue a Lua driver reads goes through
--- fill_catalogue() once at load, so a lookup returns the current names. The
--- names come from manifest/products.json through the generated identifiers
--- (the identifiers codegen, codegen-identifiers.cjs). Windows has the same rule in
--- I18nFillProductNames (windows/core/i18n/engine/locale.ahk), the web pages in
--- common/ui/i18n.js, the launcher in LauncherLocalization.swift.
--- ==============================================================================

local M = {}

local NAMES = require("core.text._generated.identifiers").product_names

-- {@name}: the « @ » keeps it apart from the runtime {name} and {1} slots.
local PATTERN = "{@([%l][%w_]*)}"

--- Fills every product placeholder of one text.
--- @param text string A catalogue value.
--- @return string The text with the current product names.
--- @error On a placeholder the products manifest does not define.
function M.fill(text)
	-- Most values hold none: the plain search skips the rewrite, several times
	-- its cost over a whole catalogue at boot.
	if not text:find("{@", 1, true) then return text end
	return (text:gsub(PATTERN, function(name)
		local value = NAMES[name]
		if value == nil then error("unknown product placeholder {@" .. name .. "}", 4) end
		return value
	end))
end

--- Fills every string value of a decoded catalogue, in place.
--- @param catalogue table Flat key to text table.
--- @return table The same table.
function M.fill_catalogue(catalogue)
	for key, value in pairs(catalogue) do
		if type(value) == "string" then catalogue[key] = M.fill(value) end
	end
	return catalogue
end

return M
