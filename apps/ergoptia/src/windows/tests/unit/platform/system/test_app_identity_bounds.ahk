; tests/unit/platform/system/test_app_identity_bounds.ahk

; ==============================================================================
; MODULE: Application Identity Boundary Tests
; DESCRIPTION:
; The edges of platform/system/app_identity.ahk that test_app_identity.ahk does
; not reach: the refusal texts, the shapes of an icon path, a value differing
; only in case, the driver's own registration and the real shell call, made in
; a child process so the suite keeps its identity.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\platform_child.ahk

_AIB_Refusal(Fn) {
	try Fn.Call()
	catch Error as Err
		return Type(Err) . " " . Err.Message
	return "accepted"
}

_AIB_Scratch() => "HKCU\Software\PlatformTests\Identity_" . ProcessExist() . "_" . A_TickCount . "_"
	. Random(1000, 9999)

_AIB_RefusalsNameTheValue() {
	Ok := (*) => 0
	AssertEqual("ValueError Invalid application identity: 'a b.c'",
		_AIB_Refusal(() => AppIdentity_SetProcess("a b.c", Ok)))
	AssertEqual("ValueError Invalid application identity: Integer",
		_AIB_Refusal(() => AppIdentity_SetProcess(12, Ok)))
	AssertContains(_AIB_Refusal(() => AppIdentity_SetProcess("x.y", (*) => -2147024809)),
		"refused 'x.y' (HRESULT 0x80070057)")
	AssertContains(_AIB_Refusal(() => AppIdentity_SetProcess("x.y", (*) => "0")), "(HRESULT String)")
	AssertContains(_AIB_Refusal(() => AppIdentity_SetProcess("x.y", (*) => 1)), "(HRESULT 0x00000001)")
}
Test("app identity: a refused ID or shell answer says which", _AIB_RefusalsNameTheValue)

_AIB_IconMustBeAnAbsoluteIcoFile() {
	Root := _AIB_Scratch()
	Folder := A_Temp . "\identity-" . A_TickCount
	DirCreate(Folder . "\folder.ico")
	FileAppend("x", Folder . "\UPPER.ICO")
	FileAppend("x", Folder . "\logo.png")
	try {
		Try_(Path) => _AIB_Refusal(() => AppIdentity_Register("fr.example.app", "Name", Path, Root))
		Shape := "ValueError The application identity icon must be an absolute .ico path"
		for Path in [Folder . "\logo.png", StrReplace(Folder, "\", "/") . "/UPPER.ICO", ".\UPPER.ICO",
				"x" . Folder . "\UPPER.ICO", Folder . "\UPPER.ICO.bak", "C:\.ico", 5]
			AssertEqual(Shape, SubStr(Try_(Path), 1, StrLen(Shape)), "refused shape: " . Path)
		Missing := "Error The application identity icon is missing"
		for Path in [Folder . "\folder.ico", Folder . "\absent.ico", "\\server.invalid\share\logo.ico"]
			AssertEqual(Missing, SubStr(Try_(Path), 1, StrLen(Missing)), "no such file: " . Path)
		AssertEqual("ValueError The application identity needs a display name",
			_AIB_Refusal(() => AppIdentity_Register("fr.example.app", 5, Folder . "\UPPER.ICO", Root)))
		AssertEqual("accepted", Try_(Folder . "\UPPER.ICO"), "the extension in any case")
	} finally {
		try RegDeleteKey(Root)
		DirDelete(Folder, true)
	}
}
Test("app identity: the icon must be an existing absolute .ico file", _AIB_IconMustBeAnAbsoluteIcoFile)

_AIB_EachValueIsCompared() {
	Root := _AIB_Scratch()
	Icon := _TAI_Icon()
	Key := Root . "\fr.example.app"
	try {
		AppIdentity_Register("fr.example.app", "Name", Icon, Root)
		AssertTrue(AppIdentity_Register("fr.example.app", "NAME", Icon, Root), "a change of case is written")
		AssertEqual("NAME", RegRead(Key, "DisplayName"))
		RegWrite("C:\stale.ico", "REG_SZ", Key, "IconUri")
		AssertTrue(AppIdentity_Register("fr.example.app", "NAME", Icon, Root), "one stale value is enough")
		AssertEqual(Icon, RegRead(Key, "IconUri"))
	} finally try RegDeleteKey(Root)
}
Test("app identity: a value differing in case or alone is rewritten", _AIB_EachValueIsCompared)

; The driver's registration, under a scratch root standing for the Windows key.
_AIB_DriverRegistersItsProductName() {
	global APP_IDENTITY_REGISTRY_ROOT
	AssertEqual("HKCU\Software\Classes\AppUserModelId", APP_IDENTITY_REGISTRY_ROOT, "where Windows resolves an ID")
	Saved := APP_IDENTITY_REGISTRY_ROOT
	APP_IDENTITY_REGISTRY_ROOT := _AIB_Scratch()
	try {
		Icon := _TAI_Icon()
		AssertTrue(AppIdentity_RegisterDriver(Icon))
		Key := APP_IDENTITY_REGISTRY_ROOT . "\" . AppIdentity_Id()
		AssertEqual(Identifiers.App.DISPLAY_NAME, RegRead(Key, "DisplayName"))
		AssertEqual(Icon, RegRead(Key, "IconUri"))
		AssertFalse(AppIdentity_RegisterDriver(Icon), "a later boot writes nothing")
	} finally {
		try RegDeleteKey(APP_IDENTITY_REGISTRY_ROOT)
		APP_IDENTITY_REGISTRY_ROOT := Saved
	}
}
Test("app identity: the boot registers the product name and the tray logo", _AIB_DriverRegistersItsProductName)

_AIB_TheShellTakesTheId() {
	PlatformChildExpect("app_identity.ahk", "set", "set shell32\SetCurrentProcessExplicitAppUserModelID WStr "
		. "fr.example.child Int", "1",
		"set shell32\SetCurrentProcessExplicitAppUserModelID WStr fr.example.child Int", "OSError")
}
Test("app identity: without a replacement the ID goes to shell32", _AIB_TheShellTakesTheId)
