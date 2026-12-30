; tests/unit/shortcuts/engine/sequences/test_sequences_pointer_once.ahk

; ==============================================================================
; MODULE: One Pointer Subscription For The Driver's Life
; DESCRIPTION:
; The shortcut sequences hear a click or the wheel through one subscription, taken
; by the first start and kept: starting again does not make it hear them twice.
; ==============================================================================

#Requires AutoHotkey v2.0

_SPO_HeldTimes(Event) {
	Held := 0
	for Callback in HookDispatcher._subscribers.Get(Event, [])
		Held += Callback == _ShortcutSequencesOnPointer
	return Held
}

_SPO_StartedAgain() {
	_SQRW_With(Map("double-shift", "copy"), Map(), (World) => 0)
	_ShortcutSequencesWatchPointer()
	for Event in [HookDispatcherConst.EVT_MS_LDOWN, HookDispatcherConst.EVT_MS_RDOWN, HookDispatcherConst.EVT_MS_MDOWN,
			HookDispatcherConst.EVT_MS_X1DOWN, HookDispatcherConst.EVT_MS_X2DOWN, HookDispatcherConst.EVT_MS_WUP,
			HookDispatcherConst.EVT_MS_WDN]
		AssertEqual(1, _SPO_HeldTimes(Event), "heard once after a later start: " . Event)
}
Test("shortcut sequences: a later start hears each click once (sequences-pointer-once)", _SPO_StartedAgain)
