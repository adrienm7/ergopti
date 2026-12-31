--- linux/tests/unit/core/i18n/test_product_names.lua

--- ==============================================================================
--- MODULE: Product Names In User Texts (regression)
--- DESCRIPTION:
--- A locale value names a product through {@app}, {@layout}... and the shared
--- core fills it at load (maintainer decision 2026-12-17). Before, the tray
--- header read « Ergopti » from every catalogue while its paused caption read
--- the app name followed by « ⏸ »: each text typed its own copy of the name.
--- ==============================================================================

local helpers = require("tests.helpers")

local Names = require("core.text._generated.identifiers").product_names
local ProductNames = require("core.i18n.engine.product_names")

helpers.describe("common/core/i18n/engine/product_names.lua", function()
	helpers.it("fills every product placeholder and keeps the runtime slots (product-names-2026-12-17)", function()
		helpers.assert_eq(ProductNames.fill("{@app} — {1} {@layout}"), Names.app .. " — {1} " .. Names.layout)
		helpers.assert_eq(ProductNames.fill("d’{@app} {name}"), "d’" .. Names.app .. " {name}")
	end)

	helpers.it("leaves a text without placeholder untouched (product-names-2026-12-17)", function()
		local text = "Disposition {layout} : {1}"
		helpers.assert_true(rawequal(ProductNames.fill(text), text))
	end)

	helpers.it("refuses a placeholder the products manifest does not define (product-names-2026-12-17)", function()
		local ok, detail = pcall(ProductNames.fill, "Open {@nope}")
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(detail):find("{@nope}", 1, true) ~= nil)
	end)

	helpers.it("names the tray header after the application in the loaded catalogue (product-names-2026-12-17)", function()
		local locale = require("core.i18n.engine.locale")
		for _, code in ipairs({ "en", "fr", "ko" }) do
			locale.set_locale(code)
			helpers.assert_eq(locale.get("menu.builder.active_brand"), Names.app, code)
			for key, value in pairs(locale.all()) do
				if type(value) == "string" and value:find("{@", 1, true) then
					error(code .. " " .. key .. " kept a product placeholder: " .. value)
				end
			end
		end
		locale.set_locale("fr")
	end)
end)
