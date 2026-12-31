; tests/fixtures/platform_child_secure_field_verdicts.ahk

; ==============================================================================
; MODULE: Secure-Field Verdict Scenarios
; DESCRIPTION:
; What the detector answers for a field, when an expansion is withheld, which
; applications are secure and what a focus change tells (recorders:
; platform_child_secure_field_recorders.ahk).
; ==============================================================================

#Include %A_LineFile%\..\platform_child_secure_field_recorders.ahk

; The wait for a quiet keyboard depends on the host's last key: none is asked.
SFD_UIA_IDLE_REQUIRED_MS := 0

Desktop() {
	Ask(() => SFD_IsInputDesktopLocked())
	Set("OpenInputDesktop", 0)
	Ask(() => SFD_IsInputDesktopLocked())
	Set("throws", "OpenInputDesktop")
	Ask(() => SFD_IsInputDesktopLocked())
}

Applications() {
	Ask(() => SFD_IsSecureApp(""))
	Ask(() => SFD_IsSecureApp(12))
	Ask(() => SFD_IsSecureApp("keepass.EXE"))
	Ask(() => SFD_IsSecureApp("Bitwarden.exe"))
	Ask(() => SFD_IsSecureApp("notepad.exe"))
	; One process read per top-level window and process.
	Set("process", "KeePass.exe")
	Ask(() => SFD_IsSecureAppWindow(600))
	Set("process", "editor.exe")
	Ask(() => SFD_IsSecureAppWindow(600))
	Set("pid", 43)
	Ask(() => SFD_IsSecureAppWindow(600))
	Set("GetAncestor", 0)
	Ask(() => SFD_IsSecureAppWindow(600))
	; A window with no process is read again every time.
	Set("pid", "", "process", "KeePass.exe")
	Ask(() => SFD_IsSecureAppWindow(601))
	Set("process", "editor.exe")
	Ask(() => SFD_IsSecureAppWindow(601))
	Set("throws", "WinGetProcessName")
	Ask(() => SFD_IsSecureAppWindow(602))
	Ask(() => SFD_ProcessNameOf(602))
}

; The verdict of a window as another thread reads it once the window and its process are known.
class Interrupted extends Map {
	__Item[Key] {
		get => super[Key]
		set {
			super[Key] := Value
			if (Key == "pid")
				Ask(() => SFD_IsSecureAppWindow(600))
		}
	}
}
ChangingWindow() {
	global SFD_SECURE_APP_ROOT
	Set("process", "KeePass.exe")
	SFD_SECURE_APP_ROOT := Interrupted("hwnd", 1, "pid", 1, "secure", false)
	Ask(() => SFD_IsSecureAppWindow(600))
	Ask(() => SFD_IsSecureAppWindow(600))
}

UnreadableList() {
	Set("throws", "FileRead")
	Ask(() => SFD_SecureApps())
	Ask(() => SFD_IsSecureApp("notepad.exe"))
	Set("throws", "")
	Ask(() => SFD_IsSecureApp("notepad.exe"))
	Ask(() => SFD_SecureApps())
}

Field() {
	SFD_SetVerdictListener(Told)
	for Bad in ["600", 0, -1]
		Ask(ObjBindMethod(SFD_IsSecureField, "Call", Bad))
	Cache()
	; An unknown field is secure, committed without an element and probed once.
	Set("focused", 1)
	Ask(() => SFD_IsSecureField(1))
	Cache()
	Set("class", "Edit")
	Ask(() => SFD_IsSecureField(600))
	Cache()
	Set("style", 0x20)
	Ask(() => SFD_IsSecureField())
	Cache()
	; An old native receipt is not reused once the field cannot be read.
	Set("class", "Edit", "style", 0)
	Ask(() => SFD_IsSecureField(600))
	Set("throws", "WinGetClass")
	Ask(() => SFD_IsSecureField(600))
	; A verdict read by UIA for this very field is reused.
	Set("throws", "", "class", "Chrome_Widget")
	SFD_CommitFieldVerdict(600, false, SFD_FIELD_CACHE["focus_generation"], "uia:1")
	Ask(() => SFD_IsSecureField(600))
	Set("process", "KeePass.exe", "pid", 77)
	Ask(() => SFD_IsSecureField(600))
}

Withholding() {
	for Bad in ["600", 0, -1]
		Ask(ObjBindMethod(SFD_WithholdsExpansion, "Call", Bad))
	Ask(() => SFD_WithholdsExpansion(1))
	Ask(() => SFD_WithholdsExpansion())
	Set("class", "Edit")
	Ask(() => SFD_WithholdsExpansion(600))
	Set("style", 0x20)
	Ask(() => SFD_WithholdsExpansion(600))
	Set("class", "Chrome_Widget")
	SFD_CommitFieldVerdict(600, true, 1, "uia:1")
	Ask(() => SFD_WithholdsExpansion(600))
	Ask(() => SFD_WithholdsExpansion(601))
	Set("process", "KeePass.exe", "pid", 78)
	Ask(() => SFD_WithholdsExpansion(1))
	Set("focused", 0)
	Ask(() => SFD_WithholdsExpansion())
	Cache()
}

ReadLater() {
	; Without the focus hook no verdict could ever be invalidated: no probe.
	Set("SetWinEventHook", 0)
	SFD_ReadFieldLater(600)
	Set("SetWinEventHook", 88)
	SFD_ReadFieldLater(600)
	SFD_CommitFieldVerdict(600, false, SFD_FIELD_CACHE["focus_generation"], "uia:1")
	SFD_ReadFieldLater(601)
}

Listener() {
	SFD_SetVerdictListener(Told)
	Ask(() => SFD_SetVerdictListener(Told))
	Ask(() => SFD_InvalidateFocus())
	Cache()
	Generation := SFD_FIELD_CACHE["focus_generation"]
	SFD_CommitFieldVerdict(600, true, Generation, "a")
	SFD_CommitFieldVerdict(600, false, Generation, "b")
	SFD_CommitFieldVerdict(601, true, Generation, "")
	Cache()
	; A verdict of an earlier focus is kept for that field and tells nobody.
	SFD_CommitFieldVerdict(602, 1, Generation - 1, "old")
	Cache()
	SFD_CommitFieldVerdict(603, false, SFD_FIELD_CACHE["focus_generation"], "c")
	Cache()
	SFD_Refresh()
	Cache()
	; A verdict committed without an element moves neither the latch nor the focus.
	SFD_CommitFieldVerdict(604, false, SFD_FIELD_CACHE["focus_generation"])
	Cache()
	for Name, Method in ADAPTER_SECURE_FIELD_DETECTOR
		Out(Name . " " . Method.Name)
}

Watch() {
	global SFD_UIA_IDLE_REQUIRED_MS
	Ask(() => SFD_StartFieldWatch("no function"))
	Wanted := {Value: false}
	Ask(() => SFD_StartFieldWatch(() => Wanted.Value))
	Ask(() => SFD_StartFieldWatch(() => true))
	Cache()
	SFD_ReadFocusedField()
	Wanted.Value := true
	Suspend(true)
	SFD_ReadFocusedField()
	Suspend(false)
	Set("focused", 0)
	SFD_ReadFocusedField()
	Set("focused", 600, "process", "KeePass.exe")
	SFD_ReadFocusedField()
	Set("process", "editor.exe", "pid", 43, "class", "Edit")
	SFD_ReadFocusedField()
	Set("class", "Chrome_Widget")
	SFD_ReadFocusedField()
	Out("focus change")
	SFD_UIA_IDLE_REQUIRED_MS := 250
	SFD_FocusEventCallback(1, 2, 3, 4, 5, 6, 7)
}

FocusWithoutWatch() {
	SFD_FocusEventCallback()
	Cache()
	Set("throws", "SetTimer")
	SFD_StartFieldWatch(() => true)
	SFD_FocusEventCallback()
}

Native() {
	Seen := false
	for Name in ["Edit", "RichEdit50W", "edit", "MyEdit", "ComboBox"] {
		Set("class", Name, "style", 0x50010020)
		Out(SFD_DetectNative(600, &Seen) . " conclusive " . Seen)
	}
	; A neighboring style bit is not the password style.
	Set("class", "Edit", "style", 0x50010001)
	Out(SFD_DetectNative(600, &Seen) . " conclusive " . Seen)
	; A style that is no number fails after the read: still no verdict.
	Set("style", "unreadable")
	Out(SFD_DetectNative(600, &Seen) . " conclusive " . Seen)
	for Failing in ["WinGetClass", "WinGetStyle"] {
		Set("throws", Failing)
		Out(SFD_DetectNative(600, &Seen) . " conclusive " . Seen)
	}
}

ChildMain(Map("changing", ChangingWindow, "desktop", Desktop, "applications", Applications, "unreadable", UnreadableList, "field", Field,
	"withholding", Withholding, "later", ReadLater, "listener", Listener, "watch", Watch,
	"nowatch", FocusWithoutWatch, "native", Native))
