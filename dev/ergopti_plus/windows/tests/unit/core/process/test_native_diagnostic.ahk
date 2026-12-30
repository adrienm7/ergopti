; tests/unit/core/process/test_native_diagnostic.ahk

; ==============================================================================
; MODULE: Native State Diagnostic Tests
; DESCRIPTION:
; A diagnostic asks the driver's own keyboard library how it stands, without
; loading it and without touching it while it starts or stops. What the library
; refuses is written as refused, never as a healthy state.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\support\core\native_calls.ahk

; Asks for the diagnostic of a library that answers what the test wrote.
; @param Library {Object} Path, CanStop, StopStatus, Missing, CaptureStatus, Capture.
; @param State {Map} The driver's globals to change, by name.
; @returns {Array} The four rows, each with its values; Asked counts the questions.
_NDG_Read(Library := {}, State := Map()) {
	global _VendorDir
	Take(Name, Usual) => Library.HasOwnProp(Name) ? Library.%Name% : Usual
	Rows := [Map("values", Map()), Map("values", Map()), Map("values", Map()), Map("values", Map())]
	Rows.Asked := ""
	Path := Take("Path", StrReplace(_VendorDir, "/", "\") . "\ergopti_nav_owner.dll")
	Name(Kinds*) {
		AssertEqual(4040, Kinds[2])
		StrPut(Path, Kinds[4], "UTF-16")
		return Take("Length", StrLen(Path))
	}
	Find(Kinds*) {
		AssertEqual(4040, Kinds[2])
		return Kinds[4] == Take("Missing", "") ? 0 : Kinds[4] == "ErgoptiNav_CanStop" ? 0x7F000101 : Kinds[4] == "ErgoptiNav_GetTerminalCapture" ? 0x7F000102 : 0
	}
	Stop(Kind, Target, *) {
		Rows.Asked .= "stop "
		%Target% := Take("CanStop", 1)
		return Take("StopStatus", 0)
	}
	Capture(Kind, Token, BufferKind, Snapshot, *) {
		Rows.Asked .= "capture " . Token . " "
		NumPut("UInt64", Take("Token", Token), "UInt", 11, "UInt", 12, "UInt", 13, "UInt", 14, "UInt", 15, Snapshot)
		return Take("CaptureStatus", 0)
	}
	Usual := Map("_LLM_NavEventOwnerStarted", true, "_LLM_NavEventOwnerModule", 4040, "_LLM_TerminalOutputRecords", Map(),
		"_LLM_TerminalOutputUnknown", 0, "_HSE_TerminalOwner", 0, "_HSE_TerminalReplayPending", 0)
	for Key in _NDG_Busy()
		Usual[Key] := false
	Usual["_LLM_NavEventOwnerPort"] := 0
	for Key, Value in State
		Usual[Key] := Value
	Saved := _NDG_Put(Usual)
	try
		NativeCalls_With([["Kernel32\GetModuleFileNameW", Name], ["Kernel32\GetProcAddress", Find], [0x7F000101, Stop], [0x7F000102, Capture]],
			() => _DiagSnapshot_ResidentNativeReads(Rows))
	finally
		_NDG_Put(Saved)
	return Rows
}

; Gives the driver's globals these values, and returns the former ones.
_NDG_Put(Values) {
	global
	local Former := Map(), Key, Value
	for Key, Value in Values
		Former[Key] := %Key%, %Key% := Value
	return Former
}

; The states in which the library belongs to a change under way.
_NDG_Busy() => ["_LLM_NavEventOwnerStarting", "_LLM_NavEventOwnerStopping", "_LLM_NavEventOwnerQuarantined",
	"_LLM_NavEventOwnerStopPending", "_LLM_NavEventOwnerStartRollbackPending", "_LLM_NavEventOwnerStartCancelled",
	"_LLM_NavEventOwnerLifecycleQuiesced", "_LLM_NavEventOwnerShutdownFenced", "_LLM_NavEventOwnerDrainActive"]

_NDG_Untouched() {
	for Key in _NDG_Busy()
		AssertEqual("", _NDG_Read(, Map(Key, true)).Asked, Key)
	for Key, Value in Map("_LLM_NavEventOwnerStarted", false, "_LLM_NavEventOwnerModule", 0, "_LLM_NavEventOwnerPort", Map())
		AssertEqual("", _NDG_Read(, Map(Key, Value)).Asked, Key)
	AssertEqual("", _NDG_Read({Path: "C:\other\ergopti_nav_owner.dll"}).Asked, "another library of that name")
	AssertEqual("", _NDG_Read({Length: 0}).Asked)
	AssertEqual("", _NDG_Read({Length: 32768}).Asked, "a path cut short")
	for Missing in ["ErgoptiNav_CanStop", "ErgoptiNav_GetTerminalCapture"]
		AssertEqual("", _NDG_Read({Missing: Missing}).Asked, "a library of another version")
	AssertEqual("stop ", _NDG_Read().Asked)
}
Test("native diagnostic: a library that changes state is left alone", _NDG_Untouched)

_NDG_Drain() {
	Row := _NDG_Read()[4]
	AssertEqual("PASS native_readonly native_aggregate_drain_observed", Row["status"] . " " . Row["scope"] . " " . Row["reason"])
	Values := Row["values"]
	AssertEqual("0 1 0 0 0", Values["native_status"] . " " . Values["can_stop"] . " " . Values["record_count"] . " " . Values["pending_count"] . " " . Values["unknown_count"])
	AssertTrue(Row["duration_ms"] >= 0 && Row["duration_ms"] < A_TickCount)
	AssertEqual(false, Row.Has("errors"))
	Records := Map(1, Map("pending", true, "unknown", false), 2, Map("pending", true, "unknown", true), 3, Map("pending", false, "unknown", false))
	Values := _NDG_Read({CanStop: 0}, Map("_LLM_TerminalOutputRecords", Records, "_LLM_TerminalOutputUnknown", {}))[4]["values"]
	AssertEqual("0 3 2 2", Values["can_stop"] . " " . Values["record_count"] . " " . Values["pending_count"] . " " . Values["unknown_count"])
	Row := _NDG_Read({StopStatus: 7})[4]
	AssertEqual("FAIL native_query_refused 7 -1", Row["status"] . " " . Row["reason"] . " " . Row["values"]["native_status"] . " " . Row["values"]["can_stop"])
	AssertEqual(7, Row["errors"][1]["native_status"])
}
Test("native diagnostic: what the library holds is counted", _NDG_Drain)

_NDG_Capture() {
	Owner := Map("Id", 31), Pending := Map("Token", 32)
	Rows := _NDG_Read(, Map("_HSE_TerminalOwner", Owner, "_HSE_TerminalReplayPending", Pending))
	AssertEqual("stop capture 31 ", Rows.Asked, "the capture in progress first")
	Row := Rows[3], Values := Row["values"]
	AssertEqual("PASS native_readonly native_capture_state_observed 0", Row["status"] . " " . Row["scope"] . " " . Row["reason"] . " " . Values["native_status"])
	AssertEqual("31 11 12 13 14 15", Values["token"] . " " . Values["phase"] . " " . Values["queued"] . " " . Values["replayed"] . " " . Values["last_os_error"] . " " . Values["release_kind"])
	AssertTrue(Row["duration_ms"] >= 0 && Row["duration_ms"] < A_TickCount && !Row.Has("errors"))
	AssertEqual("stop capture 32 ", _NDG_Read(, Map("_HSE_TerminalReplayPending", Pending)).Asked, "else the one to replay")
	Scripted := Map("Id", 31, "Port", Map())
	AssertEqual("stop capture 32 ", _NDG_Read(, Map("_HSE_TerminalOwner", Scripted, "_HSE_TerminalReplayPending", Pending)).Asked)
	AssertEqual("stop ", _NDG_Read(, Map("_HSE_TerminalReplayPending", Map("Token", 32, "Port", Map()))).Asked)
	for Bad in [Map(), Map("Id", 0), Map("Id", -1), Map("Id", "31")]
		AssertEqual("stop ", _NDG_Read(, Map("_HSE_TerminalOwner", Bad, "_HSE_TerminalReplayPending", Pending)).Asked, "a capture without a number")
	AssertEqual("stop ", _NDG_Read(, Map("_HSE_TerminalReplayPending", Map())).Asked)
	for Status, Expected in Map(8, "UNRUN 0", 5, "FAIL 1") {
		Row := _NDG_Read({CaptureStatus: Status}, Map("_HSE_TerminalOwner", Owner))[3]
		AssertEqual(Expected . " native_capture_not_present " . Status, Row["status"] . " " . Row.Has("errors") . " " . Row["reason"] . " " . Row["values"]["native_status"])
		AssertEqual(false, Row["values"].Has("token"), "nothing is read from a refusal")
	}
	AssertEqual(5, _NDG_Read({CaptureStatus: 5}, Map("_HSE_TerminalOwner", Owner))[3]["errors"][1]["native_status"])
	AssertEqual("Error: Native capture identity changed during its diagnostic read.", _PLCH_Refusal(() => _NDG_Read({Token: 99}, Map("_HSE_TerminalOwner", Owner))))
}
Test("native diagnostic: the capture in progress is read, not taken", _NDG_Capture)
