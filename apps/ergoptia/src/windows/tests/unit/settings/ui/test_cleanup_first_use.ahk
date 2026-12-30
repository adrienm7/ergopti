; tests/unit/settings/ui/test_cleanup_first_use.ahk

; ==============================================================================
; MODULE: Configuration Cleanup First Use Tests
; DESCRIPTION:
; What the unused-settings window holds before it was ever opened, what its page
; gets from its first message and from its refresh button, and what a close
; during the creation of the window leaves.
;
; FEATURES & RATIONALE:
; 1. The session reads a file that does not exist: a real scan, nothing written.
; 2. The window harness is that of test_cleanup_window_open.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Fresh driver =======
; ===============================
; ===============================

; The state a class has when the driver starts, whatever opened before the test.
_CFU_FreshDriver() {
	Saved := [ConfigCleanupSession.Sequence, ConfigCleanupWindow.Current]
	try {
		ConfigCleanupSession.Sequence := 40, ConfigCleanupWindow.Current := "open"
		ConfigCleanupSession.__Init()
		ConfigCleanupWindow.__Init()
		AssertEqual("1", ConfigCleanupSession("cfu.toml").Token, "the first window of a run is the first session")
		AssertEqual(0, ConfigCleanupWindow.Current, "no window is open yet")
	} finally ConfigCleanupSession.Sequence := Saved[1], ConfigCleanupWindow.Current := Saved[2]
}
Test("cleanup first use: a driver that starts has no window and no session", _CFU_FreshDriver)





; ================================
; ================================
; ======= 2/ Page messages =======
; ================================
; ================================

_CFU_Absent() => A_Temp . "\ergopti_cfu_absent_" . A_ScriptHwnd . "_" . A_TickCount . ".toml"

; "reason_key" exists only once a scan was published.
_CFU_FirstReady() {
	Session := ConfigCleanupSession(_CFU_Absent())
	AssertEqual(0, Session.Scan, "nothing is scanned before the page asks")
	State := Session.Handle("ready")
	AssertTrue(IsObject(State), "the page is answered")
	AssertTrue(State.Has("reason_key") && Session.Scan is Map, "from a scan of the file")
	AssertEqual("empty", State["status"])
}
Test("cleanup first use: the page's first message scans the file", _CFU_FirstReady)

_CFU_Refresh() {
	Session := ConfigCleanupSession(_CFU_Absent())
	Session.State["status"] := "changed"
	State := Session.Handle(Map("action", "refresh", "session", Session.Token))
	AssertTrue(State == Session.State, "the page gets the new state")
	AssertEqual("empty", State["status"], "read again from the file")
	AssertTrue(Session.Scan is Map)
}
Test("cleanup first use: the refresh button scans again and answers", _CFU_Refresh)





; =====================================
; =====================================
; ======= 3/ Closed while built =======
; =====================================
; =====================================

; The user closes the window while Windows still creates its browser: the window
; disappears at once and is destroyed when the creation returns.
_CFU_ClosedWhileBuilt() {
	Seen := []
	Build(Self) {
		_CWO_Built(Self), Window := Self.Gui
		Self.Close()
		Seen.Push(Window, Window.Hidden, Window.Destroyed, ConfigCleanupWindow.Open("second.toml"))
		return true
	}
	_CWO_With("_BuildOwned", Build, Check)
	Check(World) {
		AssertEqual(false, ConfigCleanupWindow.Open("cfu.toml"))
		AssertEqual(1, Seen[2], "hidden at once")
		AssertEqual(0, Seen[3], "but not destroyed under its creation")
		AssertEqual(false, Seen[4], "and not replaced meanwhile")
		AssertEqual(1, Seen[1].Destroyed)
		AssertEqual(0, ConfigCleanupWindow.Current, "the next request opens a new one")
		AssertEqual(0, World.notices.Length)
	}
}
Test("cleanup first use: a window closed while it is created goes once it can", _CFU_ClosedWhileBuilt)
