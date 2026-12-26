; tests/unit/hotstrings/engine/catalogue/families/test_typed_languages.ahk

; ==============================================================================
; MODULE: Typed Languages and Corrections Turned Off
; DESCRIPTION:
; The languages the user also types, for every application or for one, and the
; single corrections they turned off: what a stored value gives, what a click
; stores, what the matcher then reads and what the menu names.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include ../../../../../../hotstrings/engine/catalogue/language_conflicts.ahk





; ============================
; ============================
; ======= 1/ Languages =======
; ============================
; ============================

_TYL_Codes() {
	Known := LanguageConflicts_Languages()
	Assert(Known.Length >= 3)
	loop Known.Length
		AssertEqual(2 ** (A_Index - 1), LanguageConflicts_Bit(Known[A_Index]), "each language has its own bit")
	for Code in ["", "xx", StrUpper(Known[1]), 1, [Known[1]]]
		AssertTrue(LanguageConflicts_Bit(Code) is Integer && LanguageConflicts_Bit(Code) == 0, "no language " . A_Index)
	AssertEqual(5, LanguageConflicts_TagMask([Known[1], Known[3], "xx", Known[1]]))
	AssertEqual(0, LanguageConflicts_TagMask([]))
	for List in [[], [Known[1]], [Known[2], Known[1]]]
		AssertTrue(LanguageConflicts_ValidLanguages(List) is Integer && LanguageConflicts_ValidLanguages(List) == 1, "list " . A_Index)
	for List in [Known[1], Map(), [Known[1], Known[1]], [Known[1], "xx"], [1]]
		AssertEqual(0, LanguageConflicts_ValidLanguages(List), "refused list " . A_Index)
}
Test("typed languages: each known language counts once (typed-languages)", _TYL_Codes)

_TYL_Lists() {
	Given := ["b", "c", "B", "a", "b"]
	AssertTrue(LanguageConflicts_Join(LanguageConflicts_Sorted(Given), "") == "Babbc", "in order, capitals first, none lost")
	AssertEqual("bcBab", LanguageConflicts_Join(Given, ""), "the given list is not touched")
	AssertEqual("", LanguageConflicts_Join([], ","))
	AssertEqual("a, b, c", LanguageConflicts_Join(["a", "b", "c"], ", "))
	AssertEqual("a", LanguageConflicts_Join(["a"], ", "))
	Check(Tag) {
		Known := LanguageConflicts_CheckTag(Tag, &Unknown)
		return _JoinParts(Known) . " / " . _JoinParts(Unknown)
	}
	AssertEqual("en fr / xx Integer", Check(["en", "xx", "fr", 5]))
	AssertEqual(" / en", Check("en"), "a tag is a list")
	AssertEqual(" / 5", Check(5))
	AssertEqual(" / ", Check(""))
	LanguageConflicts_CheckTag("", &Unknown)
	AssertEqual(0, Unknown.Length, "no tag, nothing to report")
	AssertEqual("de en", _JoinParts(LanguageConflicts_Toggled(["en"], "de")))
	AssertEqual("fr", _JoinParts(LanguageConflicts_Toggled(["en", "fr"], "en")))
	AssertEqual("ValueError: Not a typed language: xx", _EXP_Answer(LanguageConflicts_Toggled.Bind(["en"], "xx")))
}
Test("typed languages: a click adds or removes one language (typed-languages)", _TYL_Lists)

_TYL_EntryKeys() {
	AssertEqual("french_1/s_2/A/b c", LanguageConflicts_EntryKey("french_1", "s_2", "A/b c"))
	for Row in [["French", "s", "t", "group id"], ["", "s", "t", "group id"], [5, "s", "t", "group id"], ["ext:a", "s", "t", "group id"],
		["g", "S", "t", "section id"], ["g", "", "t", "section id"], ["g", 5, "t", "section id"], ["g", "s", "", "trigger"], ["g", "s", 5, "trigger"]] {
		AssertEqual("ValueError: A disabled entry needs a " . Row[4] . ".",
			_EXP_Answer(LanguageConflicts_EntryKey.Bind(Row[1], Row[2], Row[3])), "key " . A_Index)
		AssertTrue(LanguageConflicts_FiredEntry(Row[1], Row[2], Row[3]) == 0, "nothing to offer " . A_Index)
	}
	Fired := LanguageConflicts_FiredEntry("g", "s", "T/1")
	AssertEqual("2 g/s/T/1 T/1", Fired.Count . " " . Fired["key"] . " " . Fired["trigger"])
	Parsed := LanguageConflicts_ParseEntryKey("g_1/s/T/1`n2")
	AssertEqual("3 g_1 s T/1`n2", Parsed.Count . " " . Parsed["group"] . " " . Parsed["section"] . " " . Parsed["trigger"])
	for Key in [5, "", "g/s/", "g/s", "G/s/t", "g/S/t", "/s/t", "g//t", " g/s/t"]
		AssertTrue(LanguageConflicts_ParseEntryKey(Key) == 0, "no key " . A_Index)
}
Test("typed languages: a correction is named by group, section and trigger (typed-languages)", _TYL_EntryKeys)





; ================================
; ================================
; ======= 2/ Stored values =======
; ================================
; ================================

; The settings a table gives, « reported leaves / languages / apps / disabled ».
_TYL_Resolve(Table) {
	Outdated := []
	Settings := LanguageConflicts_Resolve(Table, (Path) => Outdated.Push(Path))
	Apps := ""
	for App, List in Settings["apps"]
		Apps .= App . "=" . LanguageConflicts_Join(List, "+") . ";"
	AssertEqual(4, Settings.Count)
	AssertEqual(Settings["disabled"].Length, Settings["disabled_set"].Count)
	return _JoinParts(Outdated) . " / " . _JoinParts(Settings["languages"]) . " / " . Apps . " / " . _JoinParts(Settings["disabled"])
}

_TYL_Resolves() {
	AssertEqual(" / en fr / Word.exe=de+en; / g/s/a g/s/b", _TYL_Resolve(Map("typed_languages", ["fr", "en"],
		"typed_languages_apps", Map("Word.exe", ["en", "de"]), "disabled_entries", ["g/s/b", "g/s/a", "g/s/b"])))
	Empty := " / " . _JoinParts(ManifestDefaultFor("hotstrings.typed_languages")) . " /  / "
	AssertEqual(Empty, _TYL_Resolve(Map()))
	AssertEqual(Empty, _TYL_Resolve(0), "no table at all")
	for Value in ["en", ["xx"]]
		AssertEqual("hotstrings.typed_languages /  /  / ", _TYL_Resolve(Map("typed_languages", Value)))
	for Value in [["en"], Map("", ["en"]), Map("a.exe", ["xx"]), Map(5, ["en"]), Map("a.exe", ["en"], "b.exe", "en")]
		AssertEqual("hotstrings.typed_languages_apps / en /  / ",
			_TYL_Resolve(Map("typed_languages", ["en"], "typed_languages_apps", Value)), "applications " . A_Index)
	for Value in ["g/s/a", ["g/s/a", "bad"]]
		AssertEqual("hotstrings.disabled_entries /  /  / ", _TYL_Resolve(Map("typed_languages", [], "disabled_entries", Value)))
	; Without a reporter an outdated table still reads as its defaults.
	Settings := LanguageConflicts_Resolve(Map("typed_languages", 5, "typed_languages_apps", 5, "disabled_entries", 5))
	AssertEqual("0 0 0", Settings["languages"].Length . " " . Settings["apps"].Count . " " . Settings["disabled"].Length)
}
Test("typed languages: a value of another shape is reported and dropped (typed-languages)", _TYL_Resolves)

_TYL_Applications() {
	Settings := LanguageConflicts_Resolve(Map("typed_languages", ["en"], "typed_languages_apps", Map("Word.exe", ["fr"], "a.exe", [])))
	For_(Platform, App) {
		InForce := LanguageConflicts_LanguagesFor(Settings, Platform, App)
		return _JoinParts(InForce["languages"]) . "/" . InForce["overridden"]
	}
	for Row in [["windows", " WORD.exe`r`n", "fr/1"], ["windows", "word", "en/0"], ["windows", "A.EXE", "/1"], ["windows", "", "en/0"],
		["windows", 5, "en/0"], ["macos", "Word.exe`t", "fr/1"], ["macos", "word.exe", "en/0"]]
		AssertEqual(Row[3], For_(Row[1], Row[2]), Row[1] . " " . A_Index)
	With(Platform, App, List) {
		Text := ""
		for Name, Value in LanguageConflicts_AppsWith(Settings, Platform, App, List)
			Text .= Name . "=" . LanguageConflicts_Join(Value, "+") . ";"
		return Text
	}
	AssertEqual("a.exe=;word.exe=en+fr;", With("windows", "WORD.EXE", ["fr", "en"]), "one line per application")
	AssertEqual("Word.exe=fr;a.exe=;word.exe=en;", With("macos", "word.exe", ["en"]))
	AssertEqual("a.exe=;", With("windows", "word.exe", ""), "back to the general list")
	AssertEqual("Word.exe=fr;a.exe=;b.exe=;", With("windows", "b.exe", []), "an application may type none of them")
	AssertEqual("fr", _JoinParts(Settings["apps"]["Word.exe"]), "the settings in force stay until they are stored")
	AssertEqual("ValueError: An application identity is required to set its typed languages.",
		_EXP_Answer(LanguageConflicts_AppsWith.Bind(Settings, "windows", " ", ["en"])))
	AssertEqual("ValueError: An application identity is required to set its typed languages.",
		_EXP_Answer(LanguageConflicts_AppsWith.Bind(Settings, "windows", 5, ["en"])))
	for List in ["en", ["xx"]]
		AssertEqual("ValueError: Not a list of typed languages.", _EXP_Answer(LanguageConflicts_AppsWith.Bind(Settings, "windows", "b", List)))
}
Test("typed languages: an application may have its own list (typed-languages)", _TYL_Applications)

_TYL_DisabledList() {
	Settings := Map("disabled", ["g/s/b", "g/s/B"])
	With(Key, Off) => _JoinParts(LanguageConflicts_DisabledWith(Settings, Key, Off))
	AssertTrue(With("g/s/a", true) == "g/s/B g/s/a g/s/b")
	AssertTrue(With("g/s/b", true) == "g/s/B g/s/b", "turned off once")
	AssertTrue(With("g/s/b", false) == "g/s/B", "a capital makes another correction")
	AssertTrue(With("g/s/c", false) == "g/s/B g/s/b")
	AssertEqual("ValueError: Not a disabled-entry key: bad", _EXP_Answer(LanguageConflicts_DisabledWith.Bind(Settings, "bad", true)))
}
Test("typed languages: one correction is turned off or back on (typed-languages)", _TYL_DisabledList)

_TYL_SectionOfCache() {
	Text(Cache) {
		Out := ""
		for Leaf, Value in LanguageConflicts_SectionOfCache(Cache)
			Out .= Leaf . "=" . (Value is Map ? "map" . Value.Count : Value) . ";"
		return Out
	}
	Nested := Map("a", 1), Flat := Map("a", 1, "b", 2)
	AssertEqual("disabled_entries=D;typed_languages=L;typed_languages_apps=map1;", Text(Map("hotstrings",
		Map("typed_languages", "L", "disabled_entries", "D", "typed_languages_apps", Nested, "other", 1), "hotstrings.typed_languages_apps", Flat)))
	AssertEqual("typed_languages_apps=map2;", Text(Map("hotstrings.typed_languages_apps", Flat)), "the table of its own")
	AssertEqual("", Text(Map("hotstrings", 5, "hotstrings.typed_languages_apps", 5)))
	AssertEqual("", Text(0))
}
Test("typed languages: the stored leaves are found where the file puts them (typed-languages)", _TYL_SectionOfCache)





; ===========================
; ===========================
; ======= 3/ In force =======
; ===========================
; ===========================

; Runs Body and gives back the published settings and the last correction.
_TYL_Published(Body) {
	global _LC_Settings, _LC_LastEntry, _LC_LastHwnd
	State := LanguageConflicts_MatchState()
	Saved := [_LC_Settings, _LC_LastEntry, _LC_LastHwnd, State.hwnd, State.mask, State.resolve]
	try Body.Call(State)
	finally {
		_LC_Settings := Saved[1], _LC_LastEntry := Saved[2], _LC_LastHwnd := Saved[3]
		State.hwnd := Saved[4], State.mask := Saved[5], State.resolve := Saved[6]
	}
}

_TYL_Publishes() {
	_TYL_Published(Body)
	Body(State) {
		global _LC_Settings, HSE_RuntimeDecisionGeneration
		AssertTrue(State == LanguageConflicts_MatchState(), "the matcher and the menu share one state")
		_LC_Settings := 0
		AssertEqual(0, LanguageConflicts_Settings()["apps"].Count, "neutral before the start read the file")
		AssertEqual(0, LanguageConflicts_IsDisabled("g", "s", "a"))
		State.hwnd := 7, State.mask := 7, Before := HSE_RuntimeDecisionGeneration
		LanguageConflicts_Publish(Map("typed_languages", ["en", "fr"], "typed_languages_apps", Map("word.exe", ["de"])))
		AssertTrue(LanguageConflicts_Settings() == _LC_Settings)
		AssertEqual("-1 0", State.hwnd . " " . State.mask, "the window in front is read again")
		AssertTrue(State.resolve == LanguageConflicts_MaskForWindow)
		AssertTrue(HSE_RuntimeDecisionGeneration != Before, "a decision taken before is taken again")
		Mask(App) => _EXP_WithPorts(Map(LanguageConflicts_WindowApp, (_This, Hwnd) => Hwnd == 70 ? App : ""), () => State.resolve.Call(70))
		AssertEqual(LanguageConflicts_TagMask(["en", "fr"]), Mask("other.exe"))
		AssertEqual(LanguageConflicts_TagMask(["de"]), Mask("word.exe"))
		LanguageConflicts_Publish(Map("typed_languages", [], "typed_languages_apps", Map("word.exe", ["de"])))
		AssertTrue(State.resolve == LanguageConflicts_MaskForWindow, "one application's list is enough")
		LanguageConflicts_Publish(Map("typed_languages", ["en"]))
		AssertTrue(State.resolve == LanguageConflicts_MaskForWindow)
		LanguageConflicts_Publish(Map("typed_languages", [], "disabled_entries", ["g/s/A"]))
		AssertEqual(0, State.resolve, "nothing typed besides, nothing to ask")
		AssertEqual("1 1 0 0", LanguageConflicts_IsDisabled("g", "s", "A") . " " . LanguageConflicts_IsDisabled("G", "S", "A") . " "
			. LanguageConflicts_IsDisabled("g", "s", "a") . " " . LanguageConflicts_IsDisabled("g", "t", "A"))
		Warned := []
		loop 2
			_EXP_WithPorts(Map(LoggerWarn, (_This, Tag, Text, Values*) => Warned.Push(Format(Text, Values*))),
				() => LanguageConflicts_Publish(Map("typed_languages", "en")))
		AssertEqual(1, Warned.Length, "an outdated setting is told once")
		AssertEqual(1, InStr(Warned[1], "hotstrings.typed_languages "))
	}
}
Test("typed languages: a change reaches the matcher at once (typed-languages)", _TYL_Publishes)

_TYL_LastCorrection() {
	_TYL_Published(Body)
	Body(State) {
		global _LC_LastEntry, _LC_LastHwnd
		_LC_LastEntry := 0, _LC_LastHwnd := 0
		Process(_This, Title) => Title == "ahk_id 70" ? "Word.EXE" : _EXP_Throw("no window")
		Named(Action) => _EXP_WithPorts(Map(WinGetProcessName, Process), Action)
		AssertTrue(Named(LanguageConflicts_LastApp) == "", "nothing fired yet")
		AssertTrue(LanguageConflicts_LastEntry() == 0)
		Entry := { SourceTrigger: "Cote", Category: "French_1", Section: "Accents" }
		LanguageConflicts_NoteFired(Entry, 70)
		AssertEqual("french_1/accents/Cote", LanguageConflicts_LastEntry()["key"])
		AssertTrue(Named(LanguageConflicts_LastApp) == "word.exe")
		for Missing in ["SourceTrigger", "Category", "Section"] {
			Personal := Entry.Clone(), Personal.DeleteProp(Missing)
			LanguageConflicts_NoteFired(Personal, 71)
		}
		LanguageConflicts_NoteFired({ SourceTrigger: "a", Category: "ext:a:b", Section: "s" }, 71)
		AssertEqual("Cote", LanguageConflicts_LastEntry()["trigger"], "the user's own hotstrings are never offered")
		AssertTrue(Named(LanguageConflicts_LastApp) == "", "a closed window has no name")
		_TDK_WithWindows(Map("user32\GetForegroundWindow", (*) => 70), () => LanguageConflicts_NoteFired(Entry))
		AssertTrue(Named(LanguageConflicts_LastApp) == "word.exe", "the window in front when none is given")
		AssertTrue(LanguageConflicts_WindowApp(0) == "", "no window, no name")
	}
}
Test("typed languages: the menu names the last correction and its application (typed-languages)", _TYL_LastCorrection)
