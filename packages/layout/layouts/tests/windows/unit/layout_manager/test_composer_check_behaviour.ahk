; tests/unit/layouts/layout_manager/test_composer_check_behaviour.ahk

; ==============================================================================
; MODULE: Composer Check Behaviour Tests (Windows)
; DESCRIPTION:
; The report and the run of layouts/ui/layout_manager/composer_check.ahk against
; collaborators that answer in every way the host can: the closed value grammar,
; how each value is spelled, which step fails for which cause, and that a run is
; settled once however many times the host answers.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Collaborators of a run that never touch the disk: Seen receives every host call.
_LKB_Deps(Seen, Overrides := 0) {
	Deps := Map("config_dir", "C:\cfg\", "local_dir", "C:\cfg\layouts\", "selected", () => "",
		"fixture", () => Map("declaration", "the declaration", "keylayout", "the layout"),
		"installed", (LocalDir) => Map(), "exists", (Path) => "",
		"read_local", (Id, LocalDir) => Map("id", Id, "dir", LocalDir),
		"ready", (Copy) => 47,
		"handle", (Action, Payload, HostDeps) => (Seen.Push(Map("action", Action, "payload", Payload, "deps", HostDeps)),
			_LKB_Answer(HostDeps, Action, 1), true))
	if Overrides is Map
		for Key, Value in Overrides
			Deps[Key] := Value
	return Deps
}

_LKB_Answer(HostDeps, Action, Ok, Code := "") {
	HostDeps["push"].Call("composerResult", Map("action", Action, "ok", Ok, "code", Code))
}

; Runs the check and returns "id=state:value …", asserting it reports once.
_LKB_Run(Seen, Overrides := 0) {
	global _ComposerCheckBusy
	Reports := []
	AssertFalse(_ComposerCheckBusy, "no check is pending before the run")
	AssertTrue(ComposerCheck_Run((Report) => Reports.Push(Report), _LKB_Deps(Seen, Overrides)))
	AssertEqual(1, Reports.Length, "the run reports exactly once")
	AssertFalse(_ComposerCheckBusy, "a finished run leaves the check free")
	return _LCC_Steps(Reports[1])
}

_LKB_Raise(*) {
	throw Error("raised by the test")
}





; =============================
; =============================
; ======= 2/ The report =======
; =============================
; =============================

_LKB_StepIdentity() {
	Report := ComposerCheck_NewReport()
	AssertEqual(0, Report["steps"].Length)
	AssertTrue(ComposerCheck_Passed(Report), "nothing failed yet")
	for Id in ["", 5, Map()] {
		Raised := 0
		try ComposerCheck_Step(Report, Id, "pass")
		catch as Err
			Raised := Err
		Assert(Raised is ValueError, "a step needs a text identity")
	}
	Raised := 0
	try ComposerCheck_Step(Report, "a", "PASSED")
	catch as Err
		Raised := Err
	Assert(Raised is ValueError, "an unknown state is refused")
	AssertEqual("PASSED", Raised.Extra)
	AssertEqual(0, Report["steps"].Length, "a refused step is not recorded")
	ComposerCheck_Step(Report, "a", "fail", "code_1")
	ComposerCheck_Step(Report, "b", "pass")
	AssertEqual("a=fail:code_1 b=pass", _LCC_Steps(Report), "a refused identity stays free")
	AssertFalse(ComposerCheck_Passed(Report), "a later success does not undo a failure")
}
Test("composer check behaviour: a step needs an identity and a known state, and a failure is final", _LKB_StepIdentity)

_LKB_RecordIdentity() {
	Report := ComposerCheck_NewReport()
	AssertEqual("check=network verdict=pass steps=0", ComposerCheck_LogLine(Report, "network"),
		"the network check shares the record under its own identity")
	ComposerCheck_Step(Report, "proxy", "info", 3)
	AssertEqual("check=composer verdict=pass steps=1 proxy=info:3", ComposerCheck_LogLine(Report))
}
Test("composer check behaviour: the evidence record names the check it belongs to", _LKB_RecordIdentity)

_LKB_ValueCharacters() {
	for Value in ["AZaz09", "a_b", "a.b", "a:b", "a+b", "a-b", 0]
		AssertEqual(String(Value), ComposerCheck_SanitizeValue(Value), "allowed")
	for Value in ["a b", "a@b", "a[b", "a``b", "a{b", "é", "a,b", "a=b"]
		AssertEqual("redacted", ComposerCheck_SanitizeValue(Value), "outside the grammar: " . Value)
}
Test("composer check behaviour: a step value holds only letters, digits and . _ : + -", _LKB_ValueCharacters)

; A catalogue that spells only the given keys.
_LKB_Catalogue(Entries) => (Key) => Entries.Get(Key, Key)

_LKB_TokenSpelling() {
	Translate := _LKB_Catalogue(Map("field_check.value.http_n", "HTTP {1}", "field_check.value.http_n_direct", "HTTP {1} direct",
		"field_check.value.required_scheme", "requires {1}", "field_check.value.kept", "conserved"))
	for Token, Text in Map("http_407", "HTTP 407", "http_200_direct", "HTTP 200 direct", "required_ntlm", "requires ntlm",
			"kept", "conserved", "12", "12", "-3", "-3", "1.2.3", "1.2.3", "http_x", "http_x", "-", "-", "3a", "3a")
		AssertEqual(Text, ComposerCheck_DisplayToken(Token, Translate), Token)
	; A family the catalogue does not spell falls to the generic wording.
	Generic := _LKB_Catalogue(Map("field_check.value.other", "code {1}"))
	AssertEqual("code http_200", ComposerCheck_DisplayToken("http_200", Generic))
	AssertEqual("code 3a", ComposerCheck_DisplayToken("3a", Generic), "a number has nothing but digits and dots")
	AssertEqual("7", ComposerCheck_DisplayToken("7", Generic))
}
Test("composer check behaviour: a value token is spelled by its own key, its family, then the generic wording",
	_LKB_TokenSpelling)

_LKB_ValueSpelling() {
	Translate := _LKB_Catalogue(Map("common.label_value", "{1} = {2}"))
	for Value, Text in Map("a", "a", "a:b", "a = b", "a:b:c", "a = b = c", "a+b", "a, b", "+a++b+", "a, b", "a:", "a",
			":a", ":a", "x:1+y", "x = 1, y", "", "")
		AssertEqual(Text, ComposerCheck_DisplayValue(Value, Translate), "value <" . Value . ">")
}
Test("composer check behaviour: + separates alternatives and : pairs a name with its detail", _LKB_ValueSpelling)

_LKB_ReportText() {
	Report := ComposerCheck_NewReport()
	Echo := (Key) => Key
	AssertEqual("field_check.verdict_pass`n", ComposerCheck_Text(Report, Echo))
	ComposerCheck_Step(Report, "one", "pass")
	ComposerCheck_Step(Report, "two", "info", 4)
	AssertEqual("field_check.verdict_pass`n`n[OK] field_check.step.one`n[i] field_check.step.two: 4",
		ComposerCheck_Text(Report, Echo))
}
Test("composer check behaviour: a passing report opens with the pass verdict", _LKB_ReportText)





; ==========================
; ==========================
; ======= 3/ The run =======
; ==========================
; ==========================

_LKB_FreshRun() {
	Seen := []
	AssertEqual("composer_fixture=pass composer_mode=info:fresh composer_install=pass composer_copy=pass "
		. "composer_ready=pass:keys:47 composer_cleanup=pass", _LKB_Run(Seen))
	AssertEqual(2, Seen.Length, "one save, one removal")
	AssertEqual("composer_save", Seen[1]["action"])
	AssertEqual("composer_remove", Seen[2]["action"])
	AssertEqual("the declaration", Seen[1]["payload"]["declaration"])
	AssertEqual("the layout", Seen[1]["payload"]["keylayout"])
	AssertEqual(0, Seen[1]["payload"]["use"], "the check never selects its layout")
	AssertEqual(0, Seen[2]["payload"].Count)
	for Call in Seen {
		AssertEqual("C:\cfg\", Call["deps"]["config_dir"])
		AssertEqual("C:\cfg\layouts\", Call["deps"]["local_dir"])
	}
}
Test("composer check behaviour: a fresh run saves the shipped files unused, then removes them", _LKB_FreshRun)

_LKB_ExistingMarks() {
	Existing := "composer_fixture=pass composer_mode=info:existing composer_install=skip:kept composer_copy=pass "
		. "composer_ready=pass:keys:47 composer_cleanup=skip:kept"
	Asked := []
	for Mark in [Map("installed", (LocalDir) => Map("composed", Map())), Map("selected", () => "composed"),
			Map("exists", (Path) => (Asked.Push(Path), "A"))] {
		Seen := []
		AssertEqual(Existing, _LKB_Run(Seen, Mark), "any trace of a composition is the user's")
		AssertEqual(0, Seen.Length, "the host is asked for nothing")
	}
	AssertEqual("C:\cfg\layout_composer\composition.json", _LCC_Join(Asked))
	Seen := []
	Others := Map("installed", (LocalDir) => Map("ergol", Map()), "selected", () => "ergol")
	AssertContains(_LKB_Run(Seen, Others), "composer_mode=info:fresh", "another layout is no composition")
	AssertEqual("composer_fixture=pass composer_mode=fail:record_unreadable", _LKB_Run(Seen, Map("installed", _LKB_Raise)))
}
Test("composer check behaviour: a composition installed, selected or stored is only verified", _LKB_ExistingMarks)

_LKB_HostRefusals() {
	Start := "composer_fixture=pass composer_mode=info:fresh "
	Calls := []
	AssertEqual(Start . "composer_install=fail:refused composer_cleanup=fail:refused",
		_LKB_Run(Calls, Map("handle", (Action, *) => (Calls.Push(Action), false))))
	AssertEqual("composer_save|composer_remove", _LCC_Join(Calls), "a refused save is still cleaned up")
	Failing(Failed, Code) => (Action, Payload, HostDeps) =>
		(_LKB_Answer(HostDeps, Action, Action == Failed ? 0 : 1, Action == Failed ? Code : ""), true)
	AssertEqual(Start . "composer_install=fail:write_failed composer_cleanup=pass",
		_LKB_Run([], Map("handle", Failing("composer_save", "write_failed"))))
	Verified := Start . "composer_install=pass composer_copy=pass composer_ready=pass:keys:47 "
	AssertEqual(Verified . "composer_cleanup=fail:busy", _LKB_Run([], Map("handle", Failing("composer_remove", "busy"))))
	AssertEqual(Verified . "composer_cleanup=fail:failed", _LKB_Run([], Map("handle", Failing("composer_remove", ""))),
		"a failure without a code still has a value")
	AssertEqual(Start . "composer_install=pass composer_copy=fail:unreadable composer_ready=skip:no_copy composer_cleanup=pass",
		_LKB_Run([], Map("read_local", _LKB_Raise)))
	AssertEqual(Start . "composer_install=pass composer_copy=pass composer_ready=fail:refused composer_cleanup=pass",
		_LKB_Run([], Map("ready", _LKB_Raise)))
	AssertEqual("composer_fixture=pass composer_mode=info:fresh internal_error=fail:raised", _LKB_Run([], Map("handle", _LKB_Raise)))
}
Test("composer check behaviour: each host refusal is the step it belongs to", _LKB_HostRefusals)

; What the removal leaves is looked up again after it, never taken from its answer.
_LKB_LeftBehind() {
	Counter := {Installed: 0, Exists: 0}
	Leaves(Name, Before, After) => (*) => (Counter.%Name% += 1, Counter.%Name% > 1 ? After : Before)
	AssertContains(_LKB_Run([], Map("installed", Leaves("Installed", Map(), Map("composed", Map())))),
		"composer_cleanup=fail:left_behind", "a layout still recorded")
	AssertContains(_LKB_Run([], Map("exists", Leaves("Exists", "", "A"))),
		"composer_cleanup=fail:left_behind", "a declaration still stored")
	Reads := {Count: 0}
	Unreadable(LocalDir) {
		Reads.Count += 1
		if Reads.Count > 1
			throw Error("unreadable")
		return Map()
	}
	AssertContains(_LKB_Run([], Map("installed", Unreadable)), "composer_cleanup=fail:left_behind",
		"a record that cannot be read proves no removal")
}
Test("composer check behaviour: a removal passes only when nothing of the composition is left", _LKB_LeftBehind)

_LKB_AnswersOnce() {
	; Pushes of another name or action are not this step's answer; a repeated or late one changes nothing.
	Kept := []
	Noisy(Action, Payload, HostDeps) {
		Kept.Push(HostDeps)
		HostDeps["push"].Call("updateState", Map("action", Action, "ok", 0, "code", "noise"))
		_LKB_Answer(HostDeps, "composer_other", 0, "noise")
		_LKB_Answer(HostDeps, Action, 1)
		return true
	}
	Expected := "composer_fixture=pass composer_mode=info:fresh composer_install=pass composer_copy=pass "
		. "composer_ready=pass:keys:47 composer_cleanup=pass"
	Reports := []
	AssertTrue(ComposerCheck_Run((Report) => Reports.Push(Report), _LKB_Deps([], Map("handle", Noisy))))
	AssertEqual(1, Reports.Length)
	AssertEqual(Expected, _LCC_Steps(Reports[1]))
	_LKB_Answer(Kept[1], "composer_save", 0, "late")
	_LKB_Answer(Kept[2], "composer_remove", 0, "late")
	AssertEqual(1, Reports.Length, "a late answer reports nothing again")
	AssertEqual(Expected, _LCC_Steps(Reports[1]), "and does not touch the report")
}
Test("composer check behaviour: only the answer to its own request settles a step, once", _LKB_AnswersOnce)

; The closing lines carry the verdict, and the evidence line the whole record.
_LKB_LogVerdict() {
	global COMPOSER_CHECK_TAG
	for Overrides, Verdict in Map(1, "pass", 2, "fail") {
		Lines := []
		LoggerSetTestSink((Line) => Lines.Push(Line))
		try Steps := _LKB_Run([], Overrides == 1 ? 0 : Map("ready", _LKB_Raise))
		finally LoggerClearTestSink()
		Records := 0, Closings := 0
		for Line in Lines {
			if !InStr(Line, "[" . COMPOSER_CHECK_TAG . "]")
				continue
			if InStr(Line, "Composer check result: check=composer verdict=" . Verdict . " steps=6 " . Steps)
				Records += 1
			if InStr(Line, "Composer check finished: " . Verdict . ".")
				Closings += 1
		}
		AssertEqual(1, Records, "one evidence record: " . Verdict)
		AssertEqual(1, Closings, "one closing line: " . Verdict)
	}
}
Test("composer check behaviour: the log holds one evidence record and one closing verdict", _LKB_LogVerdict)

_LKB_WindowTitle() {
	Shown := []
	Show := (Title, Text) => Shown.Push(Title . "|" . Text)
	ComposerCheck_ShowText("body", Show)
	ComposerCheck_ShowText("body", Show, "field_check.copy")
	AssertEqual(2, Shown.Length)
	AssertEqual(t("menu.debug.composer_check") . "|body", Shown[1])
	AssertEqual(t("field_check.copy") . "|body", Shown[2], "another check's report bears its own title")
	Report := ComposerCheck_NewReport()
	ComposerCheck_ShowReport(Report, Show, "field_check.copy")
	AssertEqual(t("field_check.copy") . "|" . ComposerCheck_Text(Report, t), Shown[3])
}
Test("composer check behaviour: a report's window is titled by the check that ran", _LKB_WindowTitle)

_LKB_CopyStrict() {
	Notices := []
	for Writer in [(Value) => 0, (Value) => "", (Value) => "written", (Value) => 2]
		AssertFalse(ComposerCheck_CopyReport("r", Writer, (Notice) => Notices.Push(Notice)),
			"only a confirmed write is a copy")
	AssertEqual(0, Notices.Length)
}
Test("composer check behaviour: a clipboard answer other than true is not a copy", _LKB_CopyStrict)
