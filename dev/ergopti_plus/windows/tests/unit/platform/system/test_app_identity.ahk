; tests/unit/platform/system/test_app_identity.ahk

; ==============================================================================
; MODULE: Windows Application Identity Tests
; DESCRIPTION:
; Drives platform/system/app_identity.ahk through its seams and a private
; registry key, never the user's AppUserModelId key: the ID is the
; application's reverse-DNS identity, a refused ID raises with its HRESULT,
; and the registered name and icon are written, read back and left alone when
; they already match.
;
; ROOT CAUSE ENCODED:
; A notification of the driver showed « AutoHotkey 64-bit » and the AutoHotkey
; icon (field report 2026-12-21): the process had no explicit AppUserModelID,
; so Windows named it after the interpreter, and no registered name and icon
; existed for an ID to resolve to.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Test helpers =======
; ===============================
; ===============================

; A private key standing for HKCU\Software\Classes\AppUserModelId.
_TAI_ScratchRoot() {
	return "HKCU\Software\ErgoptiTests\AppIdentity_" . ProcessExist() . "_" . A_TickCount . "_" . Random(1000, 9999)
}

; An existing .ico file: the tray logo the driver registers (boot.ahk IconPath).
_TAI_Icon() {
	global _ImgDir
	Icon := _ImgDir . "\logo\logo_simple.ico"
	loop files Icon, "F"
		return A_LoopFileFullPath
	throw Error("The test icon is missing: " . Icon)
}





; ===================================
; ===================================
; ======= 2/ Process identity =======
; ===================================
; ===================================

_TAI_IdIsTheApplicationIdentity() {
	AssertEqual(Identifiers.BundleIds.LAUNCHER, AppIdentity_Id(), "one reverse-DNS identity on every OS")
	AssertTrue(RegExMatch(AppIdentity_Id(), "^[a-z0-9-]+(\.[a-z0-9-]+)+$") > 0, "a dotted ID without spaces")
}
Test("app identity: the AppUserModelID is the application's reverse-DNS identity (aumid-2026-12-21)",
	_TAI_IdIsTheApplicationIdentity)

_TAI_ProcessIdIsSetOrRaises() {
	Seen := []
	AssertTrue(AppIdentity_SetProcess("fr.example.app", (Id) => (Seen.Push(Id), 0)))
	AssertEqual(1, Seen.Length, "the shell is called once")
	AssertEqual("fr.example.app", Seen[1], "with the given ID")
	Raised := ""
	try AppIdentity_SetProcess("fr.example.app", (Id) => 0x80070057)
	catch OSError as Err
		Raised := Err.Message
	AssertContains(Raised, "0x80070057", "a refused ID raises with its HRESULT")
	Calls := 0
	for Bad in ["", "no-dot", "has space.app", "fr..app", 42]
		AssertThrows(AppIdentity_SetProcess.Bind(Bad, (Id) => (Calls += 1, 0)), "an invalid ID raises")
	AssertEqual(0, Calls, "an invalid ID never reaches the shell")
}
Test("app identity: the process ID is set, and a refusal raises with its HRESULT (aumid-2026-12-21)",
	_TAI_ProcessIdIsSetOrRaises)





; ======================================
; ======================================
; ======= 3/ Registered identity =======
; ======================================
; ======================================

_TAI_RegistrationWritesAndReadsBack() {
	Root := _TAI_ScratchRoot()
	Icon := _TAI_Icon()
	Key := Root . "\fr.example.app"
	try {
		AssertTrue(AppIdentity_Register("fr.example.app", "Example App", Icon, Root), "a new key is written")
		AssertEqual("Example App", RegRead(Key, "DisplayName"), "the notification header's name")
		AssertEqual(Icon, RegRead(Key, "IconUri"), "the notification header's icon")
		AssertFalse(AppIdentity_Register("fr.example.app", "Example App", Icon, Root),
			"matching values are not written again")
		RegWrite("AutoHotkey 64-bit", "REG_SZ", Key, "DisplayName")
		AssertTrue(AppIdentity_Register("fr.example.app", "Example App", Icon, Root), "a stale name is rewritten")
		AssertEqual("Example App", RegRead(Key, "DisplayName"))
	} finally {
		try RegDeleteKey(Root)
	}
}
Test("app identity: the name and icon are registered and read back (aumid-2026-12-21)",
	_TAI_RegistrationWritesAndReadsBack)

_TAI_RegistrationRefusesBadInput() {
	Root := _TAI_ScratchRoot()
	Icon := _TAI_Icon()
	try {
		AssertThrows(() => AppIdentity_Register("fr.example.app", "", Icon, Root), "no name")
		AssertThrows(() => AppIdentity_Register("fr.example.app", "Example App", "logo.ico", Root), "a relative icon")
		AssertThrows(() => AppIdentity_Register("fr.example.app", "Example App", A_Temp . "\missing-" . A_TickCount . ".ico", Root),
			"a missing icon")
		AssertThrows(() => AppIdentity_Register("bad id", "Example App", Icon, Root), "an invalid ID")
		AssertEqual("", RegRead(Root . "\fr.example.app", "DisplayName", ""), "a refusal writes nothing")
	} finally {
		try RegDeleteKey(Root)
	}
}
Test("app identity: a missing icon, name or valid ID raises before any write (aumid-2026-12-21)",
	_TAI_RegistrationRefusesBadInput)
