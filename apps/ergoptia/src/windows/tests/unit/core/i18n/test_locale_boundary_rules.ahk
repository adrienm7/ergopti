; tests/unit/core/i18n/test_locale_boundary_rules.ahk

; ==============================================================================
; MODULE: Locale Boundary Rule Tests
; DESCRIPTION:
; What the locale module does at its edges: before its globals exist, without a
; magic key, with a source another program holds, when a load is counted, and
; what a switch without an injected timer does.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\isolated_locale.ahk
#Include %A_LineFile%\..\..\..\..\support\core\timers_due.ahk





; Read as the driver's own files load, before any configuration.
global _I18nBd_ChoiceAtStart := I18nConfiguredLocale()





; ====================================
; ====================================
; ======= 1/ The first moments =======
; ====================================
; ====================================

_I18nBd_FirstMoments(Probe, Folder) {
	global _DriverDir, _SharedDir, TEST_NATIVE_SETTLE_TIMEOUT_MS
	_I18nIso_Write(Folder . "de.json", '{"own":"Eigen"}')
	_I18nIso_Write(Folder . "en.json", '{"own":"Own","english":"English"}')
	_I18nIso_Write(Folder . "fr.json", '{"own":"Propre","french":"Français"}')
	DirCreate(_SharedDir . "\flags")
	_I18nIso_Write(_SharedDir . "\flags\de.bmp", "a bitmap")
	Report := Folder . "report.txt"
	Run('"' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir . '\tests\fixtures\core\locale_first_moments_body.ahk" "' . Report
		. '" "' . _SharedDir . '"', , "Hide", &ChildPid)
	if ProcessWaitClose(ChildPid, TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) {
		ProcessClose(ChildPid)
		throw Error("The locale child did not end within its bound.")
	}
	; The caller keeps its key, and nothing is raised in a hotkey criterion.
	Expected := "none: <> <> <own>`nmodule: <Eigen> <Eigen> <Eigen> <English> <> <English> <Français> <> <Français>`n"
		. "without _I18nCache: <> <>`nwithout _I18nCacheLoaded: <> <>`n"
		. "without _I18nCacheEn: <> <Eigen>`nwithout _I18nCacheEnLoaded: <> <Eigen>`n"
		. "without _I18nCacheFr: <> <Eigen>`nwithout _I18nCacheFrLoaded: <> <Eigen>`n"
		. "without _I18nFallbacksWarmed: <> <Eigen>`n"
		. "flag: w20 h-1`n"
		. "[i18n] Locale 'de' was saved, but the reload was refused before it started.`n"
	AssertEqual(Expected, FileExist(Report) ? FileRead(Report, "UTF-8") : "no report")
	AssertEqual("", _I18nBd_ChoiceAtStart, "no language is a choice before the configuration is read")
}
Test("locale lookup: a text asked for while the driver starts is its key, then its translation", () => _I18nIso_Run(_I18nBd_FirstMoments))





; ================================
; ================================
; ======= 2/ Loading edges =======
; ================================
; ================================

_I18nBd_NoMagicKey(Probe, Folder) {
	global ScriptInformation, _I18nCache
	_I18nIso_Write(Folder . "de.json", '{"a":"★"}')
	_I18nIso_Write(Folder . "fr.json", '{"b":"★"}')
	AssertEqual(MagicKeyShownText("★", "ù"), t("b"), "a configured key is shown, in a fallback too")
	_I18nIso_Empty()
	Shown := MagicKeyShownText("★", MagicKeyMarker())
	ScriptInformation.Delete("MagicKey")
	try {
		AssertEqual(Shown, t("a"), "the marker stands for itself")
		AssertEqual(true, I18nActiveCacheCanReuse())
		AssertEqual(Shown, t("b"), "in a fallback too")
	} finally
		ScriptInformation["MagicKey"] := "ù"
}
Test("locale loading: without a configured magic key the texts keep the marker", () => _I18nIso_Run(_I18nBd_NoMagicKey))

_I18nBd_HeldSource(Probe, Folder) {
	global _I18nActiveCacheIdentity, _I18nCache, _I18nCacheLoaded
	Json := Folder . "de.json", Tsv := Folder . "de.tsv"
	_I18nIso_Write(Json, '{"a":"new"}'), _I18nIso_Write(Tsv, "a`tcached`n" . _I18N_TSV_SENTINEL . "1`n")
	FileSetTime("20260101000000", Json, "M"), FileSetTime("20260101000005", Tsv, "M")
	Holder := FileOpen(Json, "r-rwd")
	try
		_I18nLoadFile(Json)
	finally
		Holder.Close()
	AssertEqual("a=cached|", _I18nIso_Show(_I18nCache), "the cache still answers")
	AssertFalse(IsObject(_I18nActiveCacheIdentity), "but a source nobody could read identifies nothing")
	AssertEqual(false, I18nActiveCacheCanReuse())
}
Test("locale loading: a source another program holds is never the proof of a reuse", () => _I18nIso_Run(_I18nBd_HeldSource))

_I18nBd_MovedSource(Probe, Folder) {
	_I18nIso_Write(Folder . "de.json", '{"a":"b"}')
	I18nPreload()
	AssertEqual(true, I18nActiveCacheCanReuse())
	; The same bytes under another path: the shared folder was changed.
	_I18nIso_Write(Folder . "it.json", '{"a":"b"}')
	_I18nActiveCacheIdentity.Path := Folder . "it.json"
	AssertEqual(false, I18nActiveCacheCanReuse())
}
Test("locale loading: a catalogue read from another folder is loaded again", () => _I18nIso_Run(_I18nBd_MovedSource))

_I18nBd_TextMarks(Probe, Folder) {
	Json := Folder . "xx.json"
	; The first mark is the encoding's own; an editor can have written a second one.
	_I18nIso_Write(Json, Chr(0xFEFF) . '{"a":"b"}', "UTF-8")
	AssertEqual("a=b|", _I18nIso_Show(_I18nLoadLocaleMap(Json, "ù").Cache))
	Status := { Complete: false }
	Parsed := _I18nParseTSV("a`tb`r`n" . _I18N_TSV_SENTINEL . "1`r`n", "ù", Status)
	AssertEqual("a=b|", _I18nIso_Show(Parsed), "a cache with Windows line ends")
	AssertEqual(true, Status.Complete)
}
Test("locale loading: a second byte order mark and Windows line ends are no text", () => _I18nIso_Run(_I18nBd_TextMarks))

_I18nBd_Counted(Name) => _PerfCountersOwner().Counts.Get(Name, 0)
_I18nBd_Counts(Probe, Folder) {
	global _I18nLocale, _I18nCache
	_I18nIso_Write(Folder . "de.json", '{"a":"b"}')
	Before := Map()
	for Name in ["i18n.locale_map_loads", "i18n.locale_json_parses", "i18n.fallback_loads.en"]
		Before[Name] := _I18nBd_Counted(Name)
	Since(Name) => _I18nBd_Counted(Name) - Before[Name]
	I18nPreload()
	FileSetTime("20260101000000", Folder . "de.json", "M"), FileSetTime("20260101000005", Folder . "de.tsv", "M")
	_I18nLoadLocaleMap(Folder . "de.json", "ù")
	AssertEqual(2, Since("i18n.locale_map_loads"), "each load is counted")
	AssertEqual(1, Since("i18n.locale_json_parses"), "and what the cache spared is not")
	; What is loaded is not loaded again.
	Loaded := _I18nCache
	I18nPreload()
	AssertTrue(Loaded == _I18nCache)
	AssertEqual(2, Since("i18n.locale_map_loads"))
	AssertEqual(0, Since("i18n.fallback_loads.en"))
	_I18nIso_Write(Folder . "en.json", '{"b":"c"}')
	_I18nEnsureLoaded()
	AssertEqual(1, Since("i18n.fallback_loads.en"), "the whole load takes the fallbacks")
	AssertEqual("b=c|", _I18nIso_Show(_I18nCacheEn))
}
Test("locale loading: every catalogue load is counted, and none is made twice", () => _I18nIso_Run(_I18nBd_Counts))

_I18nBd_Refused(Probe, Folder) {
	_I18nLoadFile(Folder . "de.json")
	AssertEqual(2, Probe.Lines.Length, "the unreadable source and the missing file, not a load")
	for Line in Probe.Lines
		AssertContains(Line, "[WARNING] [i18n] ")
}
Test("locale loading: a catalogue that did not load is not logged as loaded", () => _I18nIso_Run(_I18nBd_Refused))

_I18nBd_ProbeAlone(Probe, Folder) {
	_I18nIso_Write(Folder . "de.json", '{"a":"b"}'), _I18nIso_Write(Folder . "en.json", '{"other":"c"}')
	AssertEqual("", I18nProbe("other"), "the first question loads the active locale and asks no other")
	AssertFalse(_I18nCacheEnLoaded)
	AssertEqual("b", I18nProbe("a"))
}
Test("locale lookup: a first probe answers from the active locale alone", () => _I18nIso_Run(_I18nBd_ProbeAlone))

_I18nBd_MissOnce(Probe, Folder) {
	Warnings() {
		Count := 0
		for Line in Probe.Lines
			Count += InStr(Line, "No translation for 'none'") ? 1 : 0
		return Count
	}
	; Longer apart than the logger folds a repeated line.
	loop 3
		t("none"), Probe.Now += 600000
	AssertEqual(1, Warnings())
}
Test("locale lookup: a missing key is reported once in a session, not at each menu", () => _I18nIso_Run(_I18nBd_MissOnce))





; =============================
; =============================
; ======= 3/ The switch =======
; =============================
; =============================

_I18nBd_Init(Probe, Folder) {
	global _I18nLocale, _I18nFlagExistsCache, _ImgDir
	System := { Ui: (*) => "es-ES" }
	for Row in [["_", 0], ["", 0], ["xx", 1]] {
		_I18nLocale := "it", Probe.Lines := [], Probe.Now += 600000
		I18nInit(Map("script", Map("locale", Row[1])), System)
		AssertEqual("es", I18nGetLocale(), "a locale left from before is replaced, stored <" . Row[1] . ">")
		Warned := 0
		for Line in Probe.Lines
			Warned += InStr(Line, "[WARNING]") ? 1 : 0
		AssertEqual(Row[2], Warned, "only an unknown code is worth a warning, stored <" . Row[1] . ">")
	}
	Probe.Lines := []
	_I18nDetectSystemLocale({ Ui: (*) => "f" })
	AssertEqual("[DEBUG] [i18n] detect_system_locale: 'f' not supported — falling back to 'en'.", SubStr(Probe.Lines[1], 25),
		"a code of one letter was read, unlike no code at all")
	_ImgDir := RTrim(Folder, "\")
	_I18nFlagExistsCache["zq"] := true
	I18nInit(Map("script", Map("locale", "it")), System)
	AssertEqual(Folder . "flags\zq.bmp", I18nFlagIconPath("zq"), "the flags already looked for are kept")
}
Test("locale selection: an unset locale is no unknown one", () => _I18nIso_Run(_I18nBd_Init))

_I18nBd_Switch(Probe, Folder) {
	global _I18nReloadDebounceMs, _Stub_SentText, ConfigurationFile, _SharedDir, _AppDir
	SavedText := _Stub_SentText, SavedFile := ConfigurationFile
	try {
		_Stub_SentText := [], _I18nReloadDebounceMs := 150
		ConfigurationFile := Folder . "config.toml", _SharedDir := _AppDir . "\_shared"
		ConfigMigrateBoot(ConfigurationFile)
		AssertEqual(true, I18nSetLocale("it", (*) => true))
		AssertEqual(true, I18nSetLocale("ko", (*) => true))
		AssertEqual(0, _Stub_SentText.Length, "nothing reloads inside the click")
		TestTimersDue(400)
		AssertEqual(1, _Stub_SentText.Length, "two quick switches reload once")
		AssertEqual(false, I18nSetLocale("de", (*) => false))
		Named := 0
		for Line in Probe.Lines
			Named += InStr(Line, "the locale switch to 'de'") ? 1 : 0
		AssertTrue(Named > 0, "a refused write names what it was for")
	} finally {
		SetTimer(_I18nDoReload, 0)
		_Stub_SentText := SavedText, ConfigurationFile := SavedFile
	}
}
Test("locale selection: the driver's own timer reloads once after the last switch", () => _I18nIso_Run(_I18nBd_Switch))

_I18nBd_ReloadRefused(Probe, Folder) {
	global _NotifierDisplaySink
	Saved := _NotifierDisplaySink, Shown := []
	_I18nIso_Write(Folder . "de.json", '{"init.reload_refused_body":"Body","init.reload_refused_title":"Title"}')
	try {
		_NotifierDisplaySink := (Text, Title, *) => (Shown.Push(Title . ": " . Text), 1)
		_I18nReloadRefused("it", "the successor died")
	} finally
		_NotifierDisplaySink := Saved
	AssertEqual("[ERROR] [i18n] Locale 'it' was saved, but the reload was refused: the successor died.", SubStr(Probe.Lines[1], 25))
	AssertEqual(1, Shown.Length)
	AssertEqual("Title: Body", Shown[1], "the user is told")
}
Test("locale selection: a reload refused after its launch is logged and shown", () => _I18nIso_Run(_I18nBd_ReloadRefused))

_I18nBd_Menu(Probe, Folder) {
	global _I18nSortedLocalesCache
	LangMenu := Menu()
	I18nBuildLanguageMenu(LangMenu)
	I18nBuildLanguageMenu(LangMenu)
	AssertEqual(I18N_LOCALES.Length, TrayMenuItemCount(LangMenu), "one row per locale, however often it is built")
	; A list that cannot be made names the manifest row it was for.
	_I18nSortedLocalesCache := [{ Code: "xx" }], Probe.Lines := []
	I18nBuildLanguageMenu(LangMenu)
	AssertContains(Probe.Lines[1], "List 'language_menu.locales' provider threw")
}
Test("locale menu: the menu is filled with every locale", () => _I18nIso_Run(_I18nBd_Menu))
