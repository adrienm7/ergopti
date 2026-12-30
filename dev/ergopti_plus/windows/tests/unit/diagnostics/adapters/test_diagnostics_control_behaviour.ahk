; tests/unit/diagnostics/adapters/test_diagnostics_control_behaviour.ahk

; ==============================================================================
; MODULE: Diagnostics Control Adapter Tests
; DESCRIPTION:
; The registered window message, the process lifetime, the one-shot timer and
; the native system information, each checked against the operating system.
; ==============================================================================





; ===================================
; ===================================
; ======= 1/ Message and life =======
; ===================================
; ===================================

_DCB_Message() {
	Message := HealthCheck_ControlMessage()
	; Registered messages share the atom table of the clipboard formats, so the
	; system can name the one it was given.
	Name := Buffer(512, 0)
	Length := DllCall("User32\GetClipboardFormatNameW", "UInt", Message, "Ptr", Name, "Int", 256, "Int")
	AssertTrue(Length > 0, "a registered message has a name")
	AssertTrue(RegExMatch(StrGet(Name, Length, "UTF-16"), "^\w+\.Diagnostics\.Open\.v1$"),
		"the versioned name another process registers: " . StrGet(Name, Length, "UTF-16"))
	AssertTrue(Message >= 0xC000 && Message <= 0xFFFF, "in the registered range")
	AssertEqual(Message, HealthCheck_ControlMessage(), "stable across calls")
}
Test("Diagnostics control: the message is the versioned registered name (diagnostics-control)", _DCB_Message)

_DCB_Creation() {
	Times := Buffer(32, 0)
	Process := DllCall("Kernel32\OpenProcess", "UInt", 0x1000, "Int", 0, "UInt", ProcessExist(), "Ptr")
	try
		AssertTrue(DllCall("Kernel32\GetProcessTimes", "Ptr", Process, "Ptr", Times,
			"Ptr", Times.Ptr + 8, "Ptr", Times.Ptr + 16, "Ptr", Times.Ptr + 24, "Int"), "independent read")
	finally DllCall("Kernel32\CloseHandle", "Ptr", Process)
	Creation := HealthCheck_ControlCreationTime()
	AssertEqual(NumGet(Times, 0, "UInt64"), Creation, "this process's creation instant")
	Now := 0
	DllCall("Kernel32\GetSystemTimeAsFileTime", "Int64*", &Now)
	AssertTrue(Creation > 0 && Creation <= Now, "a past instant, not a duration or an exit time")
}
Test("Diagnostics control: the lifetime is the creation time (diagnostics-control)", _DCB_Creation)





; =================================
; =================================
; ======= 2/ One-shot timer =======
; =================================
; =================================

_DCB_Timer() {
	Fired := []
	Callback := () => Fired.Push(1)
	try {
		for Bad in [1, 250, -1.5, "-10"]
			AssertThrows(HealthCheck_ControlTimer.Bind(Callback, Bad), "refused period " . Bad)
		Sleep(60) ; host-bound: Windows delivers the posted message on its own schedule
		AssertEqual(0, Fired.Length, "a refused period arms nothing")
		HealthCheck_ControlTimer(Callback, -10)
		Sleep(120) ; host-bound: Windows delivers the posted message on its own schedule
		AssertEqual(1, Fired.Length, "a negative period runs once and only once")
		HealthCheck_ControlTimer(Callback, -40)
		HealthCheck_ControlTimer(Callback, 0)
		Sleep(120) ; host-bound: a delivery that must not happen can only be observed over a window
		AssertEqual(1, Fired.Length, "zero cancels the pending run")
	} finally
		SetTimer(Callback, 0)
}
Test("Diagnostics control: only cancellation or one deferred run (diagnostics-control)", _DCB_Timer)





; =====================================
; =====================================
; ======= 3/ System information =======
; =====================================
; =====================================

_DCB_SystemInfo() {
	Info := Buffer(48, 0)
	HealthCheck_NativeSystemInfo(Info)
	AssertEqual(4096, NumGet(Info, 4, "UInt"), "page size")
	AssertTrue(NumGet(Info, 32, "UInt") >= 1, "at least one processor")
	AssertThrows(() => HealthCheck_NativeSystemInfo(Buffer(47, 0)), "a short buffer is refused")
	AssertThrows(() => HealthCheck_NativeSystemInfo(0), "a non-buffer is refused")
}
Test("Diagnostics control: system information fills a full-size buffer (diagnostics-control)", _DCB_SystemInfo)
