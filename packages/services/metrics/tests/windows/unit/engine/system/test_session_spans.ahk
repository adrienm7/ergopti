; tests/unit/metrics/engine/system/test_session_spans.ahk

; ==============================================================================
; MODULE: Typing Session Span Tests
; DESCRIPTION:
; When a typing session and a pause in it begin and end, on both sides of each
; limit, and how long each is said to be: every start has one end, silence is no
; typing time, and what could not be written is written later with the same length.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/journal_home.ahk

; Runs Body over a user who has not typed yet; Log records and answers.
_KSS_Run(Body, Home) {
	global _Stub_AppendLogRows, _Stub_AppendLogAccept, _Stub_AppendLogHook
	SavedStub := [_Stub_AppendLogRows, _Stub_AppendLogAccept, _Stub_AppendLogHook], Saved := []
	for Owner in [KLWatch, KLHook]
		for Name in Owner.OwnProps()
			if Owner.GetOwnPropDesc(Name).HasOwnProp("Value") && Name != "Prototype" && Name != "__Init"
				Saved.Push([Owner, Name, Owner.%Name%])
	try {
		for Name, Value in Map("system_events", false, "is_session_active", false, "session_started_at", 0,
			"last_authorized_tick", 0, "privacy_interrupted", false, "privacy_started_at", 0, "session_close", false,
			"session_close_draining", false, "is_idle", false, "idle_started_at", 0, "idle_close", false)
			KLWatch.%Name% := Value
		KLHook.last_tick := 0
		_Stub_AppendLogRows := [], _Stub_AppendLogAccept := true, _Stub_AppendLogHook := 0
		Body.Call()
	} finally {
		for Entry in Saved
			Entry[1].%Entry[2]% := Entry[3]
		_Stub_AppendLogRows := SavedStub[1], _Stub_AppendLogAccept := SavedStub[2], _Stub_AppendLogHook := SavedStub[3]
	}
}

; What was written since the last call, as "kind duration, …".
_KSS_Wrote() {
	global _Stub_AppendLogRows
	Text := ""
	for Row in _Stub_AppendLogRows
		Text .= (A_Index > 1 ? ", " : "") . Row["type"] . (Row.Has("duration_ms") ? " " . Row["duration_ms"] : "")
	_Stub_AppendLogRows := []
	return Text
}

_KSS_Key(At) {
	Result := KL_Watchers_OnKeystroke(0, At)
	KLHook.last_tick := At
	return Result
}

_KSS_Sessions() {
	Limit := KLWatchConst.SESSION_TIMEOUT_MS
	AssertTrue(_KSS_Key(1000))
	AssertEqual("session_start", _KSS_Wrote())
	AssertTrue(KLWatch.is_session_active)
	AssertEqual(1000, KLWatch.session_started_at)
	AssertTrue(_KSS_Key(5000))
	AssertTrue(_KSS_Key(5000 + Limit))
	AssertEqual("", _KSS_Wrote(), "a silence of the limit is the same session")
	AssertEqual(5000 + Limit, KLWatch.last_authorized_tick)
	Next := 5000 + Limit + Limit + 1
	AssertTrue(_KSS_Key(Next))
	AssertEqual("session_end " . (4000 + Limit) . ", session_start", _KSS_Wrote(), "it ended at its last key")
	AssertEqual(Next, KLWatch.session_started_at)
	AssertTrue(_KSS_Key(Next + 10))
	AssertEqual("", _KSS_Wrote())
}
Test("Session spans: a long silence ends a session at its last key (session-spans)",
	JournalHome_Run.Bind(_KSS_Run.Bind(_KSS_Sessions)))

_KSS_Idle() {
	Micro := KLWatchConst.MICRO_IDLE_TIMEOUT_MS, Limit := KLWatchConst.SESSION_TIMEOUT_MS
	KL_Watchers_IdleTick(9000)
	AssertEqual("", _KSS_Wrote(), "nobody typed yet")
	_KSS_Key(1000), _KSS_Wrote()
	KL_Watchers_IdleTick(1000 + Micro)
	AssertEqual("", _KSS_Wrote())
	KL_Watchers_IdleTick(1000 + Micro + 1)
	AssertEqual("idle_start", _KSS_Wrote())
	AssertTrue(KLWatch.is_idle)
	AssertEqual(1000 + Micro, KLWatch.idle_started_at, "the pause began when the silence became one")
	KL_Watchers_IdleTick(1000 + Micro + 5000)
	AssertEqual("", _KSS_Wrote(), "one pause, one start")
	AssertTrue(_KSS_Key(1000 + Micro + 7000))
	AssertEqual("idle_end 7000", _KSS_Wrote())
	AssertFalse(KLWatch.is_idle)
	Last := 1000 + Micro + 7000
	KL_Watchers_IdleTick(Last + Micro + 1)
	_KSS_Wrote()
	KL_Watchers_IdleTick(Last + Limit)
	AssertEqual("", _KSS_Wrote())
	AssertTrue(KL_Watchers_IdleTick(Last + Limit + 1))
	AssertEqual("idle_end " . (Limit + 1 - Micro) . ", session_end " . (Last - 1000), _KSS_Wrote())
	AssertFalse(KLWatch.is_session_active || KLWatch.is_idle)
	KL_Watchers_IdleTick(Last + Limit + 9000)
	AssertEqual("", _KSS_Wrote(), "an ended session does not end again")
}
Test("Session spans: a pause begins and ends once in a session (session-spans)",
	JournalHome_Run.Bind(_KSS_Run.Bind(_KSS_Idle)))

_KSS_NotWatched() {
	_KSS_Key(1000), _KSS_Wrote()
	Late := 1000 + KLWatchConst.MICRO_IDLE_TIMEOUT_MS + 5
	Keystats.initialized := false
	KL_Watchers_IdleTick(Late)
	AssertFalse(KL_Watchers_OnKeystroke(0, Late))
	Keystats.initialized := true
	KLWatch.session_close_draining := true
	AssertFalse(KL_Watchers_IdleTick(Late))
	AssertFalse(KL_Watchers_OnKeystroke(0, Late))
	AssertFalse(KL_Watchers_OnPointer(0, Late))
	KLWatch.session_close_draining := false
	KLWatch.privacy_interrupted := true
	KL_Watchers_IdleTick(Late)
	AssertFalse(KL_Watchers_OnPointer(0, Late))
	KLWatch.privacy_interrupted := false
	AssertFalse(KL_Watchers_OnKeystroke(0, Late, () => false), "an owner that is gone")
	AssertFalse(KL_Watchers_OnPointer(0, Late, () => false))
	AssertEqual("", _KSS_Wrote())
	AssertEqual(1000, KLWatch.last_authorized_tick)
}
Test("Session spans: nothing is written while nobody may watch (session-spans)",
	JournalHome_Run.Bind(_KSS_Run.Bind(_KSS_NotWatched)))

_KSS_Pointer() {
	Micro := KLWatchConst.MICRO_IDLE_TIMEOUT_MS, Limit := KLWatchConst.SESSION_TIMEOUT_MS
	AssertFalse(KL_Watchers_OnPointer(0, 500), "a click starts no typing session")
	_KSS_Key(1000), _KSS_Wrote()
	AssertTrue(KL_Watchers_OnPointer(0, 900), "a click older than the last key")
	AssertEqual(1000, KLWatch.last_authorized_tick)
	KL_Watchers_IdleTick(1000 + Micro + 1), _KSS_Wrote()
	AssertTrue(KL_Watchers_OnPointer(0, 1000 + Micro + 500))
	AssertEqual("idle_end 500", _KSS_Wrote(), "a click ends a pause")
	Last := 1000 + Micro + 500
	AssertEqual(Last, KLWatch.last_authorized_tick)
	AssertTrue(KL_Watchers_OnPointer(0, Last + Limit))
	AssertEqual("", _KSS_Wrote())
	AssertTrue(KL_Watchers_OnPointer(0, Last + Limit + Limit + 1))
	AssertEqual("session_end " . (Last + Limit - 1000), _KSS_Wrote())
	AssertFalse(KLWatch.is_session_active)
}
Test("Session spans: a click keeps a session alive and starts none (session-spans)",
	JournalHome_Run.Bind(_KSS_Run.Bind(_KSS_Pointer)))

_KSS_Refused() {
	global _Stub_AppendLogAccept
	Micro := KLWatchConst.MICRO_IDLE_TIMEOUT_MS
	_Stub_AppendLogAccept := false
	AssertFalse(_KSS_Key(1000))
	AssertFalse(KLWatch.is_session_active, "a start that was not written is none")
	_Stub_AppendLogAccept := true
	_KSS_Key(2000), KL_Watchers_IdleTick(2000 + Micro + 1), _KSS_Wrote()
	_Stub_AppendLogAccept := false
	AssertFalse(_KSS_Key(2000 + Micro + 300))
	AssertTrue(KLWatch.is_idle)
	_Stub_AppendLogAccept := true
	AssertTrue(_KSS_Key(2000 + Micro + 900))
	AssertEqual("idle_end 300", _KSS_Wrote(), "the pause ended with the first key")
	_Stub_AppendLogAccept := false
	AssertFalse(KL_Watchers_CloseOnStop(2000 + Micro + 5000))
	AssertTrue(IsObject(KLWatch.session_close) && KLWatch.is_session_active)
	AssertFalse(KL_Watchers_OnPointer(0, 2000 + Micro + 5500))
	_Stub_AppendLogAccept := true
	AssertTrue(KL_Watchers_CloseOnStop(2000 + Micro + 9000))
	AssertEqual("session_end " . (Micro + 900), _KSS_Wrote())
	AssertFalse(IsObject(KLWatch.session_close))
	AssertTrue(KL_Watchers_CloseOnStop(1), "nothing open: nothing to close")
	AssertEqual("", _KSS_Wrote())
}
Test("Session spans: an end that was refused is written later with its length (session-spans)",
	JournalHome_Run.Bind(_KSS_Run.Bind(_KSS_Refused)))

_KSS_Private() {
	_KSS_Key(1000), _KSS_Key(4000), _KSS_Wrote()
	Previous := Critical(37)
	try {
		AssertTrue(KL_Watchers_OnPrivateKeystroke(5000))
		AssertEqual(37, A_IsCritical)
	} finally Critical(Previous)
	AssertTrue(KL_Watchers_OnPrivateKeystroke(6000))
	AssertEqual(5000, KLWatch.privacy_started_at, "the first private key is the boundary")
	AssertFalse(KL_Watchers_OnPrivateKeystroke(7000, () => false))
	AssertTrue(_KSS_Key(9000))
	AssertEqual("session_end 4000, session_start", _KSS_Wrote())
	AssertFalse(KLWatch.privacy_interrupted)
	AssertEqual(0, KLWatch.privacy_started_at)
	AssertEqual(9000, KLWatch.session_started_at)
	KL_Watchers_OnPrivateKeystroke(9500)
	AssertTrue(KL_Watchers_CloseOnStop(20000))
	AssertEqual("session_end 500", _KSS_Wrote(), "private typing is no session time")
}
Test("Session spans: private typing cuts the session around it (session-spans)",
	JournalHome_Run.Bind(_KSS_Run.Bind(_KSS_Private)))

; The label of a key with these ones held.
_KSS_Label(Vk, Held*) {
	Down := Map()
	for Name in Held
		Down[Name] := true
	return KL_Watchers_DetectShortcut(Vk, 0x2F, (Name) => Down.Has(Name))
}

_KSS_Labels() {
	AssertEqual("", _KSS_Label(0x56), "a letter alone")
	AssertEqual("", _KSS_Label(0x56, "LShift"), "a capital")
	for Name in ["LControl", "RControl"]
		AssertEqual("Ctrl+V", _KSS_Label(0x56, Name))
	for Name in ["LWin", "RWin"]
		AssertEqual("Win+V", _KSS_Label(0x56, Name))
	AssertEqual("Alt+V", _KSS_Label(0x56, "LAlt"))
	for Name in ["LShift", "RShift"]
		AssertEqual("Ctrl+Shift+V", _KSS_Label(0x56, "LControl", Name))
	AssertEqual("Ctrl+Alt+Win+Shift+V", _KSS_Label(0x56, "LControl", "LAlt", "LWin", "LShift"))
	AssertEqual("Ctrl+Enter", _KSS_Label(0x0D, "LControl"))
	AssertEqual("Ctrl+VKE8", _KSS_Label(0xE8, "LControl"), "a key without a name")
	for Vk in KLHOOK_MODIFIER_VKS
		AssertEqual("", _KSS_Label(Vk, "LControl"), "a modifier is no shortcut")
	AssertEqual("", _KSS_Label(KLHOOK_VK_PACKET, "LControl"), "typed text is none")
	AssertEqual("", KL_Watchers_DetectShortcut(0x56, KS_AltGrScanCode(), (*) => true))
}
Test("Session spans: a shortcut is named by the keys held with it (session-spans)", _KSS_Labels)

; Windows adds a Ctrl to AltGr where the layout has one: a character, not a shortcut.
_KSS_AltGrLabels() {
	global TapHold
	Hold := TapHold, TapHold := Map("keys", Map(), "layers", Map())
	Family := _TestSetAltGrFamily(false, true)
	try {
		AssertEqual("", _KSS_Label(0x56, "LControl", KS_AltGrKeyName()), "AltGr types a character")
		AssertEqual("Ctrl+Alt+V", _KSS_Label(0x56, "LControl", "LAlt", KS_AltGrKeyName()), "the left Alt makes it a shortcut")
	} finally _TestRestoreAltGrFamily(Family)
	Family := _TestSetAltGrFamily(false, false)
	try AssertEqual("Alt+V", _KSS_Label(0x56, KS_AltGrKeyName()), "a right Alt that is only an Alt")
	finally {
		_TestRestoreAltGrFamily(Family)
		TapHold := Hold
	}
}
Test("Session spans: AltGr is no shortcut where it types (session-spans)", _KSS_AltGrLabels)

_KSS_Messages() {
	Seen := []
	KLWatch.system_events := {Observe: (This, Action) => (Seen.Push(Action), true), Intervals: {Kind: ""}, LastFailure: "",
		Pause: (*) => 0}
	Say := () => _KSS_Join(Seen)
	KL_Watchers_OnSessionChange(KLWatchConst.WTS_SESSION_LOCK, 0, 0, 0)
	KL_Watchers_OnSessionChange(KLWatchConst.WTS_SESSION_UNLOCK, 0, 0, 0)
	KL_Watchers_OnSessionChange(1, 0, 0, 0)
	AssertEqual("lock unlock", Say.Call())
	KL_Watchers_OnPowerBroadcast(KLWatchConst.PBT_APMSUSPEND, 0, 0, 0)
	KL_Watchers_OnPowerBroadcast(KLWatchConst.PBT_APMRESUMESUSPEND, 0, 0, 0)
	KL_Watchers_OnPowerBroadcast(KLWatchConst.PBT_APMRESUMEAUTOMATIC, 0, 0, 0)
	KL_Watchers_OnPowerBroadcast(1, 0, 0, 0)
	AssertEqual("sleep wake wake", Say.Call())
	KL_Watchers_OnPowerBroadcast(KLWatchConst.PBT_APMRESUMESUSPEND, 0, 0, 0)
	AssertEqual("wake", Say.Call(), "a computer its user wakes")
	KL_Watchers_OnPowerBroadcast(1, 0, 0, 0)
	AssertEqual("", Say.Call(), "another message about the power is no waking")
}
_KSS_Join(Seen) {
	Text := ""
	for Item in Seen
		Text .= (A_Index > 1 ? " " : "") . Item
	Seen.Length := 0
	return Text
}
Test("Session spans: the system's lock and sleep messages are read (session-spans)",
	JournalHome_Run.Bind(_KSS_Run.Bind(_KSS_Messages)))
