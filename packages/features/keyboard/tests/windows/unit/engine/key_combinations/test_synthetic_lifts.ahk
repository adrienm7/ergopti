; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_synthetic_lifts.ahk

; ==============================================================================
; MODULE: Synthetic Modifier Lifts
; DESCRIPTION:
; The releases outside a tap-hold's own: a passed-through key lifted before its
; tap, a modifier lifted around an output and given back to whoever still holds
; it, the LCtrl Windows leaves behind an AltGr of the driver, and everything let
; go when the driver pauses or stops. Each one must end with the keyboard in the
; hands of its user.
; ==============================================================================

#Requires AutoHotkey v2.0

_SLFT_Paused(Work) {
	Suspend(true)
	try return Work.Call()
	finally Suspend(false)
}

_SLFT_KeyNames() {
	AssertEqual("[['LCtrl'], [''], ['LCtrl', 'LShift']]", KCX_Told([_TH_SyntheticKeyList("LCtrl"), _TH_SyntheticKeyList(""), _TH_SyntheticKeyList(["LCtrl", "", "LShift", "LCtrl"])]))
	AssertEqual("LCtrl+LShift LAlt ", _TH_SyntheticKeyLabel(["LCtrl", "LShift"]) . " " . _TH_SyntheticKeyLabel("LAlt") . " " . _TH_SyntheticKeyLabel([]))
	AssertEqual("[['LCtrl', 'LWin'], [], []]", KCX_Told([_TH_HoldMembersBesides(["LCtrl", "RAlt", "LWin"], "RAlt"), _TH_HoldMembersBesides("RAlt", "RAlt"), _TH_HoldMembersBesides("", "RAlt")]))
	for Key, Mask in Map("LAlt", "mask ", "RAlt", "mask ", "LWin", "mask ", "LCtrl", "", "SC138", "")
		AssertEqual("1 | " . Mask . "| ", KTX_Play(0, _TH_MaskMenuModifierRelease.Bind(["LShift", Key])), Key . " released")
	AssertEqual("0 | | ", KTX_Play({ Doors: Map("TextSendMenuMask", false) }, _TH_MaskMenuModifierRelease.Bind("LAlt")), "a mask that cannot be sent is told")
	AssertEqual("001", _TH_KeysIncludeAltGr([]) . _TH_KeysIncludeAltGr(["LCtrl"]) . _TH_KeysIncludeAltGr(["LCtrl", KS_AltGrKeyName()]))
}
Test("synthetic lifts: the members of a hold are named one by one", _SLFT_KeyNames)

_SLFT_PhysicalRelease() {
	Lift := TapHoldReleasePhysicalKey.Bind("LCtrl")
	AssertEqual("1 | -LCtrl! | ", KTX_Play(0, Lift), "the passed-through key is lifted before its tap")
	AssertEqual("0 | -LCtrl?! E<Pass-through physical release failed for 'LCtrl' (physical release); tap action suppressed.> | ", KTX_Play({ Refused: "1" }, Lift), "a refused lift suppresses the tap")
	AssertEqual("0 | D<Not releasing pass-through physical 'LCtrl' (active synthetic owner).> | LCtrl", KTX_Play({ Held: "LCtrl" }, Lift), "a key another hold needs stays down")
	AssertEqual("1 | -LCtrl! | ", KTX_Play({ Pending: "LCtrl" }, Lift), "an owed release is settled")
	AssertEqual("0 | -LCtrl?! -LCtrl?! -LCtrl?! E<Pass-through physical release failed for 'LCtrl' (pending synthetic release); tap action suppressed.> | owed LCtrl", KTX_Play({ Pending: "LCtrl", Refused: "1 2 3" }, Lift), "or still owed")
	AssertEqual("0 | D<Not releasing pass-through physical 'LCtrl' (suspended).> | LCtrl", KTX_Play({ Held: "LCtrl" }, () => _SLFT_Paused(Lift)), "nothing is lifted while paused")
	AssertEqual("0 | E<Cannot release an empty pass-through physical key.> | ", KTX_Play(0, TapHoldReleasePhysicalKey.Bind("")), "no key to lift")
}
Test("synthetic lifts: a passed-through key goes up before its tap", _SLFT_PhysicalRelease)

_SLFT_AroundAnOutput() {
	global _TH_SyntheticHeldKeys
	Lift := TapHoldSendWithKeyUp.Bind("RAlt", () => "sent")
	AssertEqual("'sent' | | ", KTX_Play(0, Lift), "a key nobody holds needs no lift")
	AssertEqual("'sent' | mask -RAlt +RAlt! | RAlt", KTX_Play({ Held: "RAlt" }, Lift), "one a tap-hold holds is given back to it")
	AssertEqual("'sent' | mask -RAlt | owed RAlt", KTX_Play({ Pending: "RAlt" }, Lift), "one owed a release is lifted for good")
	AssertEqual("'sent' | mask -RAlt +RAlt! | ", KTX_Play({ Down: "RAlt RAlt/P" }, Lift), "one the user holds is given back to them")
	AssertEqual("'sent' | mask -RAlt | ", KTX_Play({ Down: "RAlt" }, Lift), "one only the system thinks down is not")
	AssertEqual("0 | mask -RAlt? E<Could not lift 'RAlt' before an output; the output was not sent.> | RAlt", KTX_Play({ Held: "RAlt", Refused: "1" }, Lift), "with no lift there is no output")
	AssertEqual("'sent' | E<Menu mask before lifting 'RAlt' could not be sent.> -RAlt +RAlt! | RAlt", KTX_Play({ Held: "RAlt", Doors: Map("TextSendMenuMask", false) }, Lift), "a mask that failed is told and changes nothing")
	AssertEqual("'sent' | mask -RAlt | ", KTX_Play({ Held: "RAlt" }, TapHoldSendWithKeyUp.Bind("RAlt", () => (_TH_SyntheticHeldKeys.Delete("RAlt"), "sent"))),
		"a hold that ended meanwhile is not started again")
	AssertEqual("'sent' | mask -RAlt +RAlt! | RAlt", KTX_Play({ Held: "RAlt" }, TapHoldSendWithOwnedKeyUp.Bind("RAlt", () => "sent")), "a modifier the driver holds")
	AssertEqual("'sent' | | ", KTX_Play({ Down: "RAlt RAlt/P" }, TapHoldSendWithOwnedKeyUp.Bind("RAlt", () => "sent")), "is the only kind a plain Send does not lift")
}
Test("synthetic lifts: an output runs with the key up, then the key goes back to its holder", _SLFT_AroundAnOutput)

; A key given back while its holder changes during the press.
_SLFT_GivesBack() {
	global _TH_SyntheticHeldKeys
	Back := (UserHeld := unset) => TapHoldRestoreLiftedKey.Bind("LAlt", UserHeld?)
	Scene(Setup, Then) {
		Setup := KTX_Scene(Setup), Setup.During := Map(1, Then.Bind(Setup))
		return Setup
	}
	Release := (Scene, Transition) => (_TH_SyntheticHeldKeys.Clear(), 0)
	AssertEqual("1 | | ", KTX_Play({ Down: "LAlt/P" }, Back()), "a key nobody held is not pressed")
	AssertEqual("1 | | ", KTX_Play({ Down: "" }, Back(true)), "nor one its user let go")
	AssertEqual("1 | +LAlt! | ", KTX_Play({ Down: "LAlt/P" }, Back(true)), "one its user still holds is")
	AssertEqual("1 | +LAlt! | LAlt", KTX_Play({ Held: "LAlt" }, Back()), "so is one a hold still owns")
	AssertEqual("0 | +LAlt?! E<Restoring 'LAlt' after an output was not acknowledged; any unowned attempted Down was reconciled through the synthetic release owner.> | LAlt", KTX_Play({ Held: "LAlt", Refused: "1" }, Back()), "a refused press is told")
	AssertEqual("1 | +LAlt! -LAlt! | ", KTX_Play(Scene({ Held: "LAlt" }, Release), Back()), "a hold that ends during the press takes its key up again")
	AssertEqual("0 | +LAlt! -LAlt?! -LAlt?! -LAlt?! E<Could not balance restoration of 'LAlt' after its holder released it; the exact Up remains pending for retry.> | owed LAlt", KTX_Play(Scene({ Held: "LAlt", Refused: "2 3 4" }, Release), Back()), "or owes it")
	AssertEqual("1 | +LAlt! | ", KTX_Play(Scene({ Held: "LAlt", Down: "LAlt/P" }, Release), Back(true)), "unless the user holds it too")
	AssertEqual("1 | +LAlt! | ", KTX_Play(Scene({ Held: "LAlt" }, (Scene, Transition) => (_TH_SyntheticHeldKeys.Clear(), Scene.Down := "LAlt/P")), Back()),
		"or takes it meanwhile")
	AssertEqual("1 | +LAlt! -LAlt! | ", KTX_Play(Scene({ Held: "LAlt", Down: "LAlt/P" }, Release), Back()), "a press the driver swallowed does not keep it down")
	AssertEqual("0 | +LAlt?! -LAlt! E<Restoring 'LAlt' after an output was not acknowledged; any unowned attempted Down was reconciled through the synthetic release owner.> | ", KTX_Play(Scene({ Held: "LAlt", Refused: "1" }, (Scene, Transition) => (_TH_SyntheticHeldKeys.Clear(), Transition.AttemptedKey := "LAlt")), Back()),
		"a refused press that may have gone down is taken up")
	AssertEqual("0 | +LAlt?! E<Restoring 'LAlt' after an output was not acknowledged; any unowned attempted Down was reconciled through the synthetic release owner.> | ", KTX_Play(Scene({ Held: "LAlt", Refused: "1" }, Release), Back()), "one that never left is not")
	AssertEqual("0 | +LAlt?! -LAlt?! -LAlt?! -LAlt?! E<Could not balance restoration of 'LAlt' after its holder released it; the exact Up remains pending for retry.> | owed LAlt", KTX_Play(Scene({ Held: "LAlt", Refused: "1 2 3 4" }, (Scene, Transition) => (_TH_SyntheticHeldKeys.Clear(), Transition.AttemptedKey := "LAlt")), Back()),
		"and stays owed when it cannot be")
}
Test("synthetic lifts: a lifted key goes back only to who holds it now", _SLFT_GivesBack)

_SLFT_ReleaseUnlessOwned() {
	Release := TapHoldReleaseUnlessOwned.Bind("LAlt")
	AssertEqual("1 | | LAlt", KTX_Play({ Held: "LAlt" }, Release), "its owner will release it")
	AssertEqual("1 | -LAlt! | ", KTX_Play({ Pending: "LAlt" }, Release), "an owed release is settled")
	AssertEqual("1 | -LAlt! | ", KTX_Play(0, Release), "a key left down goes up")
	AssertEqual("0 | -LAlt?! E<Could not release 'LAlt'.> | ", KTX_Play({ Refused: "1" }, Release), "a refusal is told")
	AssertEqual("'LAlt mine' | | ", KTX_Play(0, TapHoldReleaseUnlessOwned.Bind("LAlt", (Name) => Name . " mine")), "by the sender given")
	AssertEqual("1 | -LAlt! | ", KTX_Play({ Pending: "LAlt" }, TapHoldReleaseUnlessOwned.Bind("LAlt", (Name) => Name . " mine")), "but for an owed one")
}
Test("synthetic lifts: a key left down goes up unless a hold needs it", _SLFT_ReleaseUnlessOwned)

; The LCtrl left by an AltGr the driver released, in these circumstances.
_SLFT_Stray(Setup, Prepare := 0) {
	Setup := KTX_Scene(Setup)
	return KTX_World(Setup, () => (IsObject(Prepare) ? Prepare.Call() : 0, KTX_Tell(Setup, _TH_ReleaseStrayAltGrLCtrl)
		. " found " . _TH_AltGrFoundLCtrlDown))
}
_SLFT_StrayLCtrl() {
	global _TH_AltGrFoundLCtrlDown, _TH_AltGrLCtrlOwners
	AssertEqual("1 | -LCtrl! W<Released the LCtrl the synthetic AltGr left down; nothing owned it.> |  found 0", _SLFT_Stray({ Down: "LCtrl" }), "the LCtrl nobody owns goes up")
	AssertEqual("0 | -LCtrl?! E<The LCtrl the synthetic AltGr left down could not be released.> |  found 0", _SLFT_Stray({ Down: "LCtrl", Refused: "1" }), "or is reported")
	AssertEqual("1 | |  found 0", _SLFT_Stray({}), "with no LCtrl there is nothing to do")
	AssertEqual("1 | |  found 0", _SLFT_Stray({ Down: "LCtrl", Fake: false }), "nor on a layout that adds none")
	AssertEqual("1 | |  found 0", _SLFT_Stray({ Down: "LCtrl SC01D/P" }), "the user's own LCtrl stays")
	AssertEqual("1 | |  found 0", _SLFT_Stray({ Down: "LCtrl RAlt/P" }), "so does the one of their AltGr")
	AssertEqual("1 | | LCtrl found 0", _SLFT_Stray({ Down: "LCtrl", Held: "LCtrl" }), "one a hold presses")
	AssertEqual("1 | | owed LCtrl found 0", _SLFT_Stray({ Down: "LCtrl", Pending: "LCtrl" }), "one owed a release")
	AssertEqual("1 | |  found 0", _SLFT_Stray({ Down: "LCtrl" }, () => _TH_AltGrFoundLCtrlDown := true), "one that was there before the AltGr")
	AssertEqual("1 | |  found 0", _SLFT_Stray({ Down: "LCtrl" }, () => _TH_AltGrLCtrlOwners["left_ctrl"] := 1), "one lent to an AltGr")
	AssertEqual("1 | | RAlt found 1", _SLFT_Stray({ Down: "LCtrl", Held: "RAlt" }, () => _TH_AltGrFoundLCtrlDown := true), "while AltGr is held nothing is decided")
	AssertEqual("1 | | owed RAlt found 1", _SLFT_Stray({ Down: "LCtrl", Pending: "RAlt" }, () => _TH_AltGrFoundLCtrlDown := true), "nor while its release is owed")
}
Test("synthetic lifts: the LCtrl an AltGr of the driver leaves behind goes up", _SLFT_StrayLCtrl)

_SLFT_AltGrHold() {
	Scene := KTX_Scene({ During: Map(1, (Transition) => Scene.Down := "LCtrl") })
	KTX_World(Scene, _SLFT_AltGrHoldBody.Bind(Scene))
}
_SLFT_AltGrHoldBody(Scene) {
	global _TH_AltGrFoundLCtrlDown
	AssertEqual("1 | +RAlt! D<Synthetic Down acquired for key(s) 'RAlt'.> | RAlt", KTX_Tell(Scene, () => TapHoldSyntheticKeyDown("RAlt")), "a hold presses AltGr, and Windows adds a LCtrl")
	Owner := TapHoldNewOwner(), Owner.Held := true
	AssertEqual("1 | -RAlt! D<Synthetic Up proven for key(s) 'RAlt'.> -LCtrl! W<Released the LCtrl the synthetic AltGr left down; nothing owned it.> | ", KTX_Tell(Scene, () => TapHoldSyntheticKeyUp("RAlt", Owner)), "its release takes that LCtrl with it")
	Scene.Down := "LCtrl", Scene.Sends := 1
	AssertEqual("1 | +RAlt! D<Synthetic Down acquired for key(s) 'RAlt'.> -RAlt! D<Synthetic Up proven for key(s) 'RAlt'.> | ", KTX_Tell(Scene, () => (TapHoldSyntheticKeyDown("RAlt"), TapHoldSyntheticKeyUp("RAlt"))), "but not a LCtrl that was down before")
	AssertEqual("0", _TH_AltGrFoundLCtrlDown, "and the next AltGr asks again")
	Scene.Down := "LCtrl", Scene.Refused := "5"
	Refused := TapHoldNewOwner(), Refused.Held := true
	AssertEqual("0 | -RAlt! D<Synthetic Up proven for key(s) 'RAlt'.> -LCtrl?! E<The LCtrl the synthetic AltGr left down could not be released.> | ", KTX_Tell(Scene, () => TapHoldSyntheticKeyUp("RAlt", Refused)), "a LCtrl that stays is a release that failed")
	AssertEqual("1 0", Owner.ReleaseOk . " " . Refused.ReleaseOk, "for its owner too")
	AssertEqual("1 | +LShift! D<Synthetic Down acquired for key(s) 'LShift'.> -LShift! D<Synthetic Up proven for key(s) 'LShift'.> | ", KTX_Tell(Scene, () => (TapHoldSyntheticKeyDown("LShift"), TapHoldSyntheticKeyUp("LShift"))), "another modifier leaves LCtrl alone")
	Scene.Refused := "", Scene.Down := "LCtrl"
	KTX_Tell(Scene, () => TapHoldSyntheticKeyDown("RAlt"))
	Scene.Down := ""
	AssertEqual("1 | +LShift! D<Synthetic Down acquired for key(s) 'LShift'.> -LShift! D<Synthetic Up proven for key(s) 'LShift'.> | RAlt", KTX_Tell(Scene, () => (TapHoldSyntheticKeyDown("LShift"), TapHoldSyntheticKeyUp("LShift"))), "a hold under that AltGr")
	AssertEqual(1, _TH_AltGrFoundLCtrlDown, "does not forget whose LCtrl it found")
	Scene.Down := "LCtrl", _TH_AltGrFoundLCtrlDown := false, Scene.Refused := (Scene.Sends + 2) . ""
	AssertEqual("0 | -RAlt! D<Synthetic Up proven for key(s) 'RAlt'.> -LCtrl?! E<The LCtrl the synthetic AltGr left down could not be released.> | ", KTX_Tell(Scene, () => TapHoldSyntheticKeyUp("RAlt")), "with no owner to tell, the answer alone says it")
}
Test("synthetic lifts: an AltGr hold leaves no LCtrl behind", _SLFT_AltGrHold)
