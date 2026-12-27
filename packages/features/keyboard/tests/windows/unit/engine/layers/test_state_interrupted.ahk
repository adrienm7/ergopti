; packages/features/keyboard/tests/windows/unit/engine/layers/test_state_interrupted.ahk

; ==============================================================================
; MODULE: CapsWord and Layer Interruption Tests
; DESCRIPTION:
; AutoHotkey may run another thread between two lines: a click that ends
; CapsWord, a second layer key. The one interrupted must not go on with what it
; read before, or the CapsLock light, the tray and the wheel keep a state that
; has ended, and a listener fails on a policy that is gone.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/log_capture.ahk





; ===============================
; ===============================
; ======= 1/ Shared state =======
; ===============================
; ===============================

; A thread due during one slow step of the code under test. Code that can be
; interrupted there lets it run at once, the other keeps it waiting.
class _STI_Thread {
	static SLOW_STEP_MS := 60
	Due := false, Done := false

	__New(Body) {
		this.Body := Body
	}

	Run() {
		this.Body.Call()
		this.Done := true
	}

	; The slow step, once.
	Step() {
		if this.Due
			return
		this.Due := true
		SetTimer(ObjBindMethod(this, "Run"), -1)
		Sleep(_STI_Thread.SLOW_STEP_MS)
	}

	Finish() {
		Started := A_TickCount
		while !this.Done && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS
			Sleep(5)
		AssertTrue(this.Due && this.Done, "the other thread ran")
	}
}

_STI_LightOfAnEndedCapsWord() {
	global CapsWordEnabled
	Light := "", Ended := 0
	Ports := Map("set_led", SetLight, "nav_indicator", (Active) => 0)
	SetLight(State) {
		Ended.Step()
		Light := State
	}
	EndIt() {
		global CapsWordEnabled := false
		CapsWordSyncLed(Ports)
	}
	Ended := _STI_Thread(EndIt)
	_CWSP_WithStates(true, false, false, Body)
	Body() {
		CapsWordSyncLed(Ports)
		Ended.Finish()
	}
	AssertEqual("Off", Light, "CapsWord is over, so CapsLock is not left on")
}
Test("capsword state: a CapsWord that ends while its light goes on leaves it off", _STI_LightOfAnEndedCapsWord)

_STI_TrayOfASecondLayerKey() {
	global LayerEnabled
	Tray := "before the layer", Second := 0, Saved := _NavLayerIndicator.Owner
	Write(Text) {
		Tray := Text
		if (Text == "before the layer")
			Second.Step()
		return true
	}
	Ports := Map("set_led", (State) => 0,
		"nav_indicator", (Active) => NavigationLayerUpdateIndicator(Active, () => Tray, Write, () => "Layer"))
	Turn(On) {
		global LayerEnabled := On
		CapsWordSyncLed(Ports)
	}
	Second := _STI_Thread(Turn.Bind(true))
	Body() {
		Turn(true)
		AssertEqual("Layer", Tray)
		Turn(false)
		Second.Finish()
		AssertEqual("Layer", Tray, "the second key holds the layer")
		Turn(false)
		AssertEqual("before the layer", Tray, "and gives the tray back when it goes up")
	}
	_NavLayerIndicator.Owner := 0
	try
		_CWSP_WithStates(false, false, false, Body)
	finally
		_NavLayerIndicator.Owner := Saved
}
Test("navigation indicator: a layer key pressed while another goes up still gives the tray back", _STI_TrayOfASecondLayerKey)

; Hotkey labels that take their time to say how many they are.
class _STI_SlowLabels extends Array {
	Thread := 0
	Length {
		get {
			this.Thread.Step()
			return super.Length
		}
	}
}

_STI_WheelOfAnEndedLayer() {
	global LayerEnabled, _NavLayerPointerLabels, _NavLayerPointerCriterion, _NavLayerPointerRowsOn
	global _NavLayerPointerHotkeyFn, _NavLayerPointerHotIfFn
	Saved := [LayerEnabled, _NavLayerPointerLabels, _NavLayerPointerCriterion, _NavLayerPointerRowsOn,
		_NavLayerPointerHotkeyFn, _NavLayerPointerHotIfFn]
	Wheel := "Off"
	EndIt() {
		global LayerEnabled := false
		NavLayerSyncPointerRows()
	}
	SetWheel(Label, State) {
		Wheel := State
	}
	Labels := _STI_SlowLabels("*WheelUp")
	Labels.Thread := _STI_Thread(EndIt)
	try {
		_NavLayerPointerLabels := Labels, _NavLayerPointerCriterion := (*) => 0, _NavLayerPointerRowsOn := false
		_NavLayerPointerHotkeyFn := SetWheel, _NavLayerPointerHotIfFn := (*) => 0
		LayerEnabled := true
		NavLayerSyncPointerRows()
		Labels.Thread.Finish()
		AssertEqual("Off", Wheel, "a wheel hotkey left on slows every scroll")
		AssertFalse(_NavLayerPointerRowsOn)
	} finally {
		LayerEnabled := Saved[1], _NavLayerPointerLabels := Saved[2], _NavLayerPointerCriterion := Saved[3]
		_NavLayerPointerRowsOn := Saved[4], _NavLayerPointerHotkeyFn := Saved[5], _NavLayerPointerHotIfFn := Saved[6]
	}
}
Test("nav layer: a layer that ends while its wheel keys go on leaves them off", _STI_WheelOfAnEndedLayer)





; ====================================
; ====================================
; ======= 2/ Listeners at work =======
; ====================================
; ====================================

; Runs Event on a CapsWord that ends as soon as the event has found it active.
_STI_EndedOnceFound(Event) {
	Ended := false
	_CWAO_ArmWith(["space"], Map(), 3600)
	Policy := CapsWordAutoOff.Armed
	Read(*) {
		if Ended
			return ""
		Ended := InStr(Error("").Stack, "_CapsWordAutoOffActive") > 0
		return Policy
	}
	try {
		CapsWordAutoOff.DefineProp("Armed", {Get: Read, Set: (*) => 0})
		Event.Call(CapsWordAutoOff.Generation)
		AssertTrue(Ended, "the event did ask")
		return "nothing"
	} catch as Err {
		return Err.Message
	} finally {
		CapsWordAutoOff.DefineProp("Armed", {Value: ""})
		_CWAO_Reset()
	}
}

_STI_ListenersOutliveTheirPolicy() {
	Events := Map(
		"a character", (Generation) => _CapsWordAutoOff_OnChar(Generation, 0, " "),
		"a key", (Generation) => _CapsWordAutoOff_OnKeyDown(Generation, 0, 0x74, 0),
		"the delay", (Generation) => _CapsWordAutoOff_OnIdle(Generation),
		"text sent", (Generation) => CapsWordAutoOffObserveOutput(" "),
		"a key sent", (Generation) => CapsWordAutoOffObserveKeystroke("{F5}"),
		"an action", (Generation) => CapsWordAutoOffRunAction("backspace", () => 0),
		"a shortcut", (Generation) => CapsWordAutoOffRunShortcut(() => 0))
	for Name, Event in Events
		AssertEqual("nothing", _STI_EndedOnceFound(Event), Name . " fails on no CapsWord that has just ended")
}
Test("capsword auto-off: an event overtaken by the end of CapsWord goes by", _STI_ListenersOutliveTheirPolicy)

_STI_TouchOfAnEndedCapsWord() {
	Pad := 0
	Point() {
		Pad.Listen()
		Pad.Reader.DefineProp("Point", {Call: (*) => CapsWordTouch.Release()})
		Pad.Report(1, [[1, 1, 10, 10, true, true]])
		AssertEqual(0, Pad.Landed, "CapsWord ended while the report was read")
	}
	Clock() {
		Pad.Listen()
		CapsWordTouch.NowFn := () => (CapsWordTouch.Release(), Pad.Now)
		Pad.Report(1, [[1, 1, 10, 10, true, true]])
		AssertEqual(0, Pad.Landed, "CapsWord ended while the finger was judged")
	}
	for Body in [Point, Clock] {
		Pad := _CWET_Pad(CapsWordTouch.TOUCH_PAD)
		Run := Body
		AssertEqual("", _CWET_Join(_CWET_With(Pad, (*) => Run())), "no report is refused aloud")
	}
}
Test("capsword touch: a finger that lands as CapsWord ends is no error", _STI_TouchOfAnEndedCapsWord)
