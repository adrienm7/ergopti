; tools/diagnostics/windows/strike-in-a-tap.ahk

; ==============================================================================
; MODULE: The Key Struck Again As Its Tap Types
; DESCRIPTION:
; Taps each key of STRUCK_KEYS, strikes it again from inside the keyboard hook that sees
; its tap pass, and writes one line of answers a press: the tap was typed, the key went
; through, its hold is down, then the key, the hold and Caps Lock after the release.
; test-ahk-key-struck-in-a-tap.cjs sets STRUCK_KEYS, ROUNDS, LIFETIME_MS and Ledger, then
; includes this file. It has no hotkey, or AutoHotkey would send in another way.
; ==============================================================================

#Requires AutoHotkey v2.0+
#SingleInstance Off
ENTER := 0x0D, PRESS_MS := 100, HOLD_MS := 700, QUIET_MS := 1000, ANSWER_MS := 3000
OnError((Err, *) => (FileAppend(Err.Message . " line " . Err.Line . "`n", "**"), ExitApp(1)))
SetTimer(() => ProcessClose(ProcessExist()), -LIFETIME_MS)
Struck := 0, Again := 0
Panel := Gui("+AlwaysOnTop")
Field := Panel.AddEdit("w300 h60")
Panel.Show()
Focus()
; Until the driver answers a tap, and the wait of its start is over.
Hook := SetHook()
loop {
	Focus()
	Tapped := Tap(STRUCK_KEYS[1].Sc, 0)
	Sleep(QUIET_MS)
} until Tapped
SetCapsLockState("Off")
for Key in STRUCK_KEYS
	loop ROUNDS
		Ask(Key)
FileAppend("end", Ledger . ".end")
ExitApp()

Focus() {
	if WinActive(Panel)
		return
	WinActivate(Panel)
	WinWaitActive(Panel, , 5)
	Field.Focus()
}

; One edge as a keyboard gives it, unmarked, so the driver takes it for the hand's.
Edge(Sc, IsUp) {
	static KEYEVENTF_KEYUP := 2, MAPVK_VSC_TO_VK_EX := 3
	DllCall("keybd_event", "UChar", DllCall("MapVirtualKey", "UInt", Sc, "UInt", MAPVK_VSC_TO_VK_EX, "UInt"),
		"UChar", Sc, "UInt", IsUp ? KEYEVENTF_KEYUP : 0, "UPtr", 0)
}

SetHook() {
	static WH_KEYBOARD_LL := 13
	Handle := DllCall("SetWindowsHookEx", "Int", WH_KEYBOARD_LL, "Ptr", CallbackCreate(OnKey, , 3),
		"Ptr", DllCall("GetModuleHandle", "Ptr", 0, "Ptr"), "UInt", 0, "Ptr")
	if !Handle
		throw OSError()
	return Handle
}

; The tap's key passes here before it reaches the window: strikes the key again now.
OnKey(Code, Message, Event) {
	global Struck, Again
	static WM_KEYDOWN := 0x100
	if (Code == 0 && Message == WM_KEYDOWN && NumGet(Event, "UInt") == ENTER) {
		Struck += 1
		Now := Again, Again := 0
		if Now
			Edge(Now, false)
	}
	return DllCall("CallNextHookEx", "Ptr", 0, "Int", Code, "Ptr", Message, "Ptr", Event, "Ptr")
}

; Taps a key, and answers whether its tap was typed.
Tap(Sc, StrikeAgain) {
	global Struck, Again
	Struck := 0, Again := StrikeAgain
	Edge(Sc, false)
	Sleep(PRESS_MS)
	Edge(Sc, true)
	Limit := A_TickCount + ANSWER_MS
	while !Struck && A_TickCount < Limit
		Sleep(10)
	return Struck > 0
}

Down(Vk) => DllCall("GetAsyncKeyState", "Int", Vk, "Short") & 0x8000 ? 1 : 0

Ask(Key) {
	Focus()
	Tapped := Tap(Key.Sc, Key.Sc)
	Sleep(HOLD_MS)
	Line := Format("{1} {2} {3} {4}", Key.Id, Tapped, Down(Key.Vk), Down(Key.Held))
	Edge(Key.Sc, true)
	Sleep(QUIET_MS)
	FileAppend(Format("{1} {2} {3} {4}`n", Line, Down(Key.Vk), Down(Key.Held), GetKeyState("CapsLock", "T")),
		Ledger . ".report", "UTF-8-RAW")
	SetCapsLockState("Off")
}
