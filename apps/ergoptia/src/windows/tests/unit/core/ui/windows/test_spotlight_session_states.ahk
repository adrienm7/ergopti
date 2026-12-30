; tests/unit/core/ui/windows/test_spotlight_session_states.ahk

; ==============================================================================
; MODULE: Spotlight Session State Tests
; DESCRIPTION:
; The mouse highlight from its start to its end: which caller may start or end
; it, what is drawn and where, when it goes by itself, and the order in which
; its windows and GDI+ handles are given back, now or later. No bitmap reaches
; the screen: the native drawing and upload calls are recorded.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\core\timers_due.ahk

#Include %A_LineFile%\..\..\..\..\..\fixtures\spotlight_recorded_natives.ahk

_SPSS_StateText(State) => State["Phase"] . " " . State["Generation"] . " " . State["Active"] . " " . IsObject(State["Session"])
	. " " . State["StartX"] . "," . State["StartY"] . "," . State["StartedTick"] . "," . State["DurationMs"]





; ============================================
; ============================================
; ======= 1/ Who may start and dismiss =======
; ============================================
; ============================================

_SPSS_Data() => Map("StartX", 10, "StartY", 20, "StartedTick", 30, "DurationMs", 40)

_SPSS_Lifecycle() {
	State := _SpotlightNewState(), Timer := _SPSS_Native(), Receipt := _SpotlightSessionNewReceipt()
	AssertEqual("idle 0 0 0 0,0,0,0", _SPSS_StateText(State))
	AssertEqual(0, _SpotlightActiveSnapshot(State), "nothing is shown")
	Claim := _SpotlightClaimStart(State, Timer)
	AssertEqual("1 1 0", Claim["ok"] . " " . Claim["generation"] . " " . Claim["previous"])
	AssertEqual("starting 1 0 0 0,0,0,0", _SPSS_StateText(State))
	AssertEqual(0, _SpotlightActiveSnapshot(State), "nor while it starts")
	AssertFalse(_SpotlightPublishStart(State, 2, Receipt, _SPSS_Data(), Timer), "another start's receipt is refused")
	AssertTrue(_SpotlightPublishStart(State, 1, Receipt, _SPSS_Data(), Timer) == true)
	AssertEqual("active 1 1 1 10,20,30,40", _SPSS_StateText(State))
	AssertEqual("stop arm", Timer.Text())
	Shown := _SpotlightActiveSnapshot(State)
	AssertEqual("1 10 20 30 40", Shown["Generation"] . " " . Shown["StartX"] . " " . Shown["StartY"] . " "
		. Shown["StartedTick"] . " " . Shown["DurationMs"])
	AssertFalse(_SpotlightPublishStart(State, 1, Receipt, _SPSS_Data(), Timer), "it is published once")
	State["Active"] := false
	AssertEqual(0, _SpotlightActiveSnapshot(State))
	State["Active"] := true
	Refused := _SpotlightClaimDismiss(State, 5, Timer)
	AssertEqual("0 1 0", Refused["ok"] . " " . Refused["generation"] . " " . Refused["receipt"], "a stale dismissal")
	Ended := _SpotlightClaimDismiss(State, 1, Timer)
	AssertTrue(Ended["ok"] == true && Ended["pending"] == false && Ended["receipt"] == Receipt)
	AssertEqual(1, Ended["generation"])
	AssertEqual("cleaning 1 0 0 0,0,0,0", _SPSS_StateText(State))
	AssertEqual("stop arm stop", Timer.Text(), "the poll ends with it")
	for Expected in [0, 1]
		AssertFalse(_SpotlightClaimDismiss(State, Expected, Timer)["ok"], "a second dismissal has nothing to release")
	AssertFalse(_SpotlightClaimStart(State, Timer)["ok"], "a start waits for the cleanup")
	AssertFalse(_SpotlightFinishDismiss(State, 2))
	AssertFalse(_SpotlightAbandonStart(State, 1), "a cleanup is not a start")
	AssertTrue(_SpotlightFinishDismiss(State, 1) == true)
	AssertEqual("idle 1 0 0 0,0,0,0", _SPSS_StateText(State))
	AssertFalse(_SpotlightFinishDismiss(State, 1), "it ends once")
	AssertFalse(_SpotlightClaimDismiss(State, 0, Timer)["ok"], "nothing to dismiss")
	AssertEqual(2, _SpotlightClaimStart(State, Timer)["generation"], "the next one has its own number")
}
Test("spotlight: one highlight starts, shows and ends (spotlight-session-states)", _SPSS_Lifecycle)

_SPSS_DismissedWhileStarting() {
	State := _SpotlightNewState(), Timer := _SPSS_Native()
	_SpotlightClaimStart(State, Timer)
	Claim := _SpotlightClaimDismiss(State, 1, Timer)
	AssertTrue(Claim["ok"] == true && Claim["pending"] == true, "the start is told to give up")
	AssertEqual("1 0", Claim["generation"] . " " . Claim["receipt"])
	AssertEqual("cancelling 1 0 0 0,0,0,0", _SPSS_StateText(State))
	AssertFalse(_SpotlightClaimStart(State, Timer)["ok"])
	AssertFalse(_SpotlightClaimDismiss(State, 1, Timer)["ok"])
	AssertFalse(_SpotlightPublishStart(State, 1, Map(), _SPSS_Data(), Timer), "it is never shown")
	AssertFalse(_SpotlightFinishDismiss(State, 1))
	AssertFalse(_SpotlightAbandonStart(State, 2))
	AssertTrue(_SpotlightAbandonStart(State, 1) == true)
	AssertEqual("idle 1 0 0 0,0,0,0", _SPSS_StateText(State))
	AssertFalse(_SpotlightAbandonStart(State, 1))
	_SpotlightClaimStart(State, Timer)
	AssertTrue(_SpotlightAbandonStart(State, 2) == true, "a failed start frees its place")
	AssertEqual("idle", State["Phase"])
}
Test("spotlight: a dismissal during the start is kept (spotlight-session-states)", _SPSS_DismissedWhileStarting)

_SPSS_PublicationRefusals() {
	State := _SpotlightNewState(), Timer := _SPSS_Native("arm", true)
	for Arguments in [[0, _SPSS_Data()], [Map(), 0]]
		AssertEqual("Spotlight publication requires receipt and data Maps",
			_SPSS_Refusal(_SpotlightPublishStart.Bind(State, 1, Arguments[1], Arguments[2], Timer)))
	AssertEqual("Spotlight state must be a Map", _SPSS_Refusal(_SpotlightClaimStart.Bind(0, Timer)))
	_SpotlightClaimStart(State, Timer)
	AssertEqual("native failure", _SPSS_Refusal(_SpotlightPublishStart.Bind(State, 1, Map(), _SPSS_Data(), Timer)))
	AssertEqual("stop arm stop", Timer.Text(), "a poll that could not start is stopped")
	AssertEqual("starting", State["Phase"], "and nothing is shown")
}
Test("spotlight: a highlight without its poll is not shown (spotlight-session-states)", _SPSS_PublicationRefusals)





; =================================
; =================================
; ======= 2/ Native handles =======
; =================================
; =================================

_SPSS_Acquire() {
	for FailAt, Expected in Map("", ["", 61, 62], "load", ["LoadLibraryW refused gdiplus.dll", 0, 0],
			"startup", ["GdiplusStartup failed with status 3", 61, 62], "no token", ["GdiplusStartup failed with status 0", 61, 0]) {
		Receipt := _SpotlightSessionNewReceipt()
		AssertEqual(Expected[1], _SPSS_Refusal(_SpotlightSessionAcquireGdi.Bind(Receipt, _SPSS_Native(FailAt))))
		AssertEqual(Expected[2] . "," . Expected[3], Receipt["module"] . "," . Receipt["token"], "what was acquired is owned")
	}
	for Bad in [0, Map(), Map("windows", 5)] {
		AssertEqual("Spotlight session receipt is invalid", _SPSS_Refusal(_SpotlightSessionAcquireGdi.Bind(Bad, _SPSS_Native())))
		AssertEqual("Spotlight session receipt is invalid", _SPSS_Refusal(_SpotlightSessionOwnWindow.Bind(Bad, 5)))
		AssertTrue(_SpotlightSessionRelease(Bad, _SPSS_Native()), "nothing owned, nothing to release")
	}
	Receipt := _SpotlightSessionNewReceipt(), Native := _SPSS_Native()
	AssertEqual(71, _SpotlightSessionAcquireWindow(Receipt, () => 71, Native))
	AssertEqual("71", ArrayJoin(Receipt["windows"], ","))
	AssertEqual("Spotlight overlay creation returned a null HWND",
		_SPSS_Refusal(_SpotlightSessionAcquireWindow.Bind(Receipt, () => 0, Native)))
	AssertEqual("Spotlight window creator must be callable",
		_SPSS_Refusal(_SpotlightSessionAcquireWindow.Bind(Receipt, 5, Native)))
	AssertEqual("", Native.Text())
	_SPSS_Refusal(_SpotlightSessionAcquireWindow.Bind(0, () => 72, Native))
	AssertEqual("destroy:72", Native.Text(), "a window nobody can own is destroyed")
}
Test("spotlight: each native handle is owned once acquired (spotlight-session-states)", _SPSS_Acquire)

_SPSS_Owned() {
	Receipt := _SpotlightSessionNewReceipt()
	Receipt["module"] := 61, Receipt["token"] := 62, Receipt["windows"] := [71, 72]
	return Receipt
}

_SPSS_ReleaseOrder() {
	global _SpotlightSessionCleanupDebt
	for FailAt, Expected in Map("destroy:72", ["destroy:72", "71,72 62 61"], "destroy:71", ["destroy:72 destroy:71", "71 62 61"],
			"shutdown:62", ["destroy:72 destroy:71 shutdown:62", " 62 61"],
			"free:61", ["destroy:72 destroy:71 shutdown:62 free:61", " 0 61"]) {
		for Throws in [false, true] {
			Receipt := _SPSS_Owned(), Native := _SPSS_Native(FailAt, Throws)
			AssertTrue(_SpotlightSessionSettle(Receipt, Native) == false)
			AssertEqual(Expected[1], Native.Text(), "nothing after a refused step")
			AssertEqual(Expected[2], ArrayJoin(Receipt["windows"], ",") . " " . Receipt["token"] . " " . Receipt["module"])
			AssertEqual(1, _SpotlightSessionCleanupDebt.Length, "the rest is kept for later")
			AssertTrue(_SpotlightSessionDrainDebt(Native) == false)
			AssertEqual(1, _SpotlightSessionCleanupDebt.Length, "once")
			Native.FailAt := ""
			AssertTrue(_SpotlightSessionDrainDebt(Native) == true)
			AssertEqual(" 0 0", ArrayJoin(Receipt["windows"], ",") . " " . Receipt["token"] . " " . Receipt["module"])
			AssertEqual(0, _SpotlightSessionCleanupDebt.Length)
		}
	}
	Native := _SPSS_Native()
	AssertTrue(_SpotlightSessionSettle(_SPSS_Owned(), Native) == true)
	AssertEqual("destroy:72 destroy:71 shutdown:62 free:61", Native.Text(), "the windows, GDI+, then its library")
	AssertEqual(0, _SpotlightSessionCleanupDebt.Length)
}
Test("spotlight: a refused release keeps what depends on it (spotlight-session-states)", (*) => _SPSS_NoDebt(_SPSS_ReleaseOrder))

; A GDI+ graphics double: Status names what each call answers.
class _SPSS_Graphics {
	__New(FailAt := "") {
		this.FailAt := FailAt, this.Events := []
	}
	Do(Text) => (this.Events.Push(Text), this.FailAt == Text ? 1 : 0)
	CreateGraphics(MemDC, &Graphics) {
		Graphics := this.FailAt == "null" ? 0 : 88
		return this.Do("create")
	}
	SetSmoothing(Graphics) => this.Do("smooth")
	SetCompositingMode(Graphics) => this.Do("mode")
	SetCompositingQuality(Graphics) => this.Do("quality")
	DeleteGraphics(Graphics) => this.Do("delete")
}

_SPSS_GraphicsSetup() {
	Context := "Spotlight could not create its GDI+ Graphics context"
	for FailAt, Expected in Map("", ["", "create smooth mode quality paint delete"], "create", [Context, "create delete"],
			"null", [Context, "create"], "smooth", ["Spotlight could not configure GDI+ smoothing", "create smooth delete"],
			"mode", ["Spotlight could not configure GDI+ compositing mode", "create smooth mode delete"],
			"quality", ["Spotlight could not configure GDI+ compositing quality", "create smooth mode quality delete"]) {
		Native := _SPSS_Graphics(FailAt)
		Paint := (Graphics, W, H) => Native.Events.Push(Graphics == 88 && W == 5 && H == 6 ? "paint" : "wrong")
		AssertEqual(Expected[1], _SPSS_Refusal(_SpotlightDrawWithGdiPlus.Bind(Paint, 4, 5, 6, Native)))
		AssertEqual(Expected[2], ArrayJoin(Native.Events, " "), "each context made is deleted")
	}
	AssertEqual("Spotlight draw callback must be callable", _SPSS_Refusal(_SpotlightDrawWithGdiPlus.Bind(0, 4, 5, 6, Native)))
}
Test("spotlight: nothing is drawn on a context half set up (spotlight-session-states)", _SPSS_GraphicsSetup)

_SPSS_RefusedUpload() {
	Events := []
	AssertEqual(0, _SpotlightCreateOverlayWindow(Map(), (*) => 0, (*) => 71, (*) => false,
		(*) => Events.Push("show"), (Hwnd) => Events.Push("destroy " . Hwnd)))
	AssertEqual("destroy 71", ArrayJoin(Events, ","), "a window without its drawing is never shown")
}
Test("spotlight: a refused drawing shows no window (spotlight-session-states)", _SPSS_RefusedUpload)





; ================================
; ================================
; ======= 3/ What is drawn =======
; ================================
; ================================

_SPSS_Shapes() {
	Native := _SPSS_Paint()
	_SpotlightDrawCircleResources(9, 12, 60, 6, 0x66FFDA00, 0xE6FFDA00, Native)
	AssertEqual("brush 66FFDA00|fill ellipse 9/51 12,12,120,120|pen E6FFDA00/6|draw ellipse 9/52 15,15,114,114|"
		. "delete pen|delete brush", ArrayJoin(Native.Events, "|"), "the stroke stays inside the disc")
	Native := _SPSS_Paint()
	_SpotlightDrawCrossResources(9, 12, 60, 14, 6, 0x66E61A0D, 0xE6E61A0D, Native)
	AssertEqual("brush 66E61A0D|fill 9/51 12,65,120,14|fill 9/51 65,12,14,120|pen E6E61A0D/6|"
		. "draw 9/52 15,68,114,8|draw 9/52 68,15,8,114|delete pen|delete brush", ArrayJoin(Native.Events, "|"),
		"two bars crossing at the centre")
}
Test("spotlight: the disc and the cross have their shape (spotlight-session-states)", (*) => _SPSS_NoDebt(_SPSS_Shapes))

_SPSS_PaintRefusals() {
	Circle := (Native) => _SPSS_Refusal(_SpotlightDrawCircleResources.Bind(9, 12, 60, 6, 1, 2, Native))
	Cross := (Native) => _SPSS_Refusal(_SpotlightDrawCrossResources.Bind(9, 12, 60, 14, 6, 1, 2, Native))
	for Row in [
		[Circle, "brush", "GdipCreateSolidFill for the Spotlight circle failed with status 7"],
		[Circle, "null brush", "GdipCreateSolidFill for the Spotlight circle failed with status 0"],
		[Circle, "fill ellipse", "GdipFillEllipse for the Spotlight circle failed with status 7"],
		[Circle, "pen", "GdipCreatePen1 for the Spotlight circle failed with status 7"],
		[Circle, "null pen", "GdipCreatePen1 for the Spotlight circle failed with status 0"],
		[Circle, "draw ellipse", "GdipDrawEllipse for the Spotlight circle failed with status 7"],
		[Circle, "delete pen", "Spotlight paint cleanup was refused"],
		[Cross, "brush", "GdipCreateSolidFill for the Spotlight cross failed with status 7"],
		[Cross, "fill", "horizontal fill for the Spotlight cross failed with status 7"],
		[Cross, "pen", "GdipCreatePen1 for the Spotlight cross failed with status 7"],
		[Cross, "draw", "horizontal stroke for the Spotlight cross failed with status 7"]
	] {
		global _SpotlightPaintCleanupDebt := []
		Native := _SPSS_Paint(Row[2])
		AssertEqual(Row[3], Row[1].Call(Native))
		AssertEqual(Row[2] == "delete pen" ? 1 : 0, _SpotlightPaintCleanupDebt.Length)
		if (Row[2] == "delete pen") {
			AssertEqual("Previous Spotlight paint cleanup is still pending", Circle(Native))
			Native.FailAt := "", Native.Events := []
			AssertEqual("", Circle(Native))
			AssertEqual("delete pen|delete brush|brush 00000001", Native.Events[1] . "|" . Native.Events[2] . "|" . Native.Events[3],
				"the kept handles go before a new drawing")
		} else {
			Made := 0, Deleted := 0
			for Event in Native.Events {
				Made += InStr(Event, "brush ") == 1 || InStr(Event, "pen ") == 1
				Deleted += InStr(Event, "delete ") == 1
			}
			Null := InStr(Row[2], "null") == 1 ? 1 : 0
			AssertEqual(Made - Null, Deleted, "each handle made is deleted after a refused " . Row[2])
		}
	}
	; The second bar and the second stroke refuse on their own.
	for Name, Message in Map("FillRectangle", "vertical fill for the Spotlight cross failed with status 7",
			"DrawRectangle", "vertical stroke for the Spotlight cross failed with status 7") {
		Native := _SPSS_Paint()
		Native.DefineProp(Name, { Call: _SPSS_SecondFails.Bind({ Count: 0 }) })
		AssertEqual(Message, Cross(Native))
	}
	AssertEqual("Spotlight paint callback must be callable", _SPSS_Refusal(_SpotlightPaintRun.Bind(5, _SPSS_Paint())))
}
_SPSS_SecondFails(Calls, *) => (Calls.Count += 1, Calls.Count == 2 ? 7 : 0)
Test("spotlight: a refused drawing step is named and cleaned (spotlight-session-states)", (*) => _SPSS_NoDebt(_SPSS_PaintRefusals))

_SPSS_PaintReceipts() {
	Receipt := _SpotlightPaintNewReceipt()
	AssertEqual(5, _SpotlightPaintOwn(Receipt, "brush", 5))
	AssertEqual("Spotlight cannot own a null pen handle", _SPSS_Refusal(_SpotlightPaintOwn.Bind(Receipt, "pen", 0)))
	for Bad in [0, Map(), Map("resources", 5)] {
		AssertEqual("Spotlight paint receipt is invalid", _SPSS_Refusal(_SpotlightPaintOwn.Bind(Bad, "pen", 1)))
		AssertTrue(_SpotlightPaintRelease(Bad, _SPSS_Paint()) == true)
	}
	_SpotlightPaintOwn(Receipt, "unknown", 6)
	AssertTrue(_SpotlightPaintRelease(Receipt, _SPSS_Paint()) == false, "a handle of no known kind is kept")
	AssertEqual(2, Receipt["resources"].Length)
	Receipt["resources"].Pop()
	AssertTrue(_SpotlightPaintRelease(Receipt, { DeleteBrush: (*) => Map()["broken"] }) == false)
	AssertEqual(1, Receipt["resources"].Length, "a failed deletion keeps its handle")
	AssertTrue(_SpotlightPaintRelease(Receipt, _SPSS_Paint()) == true)
	AssertEqual(0, Receipt["resources"].Length)
}
Test("spotlight: a drawing handle is kept until deleted (spotlight-session-states)", (*) => _SPSS_NoDebt(_SPSS_PaintReceipts))

_SPSS_Announcement() {
	Said := []
	Announce := (Hwnd, Text) => Said.Push(Hwnd . " " . Text)
	Text := t("accessibility.spotlight_shown")
	AssertEqual("", _SpotlightAnnounce(Map("windows", [71]), () => false, Announce), "no screen reader")
	for Bad in [0, Map(), Map("windows", []), Map("windows", 5)]
		AssertEqual("", _SpotlightAnnounce(Bad, () => true, Announce), "no window to speak from")
	TestTimersHeld(() => (AssertEqual(Text, _SpotlightAnnounce(Map("windows", [71, 72]), () => true, Announce)),
		AssertEqual(0, Said.Length, "the shortcut does not wait for it")))
	TestTimersDue(30)
	AssertEqual("71 " . Text, ArrayJoin(Said, ","), "the disc speaks once")
}
Test("spotlight: a screen reader hears it once (spotlight-session-states)", _SPSS_Announcement)





; ==========================================
; ==========================================
; ======= 4/ The highlight on screen =======
; ==========================================
; ==========================================

; The source of the private child: the highlight's own files, then the cases.
_SPSS_ChildSource() {
	global _DriverDir, _SharedDir
	; The screen reader's flag belongs to the host: it reads as off here.
	Source := "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#SingleInstance Off`n#Warn All, StdOut`n#Warn VarUnset, Off`n"
		. "A11ySystem_ScreenReaderOn() => false`n"
	Seen := Map()
	for Symbol in ["GR_CreateWindow", "MCGetPosStrict", "TickExpired", "ParseTomlFile", "IniCacheGet", "TimingsLoadShared",
			"ArrayJoin", "SpotlightMouseAt"] {
		Owner := _DriverProductionFileForSymbol(Symbol, _DriverDir)
		AssertTrue(Owner != "", "the owner of " . Symbol)
		if !Seen.Has(Owner)
			Source .= "#Include " . Owner . "`n"
		Seen[Owner] := true
	}
	return Source . "#Include " . _DriverDir . "\tests\test_framework.ahk`n"
		. "TimingsLoadShared(" . JsonStringLiteral(_SharedDir) . ")`n"
		. "#Include " . _DriverDir . "\tests\fixtures\spotlight_on_screen_body.ahk`n"
}

_SPSS_OnScreen() {
	Directory := A_Temp . "\ui_test_spss_" . A_ScriptHwnd . "_" . A_TickCount
	DirCreate(Directory)
	State := { Calls: 0, Code: -1, Output: "", ErrorText: "" }
	Complete(Code, Output, ErrorText) {
		State.Code := Code, State.Output := Output, State.ErrorText := ErrorText
		State.Calls += 1
	}
	Handle := 0
	PreviousCritical := Critical("Off")
	try {
		FileAppend(_SPSS_ChildSource(), Directory . "\subject.ahk", "UTF-8")
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut=UTF-8", Directory . "\subject.ahk"], Complete)
		AssertTrue(Handle.start(), "the private child starts")
		Started := A_TickCount
		while (State.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS) {
			_SR_TreePoll()
			Sleep(10)
		}
	} finally {
		if IsObject(Handle)
			Handle.terminate()
		DirDelete(Directory, true)
		Critical(PreviousCritical)
	}
	AssertFalse(InStr(State.Output, "FAIL "), State.Output)
	for Name in ["a disc surrounds the mouse until dismissed", "the screens without the mouse are crossed", "a failed start leaves nothing on screen", "it goes when the mouse moves or its time ends"]
		AssertContains(State.Output, "PASS " . Name)
	AssertEqual(0, State.Code, State.Output)
}
Test("spotlight: the highlight surrounds the mouse, crosses the other screens and goes (spotlight-session-states)",
	_SPSS_OnScreen)
