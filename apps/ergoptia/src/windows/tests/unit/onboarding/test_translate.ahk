; tests/unit/onboarding/test_translate.ahk

; ==============================================================================
; MODULE: Onboarding Locale Preview Tests
; DESCRIPTION:
; The wizard speaks the language the user is previewing before the driver does:
; its messages come from that language's own file, and a message no file holds
; shows its key instead of a blank box.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk

; Runs Body over two private locale files.
_OTR_WithLocales(Body) {
	global _SharedDir
	static Serial := 0
	Saved := _SharedDir
	Folder := TestLongTemp() . "\ergopti-preview-" . A_ScriptHwnd . "-" . A_TickCount . "-" . ++Serial
	Locales := Folder . "\core\i18n\data\locales\"
	DirCreate(Locales)
	try {
		FileAppend('{"wizard.title":"First steps","wizard.close":"Close"}', Locales . "en.json", "UTF-8-RAW")
		FileAppend('{"wizard.title":"Premiers pas"}', Locales . "fr.json", "UTF-8-RAW")
		_SharedDir := Folder
		Body.Call()
	} finally {
		_SharedDir := Saved
		DirDelete(Folder, true)
	}
}

_OTR_Preview() {
	Active := I18nGetLocale()
	AssertEqual("First steps", _Onboarding_Translate("en", "wizard.title"))
	AssertEqual("Premiers pas", _Onboarding_Translate("fr", "wizard.title"), "each preview reads its own language")
	AssertEqual("wizard.close", _Onboarding_Translate("fr", "wizard.close"), "a message not translated yet shows its key")
	AssertEqual("wizard.title", _Onboarding_Translate("xx", "wizard.title"), "so does a language without a file")
	AssertEqual(Active, I18nGetLocale(), "the driver keeps its own language meanwhile")
}
Test("onboarding preview: messages follow the previewed language, a missing one shows its key (onboarding-preview)",
	_OTR_WithLocales.Bind(_OTR_Preview))
