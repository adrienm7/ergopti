; tests/unit/metrics/engine/system/test_watcher_limits.ahk

; ==============================================================================
; MODULE: Watcher Limit Tests
; DESCRIPTION:
; What the watchers read from Windows and when they hold back: the numbers Windows
; really sends for a lock or a waking, the keys that only modify another one, and the
; periodic look that touches nothing while a close or a key is under way.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

; Runs Body over a user who types nothing, with a system owner that keeps what it is told.
_KWL_Run(Body, Home) {
	global _Stub_AppendLogRows, _Stub_AppendLogAccept, _Stub_AppendLogHook
	SavedStub := [_Stub_AppendLogRows, _Stub_AppendLogAccept, _Stub_AppendLogHook], Saved := []
	for Owner in [KLWatch, KLHook]
		for Name in Owner.OwnProps()
			if Owner.GetOwnPropDesc(Name).HasOwnProp("Value") && Name != "Prototype" && Name != "__Init"
				Saved.Push([Owner, Name, Owner.%Name%])
	try {
		for Name, Value in Map("is_session_active", false, "session_started_at", 0, "last_authorized_tick", 0,
			"privacy_interrupted", false, "privacy_started_at", 0, "session_close", false,
			"session_close_draining", false, "is_idle", false, "idle_started_at", 0, "idle_close", false)
			KLWatch.%Name% := Value
		KLHook.last_tick := 0, KLHook.capture_queue := [], KLHook.capture_owner := false
		System := {Seen: [], Drains: 0, Intervals: {Kind: ""}, LastFailure: "",
			Observe: (This, Action) => (This.Seen.Push(Action), true), Drain: (This) => (This.Drains += 1, true)}
		KLWatch.system_events := System
		_Stub_AppendLogRows := [], _Stub_AppendLogAccept := true, _Stub_AppendLogHook := 0
		Body.Call(System)
	} finally {
		for Entry in Saved
			Entry[1].%Entry[2]% := Entry[3]
		_Stub_AppendLogRows := SavedStub[1], _Stub_AppendLogAccept := SavedStub[2], _Stub_AppendLogHook := SavedStub[3]
	}
}

; The numbers are those of the Windows documentation, written here a second time on purpose.
_KWL_NativeCodes(System) {
	for Code, Action in Map(0x7, "lock", 0x8, "unlock") {
		KL_Watchers_OnSessionChange(Code, 0, 0x02B1, 0)
		AssertEqual(1, System.Seen.Length, "session change " . Code)
		AssertEqual(Action, System.Seen.Pop())
	}
	for Code, Action in Map(0x4, "sleep", 0x7, "wake", 0x12, "wake") {
		KL_Watchers_OnPowerBroadcast(Code, 0, 0x0218, 0)
		AssertEqual(1, System.Seen.Length, "power message " . Code)
		AssertEqual(Action, System.Seen.Pop())
	}
}
Test("Watcher limits: the numbers Windows sends are a lock, a sleep and a waking (watcher-limits)",
	JournalHome_Run.Bind(_KWL_Run.Bind(_KWL_NativeCodes)))

_KWL_ModifierKeys() {
	HeldCtrl := (Name) => Name = "LControl"
	for Name, Vk in Map("Shift", 0x10, "Ctrl", 0x11, "Alt", 0x12, "left Shift", 0xA0, "right Shift", 0xA1,
		"left Ctrl", 0xA2, "right Ctrl", 0xA3, "left Alt", 0xA4, "right Alt", 0xA5, "left Win", 0x5B,
		"right Win", 0x5C, "Caps Lock", 0x14, "Num Lock", 0x90)
		AssertEqual("", KL_Watchers_DetectShortcut(Vk, 0x2F, HeldCtrl), Name . " under Ctrl is no shortcut yet")
	AssertEqual("Ctrl+V", KL_Watchers_DetectShortcut(0x56, 0x2F, HeldCtrl), "the letter that follows is one")
}
Test("Watcher limits: a modifier pressed under another one is no shortcut (watcher-limits)", _KWL_ModifierKeys)

_KWL_TickHoldsBack(System) {
	KLWatch.session_close_draining := true
	KL_Watchers_IdleTick(1000)
	AssertEqual(0, System.Drains, "a close is being written")
	KLWatch.session_close_draining := false
	KLHook.capture_queue := [Map()]
	KL_Watchers_IdleTick(1000)
	AssertEqual(0, System.Drains, "a key waits for its turn")
	KLHook.capture_queue := []
	KL_Watchers_IdleTick(1000)
	AssertEqual(1, System.Drains, "nothing is under way: what waited is delivered")
}
Test("Watcher limits: the periodic look waits for a close and for a key under way (watcher-limits)",
	JournalHome_Run.Bind(_KWL_Run.Bind(_KWL_TickHoldsBack)))

; A shutdown called off between the two rows of a close leaves an ordinary close to finish.
_KWL_CancelledShutdown(System) {
	global _Stub_AppendLogRows, _Stub_AppendLogHook
	KLWatch.is_session_active := true, KLWatch.session_started_at := 1000, KLWatch.session_generation := 1
	KLWatch.is_idle := true, KLWatch.idle_started_at := 4000, KLWatch.idle_generation := 1
	Keystats._shutting_down := true
	_Stub_AppendLogHook := (*) => Keystats._shutting_down := false
	AssertTrue(_KL_Watchers_CloseSession(5000, 6000), "both rows are accepted")
	AssertEqual(2, _Stub_AppendLogRows.Length)
	AssertEqual("idle_end", _Stub_AppendLogRows[1]["type"])
	AssertEqual(2000, _Stub_AppendLogRows[1]["duration_ms"])
	AssertEqual("session_end", _Stub_AppendLogRows[2]["type"])
	AssertEqual(4000, _Stub_AppendLogRows[2]["duration_ms"])
	AssertFalse(KLWatch.is_session_active)
}
Test("Watcher limits: a close goes on when the shutdown is called off in its middle (watcher-limits)",
	JournalHome_Run.Bind(_KWL_Run.Bind(_KWL_CancelledShutdown)))

; Plays Interrupt once, just after the next look at a close held under Name: what a key does
; when it comes in between that look and what the periodic check does of it.
_KWL_InterruptLook(Name, Interrupt) {
	Held := {Value: KLWatch.%Name%, Waiting: true}
	Look(This) {
		Seen := Held.Value
		if Held.Waiting && IsObject(Seen) {
			Held.Waiting := false
			Interrupt.Call()
		}
		return Seen
	}
	KLWatch.DefineProp(Name, {Get: Look, Set: (This, Value) => Held.Value := Value})
	return Held
}

_KWL_KeyDuringRetry(Name, System) {
	global _Stub_AppendLogRows, _Stub_AppendLogAccept
	KLWatch.is_session_active := true, KLWatch.session_started_at := 1000, KLWatch.last_authorized_tick := 5000
	KLWatch.is_idle := true, KLWatch.idle_started_at := 40000
	_Stub_AppendLogAccept := false
	if Name = "session_close"
		AssertFalse(_KL_Watchers_CloseSession(5000, 60000), "the close is refused and kept")
	else
		AssertFalse(_KL_Watchers_EndIdle(60000), "the end of the pause is refused and kept")
	_Stub_AppendLogAccept := true
	Held := _KWL_InterruptLook(Name, () => KL_Watchers_OnKeystroke(0, 70000))
	try {
		AssertTrue(KL_Watchers_IdleTick(70001), "nothing is left to write: the look reports no refusal")
		AssertFalse(Held.Waiting, "the key came in during the look")
		AssertFalse(IsObject(Held.Value), "the key wrote what was kept")
	} finally KLWatch.DefineProp(Name, {Value: false})
	Wrote := ""
	for Row in _Stub_AppendLogRows
		Wrote .= Row["type"] . (Row.Has("duration_ms") ? " " . Row["duration_ms"] : "") . ";"
	AssertEqual(Name = "session_close" ? "idle_end 20000;session_end 4000;session_start;" : "idle_end 20000;", Wrote)
	AssertTrue(KLWatch.is_session_active, "the user is typing")
	AssertFalse(KLWatch.session_close_draining)
}
for _KWL_Name in ["session_close", "idle_close"]
	Test("Watcher limits: a key that writes the kept " . _KWL_Name . " first leaves nothing to the look (watcher-limits)",
		JournalHome_Run.Bind(_KWL_Run.Bind(_KWL_KeyDuringRetry.Bind(_KWL_Name))))

; A retained interval of one millisecond is the shortest a default could be mistaken for.
_KWL_CloseWithoutDuration(System) {
	KLWatch.is_session_active := true, KLWatch.session_started_at := 1000, KLWatch.session_generation := 1
	Owner := Map("session_end", 1)
	KLWatch.session_close := Owner, KLWatch.session_close_draining := true
	Authority := KLSessionCloseAuthority(Owner)
	Owner.DefineProp("CloseAuthority", {Value: Authority})
	AssertTrue(_KL_SessionCloseAuthorityReceipt(Authority, "session_end", 1), "the duration it retained")
	AssertFalse(_KL_SessionCloseAuthorityReceipt(Authority, "session_end"), "a close that gives no duration")
	Owner.DeleteProp("CloseAuthority")
}
Test("Watcher limits: a close that gives no duration is refused (watcher-limits)",
	JournalHome_Run.Bind(_KWL_Run.Bind(_KWL_CloseWithoutDuration)))
