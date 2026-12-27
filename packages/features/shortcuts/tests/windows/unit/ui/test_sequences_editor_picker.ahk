; tests/unit/shortcuts/ui/test_sequences_editor_picker.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Editor Picker (Windows)
; DESCRIPTION:
; What the editor hands the shared action picker, what a pick does, and the
; state pushed to the page afterwards. The picker and the session are the two
; things a test cannot drive in the suite's own process, so a child process
; loads the editor's real functions beside recording stand-ins for them.
; ==============================================================================

#Requires AutoHotkey v2.0

; The stand-ins and the scenario of the child. It writes one line per fact.
_SQEP_ChildScenario() {
	return "
	(
global Facts := A_Args[1], Picks := [], Picked := [], Evals := [], Captured := 0, ConfigurationFile := "unused"
Say(Line) => FileAppend(Line . "``n", Facts, "UTF-8-RAW")
t(Key) => "<" . Key . ">"
OnError(Fail)
Fail(Problem, *) {
	Say("error=" . Problem.Message)
	ExitApp(1)
}
_SequenceEditorWrite(*) => 0
_SequenceEditorSlots() => []
_SequenceEditorSuspend(*) => 0
ShortcutSequencesClaimedModifiers() => Map()
GestureActionParameterSpec(Action) => Action == "open_url" ? "url" : ""
GestureActionPickerItems() => [{Type: "heading", Text: "H"}, {Type: "action", Id: "copy", Label: "Copy"},
	{Type: "action", Id: "open_url", Label: "Url"}]
ShortcutSequencesTriggerLabel(Trigger) => "title of " . Trigger
GestureActionDisplayLabel(Action) => "label of " . Action
LoggerInfo(*) => 0
ShowActionPicker(Title, Current, OnConfirm, ShowNative := false, BindingId := "", Slot := 0, Items := 0) {
	global Picks
	Picks.Push({Title: Title, Current: Current, OnConfirm: OnConfirm, ShowNative: ShowNative,
		BindingId: BindingId, Slot: Slot, Items: Items})
	return Picks.Length == 1 ? true : Picks.Length == 2 ? false : 2
}
ShortcutSequencesEditorJson(State) => "json of " . State
class ShortcutSequencesEditorSession {
	__New(Ports) {
		global Captured := Ports
	}
}
class FakeHost {
	Eval(Js) {
		Evals.Push(Js)
	}
}
OnPicked(Action) {
	Picked.Push(Action)
	return "saved:" . Action
}

Say("opened=" . _SequenceEditorPick("double-shift", "copy", OnPicked))
First := Picks[1]
Say("title=" . First.Title)
Say("current=" . First.Current)
Say("plain=" . (First.ShowNative == false && First.BindingId == "" && First.Slot == 0))
for Item in First.Items
	if Item.Type == "action"
		Say("item=" . Item.Id . "," . (Item.HasOwnProp("Disabled") && Item.Disabled) . ","
			. (Item.HasOwnProp("Hint") ? Item.Hint : ""))
Say("refused=" . First.OnConfirm.Call("open_url"))
Say("calls_after_refusal=" . Picked.Length)
Say("confirmed=" . First.OnConfirm.Call("copy"))
Say("picked=" . (Picked.Length == 1 ? Picked[1] : Picked.Length))
Say("closed=" . _SequenceEditorPick("double-shift", "none", OnPicked))
Say("odd=" . _SequenceEditorPick("double-shift", "none", OnPicked))

Host := FakeHost()
ShortcutSequencesEditor_Open((Opts) => (Opts["OnReady"], Host))
Say("label_port=" . Captured["label"].Call("copy"))
Say("pick_port=" . Captured["pick"].Call("double-alt", "none", OnPicked))
Say("pick_port_title=" . Picks[Picks.Length].Title)
ShortcutSequencesEditor_Deliver(Host, Session, Message) => 0
Seen := 0
ShortcutSequencesEditor_Open((Opts) => (Opts["OnReady"].Call(Host), Host))
Captured["push"].Call("STATE")
Say("pushed=" . (Evals.Length == 1 ? Evals[1] : Evals.Length))
Say("done")
	)"
}

; Runs the child and returns its facts, "key=value" per line.
_SQEP_Run() {
	Code := "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn All, Off`n"
	Code .= _SQEP_ChildScenario() . "`nExitApp(0)`n"
	for Name in ["_SequenceEditorPick", "_SequenceEditorPickerItems", "ShortcutSequencesEditor_Open",
		"_SequenceEditorPush"] {
		Definition := _DriverFuncBody(Name)
		AssertTrue(Definition != "", "the editor keeps " . Name)
		Code .= Definition . "`n"
	}
	Root := A_Temp . "\ergopti_sqep_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1, 999999)
	DirCreate(Root)
	try {
		Script := Root . "\subject.ahk", Facts := Root . "\facts.txt"
		FileAppend(Code, Script, "UTF-8")
		Run('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '" "' . Facts . '"', Root, "Hide", &Pid)
		if ProcessWaitClose(Pid, 30) { ; host-bound: a real child AutoHotkey process has to exit
			ProcessClose(Pid)
			throw Error("the picker child did not finish")
		}
		AssertTrue(FileExist(Facts) != "", "the picker child wrote nothing")
		return StrSplit(RTrim(FileRead(Facts, "UTF-8"), "`r`n"), "`n", "`r")
	} finally DirDelete(Root, true)
}

_SQEP_PickerWiring() {
	Expected := [
		"opened=1",
		"title=title of double-shift",
		"current=copy",
		"plain=1",
		"item=copy,0,",
		"item=open_url,1,<shortcut_sequences.editor.needs_value>",
		"refused=0",
		"calls_after_refusal=0",
		"confirmed=saved:copy",
		"picked=copy",
		"closed=0",
		"odd=0",
		"label_port=label of copy",
		"pick_port=0",
		"pick_port_title=title of double-alt",
		"pushed=window.receiveShortcutSequences(json of STATE)",
		"done"]
	Facts := _SQEP_Run()
	for Index, Line in Expected
		AssertEqual(Line, Index <= Facts.Length ? Facts[Index] : "(missing)")
	AssertEqual(Expected.Length, Facts.Length)
}
Test("sequence editor picker: the picker gets the trigger's name and grayed items, and a value action is refused", _SQEP_PickerWiring)
