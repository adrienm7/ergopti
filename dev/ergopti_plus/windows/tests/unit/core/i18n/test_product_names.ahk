; tests/unit/core/i18n/test_product_names.ahk

; ==============================================================================
; MODULE: Product Names In User Texts Tests
; DESCRIPTION:
; The maintainer's decision of 2026-12-17: a locale value names a product
; through {@app}, {@layout}..., filled at load from the products manifest.
; Before, each text typed its own copy of the name, and the rename left about
; a hundred texts per locale naming the application after the layout.
; ==============================================================================

#Requires AutoHotkey v2.0

_TPN_FillsEveryPlaceholder() {
	App := Identifiers.ProductNames.ByName["app"]
	Layout := Identifiers.ProductNames.ByName["layout"]
	AssertEqual(App . " — {1} " . Layout, I18nFillProductNames("{@app} — {1} {@layout}"))
	AssertEqual("d’" . App . " {name}", I18nFillProductNames("d’{@app} {name}"),
		"the runtime slots stay for the formatter")
	AssertEqual("Disposition {layout}", I18nFillProductNames("Disposition {layout}"))
}
Test("i18n: product placeholders are filled from the products manifest (product-names-2026-12-17)",
	_TPN_FillsEveryPlaceholder)

_TPN_RefusesAnUnknownPlaceholder() {
	Raised := false
	try I18nFillProductNames("Open {@nope}")
	catch ValueError
		Raised := true
	AssertTrue(Raised, "a placeholder the manifest does not define is a defect of the catalogue")
}
Test("i18n: an unknown product placeholder is refused (product-names-2026-12-17)",
	_TPN_RefusesAnUnknownPlaceholder)

_TPN_TheShippedCatalogueIsFilled() {
	global _SharedDir
	Loaded := _I18nLoadLocaleMap(_SharedDir . "\core\i18n\data\locales\en.json", MagicKeyMarker(), false)
	AssertTrue(Loaded.Ok, "the English catalogue loads")
	AssertEqual(Identifiers.ProductNames.ByName["app"], Loaded.Cache["menu.builder.active_brand"],
		"the tray header names the application")
	for Key, Value in Loaded.Cache
		if InStr(Value, "{@", true)
			throw Error(Key . " kept a product placeholder: " . Value)
}
Test("i18n: the shipped catalogue shows the product names (product-names-2026-12-17)",
	_TPN_TheShippedCatalogueIsFilled)
