; tests/fixtures/keyboard/combinations_alone_body.ahk

; ==============================================================================
; MODULE: Key Combinations Alone
; DESCRIPTION:
; Reads the key combinations alone and tells what they hold before config.toml
; is read, then which timers the chords ask for, over a stand-in of SetTimer,
; and how a pair runs with no tap dance to be told. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
OnError((Err, *) => (FileAppend("failed: " . Err.Message . "`n", A_Args[1], "UTF-8-RAW"), ExitApp(1)))

global Told := ""
SetTimer(Fn, Period) {
	global Told .= Fn.Name . " " . Period . ","
}
TapHoldMarkPressTakenByCombination(First) => 0
TapHoldTrackActivityCancel(Except, Reason) => 0
_TapHoldRollResolve(Decision, KeyId) => 0
TapHoldTapAction(Candidate, KeyId) => ""
_TH_SyntheticKeyList(Key) => [Key]
GestureBindingId(Scope, Slot) => Scope . "__" . Slot
GestureInvokeAction(ActionId, BindingId) => ActionId . " for " . BindingId
CapsWordAutoOffRunAction(ActionId, RunFn) => RunFn.Call()
TapHoldSendWithOwnedKeyUp(Name, SendFn) => Name . " up, " . SendFn.Call()
global TAPHOLD_CANCEL_BY_OTHER_KEY := "", TapHold := 0, _TH_OwnedModifiers := Map("tab", "LAlt")
#Include ..\..\..\keyboard\engine\keys\combinations.ahk

Line(Values*) {
	Text := ""
	for Value in Values {
		if Value is Map || Value is Array {
			Item := ""
			for Name, One in Value
				Item .= (Item == "" ? "" : ",") . (Value is Array ? One : Name . "=" . One)
			Value := "[" . Item . "]"
		}
		Text .= (A_Index > 1 ? " " : "") . (Value == "" ? "''" : Value)
	}
	return Text
}
Say(Label, Text) => FileAppend(Label . ": " . Text . "`n", A_Args[1], "UTF-8-RAW")
Say("slots", Line(KeyCombinationTaps, KeyCombinationHolds, _KeyCombinationFirstKeys, _KeyCombinationPairMenu))
Say("typing keys", Line(KEY_COMBINATION_TYPING_SCAN_NAMES))
Say("typing chords", Line(KEY_COMBINATION_TYPING_CHORDS))
Say("chords", Line(KeyCombinationChords, KeyCombinationChordConfig, _KeyCombinationChordPolicy, _KeyCombinationChordFirsts, _KeyCombinationChordsEnabled))
Say("refused", Line(KEY_COMBINATION_CHORD_REFUSED_ACTIONS))
Say("wait", Line(_KeyCombinationChordWaiting, _KeyCombinationChordWaitAt, _KeyCombinationChordTaken, _KeyCombinationChordQueue, _KeyCombinationChordBusy,
	_KeyCombinationChordReplaying, _KeyCombinationChordTimerFn, _KeyCombinationChordOwner))
Say("pace", Line(KEY_COMBINATION_CHORD_POLL_MS, KEY_COMBINATION_CHORD_REPLAY_LEVEL))
_KeyCombinationChordArmPoll(true), _KeyCombinationChordArmPoll(true), _KeyCombinationChordArmPoll(false)
_KeyCombinationChordPorts()["arm_drain"].Call()
Say("timers", RTrim(Told, ","))
Say("first key", _KeyCombinationTakeFirstKey("tab", "space"))
Say("action", _KeyCombinationRunTap("tab", "space", "copy"))
Ports := ""
for Name in _KeyCombinationChordPorts()
	Ports .= " " . Name
Say("doors", Trim(Ports))
ExitApp()
