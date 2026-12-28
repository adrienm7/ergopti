; tests/unit/core/ui/webview/page_hosting/test_host_early_and_late.ahk

; ==============================================================================
; MODULE: Page Host Early And Late Tests
; DESCRIPTION:
; A page window asked for something before it is built or after it is over, a
; mapping that names only half of itself, and a browser start that another one
; overtook, with the time each start says it took.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\page_host_double.ahk





; =====================================
; =====================================
; ======= 1/ The shared browser =======
; =====================================
; =====================================

; The first start fails, a second one begins from inside its last step, then that step
; is refused: the second start keeps the profile folder.
_HEL_OvertakenBoot(Folder) {
	Overtaken := _BSS_Promise(), Current := _BSS_Promise()
	Current.Failure := Error("too slow")
	Hook(This, Done, Failed) {
		Failed.Call("gone")
		AssertEqual("too slow", _BSS_Refusal(() => WebView_SharedEnvironment("loader", (*) => Current)))
		throw Error("hook refused")
	}
	Overtaken.DefineProp("onSettled", { Call: Hook })
	AssertEqual("hook refused", _BSS_Refusal(() => WebView_SharedEnvironment("loader", (*) => Overtaken)))
	Boots := 0
	AssertEqual("WebView shared environment is still initializing",
		_BSS_Refusal(() => WebView_SharedEnvironment("loader", (*) => (Boots += 1, _BSS_Promise()))))
	AssertEqual(0, Boots, "no third browser on the same folder")
	Current.Done.Call("browser")
	AssertEqual("browser", WebView_SharedEnvironment("loader"), "the start that was kept serves the next page")
}
Test("shared browser: a refused start leaves the one that overtook it alone (host-early-and-late)",
	(*) => _BSS_Environment(_HEL_OvertakenBoot))

_HEL_BootTimes(Folder) {
	Started := A_TickCount
	Told(Line, Pattern) {
		AssertTrue(RegExMatch(Line, Pattern, &Took) > 0, Line)
		AssertTrue(Took[1] <= A_TickCount - Started, "no longer than the test itself: " . Took[1])
	}
	Slow := _BSS_Promise()
	Slow.Failure := Error("too slow")
	Lines := _BSS_Lines(() => _BSS_Refusal(() => WebView_SharedEnvironment("loader", (*) => Slow)))
	Told(_BSS_Find(Lines, "environment boot failed"), "failed after (\d+) ms")
	Slow.Failed.Call("gone")
	Ready := _BSS_Promise()
	Ready.Value := "browser"
	Lines := _BSS_Lines(() => WebView_SharedEnvironment("loader", (*) => Ready))
	Told(_BSS_Find(Lines, "environment booted"), "booted in (\d+) ms")
}
Test("shared browser: a start tells how long it took (host-early-and-late)", (*) => _BSS_Environment(_HEL_BootTimes))





; ================================
; ================================
; ======= 2/ One page host =======
; ================================
; ================================

; A close asked while the browser is looked for finds no window to hide yet.
_HEL_ClosedBeforeItsWindow(Host) {
	Host.DefineProp("_RuntimeAvailable", { Call: (This, Loader) => (This.Close(), true) })
	AssertFalse(Host._Build())
	AssertTrue(Host.ResetDone, "it is over")
	AssertEqual("", Host.Has("create"), "and asked for no page")
	AssertEqual(0, Host.Gui)
}
Test("page host: closing before the window exists ends the opening (host-early-and-late)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HEL_ClosedBeforeItsWindow))

_HEL_HalfMappings(Host) {
	Defaulted := Map("host", "half.test")
	Defaulted.Default := "C:\elsewhere"
	Host.Opts := Map("ExtraVhosts", [Defaulted, Map("host", "whole.test", "path", "C:\folder")])
	AssertTrue(Host._Build())
	AssertEqual("", Host.Has("map half.test"), "a mapping without its folder shares no folder")
	AssertEqual("map whole.test=C:\folder/1", Host.Has("map whole.test"))
}
Test("page host: only a mapping that names its folder shares one (host-early-and-late)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HEL_HalfMappings))

_HEL_BareHost() {
	Bare := WebViewHost()
	AssertEqual("ergopti.", Bare._VhostName(), "a host without an app names none")
	WasSuspended := A_IsSuspended
	try {
		Suspend(true)
		Bare.Eval("early();")
		AssertEqual(0, Bare.Queue.Length, "without options the pause holds it back")
	} finally Suspend(WasSuspended)
	Bare.Eval("early();")
	AssertEqual("early();", ArrayJoin(Bare.Queue, ","), "its scripts wait for its page")
	Bare.Ready := true
	Bare.Close()
	AssertFalse(Bare.Ready, "a closed window takes no script at once")
	Bare._FireOnReady()
	AssertFalse(Bare.ReadyFired, "once over it is never ready")
}
Test("page host: a host not built yet waits, and one that is over stays so (host-early-and-late)", _HEL_BareHost)

_HEL_ScriptAlone(Host) {
	AssertTrue(Host._Build())
	Host._RunScript("alone();")
	AssertEqual("alone();", ArrayJoin(Host.WebView.Scripts, ","), "a script needs nobody waiting for its answer")
}
Test("page host: a script runs without anyone to answer (host-early-and-late)",
	(*) => _HBCT_With(_HBCT_Entry(), Map(), _HEL_ScriptAlone))
