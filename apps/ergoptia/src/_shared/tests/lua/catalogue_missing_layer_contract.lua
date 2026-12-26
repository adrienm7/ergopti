--- _shared/tests/lua/catalogue_missing_layer_contract.lua

--- ==============================================================================
--- MODULE: Page Catalogue Without A Layer Contract
--- DESCRIPTION:
--- A locale file that cannot be loaded takes only its own layer out of the
--- merged page catalogue: the layers above it still reach the page.
--- ==============================================================================

return function(helpers)
	local CORE = "core.i18n.engine.core"
	local FILES = {
		fr = { both = "fr", french = "fr" },
		en = { both = "en", english = "en" },
		de = { both = "de", german = "de" },
	}

	--- The merged catalogue of a fresh core reading every file but some.
	--- @param locale string Active locale.
	--- @param missing table Set of the codes whose file cannot be read.
	--- @return table catalogue
	local function catalogue(locale, missing)
		local previous = package.loaded[CORE]
		package.loaded[CORE] = nil
		local ok, merged = pcall(function()
			local Core = require(CORE)
			Core.init({
				resolve_locale_path = function(code) return code end,
				read_file = function(code) return not missing[code] and code or nil end,
				json_decode = function(code)
					local copy = {}
					for key, value in pairs(FILES[code]) do copy[key] = value end
					return copy
				end,
			})
			Core.set_locale(locale)
			return Core.catalogue()
		end)
		package.loaded[CORE] = previous
		if not ok then error(merged, 0) end
		return merged
	end

	helpers.describe("page catalogue without a layer (i18n-catalogue-missing-layer)", function()
		helpers.it("keeps English and the active locale when French cannot be loaded", function()
			helpers.assert_eq(catalogue("de", { fr = true }), { both = "de", english = "en", german = "de" })
		end)

		helpers.it("keeps French and the active locale when English cannot be loaded", function()
			helpers.assert_eq(catalogue("de", { en = true }), { both = "de", french = "fr", german = "de" })
		end)

		helpers.it("keeps both fallbacks when the active locale cannot be loaded", function()
			helpers.assert_eq(catalogue("de", { de = true }), { both = "en", english = "en", french = "fr" })
		end)

		helpers.it("keeps English alone when the French active locale cannot be loaded", function()
			helpers.assert_eq(catalogue("fr", { fr = true }), { both = "en", english = "en" })
		end)
	end)
end
