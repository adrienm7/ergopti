; tools/diagnostics/windows/start-under-keys.ahk

; ==============================================================================
; MODULE: The Program That Types Through A Start
; DESCRIPTION:
; The Windows program start-under-keys.cjs runs. It starts a driver by its command
; line, strikes a key until the driver serves it, goes on at the pace of a hand, then
; asks from outside whether everything still answers. One line of JSON a start.
;
; FEATURES & RATIONALE:
; 1. It knows the driver by its command line, its process and what comes out of the
;    keyboard, never by its language: another engine takes the same test.
; 2. It aims at the moment that kills. A driver starts the thread that reads the keys,
;    and a key can reach that thread before the first one is ready to answer. Left to
;    chance this hit one start in thirty. The first thread therefore runs by short
;    slices once another one appears, as on a computer whose cores are all taken: a
;    sound driver only starts later.
; 3. A process of its own strikes, so that reading what comes out never spaces the keys.
; 4. The keys are given as a keyboard gives them, with no mark: Send would press again
;    a modifier the driver let go meanwhile.
; ==============================================================================

#Requires AutoHotkey v2.0+
#SingleInstance Off
#NoTrayIcon

; The run, as start-under-keys.cjs writes it.
SETTINGS := EnvGet("START_UNDER_KEYS_RUN")
COMMAND := Setting("command"), FOLDER := Setting("folder")
REPORT := Setting("report"), CRASHED := Setting("crashed"), MARK := Setting("mark")
STARTS := Integer(Setting("starts")), PROBE_EVERY := Integer(Setting("probe_every"))
READY_MS := Integer(Setting("ready_ms")), LIFETIME_MS := Integer(Setting("lifetime_ms"))
KEY := Integer(Setting("key")), MEANS := Integer(Setting("means"))
HOLD_KEY := Integer(Setting("hold_key")), TAPPED := Integer(Setting("tap"))
HELD := Integer(Setting("held")), HOLD_MS := Integer(Setting("hold_ms"))

STRIKING_EVENT := "StartUnderKeysStriking"
; Starts allowed before the counted ones, until the driver leaves nothing behind.
WARMUPS := 5
; Longer than a driver that starts another one needs to serve the keys.
LEFT_BEHIND_MS := 8000
; The boot goes on after the first key it serves; a start hit by a key ended there.
SETTLE_MS := 3000
SLICES := 20
HELD_BACK_MS := 5
WINDOW_WAIT_S := 5
CLOSE_WAIT_S := 10
HAND_MS := 15
; What follows a key has come out by then.
COME_OUT_MS := 300
; As long as a hand holds a key down: a shorter press is a brush, not a tap.
PRESS_MS := 100
; Longer than an answer needs on a loaded machine; nothing waits this long when it comes.
ANSWER_MS := 3000
; A tap struck in the wake of another key is part of the typing, not a tap.
QUIET_MS := 1000

ProcessSetPriority("High")
; A window nobody answers would hold the run until its limit.
OnError((Err, *) => (FileAppend(Err.Message . " " . Err.Extra . " line " . Err.Line . "`n", "**"), ExitApp(1)))
SetTimer(() => ProcessClose(ProcessExist()), -LIFETIME_MS)
Striking := DllCall("CreateEvent", "Ptr", 0, "Int", true, "Int", false, "Str", STRIKING_EVENT, "Ptr")
if A_Args.Length
	Strike()

Driver := 0
Run(Format('"{1}" /ErrorStdOut "{2}" strike', A_AhkPath, A_ScriptFullPath), , , &Striker)
OnExit((*) => (ProcessClose(Striker), Driver && ProcessClose(Driver), 0))
Panel := Gui("+AlwaysOnTop")
Field := Panel.AddEdit("w300 h60")
Received := []
OnMessage(0x102, (Char, *) => (Received.Push(Char), 0))
Panel.Show()
Focus()

; Not counted: a first start may write files and start the driver again, and only the
; next one takes the place of that other process, which nothing here knows.
loop {
	if A_Index > WARMUPS
		throw Error("Another driver keeps serving the keys after this one was closed.")
	OneStart(true)
} until !Serves(LEFT_BEHIND_MS)
loop STARTS {
	; The line that separates the starts in what the driver says of its crashes.
	FileAppend("`n" . MARK . "`n", "**")
	if FileExist(CRASHED)
		FileDelete(CRASHED)
	; A character of the start before may still come out at the first question.
	if Serves(0) && Serves(0)
		throw Error("Another driver serves the keys.")
	FileAppend(OneStart(Mod(A_Index, PROBE_EVERY) == 0) . "`n", REPORT, "UTF-8-RAW")
}
ExitApp()





; ===========================
; ===========================
; ======= 1/ The keys =======
; ===========================
; ===========================

Setting(Name) => IniRead(SETTINGS, "run", Name)

; One edge as a keyboard gives it.
Edge(Sc, IsUp) {
	static KEYEVENTF_KEYUP := 2, MAPVK_VSC_TO_VK := 1
	DllCall("keybd_event", "UChar", DllCall("MapVirtualKey", "UInt", Sc, "UInt", MAPVK_VSC_TO_VK, "UInt"),
		"UChar", Sc, "UInt", IsUp ? KEYEVENTF_KEYUP : 0, "UPtr", 0)
}

Press(Sc, HeldMs := PRESS_MS) {
	Edge(Sc, false)
	Sleep(HeldMs)
	Edge(Sc, true)
}

; Strikes the key every millisecond while the other process allows it, for ever.
Strike() {
	static INFINITE := 0xFFFFFFFF
	loop {
		DllCall("WaitForSingleObject", "Ptr", Striking, "UInt", INFINITE)
		Edge(KEY, false), Edge(KEY, true)
		DllCall("Sleep", "UInt", 1)
	}
}

; The keys go to this window: one the driver opens is put behind it.
Focus() {
	if WinActive(Panel)
		return
	WinActivate(Panel)
	WinWaitActive(Panel, , WINDOW_WAIT_S)
	Field.Focus()
}

; Takes the characters that came out until now.
Take() {
	global Received
	Taken := Received, Received := []
	return Taken
}

Holds(Codes, Char) {
	for Code in Codes
		if Code == Char
			return true
	return false
}

; Waits until a character came out, and answers whether it did.
Came(Char) {
	Limit := A_TickCount + ANSWER_MS
	loop {
		if Holds(Received, Char)
			return true
		Sleep(HAND_MS)
	} until A_TickCount > Limit
	return false
}





; =============================
; =============================
; ======= 2/ The driver =======
; =============================
; =============================

; Whether some driver serves the key within a while.
Serves(Ms) {
	Limit := A_TickCount + Ms
	loop {
		Focus(), Take()
		Press(KEY)
		Sleep(COME_OUT_MS)
		if Holds(Received, MEANS)
			return true
	} until A_TickCount >= Limit
	return false
}

; The thread a process made after another one, or its first after 0. Asked this way,
; the answer costs a few microseconds: a list of the threads comes a millisecond late.
NextThread(Process, After) {
	static THREAD_SUSPEND_RESUME := 2
	Next := 0
	Missing := DllCall("ntdll\NtGetNextThread", "Ptr", Process, "Ptr", After, "UInt", THREAD_SUSPEND_RESUME,
		"UInt", 0, "UInt", 0, "Ptr*", &Next, "UInt")
	return Missing ? 0 : Next
}

; Watches the driver make threads for a while, and slows its first one after each.
HoldBack(Process, Threads, Ms) {
	Limit := A_TickCount + Ms
	loop {
		Next := NextThread(Process, Threads.Length ? Threads[Threads.Length] : 0)
		if !Next
			continue
		Threads.Push(Next)
		if Threads.Length == 1
			continue
		loop SLICES {
			DllCall("SuspendThread", "Ptr", Threads[1])
			DllCall("Sleep", "UInt", HELD_BACK_MS)
			DllCall("ResumeThread", "Ptr", Threads[1])
		}
	} until A_TickCount >= Limit
}

; Starts the driver under the keys, and says what answers then. A start that asks for
; nothing ends once the driver serves the key: the moment that kills is over.
OneStart(Asks) {
	global Driver
	static ACCESS := 0x101400 ; SYNCHRONIZE, PROCESS_QUERY_INFORMATION, PROCESS_QUERY_LIMITED_INFORMATION
	SetCapsLockState("Off")
	Take()
	Threads := [], Served := 0, Last := 0, Started := A_TickCount
	DllCall("SetEvent", "Ptr", Striking)
	Run(COMMAND, FOLDER, , &Driver)
	Process := DllCall("OpenProcess", "UInt", ACCESS, "Int", false, "UInt", Driver, "Ptr")
	Ended := () => DllCall("WaitForSingleObject", "Ptr", Process, "UInt", 0, "UInt") == 0
	loop {
		Focus()
		if Served {
			Press(KEY, HAND_MS)
			Sleep(HAND_MS)
		} else {
			HoldBack(Process, Threads, HAND_MS)
			Sleep(-1)
			Now := Take()
			if Now.Length
				Last := Now[Now.Length]
			if Holds(Now, MEANS) {
				Served := A_TickCount
				DllCall("ResetEvent", "Ptr", Striking)
			}
		}
		Over := Served && A_TickCount - Served > (Asks ? SETTLE_MS : 0)
	} until Over || Ended() || FileExist(CRASHED) || !Served && A_TickCount - Started > READY_MS
	DllCall("ResetEvent", "Ptr", Striking)
	Sleep(COME_OUT_MS)
	Answers := Asks && Served && !Ended() && !FileExist(CRASHED) ? Probe() : "null"
	Code := 0
	DllCall("GetExitCodeProcess", "Ptr", Process, "UInt*", &Code)
	Line := Format('{{}"served_ms":{1},"answers":{2},"exit_code":{3},"last":{4}{}}', Served ? Served - Started : "null", Answers,
		Ended() ? Code : "null", Last)
	for Thread in Threads
		DllCall("CloseHandle", "Ptr", Thread)
	DllCall("CloseHandle", "Ptr", Process)
	ProcessClose(Driver), ProcessWaitClose(Driver, CLOSE_WAIT_S)
	Driver := 0
	return Line
}

; Asks each kind of answer once, from the keyboard alone.
Probe() {
	Focus(), Take()
	Press(KEY)
	Answered := Came(MEANS)
	Sleep(QUIET_MS)
	Take()
	; Nothing follows the tap, so only the driver's own clock can end the wait for a second one.
	Press(HOLD_KEY)
	Clock := Came(TAPPED)
	; A press struck as the wait for a second tap ends is a question of its own, and no
	; matter of the start: the driver may miss it.
	Sleep(QUIET_MS)
	Take()
	Edge(HOLD_KEY, false)
	Sleep(HOLD_MS)
	Press(KEY)
	Hold := Came(HELD)
	Edge(HOLD_KEY, true)
	Sleep(COME_OUT_MS)
	Down := ""
	loop 254
		if DllCall("GetAsyncKeyState", "Int", A_Index, "Short") & 0x8000
			Down .= (Down == "" ? "" : ",") . Format('"vk{:02X}"', A_Index)
	Word := (Yes) => Yes ? "true" : "false"
	return Format('{{}"hotkey":{1},"clock":{2},"hold":{3},"down":[{4}]{}}', Word(Answered), Word(Clock), Word(Hold), Down)
}
