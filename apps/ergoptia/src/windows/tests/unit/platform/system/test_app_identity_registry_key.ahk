; tests/unit/platform/system/test_app_identity_registry_key.ahk

; ==============================================================================
; MODULE: App Identity Registry Key
; DESCRIPTION:
; Where platform/system/app_identity.ahk registers the driver's name and icon,
; and what it does with a value that is absent. Windows resolves the name and
; icon of an AppUserModelID only under HKCU\Software\Classes\AppUserModelId;
; anywhere else a notification shows « AutoHotkey 64-bit ». An absent value is
; written whatever text is wanted, and the read-back proves it.
; ==============================================================================

#Requires AutoHotkey v2.0

_AIK_Icon() {
	global _ImgDir
	loop files _ImgDir . "\logo\logo_simple.ico", "F"
		return A_LoopFileFullPath
	throw Error("The test icon is missing.")
}

_AIK_WindowsReadsTheKey() {
	AssertEqual("HKCU\Software\Classes\AppUserModelId", APP_IDENTITY_REGISTRY_ROOT,
		"the per-user key Windows resolves an AppUserModelID's name and icon under")
}
Test("app identity: the name and icon go where Windows resolves them (app-identity-registry-key)",
	_AIK_WindowsReadsTheKey)

_AIK_AbsentValuesAreWritten() {
	Root := "HKCU\Software\PlatformTests\IdentityKey_" . ProcessExist() . "_" . A_TickCount . "_" . Random(1000, 9999)
	Key := Root . "\fr.example.app"
	Icon := _AIK_Icon()
	try {
		; Names a reader of an absent value could be told instead of nothing.
		for Name in ["mutated", "0", "Example App"] {
			try RegDeleteKey(Key)
			AssertTrue(AppIdentity_Register("fr.example.app", Name, Icon, Root), "an absent name is written: " . Name)
			AssertEqual(Name, RegRead(Key, "DisplayName", "<absent>"), "the written name is read back: " . Name)
			AssertEqual(Icon, RegRead(Key, "IconUri", "<absent>"), "the written icon is read back: " . Name)
		}
	} finally {
		try RegDeleteKey(Root)
	}
}
Test("app identity: an absent value is written whatever the wanted text (app-identity-registry-key)",
	_AIK_AbsentValuesAreWritten)
