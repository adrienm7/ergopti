; tests/unit/hotstrings/ui/test_hotstring_editor_shortcut.ahk

; ==============================================================================
; MODULE: Shortcut of the Hotstring Editor Tests (Windows)
; DESCRIPTION:
; The shortcut open_hotstrings_editor, pressed while a text is selected, opens
; the editor on a new hotstring with all of that text; else with the word at the
; caret, and a field that says it holds no selection is not copied from. In
; a password field or a terminal, and when the copy never answers, it opens an empty
; form; an editor already open is toggled. A capture asked to wait less gives up
; at that time.
; ==============================================================================

#Requires AutoHotkey v2.0

; Presses the shortcut in one state of the desktop.
; @param {Object} Desktop InEditor, MayCopy, Secure (verdicts still withheld), Started, Text ("" nothing
;   is selected, 0 no answer), Field (what UI Automation says; absent: the worker is not ready).
; @returns {Object} Toggled, Opened (the intents), Captures, Waits, Timeout.
_HSEST_Press(Desktop) {
	Seen := { Toggled: 0, Opened: [], Captures: 0, Waits: [], Timeout: 0 }
	State := { Withheld: Desktop.HasOwnProp("Secure") ? Desktop.Secure : 0 }
	Capture(OnReady, Options) {
		Seen.Captures += 1
		Seen.Timeout := Options["timeout_ms"]
		if Desktop.HasOwnProp("Started") && !Desktop.Started
			return false
		if (Desktop.Text is String) && Desktop.Text == ""
			Options["on_empty"].Call()
		else if (Desktop.Text is String)
			OnReady.Call(Desktop.Text)
		return true
	}
	Arm(Fn, Ms) {
		Seen.Waits.Push(Ms)
		Fn.Call()
	}
	HotstringEditorShortcut_Run(() => (Seen.Toggled += 1), Map(
		"in_editor", () => Desktop.HasOwnProp("InEditor") && Desktop.InEditor,
		"may_copy", () => !Desktop.HasOwnProp("MayCopy") || Desktop.MayCopy,
		"secure", () => (State.Withheld -= 1) >= 0,
		"field", (Answer, Ms) => Desktop.HasOwnProp("Field") ? (Seen.Asked := Ms, Answer.Call(Desktop.Field), true) : false,
		"capture", Capture,
		"arm", Arm,
		"is_open", () => Desktop.HasOwnProp("IsOpen"),
		"typed", () => Desktop.HasOwnProp("Typed") ? Desktop.Typed : "",
		"open", (IntentJs) => Seen.Opened.Push(JsonParse(IntentJs))))
	return Seen
}

_HSEST_AssertToggled(Seen, Captures, Message) {
	AssertEqual(1, Seen.Toggled, Message . ": toggled once")
	AssertEqual(0, Seen.Opened.Length, Message . ": no new hotstring")
	AssertEqual(Captures, Seen.Captures, Message . ": copies")
}

; Nothing to propose and the editor closed: an empty form.
_HSEST_AssertEmptyForm(Seen, Captures, Message) {
	AssertEqual(0, Seen.Toggled, Message . ": not toggled")
	AssertEqual(1, Seen.Opened.Length, Message . ": one form")
	AssertEqual("none", Seen.Opened[1]["source"], Message)
	AssertEqual("", Seen.Opened[1]["output"], Message)
	AssertEqual(Captures, Seen.Captures, Message . ": copies")
}

_HSEST_WholeText() {
	Text := 'Dear {name} "x",`r`n`r`n`tsee you`r`n'
	Seen := _HSEST_Press({ Text: Text })
	AssertEqual(0, Seen.Toggled)
	AssertEqual(1, Seen.Opened.Length)
	AssertEqual("create", Seen.Opened[1]["kind"])
	AssertEqual("selection", Seen.Opened[1]["source"])
	AssertEqual("", Seen.Opened[1]["trigger"])
	AssertEqual(Text, Seen.Opened[1]["output"], "the whole text")
	AssertFalse(Seen.Opened[1].Has("too_long"))
	AssertEqual(TimingsGet("hotstrings", "editor_selection_timeout_ms"), Seen.Timeout)
}
Test("editor shortcut: the whole selected text opens a new hotstring", _HSEST_WholeText)

_HSEST_NothingSelected() {
	_HSEST_AssertEmptyForm(_HSEST_Press({ Text: "" }), 1, "nothing selected")
	_HSEST_AssertEmptyForm(_HSEST_Press({ Text: " `r`n" }), 1, "blank text")
	_HSEST_AssertEmptyForm(_HSEST_Press({ Text: "x", Started: false }), 1, "the copy did not start")
	_HSEST_AssertEmptyForm(_HSEST_Press({ Text: 0 }), 1, "the copy never answers")
}
Test("editor shortcut: without a text it opens an empty form, once", _HSEST_NothingSelected)

_HSEST_AlreadyOpen() {
	_HSEST_AssertToggled(_HSEST_Press({ Text: "", IsOpen: true }), 1, "an editor already open")
	AssertEqual("text", _HSEST_Press({ Text: "text", IsOpen: true }).Opened[1]["output"], "a text still reaches it")
}
Test("editor shortcut: without a text an open editor is toggled", _HSEST_AlreadyOpen)

_HSEST_NeverRead() {
	_HSEST_AssertToggled(_HSEST_Press({ Text: "x", InEditor: true }), 0, "the editor itself")
	_HSEST_AssertEmptyForm(_HSEST_Press({ Text: "x", MayCopy: false }), 0, "a terminal or a file list")
	_HSEST_AssertEmptyForm(_HSEST_Press({ Text: "x", Secure: 1000 }), 0, "a password field")
	Late := _HSEST_Press({ Text: "x", Secure: 2 })
	AssertEqual(1, Late.Opened.Length, "a verdict that comes a moment later is waited for")
}
Test("editor shortcut: a password field, a terminal and the editor are never read", _HSEST_NeverRead)

_HSEST_Field(Before, After) => Map("selected", false, "before", Before, "after", After, "cut_before", false, "cut_after", false)

_HSEST_Word() {
	Seen := _HSEST_Press({ Text: "the whole line", Field: _HSEST_Field("vu aujourd’", "hui.") })
	AssertEqual("aujourd’hui", Seen.Opened[1]["output"])
	AssertEqual("word", Seen.Opened[1]["source"])
	AssertEqual(0, Seen.Captures, "no copy when nothing is selected")
	AssertEqual(TimingsGet("hotstrings", "editor_selection_timeout_ms"), Seen.Asked)
	_HSEST_AssertEmptyForm(_HSEST_Press({ Text: "the whole line", Field: _HSEST_Field("the ", " fox") }), 0, "between two spaces")
	; An empty field is not believed, and an application may not say.
	for Field in [_HSEST_Field("", ""), Map("selected", true), 0] {
		Seen := _HSEST_Press({ Text: "selected", Field: Field })
		AssertEqual("selected", Seen.Opened[1]["output"])
		AssertEqual("selection", Seen.Opened[1]["source"])
	}
	_HSEST_AssertEmptyForm(_HSEST_Press({ Text: "", Field: 0 }), 1, "nothing to read")
}
Test("editor shortcut: with nothing selected the word at the caret opens a new hotstring", _HSEST_Word)

_HSEST_Limit() {
	Limit := TimingsGet("hotstrings", "editor_selection_max_chars")
	Longest := StrReplace(Format("{:" . Limit . "}", ""), " ", "a")
	AssertEqual(Longest, _HSEST_Press({ Text: Longest }).Opened[1]["output"], "a text at the limit")
	Seen := _HSEST_Press({ Text: Longest . "a" })
	AssertEqual(0, Seen.Toggled)
	AssertEqual("", Seen.Opened[1]["output"], "nothing is cut")
	AssertTrue(Seen.Opened[1]["too_long"])
}
Test("editor shortcut: a text over the limit is refused in words", _HSEST_Limit)

_HSEST_TypedWord() {
	Around := Map("selected", false, "before", "the ", "after", " fox", "cut_before", false, "cut_after", false)
	for Label, Desktop in Map("nothing selected", { Text: "" }, "no answer", { Text: 0 }, "a terminal", { Text: "x", MayCopy: false },
		"a password field", { Text: "x", Secure: 1000 }, "on no word", { Text: "x", Field: Around }) {
		Desktop.Typed := "quick"
		Seen := _HSEST_Press(Desktop)
		AssertEqual(0, Seen.Toggled, Label)
		AssertEqual(1, Seen.Opened.Length, Label)
		AssertEqual("quick", Seen.Opened[1]["output"], Label)
		AssertEqual("typed", Seen.Opened[1]["source"], Label)
	}
	AssertEqual("text", _HSEST_Press({ Text: "text", Typed: "quick" }).Opened[1]["output"], "a selection first")
	Around["before"] := "the f", Around["after"] := "ox"
	AssertEqual("word", _HSEST_Press({ Text: "x", Field: Around, Typed: "quick" }).Opened[1]["source"], "then the word at the caret")
	_HSEST_AssertToggled(_HSEST_Press({ Text: "x", InEditor: true, Typed: "quick" }), 0, "the editor itself")
	Long := _HSEST_Press({ Text: Format("{:020001}", 1), Typed: "quick" })
	AssertTrue(Long.Opened[1]["too_long"], "a text over the limit is still said to be")
}
Test("editor shortcut: the last word typed comes after everything else (typed-word)", _HSEST_TypedWord)
