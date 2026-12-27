; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_owned_hold.ahk

; ==============================================================================
; MODULE: Owned Hold
; DESCRIPTION:
; One press of a tap-hold key held as a modifier, from its key-down to its
; release: the modifier goes down at once, up exactly once, and the press is a
; tap only when it was short, alone and not interrupted by a pause. Every way
; out, an error or a pause included, must give the modifier and the press back.
; ==============================================================================

#Requires AutoHotkey v2.0

; One press, scripted. Ms is how long it lasts, Waits what each wait for the
; release answers, Still whether the key reads down after a wait that timed out.
_OWNH_Press(Setup := 0) {
	Usual := { Key: "LCtrl", Pass: false, Ms: 100, Waits: [true], Still: [], Cancel: "", Paused: [], DownOk: true, UpOk: true,
		Before: 0, WhileHeld: 0, AtDown: 0, Doors: Map(), Threshold: 0.2, Owner: 0 }
	if IsObject(Setup)
		for Name, Value in Setup.OwnProps()
			Usual.%Name% := Value
	Scene := KTX_Scene({ Doors: Usual.Doors })
	return KTX_World(Scene, () => KTX_Tell(Scene, _OWNH_Run.Bind(Scene, Usual)) . " | " . _OWNH_Left())
}
_OWNH_Run(Scene, S) {
	global TAP_MIN_DURATION_MS := 30, TAP_HOLD_LONE_TAP_MAX_MS := 0
	Ticks := [1000, 1000 + S.Ms], Next := (List, Usual) => List.Length ? List.RemoveAt(1) : Usual
	if IsObject(S.Before)
		S.Before.Call()
	Owner := IsObject(S.Owner) ? S.Owner : TapHoldNewOwner()
	Wait(Name, Seconds) {
		Scene.Say("wait " . Name . " " . Seconds . (TapHoldPressIsOwned("tab") ? " owned" : ""))
		if IsObject(S.WhileHeld)
			S.WhileHeld.Call()
		return Next(S.Waits, true)
	}
	return TapHoldOwnImmediateModifier("tab", "SC00F", S.Key, S.Threshold, Wait,
		(Name) => (Scene.Say("down? " . Name), Next(S.Still, false)), () => Next(Ticks, 0),
		(Key) => (Scene.Say("press " . _TH_SyntheticKeyLabel(Key)), IsObject(S.AtDown) ? S.AtDown.Call() : 0, S.DownOk), (Key) => (Scene.Say("release " . _TH_SyntheticKeyLabel(Key)), S.UpOk),
		(KeyId, GuardMs) => (Scene.Say("alone? " . KeyId . " " . Round(GuardMs, 3)), S.Cancel), S.Pass, () => Next(S.Paused, false), Owner)
}
; What a finished press must not leave.
_OWNH_Left() {
	global _TH_OwnedPresses, _TH_ModifierOwners, _TH_OwnedModifiers, _TH_RetractedOwners
	return "left " . _TH_OwnedPresses.Count . _TH_ModifierOwners.Count . _TH_OwnedModifiers.Count . _TH_RetractedOwners.Count
}

_OWNH_TapOrHold() {
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 1} | press LCtrl wait SC00F 5 owned release LCtrl alone? tab 250.000 D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=100, tap=true.> |  | left 0000", _OWNH_Press(), "a short press alone is a tap")
	AssertEqual("{activated: 1, elapsed_ms: 200, released: 1, tap: 1} | press LCtrl wait SC00F 5 owned release LCtrl alone? tab 250.000 D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=200, tap=true.> |  | left 0000", _OWNH_Press({ Ms: 200 }), "up to the threshold")
	AssertEqual("{activated: 1, elapsed_ms: 201, released: 1, tap: 0} | press LCtrl wait SC00F 5 owned release LCtrl alone? tab 250.000 D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=201, tap=false.> |  | left 0000", _OWNH_Press({ Ms: 201 }), "not past it")
	AssertEqual("{activated: 1, elapsed_ms: 30, released: 1, tap: 1} | press LCtrl wait SC00F 5 owned release LCtrl alone? tab 250.000 D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=30, tap=true.> |  | left 0000", _OWNH_Press({ Ms: 30 }), "from the shortest tap")
	AssertEqual("{activated: 1, elapsed_ms: 29, released: 1, tap: 0} | press LCtrl wait SC00F 5 owned release LCtrl alone? tab 250.000 D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=29, tap=false.> |  | left 0000", _OWNH_Press({ Ms: 29 }), "a bounce is no tap")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 0} | press LCtrl wait SC00F 5 owned release LCtrl alone? tab 250.000 D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=100, tap=false.> |  | left 0000", _OWNH_Press({ Cancel: "another key" }), "nor is a press something else happened under")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 0, tap: 0} | press LCtrl wait SC00F 5 owned release LCtrl D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=100, tap=false.> |  | left 0000", _OWNH_Press({ UpOk: false }), "nor one whose modifier may still be down")
	for Seconds, GuardMs in Map(0.228, 250.8, 0.227, 250, 1, 1100)
		AssertTrue(InStr(_OWNH_Press({ Threshold: Seconds }), "alone? tab " . Round(GuardMs, 3)) > 0,
			"the wheel is looked for a little beyond " . Seconds . " s, a quarter of a second at least")
}
Test("owned hold: a press is a tap when it is short, alone and released", _OWNH_TapOrHold)

_OWNH_WaitsForTheRelease() {
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 1} | press LCtrl wait SC00F 5 owned down? SC00F wait SC00F 5 owned down? SC00F wait SC00F 5 owned release LCtrl alone? tab 250.000 D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=100, tap=true.> |  | left 0000", _OWNH_Press({ Waits: [false, false, true], Still: [true, true] }), "a key still down is waited for again")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 1} | press LCtrl wait SC00F 5 owned down? SC00F release LCtrl alone? tab 250.000 D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=100, tap=true.> |  | left 0000", _OWNH_Press({ Waits: [false], Still: [false] }), "a release that was missed is found by the key's state")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 0} | press LCtrl release LCtrl D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=false, elapsed_ms=100, tap=false.> |  | left 0000", _OWNH_Press({ Paused: [true] }), "a pause ends the hold before its wait")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 0} | press LCtrl wait SC00F 5 owned release LCtrl D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=false, elapsed_ms=100, tap=false.> |  | left 0000", _OWNH_Press({ Waits: [false], Paused: [false, true] }), "or after it")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 0} | press LCtrl wait SC00F 5 owned release LCtrl D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=100, tap=false.> |  | left 0000", _OWNH_Press({ Paused: [false, true] }), "and a pause at the release allows no tap")
}
Test("owned hold: the hold lasts as long as the key, or until a pause", _OWNH_WaitsForTheRelease)

_OWNH_PassedThrough() {
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 1} | wait SC00F 5 alone? tab 250.000 D<Ownership complete for key='tab', modifier='LCtrl', source=physical_passthrough, released=true, elapsed_ms=100, tap=true.> |  | left 0000", _OWNH_Press({ Pass: true }), "a key that is its own modifier is left to the system")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 1} | press LShift wait SC00F 5 release LShift alone? tab 250.000 D<Ownership complete for key='tab', modifier='LShift', source=physical_passthrough, released=true, elapsed_ms=100, tap=true.> |  | left 0000", _OWNH_Press({ Key: ["LShift", "RAlt"], Pass: "RAlt" }), "one that is a member of its hold leaves the others to press")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 1} | wait SC00F 5 alone? tab 250.000 D<Ownership complete for key='tab', modifier='', source=physical_passthrough, released=true, elapsed_ms=100, tap=true.> |  | left 0000", _OWNH_Press({ Key: "RAlt", Pass: "RAlt" }), "or nothing")
}
Test("owned hold: a passed-through key is never claimed, or its release would be swallowed", _OWNH_PassedThrough)

_OWNH_NothingWithoutAuthority() {
	global _TH_SyntheticEpoch
	Retire := () => (_TH_SyntheticEpoch += 1, 0)
	Retired := TapHoldNewOwner(), Retired.Epoch -= 1
	AssertEqual("{activated: 0, elapsed_ms: 0, released: 0, tap: 0} | |  | left 0000", _OWNH_Press({ Owner: Retired }), "a retired owner does nothing")
	AssertEqual("{activated: 0, elapsed_ms: 0, released: 0, tap: 0} | press LCtrl |  | left 0000", _OWNH_Press({ DownOk: false }), "a press that was refused holds nothing")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 0, tap: 0} | press LCtrl wait SC00F 5 owned D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=100, tap=false.> |  | left 0000", _OWNH_Press({ WhileHeld: Retire }), "one retired while held lets the teardown release its keys")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 0, tap: 0} | press LCtrl wait SC00F 5 owned D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=false, elapsed_ms=100, tap=false.> |  | left 0000", _OWNH_Press({ WhileHeld: Retire, Waits: [false], Still: [true] }), "even when its wait timed out")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 0} | press LCtrl wait SC00F 5 owned -LCtrl! D<Synthetic Up proven for key(s) 'LCtrl'.> alone? tab 250.000 D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=100, tap=false.> |  | left 0000", _OWNH_Press({ WhileHeld: () => TapHoldRetractQuietly("tab") }), "a hold handed back is released by who took it")
	Closed := TapHoldNewOwner(), Closed.Closed := true
	AssertEqual("{activated: 0, elapsed_ms: 0, released: 0, tap: 0} | press LCtrl release LCtrl |  | left 0000", _OWNH_Press({ Owner: Closed }), "a hold that ended before it was published goes up at once")
	AssertEqual("{activated: 0, elapsed_ms: 0, released: 0, tap: 0} | press LCtrl |  | left 0000", _OWNH_Press({ AtDown: Retire }), "unless the teardown already released it")
	Claims := KCX_Watch(Map("TapDanceOnSuppressedKey", 0), (*) => _OWNH_Press({ Owner: Retired }))
	AssertEqual(0, Claims.Length, "a retired owner does not even claim the press")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 0, tap: 0} | press LCtrl wait SC00F 5 owned release LCtrl D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=100, tap=false.> |  | left 0000", _OWNH_Press({ Doors: Map("_TH_ReleaseAltGrLCtrl", false) }), "a LCtrl lent to AltGr that stays down is a release that failed")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 1} | press LCtrl wait SC00F 5 owned release LCtrl alone? tab 250.000 D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=100, tap=true.> |  | left 0000", _OWNH_Press({ WhileHeld: _OWNH_Unpublish }), "a hold somebody else withdrew leaves nothing either")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 0} | press LCtrl wait SC00F 5 owned release LCtrl alone? tab 250.000 |  | left 0000", _OWNH_Press({ Doors: Map("LoggerDebug", (*) => Retire()) }), "a pause that lands while the press is logged allows no tap")
	AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 1} | press LCtrl wait SC00F 5 owned release LCtrl alone? tab 250.000 |  | left 0000", _OWNH_Press({ Doors: Map("LoggerIsDebugEnabled", false) }), "without detailed logs nothing is logged")
}
_OWNH_Unpublish() {
	global _TH_OwnedModifiers
	_TH_OwnedModifiers.Delete("tab")
}
TapHoldRetractQuietly(KeyId) => TapHoldRetractOwnedModifier(KeyId)
Test("owned hold: an owner that lost its authority presses and taps nothing", _OWNH_NothingWithoutAuthority)

_OWNH_PausedForReal() {
	Suspend(true)
	try AssertEqual("{activated: 0, elapsed_ms: 0, released: 0, tap: 0} | |  | left 0000", _OWNH_Press(), "nothing is pressed while the driver is paused")
	finally Suspend(false)
	try AssertEqual("{activated: 1, elapsed_ms: 100, released: 1, tap: 0} | press LCtrl wait SC00F 5 owned release LCtrl D<Ownership complete for key='tab', modifier='LCtrl', source=synthetic, released=true, elapsed_ms=100, tap=false.> |  | left 0000", _OWNH_Press({ WhileHeld: () => Suspend(true) }), "a pause during the hold allows no tap")
	finally Suspend(false)
}
Test("owned hold: a paused driver starts no hold and types no tap", _OWNH_PausedForReal)

; A missed release is looked for in the key's own state, and a second owner of
; the same key presses nothing.
_OWNH_UsualKeyState() {
	global _TH_ModifierOwners, _TH_OwnedModifiers
	Asked := KCX_Play(Map("KS_WaitReleased", false, "_TapHoldModifierKeyIsDown", false, "TextPressKey", 1, "TapHoldShouldCancelHeldTap", "someone else",
		"LoggerIsDebugEnabled", false), () => TapHoldOwnImmediateModifier("tab", "SC00F", "LCtrl", 0.3)["released"])
	AssertTrue(InStr(Asked, "_TapHoldModifierKeyIsDown('SC00F')") > 0, "the key's state is asked: " . Asked)
	_TH_ModifierOwners["tab"] := TapHoldNewOwner(), _TH_OwnedModifiers["tab"] := "LAlt"
	Rival := KCX_Play(Map("TextPressKey", 1, "LoggerIsDebugEnabled", false), () => TapHoldOwnImmediateModifier("tab", "SC00F", "LCtrl", 0.3)["activated"])
	AssertEqual("0 |", Rival, "a key that is held already is not held again")
}
; The owner's own doors, when none is given.
_OWNH_UsualDoors() {
	Setup := KTX_Scene({ Doors: Map("KS_WaitReleased", true, "TapHoldShouldCancelHeldTap", "someone else") })
	Calls := []
	Setup.Doors["KS_WaitReleased"] := (Args*) => (Calls.Push("wait " . KCX_Told(Args)), true)
	Setup.Doors["TapHoldShouldCancelHeldTap"] := (Args*) => (Calls.Push("alone? " . KCX_Told(Args)), "someone else")
	AssertEqual("{activated: 1, elapsed, released: 1, tap: 0} | +LAlt+LCtrl! D<Synthetic Down acquired for key(s) 'LAlt+LCtrl'.> mask! -LAlt! -LCtrl! D<Synthetic Up proven for key(s) 'LAlt+LCtrl'.> D<Ownership complete for key='tab', modifier='LAlt+LCtrl', source=synthetic, released=true, elapsed, tap=false.> | ",
		RegExReplace(KTX_Play(Setup, TapHoldOwnImmediateModifier.Bind("tab", "SC00F", ["LAlt", "LCtrl"], 0.3)), "elapsed_ms[:=] ?\d+", "elapsed"), "the ledger, the mask and the key history")
	AssertEqual("['wait ['SC00F', 5]', 'alone? ['tab', 330.0, ['LAlt', 'LCtrl']]']", KCX_Told(Calls))
	KTX_World(KTX_Scene(), _OWNH_UsualKeyState)
	AssertEqual("1 | KS_WaitReleased('SC00F', 5)", KCX_Play(Map("KS_WaitReleased", 1), _TapHoldModifierWaitRelease.Bind("SC00F", 5)))
	AssertEqual("0 0", _TapHoldModifierKeyIsDown("F24") . " " . _TapHoldModifierIsSuspended(), "no key is down here, and nothing is paused")
	AssertTrue(Abs(A_TickCount - _TapHoldModifierTickNow()) < 5000, "the time is the system's")
	Suspend(true)
	try AssertEqual(1, _TapHoldModifierIsSuspended())
	finally Suspend(false)
}
Test("owned hold: by default the ledger presses and the key history decides", _OWNH_UsualDoors)
