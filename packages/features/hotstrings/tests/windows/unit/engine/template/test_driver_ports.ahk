; tests/unit/hotstrings/engine/template/test_driver_ports.ahk

; ==============================================================================
; MODULE: Hotstring Template Ports of the Driver
; DESCRIPTION:
; What a template run does to the desktop: it types only in the field it started
; in, hides its keys from the typing statistics, opens web addresses only, and
; forgets the words typed before it. The window is this test's own; the keys go
; to a recorder.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk





; ==============================
; ==============================
; ======= 1/ Destination =======
; ==============================
; ==============================

_TDP_KeepsToTheField() {
	Window := Gui("+AlwaysOnTop", "Two fields")
	First := Window.AddEdit("w200")
	Second := Window.AddEdit("w200")
	Window.Show("w220 h90")
	try {
		WinActivate("ahk_id " . Window.Hwnd)
		AssertTrue(WinWaitActive("ahk_id " . Window.Hwnd, , TEST_NATIVE_SETTLE_TIMEOUT_MS / 1000) != 0, "the test window comes in front")
		First.Focus()
		Capture := _HsTplCapture()
		AssertEqual(Window.Hwnd, Capture["hwnd"], "the window in front")
		AssertEqual(First.Hwnd, Capture["control"], "and the field that has the focus")
		AssertTrue(_HsTplSameInput(Capture), "nothing moved")
		Second.Focus()
		AssertFalse(_HsTplSameInput(Capture), "another field of the same window")
		AssertFalse(_HsTplSameDestination(Capture), "is another destination")
		First.Focus()
		Elsewhere := Capture.Clone()
		Elsewhere["hwnd"] := Window.Hwnd + 1
		AssertFalse(_HsTplSameDestination(Elsewhere), "another window")
		_TDP_KeyAndGeneration(Capture)
		Suspend(true)
		try {
			AssertFalse(_HsTplSameInput(Capture), "a pause stops the run before its output")
			AssertFalse(_HsTplSameDestination(Capture), "and after a wait")
		} finally Suspend(false)
	} finally Window.Destroy()
}

_TDP_KeyAndGeneration(Capture) {
	global _KS_PhysicalInputGeneration, _HsTplGeneration
	Saved := [_KS_PhysicalInputGeneration, _HsTplGeneration]
	try {
		_KS_PhysicalInputGeneration += 1
		AssertFalse(_HsTplSameInput(Capture), "a key was struck since")
		AssertTrue(_HsTplSameDestination(Capture), "which a wait allows")
		_HsTplGeneration := 7
		AssertTrue(_HsTplSameDestination(Capture, 7), "the run that is current")
		AssertFalse(_HsTplSameDestination(Capture, 6), "an older run")
		_HsTplGeneration := 0
		AssertTrue(_HsTplSameDestination(Capture, 0), "the first run of all")
		AssertFalse(_HsTplSameDestination(Capture, 1))
	} finally _KS_PhysicalInputGeneration := Saved[1], _HsTplGeneration := Saved[2]
}
Test("template ports: a run types only in the field it started in (template-driver-ports)", _TDP_KeepsToTheField)





; =========================
; =========================
; ======= 2/ Output =======
; =========================
; =========================

; Runs Body with the sends recorded and the suppression counters put back.
_TDP_WithSends(Body, Hook := 0) {
	global _SendHook, _AHK_SendBatch, _PrefixWatcherSuppressed, _LSC_LEN
	Saved := [_SendHook, _AHK_SendBatch, _PrefixWatcherSuppressed]
	Sent := []
	_SendHook := Hook
	_AHK_SendBatch := (Keys) => (Sent.Push(Keys), 0)
	_PrefixWatcherSuppressed := 0
	SimulateRegularApp()
	try Body.Call(Sent)
	finally {
		Sleep(HSE_SUPPRESS_RELEASE_DELAY_MS + 40)
		_SendHook := Saved[1], _AHK_SendBatch := Saved[2], _PrefixWatcherSuppressed := Saved[3]
	}
}

_TDP_BurstIsHiddenThenShown() {
	_TDP_WithSends(Body)
	Body(Sent) {
		global _PrefixWatcherSuppressed, _LSC_LEN
		Owner := 0, Plain := 0
		; What hides the burst is given back by timers: these checks come before them.
		TestTimersHeld(SendBoth)
		Sleep(HSE_SUPPRESS_RELEASE_DELAY_MS + 60)
		AssertEqual(0, _PrefixWatcherSuppressed, "the suggestions read again once the keys are out")
		; Its own two are looked for: one of an earlier test may expire meanwhile.
		for Left in Keystats.synth_owners
			AssertTrue(Left != Owner && Left != Plain, "and so do the statistics")

		SendBoth() {
			Owners := Keystats.synth_owners.Length
			_LSCResetFrom(["a", "b"])
			AssertTrue(_HsTplSendKeys(true, "{Backspace 2}Hello") == true, "the burst went out")
			AssertEqual(1, Sent.Length, "in one piece")
			AssertEqual("{Backspace 2}Hello", Sent[1])
			AssertEqual(0, _LSC_LEN, "the letters typed before it are forgotten")
			AssertEqual(1, _PrefixWatcherSuppressed, "the suggestions do not read it")
			AssertEqual(Owners + 1, Keystats.synth_owners.Length, "the statistics know the driver typed it")
			Owner := Keystats.synth_owners[Keystats.synth_owners.Length]
			AssertEqual("hotstring", Owner["source"])
			AssertTrue(Owner["private"], "and never write a value it read")
			AssertTrue(_HsTplSendKeys(false, "x"))
			Plain := Keystats.synth_owners[Keystats.synth_owners.Length]
			AssertFalse(Plain["private"], "a plain text is no secret")
		}
	}
}
Test("template ports: a burst is hidden from the suggestions and the statistics (template-driver-ports)",
	_TDP_BurstIsHiddenThenShown)

_TDP_BurstRefused() {
	Calls := []
	Refuse(Name, Keys, OnlyText) {
		Calls.Push([Name, Keys, OnlyText])
		if Keys == "raise"
			throw Error("Windows said no")
		return Keys == "yes"
	}
	_TDP_WithSends(Body, Refuse)
	Body(Sent) {
		global _LSC_LEN
		_LSCResetFrom(["a"])
		AssertTrue(_HsTplSendKeys(false, "no") == false, "a refused burst says so")
		AssertTrue(_HsTplSendKeys(false, "raise") == false, "so does one that raises")
		AssertEqual(1, _LSC_LEN, "the letters before it are still there")
		AssertTrue(_HsTplSendKeys(false, "yes") == true)
		AssertEqual("no", Calls[1][2])
		AssertFalse(Calls[1][3], "keys, not literal text")
		AssertEqual(0, A_IsCritical, "the thread is interruptible again")
	}
}
Test("template ports: a refused burst is reported (template-driver-ports)", _TDP_BurstRefused)

; Replaces the shell and the notices, runs Body(Opened, Notices), puts them back.
_TDP_WithShell(Body) {
	global _NotifierDisplaySink
	Launch := SystemControl.Prototype.GetOwnPropDesc("Launch")
	Opened := [], Notices := []
	Fake(This, Target, *) {
		Opened.Push(Target)
		if InStr(Target, "broken")
			throw OSError(5)
		return 0
	}
	SavedSink := IsSet(_NotifierDisplaySink) ? _NotifierDisplaySink : 0
	SystemControl.Prototype.DefineProp("Launch", { Call: Fake })
	NotifierSetDisplaySink((Message, Title, Flag) => (Notices.Push([Message, Flag]), 1))
	try Body.Call(Opened, Notices)
	finally {
		SystemControl.Prototype.DefineProp("Launch", Launch)
		NotifierSetDisplaySink(SavedSink)
	}
}

_TDP_OpensWebAddressesOnly() {
	_TDP_WithShell(Body)
	Body(Opened, Notices) {
		AssertTrue(_HsTplOpenUrl("https://example.org/a?b=c") == true, "a web address opens")
		AssertEqual("https://example.org/a?b=c", Opened[1])
		AssertTrue(_HsTplOpenUrl("file:///C:/Windows") == false, "anything else does not")
		AssertEqual(1, Opened.Length, "and never reaches the shell")
		AssertTrue(_HsTplOpenUrl("https://broken.example.org") == false, "a refusal of the shell is reported")
	}
}
Test("template ports: only a web address is opened (template-driver-ports)", _TDP_OpensWebAddressesOnly)

_TDP_SinkReachesTheDesktop() {
	_TDP_WithShell(Shell)
	Shell(Opened, Notices) {
		_TDP_WithSends(Body)
		Body(Sent) {
			global _HsTplGeneration
			Capture := _HsTplCapture()
			Sink := HsTplDefaultPorts()["sink"].Call(true, Capture, _HsTplGeneration)
			TestTimersHeld(() => (AssertTrue(Sink["burst"].Call("typed") == true),
				AssertEqual("typed", Sent[1], "a burst is typed"),
				AssertTrue(Keystats.synth_owners[Keystats.synth_owners.Length]["private"], "as private as the run")))
			Sink["notify"].Call("a note")
			AssertEqual("a note", Notices[1][1], "a notice is shown")
			AssertTrue(Sink["open"].Call("https://example.org") == true)
			AssertEqual("https://example.org", Opened[1], "an address is opened")
			AssertFalse(Sink["workflow"].Call("no-such-workflow"), "an unknown workflow does not run")
			AssertTrue(Sink["current"].Call(), "the run is still current")
			_HsTplGeneration += 1
			try AssertFalse(Sink["current"].Call(), "until a newer one starts")
			finally _HsTplGeneration -= 1
			AssertEqual(HsTplChordKeys("ctrl+a"), Sink["chord"].Call("ctrl+a"), "a chord is pressed as keys")
			Rang := 0
			TestTimersHeld(() => (Sink["after"].Call(0, () => Rang += 1),
				AssertEqual(0, Rang, "a wait leaves the thread first")))
			TestTimerTurn()
			AssertEqual(1, Rang, "then goes on, once")
			Beeped := Sink["beep"].Call()
			AssertTrue(Beeped == HsTplDesktopBeep(), "the beep says whether Windows took it")
		}
	}
}
Test("template ports: each operation reaches its own part of the desktop (template-driver-ports)",
	_TDP_SinkReachesTheDesktop)





; ===========================================
; ===========================================
; ======= 3/ Typed context and clocks =======
; ===========================================
; ===========================================

_TDP_ForgetsTheTypedWords() {
	global HSE_Buffer, HSE_PrivateAncestry, HSE_StartIsWordBoundary
	HSE_TestReset()
	try {
		HSE_FeedReset(true)
		HSE_FeedChar("m"), HSE_FeedChar("e")
		HSE_PrivateAncestry := "me"
		_HsTplResetMatcher()
		AssertEqual("", HSE_Buffer, "no hotstring completes across a template")
		AssertEqual("", HSE_PrivateAncestry)
		AssertFalse(HSE_StartIsWordBoundary, "what precedes the caret is unknown")
		HSE_Register("*", "ab", () => 0)
		HSE_FeedChar("a")
		AssertEqual("", HSE_FeedChar("b"), "so a word-start hotstring waits for the next word")
	} finally HSE_TestReset()
}
Test("template ports: the words typed before a template are forgotten (template-driver-ports)",
	_TDP_ForgetsTheTypedWords)

_TDP_Clocks() {
	Ports := HsTplDefaultPorts()
	Before := A_Now
	Now := Ports["now"].Call()
	After := A_Now
	Written := Format("{:04}{:02}{:02}{:02}{:02}{:02}", Now["year"], Now["month"], Now["day"], Now["hour"],
		Now["min"], Now["sec"])
	AssertTrue(Written >= Before && Written <= After, "the wall clock, field by field: " . Written)
	AssertTrue(Now["year"] is Integer && Now["sec"] is Integer, "as numbers")
	Unix := DateDiff(A_NowUTC, "19700101000000", "Seconds")
	AssertTrue(Abs(Ports["timestamp"].Call() - Unix) <= 1, "seconds since 1970")
	AssertTrue(Abs(Ports["now_ms"].Call() - A_TickCount) < 1000, "the clock of the deadline")
	Drawn := Map()
	loop 200
		Drawn[Ports["random"].Call(2, 4)] := true
	AssertEqual(3, Drawn.Count, "every number of a range, both ends included")
	TestTimersHeld(() => Ports["arm"].Call(() => Drawn["fired"] := true, 0).Call())
	TestTimerTurn()
	AssertFalse(Drawn.Has("fired"), "a canceled wait never fires")
}
Test("template ports: the clocks and draws of a run (template-driver-ports)", _TDP_Clocks)

_TDP_HeldKeyAndNotice() {
	_TDP_WithShell(Shell)
	Shell(Opened, Notices) {
		_TDP_WithSends(Body)
		Body(Sent) {
			Ports := HsTplDefaultPorts()
			TestTimersHeld(() => (Ports["retype"].Call("`n"),
				AssertEqual(HsTplLiteralKeys("`n"), Sent[1], "the key held back by a refusal is typed"),
				AssertFalse(Keystats.synth_owners[Keystats.synth_owners.Length]["private"], "it is no secret")))
			Ports["notice"].Call("why")
			AssertEqual("why", Notices[1][1], "the reason is shown")
			AssertTrue((Notices[1][2] & 3) == 2, "as a warning")
			AssertEqual(t("menu.hotstrings"), Ports["translate"].Call("menu.hotstrings"), "in the user's language")
			AssertFalse(Ports["paste_text"].Call(), "an ordinary window takes typed text")
			AssertEqual(InsertionPolicyRule("test.exe")["id"], Ports["insertion_rule"].Call()["id"])
			SimulateNotepadActive()
			try AssertTrue(Ports["paste_text"].Call(), "Notepad loses it, so it is pasted")
			finally SimulateRegularApp()
		}
	}
}
Test("template ports: a refusal gives the held key back and says why (template-driver-ports)", _TDP_HeldKeyAndNotice)
