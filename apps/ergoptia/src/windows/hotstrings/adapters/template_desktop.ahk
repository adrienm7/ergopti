; hotstrings/adapters/template_desktop.ahk

; ==============================================================================
; MODULE: Hotstring Template Desktop Adapter (Windows)
; DESCRIPTION:
; Every native call the hotstring output templates make on Windows: the battery
; charge, the system locale, the Windows clipboard history (WinRT), a new UUID,
; the real path of a personal file and the short beep. The providers
; (hotstrings/engine/template/sources.ahk) and the executor stay free of native
; calls, so the OS-purity ratchet counts them here, as macOS counts its
; adapters/template_desktop.lua.
;
; FEATURES & RATIONALE:
; 1. Every function answers Map("value", text) or Map("reason", reason) with a
;    reason of the registry's provider vocabulary, never a guess.
; 2. The clipboard history is read through
;    Windows.ApplicationModel.DataTransfer.Clipboard (IClipboardStatics2): a
;    history turned off is not_supported, a refused read permission_missing.
;    Its asynchronous operations are polled under the caller's deadline.
; 3. Nothing here logs a value: the callers log names, reasons and lengths.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ System information =======
; =====================================
; =====================================

; The charge of the battery, as an integer percent.
; @returns {Map} value, or reason "unavailable" on a computer without a battery.
HsTplDesktopBattery() {
	; SYSTEM_POWER_STATUS: BatteryFlag at byte 1 (128 = no system battery,
	; 255 = unknown, that bit included), BatteryLifePercent at byte 2 (255 = unknown).
	Status := Buffer(12)
	if !DllCall("kernel32\GetSystemPowerStatus", "Ptr", Status, "Int")
		return Map("reason", "unavailable")
	Flag := NumGet(Status, 1, "UChar")
	Percent := NumGet(Status, 2, "UChar")
	if ((Flag & 128) || Percent > 100)
		return Map("reason", "unavailable")
	return Map("value", String(Percent))
}

; The user's locale as a BCP 47 tag (fr-FR).
; @returns {Map} value, or reason "unavailable".
HsTplDesktopLocale() {
	; LOCALE_NAME_MAX_LENGTH of winnls.h, in UTF-16 units.
	static NameUnits := 85
	Name := Buffer(NameUnits * 2)
	if !DllCall("kernel32\GetUserDefaultLocaleName", "Ptr", Name, "Int", NameUnits, "Int")
		return Map("reason", "unavailable")
	Tag := StrGet(Name, "UTF-16")
	return Tag == "" ? Map("reason", "unavailable") : Map("value", Tag)
}

; A new version 4 UUID, lowercase (CoCreateGuid draws a random GUID).
; @returns {String}
HsTplDesktopUuid() {
	Guid := Buffer(16)
	Result := DllCall("ole32\CoCreateGuid", "Ptr", Guid, "Int")
	if (Result != 0)
		throw OSError(Result, -1, "CoCreateGuid refused a new identifier.")
	Text := Buffer(80)
	if !DllCall("ole32\StringFromGUID2", "Ptr", Guid, "Ptr", Text, "Int", 40, "Int")
		throw OSError(0, -1, "StringFromGUID2 refused the identifier.")
	return StrLower(SubStr(StrGet(Text, "UTF-16"), 2, 36))
}

; The system's default sound, played without waiting.
; @returns {Boolean} Whether Windows accepted it.
HsTplDesktopBeep() {
	try {
		SoundPlay("*-1")
		return true
	} catch {
		return false
	}
}

; The path of a file or folder with every link and junction resolved.
; @param {String} Path An absolute path.
; @returns {Map} path, or reason "not_found" (absent) or "unavailable".
HsTplDesktopRealPath(Path) {
	; 0 access (attributes only), every share mode, OPEN_EXISTING (3) and
	; FILE_FLAG_BACKUP_SEMANTICS (0x02000000) so a folder opens too.
	Handle := DllCall("kernel32\CreateFileW", "WStr", Path, "UInt", 0, "UInt", 7, "Ptr", 0,
		"UInt", 3, "UInt", 0x02000000, "Ptr", 0, "Ptr")
	if (Handle == -1) {
		LastError := A_LastError
		return Map("reason", (LastError == 2 || LastError == 3) ? "not_found" : "unavailable")
	}
	try {
		Units := DllCall("kernel32\GetFinalPathNameByHandleW", "Ptr", Handle, "Ptr", 0, "UInt", 0, "UInt", 0,
			"UInt")
		if !Units
			return Map("reason", "unavailable")
		Out := Buffer(Units * 2)
		Got := DllCall("kernel32\GetFinalPathNameByHandleW", "Ptr", Handle, "Ptr", Out, "UInt", Units, "UInt", 0,
			"UInt")
		if (!Got || Got >= Units)
			return Map("reason", "unavailable")
		Real := StrGet(Out, Got, "UTF-16")
	} finally {
		DllCall("kernel32\CloseHandle", "Ptr", Handle)
	}
	if (SubStr(Real, 1, 8) = "\\?\UNC\")
		return Map("path", "\\" . SubStr(Real, 9))
	if (SubStr(Real, 1, 4) == "\\?\")
		return Map("path", SubStr(Real, 5))
	return Map("path", Real)
}





; ========================================
; ========================================
; ======= 2/ The clipboard history =======
; ========================================
; ========================================

_HsTplDesktopHString(Text) {
	Handle := 0
	DllCall("combase\WindowsCreateString", "WStr", Text, "UInt", StrLen(Text), "Ptr*", &Handle, "HRESULT")
	return Handle
}

; The text of a WinRT string; the empty one is a null handle.
_HsTplDesktopHStringText(Handle) {
	Units := 0
	Raw := DllCall("combase\WindowsGetStringRawBuffer", "Ptr", Handle, "UInt*", &Units, "Ptr")
	return StrGet(Raw, Units, "UTF-16")
}

_HsTplDesktopGuid(Text) {
	Guid := Buffer(16)
	DllCall("ole32\CLSIDFromString", "WStr", Text, "Ptr", Guid, "HRESULT")
	return Guid
}

; Waits for a WinRT asynchronous operation (IAsyncInfo.Status: 0 started,
; 1 completed, 2 canceled, 3 error) until the deadline and reads its result.
; @param {VarRef} Result Receives the result, for the caller to release.
; @returns {String} "" when it completed, else the reason it gave no result.
_HsTplDesktopFinish(Operation, DeadlineTick, PollMs, &Result) {
	Info := ComObjQuery(Operation, "{00000036-0000-0000-C000-000000000046}")
	loop {
		State := 0
		ComCall(7, Info, "UInt*", &State)
		if (State == 1)
			break
		if (State != 0)
			return "unavailable"
		if (A_TickCount >= DeadlineTick)
			return "cancelled"
		Sleep(PollMs)
	}
	Result := 0
	ComCall(8, Operation, "Ptr*", &Result)
	return ""
}

/**
 * The text of an entry of the Windows clipboard history.
 * @param {Integer} Index 1 for the latest entry before the current one.
 * @param {Integer} DeadlineTick A_TickCount past which the read is cancelled.
 * @param {Integer} PollMs The pause between two looks at an operation.
 * @returns {Map} value ("" for an entry without text), or reason
 *   (not_supported, permission_missing, not_found, cancelled, unavailable).
 */
HsTplDesktopClipboardHistory(Index, DeadlineTick, PollMs) {
	Releases := []
	Release(Pointer) {
		if Pointer
			Releases.Push(Pointer)
	}
	try {
		Statics := 0
		ClassName := _HsTplDesktopHString("Windows.ApplicationModel.DataTransfer.Clipboard")
		try DllCall("combase\RoGetActivationFactory", "Ptr", ClassName,
			"Ptr", _HsTplDesktopGuid("{D2AC1B6A-D29F-554B-B303-F0452345FE02}"), "Ptr*", &Statics, "HRESULT")
		finally DllCall("combase\WindowsDeleteString", "Ptr", ClassName)
		Release(Statics)
		Enabled := 0
		ComCall(10, Statics, "Int*", &Enabled)
		if !(Enabled & 0xFF)
			return Map("reason", "not_supported")
		Operation := 0
		ComCall(6, Statics, "Ptr*", &Operation)
		Release(Operation)
		Reason := _HsTplDesktopFinish(Operation, DeadlineTick, PollMs, &Result)
		if (Reason != "")
			return Map("reason", Reason)
		Release(Result)
		; ClipboardHistoryItemsResultStatus: 0 success, 1 access denied, 2 disabled.
		Status := 0
		ComCall(6, Result, "Int*", &Status)
		if (Status == 1)
			return Map("reason", "permission_missing")
		if (Status != 0)
			return Map("reason", "not_supported")
		Items := 0
		ComCall(7, Result, "Ptr*", &Items)
		Release(Items)
		Count := 0
		ComCall(7, Items, "UInt*", &Count)
		; Item 0 is the current clipboard; Index counts the ones before it.
		if (Index >= Count)
			return Map("reason", "not_found")
		Item := 0
		ComCall(6, Items, "UInt", Index, "Ptr*", &Item)
		Release(Item)
		View := 0
		ComCall(8, Item, "Ptr*", &View)
		Release(View)
		TextFormat := _HsTplDesktopHString("Text")
		try {
			HasText := 0
			ComCall(10, View, "Ptr", TextFormat, "Int*", &HasText)
		} finally DllCall("combase\WindowsDeleteString", "Ptr", TextFormat)
		if !(HasText & 0xFF)
			return Map("value", "")
		TextOperation := 0
		ComCall(12, View, "Ptr*", &TextOperation)
		Release(TextOperation)
		Reason := _HsTplDesktopFinish(TextOperation, DeadlineTick, PollMs, &Handle)
		if (Reason != "")
			return Map("reason", Reason)
		try return Map("value", _HsTplDesktopHStringText(Handle))
		finally DllCall("combase\WindowsDeleteString", "Ptr", Handle)
	} catch {
		return Map("reason", "unavailable")
	} finally {
		loop Releases.Length
			ObjRelease(Releases[Releases.Length - A_Index + 1])
	}
}
