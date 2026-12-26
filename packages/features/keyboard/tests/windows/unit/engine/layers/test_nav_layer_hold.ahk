; packages/features/keyboard/tests/windows/unit/engine/layers/test_nav_layer_hold.ahk

; ==============================================================================
; MODULE: Navigation Layer Hold Tests
; DESCRIPTION:
; Who holds the navigation layer, when it ends, and what the tray and the wheel
; show meanwhile. A whole press of a layer key runs in a child process
; (fixtures/platform_child_nav_layer.ahk), where no real key answers.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/layer_vocabulary.ahk
#Include %A_ScriptDir%/support/log_capture.ahk
#Include %A_ScriptDir%/support/platform_child.ahk





; ===========================================
; ===========================================
; ======= 1/ One press of a layer key =======
; ===========================================
; ===========================================

_NLH_NEVER := "activated 0 tap 0 never started layer=0"

_NLH_BootState() {
	PlatformChildExpect("nav_layer.ahk", "boot", "owner 0, indicator 0, pointer rows 0 0000", "active before registration 0",
		"*SC010 I2", "registered 1", "active 1", "active without the layer 0",
		"NavLayer_Register: The navigation layer registration was already attempted; restart before retrying.")
}
Test("navigation layer: a boot holds no layer, and no key answers before the table is registered", _NLH_BootState)

_NLH_NativeHandlers() {
	PlatformChildExpect("nav_layer.ahk", "handlers", "request brightness_up", "request brightness_down", "maximize A",
		"debug NavLayer WinMaximize skipped " . Chr(0x2014) . " no active window.")
}
Test("navigation layer: the brightness and maximize keys run their action, without a window nothing is reported wrong",
	_NLH_NativeHandlers)

_NLH_WholePress() {
	Held := ["claim space", "wait SC039 5 layer=1"]
	Lines := []
	Lines.Push(Held*), Lines.Push("end space", "activated 1 tap 1 layer=0", "measured 1")
	Lines.Push(Held*), Lines.Push("end space", "tap 0 layer=0")
	Lines.Push(Held*), Lines.Push("down SC039 P", "wait SC039 5 layer=1", "end space", "tap 1")
	Lines.Push(Held*), Lines.Push("down SC039 P", "end space", "tap 1")
	PlatformChildExpect("nav_layer.ahk", "defaults", Lines*)
	PlatformChildExpect("nav_layer.ahk", "lost_layer", "claim space", "wait SC039 5 layer=1", "end space",
		"tap 0 layer=1 successor kept 1", "released 1 layer=0")
}
Test("navigation layer: a press holds the layer until its key is up, a pause or a successor cancels the tap", _NLH_WholePress)

_NLH_RefusedPress() {
	global _NLH_NEVER
	PlatformChildExpect("nav_layer.ahk", "refused", _NLH_NEVER, "claim space", "end space", _NLH_NEVER,
		"claim space", "end space", _NLH_NEVER, "claim space", "activate", "end space", _NLH_NEVER,
		"claim space", "activate", "end space", _NLH_NEVER)
}
Test("navigation layer: a press that lost its owner, met a pause or was refused neither waits nor taps", _NLH_RefusedPress)

_NLH_InterruptedPress() {
	Wait := "wait SC039 5 layer=0", No := "activated 1 tap 0 layer=0", Yes := "activated 1 tap 1 layer=0"
	PlatformChildExpect("nav_layer.ahk", "interrupted",
		"claim space", "activate", Wait, "disable", "end space", No,
		"claim space", "activate", "disable", "end space", No,
		"claim space", "activate", Wait, "end space", No,
		"claim space", "activate", Wait, "end space", No,
		"claim space", "activate", Wait, "down SC039 P", "disable", "end space", Yes)
}
Test("navigation layer: a pause that came and went, or a revoked owner, leaves no tap behind", _NLH_InterruptedPress)

_NLH_Thresholds() {
	Lines := [], Wait := "wait SC039 5 layer=0"
	for Tap in [1, 0, 1, 0]
		Lines.Push("claim space", "activate", Wait, "disable", "end space", "activated 1 tap " . Tap . " layer=0")
	for Row in [["550.0", 1], ["250.0", 1], ["250.8", 1], ["550.0", 0]]
		Lines.Push("claim space", Wait, "cancel space within " . Row[1], "end space", "activated 1 tap " . Row[2] . " layer=0")
	PlatformChildExpect("nav_layer.ahk", "thresholds", Lines*)
}
Test("navigation layer: a press is a tap up to its threshold, unless another key was struck around it", _NLH_Thresholds)





; ==========================================
; ==========================================
; ======= 2/ The layer and its owner =======
; ==========================================
; ==========================================

; Runs Body with the layer state and the pointer rows of a fresh boot.
_NLH_With(Body) {
	global LayerEnabled, _TH_LayerOwner, NumberOfRepetitions, _NavLayerPointerRowsOn
	Saved := [LayerEnabled, NumberOfRepetitions, A_MaxHotkeysPerInterval]
	AssertFalse(IsObject(_TH_LayerOwner), "no other test may still hold the layer")
	_NLT_ResetRegistration(), LayerEnabled := false
	try
		Body.Call()
	finally {
		Suspend(false)
		_NLT_ResetRegistration()
		LayerEnabled := Saved[1], _TH_LayerOwner := 0, NumberOfRepetitions := Saved[2], A_MaxHotkeysPerInterval := Saved[3]
	}
}

_NLH_LedUpdates() {
	global _Stub_SentText
	Count := 0
	for Entry in _Stub_SentText
		Count += Entry.kind == "update_capslock_led"
	return Count
}

_NLH_Activation() {
	Body() {
		global LayerEnabled, _TH_LayerOwner
		ResetStubRecorders()
		AssertTrue(ActivateLayer())
		AssertEqual(0, _TH_LayerOwner, "a layer nobody holds has no owner")
		AssertEqual(1000, A_MaxHotkeysPerInterval, "a burst of layer keys raises no warning")
		AssertEqual(1, _NLH_LedUpdates(), "the light follows")
		AssertTrue(DisableLayer())
		AssertEqual(2, _NLH_LedUpdates(), "both ways")
		Owner := TapHoldNewOwner()
		AssertTrue(ActivateLayer(Owner) && Owner.Held && _TH_LayerOwner == Owner, "a key holds the layer")
		Other := TapHoldNewOwner()
		AssertFalse(DisableLayer(Other), "another key does not end it")
		AssertTrue(LayerEnabled && !Other.Closed)
		AssertTrue(DisableLayer(Owner), "its own key does")
		AssertFalse(LayerEnabled || Owner.Held)
		AssertTrue(Owner.Closed && Owner.ReleaseOk)
		AssertEqual(0, _TH_LayerOwner, "and nobody holds it")
		AssertTrue(DisableLayer(Owner), "a second release answers as the first")
		Owner.ReleaseOk := false
		AssertFalse(DisableLayer(Owner), "whatever that was")
		AssertFalse(ActivateLayer(Owner), "a key that was released cannot take the layer back")
		Stale := TapHoldNewOwner(), Stale.Epoch -= 1
		AssertFalse(ActivateLayer(Stale), "nor a press from before a teardown")
		AssertFalse(LayerEnabled)
		ActivateLayer()
		Stale.Closed := true, Stale.ReleaseOk := true
		AssertFalse(DisableLayer(Stale), "which ends nothing either")
		AssertTrue(LayerEnabled)
		DisableLayer()
		Suspend(true)
		AssertFalse(ActivateLayer(), "a paused driver opens no layer")
		AssertFalse(LayerEnabled)
	}
	_NLH_With(Body)
}
Test("navigation layer: only the key that holds the layer ends it, once", _NLH_Activation)

; A change that arrives while the pointer rows are being turned on.
_NLH_ActivationOvertaken() {
	Changes := Map("a release", (Owner) => DisableLayer(Owner), "a pause", (Owner) => Suspend(true),
		"a teardown", (Owner) => Owner.Epoch -= 1, "another holder", (Owner) => _NLH_Steal())
	for Name, Change in Changes
		_NLH_With(_NLH_Overtaken.Bind(Name, Change))
	_NLH_With(_NLH_Overtaken.Bind("nothing", 0))
}
_NLH_Steal() {
	global _TH_LayerOwner := TapHoldNewOwner()
}
_NLH_Overtaken(Name, Change) {
	Owner := TapHoldNewOwner(), Changed := false
	HotkeyFn(Label, Mode) {
		if IsObject(Change) && !Changed {
			Changed := true
			Change.Call(Owner)
		}
	}
	NavLayerAdoptPointerRows(["*WheelUp"], _NavLayer_LayerActive, HotkeyFn, (*) => 0)
	AssertEqual(IsObject(Change) ? 0 : 1, ActivateLayer(Owner), "the layer is " . Name . "'s when it arrived first")
}
Test("navigation layer: an activation overtaken by a release, a pause or another holder says so", _NLH_ActivationOvertaken)

_NLH_PointerRowsAdoptedOnce() {
	Body() {
		global _NavLayerPointerRowsOn := true
		Calls := []
		HotkeyFn := (Label, Mode) => Calls.Push(Label . " " . Mode)
		NavLayerAdoptPointerRows(["*WheelUp"], _NavLayer_LayerActive, HotkeyFn, (*) => 0)
		ActivateLayer()
		AssertEqual(1, Calls.Length, "rows are taken as Off, so the layer turns them on")
		AssertEqual("*WheelUp On", Calls[1])
		AssertEqual("Error at NavLayerAdoptPointerRows: The navigation layer's pointer rows were already adopted.",
			TestLayerThrown(NavLayerAdoptPointerRows.Bind(["*WheelDown"], _NavLayer_LayerActive, HotkeyFn, (*) => 0)))
		DisableLayer()
	}
	_NLH_With(Body)
}
Test("navigation layer: the wheel rows are taken once, as switched off", _NLH_PointerRowsAdoptedOnce)





; =============================================
; =============================================
; ======= 3/ The tray and the keys sent =======
; =============================================
; =============================================

_NLH_TrayShowsTheLayer() {
	Before := TrayMenuGetTooltip()
	try {
		TrayMenuSetTooltip("the driver's own title")
		AssertTrue(NavigationLayerUpdateIndicator(true))
		AssertEqual(t("layer_editor.window_title"), TrayMenuGetTooltip(), "the tray names the layer")
		AssertTrue(NavigationLayerUpdateIndicator(false))
		AssertEqual("the driver's own title", TrayMenuGetTooltip(), "and takes its title back")
		AssertEqual(0, _NavLayerIndicator.Owner, "nothing is borrowed any more")
	} finally {
		NavigationLayerUpdateIndicator(false)
		TrayMenuSetTooltip(Before)
	}
}
Test("navigation indicator: the real tray shows the layer's name, then its own title", _NLH_TrayShowsTheLayer)

_NLH_TrayRefusalsAreLogged() {
	Refuse := (*) => false, Accept := (*) => true, Read := () => "title", Label := () => "layer"
	Body() {
		NavigationLayerUpdateIndicator(true, Read, Refuse, Label)
		NavigationLayerUpdateIndicator(false, Read, Refuse, Label)
	}
	try
		Lines := TestCaptureLog(Body)
	finally
		NavigationLayerUpdateIndicator(false, Read, Accept, Label)
	Failed := "[WARNING] [NavLayer] Navigation layer indicator failed: The navigation layer indicator "
	AssertEqual(2, Lines.Length)
	AssertEqual(Failed . "publication was not acknowledged.", Lines[1])
	AssertEqual(Failed . "restoration was not acknowledged.", Lines[2])
}
Test("navigation indicator: a tray that refuses the text is logged, both ways", _NLH_TrayRefusalsAreLogged)

_NLH_HeldModifiersReachTheAction() {
	global _AHK_SendBatch, _TapHoldModifierIsHeld, NumberOfRepetitions
	Saved := [_AHK_SendBatch, _TapHoldModifierIsHeld, NumberOfRepetitions], Sent := []
	try {
		_AHK_SendBatch := (Keys) => Sent.Push(Keys)
		for Held in ["", "LShift"] {
			_TapHoldModifierIsHeld := _NLH_IsHeld.Bind(Held)
			ActionLayer("{Left}")
		}
		SetNumberOfRepetitions(4)
		AssertEqual(4, AppState_GetNumberOfRepetitions(), "the count a layer key reads is the one that was set")
	} finally
		_AHK_SendBatch := Saved[1], _TapHoldModifierIsHeld := Saved[2], NumberOfRepetitions := Saved[3]
	AssertEqual("{Left}", Sent[1], "alone, the key is sent bare")
	AssertEqual("{Blind}{Left}", Sent[2], "with Shift held, the layer's Left selects")
}
_NLH_IsHeld(Held, Name) => Name == Held
Test("navigation layer: a modifier held with a layer key combines with its action", _NLH_HeldModifiersReachTheAction)
