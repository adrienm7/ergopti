; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_chord_changes_while_waiting.ahk

; ==============================================================================
; MODULE: Key Chord Changes While Waiting
; DESCRIPTION:
; What happens to the keys already struck when the chords change, or the driver
; pauses, while a first key waits for its partner. Removing the last chord left
; no policy to choose with: the second key raised an error and was lost
; (chord-removed-while-waiting). A letter struck during the wait is always sent
; after the first key, unless a pause lands in between: a paused driver sends
; nothing, and nothing from before a pause may type after it.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with « Caps Lock and Tab » as the only chord; Sends is what goes out.
_KCWC_World(Body) {
	KCX_World(_KCWC_WorldBody.Bind(Body))
}
_KCWC_WorldBody(Body) {
	global _TH_SyntheticEpoch
	Held := Map(), Sends := [], Epoch := _TH_SyntheticEpoch
	Ports := Map("tick", () => 1000, "is_held", (Id) => Held.Has(Id), "send", (Keys) => Sends.Push(Keys),
		"run_action", (First, Second, Action) => Sends.Push("runs " . Action), "arm_poll", (On) => 0, "arm_drain", () => 0)
	_KeyCombinationChordsSwap(_KeyCombinationChordsCandidate(Map("caps_lock_then_tab", "copy"), KeyCombinationChordSettings(100, 0)))
	AssertEqual("wait", KeyCombinationChordHandle("caps_lock", Ports), "prerequisite: Caps Lock waits for its partner")
	Held["caps_lock"] := true
	try Body.Call(Ports, Sends)
	finally _TH_SyntheticEpoch := Epoch
}

_KCWC_LastChordRemoved() {
	_KCWC_World(_KCWC_LastChordRemovedBody)
}
_KCWC_LastChordRemovedBody(Ports, Sends) {
	; The menu's own writer, its file left alone.
	KCX_Watch(Map("ConfigCommitUpdates", (Path, Updates, Context, WriterFn, NotifyFn, PublishFn) => PublishFn.Call(), "MenuFollowLiveChange", 1),
		(*) => SetKeyCombinationChord("caps_lock_then_tab", "none"))
	AssertEqual(1, KeyCombinationChordOwns("tab", Ports), "the wait still takes the next key")
	AssertEqual("queued", KeyCombinationChordHandle("tab", Ports), "which completes no chord any more")
	KeyCombinationChordDrain(Ports)
	AssertEqual("['{Blind}{SC03A down}', '{Blind}{SC00F}']", KCX_Told(Sends), "both keys are sent on, in their order")
	AssertFalse(KeyCombinationChordIsBusy(), "and typing is free")
}
Test("key chord changes: the last chord removed during a wait loses no key (chord-removed-while-waiting)", _KCWC_LastChordRemoved)

_KCWC_LetterFollows() {
	_KCWC_World(_KCWC_LetterFollowsBody)
}
_KCWC_LetterFollowsBody(Ports, Sends) {
	; Struck by the hotkey that swallows it, through the engine's own entry.
	Strike := (Name) => KCX_Watch(Map("_KeyCombinationChordPorts", (*) => Ports),
		(*) => TapHoldRollOtherKey(Name, Map("modifiers", () => 0, "replay", (Keys) => Sends.Push("itself " . Format("{:03X}", Keys[1])))))
	Strike("SC010")
	KeyCombinationChordTick(Ports)
	Strike("SC011")
	KeyCombinationChordDrain(Ports)
	AssertEqual("['{Blind}{SC03A down}', '{Blind}{SC010}', '{Blind}{SC011}']", KCX_Told(Sends), "every letter struck during the wait follows it")
	Strike("SC012")
	AssertEqual("itself 012", Sends[4], "one struck when the wait is over is sent as itself")
	AssertEqual(4, Sends.Length)
}
Test("key chord changes: a letter struck around a wait is never lost", _KCWC_LetterFollows)

_KCWC_PauseSendsNothing() {
	KTX_World(KTX_Scene(), () => _KCWC_World(_KCWC_PauseSendsNothingBody))
}
_KCWC_PauseSendsNothingBody(Ports, Sends) {
	Usual := Ports["is_held"]
	; A pause retires every hold of the driver, as lifecycle.ahk does.
	Ports["is_held"] := (Id) => (Suspend(true), TapHoldReleaseSyntheticKeys(), Usual.Call(Id))
	try KeyCombinationChordInterrupt(0x010, Ports)
	finally Suspend(false)
	Ports["is_held"] := Usual
	KeyCombinationChordDrain(Ports)
	KeyCombinationChordTick(Ports)
	AssertEqual("[]", KCX_Told(Sends), "neither the first key nor the letter types after the pause that cut them")
}
Test("key chord changes: a pause during the wait drops its keys rather than type them later", _KCWC_PauseSendsNothing)
