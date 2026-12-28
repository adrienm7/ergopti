; tests/unit/core/ui/webview/page_hosting/test_warmup_holdings.ahk

; ==============================================================================
; MODULE: Browser Warm-Up Holdings Tests
; DESCRIPTION:
; What the hidden browser's owner waits for at each end, and when it lets an
; earlier controller go: a controller's end runs native code, which must not
; hold the keyboard back. The doubles are those of test_browser_start_states.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

_WHO_AwaitsNothing() {
	World := _BSS_Warmup(), Owner := World.Owner
	AssertEqual(0, Owner.EnvironmentPromise, "before it begins")
	Owner.Begin()
	World.Environment.Failed.Call("gone")
	AssertEqual(0, Owner.EnvironmentPromise, "once its browser was refused")
	for End in ["Stop", "Retire"] {
		World := _BSS_Warmup(), Owner := World.Owner
		Owner.Begin()
		World.Environment.Done.Call("env")
		Owner.%End%()
		if (End == "Stop") {
			AssertTrue(Owner.ControllerPromise == World.Controller, "a stop still waits for the page under way")
			World.Controller.Done.Call(World.Browser)
		}
		AssertEqual(0, Owner.ControllerPromise, "after " . End)
	}
}
Test("browser warm-up: it awaits nothing before nor after (warmup-holdings)", _WHO_AwaitsNothing)

; A former controller that writes down whether it goes in a critical section.
class _WHO_Former {
	__New(Ends) => this.Ends := Ends
	__Delete() => this.Ends.Push(A_IsCritical ? "critical" : "free")
}

_WHO_FormerController() {
	Previous := Critical("Off")
	try {
		Ends := []
		World := _BSS_Warmup(), Owner := World.Owner
		Owner.Begin()
		World.Environment.Done.Call("env")
		Owner.Controller := _WHO_Former(Ends)
		World.Controller.Done.Call(World.Browser)
		AssertEqual("free", ArrayJoin(Ends, ","), "a controller replaced by the one that arrives")
		World := _BSS_Warmup(), Owner := World.Owner
		Owner.Begin()
		World.Environment.Done.Call("env")
		Owner.Stop()
		Owner.Controller := _WHO_Former(Ends)
		World.Browser.DefineProp("Close", { Call: _BSS_Throwing("busy") })
		AssertEqual("busy", _BSS_Refusal(() => World.Controller.Done.Call(World.Browser)))
		AssertEqual("free,free", ArrayJoin(Ends, ","), "and by one that refuses to close")
		AssertTrue(Owner.Controller == World.Browser, "which is kept for a later stop")
	} finally Critical(Previous)
}
Test("browser warm-up: a former controller ends outside the critical section (warmup-holdings)", _WHO_FormerController)
