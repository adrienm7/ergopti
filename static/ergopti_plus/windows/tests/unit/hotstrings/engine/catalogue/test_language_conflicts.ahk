; tests/unit/hotstrings/engine/catalogue/test_language_conflicts.ahk

; ==============================================================================
; MODULE: « Je tape aussi en » and disabled entries (language-conflicts)
; DESCRIPTION:
; Replays _shared/tests/corpus/hotstrings/language_conflicts_vectors.json
; against hotstrings/engine/catalogue/language_conflicts.ahk (macOS and Linux
; replay it against the shared Lua module), then its `match` cases through the
; real engine and dispatcher with a virtual screen, the per-window switch of
; the matcher's language state, the entry pattern and line reader on a tagged
; entry, and the TSV cache carrying the tag.
; ==============================================================================

#Requires AutoHotkey v2.0

_LCT_Vectors() {
	Path := A_ScriptDir . "\..\..\_shared\tests\corpus\hotstrings\language_conflicts_vectors.json"
	return JsonParse(FileRead(Path, "UTF-8"))
}

; A JSON array of strings as a joined string, for one equality assertion.
_LCT_Render(Value) {
	if !IsSet(Value) || Value == ""
		return "nil"
	if Value is Array
		return "[" . LanguageConflicts_Join(Value, ",") . "]"
	if Value is Map {
		Keys := []
		for Key in Value
			Keys.Push(Key)
		Out := ""
		for Key in LanguageConflicts_Sorted(Keys)
			Out .= Key . "=" . _LCT_Render(Value[Key]) . ";"
		return "{" . Out . "}"
	}
	return String(Value)
}

_LCT_Settings(Raw) {
	Settings := Map("languages", Raw.Has("languages") ? Raw["languages"] : [],
		"apps", Raw.Has("apps") ? Raw["apps"] : Map(),
		"disabled", Raw.Has("disabled") ? Raw["disabled"] : [])
	return Settings
}

TestLanguageConflicts_Vectors() {
	V := _LCT_Vectors()
	for Vec in V["resolve"] {
		Reported := []
		Settings := LanguageConflicts_Resolve(Vec["hotstrings"], (Path) => Reported.Push(Path))
		Expected := Vec["expected"]
		AssertEqual(_LCT_Render(Expected["languages"]), _LCT_Render(Settings["languages"]), Vec["name"])
		AssertEqual(_LCT_Render(Expected["apps"]), _LCT_Render(Settings["apps"]), Vec["name"])
		AssertEqual(_LCT_Render(Expected["disabled"]), _LCT_Render(Settings["disabled"]), Vec["name"])
		AssertEqual(_LCT_Render(Expected["outdated"]), _LCT_Render(Reported), Vec["name"] . " (outdated)")
	}
	for Vec in V["languages_for"] {
		InForce := LanguageConflicts_LanguagesFor(_LCT_Settings(Vec["settings"]), Vec["platform"],
			Vec.Has("app") ? Vec["app"] : "")
		AssertEqual(_LCT_Render(Vec["expected"]["languages"]), _LCT_Render(InForce["languages"]), Vec["name"])
		AssertEqual(Vec["expected"]["overridden"] ? 1 : 0, InForce["overridden"] ? 1 : 0, Vec["name"])
	}
	for Vec in V["blocked"] {
		Tag := Vec.Has("conflicts") && Vec["conflicts"] is Array ? Vec["conflicts"] : []
		Blocked := (LanguageConflicts_TagMask(Tag) & LanguageConflicts_TagMask(Vec["languages"])) != 0
		AssertEqual(Vec["expected"] ? 1 : 0, Blocked ? 1 : 0, Vec["name"])
	}
	for Vec in V["check_tag"] {
		Known := LanguageConflicts_CheckTag(Vec.Has("conflicts") && Vec["conflicts"] is Array ? Vec["conflicts"] : "", &Unknown)
		ExpectedKnown := Vec["expected"].Has("known") && Vec["expected"]["known"] is Array ? Vec["expected"]["known"] : []
		AssertEqual(_LCT_Render(ExpectedKnown), _LCT_Render(Known), Vec["name"])
		AssertEqual(_LCT_Render(Vec["expected"]["unknown"]), _LCT_Render(Unknown), Vec["name"])
	}
	for Vec in V["entry_key"] {
		AssertEqual(Vec["key"], LanguageConflicts_EntryKey(Vec["group"], Vec["section"], Vec["trigger"]))
		Parsed := LanguageConflicts_ParseEntryKey(Vec["key"])
		AssertEqual(Vec["trigger"], Parsed["trigger"], Vec["key"])
	}
	for Key in V["malformed_keys"]
		AssertFalse(LanguageConflicts_ParseEntryKey(Key), "malformed " . Key)
	for Vec in V["toggled"]
		AssertEqual(_LCT_Render(Vec["expected"]), _LCT_Render(LanguageConflicts_Toggled(Vec["list"], Vec["code"])))
	for Vec in V["apps_with"]
		AssertEqual(_LCT_Render(Vec["expected"]), _LCT_Render(LanguageConflicts_AppsWith(_LCT_Settings(Vec["settings"]),
			Vec["platform"], Vec["app"], Vec.Has("list") && Vec["list"] is Array ? Vec["list"] : "")), Vec["name"])
	for Vec in V["disabled_with"]
		AssertEqual(_LCT_Render(Vec["expected"]), _LCT_Render(LanguageConflicts_DisabledWith(
			_LCT_Settings(Vec["settings"]), Vec["key"], Vec["disabled"])), Vec["key"])
}
Test("language conflicts: the shared vectors (language-conflicts)", TestLanguageConflicts_Vectors)

; Types Text then a space into a clean engine holding Rules, with Mask in force.
_LCT_Replay(Rules, Text, Mask) {
	global HSE_CascadeMaxArrows, _AHK_SendInput, _SendHook, _HotstringRegistrar, _HFR_Screen
	global HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS
	global _OUTPUT_HOST_CACHE, _OUTPUT_HOST_IDENTITY_PROBE, _OUTPUT_HOST_METADATA_PROBE, _OUTPUT_HOST_TITLE_PROBE
	State := LanguageConflicts_MatchState()
	Saved := [_AHK_SendInput, _SendHook, _HotstringRegistrar, HSE_CascadeMaxArrows,
		HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS, State.resolve]
	SavedHost := [_OUTPUT_HOST_CACHE, _OUTPUT_HOST_IDENTITY_PROBE, _OUTPUT_HOST_METADATA_PROBE, _OUTPUT_HOST_TITLE_PROBE]
	; A plain editor stands in front: the window really in front (a terminal, a
	; paste host) would take another send path and the replay read nothing.
	OutputHostResolverConfigure((*) => Map("Hwnd", 4242, "Pid", 4243),
		(*) => Map("Exe", "Code.exe", "Class", "Chrome_WidgetWin_1"),
		(*) => Map("Ok", true, "Title", "language conflicts fixture", "TimedOut", false))
	_HFR_Screen := "", _SendHook := 0, _HotstringRegistrar := 0, _AHK_SendInput := _HFR_SendInput
	HSE_CascadeMaxArrows := 1, HSE_WORD_TERMINATORS := " `t`n", HSE_CONSUMED_DELIMITERS := ""
	State.resolve := Mask ? ((Hwnd) => Mask) : 0, State.hwnd := -1
	HSE_RegistryClear()
	HSE_HardReset()
	HSE_FeedReset(true)
	try {
		for Rule in Rules {
			Options := Map("TimeActivationSeconds", 0, "FinalResult", false, "Priority", 10)
			if Rule.Has("conflicts")
				Options["ConflictMask"] := LanguageConflicts_TagMask(Rule["conflicts"])
			Word := !Rule.Has("word") || Rule["word"]
			HSE_RegisterFromTomlFlags(false, Word ? "" : "?", Rule["trigger"], Rule["output"], Options)
		}
		for Char in StrSplit(Text . " ") {
			_HFR_Screen .= Char
			AppState_TouchLastSentKey(Char)
			Match := HSE_FeedChar(Char, true)
			if IsObject(Match) {
				Effect := 0
				HSE_DispatchMatch(Match, HSE_LastEndChar, &Effect)
			}
		}
		return _HFR_Screen
	} finally {
		_AHK_SendInput := Saved[1], _SendHook := Saved[2], _HotstringRegistrar := Saved[3]
		HSE_CascadeMaxArrows := Saved[4], HSE_WORD_TERMINATORS := Saved[5], HSE_CONSUMED_DELIMITERS := Saved[6]
		State.resolve := Saved[7], State.hwnd := -1
		OutputHostResolverConfigure(SavedHost[2], SavedHost[3], SavedHost[4])
		_OUTPUT_HOST_CACHE := SavedHost[1]
		HSE_RegistryClear()
		HSE_HardReset()
	}
}

TestLanguageConflicts_Match() {
	for Vec in _LCT_Vectors()["match"]
		AssertEqual(Vec["expect"], _LCT_Replay(Vec["rules"], Vec["typed"],
			LanguageConflicts_TagMask(Vec["languages"])), Vec["name"])
}
Test("language conflicts: a tagged entry is out while its language is typed (language-conflicts-match)",
	TestLanguageConflicts_Match)

TestLanguageConflicts_PerWindow() {
	; The matcher's state reads the mask again only when the foreground window changes.
	State := LanguageConflicts_MatchState()
	Saved := [State.resolve, State.hwnd, State.mask]
	Calls := 0
	try {
		State.resolve := (Hwnd) => (Calls += 1, 2), State.hwnd := -1
		Spec := {ConflictMask: 2}
		AssertTrue(_HSE_LanguageBlocks(Spec), "the window's languages block the tag")
		AssertTrue(_HSE_LanguageBlocks(Spec), "still blocked")
		AssertEqual(1, Calls, "one resolution per foreground window, not per candidate")
		AssertFalse(_HSE_LanguageBlocks({}), "an untagged Spec is never blocked")
		State.resolve := 0
		AssertFalse(_HSE_LanguageBlocks(Spec), "no resolver: nothing typed, nothing blocked")
	} finally {
		State.resolve := Saved[1], State.hwnd := Saved[2], State.mask := Saved[3]
	}
	Settings := LanguageConflicts_Resolve(Map("typed_languages_apps", Map("outlook.exe", ["fr"])))
	AssertEqual("[fr]", _LCT_Render(LanguageConflicts_LanguagesFor(Settings, "windows", "OUTLOOK.EXE")["languages"]))
}
Test("language conflicts: the mask follows the window in front (language-conflicts-per-app)",
	TestLanguageConflicts_PerWindow)

TestLanguageConflicts_EntryLine() {
	global _HOTSTRING_ENTRY_PATTERN
	Line := '"diner" = { output = "dîner", is_word = true, auto_expand = false, is_case_sensitive = false, final_result = false, conflicts = ["de", "en"] }'
	AssertTrue(RegExMatch(Line, _HOTSTRING_ENTRY_PATTERN, &Match), "a tagged entry is still an entry")
	AssertEqual("dîner", Match[2])
	AssertEqual("true", Match[3], "the flags before the tag are read")
	AssertEqual("de,en", HS_EntryLineConflicts(Line))
	AssertEqual("", HS_EntryLineConflicts('"cote" = { output = "côte" }'))
	Mixed := '"x" = { conflicts = ["en"], output = "y", final_result = true }'
	AssertTrue(RegExMatch(Mixed, _HOTSTRING_ENTRY_PATTERN, &Match2), "the tag in any position")
	AssertEqual("true", Match2[6], "a member after the tag is read")
}
Test("language conflicts: the entry pattern reads a tagged entry (language-conflicts-reader)",
	TestLanguageConflicts_EntryLine)

TestLanguageConflicts_CacheColumn() {
	Row := "french_autocorrection`taccents`t`tdiner`tdîner`t0`t0`t0`t`tde,en`n"
	Rows := _HotstringsCacheReadTsv(HS_CACHE_FORMAT_HEADER . Row)
	AssertEqual("de,en", Rows.SourceOrder[1][2][8], "the cache carries the tag")
	AssertThrows(() => _HotstringsCacheReadTsv(HS_CACHE_FORMAT_HEADER
		. "french_autocorrection`taccents`t`tdiner`tdîner`t0`t0`t0`t`tEN!`n"), "a malformed tag rebuilds the cache")
	AssertThrows(() => _HotstringsCacheReadTsv("# source-order-v1`n"
		. "french_autocorrection`taccents`t`tdiner`tdîner`t0`t0`t0`t`n"), "a v1 cache is rebuilt")
}
Test("language conflicts: the TSV cache carries the tag (language-conflicts-cache)",
	TestLanguageConflicts_CacheColumn)

TestLanguageConflicts_DisabledEntry() {
	global _LC_Settings, _LC_LastEntry, _LC_LastHwnd
	Saved := _LC_Settings, SavedHidden := A_DetectHiddenWindows
	HSE_RegistryClear()
	try {
		LanguageConflicts_Publish(Map("disabled_entries", ["french_autocorrection/accents/diner"]))
		Rows := [["", "diner", "dîner", false, false, false, "", "en"], ["", "cote", "côte", false, false, false, "", ""]]
		_HsCacheRegisterRows("french_autocorrection.accents", Rows, {TimeActivationSeconds: 0}, Map())
		Registered := Map()
		for _, Specs in HSE_RegistryByLastChar
			for Spec in Specs
				Registered[StrLower(Spec.Trigger)] := Spec
		AssertFalse(Registered.Has("diner"), "a disabled entry is not registered, in any case variant")
		AssertTrue(Registered.Has("cote"), "the other entries of its section are")
		AssertEqual("cote", Registered["cote"].SourceTrigger, "a bundled Spec names its written trigger")
		; The script's own window stands for the one typed in; it is hidden.
		DetectHiddenWindows(true)
		LanguageConflicts_NoteFired(Registered["cote"], A_ScriptHwnd)
		AssertEqual("french_autocorrection/accents/cote", LanguageConflicts_LastEntry()["key"])
		AssertEqual(StrLower(WinGetProcessName("ahk_id " . A_ScriptHwnd)), LanguageConflicts_LastApp(),
			"the executable of the window it fired in is named")
	} finally {
		_LC_Settings := Saved, _LC_LastEntry := 0, _LC_LastHwnd := 0
		DetectHiddenWindows(SavedHidden)
		HSE_RegistryClear()
	}
}
Test("language conflicts: a disabled entry is not registered (language-conflicts-disabled)",
	TestLanguageConflicts_DisabledEntry)
