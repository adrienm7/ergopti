--- tests/unit/core/i18n/test_engine_catalogue_missing_fallback.lua

--- ==============================================================================
--- MODULE: Locale Catalogue With A Missing Fallback (Linux)
--- DESCRIPTION:
--- Regression: a French or English file that failed to load left a hole in the
--- list of layers, so the merged catalogue a page is fed with lost every layer
--- behind the hole while get() still answered from them.
--- ==============================================================================

local helpers = require("tests.helpers")

local CORE_PATH = helpers.driver_root() .. "/../_shared/core/i18n/engine/core.lua"

--- A core on the German locale whose readable files are those of `files`.
local function german_core(files)
	local core = dofile(CORE_PATH)
	local function silent() end
	core.init({
		json_decode = function(raw) return files[raw] end,
		resolve_locale_path = function(code) return code end,
		read_file = function(code) return files[code] and code or nil end,
		log_debug = silent,
		log_warn = silent,
		log_error = silent,
	})
	core.set_locale("de")
	return core
end

helpers.describe("locale catalogue with a missing fallback", function()
	helpers.it("keeps English and the active locale without French", function()
		local core = german_core({ de = { a = "A" }, en = { b = "B" } })
		local catalogue = core.catalogue()
		helpers.assert_eq(catalogue.a, "A")
		helpers.assert_eq(catalogue.b, "B")
	end)

	helpers.it("keeps French and the active locale without English", function()
		local core = german_core({ de = { a = "A" }, fr = { c = "C" } })
		local catalogue = core.catalogue()
		helpers.assert_eq(catalogue.a, "A")
		helpers.assert_eq(catalogue.c, "C")
	end)
end)
