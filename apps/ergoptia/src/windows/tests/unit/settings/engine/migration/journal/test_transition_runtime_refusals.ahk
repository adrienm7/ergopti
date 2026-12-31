; tests/unit/settings/engine/migration/journal/test_transition_runtime_refusals.ahk

; ==============================================================================
; MODULE: Configuration Transition Runtime Refusals
; DESCRIPTION:
; Which ports, folders, text arguments and retained owners the transition
; runtime refuses, with the words each refusal gives, and that its filesystem
; work always runs outside Critical.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Native port =======
; ==============================
; ==============================

; The message of the error Fn throws, "" when it throws none.
_TRR_Message(Fn) {
	try Fn.Call()
	catch as Err
		return Type(Err) . ": " . Err.Message
	return ""
}

class _TRR_ForeignMap extends Map {
}

_TRR_OnlyTheUnchangedPortIsOwned() {
	Port := ConfigTransitionProductionPort()
	AssertTrue(ConfigTransitionProductionPort() == Port, "one native port serves the whole session")
	AssertEqual(1, ConfigTransitionProductionPort(Port))
	Port["extra"] := FSStrictExists
	try AssertEqual(0, ConfigTransitionProductionPort(Port), "a ninth method is not the issued port")
	finally Port.Delete("extra")
	ObjSetBase(Port, _TRR_ForeignMap.Prototype)
	try AssertEqual(0, ConfigTransitionProductionPort(Port), "a port given another class is not the issued port")
	finally ObjSetBase(Port, Map.Prototype)
	Port["exists"] := FSReadUtf8Exact
	try Message := _TRR_Message(() => ConfigTransitionProductionPort())
	finally Port["exists"] := FSStrictExists
	AssertEqual("Error: The canonical native transition port data image changed", Message)
	AssertEqual(1, ConfigTransitionProductionPort(Port), "the repaired port is owned again")
}
Test("transition port: only the issued port, unchanged, is owned (transition-refusal-port-image)",
	_TRR_OnlyTheUnchangedPortIsOwned)

_TRR_ARetiredPortIsNeverACustomOne() {
	Port := ConfigTransitionProductionPort()
	AssertEqual(1, ConfigTransitionProductionPort(Port, "retire"))
	AssertEqual("Error: A revoked genuine native transition port cannot dispatch as a custom port",
		_TRR_Message(() => _ConfigTransitionRuntimePort(Port)))
	Fresh := ConfigTransitionProductionPort()
	AssertFalse(Fresh == Port, "a retired port is replaced")
	AssertTrue(_ConfigTransitionRuntimePort(0) == Fresh)
	AssertTrue(_ConfigTransitionRuntimePort(Fresh) == Fresh)
}
Test("transition port: a retired native port is refused, then replaced (transition-refusal-port-retired)",
	_TRR_ARetiredPortIsNeverACustomOne)

; Answers any method name, without being a Map.
class _TRR_Lookalike {
	__Item[Name] => (*) => Format("{:064}", 1)
}

_TRR_OnlyZeroMeansTheNativePort() {
	AssertEqual("0", _ConfigTransitionRuntimePort("0"))
	for Port in ["0", 1, _TRR_Lookalike()]
		AssertEqual(0, ConfigTransitionExpectedOld(1, "abc", Port), "not a port: " . Type(Port))
	Native := ConfigTransitionExpectedOld(1, "abc")
	AssertEqual("1|" . CryptoSha256("abc"), Native["present"] . "|" . Native["hash"])
}
Test("transition port: only the integer 0 stands for the native port (transition-refusal-port-zero)",
	_TRR_OnlyZeroMeansTheNativePort)





; ===================================
; ===================================
; ======= 2/ Folders and text =======
; ===================================
; ===================================

_TRR_FoldersAreRefusedByName() {
	; "C:" names the drive's current folder, never its root.
	for Given in [Map(), "C:", "c:", "d", "\\"]
		AssertEqual(0, ConfigTransitionNormalizeConfigDir(Given), Type(Given))
	Text := ConfigTransitionPathsTomlContent
	for Row in [
		["ValueError: The selected default configuration directory is invalid.",
			() => ConfigTransitionSelectBootConfigDir(Map(), "rel")],
		["ValueError: A paths.toml transition requires a config directory.", () => Text("rel")],
		["TypeError: The default config directory must be a String.", () => Text("C:\n", 1)],
		["ValueError: The default config directory is invalid.", () => Text("C:\n", "rel")],
		["TypeError: The logs folders must be Strings.", () => Text("C:\n", "", 1)],
		["TypeError: The logs folders must be Strings.", () => Text("C:\n", "", "", 1)],
		["ValueError: The logs folder is invalid.", () => Text("C:\n", "", "rel")],
		["ValueError: The default logs folder is invalid.", () => Text("C:\n", "", "", "rel")],
		["TypeError: ExpectedOld must be a Map or the integer sentinel 0.",
			() => ConfigTransitionPresentTarget("p", "c", "0")]]
		AssertEqual(Row[1], _TRR_Message(Row[2]))
	AssertFalse(InStr(Text("C:\n"), "Logs") > 0, "no logs line without a logs folder")
}
Test("transition folders: each refused folder says why (transition-refusal-folders)", _TRR_FoldersAreRefusedByName)

_TRR_LogsOverrideNeedsBothFolders() {
	global _LogsDir, _DefaultLogsDir
	SavedLogs := _LogsDir ?? unset, SavedDefault := _DefaultLogsDir ?? unset
	try {
		_LogsDir := unset, _DefaultLogsDir := unset
		AssertEqual("", ConfigTransitionCurrentLogsOverride())
		_DefaultLogsDir := "C:\default\"
		AssertEqual("", ConfigTransitionCurrentLogsOverride())
		_LogsDir := "C:\custom\", _DefaultLogsDir := unset
		AssertEqual("", ConfigTransitionCurrentLogsOverride())
	} finally _LogsDir := SavedLogs ?? unset, _DefaultLogsDir := SavedDefault ?? unset
}
Test("transition folders: no logs override before both folders are known (transition-refusal-logs-unset)",
	_TRR_LogsOverrideNeedsBothFolders)





; ===================================
; ===================================
; ======= 3/ Retained barrier =======
; ===================================
; ===================================

; Runs Body() while Owner answers Answer to every call.
_TRR_Answering(Owner, Answer, Body) {
	Owner.DefineProp("Call", { Call: (*) => Answer })
	try return Body.Call()
	finally Owner.DeleteProp("Call")
}

_TRR_RetentionNeedsALiveOwner() {
	global _ConfigTransitionRetainedBarrier
	Prior := _ConfigTransitionRetainedBarrier, Bundle := 0
	try {
		_ConfigTransitionRetainedBarrier := unset
		AssertEqual(0, ConfigTransitionRetainedBarrier(), "nothing is retained before the boot sets it")
		_ConfigTransitionRetainedBarrier := false
		Bundle := _ConfigWriteTerminalTryAcquire(["C:\stable\paths.toml"])
		Retain := () => ConfigTransitionRetainBarrier(Bundle)
		AssertEqual(0, _TRR_Answering(_ConfigWriteTerminalIsActive, false, Retain), "no barrier is up")
		AssertEqual(0, _TRR_Answering(_ConfigWriteLeaseOwns, false, Retain), "a file is not owned")
		AssertEqual(0, ConfigTransitionRetainedBarrier(), "a refused bundle is not kept")
		AssertEqual(1, Retain())
		_ConfigWriteTerminalRelease(Bundle)
		Kept := Bundle, Bundle := _ConfigWriteTerminalTryAcquire(["C:\stable\paths.toml"])
		AssertEqual(0, Retain(), "a second bundle never replaces the retained one")
		AssertTrue(ConfigTransitionRetainedBarrier() == Kept)
	} finally {
		_ConfigTransitionRetainedBarrier := Prior
		_ConfigWriteTerminalRelease(Bundle)
	}
}
Test("transition retention: only a live owner is kept, and never replaced (transition-refusal-retention)",
	_TRR_RetentionNeedsALiveOwner)





; =================================
; =================================
; ======= 4/ Critical state =======
; =================================
; =================================

_TRR_FileWorkRunsOutsideCritical() {
	Seen := [], Lines := []
	Port := _CTT_Port(_CTT_NewStore())
	Port["exists"] := (*) => (Seen.Push(A_IsCritical), 0)
	Locator := _TJF_Locator()
	Bundle := _ConfigWriteTerminalTryAcquire([Locator])
	Run(Name, Fn) {
		Seen.Length := 0
		PreviousCritical := Critical("On")
		try {
			Fn.Call()
			AssertTrue(A_IsCritical > 0, Name . " gives the caller its Critical state back")
		} finally Critical(PreviousCritical)
		AssertTrue(Seen.Length > 0, Name . " reached the files")
		for State in Seen
			AssertEqual(0, State, Name . " touches files outside Critical")
	}
	try {
		Run("recovery", () => ConfigTransitionRecoverOwned(Locator, Bundle, Port))
		Run("commit", () => ConfigTransitionCommitOwned(Locator, [], Bundle, Port))
		Run("rollback", () => ConfigTransitionRollbackOwned(Locator, Bundle, Port))
		Run("boot", () => ConfigTransitionRecoverAtBoot(Locator, Port))
		Run("boot or stop", () => ConfigTransitionRecoverAtBootOrThrow(Locator, Port))
		LoggerSetTestSink((Line) => (Seen.Push(A_IsCritical), Lines.Push(Line)))
		Run("log", () => ConfigTransitionLogFailure("TRR", Map("status", "s", "kind", "k")))
	} finally {
		LoggerClearTestSink()
		_ConfigWriteTerminalRelease(Bundle)
	}
	AssertTrue(RegExMatch(Lines[1], "failed \(s/k\): *$") > 0, "no detail is invented: " . Lines[1])
}
Test("transition runtime: files and logs are reached outside Critical (transition-refusal-critical)",
	_TRR_FileWorkRunsOutsideCritical)
