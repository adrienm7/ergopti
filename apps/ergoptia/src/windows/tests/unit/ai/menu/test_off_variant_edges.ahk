; tests/unit/ai/menu/test_off_variant_edges.ahk

; ==============================================================================
; MODULE: AI-Off Selection Edges (Windows)
; DESCRIPTION:
; Where the selection is kept, what identifies a snapshot, what the log tells
; of each change, and the folder of a selection that was damaged. The fixtures
; are those of test_off_variant_selection.ahk.
;
; ROOT CAUSE ENCODED:
; The selection only shows at the next start: without its line in the log, a
; driver that loaded the wrong graph cannot be explained.
; ==============================================================================

#Requires AutoHotkey v2.0

_LAOE_Places() {
	SplitPath(AiOffVariant_Dir(), &Name, &Parent)
	SplitPath(Parent, , &Root)
	AssertEqual("ai_off", Name)
	AssertEqual(A_ScriptDir, Root, "beside the running script, which reads it as it loads")
	SplitPath(AiOffVariant_SnapshotPath(), &File, &Folder)
	AssertEqual(Parent, Folder, "the menus are kept beside the selection")
	AssertEqual("ai_off_menus.txt", File)
}
Test("AI-off edge: the selection is kept beside the running script", _LAOE_Places)

_LAOE_Key() {
	global BUNDLE_VERSION, _I18nLocale
	for Row in [[() => true, "saves"], [() => false, "read-only"]] {
		Key := _LAOV_With([[MenuManifest_SourceStamp, () => "stamp"], [ConfigFullStateCanPersist, Row[1]]], AiOffVariant_SnapshotKey)
		AssertEqual(BUNDLE_VERSION . "|" . _I18nLocale . "|stamp|" . (A_IsSuspended ? "paused" : "running") . "|" . Row[2], Key)
	}
}
Test("AI-off edge: a snapshot names its version, language, manifest and state", _LAOE_Key)

; Runs Body and gives the lines of the variant it logged.
_LAOE_Told(Body) {
	Lines := []
	_LAOV_WithLog(Lines, Body)
	return Lines
}

_LAOE_AssertTold(Lines, Text) {
	AssertEqual(1, Lines.Length, "one line: " . Text)
	AssertContains(Lines[1], "[INFO]")
	AssertContains(Lines[1], Text)
}

_LAOE_Log() {
	_LAOV_InFolder(Body)
	Body(Root) {
		_LAOE_AssertTold(_LAOE_Told(_AiOffVariant_Select), "The next start loads the AI-off variant.")
		AssertEqual(0, _LAOE_Told(_AiOffVariant_Select).Length, "a selection already made is no news")
		_LAOE_AssertTold(_LAOE_Told(AiOffVariant_Clear), "The next start loads the full AI runtime graph.")
	}
	_LAOE_AssertTold(_LAOE_Told(() => _LAOV_Refresh(true, false, Map())), "no longer serves this configuration")
	_LAOE_AssertTold(_LAOE_Told(() => _LAOV_Commit("enabled", "stored true", true)), "llm.enabled saved; reloading into the full AI runtime graph.")
	WasSuspended := A_IsSuspended
	try {
		Suspend(true)
		_LAOE_AssertTold(_LAOE_Told(() => _LAOV_Commit("agent_mode", "auto", true)), "The agent_mode switch waits for resume.")
	} finally Suspend(WasSuspended)
}
Test("AI-off edge: each change of the next start is told once", _LAOE_Log)

_LAOE_Folder() {
	_LAOV_InFolder(Body)
	Body(Root) {
		Moves := []
		_LAOV_With([[DirMove, (Args*) => Moves.Push(Args)]], _AiOffVariant_Select)
		AssertEqual(Root . "\off.tmp|" . Root . "\off|R", _LMCT_Joined(Moves[1]), "renamed in one step, never copied file by file")
		DirCreate(Root . "\off")
		AssertTrue(_LNQF_Refusal(_AiOffVariant_Select) != "", "a folder without its file is no selection, and is not hidden")
		Written := 0
		loop files, Root . "\off\*", "FR"
			Written += 1
		AssertEqual(0, Written, "and nothing is written in it")
	}
	Text := StrSplit(AiOffVariant_ForwarderText(), "`n")
	AssertContains(Text[1], "Written by", "a reader of the file learns where it comes from")
	AssertEqual("", _AiOffVariant_Rest(["a"], 2), "a line without a label has an empty one")
}
Test("AI-off edge: the forwarder is moved in one step into a free place", _LAOE_Folder)

_LAOE_Tray() {
	Title := "ergopti test " . A_TickCount
	Child := Menu()
	Child.Add("x", (*) => 0)
	AssertEqual(0, _AiOffVariant_TrayChild(Title), "not there yet")
	A_TrayMenu.Add(Title, Child)
	try AssertEqual(Child.Handle, _AiOffVariant_TrayChild(Title), "found from the tray's own menu")
	finally A_TrayMenu.Delete(Title)
}
Test("AI-off edge: a submenu is looked for in the tray by default", _LAOE_Tray)
