; tests/unit/platform/focus/test_secure_field_detector_cache.ahk

; ==============================================================================
; MODULE: Secure-Field Verdict Cache and Native Classification
; DESCRIPTION:
; What the password detector answers: which cached verdict it reuses, what a
; focus change forgets, what it does with an unreadable field, and how it reads
; a native edit control. A wrong answer sends a password to the AI or the
; metrics, so every refusal is checked on its own.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Shared fences =======
; ================================
; ================================

; Runs Body with every detector global put back afterwards, on a fresh cache.
_SFDM_WithState(Body) {
	global SFD_FIELD_CACHE, SFD_PASSWORD_LATCH, SFD_VERDICT_LISTENER, SFD_FIELD_WATCH
	global SFD_SECURE_APPS, SFD_SECURE_APP_ROOT, SFD_UIA_HOSTILE_CACHE, SFD_UIA_IDLE_REQUIRED_MS
	global SFD_UIA_REQUEST_FN, SFD_UIA_START_FN, SFD_UIA_CONTEXT_MATCH_FN
	Saved := { Cache: SFD_FIELD_CACHE, Latch: SFD_PASSWORD_LATCH, Listener: SFD_VERDICT_LISTENER,
		Watch: SFD_FIELD_WATCH, Apps: SFD_SECURE_APPS, Root: SFD_SECURE_APP_ROOT,
		Hostile: SFD_UIA_HOSTILE_CACHE, Idle: SFD_UIA_IDLE_REQUIRED_MS, Request: SFD_UIA_REQUEST_FN,
		Start: SFD_UIA_START_FN, Match: SFD_UIA_CONTEXT_MATCH_FN }
	SFD_FIELD_CACHE := Map("hwnd", 0, "secure", true, "at", 0, "element_id", "",
		"focus_generation", 7, "verdict_generation", 0, "current_element_id", "",
		"focus_hook", 0, "focus_callback", 0, "focus_tracking_active", false,
		"pending_hwnd", 0, "pending_generation", 0)
	SFD_PASSWORD_LATCH := 0
	SFD_VERDICT_LISTENER := 0
	SFD_FIELD_WATCH := 0
	SFD_SECURE_APP_ROOT := Map("hwnd", 0, "pid", 0, "secure", true)
	SFD_UIA_HOSTILE_CACHE := Map()
	SFD_UIA_REQUEST_FN := 0
	SFD_UIA_START_FN := 0
	SFD_UIA_CONTEXT_MATCH_FN := 0
	try Body.Call()
	finally {
		SFD_FIELD_CACHE := Saved.Cache, SFD_PASSWORD_LATCH := Saved.Latch
		SFD_VERDICT_LISTENER := Saved.Listener, SFD_FIELD_WATCH := Saved.Watch
		SFD_SECURE_APPS := Saved.Apps, SFD_SECURE_APP_ROOT := Saved.Root
		SFD_UIA_HOSTILE_CACHE := Saved.Hostile, SFD_UIA_IDLE_REQUIRED_MS := Saved.Idle
		SFD_UIA_REQUEST_FN := Saved.Request, SFD_UIA_START_FN := Saved.Start
		SFD_UIA_CONTEXT_MATCH_FN := Saved.Match
	}
}

; Runs Body with each [function, replacement] pair installed, then removes them.
_SFDM_Stubbed(Stubs, Body) {
	Installed := []
	try {
		for _, Pair in Stubs {
			Pair[1].DefineProp("Call", { Call: Pair[2] })
			Installed.Push(Pair[1])
		}
		Body.Call()
	} finally {
		for _, Fn in Installed
			Fn.DeleteProp("Call")
	}
}





; =================================
; =================================
; ======= 2/ Cached verdict =======
; =================================
; =================================

; One negative verdict read by UIA for control 81 in generation 7, as tracked.
_SFDM_PublicVerdict(Element := "uia:81") {
	global SFD_FIELD_CACHE
	SFD_FIELD_CACHE["focus_tracking_active"] := true
	SFD_CommitFieldVerdict(81, false, 7, Element)
}

_SFDM_Lookup(Hwnd, Generation, Element, Expected, ExpectedSecure, Message, Native := true) {
	Secure := !ExpectedSecure
	AssertEqual(Expected, SFD_TryGetCachedVerdict(Hwnd, Generation, Element, &Secure, , Native), Message)
	AssertEqual(ExpectedSecure, Secure, Message)
}

_SFDM_NegativeVerdictNeedsExactField() {
	global SFD_FIELD_CACHE
	_SFDM_PublicVerdict()
	_SFDM_Lookup(81, 7, "uia:81", true, false, "the exact field is served from the cache")
	_SFDM_Lookup(82, 7, "uia:81", false, true, "another control is unknown")
	_SFDM_Lookup(81, 8, "uia:81", false, true, "another focus generation is unknown")
	_SFDM_Lookup(81, 7, "", false, true, "an unidentified field is unknown")
	_SFDM_Lookup(81, 7, "uia:other", false, true, "another field of the same control is unknown")
	SFD_FIELD_CACHE["focus_tracking_active"] := false
	_SFDM_Lookup(81, 7, "uia:81", false, true, "without focus tracking nothing can invalidate it")
}
Test("secure field cache: a public verdict answers only its exact tracked field (secure-field-exact-cache)",
	_SFDM_WithState.Bind(_SFDM_NegativeVerdictNeedsExactField))

_SFDM_NativeReceiptIsNotReused() {
	_SFDM_PublicVerdict("hwnd:81")
	_SFDM_Lookup(81, 7, "hwnd:81", true, false, "a native receipt answers a plain lookup")
	_SFDM_Lookup(81, 7, "hwnd:81", false, true,
		"after an inconclusive native read an earlier style receipt is dead", false)
}
Test("secure field cache: an inconclusive read refuses the earlier native receipt (secure-field-exact-cache)",
	_SFDM_WithState.Bind(_SFDM_NativeReceiptIsNotReused))

_SFDM_PositiveVerdictAndExpiry() {
	global SFD_FIELD_CACHE, SFD_FIELD_CACHE_TTL_MS
	SFD_CommitFieldVerdict(81, true, 3, "uia:81")
	_SFDM_Lookup(81, 9, "", true, true, "a password verdict stays secure for its control")
	Secure := false
	Late := SFD_FIELD_CACHE["at"] + SFD_FIELD_CACHE_TTL_MS + 1
	AssertFalse(SFD_TryGetCachedVerdict(81, 3, "uia:81", &Secure, Late), "an expired verdict is not served")
	AssertTrue(Secure, "and leaves the field secure")
}
Test("secure field cache: a password verdict is reused until it expires (secure-field-exact-cache)",
	_SFDM_WithState.Bind(_SFDM_PositiveVerdictAndExpiry))

_SFDM_InvalidationForgetsAndTells() {
	global SFD_FIELD_CACHE, SFD_VERDICT_LISTENER
	_SFDM_PublicVerdict()
	Told := []
	SFD_VERDICT_LISTENER := (State) => Told.Push(State)
	Before := SFD_FocusSnapshot()
	AssertEqual("uia:81", Before.ElementId)
	Generation := SFD_InvalidateFocus()
	After := SFD_FocusSnapshot()
	AssertEqual(Generation, After.Generation)
	AssertTrue(Generation > Before.Generation, "a focus change opens a new generation")
	AssertEqual("", After.ElementId, "the new field is unidentified")
	_SFDM_Lookup(81, 7, "uia:81", false, true, "the old verdict is forgotten")
	_SFDM_Lookup(81, Generation, "uia:81", false, true, "even for the new generation")
	AssertEqual(1, Told.Length)
	AssertEqual("changed", Told[1])
}
Test("secure field cache: a focus change forgets the verdict and tells the listener (secure-field-exact-cache)",
	_SFDM_WithState.Bind(_SFDM_InvalidationForgetsAndTells))

_SFDM_ListenerIsToldOnce() {
	Told := []
	Listener := (State) => Told.Push(State)
	SFD_SetVerdictListener(Listener)
	Message := ""
	try SFD_SetVerdictListener(Listener)
	catch Error as Err
		Message := Err.Message
	Assert(InStr(Message, "listener"), "a second listener is refused by name: " . Message)
	SFD_CommitFieldVerdict(81, true, 7, "uia:81")
	SFD_CommitFieldVerdict(81, false, 7, "uia:81")
	SFD_CommitFieldVerdict(81, false, 7, "")
	SFD_CommitFieldVerdict(81, false, 6, "uia:81")
	AssertEqual(2, Told.Length, "an unread or stale verdict is news to nobody")
	AssertEqual("secure", Told[1])
	AssertEqual("public", Told[2])
}
Test("secure field: one listener hears each field read, never an unread or stale one (secure-field-listener)",
	_SFDM_WithState.Bind(_SFDM_ListenerIsToldOnce))





; ========================================
; ========================================
; ======= 3/ Native classification =======
; ========================================
; ========================================

_SFDM_NativeControls() {
	Window := Gui("+AlwaysOnTop", "Secure field probe")
	try {
		Plain := Window.AddEdit("w200")
		Secret := Window.AddEdit("w200 +Password")
		Label := Window.AddText("w200", "label")
		Window.Show("NA w240 h120")
		Conclusive := false
		AssertFalse(SFD_DetectNative(Plain.Hwnd, &Conclusive), "a plain edit is not a password field")
		AssertTrue(Conclusive, "and this is read, not guessed")
		Conclusive := false
		AssertTrue(SFD_DetectNative(Secret.Hwnd, &Conclusive), "an ES_PASSWORD edit is one")
		AssertTrue(Conclusive)
		Conclusive := true
		AssertFalse(SFD_DetectNative(Label.Hwnd, &Conclusive), "a static control is no password edit")
		AssertFalse(Conclusive, "but it is not proven public either: another provider must answer")
		Conclusive := true
		AssertFalse(SFD_DetectNative(0x7FFFFFF0, &Conclusive), "a dead handle")
		AssertFalse(Conclusive, "is inconclusive")
		AssertEqual(ProcessGetName(DllCall("GetCurrentProcessId", "UInt")),
			SFD_ProcessNameOf(Window.Hwnd), "the window names its own process")
	} finally {
		Window.Destroy()
	}
	AssertEqual("", SFD_ProcessNameOf(0x7FFFFFF0), "a vanished window has no process")
}
Test("secure field: the native read is conclusive for edit controls only (secure-field-native)",
	_SFDM_NativeControls)

_SFDM_InvalidHandleIsSecure() {
	Scheduled := []
	Stubs := [[SFD_IsSecureAppWindow, (Self, *) => false],
		[SFD_ScheduleUiaProbe, (Self, Hwnd, *) => Scheduled.Push(Hwnd)]]
	Check() {
		for _, Hwnd in [0, -1, "81"]
			AssertTrue(SFD_IsSecureField(Hwnd), "no usable control reads as secure")
		AssertEqual(0, Scheduled.Length, "and nothing is probed for it")
	}
	_SFDM_Stubbed(Stubs, Check)
}
Test("secure field: an unusable focus handle is secure and never probed (secure-field-native)",
	_SFDM_WithState.Bind(_SFDM_InvalidHandleIsSecure))

_SFDM_DesktopIsUnlocked() {
	AssertFalse(SFD_IsInputDesktopLocked(), "the interactive desktop of the test run is not locked")
}
Test("secure field: the interactive input desktop is not reported locked (secure-field-desktop)",
	_SFDM_DesktopIsUnlocked)





; =====================================
; =====================================
; ======= 4/ Secure application =======
; =====================================
; =====================================

_SFDM_ListIsReadOnce() {
	global SFD_SECURE_APPS
	SFD_SECURE_APPS := 0
	First := SFD_SecureApps()
	AssertTrue(First is Map, "the shared list is read")
	AssertEqual(ObjPtr(First), ObjPtr(SFD_SecureApps()), "and read only once")
	SFD_SECURE_APPS := -1
	AssertEqual(0, SFD_SecureApps(), "a failed read is answered false")
	AssertTrue(SFD_IsSecureApp("anything.exe"), "which makes every application secure")
}
Test("secure field: the password manager list is read once and fails closed (secure-field-apps)",
	_SFDM_WithState.Bind(_SFDM_ListIsReadOnce))

_SFDM_VerdictPerWindow() {
	Window := Gui("+AlwaysOnTop", "Secure app probe")
	Other := Gui("+AlwaysOnTop", "Secure app probe two")
	Named := []
	try {
		Window.Show("NA w200 h80")
		Other.Show("NA w200 h80")
		Check() {
			AssertTrue(SFD_IsSecureAppWindow(Window.Hwnd))
			AssertTrue(SFD_IsSecureAppWindow(Window.Hwnd), "the cached verdict is the same")
			AssertEqual(1, Named.Length, "the process is named once per window")
			AssertTrue(SFD_IsSecureAppWindow(Other.Hwnd))
			AssertEqual(2, Named.Length, "another window is named again")
		}
		_SFDM_Stubbed([[SFD_ProcessNameOf, (Self, Root) => (Named.Push(Root), "KeePass.exe")],
			[SFD_IsSecureApp, (Self, Name) => Name == "KeePass.exe"]], Check)
	} finally {
		Window.Destroy()
		Other.Destroy()
	}
}
Test("secure field: the application verdict is cached per top-level window (secure-field-apps)",
	_SFDM_WithState.Bind(_SFDM_VerdictPerWindow))





; =================================
; =================================
; ======= 5/ Focus tracking =======
; =================================
; =================================

_SFDM_TrackedMeansNoNewHook() {
	global SFD_FIELD_CACHE
	SFD_FIELD_CACHE["focus_tracking_active"] := true
	SFD_FIELD_CACHE["focus_hook"] := 1
	SFD_FIELD_CACHE["focus_callback"] := 1
	AssertTrue(SFD_EnsureFocusTracking(), "an active hook is reused")
}
Test("secure field: active focus tracking is reused (secure-field-tracking)",
	_SFDM_WithState.Bind(_SFDM_TrackedMeansNoNewHook))

_SFDM_RealHookLifecycle() {
	global SFD_FIELD_CACHE, _AHK_DRY_RUN
	DryRun := _AHK_DRY_RUN
	_AHK_DRY_RUN := unset
	try {
		SFD_FIELD_CACHE["current_element_id"] := "uia:stale"
		AssertTrue(SFD_EnsureFocusTracking(), "the focus hook is installed")
		AssertTrue(SFD_FIELD_CACHE["focus_hook"] != 0)
		AssertTrue(SFD_FIELD_CACHE["focus_tracking_active"])
		Snapshot := SFD_FocusSnapshot()
		AssertEqual("", Snapshot.ElementId, "a new hook knows no field yet")
		AssertTrue(Snapshot.Generation > 7, "and retires older verdicts")
		SFD_FIELD_CACHE["current_element_id"] := "uia:field"
		AssertTrue(SFD_Stop(), "the hook is removed")
		AssertEqual(0, SFD_FIELD_CACHE["focus_hook"])
		AssertEqual(0, SFD_FIELD_CACHE["focus_callback"])
		AssertFalse(SFD_FIELD_CACHE["focus_tracking_active"])
		AssertEqual("", SFD_FocusSnapshot().ElementId)
		AssertTrue(SFD_FocusSnapshot().Generation != Snapshot.Generation)
	} finally {
		try SFD_Stop()
		finally _AHK_DRY_RUN := DryRun
	}
}
Test("secure field: the focus hook installs, forgets and uninstalls (secure-field-tracking)",
	_SFDM_WithState.Bind(_SFDM_RealHookLifecycle))

_SFDM_StopWithNothingInstalled() {
	global SFD_FIELD_CACHE
	Before := SFD_FocusSnapshot().Generation
	AssertTrue(SFD_Stop(), "there is nothing to remove")
	AssertEqual(Before, SFD_FocusSnapshot().Generation, "and no verdict is retired for it")
}
Test("secure field: stopping a detector that never started changes nothing (secure-field-tracking)",
	_SFDM_WithState.Bind(_SFDM_StopWithNothingInstalled))

_SFDM_UnhookThatRaises() {
	global SFD_FIELD_CACHE
	; A hook value the unhook call cannot take, so the call itself raises.
	SFD_FIELD_CACHE["focus_tracking_active"] := true
	SFD_FIELD_CACHE["focus_hook"] := "unusable"
	AssertFalse(SFD_Stop(), "a hook that could not be removed is not reported stopped")
	AssertEqual("unusable", SFD_FIELD_CACHE["focus_hook"], "it stays owned for another attempt")
	AssertFalse(SFD_FIELD_CACHE["focus_tracking_active"], "but its verdicts are no longer trusted")
}
Test("secure field: a focus hook that cannot be removed stays owned (secure-field-tracking)",
	_SFDM_WithState.Bind(_SFDM_UnhookThatRaises))

_SFDM_FailedReadIsRemembered() {
	global SFD_SECURE_APPS, _SharedDir
	SavedDir := _SharedDir
	try {
		SFD_SECURE_APPS := 0
		_SharedDir := A_Temp . "\no-such-shared-folder"
		AssertEqual(0, SFD_SecureApps(), "an unreadable list is answered false")
		_SharedDir := SavedDir
		AssertEqual(0, SFD_SecureApps(), "and the failed read is not retried on every focus change")
	} finally _SharedDir := SavedDir
}
Test("secure field: a list that could not be read is not read again (secure-field-apps)",
	_SFDM_WithState.Bind(_SFDM_FailedReadIsRemembered))
