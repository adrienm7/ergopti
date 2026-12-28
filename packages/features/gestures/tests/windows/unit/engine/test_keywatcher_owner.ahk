; tests/unit/gestures/engine/test_keywatcher_owner.ahk

; ==============================================================================
; MODULE: Gesture Keyboard Watcher Ownership Regression
; DESCRIPTION:
; A private child runs the actual click-hold owner with real InputHook objects.
; Only mouse transport is passive; Stop is observed and immediately delegated.
; Callback delivery is controlled and does not prove native message ordering.
; ==============================================================================

#Requires AutoHotkey v2.0

_GKO_Quote(Text) {
	return Chr(34) . StrReplace(StrReplace(Text, Chr(96), Chr(96) . Chr(96)), Chr(34), Chr(96) . Chr(34)) . Chr(34)
}

; The suite's _DriverDir retains tests/.. segments, which the authored-source
; predicate must reject. Census actual absolute file names, as the canonical
; function resolver does, while retaining the complete real class owner.
_GKO_DispatcherOwner() {
	SplitPath(A_ScriptDir, , &Root)
	Owners := []
	Loop Files, Root . "\*.ahk", "FR" {
		Path := A_LoopFileFullPath
		if !_DriverIsProductionSource(Path)
			continue
		Source := FSReadStrict(Path)
		Code := _DriverMaskNonCode(&Source)
		SearchFrom := 1
		while RegExMatch(Code, "im)^class\s+HookDispatcher\s*\{", &Definition, SearchFrom) {
			Prefix := SubStr(Code, 1, Definition.Pos - 1)
			StrReplace(Prefix, "{", , , &Opens)
			StrReplace(Prefix, "}", , , &Closes)
			if Opens == Closes
				Owners.Push(Path)
			SearchFrom := Definition.Pos + Definition.Len
		}
	}
	AssertEqual(1, Owners.Length, "the actual top-level dispatcher class must have one authored owner")
	return Owners[1]
}

_GKO_Source(OwnerReceipt) {
	global _DriverDir
	Owner := _DriverProductionFileForSymbol("GestureOnKeyDown")
	AssertTrue(Owner != "", "the actual gesture callback must have one canonical owner")
	Original := FSReadStrict(Owner)
	for Name in ["GestureToggleLeftClick", "GestureReleaseLeftClick", "GestureStartKeyboardWatcher",
		"GestureStopKeyboardWatcher", "GestureOnKeyDown", "GestureToggleRightClick", "GestureReleaseRightClick"] {
		AssertEqual(Owner, _DriverProductionFileForSymbol(Name), "all subject bodies must come from the same actual owner")
		AssertTrue(_DriverExtractFunctionBody(&Original, Name) != "", "the actual subject must be nonempty: " . Name)
	}
	Code := _DriverMaskNonCode(&Original)
	RegExReplace(Code, "(?<![\w])Click\(", "", &ClickSites)
	AssertEqual(6, ClickSites, "bind exactly the six genuine native mouse sites")
	StrReplace(Code, "Hook.Stop()", "", true, &StopSites)
	AssertEqual(1, StopSites, "observe exactly the genuine native Stop site")
	Bound := RegExReplace(Original, "(?<![\w])Click\(", "_GKO_Click(", &ClickBindings)
	Bound := StrReplace(Bound, "Hook.Stop()", "_GKO_Stop(Hook)", true, &StopBindings)
	AssertEqual(ClickSites, ClickBindings, "no additional mouse site may be changed in comments or strings")
	AssertEqual(StopSites, StopBindings, "no additional Stop site may be changed in comments or strings")
	AssertTrue(InStr(Bound, 'InputHook("V L0")', true) > 0
		&& InStr(Bound, 'Hook.KeyOpt("{All}", "NI")', true) > 0,
		"Native construction must observe without collecting text or imposing a character limit")
	OwnerReceipt["click_owner"] := Owner
	OwnerReceipt["click_owner_sha256"] := CryptoSha256Bytes(FSReadBytesStrict(Owner))
	OwnerReceipt["click_bindings"] := ClickBindings
	OwnerReceipt["stop_observers"] := StopBindings
	Source := "#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n#Warn VarUnset, Off`n"
	Source .= "global _GKO_ActualOwnerHash := " . _GKO_Quote(OwnerReceipt["click_owner_sha256"]) . "`n"
	Seen := Map()
	Dispatcher := _GKO_DispatcherOwner()
	AssertTrue(_DriverIsProductionSource(Dispatcher), "the real dispatcher owner must be authored production")
	AssertTrue(InStr(FSReadStrict(Dispatcher), "class HookDispatcher {", true) > 0, "the actual dispatcher class must exist")
	OwnerReceipt["dispatcher_owner"] := Dispatcher
	OwnerReceipt["dispatcher_sha256"] := CryptoSha256Bytes(FSReadBytesStrict(Dispatcher))
	; The encoder delegates string escaping to the separate canonical JSON owner.
	JsonOwner := _DriverProductionFileForSymbol("JsonStringLiteral")
	AssertTrue(JsonOwner != "" && _DriverFuncBody("JsonStringLiteral") != "", "the real encoder string dependency must be nonempty")
	OwnerReceipt["json_string_owner_sha256"] := CryptoSha256Bytes(FSReadBytesStrict(JsonOwner))
	for Path in [Dispatcher, _DriverProductionFileForSymbol("WallClockTimestamp"),
		_DriverProductionFileForSymbol("CryptoSha256Bytes"), _DriverProductionFileForSymbol("KL_JsonEncode"), JsonOwner] {
		AssertTrue(Path != "", "the real child dependency must have a complete canonical owner")
		if !Seen.Has(Path) {
			Source .= "#Include " . Path . "`n"
			Seen[Path] := true
		}
	}
	ConfigOwner := _DriverProductionFileForSymbol("_GestureCommitAssignment")
	AssertTrue(ConfigOwner != "", "the assignment publisher must have a real owner")
	ConfigSource := FSReadStrict(ConfigOwner)
	for Name in ["GestureSaveAssignment", "GestureBindingId", "_GestureCommitAssignment", "_GestureBuildAssignmentPlan",
		"_GesturePublishAssignment", "_GestureCloneActionParameters", "_GestureRunAction"] {
		Body := _DriverExtractFunctionBody(&ConfigSource, Name)
		AssertTrue(Body != "", "the real assignment body must exist: " . Name)
		Source .= Body . "`n"
	}
	Source .= "global GestureBindingWriteOwners := Map()`nglobal GestureAssignments := Map()`nglobal GestureActionParameters := Map()`nglobal ConfigurationFile := " . _GKO_Quote("fixture.toml") . "`n"
	ActionOwner := _DriverProductionFileForSymbol("GestureActionIsAssignable")
	AssertTrue(ActionOwner != "", "the real action catalogue must exist")
	ActionSource := FSReadStrict(ActionOwner)
	for Button in ["left", "right"] {
		Pattern := '"' . Button . '_click_toggle",\s*\{\s*Fn:\s*([^\r\n]+),'
		AssertTrue(RegExMatch(ActionSource, Pattern, &Match) > 0, "the real toggle callback must be found")
		Source .= "global _GKO_" . Button . "Action := " . Match[1] . "`n"
	}
	Source .= 'global GESTURE_ACTIONS := Map("left_click_toggle", {Fn: _GKO_leftAction}, "right_click_toggle", {Fn: _GKO_rightAction})' . "`n"

	Body := FSReadStrict(_DriverDir . "\tests\fixtures\gestures\keywatcher_owner_body.ahk")
	AssertTrue(Body != "", "the isolated native ownership fixture must exist")
	OwnerReceipt["fixture_sha256"] := CryptoSha256Bytes(FSReadBytesStrict(_DriverDir . "\tests\fixtures\gestures\keywatcher_owner_body.ahk"))
	return Chr(0xFEFF) . Source . Bound . "`n" . Body
}

_GKO_Complete(State, Code, Output, ErrorText) {
	State.Code := Code, State.Output := Output, State.ErrorText := ErrorText
	State.Calls += 1
}

_GKO_Case(Mode) {
	static Serial := 0, RetirementDebt := 0
	AssertFalse(IsObject(RetirementDebt), "an unretired native watcher child forbids another launch")
	Root := A_Temp . "\ergopti_gesture_keywatcher_" . A_ScriptHwnd . "_" . ++Serial
	FSCreateDirectoryExclusiveStrict(Root)
	Script := Root . "\subject.ahk"
	Owners := Map()
	AssertTrue(FSWriteCreateDurable(Script, _GKO_Source(Owners)))
	Hash := CryptoSha256Bytes(FSReadBytesStrict(Script))
	RuntimeHash := CryptoSha256Bytes(FSReadBytesStrict(A_AhkPath))
	_TestPrint("# gesture-keywatcher-source-built " . KL_JsonEncode(Map("mode", Mode, "source_sha256", Hash,
		"runtime_sha256", RuntimeHash, "owners", Owners, "inputhook", "native", "callback_delivery", InStr(Mode, "native-retry-") == 1 ? "native-sendevent-level0" : "controlled")))
	State := {Calls: 0, Code: -1, Output: "", ErrorText: ""}
	Handle := 0, Primary := 0, Retired := false
	PreviousCritical := Critical("Off")
	try {
		if EnvGet("ERGOPTI_PROBE_UNHOOK") != ""
			InstallKeybdHook(false, true)
		Arguments := ["/ErrorStdOut=UTF-8", Script, Mode, Owners["click_owner_sha256"], Hash, RuntimeHash]
		if InStr(Mode, "native-retry-") == 1
			Arguments.Push("--allow-explicit-owned-edit-sendevent")
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath, Arguments, _GKO_Complete.Bind(State))
		AssertTrue(Handle.start(), "the exact gesture ownership child must start")
		Pid := Handle.processId()
		Started := A_TickCount
		while !State.Calls && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
			_SR_TreePoll()
			Sleep(10)
		}
		AssertEqual(1, State.Calls, "the native ownership child did not settle; native Start failure is a prerequisite: " . State.ErrorText . State.Output)
		Receipt := 0
		for Line in StrSplit(State.Output, "`n", "`r") {
			if InStr(Line, "OBSERVATION ") == 1
				_TestPrint("# gesture-keywatcher " . Line)
			else if InStr(Line, "RECEIPT ") == 1 {
				_TestPrint("# gesture-keywatcher " . Line)
				AssertFalse(IsObject(Receipt), "the child must emit one terminal receipt after native cleanup")
				Receipt := JsonParse(SubStr(Line, 9))
			}
		}
		AssertEqual(0, State.Code, "the actual gesture ownership path failed: " . State.ErrorText . State.Output)
		AssertEqual("", State.ErrorText, "native diagnostics may not be hidden")
		AssertTrue(Receipt is Map, "a successful owned native cleanup receipt is required")
		AssertEqual(Pid, Receipt["pid"])
		AssertEqual(Mode, Receipt["mode"])
		AssertEqual(Hash, Receipt["source_sha256"])
		AssertEqual(RuntimeHash, Receipt["runtime_sha256"])
		AssertEqual(Owners["click_owner_sha256"], Receipt["click_owner_sha256"])
		AssertEqual(InStr(Mode, "native-retry-") == 1 ? "native-sendevent-level0" : "controlled", Receipt["callback_delivery"])
		AssertTrue(Receipt["hooks_retired"])
		AssertTrue(Receipt["subscriptions_retired"])
		AssertFalse(Receipt["mouse_injected"])
		AssertFalse(Receipt["suspended"])
	} catch as Failure {
		Primary := Failure
	}
	try {
		if !IsObject(Handle)
			Retired := true
		else {
			Started := A_TickCount
			loop {
				Accepted := Handle.terminate()
				Retired := Accepted is Integer && Accepted == 1
				if Retired || TickElapsed(Started) >= 5000
					break
				_SR_TreePoll()
				Sleep(10)
			}
		}
	} catch as Failure {
		if !IsObject(Primary)
			Primary := Failure
	}
	try {
		if IsObject(Primary) {
			; A blocked native Start can settle only during physical retirement.
			; Preserve that late capture without replacing the watchdog failure.
			_TestPrint("# gesture-keywatcher-final-capture " . KL_JsonEncode(Map("mode", Mode, "retired", Retired,
				"calls", State.Calls, "exit_code", State.Code,
				; The keys of the child pass the hotkeys of this process too: one it took shows here.
				"parent_hotkey", A_ThisHotkey, "parent_prior_hotkey", A_PriorHotkey, "parent_prior_key", A_PriorKey, "stdout", SubStr(State.Output, 1, 16000),
				"stderr", SubStr(State.ErrorText, 1, 8000), "stdout_truncated", StrLen(State.Output) > 16000,
				"stderr_truncated", StrLen(State.ErrorText) > 8000)))
		}
	} catch as Failure {
		if !IsObject(Primary)
			Primary := Failure
	}
	try {
		if !Retired
			RetirementDebt := Handle
		else if !IsObject(Primary)
			DirDelete(Root, true)
	} finally Critical(PreviousCritical)
	if IsObject(Primary)
		throw Primary
	AssertTrue(Retired, "the exact child and its real native hooks must physically retire")
}

for _GKO_Mode in ["retired-left-right", "retired-right-left", "current-left-right", "current-right-left",
	"paused-left-up-refusal", "paused-right-up-refusal", "assignment-left", "assignment-right", "assignment-left-up-refusal", "assignment-right-up-refusal"]
	Test("Gesture watcher ownership: " . _GKO_Mode . " (gesture-keywatcher-owner)", _GKO_Case.Bind(_GKO_Mode))

for _GKO_LimitMode in ["native-retry-one", "native-retry-three", "native-retry-long"]
	Test("Gesture watcher length: " . _GKO_LimitMode . " keeps keyboard release recovery alive (gesture-keywatcher-length)",
		_GKO_Case.Bind(_GKO_LimitMode))

; Throwaway probes: what makes « g » disappear.
_GKO_Probe(Before, Keys := "", Trace := "") {
	EnvSet("ERGOPTI_PROBE_KEYS", Keys)
	EnvSet("ERGOPTI_PROBE_TRACE", Trace)
	Before.Call()
	try _GKO_Case("native-retry-long")
	finally {
		EnvSet("ERGOPTI_PROBE_KEYS")
		EnvSet("ERGOPTI_PROBE_TRACE")
	}
}
_GKO_ProbeLog() {
	LoggerStart("probe", "Starting…")
	LoggerInfo("probe", "Info.")
	LoggerSuccess("probe", "Done.")
}
_GKO_ProbeUnhooked() {
	_TRN_NoCompletion()
	InstallKeybdHook(false, true)
}
Test("probe-g 1 the culprit then the long case", _GKO_Probe.Bind(() => _TRN_NoCompletion()))
Test("probe-g 2 letters backwards", _GKO_Probe.Bind(() => _TRN_NoCompletion(), "hgfedcba"))
Test("probe-g 3 one letter only", _GKO_Probe.Bind(() => _TRN_NoCompletion(), "bbbbbbbb"))
Test("probe-g 4 no hook in the parent", _GKO_Probe.Bind(_GKO_ProbeUnhooked))
Test("probe-g 5 messages traced", _GKO_Probe.Bind(() => _TRN_NoCompletion(), "", "1"))
Test("probe-g 6 log lines only", _GKO_Probe.Bind(_GKO_ProbeLog))
Test("probe-g 7 the table only", _GKO_Probe.Bind(() => TouchpadRegistryData()))
Test("probe-g 8 a pause only", _GKO_Probe.Bind(() => Sleep(50)))
Test("probe-g 9 nothing", _GKO_Probe.Bind(() => 0))
