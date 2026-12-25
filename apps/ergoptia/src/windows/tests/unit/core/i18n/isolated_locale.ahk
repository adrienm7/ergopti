; tests/unit/core/i18n/isolated_locale.ahk

; ==============================================================================
; MODULE: Isolated Locale Test Helpers
; DESCRIPTION:
; Shared by the locale loading and selection tests: runs a body on empty
; catalogues and a shared folder of its own, and puts every i18n global back.
; It registers no test and changes no state by being included.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\logger\isolated_logger.ahk

_I18nIso_Names() {
	return ["_I18nLocale", "_I18nMissWarned", "_I18nCache", "_I18nCacheLoaded", "_I18nActiveCacheIdentity", "_I18nCacheEn",
		"_I18nCacheEnLoaded", "_I18nCacheFr", "_I18nCacheFrLoaded", "_I18nFallbacksWarmed", "_I18nSortedLocalesCache",
		"_I18nFlagExistsCache", "_I18nConfiguredLocale", "_I18nReloadDebounceMs", "_ImgDir"]
}

; Runs Body(Probe, Folder) on empty catalogues, with the magic key « ù » and a
; shared folder holding only the locales the body writes. Folder is that of the
; locale files, with its trailing backslash.
_I18nIso_Run(Body) {
	; Read from the real shared folder before it is replaced.
	MagicKeyShownText("★", "ù")
	_LogIso_Run(_I18nIso_Isolated.Bind(Body))
}
_I18nIso_Isolated(Body, Probe) {
	global _I18nLocale, _I18nMissWarned, _I18nCache, _I18nCacheLoaded, _I18nActiveCacheIdentity, _I18nCacheEn
	global _I18nCacheEnLoaded, _I18nCacheFr, _I18nCacheFrLoaded, _I18nFallbacksWarmed, _I18nSortedLocalesCache
	global _I18nFlagExistsCache, _I18nConfiguredLocale, _I18nReloadDebounceMs, _ImgDir, _SharedDir, ScriptInformation
	Saved := Map()
	for Name in _I18nIso_Names()
		Saved[Name] := %Name%
	SavedShared := _SharedDir, SavedKey := ScriptInformation["MagicKey"]
	Root := _LgQs_Folder()
	Folder := Root . "core\i18n\data\locales\"
	try {
		DirCreate(Folder)
		_SharedDir := RTrim(Root, "\"), ScriptInformation["MagicKey"] := "ù"
		_I18nLocale := "de", _I18nConfiguredLocale := "", _I18nMissWarned := Map(), _I18nFlagExistsCache := Map()
		_I18nIso_Empty()
		Body.Call(Probe, Folder)
	} finally {
		_SharedDir := SavedShared, ScriptInformation["MagicKey"] := SavedKey
		for Name, Value in Saved
			%Name% := Value
		DirDelete(Root, true)
	}
}

; No catalogue loaded.
_I18nIso_Empty() {
	global _I18nCache, _I18nCacheLoaded, _I18nActiveCacheIdentity, _I18nCacheEn, _I18nCacheEnLoaded, _I18nCacheFr
	global _I18nCacheFrLoaded, _I18nFallbacksWarmed
	_I18nCache := Map(), _I18nCacheLoaded := false, _I18nActiveCacheIdentity := false
	_I18nCacheEn := Map(), _I18nCacheEnLoaded := false, _I18nCacheFr := Map(), _I18nCacheFrLoaded := false
	_I18nFallbacksWarmed := false
}

_I18nIso_Write(Path, Text, Encoding := "UTF-8-RAW") {
	if FileExist(Path)
		FileDelete(Path)
	FileAppend(Text, Path, Encoding)
}

; A catalogue as text, its keys in order.
_I18nIso_Show(Catalogue) {
	Text := ""
	for Key, Value in Catalogue
		Text .= Key . "=" . Value . "|"
	return Text
}
