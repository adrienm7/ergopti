; tests/unit/keyboard/engine/altgr/test_input_hook_custom_modifier.ahk

; ==============================================================================
; MODULE: A Kana-Style AltGr Held During A Capture
; DESCRIPTION:
; On a Kana-style layout the AltGr key is a key like another: Windows does not
; tell a capture that it was held. The capture follows it itself, so the key
; it gives back is typed with the AltGr the user held, and AltGr is pressed
; again only when it is no longer down. The capture is a plain object and
; every key state is the test's.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================
; ======================================
; ======= 1/ Following the AltGr =======
; ======================================
; ======================================

; A capture that notes the options of its keys, or refuses them.
_IHCM_Hook(Refuses := false) {
	Hook := { OnKeyDown: "none", OnKeyUp: "none", OnEnd: "none", Options: "" }
	Set(This, Keys, Options) {
		This.Options := Keys . " " . Options, This.Down := This.OnKeyDown
		if Refuses
			throw Error("no such key")
	}
	Hook.DefineProp("KeyOpt", { Call: Set })
	return Hook
}

; Starts following SC138 sent as vkDF, whose codes are 0xDF and 0x138.
_IHCM_Follow(Hook, Down := false, Name := "SC138", Send := "vkDF") => _HUI_With([
	[GetKeyVK, (Key) => Key == "vkDF" ? 0xDF : 0], [GetKeySC, (Key) => Key == "SC138" ? 0x138 : 0],
	[GetKeyState, (Key, Mode := "") => Key == "vkDF" && Mode == "" && Down]],
	() => _SIHO_CustomModifierCapture(Hook, Name, Send))

_IHCM_Text(Receipt) => Receipt.key_name . " " . Receipt.send_key . " " . Receipt.vk . " " . Receipt.sc . " "
	. Receipt.active . Receipt.down . Receipt.ended . Receipt.held

_IHCM_Starts() {
	for Row in [["SC138", ""], ["SC138", "vk00"], ["no key", "vkDF"]] {
		Hook := _IHCM_Hook()
		AssertTrue(_IHCM_Follow(Hook, , Row[1], Row[2]) == 0, "a layout without that key, case " . A_Index)
		AssertEqual("none ", Hook.OnEnd . " " . Hook.Options, "the capture is left as it was")
	}
	Hook := _IHCM_Hook()
	AssertEqual("SC138 vkDF 223 312 1000", _IHCM_Text(_IHCM_Follow(Hook)))
	AssertEqual("{SC138}{vkDF} +NV", Hook.Options, "its presses are told and still reach Windows")
	Held := _IHCM_Follow(_IHCM_Hook(), true)
	AssertEqual("SC138 vkDF 223 312 1100", _IHCM_Text(Held), "AltGr was already down")
	Broken := _IHCM_Hook(true)
	AssertEqual("Error: no such key", _SSTA_Refusal(() => _IHCM_Follow(Broken)))
	AssertEqual("||", Broken.OnKeyDown . "|" . Broken.OnKeyUp . "|" . Broken.OnEnd, "a refused key leaves nothing on the capture")
}
Test("capture AltGr: only an AltGr the layout really has is followed", _IHCM_Starts)

; AutoHotkey itself is asked here: for an empty name, it may answer the key
; Windows gives to place 0.
_IHCM_NoAltGr() {
	Hook := _IHCM_Hook()
	AssertEqual("0 none ", _SIHO_CustomModifierCapture(Hook, "SC138", "") . " " . Hook.OnEnd . " " . Hook.Options)
}
Test("capture AltGr: a layout that names no AltGr key follows none", _IHCM_NoAltGr)

_IHCM_FollowsThePresses() {
	Hook := _IHCM_Hook(), Receipt := _IHCM_Follow(Hook), Before := Critical("Off")
	try {
		Down(Vk, Sc) => (Hook.OnKeyDown.Call(Hook, Vk, Sc), Receipt.down)
		Up(Vk, Sc) => (Hook.OnKeyUp.Call(Hook, Vk, Sc), Receipt.down)
		AssertEqual("0 1 0 1 0", Down(0x41, 0x1E) . " " . Down(0xDF, 0) . " " . Up(0, 0x138) . " " . Down(0, 0x138) . " " . Up(0xDF, 0),
			"by its virtual key or its place, and no other key")
		AssertTrue(Down(0xDF, 0x138) && Up(0x41, 0x1E), "another key released changes nothing")
		Hook.OnKeyUp.Call(_IHCM_Hook(), 0xDF, 0x138), Hook.OnEnd.Call(_IHCM_Hook())
		AssertEqual("SC138 vkDF 223 312 1100", _IHCM_Text(Receipt), "another capture's news is not for this one")
		Hook.OnEnd.Call(Hook)
		AssertEqual("SC138 vkDF 223 312 1111", _IHCM_Text(Receipt), "AltGr was held when the capture ended")
		AssertTrue(Up(0xDF, 0x138), "what happens after the end does not count")
		Receipt.down := false, Hook.OnEnd.Call(Hook)
		AssertTrue(Receipt.held, "the first end counts")
		AssertEqual(0, A_IsCritical)
	} finally Critical(Before)
}
Test("capture AltGr: the capture knows whether AltGr was down when it ended", _IHCM_FollowsThePresses)

_IHCM_Released() {
	Hook := _IHCM_Hook(), Receipt := _IHCM_Follow(Hook), Late := [Hook.OnKeyDown, Hook.OnEnd], Before := Critical("Off")
	try {
		_SIHO_CustomModifierRelease(Receipt, Hook)
		AssertEqual("0|0|||", Receipt.active . "|" . Receipt.hook . "|" . Hook.OnKeyDown . "|" . Hook.OnKeyUp . "|" . Hook.OnEnd)
		AssertEqual(0, A_IsCritical)
	} finally Critical(Before)
	Receipt.hook := Hook
	Late[1].Call(Hook, 0xDF, 0x138), Late[2].Call(Hook)
	AssertEqual("SC138 vkDF 223 312 0000", _IHCM_Text(Receipt), "news still on its way when it was released is dropped")
}
Test("capture AltGr: a released capture hears nothing more", _IHCM_Released)





; ======================================
; ======================================
; ======= 2/ Waiting for the end =======
; ======================================
; ======================================

; Waits for the end of Receipt over a register that holds Owned; Slept hears
; each pause of the wait. Returns the answer of the wait.
_IHCM_Settle(Receipt, Owned, Slept) => _HUI_With([
	[SIHO_IsOwned, (Token, Hook) => (AssertEqual("7 hook", Token . " " . Hook), Owned.Call())],
	[TimingsGet, (Group, Name) => Group == "ui" && Name == "custom_modifier_settle_poll_ms" ? 5 : "unknown"],
	[Sleep, Slept]], () => _SIHO_CustomModifierSettle(Receipt, "hook", 7))

_IHCM_WaitsForTheNews() {
	Pauses := [], Receipt := { ended: false }, Before := Critical("On")
	Slept(Ms) {
		AssertEqual(0, A_IsCritical, "the news can come in")
		Pauses.Push(Ms)
		Receipt.ended := Pauses.Length == 3
	}
	try {
		AssertTrue(_IHCM_Settle(Receipt, () => true, Slept) == true, "the end came")
		AssertTrue(A_IsCritical > 0, "the caller is as it was")
	} finally Critical(Before)
	AssertEqual("-1|5|-1", _HUI_Join(Pauses), "first what is already on its way, then a short pause")
	AssertTrue(_IHCM_Settle(Receipt, () => true, Slept) == true, "an end already there")
	AssertEqual(3, Pauses.Length, "is not waited for")
}
Test("capture AltGr: the wait lets the news of the end come in", _IHCM_WaitsForTheNews)

_IHCM_GivesUp() {
	Pauses := [], Note := (Ms) => Pauses.Push(Ms), Was := A_IsSuspended
	AssertTrue(_IHCM_Settle({ ended: false }, () => false, Note) == false, "another owner took the keyboard")
	AssertTrue(_IHCM_Settle({ ended: true }, () => false, Note) == false, "even once it ended")
	Suspend(1)
	try {
		AssertTrue(_IHCM_Settle({ ended: false }, () => true, Note) == false, "the driver was paused")
		AssertTrue(_IHCM_Settle({ ended: true }, () => true, Note) == false, "even once it ended")
	} finally Suspend(Was ? 1 : 0)
	AssertEqual(0, Pauses.Length, "none of them waits")
}
Test("capture AltGr: a paused driver or another owner ends the wait at once", _IHCM_GivesUp)

; Waits for an end that never comes, in a first pause that lasts until 100 ms
; have passed. Returns how many pauses there were, or 0 when the start fell
; between two ticks of the clock.
_IHCM_PausesOfALongWait() {
	Began := A_TickCount, First := 0, Pauses := 0
	Slept(*) {
		First := First || A_TickCount
		Pauses += 1
		while A_TickCount - Began < 100
			continue
	}
	AssertTrue(_IHCM_Settle({ ended: false }, () => true, Slept) == false, "no end came")
	AssertTrue(A_TickCount - Began >= 100, "the news has 100 ms to come")
	return First == Began ? Pauses : 0
}

_IHCM_WaitsNoLonger() {
	Exact := 0
	loop 40 {
		Pauses := _IHCM_PausesOfALongWait()
		if !Pauses
			continue
		AssertEqual(2, Pauses, "after 100 ms, the turn under way is the last one")
		if ++Exact == 10
			return
	}
	Assert(Exact > 0, "the host never started a wait inside one tick")
}
Test("capture AltGr: an end that never comes is waited for 100 ms", _IHCM_WaitsNoLonger)





; ======================================
; ======================================
; ======= 3/ Giving the key back =======
; ======================================
; ======================================

_IHCM_Replay(Ended, Held, Down, Name := "SC138", Send := "vkDF") {
	Restore := "unset"
	Receipt := { ended: Ended, held: Held, key_name: "SC138", send_key: "vkDF" }
	Allowed := _HUI_With([[GetKeyState, (Key) => Key == "vkDF" && Down]], () => _SIHO_CustomModifierReplay(Receipt, Name, Send, &Restore))
	return Allowed . " " . Restore
}

_IHCM_GivesTheKeyBack() {
	AssertEqual("1 1", _IHCM_Replay(true, true, false), "AltGr was held and is up now: it is pressed again")
	AssertEqual("1 0", _IHCM_Replay(true, true, true), "AltGr is still down")
	AssertEqual("1 0", _IHCM_Replay(true, false, false), "AltGr was not held")
	AssertEqual("0 0", _IHCM_Replay(false, true, false), "the capture has not ended")
	AssertEqual("0 0", _IHCM_Replay(true, true, false, "RAlt"), "the AltGr key moved since")
	AssertEqual("0 0", _IHCM_Replay(true, true, false, , "vk15"), "the layout changed since")
}
Test("capture AltGr: the key is given back with the AltGr the user held", _IHCM_GivesTheKeyBack)
