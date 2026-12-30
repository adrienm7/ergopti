; tests/fixtures/spotlight_on_screen_body.ahk

; ==============================================================================
; MODULE: Spotlight On-Screen Fixture
; DESCRIPTION:
; Runs the whole mouse highlight in a private process, over real windows and
; recorded drawing calls: the unit suite replaces the shortcut's entry point by
; a stub, so only a child can reach it. Prints one PASS or FAIL line per case.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include spotlight_recorded_natives.ahk

; Runs Body on an idle highlight whose GDI+, bitmaps and poll are recorded.
_SPSS_OnScreen(Body) {
	global _Spotlight_State
	WasSuspended := A_IsSuspended
	_Spotlight_State := _SpotlightNewState()
	World := { Paint: _SPSS_Paint(), Session: _SPSS_Native(), Timer: _SPSS_Native(), Windows: [], FailUpload: false }
	Paint := World.Paint, Session := World.Session, Timer := World.Timer
	Upload(Handle, Dest, Size, *) {
		World.Windows.Push(Handle)
		World.Paint.Events.Push("at " . NumGet(Dest, 0, "Int") . "," . NumGet(Dest, 4, "Int") . " " . NumGet(Size, 0, "Int")
			. "x" . NumGet(Size, 4, "Int"))
		return !World.FailUpload
	}
	Graphics(MemDC, &Handle) {
		Handle := 9
		return 0
	}
	Ok := (*) => 0
	Restores := [
		_SPSS_Patch(_GRBitmapNative, Map("UpdateLayeredWindow", Upload)),
		_SPSS_Patch(_SpotlightGdiNative, Map("SetSmoothing", Ok, "SetCompositingMode", Ok,
			"SetCompositingQuality", Ok, "DeleteGraphics", Ok)),
		_SPSS_Patch(_SpotlightSessionTimerNative, Map("Arm", () => Timer.Arm(), "Stop", () => Timer.Stop())),
		_SPSS_Patch(_SpotlightSessionNative, Map("LoadModule", () => Session.LoadModule(),
			"Shutdown", (Token) => Session.Shutdown(Token), "FreeModule", (Module) => Session.FreeModule(Module)))
	]
	; Methods with an output argument take it by reference, class included.
	SavedCreate := _SpotlightGdiNative.GetOwnPropDesc("CreateGraphics")
	SavedStartup := _SpotlightSessionNative.GetOwnPropDesc("Startup")
	SavedPaint := Map()
	_SpotlightGdiNative.DefineProp("CreateGraphics", { Call: (Owner, MemDC, &Handle) => (Handle := 9, 0) })
	_SpotlightSessionNative.DefineProp("Startup", { Call: (Owner, &Token) => Session.Startup(&Token) })
	for Name in ["CreateBrush", "DeleteBrush", "FillEllipse", "FillRectangle", "CreatePen", "DeletePen", "DrawEllipse", "DrawRectangle"]
		SavedPaint[Name] := _SpotlightPaintNative.GetOwnPropDesc(Name)
	_SpotlightPaintNative.DefineProp("CreateBrush", { Call: (Owner, Color, &Brush) => Paint.CreateBrush(Color, &Brush) })
	_SpotlightPaintNative.DefineProp("CreatePen", { Call: (Owner, Color, Width, &Pen) => Paint.CreatePen(Color, Width, &Pen) })
	_SpotlightPaintNative.DefineProp("DeleteBrush", { Call: (Owner, Brush) => Paint.DeleteBrush(Brush) })
	_SpotlightPaintNative.DefineProp("DeletePen", { Call: (Owner, Pen) => Paint.DeletePen(Pen) })
	for Name in ["FillEllipse", "FillRectangle", "DrawEllipse", "DrawRectangle"]
		_SpotlightPaintNative.DefineProp(Name, { Call: _SPSS_Forward.Bind(Paint, Name) })
	try _SPSS_NoDebt(() => Body(World))
	finally {
		if (A_IsSuspended != WasSuspended)
			Suspend(WasSuspended)
		for Restore in Restores
			Restore()
		_SpotlightGdiNative.DefineProp("CreateGraphics", SavedCreate)
		_SpotlightSessionNative.DefineProp("Startup", SavedStartup)
		_SPSS_Restore(_SpotlightPaintNative, SavedPaint)
		for Hwnd in World.Windows
			DllCall("DestroyWindow", "Ptr", Hwnd)
	}
}
_SPSS_Forward(Paint, Name, Owner, Arguments*) => Paint.%Name%(Arguments*)

_SPSS_Alive(Hwnd) => DllCall("IsWindow", "Ptr", Hwnd, "Int") != 0

_SPSS_HighlightsTheMouse(World) {
	global _Spotlight_State
	MonitorGet(MonitorGetPrimary(), &Left, &Top, &Right, &Bottom)
	X := Left + 300, Y := Top + 200
	Started := A_TickCount
	AssertTrue(SpotlightMouseAt(X, Y, 1234) == true)
	AssertEqual("brush 66FFDA00|fill ellipse 9/51 12,12,120,120|pen E6FFDA00/6|draw ellipse 9/52 15,15,114,114|"
		. "delete pen|delete brush|at " . X - 72 . "," . Y - 72 . " 144x144", ArrayJoin([World.Paint.Events[1],
		World.Paint.Events[2], World.Paint.Events[3], World.Paint.Events[4], World.Paint.Events[5], World.Paint.Events[6],
		World.Paint.Events[7]], "|"), "a yellow disc around the mouse")
	; Mirrored screens share the mouse, and the one disc.
	Others := 0
	Loop MonitorGetCount() {
		MonitorGet(A_Index, &OtherLeft, &OtherTop, &OtherRight, &OtherBottom)
		Others += X < OtherLeft || X >= OtherRight || Y < OtherTop || Y >= OtherBottom
	}
	AssertEqual(1 + Others, World.Windows.Length, "the disc, and a cross on each other screen")
	Hwnd := World.Windows[1]
	AssertTrue(DllCall("IsWindowVisible", "Ptr", Hwnd, "Int") != 0)
	AssertEqual(0xA8, WinGetExStyle(Hwnd) & 0xA8, "above the others, letting the clicks through")
	State := _Spotlight_State
	AssertEqual("active," . X . "," . Y . ",1234", State["Phase"] . "," . State["StartX"] . "," . State["StartY"] . ","
		. State["DurationMs"])
	AssertTrue(State["StartedTick"] >= Started && State["StartedTick"] <= A_TickCount)
	AssertEqual("load startup", World.Session.Text())
	AssertEqual("stop arm", World.Timer.Text())
	AssertTrue(SpotlightMouseAt(X + 5, Y, 1234), "the shortcut again moves it")
	AssertFalse(_SPSS_Alive(Hwnd), "the former one is given back first")
	AssertEqual("load startup shutdown:62 free:61 load startup", World.Session.Text())
	AssertTrue(_SpotlightDismiss(2) == true)
	AssertFalse(_SPSS_Alive(World.Windows[World.Windows.Length]))
	AssertEqual("idle", State["Phase"])
	AssertTrue(_SpotlightDismiss() == false, "nothing left to dismiss")
}

_SPSS_CrossesTheOtherScreens(World) {
	MonitorGet(1, &Left, &Top, &Right, &Bottom)
	; No screen holds this point: every screen gets its cross.
	SpotlightMouseAt(-90000, -90000, 1234)
	AssertEqual(1 + MonitorGetCount(), World.Windows.Length)
	AssertEqual("brush 66E61A0D", World.Paint.Events[8], "a red cross")
	AssertEqual("fill 9/51 12,65,120,14", World.Paint.Events[9])
	AssertEqual("pen E6E61A0D/6", World.Paint.Events[11])
	AssertEqual("at " . Left + (Right - Left) // 2 - 72 . "," . Top + (Bottom - Top) // 2 - 72 . " 144x144",
		World.Paint.Events[16], "at the centre of the screen")
	_SpotlightDismiss()
	; The first and last pixels of a screen are its own.
	for Point in [[Left, Top, 0], [Right - 1, Bottom - 1, 0], [Left - 1, Top, 1], [Left, Top - 1, 1], [Right, Top, 1], [Left, Bottom, 1]] {
		Before := World.Paint.Events.Length
		SpotlightMouseAt(Point[1], Point[2], 1234)
		Crossed := 0
		Loop World.Paint.Events.Length - Before
			Crossed += World.Paint.Events[Before + A_Index] == "at " . Left + (Right - Left) // 2 - 72 . ","
				. Top + (Bottom - Top) // 2 - 72 . " 144x144"
		AssertEqual(Point[3], Crossed > 0, "the cross of the first screen for " . Point[1] . "," . Point[2])
		_SpotlightDismiss()
	}
}

_SPSS_FailedStart(World) {
	global _Spotlight_State, _SpotlightSessionCleanupDebt
	World.FailUpload := true
	AssertEqual("Spotlight overlay creation returned a null HWND", _SPSS_Refusal(() => SpotlightMouseAt(100, 100, 50)))
	AssertEqual("idle", _Spotlight_State["Phase"], "the next shortcut may try again")
	AssertFalse(_SPSS_Alive(World.Windows[1]))
	AssertEqual("load startup shutdown:62 free:61", World.Session.Text())
	World.FailUpload := false
	Suspend(true)
	AssertEqual("Spotlight cannot publish while the driver is suspended", _SPSS_Refusal(() => SpotlightMouseAt(100, 100, 50)))
	Suspend(false)
	AssertFalse(_SPSS_Alive(World.Windows[2]))
	AssertEqual("idle", _Spotlight_State["Phase"])
	_Spotlight_State["Phase"] := "starting"
	AssertTrue(SpotlightMouseAt(100, 100, 50) == false, "a highlight already starting is left alone")
	AssertTrue(_SpotlightDismiss() == true, "a start being dismissed is acknowledged")
	AssertEqual("cancelling", _Spotlight_State["Phase"])
	_Spotlight_State["Phase"] := "idle"
	Kept := _SpotlightSessionNewReceipt()
	Kept["token"] := 99
	_SpotlightSessionCleanupDebt.Push(Kept)
	World.Session.FailAt := "shutdown:99"
	AssertEqual("Previous Spotlight session cleanup is still pending", _SPSS_Refusal(() => SpotlightMouseAt(100, 100, 50)))
	AssertEqual("idle", _Spotlight_State["Phase"])
}

; Publishes a highlight and runs one poll; tells whether it is still up.
_SPSS_StaysAfterPoll(OffsetX, OffsetY, StartedAgo, DurationMs) {
	global _Spotlight_State
	Mouse := MCGetPosStrict()
	Claim := _SpotlightClaimStart(_Spotlight_State)
	_SpotlightPublishStart(_Spotlight_State, Claim["generation"], _SpotlightSessionNewReceipt(), Map(
		"StartX", Mouse["x"] + OffsetX, "StartY", Mouse["y"] + OffsetY, "StartedTick", A_TickCount - StartedAgo,
		"DurationMs", DurationMs))
	_SpotlightTick()
	Stays := _Spotlight_State["Phase"] == "active"
	_SpotlightDismiss()
	return Stays
}

_SPSS_Poll(World) {
	for Row in [[0, 0, true], [5, 0, true], [-5, 5, true], [6, 0, false], [-6, 0, false], [0, 6, false], [0, -6, false]]
		AssertEqual(Row[3], _SPSS_StaysAfterPoll(Row[1], Row[2], 0, 60000), "the mouse moved by " . Row[1] . "," . Row[2])
	AssertFalse(_SPSS_StaysAfterPoll(0, 0, 5000, 1000), "its time is over")
	AssertTrue(_SPSS_StaysAfterPoll(0, 0, 1000, 60000))
	Suspend(true)
	AssertFalse(_SPSS_StaysAfterPoll(0, 0, 0, 60000), "a pause takes it down")
	Suspend(false)
	World.Timer.Events := []
	_SpotlightTick()
	AssertEqual("stop", World.Timer.Text(), "a poll with nothing on screen stops itself")
}

_SPSS_RunCases() {
	Failed := 0
	for Row in [["a disc surrounds the mouse until dismissed", _SPSS_HighlightsTheMouse],
			["the screens without the mouse are crossed", _SPSS_CrossesTheOtherScreens],
			["a failed start leaves nothing on screen", _SPSS_FailedStart],
			["it goes when the mouse moves or its time ends", _SPSS_Poll]] {
		try {
			_SPSS_OnScreen(Row[2])
			FileAppend("PASS " . Row[1] . "`n", "*", "UTF-8")
		} catch Any as Err {
			Failed += 1
			FileAppend("FAIL " . Row[1] . ": " . Err.Message . " [line " . Err.Line . "]`n" . Err.Stack . "`n", "*", "UTF-8")
		}
	}
	return Failed
}
ExitApp(_SPSS_RunCases())
