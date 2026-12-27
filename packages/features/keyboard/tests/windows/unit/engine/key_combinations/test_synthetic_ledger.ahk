; packages/features/keyboard/tests/windows/unit/engine/key_combinations/test_synthetic_ledger.ahk

; ==============================================================================
; MODULE: Synthetic Modifier Ledger
; DESCRIPTION:
; Which keys the driver holds down for a tap-hold, and who releases them. A key
; pressed twice goes up once, at the last release; a key the user holds is
; never lifted under them; a release that did not go through stays owed and is
; tried again before anything else, or the modifier would stay down for good.
; ==============================================================================

#Requires AutoHotkey v2.0

_SLED_Down(Key, Setup := 0, Owner := 0) => KTX_Play(Setup, TapHoldSyntheticKeyDown.Bind(Key, Owner))
_SLED_Up(Key, Setup := 0, Owner := 0) => KTX_Play(Setup, TapHoldSyntheticKeyUp.Bind(Key, Owner))
; The same work while the driver is paused.
_SLED_Paused(Work) {
	Suspend(true)
	try return Work.Call()
	finally Suspend(false)
}

_SLED_Presses() {
	AssertEqual("1 | +LCtrl! D<Synthetic Down acquired for key(s) 'LCtrl'.> | LCtrl", _SLED_Down("LCtrl"), "a key is pressed and held")
	AssertEqual("1 | +LCtrl+LShift! D<Synthetic Down acquired for key(s) 'LCtrl+LShift'.> | LCtrl LShift", _SLED_Down(["LCtrl", "", "LShift", "LCtrl"]), "a combination presses each of its keys once")
	AssertEqual("1 | +LShift! D<Synthetic Down acquired for key(s) 'LShift'.> | LCtrl:2 LShift", _SLED_Down(["LCtrl", "LShift"], { Held: "LCtrl" }), "a key already held is only counted")
	AssertEqual("1 | | LCtrl:3", _SLED_Down("LCtrl", { Held: "LCtrl:2" }), "and nothing is sent for it")
	for Empty in ["", [], [""]]
		AssertEqual("0 | E<Cannot arm an empty synthetic modifier — the hold resolver must return a key name.> | ", _SLED_Down(Empty), "no key to press")
	AssertEqual("0 | D<Not arming synthetic 'LCtrl' while the driver is suspended.> | ", _SLED_Paused(() => _SLED_Down("LCtrl")), "nothing is pressed while the driver is paused")
}
Test("synthetic ledger: a hold presses each of its keys once", _SLED_Presses)

_SLED_PressAfterAnOwedRelease() {
	AssertEqual("1 | -LCtrl! +LCtrl! D<Synthetic Down acquired for key(s) 'LCtrl'.> | LCtrl", _SLED_Down("LCtrl", { Pending: "LCtrl" }), "the owed release goes first")
	AssertEqual("1 | -LCtrl?! -LCtrl?! -LCtrl! +LCtrl! D<Synthetic Down acquired for key(s) 'LCtrl'.> | LCtrl", _SLED_Down("LCtrl", { Pending: "LCtrl", Refused: "1 2" }), "tried again when it is refused")
	AssertEqual("0 | -LCtrl?! -LCtrl?! -LCtrl?! E<Cannot arm synthetic 'LShift+LCtrl' because the prior release of 'LCtrl' is still pending.> | owed LCtrl", _SLED_Down(["LShift", "LCtrl"], { Pending: "LCtrl", Refused: "1 2 3" }), "and with no release proven nothing is pressed")
}
Test("synthetic ledger: a release owed is settled before a new press", _SLED_PressAfterAnOwedRelease)

_SLED_PressUnderTheUser() {
	AssertEqual("1 | +LCtrl+LShift! D<Synthetic Down acquired for key(s) 'LCtrl+LShift'.> | LCtrl LShift user's LCtrl", _SLED_Down(["LCtrl", "LShift"], { Down: "LCtrl LCtrl/P" }), "a key the user holds is known as theirs")
	AssertEqual("1 | +LCtrl! D<Synthetic Down acquired for key(s) 'LCtrl'.> | LCtrl", _SLED_Down("LCtrl", { Down: "LCtrl/P" }), "a press the driver swallowed is not theirs")
	AssertEqual("1 | +LCtrl! D<Synthetic Down acquired for key(s) 'LCtrl'.> | LCtrl", _SLED_Down("LCtrl", { Down: "LCtrl" }), "nor is a key only another program holds")
}
Test("synthetic ledger: a key the user already holds stays theirs", _SLED_PressUnderTheUser)

; A press of two keys the sender refuses, having sent Sent and tried Attempted.
_SLED_Refusal(Sent, Attempted, Setup := 0, RolledBack := "") {
	Scene := KTX_Scene(Setup)
	Report(Transition) {
		Transition.SentKeys := StrSplit(Sent, " "), Transition.AttemptedKey := Attempted
		if (RolledBack != "")
			Transition.RollbackFailedKeys := StrSplit(RolledBack, " ")
		if (Setup is Object) && Setup.HasOwnProp("Then")
			Scene.Down := Setup.Then
	}
	Scene.During[1] := Report, Scene.Refused := "1 " . Scene.Refused
	return KTX_Play(Scene, TapHoldSyntheticKeyDown.Bind(["LCtrl", "LShift"]))
}
_SLED_RefusedPress() {
	AssertEqual("0 | +LCtrl+LShift?! E<Synthetic Down transaction failed for 'LCtrl+LShift' — no ownership counts were published.> | ", _SLED_Refusal("", ""), "nothing was sent")
	AssertEqual("0 | +LCtrl+LShift?! -LShift! -LCtrl! E<Synthetic Down transaction failed for 'LCtrl+LShift' — no ownership counts were published.> | ", _SLED_Refusal("LCtrl", "LShift"), "what may have gone down goes up again, last first")
	AssertEqual("0 | +LCtrl+LShift?! -LShift! -LCtrl! E<Synthetic Down transaction failed for 'LCtrl+LShift' — no ownership counts were published.> | ", _SLED_Refusal("LCtrl", "LShift", 0, "LShift LAlt"), "once each, and no key that was not asked")
	AssertEqual("0 | +LCtrl+LShift?! -LShift?! -LShift?! -LShift?! -LCtrl! E<Synthetic Down transaction failed for 'LCtrl+LShift'; rollback remains release-pending for 'LShift'.> | owed LShift", _SLED_Refusal("LCtrl", "LShift", { Refused: "2 3 4" }), "a release that fails stays owed")
	AssertEqual("0 | +LCtrl+LShift?! E<Synthetic Down transaction failed for 'LCtrl+LShift' — no ownership counts were published.> | ", _SLED_Refusal("LCtrl", "", { Down: "LCtrl LCtrl/P" }), "a key the user holds is left down")
	AssertEqual("0 | +LCtrl+LShift?! -LCtrl! E<Synthetic Down transaction failed for 'LCtrl+LShift' — no ownership counts were published.> | ", _SLED_Refusal("LCtrl", "", { Down: "LCtrl LCtrl/P", Then: "" }), "unless they let it go meanwhile")
	AssertEqual("0 | +LCtrl+LShift?! E<Synthetic Down transaction failed for 'LCtrl+LShift' — no ownership counts were published.> | ", _SLED_Refusal("LCtrl", "", { Then: "LCtrl LCtrl/P" }), "a key they took meanwhile is theirs")
	AssertEqual("0 | +LCtrl+LShift?! -LCtrl! E<Synthetic Down transaction failed for 'LCtrl+LShift' — no ownership counts were published.> | ", _SLED_Refusal("LCtrl", "", { Down: "LCtrl/P", Then: "LCtrl LCtrl/P" }), "a press the driver swallowed is not")
	AssertEqual("0 | +LCtrl+LShift?! -LCtrl! E<Synthetic Down transaction failed for 'LCtrl+LShift' — no ownership counts were published.> | ", _SLED_Refusal("LCtrl", "", { Then: "LCtrl/P" }), "nor one the system never saw")
	AssertEqual("0 | +LCtrl+LShift?! -LCtrl! E<Synthetic Down transaction failed for 'LCtrl+LShift' — no ownership counts were published.> | ", _SLED_Refusal("LCtrl", "", { Down: "LCtrl LCtrl/P", Then: "LCtrl" }), "a key they let go, down by the driver's own press, goes up")
	AssertEqual("0 | +LCtrl+LShift?! -LShift! E<Synthetic Down transaction failed for 'LCtrl+LShift' — no ownership counts were published.> | ", _SLED_Refusal("", "", 0, "LShift"), "one the sender could not take back is taken back here")
}
Test("synthetic ledger: a refused press leaves nothing down but the user's keys", _SLED_RefusedPress)

; A sibling hold takes LCtrl while the refused press is being undone.
_SLED_SiblingDuringRefusal() {
	global _TH_SyntheticHeldKeys
	Take(Transition) {
		Transition.SentKeys := ["LCtrl"], _TH_SyntheticHeldKeys["LCtrl"] := 1
	}
	Scene := KTX_Scene({ Refused: "1", During: Map(1, Take) })
	AssertEqual("0 | +LCtrl?! E<Synthetic Down transaction failed for 'LCtrl' — no ownership counts were published.> | LCtrl", KTX_Play(Scene, TapHoldSyntheticKeyDown.Bind("LCtrl")), "the sibling keeps the key")
	Refused := false
	Late := KTX_Scene({ Refused: "1", During: Map(1, (Transition) => (Transition.SentKeys := ["LCtrl"], Refused := true)) })
	Late.DefineProp("KeyIsDown", { Call: (Self, Name, Mode) => (Refused ? _TH_SyntheticHeldKeys["LCtrl"] := 1 : 0, 0) })
	AssertEqual("0 | +LCtrl?! E<Synthetic Down transaction failed for 'LCtrl' — no ownership counts were published.> | LCtrl", KTX_Play(Late, TapHoldSyntheticKeyDown.Bind("LCtrl")), "even when it takes it at the last moment")
}
Test("synthetic ledger: a refused press never lifts a key another hold took", _SLED_SiblingDuringRefusal)

_SLED_Releases() {
	AssertEqual("1 | -LCtrl! D<Synthetic Up proven for key(s) 'LCtrl'.> | ", _SLED_Up("LCtrl", { Held: "LCtrl" }), "the last release lifts the key")
	AssertEqual("1 | -LShift! D<Synthetic Up proven for key(s) 'LShift'.> | LCtrl", _SLED_Up(["LCtrl", "LShift"], { Held: "LCtrl:2 LShift" }), "an earlier one only counts down")
	AssertEqual("1 | -LCtrl?! -LCtrl?! -LCtrl! D<Synthetic Up proven for key(s) 'LCtrl'.> | ", _SLED_Up("LCtrl", { Held: "LCtrl", Refused: "1 2" }), "it is tried three times")
	AssertEqual("0 | -LCtrl?! -LCtrl?! -LCtrl?! -LShift! D<Synthetic Up proven for key(s) 'LShift'.> E<Synthetic release remains pending for 'LCtrl' after bounded retries.> | owed LCtrl", _SLED_Up(["LCtrl", "LShift"], { Held: "LCtrl LShift", Refused: "1 2 3" }), "then stays owed, and the other keys still go up")
	AssertEqual("1 | -LCtrl! D<Synthetic Up proven for key(s) 'LCtrl'.> | ", _SLED_Up("LCtrl", { Pending: "LCtrl" }), "an owed release is settled")
	AssertEqual("0 | -LCtrl?! -LCtrl?! -LCtrl?! E<Synthetic release remains pending for 'LCtrl' after bounded retries.> | owed LCtrl", _SLED_Up("LCtrl", { Pending: "LCtrl", Refused: "1 2 3" }), "or stays owed")
	AssertEqual("1 | -LCtrl! D<Synthetic Up proven for key(s) 'LCtrl'.> | ", _SLED_Up("LCtrl"), "a key nobody recorded is lifted all the same")
	AssertEqual("0 | -LCtrl?! -LCtrl?! -LCtrl?! E<Synthetic release remains pending for 'LCtrl' after bounded retries.> | owed LCtrl", _SLED_Up("LCtrl", { Refused: "1 2 3" }), "and owed when that fails")
	for Empty in ["", [], [""]]
		AssertEqual("0 | E<Cannot release an empty synthetic modifier — the hold resolver must return a key name.> | ", _SLED_Up(Empty), "no key to release")
}
Test("synthetic ledger: a key goes up at its last release, or is owed", _SLED_Releases)

_SLED_ReleasesUnderTheUser() {
	AssertEqual("1 | | ", _SLED_Up("LCtrl", { Held: "LCtrl", User: "LCtrl", Down: "LCtrl/P" }), "the user still holds it: their release will lift it")
	AssertEqual("1 | -LCtrl! D<Synthetic Up proven for key(s) 'LCtrl'.> | ", _SLED_Up("LCtrl", { Held: "LCtrl", User: "LCtrl", Down: "LCtrl" }), "they let it go: the driver lifts it")
	AssertEqual("1 | -LCtrl! D<Synthetic Up proven for key(s) 'LCtrl'.> | ", _SLED_Up("LCtrl", { Held: "LCtrl", Down: "LCtrl/P" }), "a key they never held before the hold is the driver's")
}
Test("synthetic ledger: a key is never lifted under the user who holds it", _SLED_ReleasesUnderTheUser)

_SLED_PausedReleases() {
	AssertEqual("0 | -LShift! D<Not releasing untracked synthetic 'LCtrl' while the driver is suspended.> D<Synthetic Up proven for key(s) 'LShift'.> | ", _SLED_Paused(() => _SLED_Up(["LCtrl", "LShift"], { Pending: "LShift" })), "paused, only a recorded key is lifted")
	AssertEqual("1 | -LCtrl! D<Synthetic Up proven for key(s) 'LCtrl'.> | ", _SLED_Paused(() => _SLED_Up("LCtrl", { Held: "LCtrl" })), "one held is")
}
Test("synthetic ledger: while paused, only what the driver pressed goes up", _SLED_PausedReleases)

_SLED_OneOwnerOneHold() {
	KTX_World(KTX_Scene(), _SLED_OneOwnerBody)
}
_SLED_OneOwnerBody() {
	global _TH_SyntheticEpoch, _TH_OwnedModifiers, _TH_ModifierOwners
	Tell := (Work, Setup := 0) => KTX_Tell(KTX_Scene(Setup), Work)
	Owner := TapHoldNewOwner(), Owner.KeyId := "tab"
	AssertEqual("1 | +LCtrl! D<Synthetic Down acquired for key(s) 'LCtrl'.> | LCtrl", Tell(() => TapHoldSyntheticKeyDown("LCtrl", Owner)), "an owner presses its hold")
	AssertEqual("LCtrl 1", _TH_OwnedModifiers["tab"] . " " . (_TH_ModifierOwners["tab"] == Owner), "which is published under its key")
	AssertEqual("1 | | LCtrl", Tell(() => TapHoldSyntheticKeyDown("LCtrl", Owner)), "once")
	Rival := TapHoldNewOwner(), Rival.KeyId := "tab"
	AssertEqual("0 | | LCtrl", Tell(() => TapHoldSyntheticKeyDown("LShift", Rival)), "another owner of the same key gets nothing")
	Other := TapHoldNewOwner()
	AssertEqual("1 | +LShift! D<Synthetic Down acquired for key(s) 'LShift'.> | LCtrl LShift", Tell(() => TapHoldSyntheticKeyDown("LShift", Other)), "one of no key does")
	AssertEqual("1 | -LCtrl! D<Synthetic Up proven for key(s) 'LCtrl'.> | LShift", Tell(() => TapHoldSyntheticKeyUp("LCtrl", Owner)), "its release is told")
	AssertEqual("1 | | LShift", Tell(() => TapHoldSyntheticKeyUp("LCtrl", Owner)), "and remembered, not sent again")
	AssertEqual("0 | | LShift", Tell(() => TapHoldSyntheticKeyDown("LCtrl", Owner)), "a closed owner presses nothing more")
	Idle := TapHoldNewOwner()
	AssertEqual("0 | | LShift", Tell(() => TapHoldSyntheticKeyUp("LAlt", Idle)), "an owner that pressed nothing releases nothing")
	AssertEqual("1 0 0", Idle.Closed . " " . Idle.Held . " " . Idle.ReleaseOk)
	AssertEqual("0 | -LShift?! -LShift?! -LShift?! E<Synthetic release remains pending for 'LShift' after bounded retries.> | owed LShift", Tell(() => TapHoldSyntheticKeyUp("LShift", Other), { Refused: "1 2 3" }), "a release that failed")
	AssertEqual("0 | | owed LShift", Tell(() => TapHoldSyntheticKeyUp("LShift", Other)), "is remembered as failed")
	AssertEqual("1 0 0", Other.Closed . " " . Other.Held . " " . Other.ReleaseOk)
	Late := TapHoldNewOwner(), Late.KeyId := "enter", Next := TapHoldNewOwner(), Next.KeyId := "enter"
	TapHoldSyntheticKeyDownQuietly("LAlt", Late)
	_TH_SyntheticEpoch += 1
	AssertEqual("0 | | LAlt owed LShift", Tell(() => TapHoldSyntheticKeyUp("LAlt", Late)), "a retired owner releases nothing")
	AssertEqual("0 | | LAlt owed LShift", Tell(() => TapHoldSyntheticKeyDown("LAlt", Next)), "nor presses")
	Fresh := TapHoldNewOwner(), Fresh.KeyId := "enter"
	AssertEqual("1 | | LAlt:2 owed LShift", Tell(() => TapHoldSyntheticKeyDown("LAlt", Fresh)), "and does not stand in the way of the next one")
}
TapHoldSyntheticKeyDownQuietly(Key, Owner) => KTX_Tell(KTX_Scene(), () => TapHoldSyntheticKeyDown(Key, Owner))
Test("synthetic ledger: one owner presses once and releases once", _SLED_OneOwnerOneHold)

; What a hold finds when Suspend wins the race to the keyboard.
_SLED_SuspendWinsTheRace() {
	try AssertEqual("0 | D<Not arming synthetic 'LCtrl' because Suspend won the ownership race.> | ", _SLED_Down("LCtrl", { Doors: Map("TapHoldOwnerCurrent", (*) => (Suspend(true), true)) }, TapHoldNewOwner()),
		"a pause that lands before the press stops it")
	finally Suspend(false)
}
Test("synthetic ledger: a pause that lands before the press wins", _SLED_SuspendWinsTheRace)

_SLED_NothingToForget() {
	AssertEqual("'' | | ", KTX_Play(0, _TH_ForgetSyntheticKeyForUser.Bind("LAlt")), "a key nobody recorded is forgotten already")
	AssertEqual("1 | -LAlt | ", KTX_Play(0, _TH_RetrySyntheticKeyRelease.Bind("LAlt")), "a release nobody owed goes through all the same")
}
Test("synthetic ledger: a key that is not recorded is no fault", _SLED_NothingToForget)
