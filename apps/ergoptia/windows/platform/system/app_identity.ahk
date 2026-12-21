; platform/system/app_identity.ahk

; ==============================================================================
; MODULE: Windows Application Identity
; DESCRIPTION:
; Gives every process of the driver the application's AppUserModelID and
; registers that ID's display name and icon, so Windows names the driver
; Ergoptia wherever it attributes a window or a notification to an
; application: the header of a notification, the notification settings list
; and the taskbar's grouping.
;
; FEATURES & RATIONALE:
; 1. Root cause: a TrayTip balloon is shown as a notification of the process
;    that raised it. Without an explicit AppUserModelID Windows names it after
;    the executable's file description, so a source run's notifications read
;    « AutoHotkey 64-bit » with the AutoHotkey icon (field report 2026-12-21,
;    « Ergoptia démarrera à l'ouverture de session. ») and the compiled exe's
;    read its whole description.
; 2. An explicit ID alone is not enough: Windows shows a custom name and icon
;    only for an ID it can resolve, through a Start menu shortcut carrying it or
;    the per-user key HKCU\Software\Classes\AppUserModelId\<ID> with
;    DisplayName and IconUri. The driver installs no shortcut, so it owns that
;    key, rewritten only when a value differs and read back after the write.
; 3. One ID: the application's reverse-DNS identity
;    (_shared/core/text/data/identifiers.json bundle_ids.launcher), the same
;    on the three OS, and the one the macOS bundle carries.
; 4. Fail fast: a refused ID or registry write raises with its reason; the
;    boot logs it as an error (core/lifecycle/engine/boot.ahk), since a
;    notification still shows, under the executable's name.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\_generated\identifiers.ahk

; The per-user key under which Windows resolves an AppUserModelID's name and icon.
global APP_IDENTITY_REGISTRY_ROOT := "HKCU\Software\Classes\AppUserModelId"
; Windows refuses an AppUserModelID longer than this or with a space.
global APP_IDENTITY_MAX_LENGTH := 128





; ==================================
; ==================================
; ======= 1/ Identity values =======
; ==================================
; ==================================

; The application's AppUserModelID.
; @returns {String}
AppIdentity_Id() {
	return Identifiers.BundleIds.LAUNCHER
}

; Raises unless Id is a valid AppUserModelID: dotted ASCII words, no space,
; at most APP_IDENTITY_MAX_LENGTH characters.
; @param Id {String}
_AppIdentity_CheckId(Id) {
	global APP_IDENTITY_MAX_LENGTH
	if !(Id is String) || StrLen(Id) > APP_IDENTITY_MAX_LENGTH
		|| !RegExMatch(Id, "^[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+$")
		throw ValueError("Invalid application identity: " . (Id is String ? "'" . Id . "'" : Type(Id)))
}





; ===================================
; ===================================
; ======= 2/ Process identity =======
; ===================================
; ===================================

; Gives this process the explicit AppUserModelID. Windows reads it when the
; process shows its first window or notification, so the entry sets it before
; any of them.
; @param Id {String} The AppUserModelID.
; @param SetFn {Func|Integer} Replaces the shell32 call (tests only); answers an HRESULT.
; @returns {Boolean} true once the ID is set.
AppIdentity_SetProcess(Id, SetFn := 0) {
	_AppIdentity_CheckId(Id)
	Result := IsObject(SetFn)
		? SetFn.Call(Id)
		: DllCall("shell32\SetCurrentProcessExplicitAppUserModelID", "WStr", Id, "Int")
	if !(Result is Integer) || Result != 0
		throw OSError(Format("SetCurrentProcessExplicitAppUserModelID refused '{1}' (HRESULT {2})",
			Id, Result is Integer ? Format("0x{:08X}", Result & 0xFFFFFFFF) : Type(Result)))
	return true
}





; ======================================
; ======================================
; ======= 3/ Registered identity =======
; ======================================
; ======================================

; Writes the name and icon Windows shows for Id, then reads them back.
; @param Id {String} The AppUserModelID.
; @param DisplayName {String} The application's name.
; @param IconPath {String} Absolute path of an existing .ico file.
; @param Root {String} The registry key holding the IDs (tests use a scratch key).
; @returns {Boolean} Whether a value had to be written.
AppIdentity_Register(Id, DisplayName, IconPath, Root := APP_IDENTITY_REGISTRY_ROOT) {
	_AppIdentity_CheckId(Id)
	if !(DisplayName is String) || DisplayName == ""
		throw ValueError("The application identity needs a display name")
	if !(IconPath is String) || !RegExMatch(IconPath, "i)^(?:[a-z]:\\|\\\\).+\.ico$")
		throw ValueError("The application identity icon must be an absolute .ico path: '" . IconPath . "'")
	Attributes := FileExist(IconPath)
	if !Attributes || InStr(Attributes, "D")
		throw Error("The application identity icon is missing: '" . IconPath . "'")
	Key := Root . "\" . Id
	Wanted := Map("DisplayName", DisplayName, "IconUri", IconPath)
	Written := false
	for Name, Value in Wanted {
		if (RegRead(Key, Name, "") == Value)
			continue
		RegWrite(Value, "REG_SZ", Key, Name)
		Written := true
	}
	for Name, Value in Wanted {
		Actual := RegRead(Key, Name, "")
		if !(Actual == Value)
			throw Error(Format("The application identity value {1} of '{2}' reads '{3}' after the write",
				Name, Key, Actual))
	}
	return Written
}

; Registers the driver's identity for the boot: the ID, the product name and
; the tray logo. A failure is raised to the caller, which logs it.
; @param IconPath {String} The tray logo (boot.ahk IconPath).
; @returns {Boolean} Whether a value had to be written.
AppIdentity_RegisterDriver(IconPath) {
	return AppIdentity_Register(AppIdentity_Id(), Identifiers.App.DISPLAY_NAME, IconPath)
}
