; tests/unit/layouts/engine/test_system_layout_install.ahk

; ==============================================================================
; MODULE: Ergopti System Layout Status (Windows)
; DESCRIPTION:
; Where the Ergopti system layout stands, which the game keys read: the status
; follows the registry and System32, the description names its DLL, and the
; driver neither starts an installer of its own here nor opens the release's
; package any more: the layout manager's « Install for all users » registers
; the DLLs (test_manager_system_install.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0




; Status ports: the registry names Klid and System32 holds the DLL or not.
_SLI_Ports(Klid, Installed) {
	return Map("exists", (Path) => Installed, "klid", (Dll) => Klid)
}

/** The status reads the registry and System32, never a shipped build. */
_SLI_Status() {
	Spec := SystemLayout_Spec()
	AssertEqual("not_installed", SystemLayout_Status(Spec, _SLI_Ports("", false))["status"])
	AssertEqual("not_installed", SystemLayout_Status(Spec, _SLI_Ports("", true))["status"],
		"a DLL nobody registered is not an install")
	AssertEqual("not_installed", SystemLayout_Status(Spec, _SLI_Ports("A000040C", false))["status"],
		"a registry entry without its DLL is not an install")
	Status := SystemLayout_Status(Spec, _SLI_Ports("A000040C", true))
	AssertEqual("installed", Status["status"])
	AssertEqual("A000040C", Status["klid"])
}

/** The DLL comes from the shared description; one without it fails. */
_SLI_Spec() {
	Spec := SystemLayout_Spec()
	AssertTrue(RegExMatch(Spec["dll_name"], KbdRegister_Constant("dll_name")), "the DLL is a keyboard layout DLL name")
	AssertThrows(() => SystemLayout_Spec((Path) => '{"release_asset":"x.zip"}'), "a description without its DLL fails")
	AssertThrows(() => SystemLayout_Spec((Path) => false), "an unreadable description fails")
}

/**
 * The status runs no installer and opens no download: « Install for all
 * users » is the layout manager's elevated DLL registration, whose own tests
 * (test_manager_system_install.ahk) check that nothing is opened instead.
 */
_SLI_NoInstallerNoDownload() {
	Source := ""
	for Name in ["SystemLayout_Spec", "_SystemLayout_RegistryKlid", "SystemLayout_Status"]
		Source .= _DriverFuncBody(Name)
	for Needle in ["*RunAs", "install_keyboard_layout.ps1", "add_user_keyboard_layout.ps1", "_VendorDir",
			"_Updater_OpenManualUrl", "release_asset"]
		AssertFalse(InStr(Source, Needle), "the driver source names " . Needle)
}

Test("system layout install: the status follows the registry and System32", _SLI_Status)
Test("system layout install: the DLL comes from the shared description", _SLI_Spec)
Test("system layout install: no installer of its own and no package download (system-install-dll)", _SLI_NoInstallerNoDownload)
