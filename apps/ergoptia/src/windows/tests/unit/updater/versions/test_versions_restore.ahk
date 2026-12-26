; tests/unit/updater/versions/test_versions_restore.ahk

; ==============================================================================
; MODULE: Versions Window Restore Tests
; DESCRIPTION:
; Puts a configuration backup back from the Versions window: what the page is
; told at each step, and who may write the configuration until the restart.
;
; FEATURES & RATIONALE:
; 1. Nothing is written and nothing restarts: the owners of those acts are
;    replaced, and a case reads the order in which they were asked.
; 2. Once a file was written, the running app holds a configuration older than
;    the disk's. Every way the restart can fail keeps the app from saving it.
; ==============================================================================

#Requires AutoHotkey v2.0





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

_UVR_Test(Name, Body) {
	Test("Versions restore: " . Name, (*) => _UVW_Scope((State, Browser) => _UVR_Case(Body, Browser)))
}

; Runs Body(Plan, Page). Plan holds what each owner answers, and in Events what
; was asked of them, in order.
_UVR_Case(Body, Browser) {
	_UVW_Open(Browser)
	; What the page is told, in the order the restore says it.
	Page := {Scripts: []}
	Plan := {Events: [], Busy: false, Bundle: {Name: "bundle"}, Settled: true, Armed: true, Owns: true, Retained: true,
		Reload: 1, Timer: 0, Restore: () => Map("ok", true, "reason", "", "pre", Map("path", "C:\pre")), Quiet: true}
	Ask(Name, Answer) => (Args*) => (Plan.Events.Push(Name), Plan.Quiet := Plan.Quiet && (Name == "owns" || Name == "retain" || !A_IsCritical),
		Answer.Call(Args*))
	UpdaterDoubles_With([[_CLW_Eval, (Script) => Page.Scripts.Push(Script)], [ReleaseInstall_Busy, () => Plan.Busy], [ConfigWriteAcquireLifecycleBundle, Ask("acquire", () => Plan.Bundle)],
		[_ConfigFullSaveSettleTerminal, Ask("settle", (Bundle, *) => Plan.Settled && Bundle == Plan.Bundle)],
		[ConfigBackup_Restore, Ask("restore", _UVR_RestoreAsked.Bind(Plan))],
		[TimerArmOneShotMs, Ask("timer", _UVR_Armed.Bind(Plan))],
		[_ConfigWriteTerminalRelease, Ask("release", (Bundle) => AssertTrue(Bundle == Plan.Bundle))],
		[_ConfigWriteTerminalOwnsExact, Ask("owns", (Bundle, Path) => Plan.Owns && Bundle == Plan.Bundle && Path == ConfigurationFile)],
		[ConfigTransitionRetainBarrier, Ask("retain", (Bundle) => Plan.Retained && Bundle == Plan.Bundle)],
		[ReloadPreservingSuspend, Ask("reload", _UVR_Reloaded.Bind(Plan))],
		[ReloadRefusedNotify, Ask("notify", (*) => 0)]], () => Body.Call(Plan, Page))
	AssertTrue(Plan.Quiet, "each owner is asked in an interruptible thread")
}

_UVR_RestoreAsked(Plan, Folder, Id) {
	global _ConfigDir
	AssertTrue(Folder == _ConfigDir && Id == "pre-1")
	return Plan.Restore.Call()
}

_UVR_Armed(Plan, Callback, Delay) {
	AssertEqual(400, Delay, "the page has the time to say it before the restart")
	Plan.Timer := Callback
	return IsObject(Plan.Armed) ? Plan.Armed.Call() : Plan.Armed
}

_UVR_Reloaded(Plan, SuccessFn, Bundle, RefusedFn) {
	AssertTrue(SuccessFn == 0 && Bundle == Plan.Bundle)
	Plan.Refuse := RefusedFn
	return IsObject(Plan.Reload) ? Plan.Reload.Call() : Plan.Reload
}

_UVR_Said(Phase, Fields := "") => 'setRestoreProgress({"phase":"' . Phase . '"' . Fields . "})"

_UVR_Failed(Reason, PrePath := "") => _UVR_Said("failed", ',"reason_key":"changelog_window.restore_error_' . Reason
	. '","backup_path":' . JsonStringLiteral(PrePath))

_UVR_Asked(Plan) {
	Text := _UUC_Joined(Plan.Events)
	Plan.Events.Length := 0
	return Text
}

global UVR_DONE := _UVR_Said("restoring") . "`n" . _UVR_Said("restored", ',"backup_path":"C:\\pre"')
global UVR_KEPT := "[ERROR] [Changelog] The restored configuration remains protected until Reload or Exit succeeds ("





; ==============================
; ==============================
; ======= 2/ The Restore =======
; ==============================
; ==============================

_UVR_Restores(Plan, Page) {
	global UVR_DONE
	AssertEqual(true, _CLW_RestoreBackup("pre-1"))
	AssertEqual("acquire settle restore timer", _UVR_Asked(Plan), "earlier changes are saved before the backup is put back")
	AssertEqual(UVR_DONE, _UVI_Said(Page))
	AssertEqual(true, Plan.Timer.Call())
	AssertEqual("owns reload", _UVR_Asked(Plan), "then the app restarts on it, without letting go of the files")
	AssertEqual(false, Plan.Timer.Call(), "once")
	AssertEqual("", _UVR_Asked(Plan))
	AssertEqual("", _UVI_Said(Page))
	Plan.Restore := () => Map("ok", true, "reason", "", "pre", 0)
	AssertEqual(true, _CLW_RestoreBackup("pre-1"))
	AssertEqual(_UVR_Said("restoring") . "`n" . _UVR_Said("restored", ',"backup_path":""'), _UVI_Said(Page))
}
_UVR_Test("a backup is put back, then the app restarts", _UVR_Restores)

_UVR_Refusals(Plan, Page) {
	Plan.Busy := true
	AssertEqual(false, _CLW_RestoreBackup("pre-1"))
	AssertEqual("", _UVR_Asked(Plan), "nothing is restored during an install")
	AssertEqual(_UVR_Failed("unexpected"), _UVI_Said(Page))
	Plan.Busy := false, Bundle := Plan.Bundle, Plan.Bundle := 0
	Log := UpdaterLog_Of(() => AssertEqual(false, _CLW_RestoreBackup("pre-1")))
	AssertEqual("[ERROR] [Changelog] Configuration restore refused because another configuration transaction owns admission.`n", Log)
	AssertEqual("acquire", _UVR_Asked(Plan))
	AssertEqual(_UVR_Failed("unexpected"), _UVI_Said(Page))
	Plan.Bundle := Bundle, Plan.Settled := false
	Log := UpdaterLog_Of(() => AssertEqual(false, _CLW_RestoreBackup("pre-1")))
	AssertEqual("[ERROR] [Changelog] Configuration restore refused because an earlier accepted full save remains non-durable.`n", Log)
	AssertEqual("acquire settle release", _UVR_Asked(Plan), "the files are given back untouched")
	AssertEqual(_UVR_Failed("unexpected"), _UVI_Said(Page))
}
_UVR_Test("a restore that cannot start changes nothing", _UVR_Refusals)

_UVR_FailedRestores(Plan, Page) {
	global UVR_KEPT
	for Reason in ["missing", "backup"] {
		Plan.Restore := _UVR_Result.Bind(Reason, Map("path", "C:\pre"))
		AssertEqual(false, _CLW_RestoreBackup("pre-1"))
		AssertEqual("acquire settle restore release", _UVR_Asked(Plan), Reason . ": no file was written, so the files are given back")
		AssertEqual(_UVR_Said("restoring") . "`n" . _UVR_Failed(Reason, "C:\pre"), _UVI_Said(Page))
	}
	Plan.Restore := _UVR_Result.Bind("write", Map("path", "C:\pre"))
	Log := UpdaterLog_Of(() => AssertEqual(false, _CLW_RestoreBackup("pre-1")))
	AssertContains(Log, UVR_KEPT . "A configuration restore write did not complete.)")
	AssertEqual("acquire settle restore owns retain notify", _UVR_Asked(Plan), "a file may be written: the app keeps from saving over it")
	AssertEqual(_UVR_Said("restoring") . "`n" . _UVR_Failed("unexpected", "C:\pre") . "`n" . _UVR_Failed("unexpected", "C:\pre"),
		_UVI_Said(Page))
	Plan.Restore := _UVW_Refuse
	Log := UpdaterLog_Of(() => AssertEqual(false, _CLW_RestoreBackup("pre-1")))
	AssertContains(Log, "[ERROR] [Changelog] Configuration restore raised: The browser refused.")
	AssertEqual("acquire settle restore owns retain notify", _UVR_Asked(Plan))
	AssertEqual(_UVR_Said("restoring") . "`n" . _UVR_Failed("unexpected") . "`n" . _UVR_Failed("unexpected"), _UVI_Said(Page))
}
_UVR_Result(Reason, Pre) => Map("ok", false, "reason", Reason, "pre", Pre)
_UVR_Test("a restore that fails says why and protects what it wrote", _UVR_FailedRestores)





; ==============================
; ==============================
; ======= 3/ The Restart =======
; ==============================
; ==============================

_UVR_TimerRefused(Plan, Page) {
	global UVR_KEPT, UVR_DONE
	for Armed, Reason in Map(0, "The restore reload timer did not acknowledge admission.", 2, "The restore reload timer did not acknowledge admission.",
		_UVW_Refuse, "The restore reload timer failed: The browser refused") {
		Plan.Armed := Armed
		Log := UpdaterLog_Of(() => AssertEqual(false, _CLW_RestoreBackup("pre-1")))
		AssertEqual(UVR_KEPT . Reason . ").`n", RegExReplace(Log, "\[DEBUG\][^\n]*\n"))
		AssertEqual("acquire settle restore timer owns retain notify", _UVR_Asked(Plan))
		AssertEqual(UVR_DONE . "`n" . _UVR_Failed("unexpected", "C:\pre"), _UVI_Said(Page))
		AssertEqual(false, Plan.Timer.Call(), "a timer that fires all the same restarts nothing")
		AssertEqual("", _UVR_Asked(Plan))
	}
}
_UVR_Test("without a restart the restored files stay protected", _UVR_TimerRefused)

_UVR_ImmediateTimer(Plan, Page) {
	Plan.Armed := () => Plan.Timer.Call()
	AssertEqual(true, _CLW_RestoreBackup("pre-1"), "a restart that began at once is a success")
	AssertEqual("acquire settle restore timer owns reload", _UVR_Asked(Plan))
	Plan.Armed := () => (Plan.Timer.Call(), 0)
	AssertEqual(true, _CLW_RestoreBackup("pre-1"), "whatever the timer says")
	Plan.Armed := () => (Plan.Timer.Call(), _UVW_Refuse())
	Log := UpdaterLog_Of(() => AssertEqual(true, _CLW_RestoreBackup("pre-1")))
	AssertContains(Log, "[WARNING] [Changelog] The restore timer raised after its exact reload handoff: The browser refused.")
	_UVR_Asked(Plan)
	Plan.Reload := 0
	Plan.Armed := () => (Plan.Timer.Call(), 1)
	AssertEqual(false, _CLW_RestoreBackup("pre-1"), "a restart that was refused at once is a failure")
	AssertEqual("acquire settle restore timer owns reload owns retain notify", _UVR_Asked(Plan))
}
_UVR_Test("a restart that begins at once counts", _UVR_ImmediateTimer)

_UVR_ReloadRefused(Plan, Page) {
	global UVR_KEPT
	for Reload, Reason in Map(0, "The restored configuration reload was refused before handoff.",
		2, "The restored configuration reload was refused before handoff.",
		_UVW_Refuse, "The restored configuration reload raised: The browser refused") {
		Plan.Reload := Reload
		AssertEqual(true, _CLW_RestoreBackup("pre-1"))
		_UVI_Said(Page), _UVR_Asked(Plan)
		Log := UpdaterLog_Of(() => AssertEqual(false, Plan.Timer.Call()))
		AssertEqual(UVR_KEPT . Reason . ").`n", Log)
		AssertEqual("owns reload owns retain notify", _UVR_Asked(Plan))
		AssertEqual(_UVR_Failed("unexpected", "C:\pre"), _UVI_Said(Page))
		AssertEqual(false, Plan.Refuse.Call("late"), "a refusal is told once")
		AssertEqual("", _UVR_Asked(Plan))
	}
	; The new process can refuse after the restart was accepted, or during it.
	Plan.Reload := 1
	AssertEqual(true, _CLW_RestoreBackup("pre-1"))
	AssertEqual(true, Plan.Timer.Call())
	_UVI_Said(Page), _UVR_Asked(Plan)
	Log := UpdaterLog_Of(() => AssertEqual(true, Plan.Refuse.Call("it stopped")))
	AssertEqual(UVR_KEPT . "it stopped).`n", Log)
	AssertEqual("owns retain notify", _UVR_Asked(Plan))
	Plan.Reload := () => (Plan.Refuse.Call("it stopped"), 1)
	AssertEqual(true, _CLW_RestoreBackup("pre-1"))
	AssertEqual(false, Plan.Timer.Call(), "a restart refused while it was accepted did not happen")
}
_UVR_Test("a refused restart is told once and protects the files", _UVR_ReloadRefused)

_UVR_LostFiles(Plan, Page) {
	AssertEqual(true, _CLW_RestoreBackup("pre-1"))
	_UVI_Said(Page), _UVR_Asked(Plan)
	Plan.Owns := false
	Log := UpdaterLog_Of(() => AssertEqual(false, Plan.Timer.Call()))
	AssertEqual("[WARNING] [Changelog] A queued restore reload no longer owns its exact terminal bundle.`n", Log)
	AssertEqual("owns", _UVR_Asked(Plan), "a restart whose files went to another task is dropped")
	AssertEqual(false, Plan.Timer.Call())
	AssertEqual("", _UVR_Asked(Plan))
	Plan.Owns := true
	AssertEqual(true, _CLW_RestoreBackup("pre-1"))
	AssertEqual(true, Plan.Timer.Call())
	_UVI_Said(Page), _UVR_Asked(Plan)
	Plan.Owns := false
	Log := UpdaterLog_Of(() => AssertEqual(false, Plan.Refuse.Call("late")))
	AssertEqual("[DEBUG] [Changelog] A stale restore refusal cannot retain another configuration transition.`n", Log)
	AssertEqual("owns", _UVR_Asked(Plan), "and its refusal protects nothing of theirs")
	AssertEqual("", _UVI_Said(Page))
	Plan.Owns := true, Plan.Retained := false
	AssertEqual("The restored configuration terminal barrier could not be retained.", _UFS_Thrown(() => Plan.Refuse.Call("late")))
	AssertEqual(0, A_IsCritical)
}
_UVR_Test("files that went to another task are left to it", _UVR_LostFiles)
