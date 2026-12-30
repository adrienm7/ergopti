; tests/unit/core/i18n/test_settled_texts.ahk

; ==============================================================================
; MODULE: Settled Texts Tests
; DESCRIPTION:
; What the locale module leaves alone: the fallback catalogues once both are
; settled, and a value that holds no product placeholder.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_locale.ahk

; A menu asks for hundreds of texts: a missing one must not make each of them
; look at the catalogue files again.
_LST_Fallbacks(Probe, Folder) {
	global _I18nFallbacksWarmed
	for Code in ["de", "en", "fr"]
		_I18nIso_Write(Folder . Code . ".json", '{"' . Code . '":"' . Code . '"}')
	Asked := [], Seams := _TXM_Seams()
	AssertEqual("", I18nLookup("none"))
	AssertTrue(_I18nFallbacksWarmed, "the first miss settles both fallbacks")
	try {
		Seams.Stub(_I18nEnsureFallbacksLoaded, () => Asked.Push(1))
		for Row in [["none", ""], ["en", "en"], ["fr", "fr"], ["de", "de"]]
			AssertEqual(Row[2], I18nLookup(Row[1]))
		AssertEqual(0, Asked.Length, "the next misses ask for no catalogue")
		_I18nFallbacksWarmed := false
		I18nLookup("none")
		AssertEqual(1, Asked.Length, "until the locale changes")
	} finally Seams.Restore()
}
Test("locale lookup: settled fallbacks are not looked for at every miss", () => _I18nIso_Run(_LST_Fallbacks))

; A text asked for before the configuration is read settles the fallbacks of the
; default language: the configured one must look for its own.
_LST_ConfiguredLater(Probe, Folder) {
	global _I18nLocale
	for Code in ["de", "en", "fr"]
		_I18nIso_Write(Folder . Code . ".json", '{"' . Code . '":"' . Code . '"}')
	_I18nLocale := "fr"
	AssertEqual("", I18nLookup("none"))
	I18nInit(Map("script", Map("locale", "de")))
	for Code in ["de", "en", "fr"]
		AssertEqual(Code, I18nLookup(Code), "a text only one catalogue holds is found in it")
}
Test("locale lookup: the language read from the configuration looks for its own fallbacks",
	() => _I18nIso_Run(_LST_ConfiguredLater))

_LST_Untouched() {
	for Value in ["plain", "{app}", "@app", 5] {
		Filled := I18nFillProductNames(Value)
		AssertEqual(Value, Filled)
		AssertEqual(Type(Value), Type(Filled), "a value without a placeholder comes back as it is")
	}
}
Test("locale texts: a value without a product placeholder is untouched", _LST_Untouched)

; Only an empty text counts as missing: any other one is a translation, even a
; single ordinary word.
_LST_LastFallback(Probe, Folder) {
	_I18nIso_Write(Folder . "de.json", '{}'), _I18nIso_Write(Folder . "en.json", '{}')
	_I18nIso_Write(Folder . "fr.json", '{"word":"mutated","capital":"Mutated","blank":""}')
	for Row in [["word", "mutated"], ["capital", "Mutated"], ["blank", ""]]
		AssertEqual(Row[2], I18nLookup(Row[1]), "the French text named " . Row[1])
	AssertEqual("mutated", t("word"), "it is shown instead of the key")
}
Test("locale lookup: any French text that is not empty answers", () => _I18nIso_Run(_LST_LastFallback))
