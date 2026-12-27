; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_hold_handback.ahk

; ==============================================================================
; MODULE: Hold Handback
; DESCRIPTION:
; On a standard AltGr layout every AltGr press starts with a LCtrl of its own.
; A left Ctrl tap-hold that takes it must give it back the moment the AltGr
; shows itself, and lend that AltGr a LCtrl until it comes up. Around it, the
; rules of ownership: one owner per key, and nothing done for an owner of
; before a pause.
; ==============================================================================

#Requires AutoHotkey v2.0

_HHBK_Raises(Message) {
	throw Error(Message)
}

_HHBK_Claims() {
	KTX_World(KTX_Scene(), _HHBK_ClaimsBody)
}
_HHBK_ClaimsBody() {
	global _TH_OwnedPresses
	Doors := Map("TapDanceOnSuppressedKey", 0, "HomeRowOnOtherKey", 0)
	AssertEqual("'' | TapDanceOnSuppressedKey('tab') HomeRowOnOtherKey('tab')", KCX_Play(Doors, _TapHoldClaimPress.Bind("tab")), "a claimed press is told to the tap dance and the home row")
	KCX_Watch(Doors, (*) => _TapHoldClaimPress("tab"))
	AssertEqual("1 2 0", TapHoldPressIsOwned("tab") . " " . _TH_OwnedPresses["tab"] . " " . TapHoldPressIsOwned("enter"))
	_TapHoldEndPressClaim("tab")
	AssertEqual("1 1", TapHoldPressIsOwned("tab") . " " . _TH_OwnedPresses["tab"], "one owner is left")
	_TapHoldEndPressClaim("tab")
	AssertEqual(0, TapHoldPressIsOwned("tab"), "none is")
	AssertEqual("Error of _TapHoldEndPressClaim: Ending a tap-hold press claim that was never made. [tab]", KCX_Raised(_TapHoldEndPressClaim, "tab"), "a claim ended twice is a fault")
	_TH_OwnedPresses := unset
	AssertEqual(0, TapHoldPressIsOwned("tab"), "before the driver has started, no press is owned")
}
Test("hold handback: a press is claimed by as many owners as it has", _HHBK_Claims)

_HHBK_Publishing() {
	KTX_World(KTX_Scene(), _HHBK_PublishingBody)
}
_HHBK_PublishingBody() {
	global _TH_OwnedModifiers, _TH_ModifierOwners, _TH_SyntheticEpoch
	Owner := TapHoldNewOwner(), Rival := TapHoldNewOwner(), Closed := TapHoldNewOwner(), Closed.Closed := true
	Publish := (Who, ModKey := "LCtrl") => _TapHoldPublishModifierOwner("tab", ModKey, Who)
	AssertEqual("1 1 LCtrl 1", Publish(Owner) . " " . Owner.Held . " " . _TH_OwnedModifiers["tab"] . " " . (_TH_ModifierOwners["tab"] == Owner), "the first owner")
	AssertEqual("1 LAlt", Publish(Owner, "LAlt") . " " . _TH_OwnedModifiers["tab"], "may publish again")
	AssertEqual("0 0 LAlt", Publish(Rival) . " " . Rival.Held . " " . _TH_OwnedModifiers["tab"], "a second one may not")
	AssertEqual("0", Publish(Closed), "nor one that ended")
	Owner.Closed := true
	AssertEqual("0", Publish(Owner), "the first one included")
	Owner.Retracted := true
	AssertEqual("1", Publish(Owner), "unless its hold was only handed back")
	Closed.Retracted := true
	AssertEqual("0", Publish(Closed), "and is still the one of that key")
	_TH_ModifierOwners.Delete("tab")
	AssertEqual("0", Publish(Owner), "which is gone here")
	_TH_ModifierOwners["tab"] := Rival, _TH_SyntheticEpoch += 1
	AssertEqual("0 1", Publish(Rival) . " " . Publish(TapHoldNewOwner()), "an owner from before a pause gives way")
	Suspend(true)
	try AssertEqual("0", Publish(_TH_ModifierOwners["tab"]), "nothing is published while paused")
	finally Suspend(false)
	AssertEqual("0 0", TapHoldOwnerCurrent(0) . " " . TapHoldOwnerCurrent(Owner), "no owner, or one of before, has no authority")
	_TH_SyntheticEpoch := unset
	AssertEqual("0", TapHoldOwnerCurrent(Rival), "nor has any before the driver has started")
}
Test("hold handback: a key has one owner at a time", _HHBK_Publishing)

_HHBK_OwnedRelease() {
	KTX_World(KTX_Scene(), _HHBK_OwnedReleaseBody)
}
_HHBK_OwnedReleaseBody() {
	global _TH_SyntheticEpoch, _TH_TabAltOwner
	Scene := KTX_Scene({ Held: "LAlt" })
	AssertEqual("1 | mask! -LAlt! D<Synthetic Up proven for key(s) 'LAlt'.> | ", KTX_Tell(Scene, _TapHoldReleaseOwnedModifier.Bind("LAlt")), "a menu key is masked before it goes up")
	Scene.Doors["TextSendMenuMask"] := false
	AssertEqual("1 | E<Menu mask before releasing 'LAlt+LCtrl' could not be sent.> -LAlt! -LCtrl! D<Synthetic Up proven for key(s) 'LAlt+LCtrl'.> | ", KTX_Tell(Scene, _TapHoldReleaseOwnedModifier.Bind(["LAlt", "LCtrl"])), "a mask that failed is told, and the key goes up")
	Owner := TapHoldNewOwner(), Owner.Held := true
	_TH_TabAltOwner := Owner
	AssertEqual("1 | mask! -LAlt! D<Synthetic Up proven for key(s) 'LAlt'.> | ", KTX_Tell(KTX_Scene(), _TapHoldReleaseTabAltOwner), "the Alt that Tab holds goes up once")
	AssertEqual("1 | | ", KTX_Tell(KTX_Scene(), _TapHoldReleaseTabAltOwner), "and its answer is remembered")
	Owner.ReleaseOk := false
	AssertEqual("0 | | ", KTX_Tell(KTX_Scene(), _TapHoldReleaseTabAltOwner), "whatever it was")
	Fresh := TapHoldNewOwner(), Fresh.Held := true, _TH_TabAltOwner := Fresh, _TH_SyntheticEpoch += 1
	AssertEqual("0 | | ", KTX_Tell(KTX_Scene(), _TapHoldReleaseTabAltOwner), "an owner of before a pause sends not even the mask")
	_TH_TabAltOwner := 0
	AssertEqual("0 | | ", KTX_Tell(KTX_Scene(), _TapHoldReleaseTabAltOwner), "with no such hold there is nothing to release")
}
Test("hold handback: an owned modifier goes up once, masked when it opens a menu", _HHBK_OwnedRelease)

_HHBK_Retracts() {
	KTX_World(KTX_Scene(), _HHBK_RetractsBody)
}
; A left Ctrl held as Shift, published for Owner.
_HHBK_Hold(KeyId := "left_ctrl", ModKey := "LShift") {
	Owner := TapHoldNewOwner(), Owner.KeyId := KeyId
	KTX_Tell(KTX_Scene(), () => TapHoldSyntheticKeyDown(ModKey, Owner))
	return Owner
}
_HHBK_RetractsBody() {
	global _TH_ModifierOwners, _TH_OwnedModifiers, _TH_RetractedOwners, _TH_SyntheticEpoch
	Retract := (KeyId, Expected := 0, Setup := 0) => KTX_Tell(KTX_Scene(Setup), () => TapHoldRetractOwnedModifier(KeyId, Expected))
	AssertEqual("0 | | ", Retract("left_ctrl"), "no hold to hand back")
	Owner := _HHBK_Hold(), Rival := TapHoldNewOwner()
	AssertEqual("0 | | LShift", Retract("left_ctrl", Rival), "not another owner's")
	AssertEqual("1 | -LShift! D<Synthetic Up proven for key(s) 'LShift'.> | ", Retract("left_ctrl", Owner), "the hold goes up at once")
	AssertEqual("1 1", Owner.Retracted . " " . (_TH_RetractedOwners["left_ctrl"] == Owner), "and its owner is told")
	AssertEqual("0 | | ", Retract("left_ctrl"), "once")
	AssertEqual("0 1", _TH_TakeRetractedOwner("left_ctrl", Rival) . " " . _TH_RetractedOwners.Count, "another owner is not told")
	AssertEqual("1 0 0", _TH_TakeRetractedOwner("left_ctrl", Owner) . " " . _TH_RetractedOwners.Count . " " . _TH_TakeRetractedOwner("left_ctrl"), "it is, once")
	Stuck := _HHBK_Hold("tab", "LAlt")
	AssertEqual("1 | mask! -LAlt?! -LAlt?! -LAlt?! E<Synthetic release remains pending for 'LAlt' after bounded retries.> E<Could not hand back the hold of 'tab'.> | owed LAlt", Retract("tab", , { Refused: "1 2 3" }), "a hold that stays down is told, and still handed back")
	AssertEqual("1", _TH_TakeRetractedOwner("tab"), "to whoever asks")
	Late := _HHBK_Hold("enter", "LCtrl"), _TH_SyntheticEpoch += 1
	AssertEqual("0 | | LCtrl owed LAlt", Retract("enter"), "a hold of before a pause is not")
	for Table in [_TH_ModifierOwners, _TH_OwnedModifiers] {
		_HHBK_Hold("space", "LWin"), Table.Delete("space")
		AssertEqual("0", SubStr(Retract("space"), 1, 1), "nor one that is no longer published")
	}
}
Test("hold handback: a hold is handed back once, to its own owner", _HHBK_Retracts)

; The authority of an owner is judged where nothing can interrupt it.
_HHBK_JudgedUndisturbed() {
	Outside := 0
	Judge(Owner) {
		Outside += A_IsCritical ? 0 : 1
		return IsObject(Owner) && Owner.Epoch == _TH_SyntheticEpoch
	}
	AssertEqual("1 | -LShift", SubStr(_HHBK_AltGr({ Down: "SC01D/P", Doors: Map("TapHoldOwnerCurrent", Judge) }, true), 1, 11), "the hold is handed back")
	AssertEqual(0, Outside, "a pause could land between the check and what it allows")
}
Test("hold handback: an owner is judged and served in one critical section", _HHBK_JudgedUndisturbed)

; What the RAlt of an AltGr press does to the left Ctrl hold.
_HHBK_AltGr(Setup, AsAltGr, Prepare := 0) {
	global _TH_AltGrPresses, _TH_AltGrLCtrlOwners
	Setup := KTX_Scene(Setup)
	if !Setup.Doors.Has("TapDanceLendLCtrlToAltGr")
		Setup.Doors["TapDanceLendLCtrlToAltGr"] := false
	return KTX_World(Setup, () => (_HHBK_Hold(), IsObject(Prepare) ? Prepare.Call(Setup) : 0, Setup.Sends := 0,
		KTX_Tell(Setup, () => TapHoldAltGrTakesItsLCtrl(AsAltGr)) . " | " . (_TH_AltGrPresses.Has("left_ctrl") ? "its press" : "no press")
		. (_TH_AltGrPresses.Get("left_ctrl", 1) ? "" : " (no)") . ", " . _TH_AltGrLCtrlOwners.Count . " lent"))
}
_HHBK_AltGrTakesItsLCtrl() {
	global _TH_OwnedModifiers, _TH_ModifierOwners, _TH_SyntheticEpoch, _TH_AltGrLCtrlOwners
	Down := { Down: "SC01D/P" }
	AssertEqual("1 | -LShift! D<Synthetic Up proven for key(s) 'LShift'.> +LCtrl! D<Synthetic Down acquired for key(s) 'LCtrl'.> | LCtrl | its press, 1 lent", _HHBK_AltGr(Down, true), "the hold goes up and AltGr gets a LCtrl")
	AssertEqual("1 | -LShift! D<Synthetic Up proven for key(s) 'LShift'.> |  | its press, 0 lent", _HHBK_AltGr(Down, false), "an AltGr held as something else needs none")
	AssertEqual("0 | | LShift | no press, 0 lent", _HHBK_AltGr({}, true), "no LCtrl came with this AltGr")
	AssertEqual("0 | | LShift | no press, 0 lent", _HHBK_AltGr({ Down: "SC01D/P", Fake: false }, true), "nor does it on this layout")
	AssertEqual("1 | | LShift | its press, 0 lent", _HHBK_AltGr({ Down: "SC01D/P", Doors: Map("TapDanceLendLCtrlToAltGr", true) }, true), "a tap dance may lend it instead")
	AssertEqual("1 | | LShift | its press, 0 lent", _HHBK_AltGr(Down, true, (*) => _TH_OwnedModifiers.Clear()), "a left Ctrl that holds nothing has nothing to give")
	AssertEqual("1 | | LShift | its press, 0 lent", _HHBK_AltGr(Down, true, (*) => _TH_ModifierOwners.Clear()), "nor one nobody owns")
	AssertEqual("1 | | LShift | its press, 0 lent", _HHBK_AltGr(Down, true, (*) => _TH_SyntheticEpoch += 1), "nor one of before a pause")
	AssertEqual("1 | -LShift! D<Synthetic Up proven for key(s) 'LShift'.> |  | its press, 1 lent", _HHBK_AltGr(Down, true, (*) => _TH_AltGrLCtrlOwners["left_ctrl"] := 1), "one LCtrl is lent at a time")
	AssertEqual("1 | -LShift! D<Synthetic Up proven for key(s) 'LShift'.> +LCtrl?! E<Synthetic Down transaction failed for 'LCtrl' — no ownership counts were published.> |  | its press, 0 lent", _HHBK_AltGr({ Down: "SC01D/P", Refused: "2" }, true), "a LCtrl that could not be pressed is not lent")
}
Test("hold handback: an AltGr takes back the LCtrl a tap-hold took from it", _HHBK_AltGrTakesItsLCtrl)

_HHBK_PausedDuringTheHandback() {
	global _TH_SyntheticEpoch, _TH_ModifierOwners
	Down := "SC01D/P"
	Retire := (*) => (_TH_SyntheticEpoch += 1, false)
	AssertEqual("1 | | LShift | its press, 0 lent", _HHBK_AltGr({ Down: Down, Doors: Map("TapDanceLendLCtrlToAltGr", Retire) }, true), "a pause while the tap dance is asked")
	AssertEqual("1 | -LShift! D<Synthetic Up proven for key(s) 'LShift'.> |  | its press, 0 lent", _HHBK_AltGr({ Down: Down, During: Map(1, Retire) }, true), "a pause while the hold goes up")
	AssertEqual("1 | -LShift! D<Synthetic Up proven for key(s) 'LShift'.> |  | its press, 0 lent", _HHBK_AltGr({ Down: Down, During: Map(1, (*) => _TH_ModifierOwners.Clear()) }, true), "a hold that ends then")
	AssertEqual("1 | -LShift! D<Synthetic Up proven for key(s) 'LShift'.> |  | its press, 0 lent", _HHBK_AltGr({ Down: Down, During: Map(1, (*) => _TH_ModifierOwners["left_ctrl"] := TapHoldNewOwner()) }, true), "a hold replaced then")
	AssertEqual("1 | -LShift! D<Synthetic Up proven for key(s) 'LShift'.> +LCtrl! D<Synthetic Down acquired for key(s) 'LCtrl'.> | LCtrl | its press, 0 lent", _HHBK_AltGr({ Down: Down, During: Map(2, Retire) }, true), "a pause while LCtrl goes down")
	Pauses := (Scene) => Scene.DefineProp("KeyIsDown", { Call: (Self, Name, Mode) => (Suspend(true), 1) })
	try AssertEqual("1 | | LShift | no press, 0 lent", _HHBK_AltGr({ Down: Down }, true, Pauses), "a pause before anything")
	finally Suspend(false)
}
Test("hold handback: a pause during the handback stops it where it is", _HHBK_PausedDuringTheHandback)

_HHBK_LentLCtrlEnds() {
	KTX_World(KTX_Scene(), _HHBK_LentLCtrlEndsBody)
}
_HHBK_LentLCtrlEndsBody() {
	global _TH_AltGrLCtrlOwners
	Parent := TapHoldNewOwner(), Lent := TapHoldNewOwner(), Lent.Parent := Parent
	End := (KeyId, Expected := 0) => KTX_Tell(KTX_Scene(), () => _TH_ReleaseAltGrLCtrl(KeyId, Expected))
	AssertEqual("1 | | ", End("left_ctrl"), "with nothing lent there is nothing to end")
	KTX_Tell(KTX_Scene(), () => TapHoldSyntheticKeyDown("LCtrl", Lent)), _TH_AltGrLCtrlOwners["left_ctrl"] := Lent
	AssertEqual("1 | | LCtrl", End("left_ctrl", TapHoldNewOwner()), "another press does not end it")
	AssertEqual("1 | -LCtrl! D<Synthetic Up proven for key(s) 'LCtrl'.> | ", End("left_ctrl", Parent), "the press it was lent for does")
	AssertEqual(0, _TH_AltGrLCtrlOwners.Count)
	Again := TapHoldNewOwner()
	KTX_Tell(KTX_Scene(), () => TapHoldSyntheticKeyDown("LCtrl", Again)), _TH_AltGrLCtrlOwners["left_ctrl"] := Again
	AssertEqual("1 | -LCtrl! D<Synthetic Up proven for key(s) 'LCtrl'.> | ", End("left_ctrl"), "as does whoever names none")
}
Test("hold handback: the lent LCtrl ends with the press it was lent for", _HHBK_LentLCtrlEnds)

_HHBK_AltGrIsSeen() {
	KTX_World(KTX_Scene(), _HHBK_AltGrIsSeenBody)
}
_HHBK_AltGrIsSeenBody() {
	global _TH_AltGrPresses
	Doors := Map("TapHoldAltGrTakesItsLCtrl", 1, "AltGrKeyIsAltGr", "role")
	AssertEqual("'' | AltGrKeyIsAltGr() TapHoldAltGrTakesItsLCtrl('role')", KCX_Play(Doors, TapHoldTrackAltGrLCtrl.Bind(0xA5, 0x138)), "an AltGr key-down")
	AssertEqual("'' |", KCX_Play(Doors, TapHoldTrackAltGrLCtrl.Bind(0xA2, 0x1D)), "any other key")
	Record := () => KCX_Play(Map("UpdateLastSentCharacter", 0), TapHoldRecordLCtrlPress)
	AssertEqual("'' | UpdateLastSentCharacter('LControl')", Record(), "a real LCtrl press ends the word being typed")
	_TH_AltGrPresses["left_ctrl"] := true
	AssertEqual("'' |", Record(), "one that was AltGr's does not")
	AssertEqual("'' | UpdateLastSentCharacter('LControl')", Record(), "and it is asked once")
}
Test("hold handback: an AltGr press is told apart from a left Ctrl", _HHBK_AltGrIsSeen)

; The whole of one press: the LCtrl lent to AltGr ends with the left Ctrl press.
_HHBK_WholePress() {
	Scene := KTX_Scene({ Down: "SC01D/P", Doors: Map("TapDanceLendLCtrlToAltGr", false) })
	KTX_World(Scene, _HHBK_WholePressBody.Bind(Scene))
}
_HHBK_WholePressBody(Scene) {
	Owner := _HHBK_Hold()
	KTX_Tell(Scene, () => TapHoldAltGrTakesItsLCtrl(true))
	AssertEqual("1 | | LCtrl", KTX_Tell(Scene, () => _TH_ReleaseAltGrLCtrl("left_ctrl", TapHoldNewOwner())), "not with another press")
	AssertEqual("1 | -LCtrl! D<Synthetic Up proven for key(s) 'LCtrl'.> | ", KTX_Tell(Scene, () => _TH_ReleaseAltGrLCtrl("left_ctrl", Owner)), "with its own")
}
Test("hold handback: AltGr's LCtrl ends with the press it came with", _HHBK_WholePress)
