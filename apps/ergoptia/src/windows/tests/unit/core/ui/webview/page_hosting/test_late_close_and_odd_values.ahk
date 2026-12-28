; tests/unit/core/ui/webview/page_hosting/test_late_close_and_odd_values.ahk

; ==============================================================================
; MODULE: Late Close And Odd Value Tests
; DESCRIPTION:
; A hidden browser that refuses to close once nobody wants it, and a reading
; choice handed a value that is no text for a setting that offers no choice.
; The doubles are those of test_browser_start_states.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; The browser arrives after the stop and refuses to close. Between taking it and no
; longer waiting for it, a callback would find both or neither: nothing may come in.
_LCO_RefusedLateClose() {
	Previous := Critical("Off")
	try {
		World := _BSS_Warmup(), Owner := World.Owner
		Owner.Begin()
		World.Environment.Done.Call("env")
		Owner.Stop()
		Held := 0, Steps := []
		Owner.DefineProp("Controller", {
			get: (This) => Held,
			set: (This, Value) => (Steps.Push(A_IsCritical ? "alone" : "interruptible"), Held := Value) })
		Refusing := true
		Close(*) {
			if Refusing
				throw Error("busy")
			World.Log.Push("controller closed")
		}
		World.Browser.DefineProp("Close", { Call: Close })
		AssertEqual("busy", _BSS_Refusal(() => World.Controller.Done.Call(World.Browser)))
		AssertEqual("alone", ArrayJoin(Steps, ","), "it is taken in one piece")
		AssertFalse(A_IsCritical, "and the keyboard is let go after it")
		AssertEqual(0, World.Log.Length, "its window stays while it runs")
		Refusing := false
		Owner.Stop()
		AssertEqual("controller closed,host destroyed", ArrayJoin(World.Log, ","), "the next stop leaves nothing running")
	} finally Critical(Previous)
}
Test("browser warm-up: a late browser that refuses to close is kept in one piece (late-close-and-odd-values)",
	_LCO_RefusedLateClose)

_LCO_OddChoice() {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		AssertTrue(ReadingPrefs_Accepts("no_such_setting", 5) == false)
		AssertTrue(ReadingPrefs_Set("no_such_setting", 5) == false)
	} finally LoggerClearTestSink()
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "script.no_such_setting has no value '5'; it is unchanged.")
}
Test("reading choice: what is no text is refused for any setting (late-close-and-odd-values)", _LCO_OddChoice)
