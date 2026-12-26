; tests/unit/metrics/engine/context/test_capture_receipts.ahk

; ==============================================================================
; MODULE: Capture Receipt Tests
; DESCRIPTION:
; What the capture answers to each question it asks itself, exactly: whether a
; window's time, a key or a password's verdict is still the one it began with.
; Each runs in a process of its own.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/child_cases.ahk
#Include %A_ScriptDir%/support/filesystem_write_lock.ahk

Test("Capture receipts: a window's time has one owner until it is written (capture-receipts-window)",
	ChildCases_Run.Bind("journal\context_receipts_body.ahk", 18))
Test("Capture receipts: a key counts only while nothing withdrew it (capture-receipts-key)",
	ChildCases_Run.Bind("journal\capture_edges_body.ahk", 18))
Test("Capture receipts: a callback the system keeps is still owned (capture-receipts-password)",
	ChildCases_Run.Bind("private\password_edges_body.ahk", 1))

_CPR_Chords() {
	Down(Keys*) => (Name) => _CPR_Holds(Keys, Name)
	Paste := KLClipConst.VK_V, Insert := KLClipConst.VK_INSERT
	Text := ""
	for Row in [[Paste, "Ctrl"], [Insert, "Shift"], [0x43, "Ctrl"], [Paste], [Paste, "Ctrl", "Shift"], [Insert, "Ctrl", "Shift"], [Paste, "Ctrl", "Alt"],
		[Insert, "Shift", "LWin"], [Paste, "Ctrl", "RWin"]] {
		Vk := Row.RemoveAt(1)
		Text .= _KL_Clip_IsPasteChord(Vk, Down(Row*)) . "|"
	}
	AssertEqual("1|1|0|0|0|0|0|0|0|", Text)
}
_CPR_Holds(Keys, Name) {
	for Key in Keys
		if Key = Name
			return true
	return false
}
Test("Capture receipts: only the two paste chords are a paste (capture-receipts-chords)", _CPR_Chords)

; A copy that arrives while the one before it is being forgotten.
_CPR_NestedCopy() {
	global _KL_CLIP_FILTER_PROBE
	Saved := [KLClip.last_copy_tick, KLClip.last_copy_len, KLClip.last_copy_app, KLClip.change_generation, _KL_CLIP_FILTER_PROBE, Keystats.initialized]
	Asked := 0, Nested := true
	Forget(This, New) {
		KLClip.change_generation += Nested ? 1 : 0
	}
	try {
		Keystats.initialized := true
		_KL_CLIP_FILTER_PROBE := () => (Asked += 1, true)
		KLClip.DefineProp("last_copy_app", {Get: (*) => "", Set: Forget})
		KL_Clip_OnChange(2)
		AssertEqual(0, Asked, "the older copy is not read once a newer one arrived")
		Nested := false
		KL_Clip_OnChange(2)
		AssertEqual(1, Asked)
	} finally {
		KLClip.DefineProp("last_copy_app", {Value: Saved[3]})
		KLClip.last_copy_tick := Saved[1], KLClip.last_copy_len := Saved[2], KLClip.change_generation := Saved[4]
		_KL_CLIP_FILTER_PROBE := Saved[5], Keystats.initialized := Saved[6]
	}
}
Test("Capture receipts: a copy overtaken by another is left to it (capture-receipts-copy)", _CPR_NestedCopy)

; Where an identity was refused, and why.
_CPR_AsksDevice(Folder, Host) {
	try KL_ResolveDevice(Folder, () => Host)
	catch Error as Failure
		return Failure.What . ": " . Failure.Message
	return ""
}

; A start that fails tells the step that refused it, not the one that asked.
_CPR_DeviceRefusals() {
	Root := _FSWL_Path() . "-devices", Mine := "0a1b2c3d-1111-2222-3333-0123456789ab", Second := "0a1b2c3d-1111-2222-3333-0123456789ac"
	Put(Name, Text) {
		if DirExist(Root)
			DirDelete(Root, true)
		DirCreate(Root . "\by_device\" . Name)
		if Text != ""
			FileAppend(Text, Root . "\by_device\" . Name . "\device.json", "UTF-8-RAW")
	}
	Refused(Reason, Host := "HOST") {
		Answer := _CPR_AsksDevice(Root, Host)
		AssertEqual(1, InStr(Answer, "KL_ResolveDevice: " . Reason, true), Answer)
	}
	Json(Id) => '{"host_signature":"HOST","device_id":"' . Id . '"}'
	try {
		Put(Mine, "")
		Refused("Device recovery requires a non-empty host signature.", "")
		Refused("Cannot read device identity: ")
		Put(Mine, "{")
		Refused("Cannot decode device identity: ")
		Put(Mine, "{}")
		Refused("Device identity requires a non-empty top-level host signature.")
		Put(Mine, Json("pc"))
		Refused("Local device identity requires a safe GUID.")
		Put("pc", Json(Mine))
		Refused("Local device identity does not match its directory.")
		Put(Mine, Json(Mine))
		AssertEqual("", _CPR_AsksDevice(Root, "HOST"))
		DirCreate(Root . "\by_device\" . Second)
		FileAppend(Json(Second), Root . "\by_device\" . Second . "\device.json", "UTF-8-RAW")
		Refused("Multiple device identities match this host.")
	} finally {
		if DirExist(Root)
			DirDelete(Root, true)
	}
}
Test("Capture receipts: a refused identity names the step that refused it (capture-receipts-device)", _CPR_DeviceRefusals)
