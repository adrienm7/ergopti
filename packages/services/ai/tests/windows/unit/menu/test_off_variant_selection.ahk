; tests/unit/ai/menu/test_off_variant_selection.ahk

; ==============================================================================
; MODULE: AI-Off Variant Selection (Windows)
; DESCRIPTION:
; Which AI graph the next start parses: what asks for the variant without the AI
; runtime, the forwarder written or removed, and the switches that leave it. The
; files go to a folder of the test and no reload runs.
;
; ROOT CAUSE ENCODED:
; A forwarder left behind while the AI is on, or written without its menus, gives
; a start without the AI the user asked for, or an empty AI menu.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

; This runner loads neither AI graph, so the test says which one is parsed.
global AiGraph_IsOff := (*) => false

; Runs Body with functions replaced: [function, replacement] pairs, replacements without the function itself.
_LAOV_With(Stubs, Body) {
	Replaced := []
	try {
		for Stub in Stubs {
			Stub[1].DefineProp("Call", { Call: _LAOV_Call.Bind(Stub[2]) })
			Replaced.Push(Stub[1])
		}
		return Body.Call()
	} finally {
		for Fn in Replaced
			Fn.DeleteProp("Call")
	}
}

_LAOV_Call(Replacement, Self, Arguments*) {
	return Replacement.Call(Arguments*)
}

; Runs Body(Root) on a folder of its own holding the forwarder and the snapshot.
_LAOV_InFolder(Body) {
	Root := A_Temp . "\ai_off_test_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Root)
	Delete(Path, Recurse := false) {
		; An empty path names the working folder: nothing but this test's own folder may go.
		if InStr(Path, Root . "\") != 1
			throw Error("a folder outside the test's own was to be deleted: <" . Path . ">")
		return (Func.Prototype.Call)(DirDelete, Path, Recurse)
	}
	try _LAOV_With([[AiOffVariant_Dir, () => Root . "\off"], [AiOffVariant_SnapshotPath, () => Root . "\menus.txt"], [DirDelete, Delete]], Body.Bind(Root))
	finally DirDelete(Root, true)
}





; ============================================
; ============================================
; ======= 2/ What asks for the variant =======
; ============================================
; ============================================

_LAOV_Wanted() {
	global Features
	Saved := Features["llm"]
	try {
		for Row in [[false, "off", true], [false, "auto", false], [true, "off", false], [true, "auto", false]] {
			Features["llm"] := Map("enabled", Row[1], ConfigLeaf.AGENT_MODE, Row[2])
			AssertEqual(Row[3], AiOffVariant_Wanted() ? true : false, "AI " . Row[1] . ", agent " . Row[2])
		}
		Features["llm"] := Map("enabled", false)
		AssertEqual(ManifestDefaultFor(ConfigKey.LLM_AGENT_MODE) == "off", AiOffVariant_Wanted() ? true : false,
			"without a stored mode, the manifest's own")
	} finally Features["llm"] := Saved
}
Test("AI-off selection: the variant needs the AI and the agent off", _LAOV_Wanted)

; Refreshes with each collaborator recorded, and gives what ran.
_LAOV_Refresh(IsOff, Wanted, Snapshot, Written := true) {
	global AiGraph_IsOff
	Steps := ""
	Saved := AiGraph_IsOff
	try {
		AiGraph_IsOff := (*) => IsOff
		Result := _LAOV_With([[AiOffVariant_Wanted, () => Wanted], [AiOffVariant_ReadSnapshot, () => Snapshot],
			[AiOffVariant_Clear, () => Steps .= " clear"], [AiOffVariant_WriteSnapshot, () => (Steps .= " write", Written)],
			[_AiOffVariant_Select, () => Steps .= " select"], [ReloadPreservingSuspend, () => Steps .= " reload"]], AiOffVariant_Refresh)
	} finally AiGraph_IsOff := Saved
	return (Result ? "holds" : "leaves") . Steps
}

_LAOV_RefreshCases() {
	AssertEqual("holds", _LAOV_Refresh(true, true, Map()), "the variant serves an AI that stays off")
	AssertEqual("leaves clear reload", _LAOV_Refresh(true, false, Map()), "the variant gives way when the AI is asked for")
	AssertEqual("leaves clear reload", _LAOV_Refresh(true, true, false), "or when its menus are out of date")
	AssertEqual("holds clear", _LAOV_Refresh(false, false, Map()), "the full graph stays selected")
	AssertEqual("holds write select", _LAOV_Refresh(false, true, false), "the menus are written before the selection")
	AssertEqual("leaves write clear", _LAOV_Refresh(false, true, false, false), "without menus nothing is selected")
}
Test("AI-off selection: the next start's graph follows the configuration", _LAOV_RefreshCases)

_LAOV_Timer() {
	Armed := []
	_LAOV_With([[TimerArmOneShotMs, (Callback, Delay) => Armed.Push([Callback, Delay])], [TimingsGet, (Section, Key) => Section . "." . Key]],
		AiOffVariant_ScheduleRefresh)
	AssertEqual(1, Armed.Length)
	AssertEqual("llm.off_variant_refresh_delay_ms", Armed[1][2], "after the shared delay")
	Runs := 0
	_LAOV_With([[AiOffVariant_Refresh, () => Runs += 1]], Armed[1][1])
	AssertEqual(1, Runs, "the timer refreshes the selection")
	_LAOV_With([[AiOffVariant_Refresh, () => Runs += 1], [ConfigMutationBusy, () => true],
		[TimerArmOneShotMs, (Callback, Delay) => Armed.Push([Callback, Delay])]], Armed[1][1])
	AssertEqual(1, Runs, "a configuration write in progress is not read as a read-only configuration")
	AssertEqual(2, Armed.Length, "the refresh is asked again")
	AssertEqual(Armed[1][1], Armed[2][1])
	Lines := []
	_LAOV_WithLog(Lines, () => _LAOV_With([[AiOffVariant_Refresh, _LAOV_Fail]], Armed[1][1]))
	AssertEqual(1, Lines.Length, "a failure is reported, not thrown")
	AssertContains(Lines[1], "[ERROR]")
	AssertContains(Lines[1], "the disk is full")
}
_LAOV_Fail(*) {
	throw Error("the disk is full")
}

; Runs Body while the lines of the variant are collected.
_LAOV_WithLog(Lines, Body) {
	global _LOGGER_TEST_SINK, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT
	Saved := _LOGGER_TEST_SINK
	_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	LoggerSetTestSink((Line) => InStr(Line, "[AiOffVariant]", true) ? Lines.Push(Line) : 0)
	try Body.Call()
	finally _LOGGER_TEST_SINK := Saved
}
Test("AI-off selection: the refresh waits its delay and reports its failure", _LAOV_Timer)





; ================================
; ================================
; ======= 3/ The forwarder =======
; ================================
; ================================

; The one file below Folder.
_LAOV_Only(Folder) {
	Found := []
	loop files, Folder . "\*", "FR"
		Found.Push(A_LoopFileFullPath)
	AssertEqual(1, Found.Length, "one file is written")
	return Found[1]
}

_LAOV_Forwarder() {
	_LAOV_InFolder(Body)
	Body(Root) {
		DirCreate(Root . "\off.tmp\stale")
		_AiOffVariant_Select()
		File := _LAOV_Only(AiOffVariant_Dir())
		AssertEqual(SubStr(AiOffVariant_ForwarderText(), 2), FileRead(File, "UTF-8"), "the forwarder, its mark read as such")
		AssertFalse(DirExist(Root . "\off.tmp"), "nothing is left of the staging folder")
		AssertFalse(DirExist(Root . "\off\stale"), "nor of an interrupted one")
		FileDelete(File), FileAppend("mine", File)
		_AiOffVariant_Select()
		AssertEqual("mine", FileRead(File), "a selection already made is kept")
		AiOffVariant_Clear()
		AssertFalse(DirExist(Root . "\off"), "clearing removes the whole folder")
		Lines := []
		_LAOV_WithLog(Lines, AiOffVariant_Clear)
		AssertEqual(0, Lines.Length, "nothing to clear is no event")
		_LAOV_With([[FSWrite, (Path, Text) => false]], () => AssertContains(_LNQF_Refusal(_AiOffVariant_Select),
			"the AI-off forwarder could not be written to " . Root . "\off.tmp"))
		AssertFalse(DirExist(Root . "\off"), "a failed write selects nothing")
	}
}
Test("AI-off selection: the forwarder appears whole or not at all", _LAOV_Forwarder)





; ======================================
; ======================================
; ======= 4/ Leaving the variant =======
; ======================================
; ======================================

; Commits a switch of the variant and gives the update it asked for and what followed.
_LAOV_Commit(Key, Value, Saves) {
	global Features
	Saved := Features["llm"], Steps := "", Update := 0
	Commit(Path, Updates, Context, WriterFn, NotifyFn, PublishFn) {
		AssertEqual("the AI-off variant's '" . Key . "' switch|0|0", Context . "|" . WriterFn . "|" . NotifyFn, "the save names its cause")
		Update := Updates[1]
		if Saves
			PublishFn.Call()
		return Saves
	}
	try {
		Features["llm"] := Map("enabled", false)
		Result := _LAOV_With([[ConfigCommitUpdates, Commit], [AiOffVariant_Clear, () => Steps .= " clear"],
			[ReloadPreservingSuspend, () => (Steps .= " reload", true)]], AiOffVariant_CommitAndReload.Bind(Key, Value, "row", 1))
		return { Result: Result, Steps: Steps, Update: Update, Llm: Features["llm"] }
	} finally Features["llm"] := Saved
}

_LAOV_Commits() {
	On := _LAOV_Commit("enabled", "stored true", true)
	AssertEqual(true, On.Result)
	AssertEqual(" clear reload", On.Steps, "the full graph is selected before the reload")
	AssertEqual("llm|enabled|stored true", On.Update.Section . "|" . On.Update.Key . "|" . On.Update.Value)
	AssertEqual(true, On.Llm["enabled"], "a later full save keeps the switch on")
	Mode := _LAOV_Commit("agent_mode", "auto", true)
	AssertEqual("auto", Mode.Llm["agent_mode"])
	AssertEqual(false, Mode.Llm["enabled"], "the agent alone does not switch the AI on")
	Refused := _LAOV_Commit("enabled", "stored true", false)
	AssertEqual(false, Refused.Result)
	AssertEqual("", Refused.Steps, "a refused save changes nothing")
	AssertEqual(false, Refused.Llm["enabled"])
	WasSuspended := A_IsSuspended
	try {
		Suspend(true)
		Paused := _LAOV_Commit("enabled", "stored true", true)
	} finally Suspend(WasSuspended)
	AssertEqual(false, Paused.Result, "a paused driver waits")
	AssertEqual(0, Paused.Update, "and saves nothing")
}
Test("AI-off selection: a switch is saved, then the full graph is loaded", _LAOV_Commits)
