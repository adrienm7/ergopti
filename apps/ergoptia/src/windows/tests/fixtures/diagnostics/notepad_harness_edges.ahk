; tests/fixtures/diagnostics/notepad_harness_edges.ahk

; ==============================================================================
; MODULE: Notepad Diagnostic Harness Edges
; DESCRIPTION:
; The cases at the edge of what the diagnostic accepts: an empty document, an
; editor that does not answer, a window lost before it is focused, and what an
; earlier case left behind. Each is printed as « name: what it answered ».
; ==============================================================================

#Requires AutoHotkey v2.0

EdgeCases() {
	T := OwnedTarget()
	EdgeMessages(T)
	EdgeFocus(T)
	EdgeWait()
	EdgeCallers(T)
}

EdgeMessages(T) {
	H := T.Handle, P := T.Pid, W := T.Window, C := T.Control
	FakeEditor.Reset("abc")
	ProbeSend(H, P, W, C, 0xE)
	Say("length-message: " . Sent())
	FakeEditor.Reset()
	Outcome("read-empty", () => "[" . ProbeRead(H, P, W, C) . "]")
	Outcome("snapshot-empty", () => Described(CoordinateSnapshot(H, P, W, C)))
	FakeEditor.Silent := true
	Outcome("selection-silent", () => Pair(ProbeSelection(H, P, W, C)))
	FakeEditor.Silent := false
}

EdgeFocus(T) {
	Run(A_ComSpec . " /c exit", , "Hide", &Gone)
	Dead := DllCall("OpenProcess", "UInt", 0x101000, "Int", false, "UInt", Gone, "Ptr")
	ProcessWaitClose(Gone, 10) ; host-bound: « cmd /c exit » ends at once
	Outcome("focus-dead", () => WorkerFocus(T.Pid, T.Window, T.Control, Dead))
	Other := Gui("+AlwaysOnTop", "other"), Other.Add("Edit").Focus(), Other.Show("w100 h50")
	WinWaitActive("ahk_id " . Other.Hwnd, , 2) ; host-bound: a child without the framework asks once
	Outcome("seed-focus", () => (CallerSeed(T, "abc", 1), DllCall("GetForegroundWindow", "Ptr") == T.Window))
	Other.Destroy()
}

; An owner that a timer settles: the wait leaves the processor to others.
EdgeWait() {
	global _TEXT_NATIVE_OWNER := { Live: true }
	State := NewState(), Calls := 0
	State.Scheduled := (*) => Calls += 1
	Settle() {
		global _TEXT_NATIVE_OWNER := 0
	}
	SetTimer(Settle, -300)
	CallerWait(State)
	Say("wait-paced: " . (Calls > 1 && Calls <= 40))
}

EdgeCallers(T) {
	global _TextSenderNativeTestPort, LAIET_CONTROL, _LLM_Bridge_Buffer, FocusAnswer, Fault, HostResolvers
	global _TEXT_NATIVE_OWNER := 0
	State := NewState()
	FocusAnswer := Map("hwnd", T.Window, "control", T.Control, "pid", T.Pid)
	LAIET_CONTROL := T.Control
	_TextSenderNativeTestPort := Map("focus", _TextSenderNativeFocus,
		"begin", CallerNativeBegin.Bind(State), "poll", CallerNativePoll.Bind(State),
		"decide", (Id, Commit) => DllCall(State.Decide, "UInt64", Id, "UInt", Commit, "Int"),
		"close", CallerNativeClose.Bind(State), "schedule", (Fn) => State.Scheduled := Fn)
	Scenario := { Seed: "abc", Deleted: "c", Count: 1, Inserted: "d", Expected: "abd", Caret: 3 }
	Callers := Map("llm", () => CallerLlm(T, State, Scenario), "hse", () => CallerHse(T, State, "ct★", "c’est", "", "c’est"))
	for Name, Caller in Callers {
		Fault := "none", HostResolvers := 0
		FakeEditor.Reset("stale"), Drain()
		Outcome(Name, Caller)
		Say(Name . "-host: " . (IsObject(HostResolvers) && HostResolvers[1].Call()["Hwnd"] == T.Window))
		; The worker is never asked, while an earlier case left its success behind.
		Fault := "unpolled", State.Phase := 4, _TEXT_NATIVE_OWNER := 0
		FakeEditor.Reset("stale"), Drain()
		Outcome(Name . "-unpolled", Caller)
	}
}

; How many handles of this very process are open; the harness holds one of them.
OwnProcessHandles() {
	static HIGHEST := 8192, STEP := 4
	Self := DllCall("GetCurrentProcessId"), Count := 0
	loop HIGHEST // STEP
		Count += DllCall("GetProcessId", "Ptr", A_Index * STEP, "UInt") == Self
	return Count
}
