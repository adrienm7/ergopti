; tests/unit/keyboard/engine/keys/test_key_copilot.ahk

; ==============================================================================
; MODULE: Copilot As A Tap-Hold Key
; DESCRIPTION:
; F23 under the Win and Shift its firmware sends is the Copilot key: it first
; takes those two back, then taps or holds like any other key. Setups and
; traces: fixtures/keyboard/key_file_world.ahk and key_world_copilot.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

global _KCO_CHORD := "down=LWin,LShift;logical=LWin,LShift;"
global _KCO_BACK := "retract(left_shift) retract(win) send({Blind}{" . A_MenuMaskKey . "}{LShift up}{LWin up}) "

_KCO_Case(Name, Setup, Trace) => [Name, _KCO_CHORD . Setup, "SC06E", _KCO_BACK . Trace]
_KCO_Expect(Cases) => KeyFileExpect("_CopilotDispatch", Cases, "key_world_copilot.ahk")

_KCO_Taps() => _KCO_Expect([
	["nothing configured", _KCO_CHORD, "SC06E", "native"],
	["a lone F23", "tap.copilot=launch", "SC06E", "native"],
	["F23 under Win alone", "tap.copilot=launch;down=LWin", "SC06E", "native"],
	["with the layer on", _KCO_CHORD . "tap.copilot=launch;on=layer", "SC06E", "native"],
	_KCO_Case("an action", "tap.copilot=launch", "tap(copilot) action:launch"),
	["an action with Win and Shift already up", "tap.copilot=launch;down=LWin,LShift", "SC06E",
		"retract(left_shift) retract(win) tap(copilot) action:launch"],
	_KCO_Case("the chord cannot be taken back", "tap.copilot=launch;deny=send", "failed:Copilot chord release logged_error"),
	["its own repeat", _KCO_CHORD . "layer.copilot=nav;on=layer;owned=copilot", "SC06E", "nothing"],
	["a repeat of another key's press", _KCO_CHORD . "layer.copilot=nav;on=layer;owned=tab", "SC06E", "native"],
	["the chord sent again", "", "replay", "press(F23,Win Shift)"],
	["no Copilot action to send again", "on=no_catalogue", "replay",
		"CopilotReplayChord:The action catalogue has no Copilot action to replay the key with."]
])
Test("copilot key: a tap takes back its Win and Shift, then runs its action (keyboard-windows)", _KCO_Taps)

_KCO_Holds() {
	Hold := "roll_hold(copilot,F23,LCtrl,200)", Layer := "roll_layer(copilot,F23,200)"
	Cases := []
	for Kind in [["mod.copilot=ctrl;", Hold], ["layer.copilot=nav;", Layer]]
		Cases.Push(
			_KCO_Case("tapped under " . Kind[1], Kind[1] . "tap.copilot=launch", Kind[2] . " tap(copilot) action:launch"),
			_KCO_Case("tapped without an action under " . Kind[1], Kind[1], Kind[2] . " tap(copilot) press(F23,Win Shift)"),
			_KCO_Case("typed before it was decided under " . Kind[1], Kind[1] . "early=1", Kind[2] . " early: tap(copilot) press(F23,Win Shift)"),
			_KCO_Case("held under " . Kind[1], Kind[1] . "tap=0;ms.copilot=350", StrReplace(Kind[2], "200", "350")),
			_KCO_Case("another key struck under " . Kind[1], Kind[1] . "prior=0", Kind[2]),
			_KCO_Case("the chord cannot be taken back under " . Kind[1], Kind[1] . "deny=send", "failed:Copilot chord release logged_error"),
			[Kind[1] . " with the layer on", _KCO_CHORD . Kind[1] . "on=layer", "SC06E", "native"])
	_KCO_Expect(Cases)
}
Test("copilot key: a hold owns its modifier or the layer, a short press taps (keyboard-windows)", _KCO_Holds)

; Such a keyboard can only tap: one warning tells it, whatever the presses.
_KCO_InstantRelease(Setup) {
	Owner := InStr(Setup, "mod.") ? "roll_hold(copilot,F23,LCtrl,200)" : "roll_layer(copilot,F23,200)"
	_KCO_Expect([
		_KCO_Case("a press at the threshold", Setup . "tap=0;elapsed=15", Owner),
		_KCO_Case("a press released at once", Setup . "tap=0;elapsed=14", Owner . " logged_warning"),
		_KCO_Case("the next one", Setup . "tap=0;elapsed=2", Owner)])
}
Test("copilot key: a keyboard that sends no hold is reported once, held as a modifier (keyboard-windows)",
	() => _KCO_InstantRelease("mod.copilot=ctrl;"))
Test("copilot key: a keyboard that sends no hold is reported once, held as the layer (keyboard-windows)",
	() => _KCO_InstantRelease("layer.copilot=nav;"))

_KCO_BrokenOwner() {
	for Result in [Map(), {elapsed_ms: 100}, ""] {
		Err := 0
		try CopilotReportRelease(Result, (*) => 0, 15)
		catch ValueError as Thrown
			Err := Thrown
		AssertTrue(IsObject(Err), "a result without its duration is refused as such")
		AssertEqual("CopilotReportRelease", Err.What, "the refusal names the report, whose caller is wrong")
		AssertEqual("A Copilot press result names its duration.", Err.Message)
	}
}
Test("copilot key: an owner's result without a duration is refused (keyboard-windows)", _KCO_BrokenOwner)

_KCO_CallersThreshold() {
	Warned := []
	AssertTrue(CopilotReportRelease(Map("elapsed_ms", 100), (Ms) => Warned.Push(Ms), 1000), "a slower keyboard has its own threshold")
	AssertEqual(1, Warned.Length)
	AssertEqual(100, Warned[1])
}
Test("copilot key: the threshold a caller gives wins over the registry's (keyboard-windows)", _KCO_CallersThreshold)
