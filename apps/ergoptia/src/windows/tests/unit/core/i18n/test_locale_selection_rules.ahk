; tests/unit/core/i18n/test_locale_selection_rules.ahk

; ==============================================================================
; MODULE: Locale Selection Rule Tests
; DESCRIPTION:
; Which locale core/i18n/engine/i18n.ahk starts with, what a choice writes and
; schedules, and the rows and flags of the language menu.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_locale.ahk





; ===================================
; ===================================
; ======= 1/ The first locale =======
; ===================================
; ===================================

_I18nSe_Detect(Probe, Folder) {
	for Row in [["fr-FR", "fr"], ["DE", "de"], ["nb-NO", "no"], ["nn", "no"], ["no", "no"], ["zh-Hant", "zh"], ["ptx", "pt"],
		["xx-XX", "en"], ["", "en"], ["f", "en"], [0, "en"]] {
		Code := Row[1]
		AssertEqual(Row[2], _I18nDetectSystemLocale({ Ui: (*) => Code }), "<" . Row[1] . ">")
	}
	AssertEqual("[DEBUG] [i18n] detect_system_locale: matched 'fr'.", SubStr(Probe.Lines[1], 25))
	AssertEqual("[DEBUG] [i18n] detect_system_locale: 'xx' not supported — falling back to 'en'.", SubStr(Probe.Lines[7], 25))
	AssertEqual("[DEBUG] [i18n] detect_system_locale: user UI language unavailable — falling back to 'en'.", SubStr(Probe.Lines[8], 25))
	Native := NativeSystemUiLanguageCode()
	AssertEqual(_I18nDetectSystemLocale({ Ui: (*) => Native }), _I18nDetectSystemLocale(), "the Windows UI language by default")
}
Test("locale selection: the system language is matched by its two letters", () => _I18nIso_Run(_I18nSe_Detect))

_I18nSe_Init(Probe, Folder) {
	global _I18nCacheLoaded, _I18nFlagExistsCache, _I18nConfiguredLocale
	System := { Ui: (*) => "es-ES" }
	_I18nIso_Write(Folder . "it.json", '{"a":"b"}')
	for Row in [["it", "it", "it"], ["ko", "ko", "ko"], ["_", "es", ""], ["", "es", ""], ["IT", "es", ""], ["xx", "es", ""]] {
		_I18nConfiguredLocale := "stale", _I18nCacheLoaded := true
		Probe.Lines := []
		I18nInit(Map("script", Map("locale", Row[1])), System)
		AssertEqual(Row[2], I18nGetLocale(), "stored <" . Row[1] . ">")
		AssertEqual(Row[3], I18nConfiguredLocale(), "the choice of <" . Row[1] . ">")
		AssertFalse(_I18nCacheLoaded, "another catalogue is needed")
	}
	_LogIso_Lines(["[TRACE] [i18n] Initialising i18n…", "[DEBUG] [i18n] detect_system_locale: matched 'es'.",
		"[WARNING] [i18n] Unknown locale 'xx' in config — falling back to system locale 'es'.",
		"[DEBUG] [i18n] Active locale cache requires loading after configuration initialization.",
		"[DONE] [i18n] i18n initialised (locale: 'es')."], Probe.Lines, "an unknown stored locale is reported")
	I18nInit(Map("script", Map("locale", "it")), System)
	Probe.Lines := [], _I18nFlagExistsCache := 0
	I18nPreload()
	_LogIso_Lines(["[TRACE] [i18n] Preloading active locale cache…", "[DONE] [i18n] Locale 'it' loaded (1 key(s), regenerated).",
		"[DONE] [i18n] Active locale warm (1 key(s)); fallbacks deferred off the boot path."], Probe.Lines, "the preload")
	Probe.Lines := []
	I18nInit(Map("script", Map("locale", "it")), System)
	AssertTrue(_I18nCacheLoaded, "the same locale keeps its catalogue")
	AssertTrue(_I18nFlagExistsCache is Map)
	AssertEqual("[INFO] [i18n] Active locale 'it' cache retained after configuration initialization.", SubStr(Probe.Lines[2], 25))
}
Test("locale selection: a known stored locale is the choice, anything else the system language", () => _I18nIso_Run(_I18nSe_Init))

; A text asked for before the configuration is read is looked up in French, which
; needs only the English fallback. The language then read needs the French one too.
_I18nSe_FallbackAfterInit(Probe, Folder) {
	global _I18nLocale
	_I18nIso_Write(Folder . "de.json", '{"own":"Eigen"}')
	_I18nIso_Write(Folder . "en.json", '{"own":"Own"}')
	_I18nIso_Write(Folder . "fr.json", '{"own":"Propre","french":"Français"}')
	_I18nLocale := "fr"
	AssertEqual("absent", t("absent"), "asked for before the language is known")
	I18nInit(Map("script", Map("locale", "de")))
	AssertEqual("Eigen", t("own"))
	AssertEqual("Français", t("french"), "the last fallback still answers")
}
Test("locale selection: the language read at start keeps both fallbacks (i18n-init-fallback)",
	() => _I18nIso_Run(_I18nSe_FallbackAfterInit))





; ===========================
; ===========================
; ======= 2/ A choice =======
; ===========================
; ===========================

_I18nSe_Choose(Probe, Folder) {
	global _I18nLocale, _I18nConfiguredLocale, _I18nCacheLoaded, _I18nFallbacksWarmed, _I18nReloadDebounceMs, ConfigurationFile
	global _SharedDir, _AppDir
	SavedFile := ConfigurationFile
	Writes := [], Timers := []
	State := { Accepts: true }
	Write(Path, Updates) {
		Writes.Push(Path . "|" . Updates[1].Section . "." . Updates[1].Key . "=" . Updates[1].Value . "|" . Updates.Length)
		return State.Accepts
	}
	Arm(Callback, Period) {
		Timers.Push([Callback, Period])
	}
	Choose(Code) => I18nSetLocale(Code, Write, (*) => 0, Arm)
	try {
		ConfigurationFile := Folder . "config.toml"
		; The boot admits the absent file before any change, as the entry script does,
		; and needs the real shared schema for it.
		_SharedDir := _AppDir . "\_shared"
		ConfigMigrateBoot(ConfigurationFile)
		AssertEqual(150, _I18nReloadDebounceMs)
		_I18nCacheLoaded := true, _I18nFallbacksWarmed := true
		AssertEqual(true, Choose("de"), "the detected locale becomes a choice")
		AssertEqual(ConfigurationFile . "|script.locale=de|1", Writes[1])
		AssertEqual("de", I18nConfiguredLocale())
		AssertTrue(_I18nCacheLoaded && _I18nFallbacksWarmed, "the shown language did not change")
		AssertEqual(0, Timers.Length, "so nothing is reloaded")
		AssertEqual(true, Choose("de"))
		AssertEqual(1, Writes.Length, "the written choice is not written again")
		AssertEqual(true, Choose("it"))
		AssertEqual("it", I18nGetLocale())
		AssertEqual("it", I18nConfiguredLocale())
		AssertFalse(_I18nCacheLoaded || _I18nFallbacksWarmed)
		AssertEqual(1, Timers.Length)
		AssertTrue(Timers[1][1] == _I18nDoReload)
		AssertEqual(-150, Timers[1][2], "one reload, after the debounce")
		State.Accepts := false, _I18nCacheLoaded := true
		AssertEqual(false, Choose("ko"), "a refused write is no choice")
		AssertEqual("it", I18nGetLocale())
		AssertEqual("it", I18nConfiguredLocale())
		AssertTrue(_I18nCacheLoaded)
		AssertEqual(1, Timers.Length)
		_I18nConfiguredLocale := "ko"
		AssertEqual(true, _MakeLocaleSetter("ko").Call("item", 1), "a menu callback keeps its own locale")
	} finally
		ConfigurationFile := SavedFile
}
Test("locale selection: a new choice is written, then reloads once", () => _I18nIso_Run(_I18nSe_Choose))

_I18nSe_Reload(Probe, Folder) {
	global _I18nLocale, _Stub_SentText
	Saved := _Stub_SentText
	try {
		_Stub_SentText := [], _I18nLocale := "it"
		_I18nDoReload()
		AssertEqual(1, _Stub_SentText.Length, "one reload is asked for")
	} finally
		_Stub_SentText := Saved
	_LogIso_Lines(["[START] [i18n] Switching locale to 'it'…", "[SUCCESS] [i18n] Locale set to 'it' — reloading script."],
		Probe.Lines, "the reload is one lifecycle")
}
Test("locale selection: the reload logs the locale it switches to", () => _I18nIso_Run(_I18nSe_Reload))





; ====================================
; ====================================
; ======= 3/ The language menu =======
; ====================================
; ====================================

_I18nSe_Rows(Probe, Folder) {
	global _I18nLocale, _ImgDir, I18N_LOCALES, _I18nSortedLocalesCache
	_ImgDir := RTrim(Folder, "\")
	_I18nSortedLocalesCache := false
	Sorted := _I18nSortedLocales()
	AssertTrue(Sorted != I18N_LOCALES, "a copy")
	AssertEqual(Sorted, _I18nSortedLocales(), "made once")
	_I18nLocale := "ja"
	Cache := I18nFlagMenuIconCache(), Kept := Cache.Clone()
	Cache.Clear()
	try
		Rows := I18n_LocaleRows()
	finally {
		Cache.Clear()
		for Key, Icon in Kept
			Cache[Key] := Icon
	}
	AssertEqual(21, Rows.Length)
	Checked := ""
	for Row in Rows {
		AssertEqual(4, Row.Count)
		AssertEqual("", Row["icon"], "no flag ships in this folder")
		AssertTrue(HasMethod(Row["action"], "Call"))
		if Row["checked"]
			Checked .= A_Index . ":" . Row["label"]
	}
	AssertEqual("20:日本語", Checked, "the active locale alone is checked")
	AssertEqual("Dansk", Rows[1]["label"])
	AssertEqual("한국어", Rows[21]["label"])
}
Test("locale menu: one row per locale, the active one checked", () => _I18nIso_Run(_I18nSe_Rows))

_I18nSe_FlagPaths(Probe, Folder) {
	global _ImgDir, _I18nFlagExistsCache
	_ImgDir := RTrim(Folder, "\")
	Path := Folder . "flags\zq.bmp"
	AssertEqual("", I18nFlagIconPath("zq"))
	DirCreate(Folder . "flags")
	_I18nIso_Write(Path, "x")
	AssertEqual("", I18nFlagIconPath("zq"), "the first answer is kept")
	_I18nFlagExistsCache := 0
	AssertEqual(Path, I18nFlagIconPath("zq"), "an absent memory is made again")
	FileDelete(Path)
	AssertEqual(Path, I18nFlagIconPath("zq"))
	AssertTrue(_I18nFlagExistsCache.Has("zq"))
}
Test("locale menu: a flag file is looked for once", () => _I18nIso_Run(_I18nSe_FlagPaths))

_I18nSe_FlagIcons(Probe, Folder) {
	global _ImgDir, _I18nFlagExistsCache
	_ImgDir := RTrim(Folder, "\")
	DirCreate(Folder . "flags")
	Cache := I18nFlagMenuIconCache(), Size := SysGet(49)
	Loads := []
	Load(Path, Options) {
		Loads.Push(Path . "|" . Options)
		return InStr(Path, "zb") ? 0 : 77
	}
	try {
		_I18nIso_Write(Folder . "flags\za.bmp", "x"), _I18nIso_Write(Folder . "flags\zb.bmp", "x")
		loop 2 {
			AssertEqual("HBITMAP:*77", I18nFlagMenuIcon("za", Load))
			AssertEqual("", I18nFlagMenuIcon("zb", Load))
			AssertEqual("", I18nFlagMenuIcon("zc", Load))
		}
		AssertEqual(Folder . "flags\za.bmp|w" . Size . " h-1", Loads[1])
		AssertEqual(2, Loads.Length, "each shipped flag is loaded once")
		AssertEqual("HBITMAP:*77", Cache["za@" . Size])
		_LogIso_Lines(["[ERROR] [i18n] The flag of locale 'zb' could not be loaded; its rows are shown without one: no image could be read from "
			. Folder . "flags\zb.bmp"], Probe.Lines, "an unreadable flag is reported once")
	} finally
		for Code in ["za", "zb", "zc"]
			if Cache.Has(Code . "@" . Size)
				Cache.Delete(Code . "@" . Size)
}
Test("locale menu: a flag is loaded once at the menu's icon size", () => _I18nIso_Run(_I18nSe_FlagIcons))

_I18nSe_Bitmap(Probe, Folder) {
	; A 2 by 1 image of 24-bit pixels: 54 bytes of headers, one row of 8 bytes.
	Image := Buffer(62, 0)
	NumPut("UShort", 0x4D42, "UInt", 62, "UInt", 0, "UInt", 54, "UInt", 40, "Int", 2, "Int", 1, "UShort", 1, "UShort", 24, Image)
	Path := Folder . "two.bmp"
	File := FileOpen(Path, "w")
	File.RawWrite(Image), File.Close()
	Handle := _I18nLoadFlagBitmap(Path, "w6 h-1")
	try {
		Info := Buffer(32, 0)
		AssertTrue(DllCall("GetObject", "Ptr", Handle, "Int", 32, "Ptr", Info))
		AssertEqual(6, NumGet(Info, 4, "Int"), "the asked width")
		AssertEqual(3, NumGet(Info, 8, "Int"), "the kept proportions")
	} finally
		DllCall("DeleteObject", "Ptr", Handle)
	Program := A_WinDir . "\System32\shell32.dll"
	Message := ""
	try _I18nLoadFlagBitmap(Program, "Icon1 w16 h16")
	catch as Err
		Message := Err.Message
	AssertEqual(Program . " was read as image type 1, not as a bitmap", Message)
}
Test("locale menu: a flag file is read as a bitmap, never as an icon", () => _I18nIso_Run(_I18nSe_Bitmap))
