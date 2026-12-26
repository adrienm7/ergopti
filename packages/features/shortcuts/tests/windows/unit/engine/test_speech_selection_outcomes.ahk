; tests/unit/shortcuts/engine/test_speech_selection_outcomes.ahk

; ==============================================================================
; MODULE: Speech Action Outcomes (Windows)
; DESCRIPTION:
; What « read the selection aloud » answers when there is nothing to read, when
; the voice was lost and when Windows cannot speak, and that it reaches the
; system voice, the selection and the notifier when nothing replaces them.
; ==============================================================================

#Requires AutoHotkey v2.0

; The voice as the driver loads it, before any test replaces it.
global _A4SpeechAtLoad := _SpeechActionVoice

_A4SpeechStartsSilent() {
	AssertTrue(_A4SpeechAtLoad == 0, "no voice exists before the first reading")
}
Test("speak_selection creates no voice until it reads (speech-outcomes)", _A4SpeechStartsSilent)

class _A4Voice {
	__New(State := 1) {
		this.State := State
		this.Calls := []
		this.StatusError := ""
		this.SpeakError := ""
	}
	Status {
		get {
			if this.StatusError != ""
				throw Error(this.StatusError)
			return { RunningState: this.State }
		}
	}
	Speak(Text, Flags) {
		if this.SpeakError != ""
			throw Error(this.SpeakError)
		this.Calls.Push([Text, Flags])
	}
}

_A4Speak(Voice, Selected, Notices) {
	return GestureSpeakSelection(Map(
		"voice", (*) => Voice,
		"selection", (OnReady, OnEmpty) => (Selected == "" ? OnEmpty.Call() : OnReady.Call(Selected), "asked"),
		"notify", (Text) => Notices.Push(Text)))
}

_A4SpeechCase(Body) {
	global _SpeechActionVoice
	Held := _SpeechActionVoice
	_SpeechActionVoice := 0
	try {
		Records := _A4Logs()
		Body.Call(Records)
	} finally {
		_A4Unstub()
		_SpeechActionVoice := Held
	}
}

_A4SpeechStop(Records) {
	global _SpeechActionVoice
	Talking := _A4Voice(2), Notices := []
	_SpeechActionVoice := Talking
	AssertTrue(_A4Speak(Talking, "lu", Notices) == true, "stopping answers that it acted")
	AssertEqual(1, Talking.Calls.Length, "only the purge is spoken")
	AssertEqual("", Talking.Calls[1][1])
	AssertEqual(3, Talking.Calls[1][2], "asynchronous and purging")
	AssertContains(_A4LogText(Records), "info gestures speak_selection: the reading was stopped.")
	for State in [1, 0, 3] {
		Quiet := _A4Voice(State)
		_SpeechActionVoice := Quiet
		AssertEqual("asked", _A4Speak(Quiet, "lu", Notices), "a quiet voice reads the selection, state " . State)
		AssertEqual(1, Quiet.Calls.Length)
		AssertEqual("lu", Quiet.Calls[1][1])
		AssertEqual(19, Quiet.Calls[1][2])
		AssertTrue(_SpeechActionVoice == Quiet, "the voice is kept")
	}
	AssertContains(_A4LogText(Records), "info gestures speak_selection: reading 2 character(s).")
	AssertEqual(0, Notices.Length)
}
Test("speak_selection stops a talking voice and only that one (speech-outcomes)",
	_A4SpeechCase.Bind(_A4SpeechStop))

_A4SpeechOneVoice(Records) {
	global _SpeechActionVoice
	Made := []
	Make := (*) => (Made.Push(_A4Voice()), Made[Made.Length])
	Ports := Map("voice", Make, "selection", (OnReady, OnEmpty) => (OnReady.Call("un"), true),
		"notify", (Text) => 0)
	GestureSpeakSelection(Ports)
	GestureSpeakSelection(Ports)
	AssertEqual(1, Made.Length, "one voice is made and kept")
	AssertEqual(2, Made[1].Calls.Length)
}
Test("speak_selection keeps one voice (speech-outcomes)", _A4SpeechCase.Bind(_A4SpeechOneVoice))

_A4SpeechNothing(Records) {
	Voice := _A4Voice(), Notices := []
	for Blank in ["", " ", "`t", "`r", "`n", " `t`r`n"]
		_A4Speak(Voice, Blank, Notices)
	AssertEqual(0, Voice.Calls.Length, "blank text is never read")
	AssertEqual(6, Notices.Length, "and each time it is said")
	AssertEqual(t("system_actions.speak_no_selection"), Notices[1])
	AssertEqual(t("system_actions.speak_no_selection"), Notices[6])
	AssertContains(_A4LogText(Records), "info gestures speak_selection: nothing is selected.")
}
Test("speak_selection says when nothing is selected (speech-outcomes)", _A4SpeechCase.Bind(_A4SpeechNothing))

_A4SpeechLost(Records) {
	global _SpeechActionVoice
	Lost := _A4Voice(2), Fresh := _A4Voice(), Notices := []
	Lost.StatusError := "device gone"
	_SpeechActionVoice := Lost
	AssertEqual("asked", _A4Speak(Fresh, "lu", Notices), "the selection is still read")
	AssertTrue(_SpeechActionVoice == Fresh, "by a new voice")
	AssertEqual("lu", Fresh.Calls[1][1])
	AssertContains(_A4LogText(Records), "warn gestures speak_selection: the voice was lost (device gone).")
}
Test("speak_selection replaces a lost voice (speech-outcomes)", _A4SpeechCase.Bind(_A4SpeechLost))

_A4SpeechRefused(Records) {
	global _SpeechActionVoice
	Broken := _A4Voice(), Notices := []
	Broken.SpeakError := "no engine"
	_A4Speak(Broken, "lu", Notices)
	AssertFalse(IsObject(_SpeechActionVoice), "a voice that cannot speak is dropped")
	AssertContains(_A4LogText(Records), "error gestures speak_selection: Windows could not speak: no engine")
	Fresh := _A4Voice()
	_A4Speak(Fresh, "encore", Notices)
	AssertEqual("encore", Fresh.Calls[1][1], "the next reading makes a new voice")
}
Test("speak_selection reports a voice that cannot speak (speech-outcomes)",
	_A4SpeechCase.Bind(_A4SpeechRefused))

_A4SpeechDefaultsBody(Records) {
	global GESTURE_ACTIONS
	Voice := _A4Voice(), Made := [], Sent := [], Asked := []
	Selected := ["salut"]
	Select(OnReady, Options) {
		Asked.Push(Options)
		if Selected[1] == ""
			Options["on_empty"].Call()
		else
			OnReady.Call(Selected[1])
		return true
	}
	_A4Stub(ComObject, (Name, *) => (Made.Push(Name), Voice))
	_A4Stub(GetSelectionAsync, Select)
	_A4Stub(NotifierSend, (Args*) => Sent.Push(Args))
	GESTURE_ACTIONS["speak_selection"].Fn.Call()
	AssertEqual("SAPI.SpVoice", Made[1], "the system voice reads")
	AssertEqual("salut", Voice.Calls[1][1])
	Selected[1] := ""
	AssertTrue(GestureSpeakSelection())
	AssertEqual(1, Sent.Length)
	AssertEqual(t("system_actions.speak_no_selection"), Sent[1][1])
	AssertEqual(0, Sent[1][2], "a plain notice")
}
Test("speak_selection reads with the system voice and notifier (speech-outcomes)",
	_A4SpeechCase.Bind(_A4SpeechDefaultsBody))
