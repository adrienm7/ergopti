; tests/unit/ai/nav_event_owner/test_native_call_receipts.ahk

; ==============================================================================
; MODULE: Native Call Receipts
; DESCRIPTION:
; The export each adapter asks for, the arguments it sends and what it makes of
; every native status. The exports are fakes: no DLL is loaded.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===============================
; ===============================
; ======= 1/ Status rules =======
; ===============================
; ===============================
_LNQN_RequireOkCase() {
	AssertEqual(1, _LLM_NavEventOwnerNativeRequireOk(0, "Operation"), "zero is the only success")
	State := {Status: 1234}
	_LNQF_WithExport("ErgoptiNav_GetLastOsError", 0, State, Body)
	Body(Asked) {
		for Status in [1, -1, 5, 7, 10] {
			Failure := _LNQN_Failure(_LLM_NavEventOwnerNativeRequireOk.Bind(Status, "Operation"))
			AssertEqual("Operation failed with status " . Status, Failure.Message)
			AssertEqual(Status, Failure.NativeStatus)
			AssertEqual(0, Failure.NativeErrorCode, "status " . Status . " has no Win32 error")
		}
		AssertEqual(0, Asked.Length, "only status 6 reads the Win32 error")
		Failure := _LNQN_Failure(_LLM_NavEventOwnerNativeRequireOk.Bind(6, "Operation"))
		AssertEqual("Operation failed with status 6, Win32 1234", Failure.Message)
		AssertEqual(6, Failure.NativeStatus)
		AssertEqual(1234, Failure.NativeErrorCode)
		State.Status := 0
		Failure := _LNQN_Failure(_LLM_NavEventOwnerNativeRequireOk.Bind(6, "Operation"))
		AssertEqual("Operation failed with status 6", Failure.Message, "no Win32 error is named when there is none")
	}
	_LNQF_WithExports(Map(), (Asked) => AssertEqual("Operation failed with status 6",
		_LNQF_Refusal(_LLM_NavEventOwnerNativeRequireOk.Bind(6, "Operation")),
		"an unreadable Win32 error keeps the first failure"))
}

_LNQN_Failure(Fn) {
	try Fn.Call()
	catch as Err
		return Err
	throw Error("the call must fail")
}
Test("native call receipts: a refusal names its operation, status and Win32 error", _LNQN_RequireOkCase)





; ===================================
; ===================================
; ======= 2/ Plain operations =======
; ===================================
; ===================================
; Calls that answer 1 or fail: [adapter, export, arguments sent, operation name].
_LNQN_PlainCalls() {
	return [[_LLM_NavEventOwnerNativeSuspend, "ErgoptiNav_SetSuspended", [1], "Navigation owner suspend transition"],
		[_LLM_NavEventOwnerNativeCommitTerminalCapture, "ErgoptiNav_CommitTerminalCapture", [901], "Terminal keyboard capture commit"],
		[_LLM_NavEventOwnerNativeAbortTerminalCapture, "ErgoptiNav_AbortTerminalCapture", [901], "Terminal keyboard capture abort"],
		[_LLM_NavEventOwnerNativeCommitPlan, "ErgoptiNav_CommitPlan", [41], "Navigation owner plan commit"],
		[_LLM_NavEventOwnerNativeCommitProfileSwap, "ErgoptiNav_CommitProfileSwap", [77], "Profile hotkey owner commit"],
		[_LLM_NavEventOwnerNativeAbortProfileSwap, "ErgoptiNav_AbortProfileSwap", [77], "Profile hotkey owner abort"],
		[_LLM_NavEventOwnerNativeCommitSwap, "ErgoptiNav_CommitOwnerSwap", [77], "Navigation owner surface commit"],
		[_LLM_NavEventOwnerNativeAbortSwap, "ErgoptiNav_AbortOwnerSwap", [77], "Navigation owner surface abort"],
		[_LLM_NavEventOwnerNativeClaimOwner, "ErgoptiNav_ClaimOwner", [901, 7], "Navigation owner acceptance claim"],
		[_LLM_NavEventOwnerNativeCompleteReceipt, "ErgoptiNav_CompleteReceipt", [3, 901, 7], "Navigation receipt completion"]]
}

_LNQN_PlainCase() {
	for Row in _LNQN_PlainCalls()
		_LNQN_AssertPlain(Row[1], Row[2], Row[3], Row[4])
}

_LNQN_AssertPlain(Adapter, Export, Sent, Operation) {
	State := {Status: 0}
	_LNQF_WithExport(Export, Sent.Length, State, Body)
	Body(Asked) {
		AssertEqual(1, Adapter.Call(Sent*), Export . " acknowledged")
		AssertEqual(1, State.Calls.Length, Export . " called once")
		for Index, Value in Sent
			AssertEqual(Value, State.Calls[1][Index] & 0xFFFF, Export . " argument " . Index)
		for Status in [2, 9, -1] {
			State.Status := Status
			_LNQF_AssertRefused(Operation . " failed with status " . Status, Adapter.Bind(Sent*))
		}
	}
}
Test("native call receipts: a plain operation acknowledges or fails by name", _LNQN_PlainCase)

; A busy or stale answer is a refusal for these calls, never an error.
_LNQN_SoftRefusalCase() {
	State := {Status: 5}
	_LNQF_WithExport("ErgoptiNav_ClaimOwner", 2, State, (Asked) => (
		AssertEqual(0, _LLM_NavEventOwnerNativeClaimOwner(901, 1), "a busy owner"),
		State.Status := 8,
		AssertEqual(0, _LLM_NavEventOwnerNativeClaimOwner(901, 1), "a stale owner")))
	State.Status := 4
	_LNQF_WithExport("ErgoptiNav_PollReceipt", 1, State, (Asked) => (
		AssertEqual(0, _LLM_NavEventOwnerNativePollReceipt(), "an empty receipt queue"),
		State.Status := 5,
		_LNQF_AssertRefused("Navigation receipt poll failed with status 5", _LLM_NavEventOwnerNativePollReceipt)))
	State.Status := 8
	_LNQF_WithExport("ErgoptiNav_GetTerminalCapture", 2, State, (Asked) => (
		AssertEqual(0, _LLM_NavEventOwnerNativeGetTerminalCapture(901), "no such capture"),
		State.Status := 5,
		_LNQF_AssertRefused("Terminal keyboard capture snapshot failed with status 5",
			_LLM_NavEventOwnerNativeGetTerminalCapture.Bind(901))))
	State.Status := 5
	_LNQF_WithExport("ErgoptiNav_GetOwner", 1, State, (Asked) => (
		AssertEqual(0, _LLM_NavEventOwnerNativeGetOwner(901), "no owner"),
		State.Status := 8,
		_LNQF_AssertRefused("Navigation owner snapshot failed with status 8", _LLM_NavEventOwnerNativeGetOwner.Bind(901))))
}
Test("native call receipts: a busy or empty owner is a refusal, not a failure", _LNQN_SoftRefusalCase)





; ==================================
; ==================================
; ======= 3/ Returned counts =======
; ==================================
; ==================================
_LNQN_CountCase() {
	State := {Status: 0, Write: (Args) => NumPut("UShort", 0x1F5, Args[2])}
	_LNQF_WithExport("ErgoptiNav_ProfilePendingMask", 2, State, (Asked) => (
		AssertEqual(0x1F5, _LLM_NavEventOwnerNativeProfilePendingMask(901)),
		AssertEqual(901, State.Calls[1][1]),
		State.Status := 3,
		_LNQF_AssertRefused("Profile hotkey receipt retention query failed with status 3",
			_LLM_NavEventOwnerNativeProfilePendingMask.Bind(901))))
	State := {Status: 0, Write: (Args) => NumPut("UInt", 0x10002, Args[2])}
	_LNQF_WithExport("ErgoptiNav_PendingForToken", 2, State, (Asked) => (
		AssertEqual(0x10002, _LLM_NavEventOwnerNativePendingForToken(902)),
		AssertEqual(902, State.Calls[1][1]),
		State.Status := 3,
		_LNQF_AssertRefused("Navigation receipt retention query failed with status 3",
			_LLM_NavEventOwnerNativePendingForToken.Bind(902))))
	; An export that writes nothing leaves the count at zero.
	State := {Status: 0}
	_LNQF_WithExport("ErgoptiNav_ProfilePendingMask", 2, State,
		(Asked) => AssertEqual(0, _LLM_NavEventOwnerNativeProfilePendingMask(901)))
	_LNQF_WithExport("ErgoptiNav_PendingForToken", 2, State,
		(Asked) => AssertEqual(0, _LLM_NavEventOwnerNativePendingForToken(901)))
	_LNQF_WithExport("ErgoptiNav_CanStop", 1, State,
		(Asked) => AssertEqual(0, _LLM_NavEventOwnerNativeCanStop(), "an unanswered debt query cannot stop"))
}
Test("native call receipts: a returned count is read from its own slot", _LNQN_CountCase)

_LNQN_CanStopCase() {
	State := {Status: 0, Answer: 1}
	State.Write := (Args) => NumPut("UChar", State.Answer, Args[1])
	_LNQF_WithExport("ErgoptiNav_CanStop", 1, State, Body)
	Body(Asked) {
		for Row in [[1, 1], [0, 0], [2, 0]] {
			State.Answer := Row[1]
			AssertEqual(Row[2], _LLM_NavEventOwnerNativeCanStop(), "answer " . Row[1])
		}
		State.Status := 7
		_LNQF_AssertRefused("Navigation owner terminal-debt query failed with status 7", _LLM_NavEventOwnerNativeCanStop)
	}
}
Test("native call receipts: only an exact yes lets the owner stop", _LNQN_CanStopCase)

_LNQN_HeldListCase() {
	State := {Status: 0, Write: (Args) => (NumPut("UInt64", 0x1234, Args[2], 0), NumPut("UInt", 1, Args[4]))}
	_LNQF_WithExport("ErgoptiNav_ListTerminalHeldRecipes", 4, State, Body)
	Body(Asked) {
		Ids := Buffer(512, 0)
		Reply := _LLM_NavEventOwnerNativeListTerminalHeldRecipes(901, Ids, 64)
		AssertEqual(2, Reply.Count)
		AssertEqual(0, Reply["status"])
		AssertEqual(1, Reply["count"])
		AssertEqual(0x1234, NumGet(Ids, 0, "UInt64"))
		AssertEqual(901, State.Calls[1][1])
		AssertEqual(64, State.Calls[1][3] & 0xFFFFFFFF)
		State.Status := -9, State.DeleteProp("Write")
		Reply := _LLM_NavEventOwnerNativeListTerminalHeldRecipes(1, Buffer(8, 0), 1)
		AssertEqual(-9, Reply["status"], "a refusal crosses with its sign")
		AssertEqual(0, Reply["count"])
		AssertEqual(0, _LLM_NavEventOwnerNativeListTerminalHeldRecipes(1, Buffer(0), 0)["count"], "an empty list is valid")
		Calls := State.Calls.Length
		for Args in [[0, Ids, 64], [-1, Ids, 64], ["1", Ids, 64], [1, Ids, "64"], [1, Ids, -1], [1, Buffer(520), 65],
				[1, 0, 64], [1, Buffer(511), 64], [1, Buffer(513), 64], [1, Buffer(8), 0]]
			_LNQF_AssertRefused("The held terminal recipe output buffer is invalid.",
				_LLM_NavEventOwnerNativeListTerminalHeldRecipes.Bind(Args*), "held list arguments " . A_Index)
		AssertEqual(Calls, State.Calls.Length, "no invalid buffer reaches the native side")
	}
}
Test("native call receipts: the held list needs an exact buffer", _LNQN_HeldListCase)

_LNQN_LastErrorCase() {
	global _LLM_NavEventOwnerModule
	Saved := _LLM_NavEventOwnerModule
	State := {Status: 87}
	try {
		_LNQF_WithExport("ErgoptiNav_GetLastOsError", 0, State, Body)
	} finally _LLM_NavEventOwnerModule := Saved
	Body(Asked) {
		_LLM_NavEventOwnerModule := 0
		AssertEqual(0, _LLM_NavEventOwnerNativeGetLastOsError(), "an unloaded owner has no error")
		AssertEqual(0, LLM_NavEventOwner_HookHealth(), "an unloaded owner has no counters")
		AssertEqual(0, Asked.Length, "health never loads the owner")
		_LLM_NavEventOwnerModule := 1
		AssertEqual(87, _LLM_NavEventOwnerNativeGetLastOsError())
		AssertEqual(1, _LLM_NavEventOwnerNativeUnload(), "the module stays loaded until the process ends")
	}
}
Test("native call receipts: health never loads the owner", _LNQN_LastErrorCase)





; ===================================
; ===================================
; ======= 4/ Returned records =======
; ===================================
; ===================================
_LNQN_CaptureSnapshotCase() {
	State := {Status: 0, Write: (Args) => NumPut("UInt64", 0x1122334455667788, "UInt", 0xA1000001, "UInt", 0xA2000002,
		"UInt", 0xA3000003, "UInt", 0xA4000004, "UInt", 0xA5000005, Args[2])}
	_LNQF_WithExport("ErgoptiNav_GetTerminalCapture", 2, State, Body)
	Body(Asked) {
		Snapshot := _LLM_NavEventOwnerNativeGetTerminalCapture(901)
		for Name, Value in Map("token", 0x1122334455667788, "phase", 0xA1000001, "queued", 0xA2000002,
				"replayed", 0xA3000003, "last_os_error", 0xA4000004, "release_kind", 0xA5000005)
			AssertEqual(Value, Snapshot[Name], Name)
		AssertEqual(6, Snapshot.Count)
		AssertEqual(901, State.Calls[1][1])
	}
}
Test("native call receipts: a capture snapshot keeps its six fields", _LNQN_CaptureSnapshotCase)

_LNQN_ReceiptCase() {
	State := {Status: 0, Write: (Args) => NumPut("UInt64", 11, "UInt64", 12, "UInt64", 13, "UInt64", 14, "UChar", 15,
		"UChar", 16, "Char", -1, "UChar", 18, "UChar", 19, "UChar", 200, Args[1])}
	_LNQF_WithExport("ErgoptiNav_PollReceipt", 1, State, Body)
	Body(Asked) {
		Receipt := _LLM_NavEventOwnerNativePollReceipt()
		for Name, Value in Map("seq", 11, "owner_token", 12, "owner_epoch", 13, "plan_generation", 14, "route_idx", 15,
				"action", 16, "delta", -1, "from_idx", 18, "target_idx", 19, "pass_through", 200)
			AssertEqual(Value, Receipt[Name], Name)
		AssertEqual(10, Receipt.Count)
	}
}
Test("native call receipts: a navigation receipt keeps its ten fields", _LNQN_ReceiptCase)

_LNQN_OwnerSnapshotCase() {
	State := {Status: 0, Write: (Args) => NumPut("UInt64", 901, "UInt64", 902, "UChar", 5, "UChar", 3, "UChar", 1, Args[1])}
	_LNQF_WithExport("ErgoptiNav_GetOwner", 1, State, (Asked) => (
		AssertEqual(3, _LLM_NavEventOwnerNativeGetOwner(901), "the active index of the named owner"),
		AssertEqual(0, _LLM_NavEventOwnerNativeGetOwner(902), "another owner has no index here")))
}
Test("native call receipts: an index belongs to the owner that asked", _LNQN_OwnerSnapshotCase)
