; tests/unit/settings/engine/migration/records/test_unused_keys_scan.ahk

; ==============================================================================
; MODULE: Unused Key Scan Answers
; DESCRIPTION:
; What the cleanup offers for files its two readers see differently, for reserved
; root values and for inline feature records, and the reason it gives in the log
; when it offers nothing.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================================
; ===========================================
; ======= 1/ Files that offer nothing =======
; ===========================================
; ===========================================

; Scan answer as "status: section|key|kind|value; ..." for a private file holding Source.
_UKS_Scan(Source, &Log := "") {
	Answer := ""
	_MJR_With(Source, Body)
	return Answer
	Body(Path) {
		Log := _MJR_Log(Scan)
		Scan() {
			Answer := _UKS_Text(ConfigUnusedKeysFind(Path))
		}
	}
}

_UKS_Text(Scan) {
	return Scan["status"] . ":" . _UKS_Rows(Scan["keys"])
}

_UKS_Rows(Keys) {
	Text := ""
	for Entry in Keys
		Text .= (A_Index > 1 ? ";" : "") . " " . Entry["section"] . "|" . Entry["key"] . "|" . Entry["kind"] . "|" . Entry["value"]
	return Text
}

_UKS_UnreadableTextSaysWhy() {
	AssertEqual("malformed:", _UKS_Scan("[open`n", &Log))
	AssertContains(Log, "Cleanup cannot admit '", "the log names the file that is not TOML")
	; The bracket is text for TOML; the flat reader waits for its end and loses the list.
	AssertEqual("malformed:", _UKS_Scan("[a]`nl = ['''[''']`n[b]`nk = 1`n"), "a list one reader loses offers nothing")
}
Test("unused keys: a file one reader cannot follow offers nothing (unused-scan-malformed)", _UKS_UnreadableTextSaysWhy)

; Text in brackets inside a string is no section: the scan at startup raised on it.
_UKS_BracketedTextIsNoSection() {
	Quotes := Chr(34) . Chr(34) . Chr(34)
	for Line in ["[Do this now!]", "[done, next]", "[]", "[a.]"] {
		Source := "[note]`ns = " . Quotes . "`n" . Line . "`n" . Quotes . "`n[stale]`nk = 1`n"
		Answer := _UKS_Scan(Source)
		AssertContains(Answer, "ok:", Line)
		AssertContains(Answer, "stale|k|section|1", Line)
		AssertFalse(InStr(Answer, Line . "|"), "the text is not offered as a section: " . Line)
	}
	; This text could be a retired section but for its escape: nothing is offered.
	AssertEqual("unsupported:", _UKS_Scan("[note]`ns = " . Quotes . '`n[ahk."C:\path"]`n' . Quotes . "`n"))
}
Test("unused keys: a line of text in brackets stops no scan (unused-scan-bracketed-text)",
	_UKS_BracketedTextIsNoSection)

_UKS_AFailureDuringTheScanIsUnreadable() {
	global _TomlReadFailures
	Saved := _TomlReadFailures
	_MJR_With("[stale]`nk = 1`n", Body)
	Body(Path) {
		; Another reader of the same file reports a failure while this scan parses.
		Failures := Map(Path, true)
		Failures.DefineProp("Delete", { Call: (*) => 0 })
		try {
			_TomlReadFailures := Failures
			Answer := _UKS_Text(ConfigUnusedKeysFind(Path))
		} finally _TomlReadFailures := Saved
		AssertEqual("unreadable:", Answer)
		AssertEqual("ok: stale|k|section|1", _UKS_Text(ConfigUnusedKeysFind(Path)), "the next scan lists the key")
	}
}
Test("unused keys: a read failure during the scan offers nothing (unused-scan-unreadable)",
	_UKS_AFailureDuringTheScanIsUnreadable)

_UKS_AFailedProjectionSaysWhy() {
	Fail(*) {
		throw ValueError("no owner here")
	}
	ConfigTomlDecodeSnapshot.DefineProp("Call", { Call: Fail })
	try Answer := _UKS_Scan("[stale]`nk = 1`n[ahk.x]`nk = 1`n", &Log)
	finally ConfigTomlDecodeSnapshot.DeleteProp("Call")
	AssertEqual("malformed:", Answer, "half a list is never offered")
	AssertContains(Log, "Cleanup cannot project '")
	AssertContains(Log, "no owner here", "the log carries the reason")
}
Test("unused keys: a file the loader cannot project offers nothing and says why (unused-scan-projection)",
	_UKS_AFailedProjectionSaysWhy)





; =======================
; =======================
; ======= 2/ Rows =======
; =======================
; =======================

_UKS_RowsNameWhatBootIgnores() {
	for Row in [
		["values other readers own at the top of the file", "updater = 1`n_private = 2`nmutated = 3`n", "ok: |mutated|leaf|3"],
		["a table array shows its value", "[[stale]]`nk = 1`n", "ok: |stale|leaf|[{k = 1}]"],
		["a retired array shows as the whole root", "[[ahk.x]]`nk = 1`n", "ok: ahk||section|{x = [{k = 1}]}"],
		["a sequence written as a table is judged by its own reader", "[shortcuts.sequences]`nx = { b = 1 }`n", "ok:"],
		["an unknown child of an inline feature",
			'[hotstrings.autocorrection]`nbrands_consumer = { enabled = true, future = "x" }`n',
			'ok: hotstrings.autocorrection.brands_consumer|future|leaf|"x"']
	]
		AssertEqual(Row[3], _UKS_Scan(Row[2]), Row[1])
}
Test("unused keys: each row names what the loader ignores, with its value (unused-scan-rows)",
	_UKS_RowsNameWhatBootIgnores)

; The rows one inline record offers under Section, for a tree holding Seed there.
_UKS_Record(Section, Seed, Typed, TreeSeed := Seed) {
	Tree := Map(Section, TreeSeed), Keys := []
	Raw(Value) {
		if !(Value is Map)
			return TOML_RenderValue(Value)
		Out := Map()
		for Key, Child in Value
			Out[Key] := Raw(Child)
		return Out
	}
	_ConfigUnusedKeysClassifyRecord(Tree, Section, Seed, Typed, Raw(Typed), Keys)
	return _UKS_Rows(Keys)
}

_UKS_NestedRecordsAreJudgedToo() {
	Seed := Map("sub", Map("known", 1)), Typed := Map("sub", Map("known", 2, "gone", 3))
	AssertEqual(" feat.sub|gone|leaf|3", _UKS_Record("feat", Seed, Typed), "an unknown child of a nested table is offered")
	AssertEqual("", _UKS_Record("hotstrings", Map("terminators", Map("known", 1)), Map("terminators", Map("gone", 3))),
		"a nested table another reader owns is left alone")
	; The merge at boot opens a nested table only where the defaults hold one.
	for Name, Defaults in Map("no defaults", 0, "no such default", Map(), "a plain default", Map("sub", 1))
		AssertEqual("", _UKS_Record("feat", Defaults, Typed, Seed), Name . ": nothing below is judged")
}
Test("unused keys: a nested record is judged where its defaults hold a table (unused-scan-nested)",
	_UKS_NestedRecordsAreJudgedToo)
