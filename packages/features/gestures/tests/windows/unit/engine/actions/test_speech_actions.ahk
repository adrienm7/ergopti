; tests/unit/gestures/engine/actions/test_speech_actions.ahk

; ==============================================================================
; MODULE: Speech and File View Actions (Windows)
; DESCRIPTION:
; Replays the reading of a selection over a recording voice, and the Explorer
; setting that shows the hidden files over a recording registry.
;
; ROOT CAUSES ENCODED:
; 1. Pressed while it reads, the action must stop the voice, not read the
;    selection a second time.
; 2. Explorer keeps its old list until each window is refreshed, and one window
;    that closes meanwhile must not keep the others from it.
; ==============================================================================

#Requires AutoHotkey v2.0

class _SpeechVoiceFake {
	Status := { RunningState: 1 }
	Calls := []
	Speak(Text, Flags) {
		this.Calls.Push({ Text: Text, Flags: Flags })
		this.Status.RunningState := Text == "" ? 1 : 2
	}
}

; Runs the action over a voice and a selection.
_SPA_Speak(Voice, Selected, Notices) {
	return GestureSpeakSelection(Map(
		"voice", (*) => Voice,
		"selection", (OnReady, OnEmpty) => (Selected == "" ? OnEmpty.Call() : OnReady.Call(Selected), true),
		"notify", (Text) => Notices.Push(Text)))
}

_SPA_ReadsThenStops() {
	global _SpeechActionVoice, GESTURE_ACTIONS
	Held := _SpeechActionVoice
	_SpeechActionVoice := 0
	try {
		Voice := _SpeechVoiceFake(), Notices := []
		AssertTrue(_SPA_Speak(Voice, "<b>Bonjour", Notices))
		AssertEqual("<b>Bonjour", Voice.Calls[1].Text)
		AssertEqual(1 | 2 | 16, Voice.Calls[1].Flags, "asynchronous, alone, and as plain text")
		AssertTrue(_SPA_Speak(Voice, "<b>Bonjour", Notices))
		AssertEqual(2, Voice.Calls.Length)
		AssertEqual("", Voice.Calls[2].Text, "the second press only stops the voice")
		_SPA_Speak(Voice, " `n", Notices)
		_SPA_Speak(Voice, "", Notices)
		AssertEqual(2, Voice.Calls.Length, "nothing selected is not read")
		AssertEqual(2, Notices.Length, "and it is said")
		AssertTrue(GESTURE_ACTIONS.Has("speak_selection"))
	} finally _SpeechActionVoice := Held
}
Test("speak_selection reads the selection, and the same action stops it (speak-selection)", _SPA_ReadsThenStops)

class _HiddenFilesFake {
	Value := ""
	Areas := []
	Refreshed := 0
	ReadDword(Key, Name) => this.Value
	WriteDword(Key, Name, Value) {
		this.Name := Name, this.Value := Value
	}
	BroadcastSettingChange(Area) {
		this.Areas.Push(Area)
		return true
	}
	ShellApplication() => { Windows: (*) => [{ Refresh: (*) => this._Closed() }, { Refresh: (*) => this.Refreshed += 1 }] }
	_Closed() {
		throw Error("the window is gone")
	}
}

_SPA_HiddenFilesToggle() {
	global GESTURE_ACTIONS
	Fake := _HiddenFilesFake()
	for Wanted in [1, 2, 1] {
		AssertTrue(GestureSysToggleHiddenFiles(Fake))
		AssertEqual(Wanted, Fake.Value, "an absent value is Windows' default: hidden")
	}
	AssertEqual("Hidden", Fake.Name)
	AssertEqual(3, Fake.Areas.Length)
	AssertEqual(3, Fake.Refreshed, "a window that closed does not keep the next from refreshing")
	AssertTrue(GESTURE_ACTIONS.Has("hidden_files_toggle"))
}
Test("hidden_files_toggle switches Explorer's setting and refreshes its windows (hidden-files)", _SPA_HiddenFilesToggle)
