; tests/unit/hotstrings/adapters/test_registry_notify.ahk

; ==============================================================================
; MODULE: Registry Change Notification and Notepad
; DESCRIPTION:
; A watched key tells once about each change, below it too, without the right
; to read or write it, and every refusal of Windows is an error. The editor of
; the programmable hotstrings opens with the system's own Notepad.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/adapters/registry_notify.ahk
#Include %A_ScriptDir%/../hotstrings/adapters/user_hotstrings_native.ahk

; HKEY_CURRENT_USER, sign-extended as the watch passes it.
global _RNA_CURRENT_USER := -2147483647
; REG_NOTIFY_CHANGE_NAME and REG_NOTIFY_CHANGE_LAST_SET.
global _RNA_NAMES := 1
global _RNA_VALUES := 4





; ================================
; ================================
; ======= 1/ A watched key =======
; ================================
; ================================

; Runs Body with a key of its own under HKCU\Software, then deletes it.
_RNA_WithKey(Body) {
	Key := "Software\HotstringTestNotify" . A_TickCount . "_" . Random(1000, 9999)
	RegWrite("first", "REG_SZ", "HKCU\" . Key . "\below", "value")
	try Body.Call(Key)
	finally RegDeleteKey("HKCU\" . Key)
}

; Waits until Event is signaled.
_RNA_Told(Event) {
	Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
	while A_TickCount < Deadline {
		if RegistryNotifySignaled(Event)
			return true
		Sleep(1)
	}
	return false
}

_RNA_TellsOnce() {
	_RNA_WithKey(Body)
	Body(Key) {
		Handle := RegistryNotifyOpenKey(_RNA_CURRENT_USER, Key), Event := RegistryNotifyCreateEvent()
		try {
			AssertFalse(RegistryNotifySignaled(Event), "a new event says nothing")
			RegistryNotifyArm(Handle, Event, _RNA_VALUES)
			AssertFalse(RegistryNotifySignaled(Event), "the watch returns before any change")
			RegWrite("second", "REG_SZ", "HKCU\" . Key . "\below", "value")
			AssertTrue(_RNA_Told(Event), "a change below the key is told")
			AssertFalse(RegistryNotifySignaled(Event), "and told once")
			RegWrite("third", "REG_SZ", "HKCU\" . Key . "\below", "value")
			Sleep(TEST_NATIVE_QUIET_MS)
			AssertFalse(RegistryNotifySignaled(Event), "a watch tells one change until it is armed again")
		} finally {
			RegistryNotifyCloseEvent(Event)
			RegistryNotifyCloseKey(Handle)
		}
	}
}
Test("registry notify: a watched key tells once about each change (registry-notify)", _RNA_TellsOnce)

_RNA_TellsWhatIsAsked() {
	_RNA_WithKey(Body)
	Body(Key) {
		Handle := RegistryNotifyOpenKey(_RNA_CURRENT_USER, Key), Event := RegistryNotifyCreateEvent()
		try {
			RegistryNotifyArm(Handle, Event, _RNA_NAMES)
			RegWrite("second", "REG_SZ", "HKCU\" . Key . "\below", "value")
			Sleep(TEST_NATIVE_QUIET_MS)
			AssertFalse(RegistryNotifySignaled(Event), "a new value is no new key")
			RegCreateKey("HKCU\" . Key . "\below\new")
			AssertTrue(_RNA_Told(Event), "a new key is told")
		} finally {
			RegistryNotifyCloseEvent(Event)
			RegistryNotifyCloseKey(Handle)
		}
	}
}
Test("registry notify: only the changes asked for are told (registry-notify)", _RNA_TellsWhatIsAsked)

; The watch may not touch the values, and no program it starts inherits it.
_RNA_Rights() {
	_RNA_WithKey(Body)
	Body(Key) {
		Handle := RegistryNotifyOpenKey(_RNA_CURRENT_USER, Key . "\below"), Event := RegistryNotifyCreateEvent()
		try {
			AssertEqual(5, DllCall("Advapi32\RegQueryValueExW", "Ptr", Handle, "WStr", "value", "Ptr", 0, "Ptr", 0, "Ptr", 0,
				"Ptr", 0, "UInt"), "reading is refused")
			AssertEqual(5, DllCall("Advapi32\RegDeleteValueW", "Ptr", Handle, "WStr", "value", "UInt"), "writing is refused")
			AssertEqual("first", RegRead("HKCU\" . Key . "\below", "value"))
			Flags := -1
			AssertTrue(DllCall("GetHandleInformation", "Ptr", Event, "UInt*", &Flags))
			AssertEqual(0, Flags & 1, "the event is not inherited")
		} finally {
			RegistryNotifyCloseEvent(Event)
			RegistryNotifyCloseKey(Handle)
		}
	}
}
Test("registry notify: a watch can neither read nor write the key (registry-notify)", _RNA_Rights)





; ===========================
; ===========================
; ======= 2/ Refusals =======
; ===========================
; ===========================

; The error an action throws, checked to be Windows's own with its status.
_RNA_AssertRefused(Status, Call, Action) {
	Problem := 0
	try Action.Call()
	catch as Err
		Problem := Err
	AssertTrue(Problem is OSError, Call . " must fail loudly")
	AssertEqual(Status, Problem.Number, Call)
	AssertEqual(Call, Problem.Extra, "the refused call is named")
}

_RNA_Refusals() {
	Missing := "Software\HotstringTestNotifyMissing" . A_TickCount
	_RNA_AssertRefused(2, "RegOpenKeyExW " . Missing, () => RegistryNotifyOpenKey(_RNA_CURRENT_USER, Missing))
	Event := RegistryNotifyCreateEvent()
	_RNA_AssertRefused(6, "RegNotifyChangeKeyValue", () => RegistryNotifyArm(0, Event, _RNA_VALUES))
	RegistryNotifyCloseEvent(Event)
	_RNA_AssertRefused(6, "WaitForSingleObject", () => RegistryNotifySignaled(Event))
	_RNA_AssertRefused(6, "CloseHandle", () => RegistryNotifyCloseEvent(Event))
	_RNA_AssertRefused(6, "RegCloseKey", () => RegistryNotifyCloseKey(0))
	Fail(*) {
		A_LastError := 8
		return 0
	}
	_RNA_AssertRefused(8, "CreateEventW", () => _TDK_WithWindows(Map("kernel32\CreateEventW", Fail), RegistryNotifyCreateEvent))
}
Test("registry notify: every refusal of Windows is an error (registry-notify)", _RNA_Refusals)





; ==========================
; ==========================
; ======= 3/ Notepad =======
; ==========================
; ==========================

_RNA_Notepad() {
	Ran := []
	Run.DefineProp("Call", { Call: (_This, Command, *) => Ran.Push(Command) })
	try UHN_OpenSource("C:\my files\code.ahk")
	finally Run.DeleteProp("Call")
	AssertEqual(1, Ran.Length)
	AssertTrue(RegExMatch(Ran[1], 'i)^"?' . "\Q" . A_WinDir . "\E" . '\\.*\\notepad\.exe"? "C:\\my files\\code\.ahk"$') > 0,
		"the system's Notepad opens the file, spaces included: " . Ran[1])
}
Test("programmable hotstrings: the source opens in the system's Notepad (registry-notify)", _RNA_Notepad)
