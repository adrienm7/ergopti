; tests/fixtures/diagnostics/notepad_harness_cases.ahk

; ==============================================================================
; MODULE: Notepad Diagnostic Harness Cases
; DESCRIPTION:
; The cases the harness runs against the functions of the diagnostic, each
; printed as « name: what it answered or raised ».
; ==============================================================================

#Requires AutoHotkey v2.0

global SEED_NAME := "owned-notepad-0123456789abcdef0123456789abcdef.txt"

Outcome(Name, Body) {
	try Say(Name . ": ok " . Body())
	catch as Failure
		Say(Name . ": " . Failure.Message)
}

; The fake editor, shown in a window titled with the synthetic document name.
OwnedTarget() {
	global _OWNED_NOTEPAD_SEED_NAME := SEED_NAME
	FakeEditor.Open(SEED_NAME . " - Notepad")
	Pid := DllCall("GetCurrentProcessId")
	; A number freed below the harness's own: the diagnostic is given it, as Windows does now and then by itself.
	Freed := DllCall("CreateEventW", "Ptr", 0, "Int", false, "Int", false, "Ptr", 0, "Ptr")
	Handle := DllCall("OpenProcess", "UInt", 0x101000, "Int", false, "UInt", Pid, "Ptr")
	DllCall("CloseHandle", "Ptr", Freed)
	return { Handle: Handle, Pid: Pid, Window: FakeEditor.Gui.Hwnd, Control: FakeEditor.Hwnd }
}

Check(T, Window := 0, Control := 0, Handle := 0, Pid := 0) {
	ProbeCheckOwner(Handle ? Handle : T.Handle, Pid ? Pid : T.Pid, Window ? Window : T.Window, Control ? Control : T.Control)
	return ""
}

; A second process that owns a window, and a child of the window given to it. Its file is
; read while it writes, which FileAppend would refuse.
ForeignWindows(Folder, Parent) {
	Script := Folder . "\foreign.ahk"
	FileAppend('#Requires AutoHotkey v2.0`n#NoTrayIcon`n'
		. 'Window := Gui(, "foreign"), Window.Show("w100 h50")`n'
		. 'Child := DllCall("CreateWindowExW", "UInt", 0, "WStr", "Static", "WStr", "", "UInt", 0x50000000,'
		. ' "Int", 0, "Int", 0, "Int", 10, "Int", 10, "Ptr", Integer(A_Args[2]), "Ptr", 0, "Ptr", 0, "Ptr", 0, "Ptr")`n'
		. 'FileOpen(A_Args[1], "w").Write(Window.Hwnd . " " . Child)`nSetTimer(() => ExitApp(), -30000)`n', Script, "UTF-8")
	Run('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '" "' . Folder . '\foreign.txt" ' . Parent, , "Hide", &Pid)
	Deadline := A_TickCount + 10000 ; host-bound: a child without the framework, its parent bounds it
	while !FileExist(Folder . "\foreign.txt") || !InStr(FileRead(Folder . "\foreign.txt"), " ") {
		if A_TickCount > Deadline
			throw Error("The foreign process did not show its windows.")
		Sleep(20) ; host-bound: polls for the file another process writes, under a bound
	}
	Parts := StrSplit(FileRead(Folder . "\foreign.txt"), " ")
	return { Pid: Pid, Window: Integer(Parts[1]), Child: Integer(Parts[2]) }
}

OwnerCases(T) {
	global _OWNED_NOTEPAD_SEED_NAME
	Outcome("owner", () => Check(T))
	Run(A_ComSpec . " /c exit", , "Hide", &Gone)
	Dead := DllCall("OpenProcess", "UInt", 0x101000, "Int", false, "UInt", Gone, "Ptr")
	ProcessWaitClose(Gone, 10) ; host-bound: « cmd /c exit » ends at once
	Outcome("dead-process", () => Check(T, , , Dead))
	Outcome("other-pid", () => Check(T, , , , T.Pid + 4))
	Other := Gui(, "other"), Elsewhere := FakeEditor.Child(Other.Hwnd)
	Outcome("control-not-child", () => Check(T, , Elsewhere))
	Plain := FakeEditor.Child(T.Window, "Static")
	Outcome("wrong-class", () => Check(T, , Plain))
	Foreign := ForeignWindows(A_Args[2], T.Window)
	Outcome("foreign-control", () => Check(T, , Foreign.Child))
	Moved := FakeEditor.Child(T.Window)
	DllCall("SetParent", "Ptr", Moved, "Ptr", Foreign.Window)
	Outcome("foreign-window", () => Check(T, Foreign.Window, Moved))
	ProcessClose(Foreign.Pid)
	_OWNED_NOTEPAD_SEED_NAME := unset
	Outcome("seed-unset", () => Check(T))
	_OWNED_NOTEPAD_SEED_NAME := ""
	Outcome("seed-empty", () => Check(T))
	_OWNED_NOTEPAD_SEED_NAME := "another.txt"
	Outcome("seed-elsewhere", () => Check(T))
	_OWNED_NOTEPAD_SEED_NAME := SEED_NAME
	FakeEditor.Sent := []
	Outcome("send-dead", () => ProbeSend(Dead, T.Pid, T.Window, T.Control, 0xE))
	Say("send-dead-messages: " . FakeEditor.Sent.Length)
}

Sent() {
	Text := ""
	for Line in FakeEditor.Sent
		Text .= "|" . Line
	return Text
}

Pair(Two) => Two[1] . "," . Two[2]
Described(S) => S.Advertised . " " . S.Copied . " " . StrLen(S.Text) . " " . SubStr(S.Text, 1, 20)
Repeat(Character, Count) => StrReplace(Format("{:0" . Count . "}", 0), "0", Character)

EditCases(T) {
	H := T.Handle, P := T.Pid, W := T.Window, C := T.Control
	FakeEditor.Reset("abcdef")
	Outcome("send", () => ProbeSend(H, P, W, C, 0xE))
	Outcome("select", () => (ProbeSelect(H, P, W, C, 2, 4), Pair(ProbeSelection(H, P, W, C))))
	for Name, Answer in Map("select-first", [1, 4], "select-last", [2, 5]) {
		FakeEditor.Selections := [Answer]
		Outcome(Name, ((*) => ProbeSelect(H, P, W, C, 2, 4)))
	}
	FakeEditor.Sent := []
	Outcome("replace", () => (ProbeReplace(H, P, W, C, "Ω😀"), FakeEditor.Doc))
	Say("replace-messages: " . Sent())
}

ReadCases(T) {
	H := T.Handle, P := T.Pid, W := T.Window, C := T.Control
	Read := () => ProbeRead(H, P, W, C)
	FakeEditor.Reset("déjà 😀 ok")
	Outcome("read", Read)
	FakeEditor.Reset(Repeat("a", 4095))
	Outcome("read-bound", () => StrLen(Read()))
	FakeEditor.Reset(Repeat("a", 4096))
	Outcome("read-over", Read)
	FakeEditor.Reset("abc"), FakeEditor.Lengths := [-1]
	Outcome("read-negative", Read)
	FakeEditor.Reset("abc"), FakeEditor.Copies := [2]
	Outcome("read-short", Read)
	FakeEditor.Reset("abc"), FakeEditor.Lengths := [3, 4]
	Outcome("read-changed", Read)
	FakeEditor.Reset("ab" . Chr(0) . "cd")
	Outcome("read-nul", Read)

	Take := () => Described(CoordinateSnapshot(H, P, W, C))
	FakeEditor.Reset("déjà 😀")
	Outcome("snapshot", Take)
	FakeEditor.Reset(Repeat("a", 70000))
	Outcome("snapshot-bound", Take)
	FakeEditor.Reset(Repeat("a", 70001))
	Outcome("snapshot-over", Take)
	for Name, Script in Map("snapshot-negative", [[-1], []], "snapshot-count-negative", [[], [-1]],
		"snapshot-count-capacity", [[], [70002]], "snapshot-count-last", [[], [70001]],
		"snapshot-changed", [[3, 4], []], "snapshot-short", [[], [2]]) {
		FakeEditor.Reset("abc"), FakeEditor.Lengths := Script[1], FakeEditor.Copies := Script[2]
		Outcome(Name, Take)
	}
}

ResetCases(T) {
	H := T.Handle, P := T.Pid, W := T.Window, C := T.Control
	Reset := () => CoordinateReset(H, P, W, C, "graine")
	FakeEditor.Reset("old text"), FakeEditor.Sent := []
	Outcome("reset", () => Reset() . " " . FakeEditor.Doc)
	Say("reset-messages: " . Sent())
	for Name, Answers in Map(
		"reset-first-start", [[1, 5]], "reset-first-over", [[0, 70001]], "reset-first-bound", [[0, 70000]],
		"reset-after-start", [[0, 8], [1, 5]], "reset-after-over", [[0, 8], [0, 70001]],
		"reset-after-bound", [[0, 8], [0, 70000]]) {
		FakeEditor.Reset("old text"), FakeEditor.Selections := Answers
		Outcome(Name, Reset)
	}
}

FocusCases(T) {
	H := T.Handle, P := T.Pid, W := T.Window, C := T.Control
	Outcome("focus", () => (WorkerFocus(P, W, C, H), DllCall("GetForegroundWindow", "Ptr") == W))
	Other := Gui(, "other"), Other.Add("Edit").Focus(), Other.Show()
	FakeEditor.RefuseFocus := true
	Outcome("focus-refused", () => WorkerFocus(P, W, C, H))
	FakeEditor.RefuseFocus := false
	; A window that is itself a child can never become the foreground one.
	Inner := FakeEditor.Child(W, "Static", SEED_NAME)
	Nested := FakeEditor.Child(Inner)
	Started := A_TickCount
	Outcome("focus-activation", () => WorkerFocus(P, Inner, Nested, H))
	Say("focus-activation-waited: " . (A_TickCount - Started >= 1900 && A_TickCount - Started < 2900))
}

CallerCases_Small(T) {
	CallerConfigureHost({ Window: 41, Pid: 42 })
	Host := HostResolvers[1].Call(), Identity := HostResolvers[2].Call(1, 2), Title := HostResolvers[3].Call(1, 2)
	Say("host: " . Host["Hwnd"] . " " . Host["Pid"] . " " . Identity["Exe"] . " " . Identity["Class"]
		. " " . Title["Ok"] . " " . Title["Title"] . " " . Title["TimedOut"])
	FakeEditor.Reset("before")
	Outcome("seed", () => (CallerSeed(T, "déjà ", 3), FakeEditor.Doc . "|" . FakeEditor.First . "," . FakeEditor.Last))
	for Name, State in Map("assert", ["déjà ", 3, 3], "assert-text", ["déjà?", 3, 3],
		"assert-first", ["déjà ", 2, 3], "assert-last", ["déjà ", 3, 4]) {
		FakeEditor.Doc := State[1], FakeEditor.First := State[2], FakeEditor.Last := State[3]
		Outcome(Name, () => CallerAssertDocument(T, "déjà ", 3))
	}
}

ProbeCases() {
	T := OwnedTarget()
	OwnerCases(T)
	EditCases(T)
	ReadCases(T)
	ResetCases(T)
	FocusCases(T)
	CallerCases_Small(T)
}

Drain() {
	Text := ""
	for Line in DriverLog
		Text .= "|" . Line
	DriverLog.Length := 0
	return Text
}

NewState() {
	Fake := WorkerPointers()
	return { Begin: Fake["Begin"], Poll: Fake["Poll"], Close: Fake["Close"], Decide: Fake["Decide"],
		Active: false, Token: 0, Scheduled: 0, Closed: 0, Phase: 0 }
}

Shown(State) => "active=" . State.Active . " token=" . State.Token . " closed=" . State.Closed . " phase=" . State.Phase

PortCases() {
	global BeginResult, PollAnswer, CloseAnswer, _TEXT_NATIVE_OWNER
	State := NewState()
	Owner := { Token: 77, Focus: Map("hwnd", 11, "control", 22, "pid", 33), Opts: Map("deleted_text", "dél"), Text: "neuf" }
	Say("begin: " . CallerNativeBegin(State, Owner) . " " . Shown(State) . Drain())
	BeginResult := 5, State := NewState()
	Owner.Opts := Map()
	Say("begin-refused: " . CallerNativeBegin(State, Owner) . " " . Shown(State) . Drain())
	BeginResult := 0
	PollAnswer := [0, 4, 9]
	Answer := CallerNativePoll(State, 78)
	Say("poll: " . Answer["phase"] . " " . Answer["os_error"] . " " . Shown(State) . Drain())
	PollAnswer := [0]
	Answer := CallerNativePoll(State, 79)
	Say("poll-silent: " . Answer["phase"] . " " . Answer["os_error"] . " " . Shown(State) . Drain())
	PollAnswer := [3]
	Outcome("poll-refused", () => CallerNativePoll(State, 80))
	Drain()
	State.Active := true
	CloseAnswer := 2
	Say("close-refused: " . CallerNativeClose(State, 81) . " " . Shown(State) . Drain())
	CloseAnswer := 0
	Say("close: " . CallerNativeClose(State, 82) . " " . Shown(State) . Drain())
	Say("close-again: " . CallerNativeClose(State, 83) . " " . Shown(State) . Drain())

	Calls := []
	Settle() {
		global _TEXT_NATIVE_OWNER
		Calls.Push(A_IsCritical)
		if Calls.Length == 3
			_TEXT_NATIVE_OWNER := 0
	}
	State.Scheduled := Settle
	_TEXT_NATIVE_OWNER := { Live: true }
	Critical("On")
	Outcome("wait", () => CallerWait(State))
	Say("wait-calls: " . Calls.Length . " critical=" . Calls[1] . Calls[2] . Calls[3])
	State.Active := true, _TEXT_NATIVE_OWNER := { Live: true }, Calls := []
	Outcome("wait-unretired", () => CallerWait(State))
}

; The owner never settles: the diagnostic must stay, and say why.
WaitDebtCase() {
	global _TEXT_NATIVE_OWNER := { Live: true }
	State := NewState()
	State.Scheduled := () => 0
	CallerWait(State)
	Say("returned")
}

CallerCases() {
	global _TextSenderNativeTestPort, LAIET_CONTROL, _LLM_Bridge_Buffer, FocusAnswer, Fault
	global _TEXT_NATIVE_OWNER, HSE_CONSUMED_DELIMITERS
	T := OwnedTarget()
	State := NewState()
	FocusAnswer := Map("hwnd", T.Window, "control", T.Control, "pid", T.Pid)
	LAIET_CONTROL := T.Control
	_TextSenderNativeTestPort := Map("focus", _TextSenderNativeFocus,
		"begin", CallerNativeBegin.Bind(State), "poll", CallerNativePoll.Bind(State),
		"decide", (Id, Commit) => DllCall(State.Decide, "UInt64", Id, "UInt", Commit, "Int"),
		"close", CallerNativeClose.Bind(State), "schedule", (Fn) => State.Scheduled := Fn)
	Scenario := { Seed: "Avant. Je sui😀", Deleted: "i😀", Count: 2, Inserted: "is là.", Expected: "Avant. Je suis là.", Caret: 18 }
	Reset() {
		global _TEXT_NATIVE_OWNER := 0, _LLM_Bridge_Buffer := "stale"
		State.Active := false, State.Closed := 7, State.Phase := 9
		FakeEditor.Reset("stale")
		Drain()
	}
	for Name in ["none", "dispatch", "no-owner", "early-mirror", "early-outcome", "phase", "double-close",
		"keyboard", "mirror", "outcome", "text", "caret", "selection"] {
		Fault := Name, Reset()
		Outcome("llm-" . Name, () => CallerLlm(T, State, Scenario))
		if Name == "none"
			Say("llm-log: " . Drain())
	}
	for Name in ["none", "not-map", "not-pending", "early-buffer", "phase", "double-close", "not-final",
		"buffer", "mirror", "ring", "queue", "text", "caret", "selection"] {
		Fault := Name, Reset()
		HSE_CONSUMED_DELIMITERS := "-."
		Outcome("hse-" . Name, () => CallerHse(T, State, "CT★", "c’est", " ", "C’EST"))
		Say("hse-" . Name . "-consumed: [" . HSE_CONSUMED_DELIMITERS . "]")
		if Name == "none"
			Say("hse-log: " . Drain())
	}
	Fault := "none", Reset()
	Outcome("hse-star", () => CallerHse(T, State, "ct★", "c’est", "", "c’est"))
	Say("hse-star-log: " . Drain())
}

; Stands for the supervisor of the whole receiving run: it prepares the owned
; editor and the seven arguments, then lets the diagnostic's entry point run.
HarnessMain(Variant) {
	global _OWNED_NOTEPAD_SEED_NAME, FocusAnswer, Fault, _TextSenderNativeTestPort, HarnessTarget
	T := HarnessTarget := OwnedTarget()
	Birth := Buffer(8), Rest := Buffer(24)
	DllCall("GetProcessTimes", "Ptr", T.Handle, "Ptr", Birth, "Ptr", Rest.Ptr, "Ptr", Rest.Ptr + 8, "Ptr", Rest.Ptr + 16)
	Born := NumGet(Birth, "UInt64")
	_OWNED_NOTEPAD_SEED_NAME := unset
	FocusAnswer := Map("hwnd", T.Window, "control", T.Control, "pid", T.Pid)
	FakeEditor.Reset("owned-fixture-ready")
	Values := [A_ScriptDir, T.Pid, Born, T.Window, T.Control, SEED_NAME, A_Args[3]]
	switch Variant {
		case "success": 
		case "six": Values.Pop()
		case "eight": Values.Push("more")
		case "folder": Values[1] := A_ScriptDir . "\other"
		case "nonce-short": Values[6] := "owned-notepad-0123.txt"
		case "nonce-prefix": Values[6] := "x" . SEED_NAME
		case "nonce-suffix": Values[6] := SEED_NAME . ".bak"
		case "no-process": Values[2] := 99999996
		case "born": Values[3] := Born + 1
		case "title": Values[6] := "owned-notepad-ffffffffffffffffffffffffffffffff.txt"
		case "document": FakeEditor.Doc := "something else"
		case "library": Values[7] := A_Args[3] . ".absent"
		case "exports": Values[7] := A_WinDir . "\System32\kernel32.dll"
		case "title-moved": OnMessage(0xD, MovedTitle)
		default: Fault := Variant
	}
	A_Args.Length := 0
	A_Args.Push(Values*)
	HookExports()
	OnExit(MainReport)
}

MainReport(*) {
	Say("state: " . (IsObject(HarnessState) ? Shown(HarnessState) : "none"))
	Say("document: " . FakeEditor.Doc)
	Say("log: " . Drain())
	Say("process-handles: " . OwnProcessHandles().Length)
	if IsObject(HarnessState)
		Say("scheduled: " . (IsObject(HarnessState.Scheduled) ? "a step" : HarnessState.Scheduled))
}
