; tests/unit/ai/api/test_ollama_private_folder.ahk

; ==============================================================================
; MODULE: Ollama Private Folder Tests
; DESCRIPTION:
; What the user typed is written to a folder of this instance, never to the
; shared temporary folder, and what a crashed instance left is swept later. The
; cases work in a temporary folder of their own and check the exact names, the
; age at which a file goes and what the sweep must leave alone.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================
; =======================
; ======= 1/ Name =======
; =======================
; =======================

global _OPFO_NONCE := "0a1b2c3d4e5f60718293a4b5c6d7e8f9"

; Runs Body with Root as the temporary folder of the process.
_OPFO_WithTemp(Root, Body) {
	Saved := EnvGet("TMP")
	EnvSet("TMP", Root)
	try {
		AssertEqual(Root, RTrim(A_Temp, "\"), "the temporary folder follows the environment")
		return Body.Call()
	} finally EnvSet("TMP", Saved)
}

_OPFO_NameIsExact(S) {
	global _OPFO_NONCE
	for Root in ["C:\t", "C:\t\", "C:\t/", "C:\t\/\"]
		AssertEqual("C:\t\ergopti_llm_42_" . _OPFO_NONCE, _LLM_Ollama_BuildTempDir(Root, 42, _OPFO_NONCE), "root " . Root)
	AssertEqual("C:\t\ergopti_llm_1_" . _OPFO_NONCE, _LLM_Ollama_BuildTempDir("C:\t", 1, StrUpper(_OPFO_NONCE)), "one spelling")
	for Root in ["", 5, Map()]
		AssertEqual("ValueError: Curl temp root must be a non-empty string.",
			_OAAD_Refusal(_LLM_Ollama_BuildTempDir, Root, 42, _OPFO_NONCE), "root " . S.Describe(Root))
	for Pid in [0, -1, "42", 1.5]
		AssertEqual("ValueError: Curl temp owner PID must be positive.",
			_OAAD_Refusal(_LLM_Ollama_BuildTempDir, "C:\t", Pid, _OPFO_NONCE), "process " . Pid)
	for Nonce in ["", _OPFO_NONCE . "0", SubStr(_OPFO_NONCE, 2), StrReplace(_OPFO_NONCE, "a", "g"), 5, Map()]
		AssertEqual("ValueError: Curl temp instance nonce must contain 32 hexadecimal characters.",
			_OAAD_Refusal(_LLM_Ollama_BuildTempDir, "C:\t", 42, Nonce), "nonce " . S.Describe(Nonce))
}
Test("Ollama private folder: its name has the process and a nonce", _OAAD_In.Bind(_OPFO_NameIsExact))

_OPFO_NonceIsMadeOnce(S) {
	global _LLM_Ollama_InstanceNonce, _OPFO_NONCE
	Calls := 0, Outcome := 0
	S.Replace(DllCall, MakeGuid)
	_LLM_Ollama_InstanceNonce := ""
	Previous := Critical("Off")
	AssertEqual(_OPFO_NONCE, _LLM_Ollama_InstanceNonceValue(), "sixteen bytes, two digits each")
	AssertEqual(0, A_IsCritical, "the caller's own interruptibility comes back")
	AssertEqual(_OPFO_NONCE, _LLM_Ollama_InstanceNonceValue())
	AssertEqual(1, Calls, "the nonce is made once")
	_LLM_Ollama_InstanceNonce := "", Outcome := -2147024809
	AssertEqual("Error: CoCreateGuid failed for the curl directory (HRESULT 0x80070057).",
		_OAAD_Refusal(_LLM_Ollama_InstanceNonceValue))
	AssertEqual("", _LLM_Ollama_InstanceNonce, "a failure keeps no nonce")
	MakeGuid(Self, Entry, ArgType, Address, ReturnType) {
		AssertEqual("Ptr HRESULT", ArgType . " " . ReturnType, "the call that makes a GUID")
		Calls += 1
		loop 16
			NumPut("UChar", Integer("0x" . SubStr(_OPFO_NONCE, A_Index * 2 - 1, 2)), Address, A_Index - 1)
		return Outcome
	}
}
Test("Ollama private folder: the nonce is made once per instance", _OAAD_In.Bind(_OPFO_NonceIsMadeOnce))

_OPFO_FolderIsCreated(S) {
	global _LLM_Ollama_InstanceNonce, _OPFO_NONCE
	_LLM_Ollama_InstanceNonce := _OPFO_NONCE
	Expected := S.Dir . "\ergopti_llm_" . DllCall("Kernel32\GetCurrentProcessId") . "_" . _OPFO_NONCE
	loop 2 {
		AssertEqual(Expected, _OPFO_WithTemp(S.Dir, _LLM_Ollama_TempDir), "call " . A_Index)
		AssertTrue(DirExist(Expected), "the folder exists")
	}
	DirDelete(Expected)
	FileAppend("x", Expected, "UTF-8-RAW")
	AssertEqual("Error: Private curl directory is unavailable.",
		_OPFO_WithTemp(S.Dir, _OAAD_Refusal.Bind(_LLM_Ollama_TempDir)), "a file of the same name")
	AssertEqual("x", FileRead(Expected), "is left alone")
	S.Replace(DirCreate, Refuse)
	FileDelete(Expected)
	AssertEqual("Error: Could not create the private curl directory: no folder",
		_OPFO_WithTemp(S.Dir, _OAAD_Refusal.Bind(_LLM_Ollama_TempDir)), "a refused creation")
	Refuse(*) {
		throw Error("no folder")
	}
}
Test("Ollama private folder: it is created or refused in words", _OAAD_In.Bind(_OPFO_FolderIsCreated))

_OPFO_NumbersFollowEachOther(S) {
	First := StrSplit(_LLM_Ollama_NextStreamUid(), "_"), Before := A_TickCount
	Second := StrSplit(_LLM_Ollama_NextStreamUid(), "_")
	AssertEqual(2, Second.Length, "a tick and a number")
	AssertEqual(Integer(First[2]) + 1, Integer(Second[2]), "the number follows")
	AssertTrue(Integer(Second[1]) >= Before && Integer(Second[1]) <= A_TickCount, "the tick is now")
	AssertEqual('"C:\a b"', _Q("C:\a b"), "a path is quoted for the command line")
}
Test("Ollama private folder: file numbers follow each other", _OAAD_In.Bind(_OPFO_NumbersFollowEachOther))





; ========================
; ========================
; ======= 2/ Sweep =======
; ========================
; ========================

_OPFO_FileGoesAfterAMinute(S) {
	Now := "20260102030405"
	for Vector in [[59, true], [60, true], [61, false], [100000, false], [-5, true]] {
		Path := S.File("age_" . A_Index)
		_LLM_Ollama_TryDeleteIfOld(Path, DateAdd(Now, -Vector[1], "Seconds"), Now)
		AssertEqual(Vector[2], FileExist(Path) != "", "a file " . Vector[1] . " seconds old")
	}
	S.Logged()
	Path := S.File("undated")
	_LLM_Ollama_TryDeleteIfOld(Path, "no date", Now)
	AssertTrue(FileExist(Path), "a file without a date stays")
	AssertEqual(1, S.Logs.Length)
	AssertEqual("warn|LLM.ollama|Could not inspect an old curl artifact: ", SubStr(S.Logs[1], 1, 56), S.Logs[1])
}
Test("Ollama sweep: a file goes after a full minute", _OAAD_In.Bind(_OPFO_FileGoesAfterAMinute))

; Writes a file last changed years ago, or just now.
_OPFO_Write(Path, Fresh := false) {
	SplitPath(Path, , &Folder)
	if !DirExist(Folder)
		DirCreate(Folder)
	FileAppend("x", Path, "UTF-8-RAW")
	if !Fresh
		FileSetTime("20200101000000", Path, "M")
}

; The files below Root, sorted, without Root.
_OPFO_Tree(Root) {
	Text := ""
	loop files, Root . "\*", "DFR"
		Text .= SubStr(A_LoopFilePath, StrLen(Root) + 2) . (InStr(A_LoopFileAttrib, "D") ? "\" : "") . "`n"
	return StrReplace(RTrim(Sort(Text), "`n"), "`n", " ")
}

_OPFO_SweepLeavesTheLiving(S) {
	Root := S.Dir . "\root"
	Fill() {
		if DirExist(Root)
			DirDelete(Root, true)
		for Path in ["ergopti_ollama_1.json", "ergopti_remote_1.conf", "ergopti_other_1.json", "ergopti_llm_dead\ergopti_ollama_2.out",
			"ergopti_llm_dead\ergopti_remote_2.out.exit", "ergopti_llm_half\ergopti_ollama_3.out", "ergopti_llm_half\notes.txt",
			"ergopti_llm_mine\ergopti_ollama_4.json", "ergopti_llm_mine\ergopti_remote_4.json", "sub\ergopti_ollama_5.json"]
			_OPFO_Write(Root . "\" . Path)
		_OPFO_Write(Root . "\ergopti_ollama_new.json", true)
		_OPFO_Write(Root . "\ergopti_llm_live\ergopti_ollama_6.json", true)
	}
	Kept := "ergopti_llm_half\ ergopti_llm_half\notes.txt ergopti_llm_live\ ergopti_llm_live\ergopti_ollama_6.json "
		. "ergopti_llm_mine\ ergopti_llm_mine\ergopti_ollama_4.json ergopti_llm_mine\ergopti_remote_4.json "
		. "ergopti_ollama_new.json ergopti_other_1.json sub\ sub\ergopti_ollama_5.json"
	Fill()
	_LLM_Ollama_StreamCleanupOrphans(Root, Root . "\ergopti_llm_mine")
	AssertEqual(Kept, _OPFO_Tree(Root), "given folders")
	; Without arguments, the temporary folder and the folder of this instance.
	Fill()
	S.Replace(_LLM_Ollama_TempDir, (*) => Root . "\ergopti_llm_mine")
	_OPFO_WithTemp(Root, () => _LLM_Ollama_StreamCleanupOrphans())
	AssertEqual(Kept, _OPFO_Tree(Root), "the folders of this process")
	; Without a folder of its own the sweep cannot tell the living from the dead.
	Fill()
	Before := _OPFO_Tree(Root)
	S.Replace(_LLM_Ollama_TempDir, Refuse)
	S.Logs := []
	_LLM_Ollama_StreamCleanupOrphans(Root)
	AssertEqual(Before, _OPFO_Tree(Root), "nothing is swept")
	S.Logged("warn|LLM.ollama|Orphan cleanup skipped: no folder")
	Refuse(*) {
		throw Error("no folder")
	}
}
Test("Ollama sweep: only old files of dead instances go", _OAAD_In.Bind(_OPFO_SweepLeavesTheLiving))

; Runs Body until the clock did not move meanwhile, so its elapsed time is exact.
_OPFO_WithinOneTick(Body) {
	loop {
		Before := A_TickCount
		Body.Call(Before)
		if A_TickCount == Before
			return
	}
}

_OPFO_SweepIsThrottled(S) {
	global _LLM_Ollama_LastSweepTick, _LLM_OLLAMA_ORPHAN_SWEEP_MS
	; [the last sweep, milliseconds ago; the pause between sweeps; whether one is due]
	for Vector in [[0, 1, false], [0, 0, true], [500, 500, true], [500, 501, false], [499, 500, false], [70000, 60000, true]] {
		_LLM_OLLAMA_ORPHAN_SWEEP_MS := Vector[2]
		_OPFO_WithinOneTick(Sweep.Bind(Vector[1]))
		S.Armed(Vector[3] ? "-1" : "", Vector[1] . " ms after a sweep, pause " . Vector[2])
	}
	_LLM_OLLAMA_ORPHAN_SWEEP_MS := 0x7FFFFFFF, _LLM_Ollama_LastSweepTick := 0, S.Timers := []
	Before := A_TickCount
	_LLM_Ollama_ScheduleOrphanSweep()
	S.Armed("-1", "the first sweep never waits")
	AssertEqual(_LLM_Ollama_StreamCleanupOrphans, S.Timers[1].Fn)
	AssertTrue(_LLM_Ollama_LastSweepTick >= Before && _LLM_Ollama_LastSweepTick <= A_TickCount, "and is remembered")
	Sweep(Ago, Now) {
		global _LLM_Ollama_LastSweepTick
		S.Timers := []
		_LLM_Ollama_LastSweepTick := Now - Ago
		_LLM_Ollama_ScheduleOrphanSweep()
	}
}
Test("Ollama sweep: it is due at the exact end of its pause", _OAAD_In.Bind(_OPFO_SweepIsThrottled))
