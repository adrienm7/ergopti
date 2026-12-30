; tests/unit/core/i18n/test_locale_loading_rules.ahk

; ==============================================================================
; MODULE: Locale Loading Rule Tests
; DESCRIPTION:
; The catalogue files of core/i18n/engine/locale.ahk on a small shared folder of
; this file's own: the cache format, when the cache is trusted, what each refused
; source leaves and logs, and which catalogue answers a key.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\long_temp.ahk
#Include %A_LineFile%\..\isolated_locale.ahk





; ===================================
; ===================================
; ======= 1/ The cache format =======
; ===================================
; ===================================

_I18nLd_Escapes() {
	for Row in [["", ""], ["plain", "plain"], ["a\b", "a\\b"], ["`t`r`n", "\t\r\n"], ["\n", "\\n"], ["\`n", "\\\n"]] {
		AssertEqual(Row[2], _I18nEscapeTSV(Row[1]))
		AssertEqual(Row[1], _I18nUnescapeTSV(Row[2]))
	}
	for Row in [["\x", "\x"], ["a\", "a\"], ["\", "\"], ["\\\", "\\"], ["\N\T\R", "\N\T\R"], ["x\ty\rz\nw", "x`ty`rz`nw"]]
		AssertEqual(Row[2], _I18nUnescapeTSV(Row[1]), "the unescape of " . Row[1])
}
Test("locale cache: a field is escaped and read back exactly", _I18nLd_Escapes)

_I18nLd_Parse(Probe, Folder) {
	End := _I18N_TSV_SENTINEL
	Names := Identifiers.ProductNames.ByName
	Text := "k`tv`r`nt\tab`tl\\\n2`n`nno separator`nstar`tpress ★`nname`t{@app}`nk`tlast`n"
	Status := { Complete: false }
	Parsed := _I18nParseTSV(Text . End . "4`n", "ù", Status)
	AssertEqual("k=last|name=" . Names["app"] . "|star=press ★ (ù)|t`tab=l\`n2|", _I18nIso_Show(Parsed))
	AssertEqual(true, Status.Complete)
	AssertEqual("star=press ★|", _I18nIso_Show(Status.Templates), "the marked texts are kept to be shown again")
	AssertEqual(4, _I18nParseTSV(Text, "ù").Count, "the status is optional")
	; Only the exact count, on a line of its own, proves the file whole.
	for Row in [["a`t1`n" . End . "1", true], ["a`t1`n" . End . "2", false], ["a`t1`n" . End . "0", false], ["a`t1`n", false],
		["a`t1`n" . End . "x", false], ["a`t1`n" . End, false], ["a`t1`n" . End . "1x", false], ["a`t1`nx" . End . "1", false],
		["a`t1`n" . StrUpper(End) . "1", false], ["a`t1`n" . End . "1`t", false], [End . "0", true], ["", false]] {
		Status := { Complete: "stale" }
		_I18nParseTSV(Row[1], "ù", Status)
		AssertEqual(Row[2], Status.Complete, "case " . A_Index)
	}
}
Test("locale cache: a cache is whole only with its own exact count", () => _I18nIso_Run(_I18nLd_Parse))

_I18nLd_WriteAndTrust(Probe, Folder) {
	Tsv := Folder . "xx.tsv", Json := Folder . "xx.json"
	_I18nWriteTsvCache(Tsv, Map("b", "1`n2", "a`t", "★ {@app}\"))
	AssertEqual("a\t`t★ {@app}\\`nb`t1\n2`n" . _I18N_TSV_SENTINEL . "2`n", FileRead(Tsv, "UTF-8"),
		"the marker and the product names stay as written")
	AssertEqual(0, Probe.Lines.Length)
	AssertEqual(false, _I18nTsvIsFresh(Tsv, Json), "a cache without its source")
	_I18nIso_Write(Json, "{}")
	for Row in [["20260101000001", true], ["20260101000000", false], ["20251231235959", false]] {
		FileSetTime("20260101000000", Json, "M"), FileSetTime(Row[1], Tsv, "M")
		AssertEqual(Row[2], _I18nTsvIsFresh(Tsv, Json) ? true : false, "written at " . Row[1])
	}
	_I18nWriteTsvCache(Folder . "absent\xx.tsv", Map())
	AssertEqual(1, Probe.Lines.Length)
	AssertContains(Probe.Lines[1], "[WARNING] [i18n] Could not write fast-cache '" . Folder . "absent\xx.tsv' (The locale cache could not be published: ")
	AssertContains(Probe.Lines[1], "); JSON path stays active.")
}
Test("locale cache: a cache is trusted only when newer than its source", () => _I18nIso_Run(_I18nLd_WriteAndTrust))





; ===================================
; ===================================
; ======= 2/ Loading one file =======
; ===================================
; ===================================

_I18nLd_Load(Probe, Folder) {
	Json := Folder . "xx.json", Tsv := Folder . "xx.tsv"
	_I18nIso_Write(Json, '{"a":"★","b":"{@layout}","c":""}', "UTF-8")
	First := _I18nLoadLocaleMap(Json, "ù")
	AssertEqual("a=★ (ù)|b=" . Identifiers.ProductNames.ByName["layout"] . "|c=|", _I18nIso_Show(First.Cache))
	AssertTrue(First.Ok && !First.Fast, "a file starting with a mark is parsed")
	AssertEqual("a=★|", _I18nIso_Show(First.Templates))
	AssertEqual("a`t★`nb`t{@layout}`nc`t`n" . _I18N_TSV_SENTINEL . "3`n", FileRead(Tsv, "UTF-8"))
	; The cache now answers: change it to see which file is read.
	Cached := "a`tcached ★`n" . _I18N_TSV_SENTINEL . "1`n"
	Trust(Text) {
		_I18nIso_Write(Tsv, Text)
		FileSetTime("20260101000000", Json, "M"), FileSetTime("20260101000005", Tsv, "M")
	}
	Trust(Cached)
	Second := _I18nLoadLocaleMap(Json, "ù")
	AssertEqual("a=cached ★ (ù)|", _I18nIso_Show(Second.Cache))
	AssertTrue(Second.Ok && Second.Fast)
	AssertEqual("a=cached ★|", _I18nIso_Show(Second.Templates))
	AssertFalse(_I18nLoadLocaleMap(Json, "ù", false).Fast, "a caller can refuse the cache")
	Trust(Cached)
	FileSetTime("20260101000009", Json, "M")
	AssertFalse(_I18nLoadLocaleMap(Json, "ù").Fast, "an older cache is not read")
	AssertEqual(0, Probe.Lines.Length)
	Trust("a`tcached`n")
	Rebuilt := _I18nLoadLocaleMap(Json, "ù")
	AssertTrue(Rebuilt.Ok && !Rebuilt.Fast)
	AssertEqual(3, Rebuilt.Cache.Count)
	Trust("a`t{@nobody}`n" . _I18N_TSV_SENTINEL . "1`n")
	AssertEqual(3, _I18nLoadLocaleMap(Json, "ù").Cache.Count)
	_LogIso_Lines(["[WARNING] [i18n] Fast cache '" . Tsv . "' is incomplete; rebuilding from JSON.",
		"[WARNING] [i18n] Fast cache '" . Tsv . "' unreadable (Unknown product placeholder in a locale text: {@nobody}); rebuilding from JSON."],
		Probe.Lines, "a rejected cache is named")
	AssertEqual("a`t★`nb`t{@layout}`nc`t`n" . _I18N_TSV_SENTINEL . "3`n", FileRead(Tsv, "UTF-8"), "and replaced")
}
Test("locale loading: the cache answers when whole and newer, the source otherwise", () => _I18nIso_Run(_I18nLd_Load))

_I18nLd_RefusedSources(Probe, Folder) {
	Json := Folder . "xx.json"
	Flat := "A locale catalogue must be a flat String-to-String object."
	Typed := "A locale catalogue must contain only String keys and values."
	for Row in [["[]", Flat], ['"text"', Flat], ['{"a":1}', Typed], ['{"a":"x","b":{"c":"y"}}', Typed], ['{"a":null}', Typed],
		['{"a":"{@nobody}"}', "Unknown product placeholder in a locale text: {@nobody}"],
		['{"a":}', "JSON: invalid number at position 6."], ["", "JSON: unexpected end of input."]] {
		_I18nIso_Write(Json, Row[1])
		; Past the duplicate window: two sources can have the same fault.
		Probe.Lines := [], Probe.Now += 10000
		Refused := _I18nLoadLocaleMap(Json, "ù")
		AssertTrue(!Refused.Ok && !Refused.Fast && Refused.Cache.Count == 0, Row[1])
		_LogIso_Lines(["[WARNING] [i18n] JSON parse error in '" . Json . "': " . Row[2]], Probe.Lines, Row[1])
		AssertEqual("", FileExist(Folder . "xx.tsv"), "a refused source writes no cache")
	}
	FileDelete(Json)
	Probe.Lines := []
	Missing := _I18nLoadLocaleMap(Json, "ù")
	AssertTrue(!Missing.Ok && !Missing.Fast && Missing.Cache.Count == 0, "no file: nothing loaded, nor read from a cache")
	_LogIso_Lines(["[WARNING] [i18n] Locale file not found: '" . Json . "' — falling back to key names."], Probe.Lines, "no file")
	_I18nIso_Write(Json, "{}")
	Empty := _I18nLoadLocaleMap(Json, "ù")
	AssertTrue(Empty.Ok && Empty.Cache.Count == 0, "an empty catalogue is a catalogue")
}
Test("locale loading: a source that is no flat catalogue is refused with its reason", () => _I18nIso_Run(_I18nLd_RefusedSources))





; ===================================
; ===================================
; ======= 3/ The active cache =======
; ===================================
; ===================================

_I18nLd_Active(Probe, Folder) {
	global _I18nCache, _I18nCacheLoaded, _I18nActiveCacheIdentity, _I18nLocale, ScriptInformation
	Json := Folder . "de.json"
	AssertEqual(Json, _I18nLocalePath("de"))
	_I18nIso_Write(Json, '{"a":"★","b":"B"}')
	AssertEqual(false, I18nActiveCacheCanReuse(), "nothing is loaded")
	_I18nEnsureActiveLoaded()
	AssertEqual("a=★ (ù)|b=B|", _I18nIso_Show(_I18nCache))
	AssertEqual("[DONE] [i18n] Locale 'de' loaded (2 key(s), regenerated).", SubStr(Probe.Lines[1], 25))
	Identity := _I18nActiveCacheIdentity
	AssertEqual("de", Identity.Locale)
	AssertEqual("ù", Identity.MagicKey)
	AssertEqual(Json, Identity.Path)
	AssertEqual(64, StrLen(Identity.Hash))
	AssertEqual(true, I18nActiveCacheCanReuse())
	AssertEqual(1, Probe.Lines.Length)
	; Another magic key only rewrites the marked texts.
	ScriptInformation["MagicKey"] := "à"
	AssertEqual(true, I18nActiveCacheCanReuse())
	AssertEqual("a=★ (à)|b=B|", _I18nIso_Show(_I18nCache))
	AssertEqual("à", Identity.MagicKey)
	AssertEqual("[DEBUG] [i18n] Retained locale cache refreshed 1 magic-key template(s).", SubStr(Probe.Lines[2], 25))
	; Whatever no longer matches the loaded catalogue refuses its reuse.
	_I18nCacheLoaded := false
	AssertEqual(false, I18nActiveCacheCanReuse())
	_I18nCacheLoaded := true, _I18nLocale := "it"
	AssertEqual(false, I18nActiveCacheCanReuse(), "another locale")
	_I18nLocale := "de", Kept := _I18nCache, _I18nCache := Map()
	AssertEqual(false, I18nActiveCacheCanReuse(), "another catalogue")
	_I18nCache := Kept, Identity.Path := Folder . "it.json"
	AssertEqual(false, I18nActiveCacheCanReuse(), "another file")
	Identity.Path := Json
	AssertEqual(true, I18nActiveCacheCanReuse())
	_I18nIso_Write(Json, '{"a":"★","b":"C"}')
	AssertEqual(false, I18nActiveCacheCanReuse(), "an edited source of the same size")
	; A cache that looks newer cannot hide that edit.
	_I18nIso_Write(Folder . "de.tsv", "b`tstale`n" . _I18N_TSV_SENTINEL . "1`n")
	FileSetTime("20260101000000", Json, "M"), FileSetTime("20260101000005", Folder . "de.tsv", "M")
	_I18nLoadFile(Json)
	AssertEqual("a=★ (à)|b=C|", _I18nIso_Show(_I18nCache))
	_I18nIso_Write(Folder . "de.tsv", "b`tcached`n" . _I18N_TSV_SENTINEL . "1`n")
	FileSetTime("20260101000005", Folder . "de.tsv", "M")
	_I18nLoadFile(Json)
	AssertEqual("b=cached|", _I18nIso_Show(_I18nCache), "an unchanged source trusts it again")
	AssertEqual("[DONE] [i18n] Locale 'de' loaded (1 key(s), fast).", SubStr(Probe.Lines[Probe.Lines.Length], 25))
	FileDelete(Json)
	AssertEqual("", _I18nSourceHash(Json))
	AssertContains(Probe.Lines[Probe.Lines.Length], "[WARNING] [i18n] Locale cache reuse cannot verify its source: ")
	_I18nLoadFile(Json)
	AssertTrue(!_I18nCacheLoaded && _I18nCache.Count == 0 && _I18nActiveCacheIdentity == false, "a lost source leaves no catalogue")
}
Test("locale loading: the active catalogue is reused while its source is unchanged", () => _I18nIso_Run(_I18nLd_Active))

_I18nLd_SourceHash(Probe, Folder) {
	_I18nIso_Write(Folder . "h.json", "abc")
	; The SHA-256 of "abc", from FIPS 180-4.
	AssertEqual("ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", StrLower(_I18nSourceHash(Folder . "h.json")))
}
Test("locale loading: a source is identified by the digest of its bytes", () => _I18nIso_Run(_I18nLd_SourceHash))





; =====================================
; =====================================
; ======= 4/ Which text answers =======
; =====================================
; =====================================

_I18nLd_Cascade(Probe, Folder) {
	global _I18nCacheEnLoaded, _I18nCacheFrLoaded, _I18nFallbacksWarmed, _I18nLocale
	_I18nIso_Write(Folder . "de.json", '{"all":"de","empty":""}')
	_I18nIso_Write(Folder . "en.json", '{"all":"en","empty":"en empty","en":"en only","blank":""}')
	_I18nIso_Write(Folder . "fr.json", '{"all":"fr","empty":"fr empty","en":"fr en","fr":"fr only","blank":"fr blank"}')
	AssertEqual("de", I18nLookup("all"))
	AssertFalse(_I18nCacheEnLoaded || _I18nCacheFrLoaded || _I18nFallbacksWarmed, "a key of the active locale loads nothing else")
	AssertEqual("", I18nProbe("en"), "a probe asks the active locale alone")
	AssertEqual("", I18nProbe("empty"))
	AssertEqual("de", I18nProbe("all"))
	AssertFalse(_I18nCacheEnLoaded)
	for Row in [["empty", "en empty"], ["en", "en only"], ["fr", "fr only"], ["blank", "fr blank"], ["none", ""], ["ALL", ""]]
		AssertEqual(Row[2], I18nLookup(Row[1]), Row[1])
	AssertTrue(_I18nCacheEnLoaded && _I18nCacheFrLoaded && _I18nFallbacksWarmed)
	Probe.Lines := []
	AssertEqual("en only", t("en"))
	AssertEqual("none", t("none"))
	AssertEqual("none", t("none"))
	_LogIso_Lines(["[WARNING] [Locale] No translation for 'none' in the active locale, en or fr — the raw key is being displayed to the user."],
		Probe.Lines, "a missing key is reported once")
}
Test("locale lookup: the active locale answers, then English, then French", () => _I18nIso_Run(_I18nLd_Cascade))

_I18nLd_Fallbacks(Probe, Folder) {
	global _I18nCacheEnLoaded, _I18nCacheFrLoaded, _I18nFallbacksWarmed, _I18nLocale, _I18nCacheEn, _I18nCacheLoaded
	; Locale, then which fallbacks exist, are loaded, and whether both are settled.
	for Row in [["de", "en fr", 1, 1, 1], ["de", "en", 1, 0, 0], ["de", "fr", 0, 1, 0], ["en", "en fr", 0, 1, 1],
		["en", "en", 0, 0, 0], ["fr", "en fr", 1, 0, 1], ["fr", "fr", 0, 0, 0]] {
		_I18nIso_Empty()
		_I18nLocale := Row[1]
		for Code in ["de", "en", "fr"] {
			if FileExist(Folder . Code . ".json")
				FileDelete(Folder . Code . ".json")
			if InStr(Row[2], Code)
				_I18nIso_Write(Folder . Code . ".json", '{"k":"' . Code . '"}')
		}
		_I18nEnsureFallbacksLoaded()
		AssertEqual(Row[3], _I18nCacheEnLoaded ? 1 : 0, "English, case " . A_Index)
		AssertEqual(Row[4], _I18nCacheFrLoaded ? 1 : 0, "French, case " . A_Index)
		AssertEqual(Row[5], _I18nFallbacksWarmed ? 1 : 0, "settled, case " . A_Index)
		AssertFalse(_I18nCacheLoaded, "the active locale is not its own fallback")
	}
	; A loaded fallback is not read again; the whole load covers the active one.
	Cache := Map("kept", "1"), Loaded := true
	_I18nLoadInto("fr", &Cache, &Loaded)
	AssertEqual("kept=1|", _I18nIso_Show(Cache))
	Loaded := false
	_I18nLoadInto("fr", &Cache, &Loaded)
	AssertEqual("k=fr|", _I18nIso_Show(Cache))
	AssertTrue(Loaded)
	_I18nIso_Empty()
	_I18nEnsureLoaded()
	AssertTrue(_I18nCacheLoaded)
	; Without an active catalogue, a probe is answered by the fallbacks.
	_I18nIso_Write(Folder . "en.json", '{"k":"en"}')
	_I18nIso_Empty()
	_I18nLocale := "de"
	AssertEqual("en", I18nProbe("k"))
}
Test("locale lookup: only the missing fallbacks are loaded, again until both exist", () => _I18nIso_Run(_I18nLd_Fallbacks))

_I18nLd_LabelValue(Probe, Folder) {
	AssertEqual("Speed: 5", LabelValue("Speed", 5, (Key) => Key), "without a catalogue")
	AssertEqual("Vitesse : 5", LabelValue("Vitesse", 5, (Key) => Key == "common.label_value" ? "{1} : {2}" : "?"))
	_I18nIso_Write(Folder . "de.json", '{"common.label_value":"{2} <- {1}"}')
	AssertEqual("5 <- Tempo", LabelValue("Tempo", 5), "the active locale spells the join")
}
Test("locale lookup: a label and its value are joined as the locale writes them", () => _I18nIso_Run(_I18nLd_LabelValue))

_I18nLd_ProductNames() {
	Names := Identifiers.ProductNames.ByName
	for Row in [["plain {x}", "plain {x}"], ["", ""], ["{@app}/{@app}", Names["app"] . "/" . Names["app"]], ["{@layout} {@layout_plus}", Names["layout"] . " " . Names["layout_plus"]],
		["{@lab}, {@trainer}, {@app_file}", Names["lab"] . ", " . Names["trainer"] . ", " . Names["app_file"]]]
		AssertEqual(Row[2], I18nFillProductNames(Row[1]))
	for Bad in ["{@App}", "{@app} {@nobody}", "{@"] {
		Message := ""
		try I18nFillProductNames(Bad)
		catch ValueError as Err
			Message := Err.Message
		AssertEqual("Unknown product placeholder in a locale text: " . Bad, Message)
	}
}
Test("locale texts: each product placeholder is filled, an unknown one refused", _I18nLd_ProductNames)

_LLR_Counted() {
	Before := _PerfCountersOwner().Counts.Get("i18n.locale_map_loads", 0)
	_I18nLoadLocaleMap(TestLongTemp() . "\absent_locale_" . A_TickCount . ".json", "x")
	AssertEqual(Before + 1, _PerfCountersOwner().Counts.Get("i18n.locale_map_loads", 0),
		"each catalogue load is counted for the build probes")
}
Test("locale loading: every catalogue load is counted", _LLR_Counted)

_LLR_BeforeCaches() {
	global _I18nCache
	Saved := _I18nCache
	try {
		_I18nCache := unset
		AssertEqual("", I18nLookup("common.ok"), "nothing is translated before the caches exist")
	} finally _I18nCache := Saved
}
Test("locale loading: a lookup before the caches exist answers empty", _LLR_BeforeCaches)
