; tests/meta/suite/test_runner_failure_ergonomics.ahk

; ==============================================================================
; MODULE: Test Runner Failure-Ergonomics Meta Test
; DESCRIPTION:
; Behaviour guard for _TestCallSite (test_framework.ahk): when a test fails, the
; reported ``[file:line]`` must point at the TEST's own call site — the first
; stack frame outside test_framework.ahk — not at the assert helper where the
; throw physically happened. Without this a red test reads ``[test_framework.ahk:78]``
; for every failure, which locates nothing.
;
; These are real behaviour tests: they call _TestCallSite directly with synthetic
; stack strings and assert the parsed result, rather than scanning source.
; Native child cases also require every thrown callback value to fail its case
; headlessly and leave the following callback runnable. Opaque payloads must not
; execute getters or string conversion while the failure is being reported.
; ==============================================================================

#Requires AutoHotkey v2.0

_TRFE_PicksTestFrameNotFramework() {
	Stack := "C:\drv\windows\tests\test_framework.ahk (78) : [Assert] throw Error(Message)`n"
		. "C:\drv\windows\tests\meta\test_foo.ahk (42) : [_Foo] Assert(cond, msg)`n"
		. "C:\drv\windows\tests\run_all.ahk (300) : [RunTests] TestEntry.callback.Call()"
	Got := _TestCallSite(Stack)
	Assert(Got == "test_foo.ahk:42",
		"_TestCallSite must return the first frame outside test_framework.ahk - got <" . Got . ">")
}
Test("runner failure: [file:line] points at the test, not the assert helper", _TRFE_PicksTestFrameNotFramework)

_TRFE_EmptyStackFallsBack() {
	Assert(_TestCallSite("") == "",
		"an empty stack must yield an empty call site so RunTests falls back to the raw throw location")
}
Test("runner failure: empty stack yields empty call site (caller falls back)", _TRFE_EmptyStackFallsBack)

_TRFE_HandlesWindowsPathWithSpaces() {
	Stack := "C:\Program Files\drv\tests\meta\test_bar.ahk (7) : [_Bar] Assert(x)"
	Got := _TestCallSite(Stack)
	Assert(Got == "test_bar.ahk:7",
		"_TestCallSite must handle a Windows path containing spaces - got <" . Got . ">")
}
Test("runner failure: call site parses a path containing spaces", _TRFE_HandlesWindowsPathWithSpaces)

; A test that leaves an LLM auxiliary request current fails its own case: the
; request's completion would otherwise run, and launch, inside a later test.
_TRFE_LlmWorkerLeak() {
	global _LLM_AuxOwnerCounter
	Earlier := LLM_AuxBegin("runner-leak-earlier")
	try {
		Mark := _TestLlmAuxMark()
		AssertTrue(Mark is Map, "the runner reads the real LLM auxiliary owner registry")
		AssertEqual("", _TestLlmAuxLeaked(Mark), "a request opened before the test is not charged to it")
		Opened := LLM_AuxBegin("runner-leak-probe")
		try AssertEqual("runner-leak-probe", _TestLlmAuxLeaked(Mark),
			"a request the test opened and left current names the leak")
		finally LLM_AuxFinish(Opened)
		AssertEqual("", _TestLlmAuxLeaked(Mark), "a request the test retired is not a leak")
		; Isolation helpers rewind the owner counter: a request opened after the
		; rewind carries a small token and must still be charged to the test.
		SavedCounter := _LLM_AuxOwnerCounter
		_LLM_AuxOwnerCounter := 0
		Rewound := LLM_AuxBegin("runner-leak-rewound")
		try AssertEqual("runner-leak-rewound", _TestLlmAuxLeaked(Mark),
			"a request opened after a counter rewind still names the leak")
		finally {
			LLM_AuxFinish(Rewound)
			_LLM_AuxOwnerCounter := Max(SavedCounter, _LLM_AuxOwnerCounter)
		}
	} finally LLM_AuxFinish(Earlier)
	Source := _DriverDirConcat("tests")
	AssertTrue(Source != "", "registered test owners must be readable")
	Code := _DriverMaskNonCode(&Source)
	Body := _DriverExtractFunctionBody(&Code, "RunTests", 1, true)
	AssertTrue(Body != "", "the actual runner must be readable")
	AssertTrue(InStr(Body, "AuxMark := _TestLlmAuxMark()") > 0
		&& InStr(Body, "_TestLlmAuxLeaked(AuxMark)") > InStr(Body, "TestEntry.callback.Call()"),
		"the runner marks the registry before each case and checks it after the callback returns")
}
Test("runner failure: a test that leaves an LLM worker in flight fails (llm-worker-leak)", _TRFE_LlmWorkerLeak)

; A terminal stdout receipt cannot compensate for a dropped disk observation.
_TRFE_ResultWrite(Locked) {
	global TEST_RESULTS_FILE
	Saved := TEST_RESULTS_FILE
	Directory := A_Temp . "\ergopti-tap-write-" . DllCall("GetCurrentProcessId", "UInt") . "-" . A_TickCount
	if !DllCall("Kernel32\CreateDirectoryW", "Str", Directory, "Ptr", 0, "Int")
		throw OSError(A_LastError, "Cannot acquire the owned TAP write fixture")
	Receipt := Directory . "\receipt.tap"
	Handle := 0
	try {
		TEST_RESULTS_FILE := Receipt
		if Locked {
			Handle := FileOpen(Receipt, "w-rwd", "UTF-8")
			Thrown := false
			try _TestPrint("# owned locked receipt")
			catch OSError
				Thrown := true
			AssertTrue(Thrown, "a rejected disk write must escape the progress printer")
			Handle.Close()
			Handle := 0
			AssertEqual("", FileRead(Receipt, "UTF-8"), "a denied write must not fabricate disk progress")
		} else {
			Line := "# owned Unicode receipt " . Chr(0xE9) . Chr(0x1F642)
			_TestPrint(Line)
			AssertEqual(Line . Chr(13) . Chr(10), FileRead(Receipt, "UTF-8"), "the actual printer preserves a complete Unicode line")
		}
	} finally {
		TEST_RESULTS_FILE := Saved
		if IsObject(Handle)
			Handle.Close()
		if FileExist(Receipt)
			FileDelete(Receipt)
		DirDelete(Directory)
	}
}
Test("runner receipt write: disk failure escapes (receipt-write)", _TRFE_ResultWrite.Bind(true))
Test("runner receipt write: complete Unicode disk line (receipt-write)", _TRFE_ResultWrite.Bind(false))

; Process-local requests select the receipt without changing legacy CI defaults.
_TRFE_ResultPath(Requested) {
	Name := "ERGOPTI_AHK_RESULTS_FILE"
	Saved := EnvGet(Name)
	try {
		EnvSet(Name, Requested)
		AssertEqual(Requested != "" ? Requested : "owned-default.tap", _TestResultsPath("owned-default.tap"))
	} finally {
		EnvSet(Name, Saved)
	}
}
for _TRFE_Path in ["", "D:\owned receipt\result.tap", "D:\owned-" . Chr(0xE9) . "\" . Chr(0x1F642) . ".tap"]
	Test("runner receipt path: explicit request " . _TRFE_Path . " (receipt-path)", _TRFE_ResultPath.Bind(_TRFE_Path))

_TRFE_E2eResultPath() {
	; Runner ownership is selected by directory; individual source paths may move.
	Source := _DriverDirConcat("tests/e2e")
	AssertTrue(Source != "", "the E2E runner source must be readable")
	Code := _DriverMaskNonCode(&Source)
	Count := 0
	Position := 1
	while RegExMatch(Code, "m)^global TEST_RESULTS_FILE\s*:=\s*_TestResultsPath\(", &Found, Position) {
		Count += 1
		Position := Found.Pos + Found.Len
	}
	AssertEqual(1, Count, "the E2E owner must use the same explicit receipt resolver as the framework")
}
Test("runner E2E receipt path: explicit resolver wiring (receipt-path)", _TRFE_E2eResultPath)

; This callback runs after RunTests has selected its actual printer destination.
_TRFE_LiveResultPath() {
	global TEST_RESULTS_FILE
	Requested := EnvGet("ERGOPTI_AHK_RESULTS_FILE")
	if Requested != ""
		AssertEqual(Requested, TEST_RESULTS_FILE, "live progress must stay at the requested launch receipt")
	AssertTrue(FileExist(TEST_RESULTS_FILE), "the preceding RUNNING observation must already be durable")
}
Test("runner receipt path: actual live printer destination (receipt-path)", _TRFE_LiveResultPath)


; CI keeps a read handle open while every subsequent observation is appended.
; These handles have exactly the workflow's ReadWrite sharing, without Delete.
_TRFE_WithSharedTap(Body) {
	global _TEST_RESULTS_INITIALIZED_PATH
	Saved := _TEST_RESULTS_INITIALIZED_PATH
	Directory := A_Temp . "\ergopti-tap-sharing-" . DllCall("GetCurrentProcessId", "UInt") . "-" . A_TickCount
	if !DllCall("Kernel32\CreateDirectoryW", "Str", Directory, "Ptr", 0, "Int")
		throw OSError(A_LastError, "Cannot acquire the owned shared TAP fixture")
	Owned := _TRFE_AbsoluteTapPath(Directory)
	Receipt := Directory . "\receipt.tap"
	try {
		Body.Call(Receipt)
	} finally {
		_TEST_RESULTS_INITIALIZED_PATH := Saved
		; Refuse teardown if the exclusive leaf was replaced or its spelling escaped.
		Attributes := DllCall("Kernel32\GetFileAttributesW", "Str", Directory, "UInt")
		if _TRFE_AbsoluteTapPath(Directory) != Owned
			|| _TRFE_AbsoluteTapPath(Receipt) != Owned . "\receipt.tap"
			|| Attributes == 0xFFFFFFFF || (Attributes & 0x400)
			throw Error("Owned TAP fixture cleanup refused.")
		if FileExist(Receipt)
			FileDelete(Receipt)
		DirDelete(Directory)
	}
}

_TRFE_AbsoluteTapPath(Path) {
	Needed := DllCall("Kernel32\GetFullPathNameW", "Str", Path, "UInt", 0, "Ptr", 0, "Ptr", 0, "UInt")
	if !Needed
		throw OSError(A_LastError, "Cannot resolve the owned TAP fixture")
	Resolved := Buffer(Needed * 2, 0)
	Length := DllCall("Kernel32\GetFullPathNameW", "Str", Path, "UInt", Needed, "Ptr", Resolved, "Ptr", 0, "UInt")
	if !Length || Length >= Needed
		throw Error("Owned TAP fixture path changed during resolution.")
	return StrGet(Resolved, "UTF-16")
}

_TRFE_OpenTapReader(Receipt, Sharing) {
	Handle := DllCall("Kernel32\CreateFileW", "Str", Receipt, "UInt", 0x80000000,
		"UInt", Sharing, "Ptr", 0, "UInt", 3, "UInt", 0x80, "Ptr", 0, "Ptr")
	if Handle == -1
		throw OSError(A_LastError, "Cannot retain the owned TAP reader")
	return Handle
}

_TRFE_ReadTapHandle(Handle) {
	Size := 0
	if !DllCall("Kernel32\GetFileSizeEx", "Ptr", Handle, "Int64*", &Size, "Int")
		throw OSError(A_LastError, "Cannot inspect the held TAP reader")
	Bytes := Buffer(Size + 1, 0)
	Read := 0
	if !DllCall("Kernel32\ReadFile", "Ptr", Handle, "Ptr", Bytes,
		"UInt", Size, "UInt*", &Read, "Ptr", 0, "Int")
		throw OSError(A_LastError, "Cannot read the held TAP receipt")
	return Map("bytes", Bytes, "read", Read, "size", Size)
}

_TRFE_SharedTapAppend(Receipt) {
	_TestResultsInitialize(Receipt)
	_TestResultsWrite(Receipt, "# bootstrap`r`n")
	Handle := _TRFE_OpenTapReader(Receipt, 3)
	try {
		First := _TRFE_ReadTapHandle(Handle)
		AssertEqual(3, NumGet(First["bytes"], 0, "UChar") == 239
			? (NumGet(First["bytes"], 1, "UChar") == 187
				&& NumGet(First["bytes"], 2, "UChar") == 191 ? 3 : 0) : 0,
			"the initial receipt keeps exactly one UTF-8 BOM")
		AssertEqual(First["size"], First["read"])
		; Selecting the same path at RunTests must keep the consumed cursor valid.
		_TestResultsInitialize(Receipt)
		Line := "ok 1 - owned " . Chr(0xE9) . Chr(0x1F642) . "`r`n"
		_TestResultsWrite(Receipt, "1..1`r`n")
		_TestResultsWrite(Receipt, Line)
		_TestResultsWrite(Receipt, "# Passed: 1 Failed: 0`r`n")
		Next := _TRFE_ReadTapHandle(Handle)
		Expected := "1..1`r`n" . Line . "# Passed: 1 Failed: 0`r`n"
		AssertEqual(StrPut(Expected, "UTF-8") - 1, Next["read"], "the same held cursor receives every new observation")
		AssertEqual(Expected, StrGet(Next["bytes"], Next["read"], "UTF-8"))
		AssertEqual("# bootstrap`r`n" . Expected, FileRead(Receipt, "UTF-8"))
	} finally {
		DllCall("Kernel32\CloseHandle", "Ptr", Handle)
	}
}
Test("runner receipt sharing: retained CI reader receives complete Unicode progress (receipt-sharing)",
	_TRFE_WithSharedTap.Bind(_TRFE_SharedTapAppend))

_TRFE_SharedTapReset(Receipt) {
	_TestResultsWrite(Receipt, "obsolete`r`n")
	Handle := _TRFE_OpenTapReader(Receipt, 3)
	try {
		_TestResultsWrite(Receipt, "", true)
		_TestResultsWrite(Receipt, "1..0`r`n")
		Result := _TRFE_ReadTapHandle(Handle)
		AssertEqual(3 + StrPut("1..0`r`n", "UTF-8") - 1, Result["read"], "reset preserves the held file object")
		AssertEqual(239, NumGet(Result["bytes"], 0, "UChar"))
		AssertEqual(187, NumGet(Result["bytes"], 1, "UChar"))
		AssertEqual(191, NumGet(Result["bytes"], 2, "UChar"))
		AssertEqual("1..0`r`n", StrGet(Result["bytes"].Ptr + 3, Result["read"] - 3, "UTF-8"))
		AssertEqual("1..0`r`n", FileRead(Receipt, "UTF-8"))
	} finally {
		DllCall("Kernel32\CloseHandle", "Ptr", Handle)
	}
}
Test("runner receipt sharing: reset preserves a retained file identity (receipt-sharing)",
	_TRFE_WithSharedTap.Bind(_TRFE_SharedTapReset))

_TRFE_ExclusiveTapRefusal(Reset, Receipt) {
	_TestResultsWrite(Receipt, "preserved`r`n")
	Handle := _TRFE_OpenTapReader(Receipt, 0)
	Thrown := false
	try {
		try _TestResultsWrite(Receipt, "forbidden`r`n", Reset)
		catch OSError as Failure {
			Thrown := true
			AssertEqual(32, Failure.Number, "an exclusive reader must retain the native refusal")
		}
		AssertTrue(Thrown, "a denied open cannot publish success")
	} finally {
		DllCall("Kernel32\CloseHandle", "Ptr", Handle)
	}
	AssertEqual("preserved`r`n", FileRead(Receipt, "UTF-8"), "open refusal must preserve the old bytes")
}
Test("runner receipt sharing: exclusive reader refuses append (receipt-sharing)",
	_TRFE_WithSharedTap.Bind(_TRFE_ExclusiveTapRefusal.Bind(false)))
Test("runner receipt sharing: exclusive reader refuses reset (receipt-sharing)",
	_TRFE_WithSharedTap.Bind(_TRFE_ExclusiveTapRefusal.Bind(true)))

class _TRFE_ShortTapFile {
	Handle := 0
	Length := 0
	Closed := 0
	Calls := 0
	RawWrite(Bytes, Count) {
		this.Calls += 1
		return Count - 1
	}
	Close() {
		this.Closed += 1
	}
}

_TRFE_OpenShortTap(Opened, Path, Mode, Encoding) {
	Opened.Path := Path
	Opened.Mode := Mode
	Opened.Encoding := Encoding
	return Opened
}

_TRFE_ShortTapWrite(Opened, Bytes, Count) {
	return Opened.RawWrite(Bytes, Count)
}

_TRFE_ShortTapRefusal(Reset) {
	Opened := _TRFE_ShortTapFile()
	Thrown := false
	try _TestResultsWrite("owned synthetic port", "# incomplete`r`n", Reset,
		_TRFE_OpenShortTap.Bind(Opened), _TRFE_ShortTapWrite)
	catch Error as Failure {
		AssertEqual("Error", Type(Failure), "a write refusal must come from the actual completion guard")
		AssertContains(Failure.Message, "TAP receipt write was incomplete")
		Thrown := true
	}
	AssertTrue(Thrown)
	AssertEqual(1, Opened.Calls, "a short write is never retried as success")
	AssertEqual(1, Opened.Closed, "the acquired writer is released on refusal")
	AssertEqual(Reset ? "w" : "a", Opened.Mode)
	AssertEqual("UTF-8-RAW", Opened.Encoding)
}
Test("runner receipt sharing: incomplete append is refused and closed (receipt-sharing)", _TRFE_ShortTapRefusal.Bind(false))
Test("runner receipt sharing: incomplete reset is refused and closed (receipt-sharing)", _TRFE_ShortTapRefusal.Bind(true))

; The native desktop cohort is a third real entry, not an assertion-library owner.
_TRFE_ReceiptBootstrapPatterns() {
	return Map(
		"shared", "(?im)^#Include[ \t]+test_framework\.ahk\s*\r?\n\s*_TestResultsBeginRun\(\)\s*\r?\n\s*#Include[ \t]+\.\./core/lifecycle/engine/app_state\.ahk(?=[ \t]*\r?$)",
		"e2e", "(?im)^#Include[ \t]+\.\./test_framework\.ahk\s*\r?\n\s*global[ \t]+TEST_RESULTS_FILE[ \t]*:=[ \t]*_TestResultsPath\([ \t]*A_ScriptDir[^\r\n]*\r?\n\s*_TestResultsBeginRun\(\)\s*\r?\n\s*#Include[ \t]+\.\./\.\./metrics/engine/capture/hook\.ahk(?=[ \t]*\r?$)",
		"native", "(?im)^OnError\(_NativeDesktopStartupError\)\s*\r?\n\s*#Include[ \t]+test_framework\.ahk\s*\r?\n\s*_TestResultsBeginRun\(\)\s*\r?\n\s*#Include[ \t]+\.\./core/lifecycle/engine/app_state\.ahk(?=[ \t]*\r?$)")
}

_TRFE_ReceiptBootstrapOwned(ReceiptBootstrapCode) {
	if ReceiptBootstrapCode == ""
		return false
	ReceiptBootstrapPatterns := _TRFE_ReceiptBootstrapPatterns()
	for ReceiptBootstrapOwner, ReceiptBootstrapExpected in Map("shared", 2, "e2e", 1, "native", 1) {
		RegExReplace(ReceiptBootstrapCode, ReceiptBootstrapPatterns[ReceiptBootstrapOwner], "", &ReceiptBootstrapObserved)
		if ReceiptBootstrapObserved != ReceiptBootstrapExpected
			return false
	}
	RegExReplace(ReceiptBootstrapCode, "(?im)^_TestResultsBeginRun\s*\(\s*\)[ \t]*\r?$", "", &ReceiptBootstrapObserved)
	return ReceiptBootstrapObserved == 3
}

_TRFE_ReceiptBootstrapRefusals(ReceiptBootstrapCode) {
	ReceiptBootstrapPatterns := _TRFE_ReceiptBootstrapPatterns()
	AssertTrue(RegExMatch(ReceiptBootstrapCode, ReceiptBootstrapPatterns["native"], &ReceiptBootstrapNative), "the actual native entry bootstrap is readable")
	AssertTrue(RegExMatch(ReceiptBootstrapCode, ReceiptBootstrapPatterns["e2e"], &ReceiptBootstrapE2e), "the actual E2E entry bootstrap is readable")
	ReceiptBootstrapUnits := []
	ReceiptBootstrapPosition := 1
	while RegExMatch(ReceiptBootstrapCode, ReceiptBootstrapPatterns["shared"], &ReceiptBootstrapShared, ReceiptBootstrapPosition) {
		if ReceiptBootstrapShared.Pos < ReceiptBootstrapNative.Pos || ReceiptBootstrapShared.Pos >= ReceiptBootstrapNative.Pos + ReceiptBootstrapNative.Len
			ReceiptBootstrapUnits.Push(ReceiptBootstrapShared[0])
		ReceiptBootstrapPosition := ReceiptBootstrapShared.Pos + ReceiptBootstrapShared.Len
	}
	AssertEqual(1, ReceiptBootstrapUnits.Length, "the remaining shared entry is the unit owner")
	ReceiptBootstrapOwners := [ReceiptBootstrapUnits[1], ReceiptBootstrapE2e[0], ReceiptBootstrapNative[0]]
	ReceiptBootstrapFixture := ReceiptBootstrapOwners[1] . "`n" . ReceiptBootstrapOwners[2] . "`n" . ReceiptBootstrapOwners[3] . "`n"
	AssertTrue(_TRFE_ReceiptBootstrapOwned(ReceiptBootstrapFixture), "all actual entry fragments remain admitted")
	; Explicit physical line boundaries work under the runner's actual PCRE engine.
	for ReceiptBootstrapLineEnding in ["`n", "`r`n"] {
		ReceiptBootstrapEnded := RegExReplace(ReceiptBootstrapFixture, "\r?\n", ReceiptBootstrapLineEnding)
		AssertTrue(_TRFE_ReceiptBootstrapOwned(ReceiptBootstrapEnded), "actual owner fragments admit LF and CRLF boundaries")
		AssertTrue(RegExMatch(ReceiptBootstrapEnded, ReceiptBootstrapPatterns["native"], &ReceiptBootstrapEndedNative),
			"the actual native fragment is nonempty under each physical line ending")
		ReceiptBootstrapEndedMissing := StrReplace(ReceiptBootstrapEnded, ReceiptBootstrapEndedNative[0],
			StrReplace(ReceiptBootstrapEndedNative[0], "_TestResultsBeginRun()", ""))
		AssertFalse(_TRFE_ReceiptBootstrapOwned(ReceiptBootstrapEndedMissing), "line endings cannot supply a missing entry call")
		ReceiptBootstrapEndedForeign := RegExReplace(ReceiptBootstrapEndedNative[0],
			"(?im)app_state\.ahk(?=[ \t]*\r?$)", "app_state.ahk.foreign", &ReceiptBootstrapEndedChanges)
		AssertEqual(1, ReceiptBootstrapEndedChanges, "the physical-line foreign dependency mutation is nonvacuous")
		AssertFalse(_TRFE_ReceiptBootstrapOwned(StrReplace(ReceiptBootstrapEnded, ReceiptBootstrapEndedNative[0],
			ReceiptBootstrapEndedForeign)), "line endings cannot admit a foreign bootstrap dependency")
	}
	for ReceiptBootstrapOwner in ReceiptBootstrapOwners {
		ReceiptBootstrapMissing := StrReplace(ReceiptBootstrapOwner, "_TestResultsBeginRun()", "")
		AssertFalse(_TRFE_ReceiptBootstrapOwned(StrReplace(ReceiptBootstrapFixture, ReceiptBootstrapOwner, ReceiptBootstrapMissing, true, , 1)),
			"every actual owner must initialize its receipt")
		ReceiptBootstrapMoved := ReceiptBootstrapMissing . "`n_TestResultsBeginRun()"
		AssertFalse(_TRFE_ReceiptBootstrapOwned(StrReplace(ReceiptBootstrapFixture, ReceiptBootstrapOwner, ReceiptBootstrapMoved, true, , 1)),
			"an unchanged call count cannot move initialization after bootstrap dependencies")
		ReceiptBootstrapForeign := RegExReplace(ReceiptBootstrapOwner,
			"(?im)(app_state|capture/hook)\.ahk(?=[ \t]*\r?$)", "$1.ahk.foreign", &ReceiptBootstrapChanged)
		AssertEqual(1, ReceiptBootstrapChanged, "the actual dependency mutation is nonvacuous")
		AssertFalse(_TRFE_ReceiptBootstrapOwned(StrReplace(ReceiptBootstrapFixture, ReceiptBootstrapOwner,
			ReceiptBootstrapForeign, true, , 1)), "a same-count foreign bootstrap dependency is refused")
	}
	ReceiptBootstrapDuplicate := StrReplace(ReceiptBootstrapFixture, ReceiptBootstrapNative[0],
		StrReplace(ReceiptBootstrapNative[0], "_TestResultsBeginRun()", "_TestResultsBeginRun()`n_TestResultsBeginRun()"))
	AssertFalse(_TRFE_ReceiptBootstrapOwned(ReceiptBootstrapDuplicate), "a duplicate declared entry call is refused")
	AssertFalse(_TRFE_ReceiptBootstrapOwned(ReceiptBootstrapFixture . "_TestResultsBeginRun()`n"),
		"an unowned fourth top-level call is refused")
	ReceiptBootstrapDecoys := "`n; _TestResultsBeginRun()`n" . Chr(34) . "_TestResultsBeginRun()" . Chr(34) . "`n"
	ReceiptBootstrapRawDecoys := ReceiptBootstrapFixture . ReceiptBootstrapDecoys
	ReceiptBootstrapMasked := _DriverMaskNonCode(&ReceiptBootstrapRawDecoys)
	AssertTrue(_TRFE_ReceiptBootstrapOwned(ReceiptBootstrapMasked), "comments and strings add no entry authority")
	ReceiptBootstrapRawMissing := StrReplace(ReceiptBootstrapFixture, ReceiptBootstrapNative[0], StrReplace(ReceiptBootstrapNative[0], "_TestResultsBeginRun()", "")) . ReceiptBootstrapDecoys
	ReceiptBootstrapMasked := _DriverMaskNonCode(&ReceiptBootstrapRawMissing)
	AssertFalse(_TRFE_ReceiptBootstrapOwned(ReceiptBootstrapMasked), "decoys cannot replace actual native initialization")
}

; Read by semantic owner through canonical masking; prose cannot supply wiring.
_TRFE_SharedReceiptWiring() {
	Source := _DriverDirConcat("tests")
	AssertTrue(Source != "", "registered test owners must be readable")
	Code := _DriverMaskNonCode(&Source)
	for Name in ["_TestPrint", "_LogBootProgress"] {
		Body := _DriverExtractFunctionBody(&Code, Name, 1, true)
		AssertTrue(Body != "", "the actual receipt owner must be nonempty")
		Calls := RegExReplace(Body, "(?i)\b_TestResultsWrite\s*\(\s*TEST_RESULTS_FILE\s*,", "", &Count)
		AssertEqual(1, Count, "each actual writer delegates once to shared strict publication")
	}
	Body := _DriverExtractFunctionBody(&Code, "RunTests", 1, true)
	AssertTrue(Body != "", "the actual runner must be readable")
	RegExReplace(Body, "(?i)\b_TestResultsBeginRun\s*\(\s*\)", "", &Count)
	AssertEqual(1, Count, "RunTests initializes the selected destination without resetting bootstrap progress")
	AssertFalse(RegExMatch(Body, "(?i)\bFileDelete\s*\(\s*TEST_RESULTS_FILE"), "RunTests cannot retire a live reader's destination")
	; The shared selector runs at real entries, never while importing assertions.
	Body := _DriverExtractFunctionBody(&Code, "_TestResultsBeginRun", 1, true)
	AssertTrue(Body != "", "the actual entry selection owner must be nonempty")
	RegExReplace(Body, "(?i)\b_TestResultsInitializeOrExit\s*\(\s*TEST_RESULTS_FILE\s*\)", "", &Count)
	AssertEqual(1, Count, "entry selection must enter the headless refusal boundary exactly once")
	RegExReplace(Code, "(?m)^_TestResultsInitializeOrExit\s*\(\s*TEST_RESULTS_FILE\s*\)", "", &Count)
	AssertEqual(0, Count, "a library include cannot initialize the parent's requested receipt")
	AssertTrue(_TRFE_ReceiptBootstrapOwned(Code),
		"unit, E2E and native desktop entries initialize once before their bootstrap graph")
	_TRFE_ReceiptBootstrapRefusals(Code)
	RegExReplace(Code, "(?im)^global\s+TEST_RESULTS_FILE\s*:=\s*_TestResultsPath\s*\(\s*A_ScriptDir[^\r\n]*\r?\n\s*_TestResultsBeginRun\s*\(\s*\)", "", &Count)
	AssertEqual(1, Count, "the E2E default selection must enter the shared refusal boundary")
	Body := _DriverExtractFunctionBody(&Code, "_TestResultsInitializeOrExit", 1, true)
	AssertTrue(Body != "", "entry-point refusal handling must be readable")
	AssertTrue(RegExMatch(Body, "(?i)\bfinally\s*\{[\s\S]*\bExitApp\s*\(\s*1\s*\)"),
		"a failed error publication still executes process failure")
	AssertTrue(RegExMatch(Body, "(?i)\breturn\s+false\b"), "a recording exit cannot turn refusal into success")
}
Test("runner receipt sharing: actual writer and runner use the shared owners (receipt-sharing)", _TRFE_SharedReceiptWiring)

; An invalid native handle exercises the actual BOOL/error branch without I/O.
_TRFE_NativeTapWriteRefusal(Reset) {
	Opened := _TRFE_ShortTapFile()
	Thrown := false
	try _TestResultsWrite("owned invalid native handle", "# refused native write", Reset,
		_TRFE_OpenShortTap.Bind(Opened))
	catch OSError as Failure {
		Thrown := true
		AssertEqual(6, Failure.Number, "the actual native write keeps ERROR_INVALID_HANDLE")
	}
	AssertTrue(Thrown)
	AssertEqual(0, Opened.Calls, "a refused native write never falls back to a buffered writer")
	AssertEqual(1, Opened.Closed, "native refusal releases the acquired file port exactly once")
}
Test("runner receipt sharing: native append refusal escapes and closes (receipt-sharing)", _TRFE_NativeTapWriteRefusal.Bind(false))
Test("runner receipt sharing: native reset refusal escapes and closes (receipt-sharing)", _TRFE_NativeTapWriteRefusal.Bind(true))

; Empty input must be refused even before any destination has been initialized.
_TRFE_InvalidTapInitialization() {
	global _TEST_RESULTS_INITIALIZED_PATH
	Saved := _TEST_RESULTS_INITIALIZED_PATH
	Opened := _TRFE_ShortTapFile()
	Thrown := false
	try {
		_TEST_RESULTS_INITIALIZED_PATH := ""
		try _TestResultsInitialize("", _TRFE_OpenShortTap.Bind(Opened))
		catch TypeError as Failure {
			Thrown := true
			AssertContains(Failure.Message, "Invalid TAP receipt destination")
		}
		AssertTrue(Thrown, "an empty first destination cannot be accepted as already initialized")
		AssertFalse(HasProp(Opened, "Mode"), "invalid input cannot acquire a writer")
		AssertEqual(0, Opened.Closed)
	} finally {
		_TEST_RESULTS_INITIALIZED_PATH := Saved
	}
}
Test("runner receipt sharing: empty first initialization is refused (receipt-sharing)", _TRFE_InvalidTapInitialization)

; Recording exit ports preserve the parent runner while exercising real refusals.
class _TRFE_InitializationExitPort {
	Messages := []
	ExitCodes := []
	ThrowOutput := false
	ErrorOutput(Message) {
		this.Messages.Push(Message)
		if this.ThrowOutput
			throw Error("Owned TAP stderr port refusal.")
	}
	Exit(Code) {
		this.ExitCodes.Push(Code)
	}
}

_TRFE_AssertInitializationRefusal(Port, ExpectedType, ExpectedNumber) {
	AssertEqual(1, Port.Messages.Length, "one typed diagnostic reports the initialization refusal")
	AssertContains(Port.Messages[1], ExpectedType . "|" . ExpectedNumber . ":")
	AssertEqual(1, Port.ExitCodes.Length, "a refusal cannot return without requesting process failure")
	AssertEqual(1, Port.ExitCodes[1])
}

_TRFE_ExclusiveInitializationExit(Receipt) {
	_TestResultsWrite(Receipt, "preserved startup`r`n")
	Handle := _TRFE_OpenTapReader(Receipt, 0)
	Port := _TRFE_InitializationExitPort()
	try {
		AssertFalse(_TestResultsInitializeOrExit(Receipt,
			Port.ErrorOutput.Bind(Port), Port.Exit.Bind(Port)), "refused initialization cannot report success")
		_TRFE_AssertInitializationRefusal(Port, "OSError", 32)
	} finally {
		DllCall("Kernel32\CloseHandle", "Ptr", Handle)
	}
	AssertEqual("preserved startup`r`n", FileRead(Receipt, "UTF-8"))
}
Test("runner receipt sharing: exclusive initialization requests headless exit (receipt-sharing)",
	_TRFE_WithSharedTap.Bind(_TRFE_ExclusiveInitializationExit))

_TRFE_MissingParentInitializationExit(Receipt) {
	Port := _TRFE_InitializationExitPort()
	AssertFalse(_TestResultsInitializeOrExit(Receipt . ".missing\receipt.tap",
		Port.ErrorOutput.Bind(Port), Port.Exit.Bind(Port)), "a missing destination parent cannot report success")
	_TRFE_AssertInitializationRefusal(Port, "OSError", 3)
	AssertFalse(FileExist(Receipt . ".missing"), "a refused initialization never invents a parent directory")
}
Test("runner receipt sharing: missing parent initialization requests headless exit (receipt-sharing)",
	_TRFE_WithSharedTap.Bind(_TRFE_MissingParentInitializationExit))

_TRFE_InvalidInitializationExit() {
	for Path in ["", 123] {
		Port := _TRFE_InitializationExitPort()
		AssertFalse(_TestResultsInitializeOrExit(Path,
			Port.ErrorOutput.Bind(Port), Port.Exit.Bind(Port)), "invalid initialization cannot return success")
		_TRFE_AssertInitializationRefusal(Port, "TypeError", 0)
	}
}
Test("runner receipt sharing: invalid initialization requests headless exit (receipt-sharing)", _TRFE_InvalidInitializationExit)

_TRFE_FailedInitializationDiagnosticExit() {
	Port := _TRFE_InitializationExitPort()
	Port.ThrowOutput := true
	Thrown := false
	try _TestResultsInitializeOrExit("", Port.ErrorOutput.Bind(Port), Port.Exit.Bind(Port))
	catch Error as Failure {
		Thrown := true
		AssertEqual("Error", Type(Failure))
		AssertEqual("Owned TAP stderr port refusal.", Failure.Message)
	}
	AssertTrue(Thrown, "a secondary publication refusal remains observable")
	_TRFE_AssertInitializationRefusal(Port, "TypeError", 0)
}
Test("runner receipt sharing: failed stderr still requests headless exit (receipt-sharing)", _TRFE_FailedInitializationDiagnosticExit)

; Entry selection must not discard observations already consumed by a CI reader.
_TRFE_BeginRunPreservesBootstrap(Receipt) {
	global TEST_RESULTS_FILE, TEST_RESULTS_CANONICAL
	SavedFile := TEST_RESULTS_FILE
	SavedCanonical := TEST_RESULTS_CANONICAL
	try {
		; A distinct default models E2E's sibling receipt without changing the parent environment.
		TEST_RESULTS_FILE := Receipt
		TEST_RESULTS_CANONICAL := Receipt . ".canonical"
		AssertTrue(_TestResultsBeginRun())
		_TestResultsWrite(Receipt, "# bootstrap before RunTests`r`n")
		AssertTrue(_TestResultsBeginRun())
		AssertEqual(Receipt, TEST_RESULTS_FILE, "the selected entry destination stays unchanged")
		AssertEqual("# bootstrap before RunTests`r`n", FileRead(Receipt, "UTF-8"),
			"RunTests initialization cannot truncate an entry's already-published bootstrap")
	} finally {
		TEST_RESULTS_FILE := SavedFile
		TEST_RESULTS_CANONICAL := SavedCanonical
	}
}
Test("runner receipt sharing: entry initialization retains bootstrap (receipt-sharing)",
	_TRFE_WithSharedTap.Bind(_TRFE_BeginRunPreservesBootstrap))

; A helper-only child imports the actual framework with a private requested path.
; Its environment is set in the child source, never in the active parent process.
_TRFE_LibraryIncludeIsolation() {
	global _StaticDir
	Framework := _AppDir . "\windows\tests\test_framework.ahk"
	Directory := A_Temp . "\ergopti-tap-include-" . DllCall("Kernel32\GetCurrentProcessId", "UInt") . "-" . A_TickCount
	if !DllCall("Kernel32\CreateDirectoryW", "Str", Directory, "Ptr", 0, "Int")
		throw OSError(A_LastError, "Cannot acquire the owned framework include fixture")
	Owned := _TRFE_AbsoluteTapPath(Directory)
	Requested := Directory . "\requested.tap"
	Legacy := Directory . "\test_results.txt"
	Child := Directory . "\include.ahk"
	FrameworkCopy := Directory . "\framework.ahk"
	Handle := 0
	CanRetire := true
	Observation := {Calls: 0, Code: -1, Output: "", Errors: ""}
	Completed(Code, Output, Errors) {
		Observation.Calls += 1
		Observation.Code := Code
		Observation.Output := Output
		Observation.Errors := Errors
	}
	try {
		FileAppend("preserved requested receipt", Requested, "UTF-8")
		FileAppend("preserved legacy receipt", Legacy, "UTF-8")
		; Copy the real complete library; this is execution rather than a source-shape surrogate.
		FileCopy(Framework, FrameworkCopy)
		Quoted := StrReplace(StrReplace(Requested, Chr(96), Chr(96) . Chr(96)), Chr(34), Chr(96) . Chr(34))
		Source := "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#SingleInstance Off`n#Warn All, StdOut`n"
			. 'EnvSet("ERGOPTI_AHK_RESULTS_FILE", "' . Quoted . '")' . "`n"
			. "OnError(_TRFE_IncludeFatal)`n#Include framework.ahk`n"
			. 'FileAppend("owned-framework-include-only", "*", "UTF-8-RAW")' . "`nExitApp(0)`n"
			. '_TRFE_IncludeFatal(Problem, *) {' . "`n"
			. 'try FileAppend("owned-framework-include-error|" . Type(Problem), "**", "UTF-8-RAW")' . "`n"
			. "finally ExitApp(2)`n}`n"
		FileAppend(Source, Child, "UTF-8")
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut", Child], Completed)
		AssertTrue(Handle.start(), "the owned include-only child must start")
		Started := DllCall("Kernel32\GetTickCount64", "UInt64")
		while !Observation.Calls && DllCall("Kernel32\GetTickCount64", "UInt64") - Started < 10000 {
			_SR_TreePoll()
			Sleep(10)
		}
		AssertEqual(1, Observation.Calls, "the helper-only child completes exactly once")
		AssertEqual(0, Observation.Code, "the actual included framework parses and returns: "
			. Observation.Output . Observation.Errors)
		AssertEqual("", Observation.Errors, "including helpers cannot hide a native error")
		AssertEqual("owned-framework-include-only", Observation.Output,
			"including the actual library emits no warnings or runner transcript")
		AssertEqual("preserved requested receipt", FileRead(Requested, "UTF-8"),
			"the include-only child cannot reset its inherited requested receipt")
		AssertEqual("preserved legacy receipt", FileRead(Legacy, "UTF-8"),
			"the include-only child cannot delete its legacy sibling receipt")
	} finally {
		if IsObject(Handle) {
			CanRetire := Handle.terminate()
			AssertTrue(CanRetire, "the exact include-only child must retire before its fixture")
		}
		if CanRetire {
			Attributes := DllCall("Kernel32\GetFileAttributesW", "Str", Directory, "UInt")
			if _TRFE_AbsoluteTapPath(Directory) != Owned || Attributes == 0xFFFFFFFF || (Attributes & 0x400)
				throw Error("Owned framework include fixture cleanup refused.")
			for Leaf in [Requested, Legacy, Child, FrameworkCopy] {
				if _TRFE_AbsoluteTapPath(Leaf) != Owned . "\" . SubStr(Leaf, StrLen(Directory) + 2)
					throw Error("Owned framework include leaf cleanup refused.")
				if FileExist(Leaf)
					FileDelete(Leaf)
			}
			DirDelete(Directory)
		}
	}
}
Test("runner receipt sharing: helper-only child preserves receipts and clean stdout (receipt-sharing)",
	_TRFE_LibraryIncludeIsolation)


; Progress uses the same selected receipt and refusal semantics as RunTests.
_TRFE_ProgressReceipt(Locked) {
	global TEST_RESULTS_FILE, _TEST_RESULTS_FILE
	Saved := TEST_RESULTS_FILE
	HadLegacy := IsSet(_TEST_RESULTS_FILE)
	if HadLegacy
		SavedLegacy := _TEST_RESULTS_FILE
	Directory := A_Temp . "\ergopti-progress-write-" . DllCall("GetCurrentProcessId", "UInt") . "-" . A_TickCount
	if !DllCall("Kernel32\CreateDirectoryW", "Str", Directory, "Ptr", 0, "Int")
		throw OSError(A_LastError, "Cannot acquire the owned progress fixture")
	Receipt := Directory . "\receipt.tap"
	Legacy := Directory . "\test_results.txt"
	Handle := 0
	try {
		FileAppend("preserved legacy receipt", Legacy, "UTF-8")
		_TEST_RESULTS_FILE := Legacy
		TEST_RESULTS_FILE := Receipt
		if Locked {
			Handle := FileOpen(Receipt, "w-rwd", "UTF-8")
			Thrown := false
			try _TestAppendProgress("# owned progress refusal")
			catch OSError
				Thrown := true
			AssertTrue(Thrown, "a progress write refusal must remain observable")
			Handle.Close()
			Handle := 0
			AssertEqual("", FileRead(Receipt, "UTF-8"), "refused progress cannot fabricate a receipt")
		} else {
			Line := "# owned progress " . Chr(0xE9) . Chr(0x1F642)
			_TestAppendProgress(Line)
			AssertTrue(FileExist(Receipt), "progress must use the selected run receipt")
			AssertEqual(Line . "`r`n", FileRead(Receipt, "UTF-8"), "progress preserves the complete Unicode line")
		}
		AssertEqual("preserved legacy receipt", FileRead(Legacy, "UTF-8"), "progress cannot append to an unrelated legacy receipt")
	} finally {
		TEST_RESULTS_FILE := Saved
		if HadLegacy
			_TEST_RESULTS_FILE := SavedLegacy
		else
			_TEST_RESULTS_FILE := unset
		if IsObject(Handle)
			Handle.Close()
		for Leaf in [Receipt, Legacy] {
			if FileExist(Leaf)
				FileDelete(Leaf)
		}
		DirDelete(Directory)
	}
}
Test("runner progress: selected receipt preserves legacy bytes (progress-receipt)", _TRFE_ProgressReceipt.Bind(false))
Test("runner progress: refused selected receipt cannot report success (progress-receipt)", _TRFE_ProgressReceipt.Bind(true))

; Canonical publication must expose native refusals instead of retaining an old run.
_TRFE_CanonicalPublication(Mode, Receipt) {
	global TEST_RESULTS_FILE, TEST_RESULTS_CANONICAL
	SavedFile := TEST_RESULTS_FILE
	SavedCanonical := TEST_RESULTS_CANONICAL
	Canonical := Receipt . ".canonical"
	Handle := 0
	Fresh := "1..1`r`nok 1 - fresh " . Chr(0xE9) . Chr(0x1F642) . "`r`n# 1 passed, 0 failed.`r`n"
	Stale := "1..7`r`n# preceding canonical receipt`r`n"
	try {
		TEST_RESULTS_FILE := Receipt
		TEST_RESULTS_CANONICAL := Mode == "same" ? Receipt : Canonical
		FileAppend(Fresh, Receipt, "UTF-8")
		if Mode == "same" {
			_CopyTestResultsForCi()
			AssertEqual(Fresh, FileRead(Receipt, "UTF-8"), "same-path publication preserves the current receipt")
			return
		}
		; Prove genuine copying works on this owned filesystem before testing refusal.
		FileCopy(Receipt, Canonical, true)
		AssertEqual(Fresh, FileRead(Canonical, "UTF-8"), "native copy precondition")
		FileDelete(Canonical)
		if Mode == "success" {
			_CopyTestResultsForCi()
			AssertEqual(Fresh, FileRead(Canonical, "UTF-8"), "publication preserves the complete Unicode receipt")
			return
		}
		FileAppend(Stale, Canonical, "UTF-8")
		if Mode == "locked" {
			Handle := DllCall("Kernel32\CreateFileW", "Str", Canonical, "UInt", 0x80000000,
				"UInt", 1, "Ptr", 0, "UInt", 3, "UInt", 0x80, "Ptr", 0, "Ptr")
			AssertTrue(Handle != 0 && Handle != -1, "own an actual read-only sharing capability")
		} else {
			AssertEqual("missing", Mode, "the fixture only admits its declared refusal modes")
			FileDelete(Receipt)
		}
		NativeRefusal := 0
		try FileCopy(Receipt, Canonical, true)
		catch Error as Failure
			NativeRefusal := Failure
		AssertTrue(IsObject(NativeRefusal), "the genuine native denial control must refuse copying")
		AssertEqual("Error", Type(NativeRefusal), "FileCopy uses its documented aggregate failure")
		AssertEqual("1", NativeRefusal.Extra, "exactly one native file copy must fail")
		Refusal := 0
		try _CopyTestResultsForCi()
		catch Error as Failure
			Refusal := Failure
		AssertTrue(IsObject(Refusal), "canonical publication must expose the actual copy refusal")
		AssertEqual(Type(NativeRefusal), Type(Refusal), "the publication keeps the original native error type")
		AssertEqual(NativeRefusal.Message, Refusal.Message, "the publication keeps the original failure reason")
		AssertEqual(NativeRefusal.Extra, Refusal.Extra, "the publication keeps the original failed-file count")
		AssertEqual(Stale, FileRead(Canonical, "UTF-8"), "refusal cannot fabricate a new canonical receipt")
	} finally {
		TEST_RESULTS_FILE := SavedFile
		TEST_RESULTS_CANONICAL := SavedCanonical
		if Handle != 0 && Handle != -1
			AssertTrue(DllCall("Kernel32\CloseHandle", "Ptr", Handle, "Int"), "retire the actual sharing capability")
		if FileExist(Canonical)
			FileDelete(Canonical)
	}
}
for _TRFE_CopyMode in ["success", "same", "locked", "missing"]
	Test("runner canonical publication: " . _TRFE_CopyMode . " (receipt-publication)",
		_TRFE_WithSharedTap.Bind(_TRFE_CanonicalPublication.Bind(_TRFE_CopyMode)))

; The runner owns final failure even when the diagnostic destination also refuses.
_TRFE_PublicationExit(Mode, Receipt) {
	global TEST_RESULTS_FILE, TEST_RESULTS_CANONICAL
	SavedFile := TEST_RESULTS_FILE
	SavedCanonical := TEST_RESULTS_CANONICAL
	Canonical := Receipt . ".canonical"
	Port := _TRFE_InitializationExitPort()
	try {
		TEST_RESULTS_FILE := Receipt
		TEST_RESULTS_CANONICAL := Canonical
		FileAppend("complete owned receipt", Receipt, "UTF-8")
		FileCopy(Receipt, Canonical, true)
		AssertEqual("complete owned receipt", FileRead(Canonical, "UTF-8"), "native copy positive control")
		if Mode != "success"
			FileDelete(Receipt)
		Port.ThrowOutput := Mode == "stderr-refusal"
		if Port.ThrowOutput {
			Thrown := false
			try _TestResultsPublishOrExit(Port.ErrorOutput.Bind(Port), Port.Exit.Bind(Port))
			catch Error as Failure {
				Thrown := true
				AssertEqual("Owned TAP stderr port refusal.", Failure.Message)
			}
			AssertTrue(Thrown, "secondary diagnostic refusal must remain visible")
		} else {
			AssertEqual(Mode == "success",
				_TestResultsPublishOrExit(Port.ErrorOutput.Bind(Port), Port.Exit.Bind(Port)),
				"publication reports only actual native success")
		}
		if Mode == "success" {
			AssertEqual(0, Port.Messages.Length, "a successful native copy emits no failure")
			AssertEqual(0, Port.ExitCodes.Length, "successful publication does not request failure")
		} else {
			AssertEqual(1, Port.Messages.Length, "one diagnostic reports the copy refusal")
			AssertContains(Port.Messages[1], "FATAL TAP PUBLICATION ERROR: Error|1: Failed")
			AssertEqual(1, Port.ExitCodes.Length, "publication cannot return without requesting process failure")
			AssertEqual(1, Port.ExitCodes[1])
		}
		AssertEqual("complete owned receipt", FileRead(Canonical, "UTF-8"), "no refusal fabricates canonical bytes")
	} finally {
		TEST_RESULTS_FILE := SavedFile
		TEST_RESULTS_CANONICAL := SavedCanonical
		if FileExist(Canonical)
			FileDelete(Canonical)
	}
}
for _TRFE_PublicationMode in ["success", "missing", "stderr-refusal"]
	Test("runner canonical exit: " . _TRFE_PublicationMode . " (receipt-publication)",
		_TRFE_WithSharedTap.Bind(_TRFE_PublicationExit.Bind(_TRFE_PublicationMode)))

; Isolated owners must replay their own entry and original supported selection.
_TRFE_ReplayExecutingChild() {
	global _StaticDir
	Framework := _AppDir . "\windows\tests\test_framework.ahk"
	Directory := A_Temp . "\ergopti-replay-command-" . DllCall("Kernel32\GetCurrentProcessId", "UInt") . "-" . A_TickCount
	if !DllCall("Kernel32\CreateDirectoryW", "Str", Directory, "Ptr", 0, "Int")
		throw OSError(A_LastError, "Cannot acquire the owned replay command fixture")
	Owned := _TRFE_AbsoluteTapPath(Directory)
	Receipt := Directory . "\child.tap"
	Child := Directory . "\replay's " . Chr(0xE9) . ".ahk"
	FrameworkCopy := Directory . "\framework.ahk"
	Argument := "two ' quotes " . Chr(34) . " $() " . Chr(96) . " " . Chr(0xE9)
	Handle := 0
	CanRetire := true
	Observation := {Calls: 0, Code: -1, Output: "", Errors: ""}
	Completed(Code, Output, Errors) {
		Observation.Calls += 1
		Observation.Code := Code
		Observation.Output := Output
		Observation.Errors := Errors
	}
	try {
		FileCopy(Framework, FrameworkCopy)
		QuotedReceipt := StrReplace(StrReplace(Receipt, Chr(96), Chr(96) . Chr(96)), Chr(34), Chr(96) . Chr(34))
		Source := "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#SingleInstance Off`n#Warn All, StdOut`n"
			. 'EnvSet("ERGOPTI_AHK_RESULTS_FILE", "' . QuotedReceipt . '")' . "`n"
			. "#Include framework.ahk`n"
			. '_TestResultsBeginRun()' . "`n"
			. '_TestPrint("# replay_entry " . A_ScriptFullPath)' . "`n"
			. '_TestPrint("# replay_interpreter " . A_AhkPath)' . "`n"
			. 'Test("owned intentional replay failure", () => AssertEqual("expected", "actual"))' . "`n"
			. "RunTests()`n"
		FileAppend(Source, Child, "UTF-8")
		; Exercise a real short alias when the volume supplies one. The child owns
		; its executable spelling: A_Temp and A_ScriptFullPath can differ on Windows.
		ShortPath := Buffer(32768 * 2)
		ShortLength := DllCall("Kernel32\GetShortPathNameW", "Str", Child,
			"Ptr", ShortPath, "UInt", ShortPath.Size // 2, "UInt")
		LaunchEntry := ShortLength > 0 && ShortLength < ShortPath.Size // 2
			? StrGet(ShortPath, ShortLength, "UTF-16") : Child
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath,
			["/ErrorStdOut", LaunchEntry, "--owned-selection", Argument], Completed)
		AssertTrue(Handle.start(), "the real isolated replay child must start")
		Started := DllCall("Kernel32\GetTickCount64", "UInt64")
		while !Observation.Calls && DllCall("Kernel32\GetTickCount64", "UInt64") - Started < 10000 {
			_SR_TreePoll()
			Sleep(10)
		}
		AssertEqual(1, Observation.Calls, "the actual runner completes once")
		AssertEqual(1, Observation.Code, "only the intentional registered callback must fail: " . Observation.Output . Observation.Errors)
		AssertEqual("", Observation.Errors, "the child cannot hide a startup or native transport failure")
		AssertContains(Observation.Output, "# 0 passed, 1 failed.", "the real runner executes its intentional failure")
		ReplayLines := []
		EntryLines := []
		InterpreterLines := []
		; The disk owner writes UTF-8 regardless of the child stdout code page.
		for Line in StrSplit(FileRead(Receipt, "UTF-8"), "`n", "`r") {
			if SubStr(Line, 1, 12) == "#   replay: "
				ReplayLines.Push(Line)
			if SubStr(Line, 1, 15) == "# replay_entry "
				EntryLines.Push(SubStr(Line, 16))
			if SubStr(Line, 1, 21) == "# replay_interpreter "
				InterpreterLines.Push(SubStr(Line, 22))
		}
		AssertEqual(1, ReplayLines.Length, "one failed callback emits one replay diagnostic")
		AssertEqual(1, EntryLines.Length, "the real child reports one entry identity")
		AssertEqual(1, InterpreterLines.Length, "the real child reports one interpreter identity")
		AssertTrue(EntryLines[1] != "" && InterpreterLines[1] != "", "native executable identities cannot be empty")
		_TestPrint("# replay_identity launch=" . LaunchEntry . " entry=" . EntryLines[1]
			. " interpreter=" . InterpreterLines[1])
		Replay := ReplayLines[1]
		AssertContains(Replay, "'" . StrReplace(EntryLines[1], "'", "''") . "'",
			"the replay must name the actual isolated entry with a PowerShell literal")
		AssertContains(Replay, "& '" . StrReplace(InterpreterLines[1], "'", "''") . "' ",
			"the command preserves the actual interpreter")
		AssertContains(Replay, " '--owned-selection' 'two '' quotes " . Chr(34) . " $() " . Chr(96) . " " . Chr(0xE9) . "'",
			"the original supported selection is quoted without interpolation")
		AssertFalse(InStr(Replay, " --only "), "an isolated runner must not receive an unsupported filter")
	} finally {
		if IsObject(Handle) {
			CanRetire := Handle.terminate()
			AssertTrue(CanRetire, "retire the exact isolated child before its fixture")
		}
		if CanRetire {
			Attributes := DllCall("Kernel32\GetFileAttributesW", "Str", Directory, "UInt")
			if _TRFE_AbsoluteTapPath(Directory) != Owned || Attributes == 0xFFFFFFFF || (Attributes & 0x400)
				throw Error("Owned replay fixture cleanup refused.")
			for Leaf in [Receipt, Child, FrameworkCopy] {
				if _TRFE_AbsoluteTapPath(Leaf) != Owned . "\" . SubStr(Leaf, StrLen(Directory) + 2)
					throw Error("Owned replay fixture leaf cleanup refused.")
				if FileExist(Leaf)
					FileDelete(Leaf)
			}
			DirDelete(Directory)
		}
	}
}
Test("runner replay: actual isolated child preserves its executable selection (runner-replay-command)",
	_TRFE_ReplayExecutingChild)

_TRFE_ReplayCommandLiteral(Vector) {
	AssertEqual(Vector.Expected, _TestReplayCommand(Vector.Interpreter, Vector.Entry, Vector.Arguments))
	AssertEqual(Vector.Count, Vector.Arguments.Length, "formatting cannot mutate the original selection")
}
_TRFE_ReplayLiteralCases := [
	{Name: "unfiltered entry", Interpreter: "AutoHotkey64.exe", Entry: "runner.ahk", Arguments: [], Count: 0,
		Expected: "& 'AutoHotkey64.exe' 'runner.ahk'"},
	{Name: "empty argument", Interpreter: "AutoHotkey64.exe", Entry: "runner.ahk", Arguments: [""], Count: 1,
		Expected: "& 'AutoHotkey64.exe' 'runner.ahk' ''"},
	{Name: "literal original selection", Interpreter: "C:\AHK dir\AutoHotkey64.exe", Entry: "C:\tests\runner's " . Chr(0xE9) . ".ahk",
		Arguments: ["--owned-selection", "two ' quotes " . Chr(34) . " $() " . Chr(96) . " " . Chr(0xE9)], Count: 2,
		Expected: "& 'C:\AHK dir\AutoHotkey64.exe' 'C:\tests\runner''s " . Chr(0xE9) . ".ahk' '--owned-selection' 'two '' quotes " . Chr(34) . " $() " . Chr(96) . " " . Chr(0xE9) . "'"}
]
for _TRFE_ReplayVector in _TRFE_ReplayLiteralCases
	Test("runner replay: " . _TRFE_ReplayVector.Name . " (runner-replay-command)", _TRFE_ReplayCommandLiteral.Bind(_TRFE_ReplayVector))

_TRFE_ReplayInvalidOperand(Vector) {
	Thrown := false
	try _TestReplayCommand(Vector.Interpreter, Vector.Entry, Vector.Arguments)
	catch TypeError as Failure {
		Thrown := true
		AssertEqual(Vector.Message, Failure.Message, "the exact contract refusal must own the failure")
	}
	AssertTrue(Thrown, "invalid replay state cannot produce a misleading command")
}
_TRFE_ReplayInvalidCases := [
	{Name: "invalid selection owner", Interpreter: "ahk.exe", Entry: "runner.ahk", Arguments: 0,
		Message: "Runner replay arguments must be an Array."},
	{Name: "missing entry", Interpreter: "ahk.exe", Entry: "", Arguments: [],
		Message: "Runner replay requires an interpreter and entry path."},
	{Name: "non-string argument", Interpreter: "ahk.exe", Entry: "runner.ahk", Arguments: [1],
		Message: "Runner replay operands must be strings."}
]
for _TRFE_ReplayInvalidVector in _TRFE_ReplayInvalidCases
	Test("runner replay: " . _TRFE_ReplayInvalidVector.Name . " (runner-replay-command)",
		_TRFE_ReplayInvalidOperand.Bind(_TRFE_ReplayInvalidVector))

; Every legal thrown value must fail its case and leave the next callback runnable.

_TRFC_SourceString(Value) {
	return Chr(34) . StrReplace(StrReplace(Value, Chr(96), Chr(96) . Chr(96)),
		Chr(34), Chr(96) . Chr(34)) . Chr(34)
}

_TRFC_CallbackThrowChild(Vector) {
	global _StaticDir, _SR_TreeOwnedTasks
	static CompletionDeadlineMs := 10000
	AssertEqual(0, _SR_TreeOwnedTasks.Count, "the callback fixture cannot replace foreign native children")
	Directory := A_Temp . "\ergopti-callback-value-" . DllCall("Kernel32\GetCurrentProcessId", "UInt") . "-" . A_TickCount
	if !DllCall("Kernel32\CreateDirectoryW", "Str", Directory, "Ptr", 0, "Int")
		throw OSError(A_LastError, "Cannot acquire the owned callback failure fixture")
	Owned := _TRFE_AbsoluteTapPath(Directory)
	Receipt := Directory . "\child.tap", Marker := Directory . "\callbacks.txt"
	Child := Directory . "\callback-child.ahk", FrameworkCopy := Directory . "\test_framework.ahk"
	Handle := 0, CanRetire := true
	Observation := {Calls: 0, Code: -1, Output: "", Errors: ""}
	Completed(Code, Output, Errors) {
		Observation.Calls += 1
		Observation.Code := Code
		Observation.Output := Output
		Observation.Errors := Errors
	}
	try {
		FileCopy(_AppDir . "\windows\tests\test_framework.ahk", FrameworkCopy)
		Source := "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#SingleInstance Off`n#Warn All, StdOut`n"
			. "EnvSet(" . _TRFC_SourceString("ERGOPTI_AHK_RESULTS_FILE") . ", " . _TRFC_SourceString(Receipt) . ")`n"
			. "#Include test_framework.ahk`n"
			. "_OwnedInspectFailure(Params*) {`nFileAppend(" . _TRFC_SourceString("|inspected") . ", "
			. _TRFC_SourceString(Marker) . ', "UTF-8-RAW")' . "`nthrow Error(" . _TRFC_SourceString("Unexpected payload inspection") . ")`n}`n"
			. "class _OwnedOpaqueFailure {`n__Get(Name, Params) {`nreturn _OwnedInspectFailure()`n}`n"
			. "__ToString() {`nreturn _OwnedInspectFailure()`n}`nToString() {`nreturn _OwnedInspectFailure()`n}`n}`n"
			. '_OwnedPoisonMap() {`nValue := Map("reason", "private")`nValue.DefineProp("__Enum", {Call: _OwnedInspectFailure})`nreturn Value`n}' . "`n"
			. "_OwnedCallbackFailure() {`nFileAppend(" . _TRFC_SourceString("entered") . ", "
			. _TRFC_SourceString(Marker) . ', "UTF-8-RAW")' . "`n" . Vector.Statement . "`n}`n"
			. 'Test("owned callback failure", _OwnedCallbackFailure)' . "`n"
			. 'Test("owned following callback", () => FileAppend("|after", '
			. _TRFC_SourceString(Marker) . ', "UTF-8-RAW"))' . "`nRunTests()`n"
		FileAppend(Source, Child, "UTF-8")
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath, ["/ErrorStdOut", Child], Completed)
		AssertTrue(Handle.start(), "the actual callback failure child must start")
		Started := DllCall("Kernel32\GetTickCount64", "UInt64")
		while !Observation.Calls && DllCall("Kernel32\GetTickCount64", "UInt64") - Started < CompletionDeadlineMs {
			_SR_TreePoll()
			Sleep(10)
		}
		Entered := FileExist(Marker) ? FileRead(Marker, "UTF-8") : ""
		_TestPrint("# callback_throw kind=" . Vector.Name . " completions=" . Observation.Calls
			. " native_exit=" . Observation.Code . " marker=" . Entered)
		AssertEqual(1, Observation.Calls, "a real callback throw must settle the actual runner without a modal dialog")
		AssertEqual("", Observation.Errors, "callback failure cannot conceal a transport or capture failure")
		AssertEqual(1, Observation.Code, "a callback failure must fail the native child process")
		AssertEqual("entered|after", Entered, "the genuine following callback must execute after failure accounting")
		Tap := FileRead(Receipt, "UTF-8")
		AssertContains(Tap, "1..2", "both actual callbacks belong to the execution plan")
		AssertContains(Tap, "not ok 1 - owned callback failure")
		AssertContains(Tap, "ok 2 - owned following callback")
		AssertContains(Tap, "# 1 passed, 1 failed.")
		AssertContains(Tap, Vector.Diagnostic, "the callback failure retains its original kind and value")
	} finally {
		if IsObject(Handle) {
			CanRetire := Handle.terminate()
			AssertTrue(CanRetire, "retire the exact callback child before removing its owned fixture")
		}
		if CanRetire {
			Attributes := DllCall("Kernel32\GetFileAttributesW", "Str", Directory, "UInt")
			if _TRFE_AbsoluteTapPath(Directory) != Owned || Attributes == 0xFFFFFFFF || (Attributes & 0x400)
				throw Error("Owned callback fixture cleanup refused.")
			for Leaf in [Receipt, Marker, Child, FrameworkCopy] {
				if _TRFE_AbsoluteTapPath(Leaf) != Owned . "\" . SubStr(Leaf, StrLen(Directory) + 2)
					throw Error("Owned callback fixture leaf cleanup refused.")
				if FileExist(Leaf)
					FileDelete(Leaf)
			}
			DirDelete(Directory)
		}
	}
}
_TRFC_ThrowVectors := [
	{Name: "Error", Statement: 'throw Error("owned Error callback failure")', Diagnostic: "owned Error callback failure"},
	{Name: "String", Statement: 'throw "owned scalar callback failure"', Diagnostic: "String: owned scalar callback failure"},
	{Name: "zero Integer", Statement: "throw 0", Diagnostic: "Integer: 0"},
	{Name: "empty String", Statement: 'throw ""', Diagnostic: 'String: ""'},
	{Name: "Map", Statement: 'throw Map("reason", "owned map callback failure")', Diagnostic: "callback threw Map"},
	{Name: "Array", Statement: 'throw ["owned array callback failure"]', Diagnostic: "callback threw Array"},
	{Name: "opaque Object", Statement: "throw _OwnedOpaqueFailure()", Diagnostic: "callback threw Object", Extra: true},
	{Name: "poisoned Map", Statement: "throw _OwnedPoisonMap()", Diagnostic: "callback threw Map", Extra: true},
	{Name: "newline String", Statement: 'throw "owned newline``n# 999 passed, 0 failed."',
		Diagnostic: "String: owned newline\x0A# 999 passed, 0 failed.", Extra: true}
]
for _TRFC_Vector in _TRFC_ThrowVectors
	Test("runner callbacks: actual " . _TRFC_Vector.Name . " failure preserves following callback (runner-callback-throw-values"
		. (_TRFC_Vector.HasOwnProp("Extra") ? " runner-callback-throw-extra" : "") . ")",
		_TRFC_CallbackThrowChild.Bind(_TRFC_Vector))

; The assertion helper must accept the same legal throw domain as the runner.
_TRFC_ThrowValue(Observation, Value) {
	Observation.Calls += 1
	throw Value
}

_TRFC_AssertThrowsValue(Name, Value) {
	Observation := {Calls: 0}
	Escaped := false
	try AssertThrows(_TRFC_ThrowValue.Bind(Observation, Value))
	catch Any
		Escaped := true
	AssertEqual(1, Observation.Calls, "the real assertion callback must execute exactly once")
	AssertFalse(Escaped, "AssertThrows must account for a legal thrown " . Name)
}

for _TRFC_AssertionVector in [
	["Error", Error("owned assertion failure")],
	["String", "owned assertion failure"],
	["zero Integer", 0],
	["empty String", ""],
	["Float", 1.5],
	["Map", Map("reason", "owned assertion failure")],
	["Array", ["owned assertion failure"]]
]
	Test("runner assertions: actual " . _TRFC_AssertionVector[1] . " throw is accepted (runner-assert-throws-values)",
		_TRFC_AssertThrowsValue.Bind(_TRFC_AssertionVector*))

; A source scan of this folder may meet another process's copy of the runner.
_TRFE_PrivateRunnerIsNoSource() {
	AssertTrue(_DriverIsPrivateRunner(".ergopti_native_retirement_child_12_34.ahk"), "a private copy is no source")
	AssertFalse(_DriverIsPrivateRunner("ordinary source.ahk"), "a file with an ordinary name is one")
}
Test("driver sources: a private runner of another process is not read (private-runner-scan)", _TRFE_PrivateRunnerIsNoSource)

; A stopped run never reached the deletion of its private runner, which stayed in
; the checkout.
_TRFE_LeftRunnersAreDeleted() {
	Folder := A_Temp . "\ergopti-left-runners-" . DllCall("GetCurrentProcessId", "UInt") . "-" . A_TickCount
	DirCreate(Folder)
	SavedOwner := EnvGet("ERGOPTI_TEST_RUN_OWNER")
	try {
		EnvSet("ERGOPTI_TEST_RUN_OWNER", "")
		Left := _TestPrivateRunnerName("native_retirement", "41_5_6")
		Used := _TestPrivateRunnerName("start_custody", "42_5_6")
		EnvSet("ERGOPTI_TEST_RUN_OWNER", "wine41-0")
		Owned := _TestPrivateRunnerName("start_custody", "41_7_8")
		AssertEqual(".ergopti_start_custody_child_wine41-0_41_7_8.ahk", Owned)
		Kept := [Used, Owned, ".ergopti_startup_smoke_41.ahk", "ordinary file.txt"]
		for Name in [Left, Kept*]
			FileAppend("", Folder . "\" . Name)
		Deleted := _TestPrivateRunnersSweep(Folder, (Pid) => Pid == 42 ? Pid : 0)
		AssertEqual(1, Deleted.Length, "only the runner of an ended process goes")
		AssertEqual(Left, Deleted[1])
		AssertFalse(FileExist(Folder . "\" . Left))
		for Name in Kept
			AssertTrue(FileExist(Folder . "\" . Name), Name . " is not ours to delete")
		AssertEqual(0, _TestPrivateRunnersSweep(Folder, (Pid) => 1).Length)
	} finally {
		EnvSet("ERGOPTI_TEST_RUN_OWNER", SavedOwner)
		DirDelete(Folder, true)
	}
}
Test("runner: what a stopped run left beside it is deleted, and nothing else (left-runners)", _TRFE_LeftRunnersAreDeleted)
