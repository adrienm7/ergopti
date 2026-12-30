; tests/unit/shortcuts/engine/sequences/test_sequences_pointer_once.ahk

; ==============================================================================
; MODULE: One Pointer Subscription For The Driver's Life
; DESCRIPTION:
; The shortcut sequences hear a click or the wheel through one subscription, taken
; by the first start and kept: starting again asks the dispatcher for nothing.
; ==============================================================================

#Requires AutoHotkey v2.0

_SPO_StartedAgain() {
	_SQRW_With(Map("double-shift", "copy"), Map(), (World) => 0)
	Asked := [], Kept := HookDispatcher.GetOwnPropDesc("Register")
	Register(This, Event, Callback, Name := "") {
		if Callback == _ShortcutSequencesOnPointer
			Asked.Push(Event)
	}
	HookDispatcher.DefineProp("Register", { Call: Register })
	try _ShortcutSequencesWatchPointer()
	finally HookDispatcher.DefineProp("Register", Kept)
	AssertEqual(0, Asked.Length, "a later start subscribes to nothing again")
}
Test("shortcut sequences: the pointer is subscribed to once for the driver's life (sequences-pointer-once)", _SPO_StartedAgain)
