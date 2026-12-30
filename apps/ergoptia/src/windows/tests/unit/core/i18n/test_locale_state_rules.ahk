; tests/unit/core/i18n/test_locale_state_rules.ahk

; ==============================================================================
; MODULE: Locale State Rule Tests
; DESCRIPTION:
; What the locale module answers when one part alone of its state is missing or
; belongs to another catalogue, and when the magic key changes in case only.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_locale.ahk

; A hotkey criterion can ask for a text while the driver's files still load: each
; of the caches may be the one that does not exist yet.
_LSR_Unset(Probe, Folder) {
	global _I18nCache, _I18nCacheLoaded, _I18nFallbacksWarmed, _I18nCacheEn, _I18nCacheEnLoaded
	global _I18nCacheFr, _I18nCacheFrLoaded, _I18nMissWarned
	for Code in ["de", "en", "fr"]
		_I18nIso_Write(Folder . Code . ".json", '{"' . Code . '":"' . Code . '"}')
	Remove := Map(
		"active", () => _I18nCache := unset, "active state", () => _I18nCacheLoaded := unset,
		"fallback state", () => _I18nFallbacksWarmed := unset, "English", () => _I18nCacheEn := unset,
		"English state", () => _I18nCacheEnLoaded := unset, "French", () => _I18nCacheFr := unset,
		"French state", () => _I18nCacheFrLoaded := unset)
	for Name, Without in Remove {
		_I18nIso_Empty()
		_I18nEnsureLoaded()
		Without.Call()
		for Key in ["de", "en", "fr", "none"]
			AssertEqual("", I18nLookup(Key), "without the " . Name . " cache, key " . Key)
		if InStr(Name, "active") == 1
			AssertEqual("", I18nProbe("de"), "a probe without the " . Name)
	}
	_I18nIso_Empty()
	_I18nMissWarned := unset
	try AssertEqual("none", t("none"), "the raw key is shown")
	finally _I18nMissWarned := Map()
	for Line in Probe.Lines
		AssertFalse(InStr(Line, "No translation for"), "nothing can be reported yet")
}
Test("locale state: any cache that does not exist yet answers nothing", () => _I18nIso_Run(_LSR_Unset))

_LSR_Identity(Probe, Folder) {
	global _I18nActiveCacheIdentity
	Json := Folder . "de.json"
	_I18nIso_Write(Json, '{"a":"b"}')
	I18nPreload()
	Identity := _I18nActiveCacheIdentity
	AssertEqual(true, I18nActiveCacheCanReuse())
	Identity.Locale := "it"
	AssertEqual(false, I18nActiveCacheCanReuse(), "a catalogue loaded for another locale")
	Identity.Locale := "de", Identity.Hash := ""
	FileDelete(Json)
	AssertEqual(false, I18nActiveCacheCanReuse(), "a source that cannot be read proves nothing, even twice")
	Missing := _I18nLoadLocaleMap(Json, "ù")
	AssertTrue(Missing.Ok == false && Missing.Fast == false && Missing.Cache.Count == 0)
	AssertEqual("a=b|", _I18nIso_Show(_I18nParseTSV("a`tb`n" . _I18N_TSV_SENTINEL . "1", "ù", "")),
		"a caller that wants no status says so")
}
Test("locale state: a catalogue is reused only for its own locale and source", () => _I18nIso_Run(_LSR_Identity))

; The key is compared as it is shown: « j » and « J » are two displays.
_LSR_MagicKeyCase(Probe, Folder) {
	global ScriptInformation, _I18nCache
	_I18nIso_Write(Folder . "de.json", '{"a":"★"}')
	ScriptInformation["MagicKey"] := "j"
	Lower := t("a")
	AssertEqual(MagicKeyShownText("★", "j"), Lower)
	ScriptInformation["MagicKey"] := "J"
	AssertEqual(true, I18nActiveCacheCanReuse())
	AssertFalse(MagicKeyShownText("★", "J") == Lower, "the two keys are shown differently")
	AssertEqual(MagicKeyShownText("★", "J"), _I18nCache["a"])
}
Test("locale state: a magic key that changes in case is shown again (magic-key-case-label)",
	() => _I18nIso_Run(_LSR_MagicKeyCase))
