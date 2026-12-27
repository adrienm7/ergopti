; tests/unit/shortcuts/ui/test_sequences_editor_picker.ahk

; ==============================================================================
; MODULE: Shortcut Sequence Editor Picker (Windows)
; DESCRIPTION:
; What the editor hands the shared action picker, what a pick does, and the
; state pushed to the page afterwards. The picker, the session and the page are
; replaced for the time of the test by recording stand-ins.
; ==============================================================================

#Requires AutoHotkey v2.0

; Replaces the call of each named target while Body runs, then restores it.
_SQEP_With(Stubs, Body) {
	try {
		for Stub in Stubs
			Stub[1].DefineProp("Call", { Call: Stub[2] })
		Body()
	} finally {
		for Stub in Stubs
			if Stub[1].HasOwnProp("Call")
				Stub[1].DeleteProp("Call")
	}
}

; A picker that records what it is handed and answers Result.
_SQEP_Picker(Seen, Result, This, Title, Current, OnConfirm, ShowNative := false, BindingId := "", Slot := 0, Items := 0) {
	Seen.Push({ Title: Title, Current: Current, OnConfirm: OnConfirm, ShowNative: ShowNative,
		BindingId: BindingId, Slot: Slot, Items: Items })
	return Result
}

_SQEP_Items(*) => [{ Type: "heading", Text: "H" }, { Type: "action", Id: "copy", Label: "Copy" },
	{ Type: "action", Id: "open_url", Label: "Url" }]

_SQEP_Handed() {
	Seen := [], Picked := []
	Body() {
		AssertTrue(_SequenceEditorPick("double-shift", "copy", (Action) => (Picked.Push(Action), "saved")))
		First := Seen[1]
		AssertEqual(ShortcutSequencesTriggerLabel("double-shift"), First.Title)
		AssertEqual("copy", First.Current)
		AssertFalse(First.ShowNative, "a sequence has no native behavior to offer")
		AssertEqual("", First.BindingId)
		AssertEqual(0, First.Slot)
		AssertEqual("action", First.Items[2].Type)
		AssertFalse(First.Items[2].HasOwnProp("Disabled") && First.Items[2].Disabled)
		AssertFalse(First.Items[2].HasOwnProp("Hint"))
		AssertTrue(First.Items[3].Disabled, "an action needing a value cannot be picked here")
		AssertEqual(t("shortcut_sequences.editor.needs_value"), First.Items[3].Hint)
		AssertFalse(First.OnConfirm.Call("open_url"), "and confirming it saves nothing")
		AssertEqual(0, Picked.Length)
		AssertEqual("saved", First.OnConfirm.Call("copy"))
		AssertEqual(1, Picked.Length)
		AssertEqual("copy", Picked[1])
	}
	_SQEP_With([[ShowActionPicker, _SQEP_Picker.Bind(Seen, true)], [GestureActionPickerItems, _SQEP_Items]], Body)
}
Test("shortcut sequence editor picker: hands the picker its title, choices and confirmation (sqep-picker)",
	_SQEP_Handed)

; Only a picker that says it opened counts as opened.
_SQEP_NotOpened(Result) {
	Body() {
		AssertFalse(_SequenceEditorPick("double-shift", "none", (*) => 0))
	}
	_SQEP_With([[ShowActionPicker, _SQEP_Picker.Bind([], Result)], [GestureActionPickerItems, _SQEP_Items]], Body)
}
Test("shortcut sequence editor picker: a picker that did not open is reported (sqep-picker)", (*) => _SQEP_NotOpened(false))
Test("shortcut sequence editor picker: another answer than opened is not opened (sqep-picker)", (*) => _SQEP_NotOpened(2))

_SQEP_Ports() {
	Seen := [], Captured := Map(), Evals := []
	Prototype := ShortcutSequencesEditorSession.Prototype
	Original := Prototype.GetOwnPropDesc("__New")
	Capture(Session, Ports) {
		for Name, Port in Ports
			Captured[Name] := Port
	}
	Body() {
		Prototype.DefineProp("__New", { Call: Capture })
		Host := { Eval: (This, Js) => Evals.Push(Js) }
		AssertTrue(ShortcutSequencesEditor_Open((Opts) => Host))
		AssertEqual(GestureActionDisplayLabel("copy"), Captured["label"].Call("copy"))
		AssertTrue(Captured["pick"].Call("double-alt", "none", (*) => 0))
		AssertEqual(ShortcutSequencesTriggerLabel("double-alt"), Seen[1].Title, "the picker port is the editor's pick")
	}
	Push() {
		Host := { Eval: (This, Js) => Evals.Push(Js) }
		AssertTrue(ShortcutSequencesEditor_Open((Opts) => (Opts["OnReady"].Call(Host), Host)))
		Captured["push"].Call("STATE")
		AssertEqual(1, Evals.Length)
		AssertEqual("window.receiveShortcutSequences(json of STATE)", Evals[1])
	}
	try {
		_SQEP_With([[ShowActionPicker, _SQEP_Picker.Bind(Seen, true)], [GestureActionPickerItems, _SQEP_Items]], Body)
		_SQEP_With([[ShortcutSequencesEditor_Deliver, (*) => 0],
			[ShortcutSequencesEditorJson, (This, State) => "json of " . State]], Push)
	} finally Prototype.DefineProp("__New", Original)
}
Test("shortcut sequence editor picker: the page session picks, labels and receives the state (sqep-picker)",
	_SQEP_Ports)
