; updater/engine/config_restore.ahk

; ==============================================================================
; MODULE: Configuration Restore Transaction
; DESCRIPTION:
; Replaces the configuration files while the driver runs, then reloads it: the Versions
; window with the backup of an older version, and the Configuration menu with a backup file
; of this computer or another (settings/engine/backup/backup_commands.ahk).
;
; FEATURES & RATIONALE:
; The settings in memory are older than the files from the first write on. The one
; configuration bundle is held from before it until the reload took over, so nothing this
; process still saves can replace what was restored, and a refused reload keeps it held.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ Transaction =======
; ==============================
; ==============================

/**
 * Replaces the configuration, then reloads, while old RAM cannot regain disk authority.
 * @param {Func} ReplaceFn - Writes the files and answers a Map as ConfigBackup_Restore does.
 * @param {Func} ReportFn - Receives each phase: a Map of phase, backup_path and cause ("missing",
 *   "backup" or "unexpected").
 * @param {Func} ScheduleFn - Receives the reload to call later, and answers 1 once it is taken.
 * @returns {boolean} Whether the reload is scheduled or under way.
 */
ConfigRestore_Run(ReplaceFn, ReportFn, ScheduleFn) {
	global ConfigurationFile
	if ReleaseInstall_Busy() {
		_ConfigRestore_ReportFailure(ReportFn)
		return false
	}
	Bundle := ConfigWriteAcquireLifecycleBundle()
	if !IsObject(Bundle) {
		LoggerError("ConfigBackup", "Configuration restore refused because another configuration transaction owns admission.")
		_ConfigRestore_ReportFailure(ReportFn)
		return false
	}
	Attempt := {bundle: Bundle, path: ConfigurationFile, state: "preparing", publication_possible: false, pre_path: "",
		report: ReportFn}
	try {
		; The pre-restore backup must include every earlier accepted RAM edit.
		; Keep the same terminal barrier until its replacement process takes over.
		if !_ConfigFullSaveSettleTerminal(Bundle) {
			LoggerError("ConfigBackup", "Configuration restore refused because an earlier accepted full save remains non-durable.")
			_ConfigRestore_ReportFailure(ReportFn)
			return false
		}
		ReportFn.Call(Map("phase", "restoring"))
		Attempt.publication_possible := true
		Result := ReplaceFn.Call()
		Attempt.pre_path := IsObject(Result["pre"]) ? Result["pre"]["path"] : ""
		if !Result["ok"] {
			; These two results precede every restore write; a write refusal may
			; already have published earlier files and must retain disk authority.
			if Result["reason"] == "missing" || Result["reason"] == "backup"
				Attempt.publication_possible := false
			_ConfigRestore_ReportFailure(Attempt.report, Attempt.pre_path,
				Attempt.publication_possible ? "unexpected" : Result["reason"])
			return false
		}
		ReportFn.Call(Map("phase", "restored", "backup_path", Attempt.pre_path))
		Attempt.state := "waiting"
		try Armed := ScheduleFn.Call(_ConfigRestore_Reload.Bind(Attempt))
		catch as Err {
			if Attempt.state == "handed_off" {
				LoggerWarn("ConfigBackup", "The restore timer raised after its exact reload handoff: {1}.", Err.Message)
				return true
			}
			_ConfigRestore_Refused(Attempt, "timer-raised: " . Err.Message)
			return false
		}
		if Attempt.state == "handed_off"
			return true
		if (Armed != 1) {
			_ConfigRestore_Refused(Attempt, "reload-timer-not-taken")
			return false
		}
		return Attempt.state == "waiting"
	} catch as Err {
		LoggerError("ConfigBackup", "Configuration restore raised: {1}.", Err.Message)
		_ConfigRestore_ReportFailure(Attempt.report, Attempt.pre_path)
		return false
	} finally {
		if Attempt.state == "preparing" {
			if Attempt.publication_possible
				_ConfigRestore_Refused(Attempt, "write-incomplete")
			else
				_ConfigWriteTerminalRelease(Bundle)
		}
	}
}

/** Reports a failure; whoever shows it has the words. */
_ConfigRestore_ReportFailure(ReportFn, PrePath := "", Cause := "unexpected") {
	ReportFn.Call(Map("phase", "failed", "cause", Cause, "backup_path", PrePath))
}

/** Transfers one exact terminal owner; replayed native callbacks are inert. */
_ConfigRestore_Reload(Attempt, *) {
	PreviousCritical := Critical("On")
	try {
		if Attempt.state != "waiting"
			return false
		Attempt.state := "launching"
	} finally Critical(PreviousCritical)
	if !_ConfigWriteTerminalOwnsExact(Attempt.bundle, Attempt.path) {
		Attempt.state := "retired"
		LoggerWarn("ConfigBackup", "A queued restore reload no longer owns its exact terminal bundle.")
		return false
	}
	try Accepted := ReloadPreservingSuspend(0, Attempt.bundle, _ConfigRestore_Refused.Bind(Attempt))
	catch as Err {
		_ConfigRestore_Refused(Attempt, "reload-raised: " . Err.Message)
		return false
	}
	if (Accepted != 1) {
		_ConfigRestore_Refused(Attempt, "reload-refused")
		return false
	}
	PreviousCritical := Critical("On")
	try {
		if Attempt.state == "launching"
			Attempt.state := "handed_off"
		return Attempt.state == "handed_off"
	} finally Critical(PreviousCritical)
}

/** Keeps restored disk authoritative when the live old runtime survives. */
_ConfigRestore_Refused(Attempt, Reason) {
	PreviousCritical := Critical("On")
	try {
		if Attempt.state == "refused"
			return false
		Stale := !_ConfigWriteTerminalOwnsExact(Attempt.bundle, Attempt.path)
		if !Stale {
			if !ConfigTransitionRetainBarrier(Attempt.bundle)
				throw Error("The restored configuration terminal barrier could not be retained.")
			Attempt.state := "refused"
		}
	} finally Critical(PreviousCritical)
	if Stale {
		LoggerDebug("ConfigBackup", "A stale restore refusal cannot retain another configuration transition.")
		return false
	}
	LoggerError("ConfigBackup", "The restored configuration remains protected until Reload or Exit succeeds ({1}).", Reason)
	try _ConfigRestore_ReportFailure(Attempt.report, Attempt.pre_path)
	finally ReloadRefusedNotify()
	return true
}
