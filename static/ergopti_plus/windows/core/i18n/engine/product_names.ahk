; core/i18n/engine/product_names.ahk

; ==============================================================================
; MODULE: Product Names In User Texts
; DESCRIPTION:
; A locale value names a product through a placeholder, never typed (maintainer
; decision 2026-12-17: a name is not translated): {@app}, {@layout},
; {@layout_plus}, {@lab}... Every catalogue the driver or a bundled app reads
; goes through I18nFillProductNames, with the names manifest/products.json
; projects into _generated/identifiers.ahk. Mirror of
; _shared/core/i18n/engine/product_names.lua. No product name holds a quote or
; a backslash (the identifiers codegen, codegen-identifiers.cjs), so a raw JSON catalogue
; can be filled as text before it is parsed.
; ==============================================================================

#Requires AutoHotkey v2.0+

#Include %A_LineFile%\..\..\..\..\_generated\identifiers.ahk

; Fills every {@name} product placeholder of one catalogue text with the current
; product name. A placeholder the products manifest does not define is a defect
; of the catalogue and throws, like an undecodable file.
I18nFillProductNames(Text) {
	if !InStr(Text, "{@", true)
		return Text
	Filled := Text
	for Name, Value in Identifiers.ProductNames.ByName
		Filled := StrReplace(Filled, "{@" . Name . "}", Value, true)
	if InStr(Filled, "{@", true)
		throw ValueError("Unknown product placeholder in a locale text: " . Text)
	return Filled
}
