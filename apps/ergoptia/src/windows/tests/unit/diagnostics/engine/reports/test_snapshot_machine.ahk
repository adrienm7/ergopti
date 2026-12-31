; tests/unit/diagnostics/engine/reports/test_snapshot_machine.ahk

; ==============================================================================
; MODULE: Diagnostic Snapshot Machine Tests (Windows)
; DESCRIPTION:
; The boot lines when the registry, the driver's own state or the checkout answer,
; refuse or are not there yet, and what the resident observation proves.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\platform_child.ahk
#Include %A_LineFile%\..\..\..\..\..\support\core\compiled_child.ahk

global _SNM_FIXTURE := "diag_snapshot.ahk"





; =============================
; =============================
; ======= 1/ Boot Lines =======
; =============================
; =============================

_SNM_Os() {
	global _SNM_FIXTURE
	PlatformChildExpect(_SNM_FIXTURE, "os", "Windows 11 Pro / 26100.42",
		"debug Diagnostics Windows update build revision unavailable: (2) File not found..", "Windows 11 Pro / 26100",
		"warn Diagnostics Windows version registry read failed: (2) File not found..", "Windows / <own>")
}
Test("diagnostic snapshot: Windows is named from the registry, or by its version alone (snapshot-os)", _SNM_Os)

_SNM_Known() {
	global _SNM_FIXTURE
	Facts := "version=1.2.3 commit=012345678 os=~Windows 11 Pro~ os_version=26100.42 arch=x64 runtime=~AutoHotkey "
		. A_AhkVersion . "~"
	Facts := StrReplace(Facts, "~", '"')
	Tail := " keyboard_layout=0xFC08040C monitors=3 dpi=" . A_ScreenDPI
	PlatformChildExpect(_SNM_FIXTURE, "known", "driver=windows", "version=1.2.3", "commit=012345678",
		"os=Windows 11 Pro", "os_version=26100.42", "arch=x64", "runtime=AutoHotkey " . A_AhkVersion, "locale=fr",
		"keyboard_layout=0xFC08040C", "monitors=3", "dpi=" . A_ScreenDPI, "display=win32", "config_dir=~\cfg",
		"logs_dir=~\logs", "log_level=INFO", "features_enabled=1/2", "boot_ms=12",
		"Boot environment (pid=77 compiled=false " . Facts . Tail . " config_dir=~\cfg).",
		"info Diagnostics Diagnostic snapshot (driver=windows " . Facts . " locale=fr" . Tail
			. " display=win32 config_dir=~\cfg logs_dir=~\logs log_level=INFO features_enabled=1/2 boot_ms=5).",
		"Diagnostic snapshot (driver=windows " . Facts . " locale=fr" . Tail
			. " display=win32 config_dir=~\cfg logs_dir=~\logs log_level=INFO features_enabled=1/2 boot_ms=5).")
}
Test("diagnostic snapshot: the boot lines hold every fact of the machine (snapshot-known)", _SNM_Known)

_SNM_Early() {
	global _SNM_FIXTURE
	PlatformChildExpect(_SNM_FIXTURE, "early", "keyboard_layout=<>", "config_dir=<>", "log_level=<>", "features 0",
		"Boot environment (pid=unknown c")
}
Test("diagnostic snapshot: what is not loaded yet stays blank (snapshot-early)", _SNM_Early)

_SNM_Bare() {
	PlatformChildExpect("diag_snapshot_bare.ahk", "collect", "version=<>", "locale=<>", "keyboard_layout=<>",
		"logs_dir=<C:\logs>")
}
Test("diagnostic snapshot: a fact whose module is not loaded stays blank (snapshot-bare)", _SNM_Bare)

_SNM_Elevation() {
	AssertEqual("true|false", _DiagSnapshot_YesNo(true) . "|" . _DiagSnapshot_YesNo(false))
	Asked := []
	Values := _LXO_With(_DiagSnapshot_YesNo, (Self, Value) => (Asked.Push(Value), "said"), DiagSnapshot_Collect.Bind(0))
	AssertEqual("said", Values["elevated"], "a driver without the rights of an administrator says false")
	AssertEqual(A_IsAdmin, Asked[1])
}
Test("diagnostic snapshot: the elevation is told as true or false (snapshot-elevation)", _SNM_Elevation)

; A released build answers from its stamp, never from a checkout beside it.
_SNM_Compiled() {
	global _SNM_FIXTURE
	Refused := "Error Installed diagnostic collection requires its complete source build stamp.`n"
	AssertEqual("Boot environment (pid=unknown compiled=true ve`n"
		. "compiled=1 source=0123456789abcdef0123456789abcdef01234567`n" . Refused . Refused, CompiledChildRun(_SNM_FIXTURE, "identity"))
}
Test("diagnostic identity: a released build needs its whole commit stamp (snapshot-compiled)", _SNM_Compiled)

_SNM_CheckoutIdentity() {
	Whole := "fedcba9876543210fedcba9876543210fedcba98"
	Read := (Answer) => _LXO_With(DiagSnapshot_GitCommit, Answer, DiagSnapshot_CollectionIdentity)["source_sha"]
	AssertEqual(Whole, Read((Self, Dir, Full := false) => Full ? Whole : SubStr(Whole, 1, 9)))
	AssertEqual("unknown", Read((*) => ""))
}
Test("diagnostic identity: a source run names its whole commit, or none (snapshot-source)", _SNM_CheckoutIdentity)

_SNM_Commit() {
	global _SNM_FIXTURE
	PlatformChildExpect(_SNM_FIXTURE, "commit", "build",
		"warn BuildCommit Build commit unknown: BUNDLE_COMMIT 'short' is not a full commit id.", "unknown",
		"warn BuildCommit Build commit unknown: no build stamp and '" . A_WinDir . "' is not inside a git checkout.", "unknown")
}
Test("diagnostic snapshot: an unknown commit is logged with its whole reason (snapshot-commit)", _SNM_Commit)

_SNM_Refusals() {
	AssertEqual("Unknown native processor architecture: 1",
		_LXO_Message(DiagSnapshot_NativeArchitecture.Bind(_DSB_Writer(1))))
	AssertEqual("Windows 10 Pro", DiagSnapshot_WindowsProductName("Windows 10 Pro", "21999"))
	AssertEqual("Windows 11 Pro", DiagSnapshot_WindowsProductName("Windows 10 Pro", 22000))
	Bad := DiagSnapshot_BuildCommit("short")
	AssertEqual("BUNDLE_COMMIT 'short' is not a full commit id", Bad["error"])
	AssertEqual("", Bad["commit"])
}
Test("diagnostic snapshot: a value it refuses is named (snapshot-refusals)", _SNM_Refusals)

_SNM_Callers() {
	AssertEqual("unknown (Expected a Number but got a String.)", DiagCallerName("x"))
	Asked := (*) => DiagCallerName(-1)
	AssertEqual("unknown", Asked.Call(), "a function without a name")
}
Test("diagnostic snapshot: a caller that cannot be read is unknown, with the reason (snapshot-caller)", _SNM_Callers)





; ===========================
; ===========================
; ======= 2/ Checkout =======
; ===========================
; ===========================

_SNM_Depth(Levels, Expected, Ending := "") {
	global _DSB_SHA
	Start := ""
	loop Levels
		Start .= "\d"
	_DSB_InTree(Map(".git\HEAD", _DSB_SHA, SubStr(Start, 2) . "\f", ""), (Root) =>
		AssertEqual(Expected, DiagSnapshot_GitCommit(Root . Start . Ending), Levels))
}
_SNM_Walk() {
	_SNM_Depth(39, "012345678")
	_SNM_Depth(40, "")
	_SNM_Depth(39, "012345678", "\")
}
Test("diagnostic snapshot: a checkout is looked for forty folders up (snapshot-depth)", _SNM_Walk)

_SNM_Checkout() {
	global _DSB_SHA
	Other := "fedcba9876543210fedcba9876543210fedcba98"
	; The worktree's own ref comes before the common one, the loose ref before the packed one.
	_DSB_Commit(Map("wt\.git", "gitdir: ../g", "g\HEAD", "ref: refs/heads/dev", "g\commondir", "../c",
		"g\refs\heads\dev", _DSB_SHA, "c\refs\heads\dev", Other), "012345678", "\wt")
	_DSB_Commit(Map(".git\HEAD", "ref: refs/heads/dev", ".git\refs\heads\dev", _DSB_SHA,
		".git\packed-refs", Other . " refs/heads/dev"), "012345678")
	; A pointer that says nothing is passed over, and the folders above are read.
	_DSB_Commit(Map("a\.git", "nothing", ".git\HEAD", _DSB_SHA), "012345678", "\a")
	_DSB_Commit(Map(".git\HEAD", _DSB_SHA . "0"), "", "", true)
	_DSB_Commit(Map(".git\HEAD", "`t " . _DSB_SHA . " `t`r`n"), _DSB_SHA, "", true)
	_DSB_InTree(Map("gd\HEAD", "ref: refs/heads/dev", "c\refs\heads\dev", _DSB_SHA), _SNM_AbsoluteCommon)
}
_SNM_AbsoluteCommon(Root) {
	global _DSB_SHA
	DirCreate(Root . "\wt")
	FileAppend("gitdir: " . Root . "\gd", Root . "\wt\.git", "UTF-8-RAW")
	FileAppend(Root . "\c", Root . "\gd\commondir", "UTF-8-RAW")
	; Windows reads a \\?\ path as written: one separator, never a slash.
	Long := "\\?\" . Root
	DirCreate(Root . "\plain\.git")
	FileAppend("ref: refs/heads/dev", Root . "\plain\.git\HEAD", "UTF-8-RAW")
	FileAppend(_DSB_SHA . " refs/heads/dev", Root . "\plain\.git\packed-refs", "UTF-8-RAW")
	AssertEqual("012345678", DiagSnapshot_GitCommit(Long . "\plain"), "a packed branch under a long path")
	DirCreate(Root . "\plain\.git\refs\heads")
	FileAppend(StrReplace(_DSB_SHA, "0", "1"), Root . "\plain\.git\refs\heads\dev", "UTF-8-RAW")
	AssertEqual("112345678", DiagSnapshot_GitCommit(Long . "\plain"), "a loose branch under a long path")
	AssertEqual("012345678", DiagSnapshot_GitCommit(Root . "\wt"), "an absolute common directory is used as written")
}
Test("diagnostic snapshot: each place a commit can be written is read in order (snapshot-checkout)", _SNM_Checkout)

; The files asked for when no checkout is found, or when a pointer names a share.
_SNM_Reads(Start, Pointer := "") {
	Asked := []
	Answer := (Self, Path) => (Asked.Push(Path), SubStr(Path, -5) = "\.git" ? Pointer : "")
	AssertEqual("", _LXO_With(_DiagSnapshot_ReadTrimmed, Answer, DiagSnapshot_GitCommit.Bind(Start)))
	return Asked
}
_SNM_Pointers() {
	AssertEqual(0, _SNM_Reads("").Length, "no folder, nothing to read")
	for Path in _SNM_Reads("Q:\none")
		AssertEqual("\.git", SubStr(Path, -5), "no checkout, no HEAD to read")
	AssertEqual(2, _SNM_Reads("Q:\none").Length, "a drive has no folder above it")
	AssertEqual("\\server\share\HEAD", _SNM_Reads("Q:\none", "gitdir: //server/share")[2])
	AssertEqual("Q:\home\git\HEAD", _SNM_Reads("Q:\none", "gitdir: /home/git")[2], "a worktree made on Linux")
	AssertEqual("Q:\none\..\git\HEAD", _SNM_Reads("Q:\none", "gitdir: ../git")[2], "a folder beside")
}
Test("diagnostic snapshot: nothing is read outside a checkout (snapshot-pointers)", _SNM_Pointers)

_SNM_UnreadableBody() {
	global LOGGER_MIN_LEVEL
	Saved := LOGGER_MIN_LEVEL
	LOGGER_MIN_LEVEL := "DEBUG", _LoggerRefreshFastFlags()
	try AssertEqual("", _DiagSnapshot_ReadTrimmed(A_WinDir))
	finally LOGGER_MIN_LEVEL := Saved, _LoggerRefreshFastFlags()
	AssertContains(_ENR_Logged(), "Could not read '" . A_WinDir . "'.")
	AssertEqual("", _DiagSnapshot_ReadTrimmed(A_WinDir . "\absent"))
}
Test("diagnostic snapshot: a file that cannot be read is logged (snapshot-unreadable)",
	_LEX_Isolated.Bind(_SNM_UnreadableBody))





; =================================
; =================================
; ======= 3/ Resident State =======
; =================================
; =================================

_SNM_Observe(Answer, Flow, Debt := 0) {
	return _LXO_With(OllamaNativeIdentityReady, Answer, _DSR_Observe.Bind(Flow, Debt))["rows"][2]
}

_SNM_Listener() {
	Asked := []
	Target := Map("port", 1)
	Changes := Map("record", Map("target", Target, "process_receipt", "receipt"))
	Row := _SNM_Observe((Self, Receipt, Given) => (Asked.Push(Receipt, Given), true), _DSR_Flow(Changes))
	AssertEqual("PASS", Row["status"])
	AssertEqual("native_readonly", Row["scope"])
	AssertEqual("native_managed_listener_identity_observed", Row["reason"])
	AssertEqual(1, Row["values"]["live_identity"])
	AssertEqual("receipt", Asked[1])
	Slow := _SNM_Observe((*) => (Sleep(60), true), _DSR_Flow())
	AssertTrue(Slow["duration_ms"] >= 40, "the probe's own time is told: " . Slow["duration_ms"])
	AssertEqual(1, Asked[2]["port"])
	AssertFalse(Asked[2] == Target, "the probe is given a copy")
	Missing := _DSR_Flow()
	Missing.Runtime.Record.Delete("process_receipt")
	_SNM_Observe((Self, Receipt, Given) => (Asked.Push(Receipt), false), Missing)
	AssertEqual(0, Asked[3], "a missing receipt is none")
	for Key in ["ready", "cancelled", "terminal", "target"] {
		Partial := _DSR_Flow()
		Partial.Runtime.Record.Delete(Key)
		AssertEqual("UNRUN", _SNM_Observe((*) => true, Partial)["status"], "without " . Key)
	}
}
Test("diagnostic resident state: a proven listener is observed (snapshot-listener)", _SNM_Listener)

; The listener is judged again after the probe, which can take a while.
_SNM_Changed() {
	global _LLM_ManagedBootstrap
	Changes := Map(
		"another owner", (Flow) => _LLM_ManagedBootstrap := 0,
		"another record", (Flow) => Flow.Runtime.Record := Map(),
		"no longer ready", (Flow) => Flow.Ready := false,
		"canceled", (Flow) => Flow.Cancelled := true,
		"another endpoint", (Flow) => Flow.Endpoint := "http://elsewhere.invalid")
	for Label, Change in Changes {
		Flow := _DSR_Flow()
		Row := _SNM_Observe(_SNM_ChangeDuring.Bind(Change, Flow), Flow)
		AssertEqual("FAIL", Row["status"], Label)
		AssertEqual(0, Row["values"]["live_identity"], Label)
	}
}
_SNM_ChangeDuring(Change, Flow, *) {
	Change.Call(Flow)
	return true
}
Test("diagnostic resident state: a listener that changed during the probe is refused (snapshot-changed)", _SNM_Changed)

_SNM_FailureBody() {
	Row := _DSR_Observe({}, 2)["rows"][2]
	AssertEqual(2, Row["values"]["identity_handle_debt"], "the debt is still told")
	AssertContains(_ENR_Logged(), "[DiagnosticsCollection] Resident state observation failed; "
		. "functional qualification remains unavailable.")
}

_SNM_EarlyFailure() {
	global _PrefixContentGeneration
	Saved := _PrefixContentGeneration
	try {
		_PrefixContentGeneration := unset
		Rows := _DSR_Observe(0, 2)["rows"]
	} finally _PrefixContentGeneration := Saved
	AssertEqual("FAIL", Rows[1]["status"])
	AssertEqual(2, Rows[2]["values"]["identity_handle_debt"], "a failure before the AI server is looked at tells the debt too")
}
Test("diagnostic resident state: a failure of the first row still tells the AI debt (snapshot-early-failure)",
	_LEX_Isolated.Bind(_SNM_EarlyFailure))
Test("diagnostic resident state: a failed observation is logged and tells its debt (snapshot-failed)",
	_LEX_Isolated.Bind(_SNM_FailureBody))

_SNM_Contract() {
	global _SharedDir
	Contract := JsonParse(FSReadStrict(_SharedDir . "\diagnostics\data\collection.json"))
	Before := PLC_CurrentFiletime()
	Receipt := DiagSnapshot_ResidentObservations()
	AssertEqual(Contract["resident_observation_schema_version"], Receipt["schema_version"])
	AssertTrue(Receipt["captured_at_filetime"] >= Before && Receipt["captured_at_filetime"] <= PLC_CurrentFiletime())
	for Index, Id in ["hotstrings", "ai", "capture_replay", "fifo"] {
		Row := Receipt["rows"][Index]
		AssertEqual("automatic", Row["evidence_class"])
		AssertEqual(Contract["resident_observation_fields"][Id].Length, Row["values"].Count, Id)
		for Field in Contract["resident_observation_fields"][Id]
			AssertTrue(Row["values"].Has(Field), Field)
	}
	AssertEqual("runtime_state", Receipt["rows"][1]["scope"])
}
Test("diagnostic resident state: the shipped contract names every value (snapshot-contract)", _SNM_Contract)

_SNM_Owner() {
	global _DriverMutexDecision, _DriverMutexHandle, _LLM_NavEventOwnerStarted, _LLM_NavEventOwnerQuarantined
	Had := [IsSet(_DriverMutexDecision), IsSet(_DriverMutexHandle)]
	Saved := [Had[1] ? _DriverMutexDecision : 0, Had[2] ? _DriverMutexHandle : 0, _LLM_NavEventOwnerStarted,
		_LLM_NavEventOwnerQuarantined, HookDispatcher._started]
	try {
		for On in [true, false] {
			_DriverMutexDecision := "decision" . On
			_LLM_NavEventOwnerStarted := On, _LLM_NavEventOwnerQuarantined := !On, HookDispatcher._started := On
			Owner := DiagSnapshot_CollectionIdentity()["input_owner"]
			AssertEqual("decision" . On, Owner["mutex"])
			AssertEqual(On ? 1 : 0, Owner["native_started"])
			AssertEqual(On ? 0 : 1, Owner["native_quarantined"])
			AssertEqual(On ? 1 : 0, Owner["dispatcher_started"])
		}
		_DriverMutexDecision := unset, _DriverMutexHandle := unset
		Owner := DiagSnapshot_CollectionIdentity()["input_owner"]
		AssertEqual("unavailable", Owner["mutex"])
		AssertEqual(0, Owner["mutex_handle_retained"])
	} finally {
		_DriverMutexDecision := Had[1] ? Saved[1] : unset, _DriverMutexHandle := Had[2] ? Saved[2] : unset
		_LLM_NavEventOwnerStarted := Saved[3], _LLM_NavEventOwnerQuarantined := Saved[4]
		HookDispatcher._started := Saved[5]
	}
}
Test("diagnostic identity: the owner of the input is described as it is (snapshot-owner)", _SNM_Owner)
