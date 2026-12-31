; tests/fixtures/platform_child_nav_layer.ahk

; ==============================================================================
; MODULE: Navigation Layer Fixture
; DESCRIPTION:
; Loads the navigation layer's state, table and save modules as a boot does,
; before anything else touched them, over recorders for the window, the screen
; brightness, the clock, the keyboard and the tap-hold owners. A key press here
; is a list of answers: nothing reads or presses a real key.
; ==============================================================================

#Include %A_LineFile%\..\platform_child_common.ahk

global LayerEnabled := false, NumberOfRepetitions := 1, STUCK_MODIFIER_RELEASE_TIMEOUT_SEC := 5
; Epoch: what makes an owner current. The rest answers one press at a time.
global World := {Epoch: 1, Waits: [], Down: true, Window: true}

#Include %A_LineFile%\..\..\..\keyboard\engine\layers\nav_layer_helpers.ahk
#Include %A_LineFile%\..\..\..\keyboard\engine\layers\nav_layer_table.ahk
#Include %A_LineFile%\..\..\..\keyboard\engine\layers\nav_layer_save.ahk

LoggerDebug(Source, Text, Args*) => Out("debug " . Source . " " . Text)
UpdateCapsLockLED() => 0
ScreenBrightnessRequest(Action) => Out("request " . Action)
WinMaximize(Title) {
	if !World.Window
		throw TargetError("no window")
	Out("maximize " . Title)
}

TapHoldNewOwner() => {Epoch: World.Epoch, Held: false, Closed: false, ReleaseOk: false}
TapHoldOwnerCurrent(Owner) => IsObject(Owner) && Owner.Epoch == World.Epoch
_TapHoldClaimPress(KeyId) => Out("claim " . KeyId)
_TapHoldEndPressClaim(KeyId) => Out("end " . KeyId)
TickElapsed(Start, Now) => Now - Start
TapMinDurationMs() => 0
KS_WaitReleased(KeyName, TimeoutSec) {
	Out("wait " . KeyName . " " . TimeoutSec . " layer=" . LayerEnabled)
	Step := World.Waits.RemoveAt(1)
	return Step is Integer ? Step : Step.Call()
}
GetKeyState(KeyName, Mode) => (Out("down " . KeyName . " " . Mode), World.Down)

; What a boot starts from: no layer held, no pointer row, no hotkey registered.
Boot() {
	global LayerEnabled
	Out("owner " . _TH_LayerOwner . ", indicator " . _NavLayerIndicator.Owner . ", pointer rows " . _NavLayerPointerLabels.Length
		. " " . _NavLayerPointerCriterion . _NavLayerPointerHotkeyFn . _NavLayerPointerHotIfFn . _NavLayerPointerRowsOn)
	LayerEnabled := true
	Out("active before registration " . _NavLayer_LayerActive())
	Row := Map("hotkey", "*SC010", "criterion", "layer", "action", "none", "pointer", false)
	Out("registered " . NavLayer_Register([Row], (Name, Callback, Options := "") => Out(Name . " " . Options), (*) => 0))
	Out("active " . _NavLayer_LayerActive())
	LayerEnabled := false
	Out("active without the layer " . _NavLayer_LayerActive())
	try
		NavLayer_Register([], (*) => 0, (*) => 0)
	catch Error as Err
		Out(Err.What . ": " . Err.Message)
}

Handlers() {
	for Name in ["brightness_up", "brightness_down", "maximize_window"]
		NAV_LAYER_CALL_HANDLERS[Name].Call("*SC031")
	World.Window := false
	NAV_LAYER_CALL_HANDLERS["maximize_window"].Call("*SC031")
}

; The tap-hold configuration a boot has not read yet.
MasterGateDesiredTapHold(Source) => (Out("tap-holds " . Type(Source["keys"]) . " " . Source["keys"].Count), Source)
TapHoldHoldLayer(Source, KeyId) => Source["keys"].Has(KeyId) ? "nav" : ""
LayerKeys() {
	global TapHold
	Out("keys " . NavLayerSave_CurrentLayerKeys().Length)
	TapHold := Map("keys", Map("tab", 1, "space", 1))
	for Code in NavLayerSave_CurrentLayerKeys()
		Out(Code)
}

Answer(Result) => Out("activated " . Result["activated"] . " tap " . Result["tap"]
	. (Result["elapsed_ms"] == 0 ? " never started" : "") . " layer=" . LayerEnabled)
Clock(Ticks*) => () => Ticks.RemoveAt(1)
; A press on the real clock and layer, each wait giving the next answer.
Press(Waits*) {
	World.Waits := Waits
	return TapHoldOwnImmediateLayer("space", "SC039", 60)
}
Defaults() {
	World.Waits := [true]
	Started := A_TickCount
	Result := TapHoldOwnImmediateLayer("space", "SC039", 60)
	Out("activated " . Result["activated"] . " tap " . Result["tap"] . " layer=" . LayerEnabled)
	Out("measured " . (Result["elapsed_ms"] >= 0 && Result["elapsed_ms"] <= A_TickCount - Started))
	Paused() {
		Suspend(true)
		return false
	}
	Result := Press(Paused)
	Suspend(false)
	Out("tap " . Result["tap"] . " layer=" . LayerEnabled)
	Result := Press(false, true)
	Out("tap " . Result["tap"])
	World.Down := false
	Result := Press(false)
	Out("tap " . Result["tap"])
}

; The layer passes to another owner while the key is held: its release proves nothing.
LostLayer() {
	Successor := TapHoldNewOwner()
	Steal() {
		ActivateLayer(Successor)
		return true
	}
	Result := Press(Steal)
	Out("tap " . Result["tap"] . " layer=" . LayerEnabled . " successor kept " . (_TH_LayerOwner == Successor))
	Out("released " . DisableLayer(Successor) . " layer=" . LayerEnabled)
}

; One press with every port given, so each refusal shows what still ran.
Ported(Ticks, Activate, Waits, Suspended := (*) => false, Owner := 0, Threshold := 0.2) {
	World.Waits := Waits
	return TapHoldOwnImmediateLayer("space", "SC039", Threshold, 0, 0, Clock(Ticks*),
		() => (Out("activate"), Activate.Call()), () => (Out("disable"), 0), Suspended, Owner)
}
Revoke(Reply) => (World.Epoch += 1, Reply)
Refused() {
	Accept := () => true
	Answer(Ported([100], Accept, [], , {Epoch: 0}))
	for Tick in [() => (Suspend(true), 100), () => Revoke(100)] {
		Answer(TapHoldOwnImmediateLayer("space", "SC039", 0.2, 0, 0, Tick, () => Out("activate"), () => Out("disable")))
		Suspend(false)
	}
	Answer(Ported([100], () => false, []))
	Answer(Ported([100], () => Revoke(true), []))
}
Interrupted() {
	World.Down := true
	Checks := [false, true, false]
	Answer(Ported([100, 150], () => true, [false], () => Checks.RemoveAt(1)))
	Started := [true, false]
	Answer(Ported([100, 150], () => true, [], () => Started.RemoveAt(1)))
	Answer(Ported([100, 150], () => true, [() => Revoke(false)]))
	Answer(Ported([100, 150], () => true, [() => Revoke(true)]))
	World.Down := false
	Answer(Ported([100, 150], () => true, [false]))
}
Thresholds() {
	for Elapsed in [200, 201]
		Answer(Ported([100, 100 + Elapsed], () => true, [true]))
	for Elapsed in [2000, 2001]
		Answer(Ported([100, 100 + Elapsed], () => true, [true], , , 2))
	for Threshold in [0.5, 0.2, 0.228]
		Guarded(Threshold, "")
	Guarded(0.5, "another key")
}
Guarded(Threshold, Reason) {
	World.Waits := [true]
	Cancel := (KeyId, GuardMs) => (Out("cancel " . KeyId . " within " . Round(GuardMs, 1)), Reason)
	Answer(TapHoldOwnImmediateLayer("space", "SC039", Threshold, 0, 0, Clock(100, 150), () => true, () => 0, 0, 0, Cancel))
}

ChildMain(Map("boot", Boot, "handlers", Handlers, "layer_keys", LayerKeys, "defaults", Defaults,
	"lost_layer", LostLayer, "refused", Refused, "interrupted", Interrupted, "thresholds", Thresholds))
