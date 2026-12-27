; tests/unit/onboarding/test_answers_gaps.ahk

; ==============================================================================
; MODULE: Onboarding Answer Reading Tests
; DESCRIPTION:
; How the wizard reads its shipped catalogue and the values in force: read once
; as UTF-8, a refused file named, a tap-hold key never taken from config.toml,
; and what the log keeps of each reading.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk





; ============================
; ============================
; ======= 1/ Catalogue =======
; ============================
; ============================

; Runs Body in a private folder that stands for the shared tree, with no
; catalogue read yet.
_OAG_WithSharedFolder(Body) {
	global _SharedDir, _OnboardingCatalogue
	static Serial := 0
	Saved := [_SharedDir, _OnboardingCatalogue]
	Folder := TestLongTemp() . "\ergopti-answers-gaps-" . A_ScriptHwnd . "-" . A_TickCount . "-" . ++Serial
	DirCreate(Folder . "\ui\_generated")
	try {
		_SharedDir := Folder, _OnboardingCatalogue := ""
		Body.Call(Folder)
	} finally {
		_SharedDir := Saved[1], _OnboardingCatalogue := Saved[2]
		DirDelete(Folder, true)
	}
}

_OAG_ReadOnceAsUtf8(Folder) {
	Path := Folder . "\ui\_generated\onboarding_catalogue.json"
	FileAppend(_OAR_Text('{"magic_key":{"path":"p.magic","default":"★","max_characters":1}}'), Path, "UTF-8-RAW")
	First := OnboardingCatalogue()
	AssertEqual("★", First["entries"]["p.magic"]["default"], "the page shows the character the file holds")
	FileDelete(Path)
	AssertTrue(OnboardingCatalogue() == First, "a later page asks the catalogue already read")
}
Test("onboarding catalogue: read once, as UTF-8 (onboarding-answers-reading)",
	_OAG_WithSharedFolder.Bind(_OAG_ReadOnceAsUtf8))

_OAG_RefusalNamesTheFault() {
	for Row in [["[]", "unsupported format"], ['{"schema_version":2,"platforms":{"windows":{"pages":[]}}}',
		"unsupported format"], ['{"schema_version":1}', "no pages for windows"],
		[_OAR_Text("", "1", "linux"), "no pages for windows"],
		['{"schema_version":1,"platforms":{"windows":{"pages":{}}}}', "no pages for windows"]] {
		Said := ""
		try OnboardingCatalogueIndex(Row[1])
		catch ValueError as Err
			Said := Err.Message
		AssertContains(Said, Row[2], "the log can say why nothing is asked: " . Row[1])
	}
}
Test("onboarding catalogue: an unusable file is refused by its fault (onboarding-answers-reading)",
	_OAG_RefusalNamesTheFault)





; ==================================
; ==================================
; ======= 2/ Values in force =======
; ==================================
; ==================================

_OAG_OnlyWizardPaths() {
	Index := Map("entries", Map("hold.caps", _OAR_Entry("tap_hold_key", "key", "caps"), "a.one", _OAR_Entry("switch"),
		"a.two", _OAR_Entry("choice"), ".rootless", _OAR_Entry("switch"), "mutated.rootless", _OAR_Entry("switch")))
	Values := OnboardingCurrentValues(Index, Map("hold", Map("caps", true), "a", Map("one", 1, "two", "x", "three", 3),
		"", Map("rootless", 1)))
	AssertEqual(2, Values.Count, "neither a tap-hold key nor a key without a section comes from config.toml")
	AssertEqual(1, Values["a.one"])
	AssertEqual("x", Values["a.two"])
	Named := OnboardingCurrentValues(Index, Map("mutated", Map("rootless", 1)))
	AssertEqual(1, Named["mutated.rootless"], "the same key under its own section is an answer")
}
Test("onboarding values: config.toml answers only its own wizard paths (onboarding-answers-reading)", _OAG_OnlyWizardPaths)

_OAG_Reading() {
	Folder := _TOAN_NewFolder()
	Path := Folder . "\config.toml", Keys := Folder . "\tap_hold.toml"
	Read() => OnboardingReadCurrentValues(OnboardingCatalogue(), Path)
	Values := ""
	try {
		AssertTrue(FSWrite(Path, '[hotstrings]`ntrigger_char = ";"`ntyped_languages = ["en"]`n[gestures]`nenabled = true`n'))
		Lines := _OBLOG_Capture(() => Values := Read())
		AssertEqual('{"gestures.enabled":true,"hotstrings.trigger_char":";","hotstrings.typed_languages":["en"]}',
			OnboardingValuesJson(Values), "two answers of one section are both shown")
		AssertEqual(1, _OBLOG_Count(Lines, "Reading the wizard values of " . Path))
		AssertEqual(1, _OBLOG_Count(Lines, "Read 3 wizard value(s) from " . Path))
		AssertTrue(FSWrite(Keys, '[tap_hold.keys.left_alt]`ntap_action = [`n'))
		Lines := _OBLOG_Capture(() => Values := Read())
		AssertTrue(Values is String && Values != "", "the page is told why the tap-hold file cannot be shown")
		AssertEqual(1, _OBLOG_Count(Lines, "The tap-hold keys at " . Keys . " could not be read: " . Values))
		AssertTrue(FSWrite(Path, "[gestures]`nenabled = [`n"))
		Lines := _OBLOG_Capture(() => Values := Read())
		AssertEqual("the configuration at " . Path . " could not be read", Values)
		AssertEqual(1, _OBLOG_Count(Lines, "The configuration at " . Path . " could not be read."))
	} finally _TOAN_DeleteFolder(Folder)
}
Test("onboarding values: a reading is logged and its refusal names the file (onboarding-answers-reading)", _OAG_Reading)

_OAG_UnshownValue() {
	Json := ""
	Lines := _OBLOG_Capture(() => Json := OnboardingValuesJson(Map("a.date", Map(), "b", 1)))
	AssertEqual('{"b":1}', Json)
	AssertEqual(1, _OBLOG_Count(Lines, "a.date holds a value the wizard cannot show"))
}
Test("onboarding values: a value the page cannot show is logged (onboarding-answers-reading)", _OAG_UnshownValue)
