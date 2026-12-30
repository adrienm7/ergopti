; tests/fixtures/metrics/widget/gdiplus_steps_body.ahk

; ==============================================================================
; MODULE: Widget Drawing Library Steps Child
; DESCRIPTION:
; Who owns each handle when the drawing library refuses one of its calls: a handle
; that was never given is never given back.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include ../child_harness.ahk
#Include ../../../../metrics/ui/wpm/gdiplus_ownership.ahk

; The calls the adapters make themselves: written down, never made.
DllCall(Target, Parts*) => Called(Target, Parts*)

; A library that refuses the call named FailAt and gives nothing for it.
class Library {
	fails := "", families := 0

	Give(Name, &Handle, Value) {
		if Name == this.fails
			return 3
		Handle := Value
		return 0
	}
	LoadModule() => 1
	Startup(StartupInput, &Token) => this.Give("start", &Token, 2)
	CreateFamily(Name, &Family) => (Called("family", Name), this.Give("family", &Family, 3))
	CreateFont(Family, LabelPx, &Font) => this.Give("font", &Font, 4)
	CreateFormat(&Handle) => this.Give("format", &Handle, 5)
	CreateGraphics(MemDC, &Graphics) => this.Give("graphics", &Graphics, 6)
	SetFormatAlign(Handle) => 0
	SetFormatLineAlign(Handle) => 0
	Shutdown(Token) => (Called("stop", Token), true)
	FreeModule(Module) => (Called("unload", Module), true)
	DeleteFamily(Handle) => (Called("free", Handle), 0)
	DeleteFont(Handle) => (Called("free", Handle), 0)
	DeleteFormat(Handle) => (Called("free", Handle), 0)
	DeleteGraphics(Handle) => (Called("free", Handle), 0)
}

Case_StartRefused() {
	Native := Library()
	for Step, Expected in Map("start", "unload 1", "family", "family Segoe UI, family Arial, stop 2, unload 1",
		"font", "family Segoe UI, free 3, stop 2, unload 1", "format", "family Segoe UI, free 4, free 3, stop 2, unload 1") {
		Native.fails := Step
		Result := _WPMGdipAcquire(12, Native)
		Same("0 0", Result["ok"] . " " . Result["receipt"], Step)
		Same(Map("start", "GdiplusStartup failed with status 3", "family", "no WPM font family could be created", "font",
			"the WPM label font could not be created", "format", "the WPM string format could not be created")[Step], Result["error"])
		Same(Expected, Calls(), "only what was given goes back: " . Step)
	}
	Native.fails := ""
	Same(true, _WPMGdipAcquire(1, Native)["ok"], "the smallest label")
	Same(false, _WPMGdipAcquire(0, Native)["ok"])
}

; A call that says no and gives a handle all the same: nothing else is tried with it.
Case_Ambiguous() {
	Native := Library()
	Native.DefineProp("CreateFamily", {Call: (This, Name, &Family) => (Called("family", Name), Family := 3, 7)})
	Result := _WPMGdipAcquire(12, Native)
	Same("Segoe UI family returned an ambiguous failed handle", Result["error"])
	Same("family Segoe UI, free 3, stop 2, unload 1", Calls())
}

; The second font says no in the same way, or says yes and gives nothing.
Case_SecondFont() {
	Native := Library()
	for Row in [[7, 3, "family Segoe UI, family Arial, free 3, stop 2, unload 1"], [0, 0, "family Segoe UI, family Arial, stop 2, unload 1"]] {
		Status := Row[1], Given := Row[2]
		Create(This, Name, &Family) {
			Called("family", Name)
			if Name == "Segoe UI"
				return 3
			Family := Given
			return Status
		}
		Native.DefineProp("CreateFamily", {Call: Create})
		Result := _WPMGdipAcquire(12, Native)
		Same("0 no WPM font family could be created", Result["ok"] . " " . Result["error"])
		Same(Row[3], Calls())
	}
}

Case_NothingTaken() {
	Same(true, _WPMGdipRelease(Map(), Library()))
	Same("", Calls())
}

Case_FrameRefused() {
	Native := Library(), Native.fails := "graphics"
	Result := _WPMGdipRunFrame(1, (*) => Called("draw"), Native)
	Same("0 0 GdipCreateFromHDC failed with status 3", Result["ok"] . " " . Result["receipt"] . " " . Result["error"])
	Same("", Calls())
}

; What cannot be read back from the library: its start and stop, the language of
; the labels, and how much of a label is written.
Case_Asked() {
	Handle := 0
	Child.answers["Kernel32\LoadLibraryW"] := 77, Child.answers["gdiplus\GdipDeleteGraphics"] := 5
	Same("77 5", _WPMGdipNative.LoadModule() . " " . _WPMGdipFrameNative.DeleteGraphics(8), "the answers are the library's own")
	Same("Kernel32\LoadLibraryW Str gdiplus.dll Ptr, gdiplus\GdipDeleteGraphics Ptr 8", Calls())
	_WPMGdipNative.Startup(Buffer(24, 0), &Handle)
	Same("gdiplus\GdiplusStartup Ptr* VarRef Ptr Buffer Ptr 0", Calls(), "nothing is wanted back but the token")
	Same(true, _WPMGdipNative.Shutdown(9))
	Same("gdiplus\GdiplusShutdown Ptr 9", Calls())
	_WPMGdipNative.CreateFormat(&Handle)
	Same("gdiplus\GdipCreateStringFormat Int 0 UShort 0 Ptr* VarRef", Calls(), "in no language of its own")
	_WPMGdipFrameNative.DrawString(1, "123", 2, 3, 4, 5)
	Same("gdiplus\GdipDrawString Ptr 1 WStr 123 Int -1 Ptr 2 Ptr 3 Ptr 4 Ptr 5", Calls(), "to the end of the text")
}

Child_RunCases(() => 0, Case_StartRefused, Case_Ambiguous, Case_SecondFont, Case_NothingTaken, Case_FrameRefused, Case_Asked)
