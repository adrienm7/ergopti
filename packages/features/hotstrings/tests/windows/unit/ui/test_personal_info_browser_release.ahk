; tests/unit/hotstrings/ui/test_personal_info_browser_release.ahk

; ==============================================================================
; MODULE: Personal Information Editor Browser Release
; DESCRIPTION:
; How the browser of the personal information editor is let go: which windows go
; with it, which wait, and that Windows is never called while the driver holds
; every other thread. Then the fields shown while no letter types them.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Release =======
; ==========================
; ==========================

; Each part held by the closed window is released once other threads may run, the
; events before the browser they belong to.
_PIR_Released() {
	_PIP_WithBrowser(Body)
	Body(Desk, Window, Controller, Begin) {
		global _PiEdWeb_Controller, _PiEdWeb_WebView, _PiEdWeb_MsgSub, _PiEdWeb_NavSub
		Part(Name) => _EDI_Page((State) => Desk.Step(Name . " " . State))
		_PiEdWeb_Controller := Controller, _PiEdWeb_WebView := Part("page")
		_PiEdWeb_MsgSub := Part("message"), _PiEdWeb_NavSub := Part("navigation")
		_PiEdWeb_Close()
		AssertExact("message free|navigation free|closed|page free|destroyed", _HUI_Join(Desk.Steps))
	}
}
Test("personal information browser: each part is let go once other threads may run (personal-info-release)", _PIR_Released)

; Whether a window goes with its browser: what was asked before, whether the
; browser was already let go, what is asked now, whether the earlier end counts.
_PIR_WindowKept() {
	_PIP_WithBrowser(Body)
	Body(*) {
		for Row in [[false, false, true, true, "goes"], [false, false, true, false, "goes"], [false, true, true, false, "goes"], [false, true, true, true, "stays"],
				[false, false, false, true, "stays"], [false, false, false, false, "stays"], [false, true, false, false, "stays"], [false, true, false, true, "stays"],
				[true, false, false, true, "goes"], [true, true, false, true, "goes"], [true, true, true, true, "goes"]] {
			Desk := _EDO_Desk(), Host := _PIP_Waiting(Desk)
			Host.destroy := Row[1], Host.retired := Row[2]
			_PiEdWeb_RetireHost(Host, Row[3], Row[4])
			AssertExact(Row[5] == "goes" ? "hidden closed destroyed" : "closed", _HUI_Join(Desk.Steps, " "), "case " . A_Index)
			AssertTrue(Host.retired == true && Host.gui == 0, "it is over, case " . A_Index)
		}
		Desk := _EDO_Desk()
		_PiEdWeb_RetireHost(_PIP_Waiting(Desk), true)
		AssertExact("hidden closed destroyed", _HUI_Join(Desk.Steps, " "), "an earlier end counts only when asked to")
		Desk := _EDO_Desk(), Ended := _PIP_Waiting(Desk)
		Ended.destroy := false
		_PiEdWeb_RetireHost(Ended, true)
		AssertExact("hidden closed destroyed", _HUI_Join(Desk.Steps, " "))
	}
}
Test("personal information browser: a window kept on purpose stays (personal-info-release)", _PIR_WindowKept)

; Browsers still answering wait once each, and only the one let go gives its place.
_PIR_Waiting() {
	_PIP_WithBrowser(Body)
	Body(Desk, Window, Controller, Begin) {
		global _PiEdWeb_RetiredHosts, _PiEdWeb_SubscriptionOwner
		Owner := Begin.Call()
		First := _PIP_Waiting(_EDO_Desk(), true), Second := _PIP_Waiting(_EDO_Desk(), true)
		for Host in [First, Second, First, Second]
			_PiEdWeb_RetireHost(Host, true, true)
		AssertTrue(_PiEdWeb_RetiredHosts.Length == 2 && _PiEdWeb_RetiredHosts[1] == First && _PiEdWeb_RetiredHosts[2] == Second, "each waits once")
		AssertTrue(_PiEdWeb_SubscriptionOwner == Owner, "the window shown keeps its browser")
		Owner.in_flight := true
		_PiEdWeb_RetireHost(Owner, true, true)
		AssertTrue(_PiEdWeb_SubscriptionOwner == 0, "until it is let go itself")
		AssertTrue(Owner.retired == true && _PiEdWeb_RetiredHosts.Length == 3 && _PiEdWeb_RetiredHosts[3] == Owner)
		AssertExact("hidden", _HUI_Join(Desk.Steps, " "), "a window whose browser answers is only hidden")
		Owner.in_flight := false
		_PiEdWeb_RetryRetiredHosts()
		AssertExact("hidden closed destroyed", _HUI_Join(Desk.Steps, " "))
		_PiEdWeb_RetireHost(Owner, true, true)
		AssertExact("hidden closed destroyed", _HUI_Join(Desk.Steps, " "), "nothing is left of it to let go")
		AssertEqual(2, _PiEdWeb_RetiredHosts.Length)
	}
}
Test("personal information browser: each closed browser waits once (personal-info-release)", _PIR_Waiting)

; The user's file moves while the browser registers an event: the event is kept
; to be let go, and the opening learns it must stop.
_PIR_FileMoved() {
	for Kind, Name in Map("message", "WebMessageReceived", "navigation", "NavigationCompleted") {
		Event := Kind, Method := Name
		_PIP_WithBrowser(Body)
	}
	Body(Desk, Window, Controller, Begin) {
		global _PiEdWeb_EditorSource
		Host := Begin.Call()
		Desk.StopAt := Event, Desk.Then := () => _PiEdWeb_EditorSource["configured_key"] := "other"
		AssertTrue(_PiEdWeb_Subscribe(Host, Event, 0) == false, Event)
		AssertTrue(Host.%Event%.Name == Event && Host.in_flight == false && Host.retired == false)
		_PiEdWeb_EditorSource["configured_key"] := "key", Host.%Event% := 0
		Fails(*) {
			throw Error("no event")
		}
		Controller.View.DefineProp(Method, { Call: Fails })
		AssertExact("Error: no event", _EXP_Answer(() => _PiEdWeb_Subscribe(Host, Event, 0)))
		AssertTrue(Host.%Event% == 0, "a refused event leaves nothing to let go")
	}
}
Test("personal information browser: an event answered after the file moved stops the opening (personal-info-release)", _PIR_FileMoved)





; =========================
; =========================
; ======= 2/ Fields =======
; =========================
; =========================

; Without the letters of the user's file the fields are still shown.
_PIR_NoLetters() {
	global PersonalInformation, PersonalInformationLetters, ScriptInformation
	Saved := [IsSet(PersonalInformation) ? [PersonalInformation] : [], IsSet(PersonalInformationLetters) ? [PersonalInformationLetters] : [], ScriptInformation]
	try {
		PersonalInformation := Map("city", "Lyon"), ScriptInformation := Map("MagicKey", "x")
		for Letters in [Map(), 0, ""] {
			PersonalInformationLetters := Letters
			AssertContains(_HUI_With([[t, (Key) => Key]], () => _PiEdWeb_InitDataJs()), 'fields:[{key:"city",label:"city",value:"Lyon",hint:""}]')
		}
	} finally {
		PersonalInformation := Saved[1].Length ? Saved[1][1] : unset
		PersonalInformationLetters := Saved[2].Length ? Saved[2][1] : unset
		ScriptInformation := Saved[3]
	}
}
Test("personal information browser: the fields are shown without their letters (personal-info-release)", _PIR_NoLetters)
