; tests/unit/ai/ui_mutation/test_profiles_hotkeys.ahk

; ==============================================================================
; MODULE: AI Window Mutation Tests: profile hotkeys
; DESCRIPTION:
; The Ctrl+<n> registration protocol, its bounded retries and fatal reset, the
; predicates that let a chord through, and the native profile owner calls.
; The registration ports are those of test_profile_hotkey_transaction.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0




; ===================================
; ===================================
; ======= 1/ Seams ==================
; ===================================
; ===================================

global _PRF_Logs := []
global _PRF_Native := Map()

_PRF_Log(Component, Format, Args*) {
	global _PRF_Logs
	_PRF_Logs.Push([Component, Format, Args.Length ? Args[1] : ""])
}

; Each case starts with no owner, five user profiles and recording stubs.
_PRF_Keys(Body) {
	_LPHT_WithFixture(_PRF_KeysRun.Bind(Body))
}

_PRF_KeysRun(Body) {
	global _PRF_Logs, _PRF_Calls, _PRF_Native
	_PRF_Logs := [], _PRF_Calls := []
	; Answers of the stubbed native event owner.
	_PRF_Native := Map("admissible", true, "matches", false, "begin", 1, "commit", "committed", "abort", "aborted")
	try {
		_PRF_Stub(LoggerError, _PRF_Log)
		_PRF_Stub(LLM_NavEventOwner_ProfileCandidateIsAdmissible,
			(Ids) => (_PRF_Record("admissible", Ids), _PRF_Native["admissible"]))
		_PRF_Stub(LLM_NavEventOwner_ProfileSurfaceMatches,
			(Order, Enabled) => (_PRF_Record("matches", Order, Enabled), _PRF_Native["matches"]))
		_PRF_Stub(LLM_NavEventOwner_BeginProfileSwap, _PRF_Begin)
		_PRF_Stub(LLM_NavEventOwner_CommitProfileSwap, (Tx) => (_PRF_Record("commit", Tx), _PRF_Native["commit"]))
		_PRF_Stub(LLM_NavEventOwner_AbortProfileSwap, (Tx) => (_PRF_Record("abort", Tx), _PRF_Native["abort"]))
		Body()
	} finally _PRF_Unstub()
}

_PRF_Begin(Args*) {
	global _PRF_Native
	_PRF_Record("begin", Args*)
	return _PRF_Native["begin"] == 1 ? Map("token", 1) : _PRF_Native["begin"]
}

; Replaces the three native registration ports, so a call without injected ports
; can never install a real hotkey.
_PRF_StubNativePorts() {
	_PRF_Stub(_LLM_Menu_ProfileNativeHotkey, _LPHT_Hotkey)
	_PRF_Stub(_LLM_Menu_ProfileNativeHotIf, _LPHT_HotIf)
	_PRF_Stub(_LLM_Menu_ProfileNativeSelect, _LPHT_Select)
}

_PRF_NoResolver(*) {
	return false
}




; ====================================
; ====================================
; ======= 2/ Registration ============
; ====================================
; ====================================

_PRF_BindSuccess() {
	global _LLM_Menu_ProfileHotkeyOwner, _LLM_Menu_ProfileHotkeyFailureCount
	global _LPHT_Hotkeys, _LPHT_HotkeyCalls, _LPHT_OpenCalls, _LPHT_CloseCalls, _LPHT_NativeCriticalSamples
	global _LLM_PROFILE_HOTKEY_PRED
	_LLM_Menu_ProfileHotkeyFailureCount := 2
	Critical(41)
	try {
		AssertEqual(1, _LPHT_ProfileBindSelectPort())
		AssertEqual(41, A_IsCritical)
	} finally Critical("Off")
	Owner := _LLM_Menu_ProfileHotkeyOwner
	AssertEqual(1, Owner["ready"] ? 1 : 0)
	AssertEqual(0, Owner["degraded"] ? 1 : 0)
	AssertEqual(0, Owner["native"] ? 1 : 0, "injected ports never install the native owner")
	AssertEqual(9, Owner["plan"].Length)
	AssertEqual(0, _LLM_Menu_ProfileHotkeyFailureCount)
	AssertEqual(9, _LPHT_HotkeyCalls)
	AssertEqual(1, _LPHT_OpenCalls)
	AssertEqual(1, _LPHT_CloseCalls)
	for Index, Entry in Owner["plan"] {
		AssertEqual("^" . Index, Entry["spec"])
		AssertEqual(Index, Entry["profile_idx"])
		AssertTrue(_LPHT_Hotkeys.Has(Entry["native_spec"]), "registered under the native spelling")
		Record := _LPHT_Hotkeys[Entry["native_spec"]]
		AssertTrue(Record["predicate"] == _LLM_PROFILE_HOTKEY_PRED)
		AssertTrue(Record["callback"] == Entry["callback"])
	}
	AssertTrue(_LPHT_NativeCriticalSamples[1] != 0, "registration runs under Critical")
	AssertEqual(1, _LPHT_ProfileBindSelectPort(), "a published owner is reused")
	AssertEqual(9, _LPHT_HotkeyCalls)
	Owner["ready"] := false
	AssertEqual(-1, _LPHT_ProfileBindSelectPort(), "a published but unready owner is degraded")
	AssertEqual(9, _LPHT_HotkeyCalls)
}
Test("profiles hotkeys: registration publishes nine inert-safe variants once", _PRF_Keys.Bind(_PRF_BindSuccess))

_PRF_BindRetries() {
	global _LLM_Menu_ProfileHotkeyOwner, _LLM_Menu_ProfileHotkeyFailureCount
	global _LPHT_FaultSpec, _LPHT_FaultMode, _PRF_Logs, _LPHT_CloseCalls
	_LPHT_FaultSpec := "^3", _LPHT_FaultMode := "before"
	Logged := []
	LogFn := (Message) => Logged.Push(Message)
	for Attempt in [1, 2] {
		AssertEqual(0, LLM_Menu_BindProfileHotkeys(_LPHT_Hotkey, _LPHT_HotIf, LogFn, _LPHT_ForceReset))
		AssertEqual(Attempt, _LLM_Menu_ProfileHotkeyFailureCount)
		AssertFalse(_LLM_Menu_ProfileHotkeyOwner is Map)
		AssertTrue(_LLM_Menu_ProfileHotkeyRetryPending())
		AssertEqual(Attempt, _LPHT_CloseCalls, "the context is closed after a refusal")
	}
	AssertEqual(0, Logged.Length, "retryable attempts are silent")
	AssertEqual(-1, LLM_Menu_BindProfileHotkeys(_LPHT_Hotkey, _LPHT_HotIf, LogFn, _LPHT_ForceReset),
		"the third refusal is terminal")
	AssertEqual(3, _LLM_Menu_ProfileHotkeyFailureCount)
	Owner := _LLM_Menu_ProfileHotkeyOwner
	AssertEqual(0, Owner["ready"] ? 1 : 0)
	AssertEqual(1, Owner["degraded"] ? 1 : 0)
	AssertEqual(0, Owner["plan"].Length)
	AssertFalse(_LLM_Menu_ProfileHotkeyRetryPending())
	AssertEqual(1, Logged.Length)
	AssertEqual("Profile hotkey transaction failed: injected pre-apply registration refusal", Logged[1])
	_LLM_Menu_ProfileHotkeyOwner := 0
	_LLM_Menu_ProfileHotkeyFailureCount := 7
	AssertEqual(-1, LLM_Menu_BindProfileHotkeys(_LPHT_Hotkey, _LPHT_HotIf, LogFn, _LPHT_ForceReset))
	AssertEqual(3, _LLM_Menu_ProfileHotkeyFailureCount, "the count is clamped to the limit")
}
Test("profiles hotkeys: three refusals end degraded and log once", _PRF_Keys.Bind(_PRF_BindRetries))

_PRF_BindUnresolvable() {
	global _LLM_Menu_ProfileHotkeyFailureCount, _LPHT_OpenCalls, _LPHT_HotkeyCalls
	_LLM_Menu_ProfileHotkeyFailureCount := 2
	Logged := []
	AssertEqual(-1, LLM_Menu_BindProfileHotkeys(_LPHT_Hotkey, _LPHT_HotIf, (M) => Logged.Push(M),
		_LPHT_ForceReset, _LPHT_Select, _PRF_NoResolver))
	AssertEqual("Profile hotkey transaction failed: Profile hotkey physical ownership could not be resolved", Logged[1])
	AssertEqual(0, _LPHT_OpenCalls, "nothing native is touched without a plan")
	AssertEqual(0, _LPHT_HotkeyCalls)
}
Test("profiles hotkeys: an unresolvable layout registers nothing", _PRF_Keys.Bind(_PRF_BindUnresolvable))

_PRF_BindFatal() {
	global _LLM_Menu_ProfileHotkeyOwner, _LLM_Menu_ProfileHotkeyFailureCount
	global _LPHT_FailCloseRemaining, _LPHT_FailReset, _LPHT_ResetCalls, _LPHT_FaultSpec, _LPHT_FaultMode
	for Fault in ["", "^1"] {
		_LPHT_FailCloseRemaining := 2, _LPHT_FailReset := true
		_LPHT_FaultSpec := Fault, _LPHT_FaultMode := "before"
		Logged := [], Raised := 0
		try LLM_Menu_BindProfileHotkeys(_LPHT_Hotkey, _LPHT_HotIf, (M) => Logged.Push(M), _LPHT_ForceReset)
		catch Any as Failure
			Raised := Failure
		AssertTrue(Raised is TrayRootFatalContextError, "an unproven HotIf reset is fatal")
		AssertEqual("Profile HotIf reset could not be proven", Raised.Message)
		AssertEqual("injected HotIf force-reset refusal", Raised.Extra)
		AssertEqual(1, Logged.Length)
		AssertEqual("Profile HotIf reset could not be proven", Logged[1])
		AssertFalse(_LLM_Menu_ProfileHotkeyOwner is Map, "no owner is published")
		AssertEqual(0, _LLM_Menu_ProfileHotkeyFailureCount)
		AssertEqual(0, A_IsCritical)
	}
}
Test("profiles hotkeys: an unprovable HotIf reset is fatal and publishes nothing", _PRF_Keys.Bind(_PRF_BindFatal))

_PRF_CloseHotIf() {
	Calls := [0, 0]
	Fail := [0, false]
	Close := (*) => (Calls[1] += 1, Calls[1] <= Fail[1] ? _PRF_Raise("close") : 0)
	Reset := (*) => (Calls[2] += 1, Fail[2] ? _PRF_Raise("reset failed") : 0)
	for Vector in [[0, 1, 0], [1, 2, 0], [2, 2, 1]] {
		Calls[1] := 0, Calls[2] := 0, Fail[1] := Vector[1]
		AssertEqual(1, _LLM_Menu_ProfileCloseHotIf(Close, Reset) ? 1 : 0)
		AssertEqual(Vector[2], Calls[1])
		AssertEqual(Vector[3], Calls[2])
	}
	Calls[1] := 0, Calls[2] := 0, Fail[1] := 2, Fail[2] := true
	Raised := 0
	try _LLM_Menu_ProfileCloseHotIf(Close, Reset)
	catch Error as Failure
		Raised := Failure
	AssertEqual("Profile HotIf reset could not be proven", Raised.Message)
	AssertEqual("reset failed", Raised.Extra)
}
_PRF_Raise(Message) {
	throw Error(Message)
}
Test("profiles hotkeys: the HotIf context is closed twice, then force reset", _PRF_CloseHotIf)

_PRF_LogFailure() {
	global _PRF_Logs
	Seen := []
	_LLM_Menu_LogProfileHotkeyFailure("first", (M) => Seen.Push(M))
	AssertEqual("first", Seen[1])
	AssertEqual(0, _PRF_Logs.Length, "an injected logger replaces the driver's")
	_LLM_Menu_LogProfileHotkeyFailure("swallowed", (M) => _PRF_Raise(M))
	AssertEqual(0, _PRF_Logs.Length)
	_LLM_Menu_LogProfileHotkeyFailure("second")
	AssertEqual("LLM", _PRF_Logs[1][1])
	AssertEqual("Profile hotkey registration failed: {1}.", _PRF_Logs[1][2])
	AssertEqual("second", _PRF_Logs[1][3])
}
Test("profiles hotkeys: a failure is logged through the chosen logger", _PRF_Keys.Bind(_PRF_LogFailure))

_PRF_NativeBind() {
	global _LLM_Menu_ProfileHotkeyOwner, _LLM_Menu_ProfileHotkeyFailureCount, _LPHT_HotkeyCalls, _PRF_Logs
	Plans := [], Answer := [true]
	_PRF_StubNativePorts()
	_PRF_Stub(_LLM_Menu_ActivateInitialNativeProfileOwner, (Plan) => (Plans.Push(Plan), Answer[1]))
	_LLM_Menu_ProfileHotkeyFailureCount := 2
	AssertEqual(1, LLM_Menu_BindProfileHotkeys())
	Owner := _LLM_Menu_ProfileHotkeyOwner
	AssertEqual(1, Owner["native"] ? 1 : 0)
	AssertEqual(1, Owner["ready"] ? 1 : 0)
	AssertEqual(0, Owner["degraded"] ? 1 : 0)
	AssertTrue(Owner["plan"] == Plans[1])
	AssertEqual(0, _LLM_Menu_ProfileHotkeyFailureCount)
	AssertEqual(9, _LPHT_HotkeyCalls)

	Answer[1] := false
	_LLM_Menu_ProfileHotkeyOwner := 0
	Logged := []
	for Attempt in [1, 2] {
		AssertEqual(0, LLM_Menu_BindProfileHotkeys(, , (M) => Logged.Push(M)))
		AssertEqual(Attempt, _LLM_Menu_ProfileHotkeyFailureCount)
		AssertFalse(_LLM_Menu_ProfileHotkeyOwner is Map)
	}
	AssertEqual(0, Logged.Length)
	AssertEqual(-1, LLM_Menu_BindProfileHotkeys(, , (M) => Logged.Push(M)))
	Owner := _LLM_Menu_ProfileHotkeyOwner
	AssertEqual(0, Owner["ready"] ? 1 : 0)
	AssertEqual(1, Owner["degraded"] ? 1 : 0)
	AssertEqual(0, Owner["native"] ? 1 : 0)
	AssertEqual(0, Owner["plan"].Length)
	AssertEqual("Profile hotkey native ownership was refused", Logged[1])
	_LLM_Menu_ProfileHotkeyOwner := 0, _LLM_Menu_ProfileHotkeyFailureCount := 9
	LLM_Menu_BindProfileHotkeys(, , (M) => 0)
	AssertEqual(3, _LLM_Menu_ProfileHotkeyFailureCount)
}
Test("profiles hotkeys: production registration needs the native owner", _PRF_Keys.Bind(_PRF_NativeBind))

_PRF_SingleSeam() {
	global _LLM_Menu_ProfileHotkeyOwner
	_PRF_StubNativePorts()
	_PRF_Stub(_LLM_Menu_ActivateInitialNativeProfileOwner, (Plan) => true)
	Resolver := _LLM_Menu_HotkeyKeyResolverSnapshot()
	for Index, Ports in [[_LPHT_Hotkey], [, _LPHT_HotIf], [, , , _LPHT_ForceReset],
			[, , , , _LPHT_Select], [, , , , , Resolver]] {
		_LLM_Menu_ProfileHotkeyOwner := 0
		AssertEqual(1, LLM_Menu_BindProfileHotkeys(Ports*), "seam " . Index)
		AssertEqual(0, _LLM_Menu_ProfileHotkeyOwner["native"] ? 1 : 0, "any injected port keeps the test route: " . Index)
	}
	_LLM_Menu_ProfileHotkeyOwner := 0
	LLM_Menu_BindProfileHotkeys(, , (M) => 0)
	AssertEqual(1, _LLM_Menu_ProfileHotkeyOwner["native"] ? 1 : 0, "a logger alone is not a port")
}
Test("profiles hotkeys: each injected port alone disables the native owner", _PRF_Keys.Bind(_PRF_SingleSeam))

_PRF_Plan() {
	global _LPHT_SelectedProfiles
	Plan := _LLM_Menu_BuildProfileHotkeyPlan(_LPHT_Select)
	AssertEqual(9, Plan.Length)
	Order := LLM_Menu_GetHotkeyProfileOrder()
	for Index, Entry in Plan {
		AssertEqual("^" . Index, Entry["spec"])
		AssertEqual(Index, Entry["profile_idx"])
		AssertTrue(Entry.Has("native_id") && Entry.Has("physical_id"))
		Entry["callback"].Call("^" . Index)
		AssertEqual(Order[Index], _LPHT_SelectedProfiles[Index])
	}
	AssertEqual(0, _LLM_Menu_BuildProfileHotkeyPlan(_LPHT_Select, _PRF_NoResolver) ? 1 : 0)
	_PRF_Stub(_LLM_Menu_ProfileNativeSelect, (Id) => (_PRF_Record("select", Id), "native"))
	_LLM_Menu_BuildProfileHotkeyPlan()[2]["callback"].Call()
	AssertEqual("basic", _PRF_Calls[1][2])
	AssertEqual("native", _LLM_Menu_MakeProfileHotkey(3).Call())
	AssertEqual("advanced", _PRF_Calls[2][2])
	AssertEqual("native", _LLM_Menu_OnProfileHotkey(4))
	AssertEqual("batch_advanced", _PRF_Calls[3][2])
}
Test("profiles hotkeys: the plan selects the profile of its digit", _PRF_Keys.Bind(_PRF_Plan))

_PRF_Dispatch() {
	global _LLM_Menu_ProfileHotkeyOwner, _LPHT_SelectedProfiles
	for Bad in [0, -1, "1", 1.0, 10] {
		AssertEqual(0, _LLM_Menu_OnProfileHotkey(Bad, _LPHT_Select), "index " . Bad)
	}
	AssertEqual(0, _LPHT_SelectedProfiles.Length)
	AssertEqual(1, _LLM_Menu_OnProfileHotkey(1, _LPHT_Select))
	AssertEqual(1, _LLM_Menu_OnProfileHotkey(9, _LPHT_Select))
	AssertEqual("raw", _LPHT_SelectedProfiles[1])
	AssertEqual("user_5", _LPHT_SelectedProfiles[2])
	_LLM_Menu_ProfileHotkeyOwner := Map("native", true)
	AssertEqual(0, _LLM_Menu_OnProfileHotkey(1, _LPHT_Select), "the native owner holds the physical event")
	_LLM_Menu_ProfileHotkeyOwner := Map("native", false)
	AssertEqual(1, _LLM_Menu_OnProfileHotkey(1, _LPHT_Select))
}
Test("profiles hotkeys: a callback dispatches only an in-range digit of a test owner", _PRF_Keys.Bind(_PRF_Dispatch))

_PRF_WrapperSelect() {
	_PRF_Stub(LLM_Menu_SetProfile, (Id) => "set " . Id)
	AssertEqual("set raw", _LLM_Menu_ProfileNativeSelect("raw"))
}
Test("profiles hotkeys: the native selection is the manual profile selection", _PRF_Keys.Bind(_PRF_WrapperSelect))

_PRF_NativeWrappers() {
	Predicate := (*) => false
	Callback := (*) => 0
	try {
		_LLM_Menu_ProfileNativeHotIf(Predicate)
		_LLM_Menu_ProfileNativeHotkey("^!+F23", Callback, "Off")
		Hotkey("^!+F23", "Off")
	} finally _LLM_Menu_ProfileNativeHotIf()
	AssertThrows(() => Hotkey("^!+F23", "Off"), "the variant exists only inside its HotIf context")
}
Test("profiles hotkeys: the native ports reach Hotkey and HotIf", _PRF_NativeWrappers)




; ====================================
; ====================================
; ======= 3/ Readiness ===============
; ====================================
; ====================================

_PRF_ValidOwner() {
	return Map("ready", true, "degraded", false, "native", false,
		"plan", _LLM_Menu_BuildProfileHotkeyPlan(_LPHT_Select))
}

_PRF_Ready() {
	global _LLM_Menu_ProfileHotkeyOwner
	Check(Owner) {
		global _LLM_Menu_ProfileHotkeyOwner := Owner
		return _LLM_Menu_ProfileHotkeyOwnerReady() ? 1 : 0
	}
	AssertEqual(1, Check(_PRF_ValidOwner()))
	AssertEqual(0, Check(0))
	for Change in [["ready", false], ["ready", "1"], ["ready", 2], ["degraded", true], ["degraded", "0"],
			["plan", 0], ["plan", []]] {
		Owner := _PRF_ValidOwner(), Owner[Change[1]] := Change[2]
		AssertEqual(0, Check(Owner), Change[1])
	}
	for Key in ["ready", "degraded", "plan"] {
		Owner := _PRF_ValidOwner(), Owner.Delete(Key)
		AssertEqual(Key == "degraded" ? 1 : 0, Check(Owner), "missing " . Key)
	}
	Owner := _PRF_ValidOwner(), Owner["plan"].Pop()
	AssertEqual(0, Check(Owner), "eight entries")
	Owner := _PRF_ValidOwner(), Owner["plan"].Push(Owner["plan"][9])
	AssertEqual(0, Check(Owner), "ten entries")
	for Change in [["spec", "^0"], ["profile_idx", 0], ["profile_idx", "3"], ["profile_idx", 3.0],
			["callback", 0], ["native_id", "other"], ["descriptor", 0]] {
		Owner := _PRF_ValidOwner(), Owner["plan"][3][Change[1]] := Change[2]
		AssertEqual(0, Check(Owner), "entry " . Change[1])
	}
	Owner := _PRF_ValidOwner(), Owner["plan"][3] := "text"
	AssertEqual(0, Check(Owner))
	Owner := _PRF_ValidOwner(), Owner["plan"].Delete(3)
	AssertEqual(0, Check(Owner), "a hole")
}
Test("profiles hotkeys: readiness needs nine exact entries", _PRF_Keys.Bind(_PRF_Ready))

_PRF_DuplicateIdentities() {
	global _LLM_Menu_ProfileHotkeyOwner
	for Key in ["native_id", "physical_id"] {
		_LLM_Menu_ProfileHotkeyOwner := _PRF_ValidOwner()
		Plan := _LLM_Menu_ProfileHotkeyOwner["plan"]
		; The descriptor check is bypassed to reach the uniqueness rule alone.
		if !_LLM_Menu_PlanEntryDescriptorIsValid.HasOwnProp("Call")
			_PRF_Stub(_LLM_Menu_PlanEntryDescriptorIsValid, (Entry) => true)
		AssertTrue(_LLM_Menu_ProfileHotkeyOwnerReady())
		Plan[4][Key] := Plan[2][Key]
		AssertFalse(_LLM_Menu_ProfileHotkeyOwnerReady(), "duplicate " . Key)
	}
}
Test("profiles hotkeys: two digits cannot share a physical key", _PRF_Keys.Bind(_PRF_DuplicateIdentities))

_PRF_Pending() {
	global _LLM_Menu_ProfileHotkeyOwner, _LLM_Menu_ProfileHotkeyFailureCount
	for Vector in [[0, 0, 0], [0, 1, 1], [Map(), 1, 0], [Map(), 0, 0]] {
		_LLM_Menu_ProfileHotkeyOwner := Vector[1], _LLM_Menu_ProfileHotkeyFailureCount := Vector[2]
		AssertEqual(Vector[3], _LLM_Menu_ProfileHotkeyRetryPending() ? 1 : 0, "vector " . A_Index)
	}
}
Test("profiles hotkeys: a retry is pending only after a refusal without an owner", _PRF_Keys.Bind(_PRF_Pending))

_PRF_Index() {
	global _LLM_Menu_ProfileHotkeyOwner
	Identity := _LLM_Menu_NavNativeIdentity("^1")
	AssertTrue(Identity != "")
	for Vector in [[1, 1], [9, 9], [0, 0], [10, 0], ["1", 0], [1.0, 0]] {
		_LLM_Menu_ProfileHotkeyOwner := Map("plan", ["text", Map("native_id", Identity, "profile_idx", Vector[1])])
		AssertEqual(Vector[2], _LLM_Menu_ProfileHotkeyIndex("^1"), "index " . Vector[1])
	}
	_LLM_Menu_ProfileHotkeyOwner := Map("plan", [Map("native_id", Identity)])
	AssertEqual(0, _LLM_Menu_ProfileHotkeyIndex("^1"), "an entry without an index")
	AssertEqual(0, _LLM_Menu_ProfileHotkeyIndex("^2"), "another chord")
	AssertEqual(0, _LLM_Menu_ProfileHotkeyIndex(""))
	for Owner in [0, Map(), Map("plan", 5)] {
		_LLM_Menu_ProfileHotkeyOwner := Owner
		AssertEqual(0, _LLM_Menu_ProfileHotkeyIndex("^1"))
	}
	AssertEqual(0, A_IsCritical)
}
Test("profiles hotkeys: a chord maps to its published digit", _PRF_Keys.Bind(_PRF_Index))

_PRF_Active() {
	global _LLM_Menu, _LLM_Menu_Loaded, _LLM_Menu_ProfileHotkeyOwner
	Navigation := [false]
	_PRF_Stub(LLM_Menu_NavOwnsSpec, (Spec) => Navigation[1])
	_LLM_Menu_ProfileHotkeyOwner := _PRF_ValidOwner()
	Active(Spec := "^1") => _LLM_Menu_IsProfileHotkeyActive(Spec == "" ? "" : _LPHT_NativeSpec(Spec)) ? 1 : 0
	AssertEqual(1, Active())
	AssertEqual(1, Active("^9"), "nine profiles fill the row")
	_LLM_Menu["user_profiles"].Pop()
	AssertEqual(0, Active("^9"))
	AssertEqual(1, Active("^8"))
	AssertEqual(0, Active(""))
	_LLM_Menu_Loaded := false
	AssertEqual(0, Active())
	_LLM_Menu_Loaded := true
	_LLM_Menu["enabled"] := false
	AssertEqual(0, Active())
	_LLM_Menu["enabled"] := true
	Navigation[1] := true
	AssertEqual(0, Active(), "the navigation owner of the same chord wins")
	Navigation[1] := false
	_LLM_Menu_ProfileHotkeyOwner["native"] := true
	AssertEqual(0, Active())
	_LLM_Menu_ProfileHotkeyOwner["native"] := false
	_LLM_Menu_ProfileHotkeyOwner["ready"] := false
	AssertEqual(0, Active())
}
Test("profiles hotkeys: the predicate owns a digit only when it can act", _PRF_Keys.Bind(_PRF_Active))




; ====================================
; ====================================
; ======= 4/ Native owner ============
; ====================================
; ====================================

_PRF_Names() {
	global _PRF_Calls
	Out := ""
	for Entry in _PRF_Calls
		Out .= (Out == "" ? "" : ",") . Entry[1]
	return Out
}

_PRF_Prepare() {
	global _LLM_Menu, _LLM_Menu_ProfileHotkeyOwner, _PRF_Native, _PRF_Logs, _PRF_Calls
	for Owner in [0, Map(), Map("native", false)] {
		_LLM_Menu_ProfileHotkeyOwner := Owner
		Result := _LLM_Menu_PrepareProfileOwnerCandidate(_LLM_Menu)
		AssertEqual(1, Result.Count)
		AssertEqual(0, Result["changed"] ? 1 : 0)
	}
	AssertEqual("", _PRF_Names(), "without a native owner nothing is consulted")
	Plan := []
	_LLM_Menu_ProfileHotkeyOwner := Map("native", true, "plan", Plan)
	Result := _LLM_Menu_PrepareProfileOwnerCandidate(_LLM_Menu)
	AssertEqual("admissible,matches,begin", _PRF_Names())
	AssertEqual(1, Result["changed"] ? 1 : 0)
	AssertEqual(1, Result["token"])
	Begin := _PRF_Calls[3]
	AssertTrue(Begin[2] == Plan)
	AssertEqual(9, Begin[3].Length)
	AssertEqual(1, Begin[4])
	AssertTrue(Begin[5].Has("user_5"))
	AssertEqual(0, Begin[6])
	AssertEqual(0, Begin[7] ? 1 : 0)
	AssertEqual(1, _PRF_Calls[2][3])
	_PRF_Calls := []
	_LLM_Menu["enabled"] := false
	_LLM_Menu_PrepareProfileOwnerCandidate(_LLM_Menu, true)
	AssertEqual(0, _PRF_Calls[3][4])
	AssertEqual(1, _PRF_Calls[3][7] ? 1 : 0)
	_PRF_Calls := []
	_LLM_Menu.Delete("enabled")
	_LLM_Menu_PrepareProfileOwnerCandidate(_LLM_Menu)
	AssertEqual(0, _PRF_Calls[2][3], "an absent switch is off")
	_PRF_Calls := []
	_PRF_Native["matches"] := true
	Result := _LLM_Menu_PrepareProfileOwnerCandidate(_LLM_Menu)
	AssertEqual(0, Result["changed"] ? 1 : 0)
	AssertEqual("admissible,matches", _PRF_Names(), "an identical surface is not swapped")
	AssertEqual(0, _PRF_Logs.Length)
}
Test("profiles hotkeys: the candidate surface is prepared only when it differs", _PRF_Keys.Bind(_PRF_Prepare))

_PRF_PrepareRefusals() {
	global _LLM_Menu, _LLM_Menu_ProfileHotkeyOwner, _PRF_Native, _PRF_Logs, _PRF_Calls
	Refused(Menu, Reason) {
		global _PRF_Logs
		_PRF_Logs := []
		AssertEqual(0, _LLM_Menu_PrepareProfileOwnerCandidate(Menu), Reason)
		AssertEqual(1, _PRF_Logs.Length)
		AssertEqual("LLM", _PRF_Logs[1][1])
		AssertEqual("Profile hotkey owner preparation refused: {1}.", _PRF_Logs[1][2])
		AssertEqual(Reason, _PRF_Logs[1][3])
	}
	_LLM_Menu_ProfileHotkeyOwner := Map("native", true)
	Refused(_LLM_Menu, "the published hotkey plan is not an Array")
	_LLM_Menu_ProfileHotkeyOwner := Map("native", true, "plan", [])
	Refused(Map("user_profiles", [Map("id", "raw")]), "the candidate profile ids are malformed or contain a duplicate")
	AssertEqual("", _PRF_Names())
	_PRF_Native["admissible"] := false
	Refused(_LLM_Menu, "a retained owner holds a pending receipt for a profile the candidate no longer defines")
	AssertEqual("admissible", _PRF_Names())
	_PRF_Native["admissible"] := true, _PRF_Native["begin"] := 0
	Refused(_LLM_Menu, "the native owner refused the profile hotkey swap")
}
Test("profiles hotkeys: each preparation refusal names its invariant", _PRF_Keys.Bind(_PRF_PrepareRefusals))

_PRF_CommitAbort() {
	global _PRF_Calls
	AssertEqual(0, _LLM_Menu_CommitProfileOwnerCandidate(0))
	AssertEqual(1, _LLM_Menu_AbortProfileOwnerCandidate(0) ? 1 : 0)
	for Tx in [Map(), Map("changed", false)] {
		AssertEqual(1, _LLM_Menu_CommitProfileOwnerCandidate(Tx) ? 1 : 0)
		AssertEqual(1, _LLM_Menu_AbortProfileOwnerCandidate(Tx) ? 1 : 0)
	}
	AssertEqual(0, _PRF_Calls.Length)
	Tx := Map("changed", true)
	AssertEqual("committed", _LLM_Menu_CommitProfileOwnerCandidate(Tx))
	AssertTrue(_PRF_Calls[1][2] == Tx)
	AssertEqual("aborted", _LLM_Menu_AbortProfileOwnerCandidate(Tx))
	AssertTrue(_PRF_Calls[2][2] == Tx)
}
Test("profiles hotkeys: commit and abort reach the native owner only for a change", _PRF_Keys.Bind(_PRF_CommitAbort))

_PRF_PublishCurrent() {
	global _LLM_Menu, _LLM_Menu_ProfileHotkeyOwner, _PRF_Native, _PRF_Calls
	for Owner in [0, Map(), Map("native", false)] {
		_LLM_Menu_ProfileHotkeyOwner := Owner
		AssertEqual(1, _LLM_Menu_PublishCurrentNativeProfileOwner())
	}
	_LLM_Menu_ProfileHotkeyOwner := Map("native", true, "plan", [])
	_PRF_Native["commit"] := 1
	AssertEqual(1, _LLM_Menu_PublishCurrentNativeProfileOwner(true))
	AssertEqual(1, _PRF_Calls[3][7] ? 1 : 0, "the resume permission is forwarded")
	_PRF_Native["commit"] := 0
	AssertEqual(0, _LLM_Menu_PublishCurrentNativeProfileOwner())
	_PRF_Native["matches"] := true
	AssertEqual(1, _LLM_Menu_PublishCurrentNativeProfileOwner(), "an unchanged surface is already published")
	_PRF_Native["matches"] := false, _PRF_Native["begin"] := 0
	AssertEqual(0, _LLM_Menu_PublishCurrentNativeProfileOwner())
	_LLM_Menu := 0
	AssertEqual(0, _LLM_Menu_PublishCurrentNativeProfileOwner())
}
Test("profiles hotkeys: the live surface is published through the native owner", _PRF_Keys.Bind(_PRF_PublishCurrent))

_PRF_Activate() {
	global _LLM_Menu, _PRF_Native, _PRF_Calls
	Plan := []
	_PRF_Native["commit"] := 1
	AssertEqual(1, _LLM_Menu_ActivateInitialNativeProfileOwner(Plan))
	AssertEqual("admissible,matches,begin,commit", _PRF_Names())
	AssertTrue(_PRF_Calls[3][2] == Plan)
	AssertEqual(9, _PRF_Calls[3][3].Length)
	AssertEqual(1, _PRF_Calls[3][4])
	_PRF_Native["commit"] := 0
	AssertEqual(0, _LLM_Menu_ActivateInitialNativeProfileOwner(Plan))
	_PRF_Calls := [], _LLM_Menu["enabled"] := false
	_PRF_Native["begin"] := 0
	AssertEqual(0, _LLM_Menu_ActivateInitialNativeProfileOwner(Plan))
	AssertEqual(0, _PRF_Calls[3][4])
	AssertEqual("admissible,matches,begin", _PRF_Names())
	_PRF_Calls := [], _LLM_Menu.Delete("enabled")
	_PRF_Native["matches"] := true
	AssertEqual(1, _LLM_Menu_ActivateInitialNativeProfileOwner(Plan))
	AssertEqual(0, _PRF_Calls[2][3])
	AssertEqual("admissible,matches", _PRF_Names())
	_PRF_Calls := [], _PRF_Native["admissible"] := false
	AssertEqual(0, _LLM_Menu_ActivateInitialNativeProfileOwner(Plan))
	AssertEqual("admissible", _PRF_Names())
	_PRF_Calls := [], _LLM_Menu := Map("user_profiles", [Map("id", "raw")])
	AssertEqual(0, _LLM_Menu_ActivateInitialNativeProfileOwner(Plan))
	_LLM_Menu := []
	AssertEqual(0, _LLM_Menu_ActivateInitialNativeProfileOwner(Plan))
	AssertEqual("", _PRF_Names())
}
Test("profiles hotkeys: the first native publication", _PRF_Keys.Bind(_PRF_Activate))
