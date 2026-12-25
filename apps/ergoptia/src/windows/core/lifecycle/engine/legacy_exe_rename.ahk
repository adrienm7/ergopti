; core/lifecycle/engine/legacy_exe_rename.ahk

; ==============================================================================
; MODULE: Former Executable Name Migration
; DESCRIPTION:
; Releases up to 1.1.x shipped the driver as ErgoptiPlus.exe. Their updater
; downloads the ErgoptiPlus.exe alias of a newer release and swaps it in place,
; so an updated install still runs under the former name. On its first start
; under that name the driver moves itself to Ergoptia.exe and hands over:
;
; 1. The copy running as ErgoptiPlus.exe waits until the 1.1.x swap worker has
;    seen it ready (its probation lasts 750 ms), then copies itself to
;    Ergoptia.exe in the same folder, points the login shortcut and the Send To
;    shortcuts at the new file, starts it and exits.
; 2. The Ergoptia.exe it started waits for that copy to exit before taking the
;    single-owner mutex, and once ready deletes ErgoptiPlus.exe.
;
; Every step is logged. A failed step stops the move and leaves the running
; copy as it was: the next start under the former name tries again. The
; configuration and data folders are named Ergopti and do not move.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\_generated\update_schedule.ahk

; Read from former_name_migration.windows of _shared/updater/data/defaults.json,
; which explains each value. The executable name of releases up to 1.1.x:
global LEGACY_EXE_NAME := UpdateFormerNameData()["former_exe"]
; The single-owner mutex those releases take: held as well, so a stale copy of
; the former driver cannot run beside this one (Ergoptia.ahk).
global LEGACY_DRIVER_MUTEX_NAME := UpdateFormerNameData()["former_mutex"]
; What the copy running under the former name hands its successor.
global LEGACY_RENAME_RETIRE_ENV := UpdateFormerNameData()["retire_env"]
global LEGACY_RENAME_PARENT_ENV := UpdateFormerNameData()["parent_env"]
; Longer than the 1.1.x swap worker's post-ready probation and its cleanup: an
; exit during the probation would make that worker roll the update back.
global LEGACY_RENAME_HANDOFF_DELAY_MS := UpdateFormerNameData()["handoff_delay_ms"]
; The successor's wait for the former copy to exit, before the mutex gate.
global LEGACY_RENAME_PARENT_WAIT_MS := UpdateFormerNameData()["parent_wait_ms"]
; The former file stays locked for a moment after its process exits (image
; unmapping, antivirus scan).
global LEGACY_RENAME_DELETE_ATTEMPTS := UpdateFormerNameData()["delete_attempts"]
global LEGACY_RENAME_DELETE_RETRY_MS := UpdateFormerNameData()["delete_retry_ms"]
; SYNCHRONIZE: enough to wait for the former copy's exit.
global LEGACY_RENAME_SYNCHRONIZE := 0x00100000

global _LegacyRenameRetireAttempts := 0





; ==================================
; ==================================
; ======= 1/ Names =================
; ==================================
; ==================================

; Whether a path names the former executable.
; @param {String} Path - An executable path.
; @returns {Boolean}
LegacyRename_IsLegacyExe(Path) {
	if !(Path is String) || Path == ""
		return false
	SplitPath(Path, &Name)
	return Name = LEGACY_EXE_NAME
}

; The current executable beside a former one.
; @param {String} LegacyPath - Absolute path of ErgoptiPlus.exe.
; @returns {String} The Ergoptia.exe path in the same folder.
LegacyRename_TargetPath(LegacyPath) {
	SplitPath(LegacyPath, , &Directory)
	return Directory . "\" . Identifiers.App.EXE
}

; The login shortcut name the former releases created.
; @returns {String}
LegacyRename_StartupLinkName() {
	return RegExReplace(LEGACY_EXE_NAME, "i)\.exe$", ".lnk")
}





; ==================================
; ==================================
; ======= 2/ The former copy =======
; ==================================
; ==================================

/**
 * Publishes the running executable under the current name. A newer
 * Ergoptia.exe already there is kept: this copy may be a stale former file.
 * @param {String} Source - The running ErgoptiPlus.exe.
 * @param {String} Target - The Ergoptia.exe beside it.
 * @param {Func} VersionFn - fn(Path) -> file version; raises when unreadable.
 * @returns {String} "published", "same" or "kept".
 */
LegacyRename_PublishCopy(Source, Target, VersionFn := FileGetVersion) {
	if FileExist(Target) {
		if FSSameBytes(Source, Target)
			return "same"
		Own := VersionFn.Call(Source)
		try Existing := VersionFn.Call(Target)
		catch as Err {
			LoggerWarn("Rename", "The version of the existing '{1}' cannot be read ({2}); it is replaced.",
				Target, Err.Message)
			Existing := ""
		}
		if Existing != "" && VerCompare(Existing, Own) > 0
			return "kept"
	}
	Stage := Target . "." . ProcessExist() . ".part"
	if FileExist(Stage) && !FSDelete(Stage)
		throw Error("The stale stage '" . Stage . "' could not be removed")
	if !FSCopyCreateVerified(Source, Stage)
		throw Error("The copy to '" . Stage . "' failed or differs from the running file")
	if !FSAtomicMoveReplace(Stage, Target, &NativeError) {
		FSDelete(Stage)
		throw Error("'" . Stage . "' could not replace '" . Target . "' (Win32 " . NativeError . ")")
	}
	return "published"
}

/**
 * Points the login shortcuts of the former executable at the current one. The
 * shortcut the former releases created is renamed, and its Startup Apps
 * approval follows it, so a startup the user disabled stays disabled; a
 * shortcut the user named keeps its name and its approval.
 * @param {String} Folder - The Startup folder.
 * @param {String} OldExe - The running ErgoptiPlus.exe.
 * @param {String} NewExe - The published Ergoptia.exe.
 * @param {Object} Approval - Read(Name), Write(Name, Value), Delete(Name).
 * @returns {Integer} The number of shortcuts moved.
 */
LegacyRename_MigrateStartupFolder(Folder, OldExe, NewExe, Approval) {
	Expected := _StartupExecutablePath(OldExe)
	SplitPath(NewExe, , &Directory)
	LegacyName := LegacyRename_StartupLinkName()
	Moved := 0
	for Link in FSListDirectoryStrict(Folder) {
		SplitPath(Link, &Name, , &Extension)
		if Extension != "lnk"
			continue
		FileGetShortcut(Link, &Target, , &Arguments)
		if Arguments != "" || !_StartupShortcutTargetMatches(Target, Expected)
			continue
		if Name != LegacyName {
			FileCreateShortcut(NewExe, Link, Directory, "", StartupShortcutDescription())
			if !StartupShortcutOwned(Link, NewExe, "", Directory)
				throw Error("The login shortcut '" . Name . "' was not retargeted")
			LoggerInfo("Rename", "The login shortcut '{1}' now starts '{2}'.", Name, NewExe)
			Moved += 1
			continue
		}
		NewName := StartupLinkName()
		NewLink := Folder . "\" . NewName
		; Read first: an unknown approval state stops the move before any change.
		State := Approval.Read(Name)
		StartupApprovalEnabled(State)
		if !SetStartupShortcut(true, NewLink, NewExe, "", Directory)
			throw Error("The login shortcut '" . NewName . "' was not created")
		if State != "" {
			Approval.Write(NewName, State)
			LoggerInfo("Rename", "The Startup Apps approval of '{1}' moved to '{2}'.", Name, NewName)
		}
		if !FSDelete(Link)
			throw Error("The former login shortcut '" . Name . "' could not be removed")
		if State != ""
			Approval.Delete(Name)
		LoggerInfo("Rename", "The login shortcut '{1}' is now '{2}' and starts '{3}'.", Name, NewName, NewExe)
		Moved += 1
	}
	return Moved
}

/**
 * Points the Send To shortcuts of the bundled apps (apps/ui/menu/apps.ahk) at
 * the current executable, keeping their arguments, folder, text and icon.
 * @param {String} Folder - The Send To folder.
 * @param {String} OldExe - The running ErgoptiPlus.exe.
 * @param {String} NewExe - The published Ergoptia.exe.
 * @returns {Integer} The number of shortcuts retargeted.
 */
LegacyRename_MigrateSendTo(Folder, OldExe, NewExe) {
	if !DirExist(Folder)
		return 0
	Expected := _StartupExecutablePath(OldExe)
	Moved := 0
	for Link in FSListDirectoryStrict(Folder) {
		SplitPath(Link, &Name, , &Extension)
		if Extension != "lnk"
			continue
		FileGetShortcut(Link, &Target, &Directory, &Arguments, &Description, &IconFile, &IconNumber)
		if !_StartupShortcutTargetMatches(Target, Expected)
			continue
		if IconFile != "" && _StartupShortcutTargetMatches(IconFile, Expected)
			IconFile := NewExe
		if IconFile == ""
			FileCreateShortcut(NewExe, Link, Directory, Arguments, Description)
		else
			FileCreateShortcut(NewExe, Link, Directory, Arguments, Description, IconFile, , IconNumber)
		FileGetShortcut(Link, &Written, , &WrittenArguments)
		if !_StartupShortcutTargetMatches(Written, _StartupExecutablePath(NewExe)) || WrittenArguments != Arguments
			throw Error("The Send To shortcut '" . Name . "' was not retargeted")
		LoggerInfo("Rename", "The Send To shortcut '{1}' now starts '{2}'.", Name, NewExe)
		Moved += 1
	}
	return Moved
}

/**
 * The whole move of a copy running under the former name. Raises at the first
 * failed step; the steps already done point at a complete copy of this build.
 * @param {Object} Ports - Exe, Pid, StartupFolder, SendToFolder, Approval,
 *     Version (fn(Path)), Launch (fn(NewExe, Environment Map)), Exit (fn()).
 * @returns {String} The Ergoptia.exe now running.
 */
LegacyRename_Handoff(Ports) {
	OldExe := Ports.Exe
	if !LegacyRename_IsLegacyExe(OldExe)
		throw ValueError("The move to the current name needs the former executable, not '" . OldExe . "'")
	NewExe := LegacyRename_TargetPath(OldExe)
	LoggerInfo("Rename", "This copy runs under the former name '{1}'; moving it to '{2}'.", OldExe, NewExe)
	switch LegacyRename_PublishCopy(OldExe, NewExe, Ports.Version) {
		case "published": LoggerInfo("Rename", "Copied '{1}' to '{2}'.", OldExe, NewExe)
		case "same": LoggerInfo("Rename", "'{1}' already holds this build.", NewExe)
		case "kept": LoggerInfo("Rename", "'{1}' holds a newer build and is kept.", NewExe)
	}
	Moved := LegacyRename_MigrateStartupFolder(Ports.StartupFolder, OldExe, NewExe, Ports.Approval)
	LoggerInfo("Rename", "{1} login shortcut(s) moved to '{2}'.", Moved, NewExe)
	Moved := LegacyRename_MigrateSendTo(Ports.SendToFolder, OldExe, NewExe)
	LoggerInfo("Rename", "{1} Send To shortcut(s) moved to '{2}'.", Moved, NewExe)
	Ports.Launch.Call(NewExe, Map(LEGACY_RENAME_RETIRE_ENV, OldExe, LEGACY_RENAME_PARENT_ENV, String(Ports.Pid)))
	LoggerInfo("Rename", "Started '{1}'; this copy exits so that it can remove '{2}'.", NewExe, OldExe)
	Ports.Exit.Call()
	return NewExe
}

; The Startup Apps approval values of the real Startup folder (REG_BINARY,
; read and written as hex text).
_LegacyRenameApprovalPorts() {
	static Key := "HKCU\Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\StartupFolder"
	return {
		Read: (Self, Name) => _StartupReadApproval(Name),
		Write: (Self, Name, Value) => RegWrite(Value, "REG_BINARY", Key, Name),
		Delete: (Self, Name) => RegDelete(Key, Name)
	}
}

; Starts the successor with the inherited hand-over values, then clears them so
; no later child of this copy inherits them. The reload's successor launch
; starts it: it throws when Windows refuses, so this copy never exits without
; a successor, and the handle it owns is released at once.
_LegacyRenameLaunch(NewExe, Environment) {
	SplitPath(NewExe, , &Directory)
	try {
		for Name, Value in Environment
			EnvSet(Name, Value)
		Successor := ReloadSuccessorLaunch('"' . NewExe . '"', Directory)
		if !ReloadSuccessorClose(Successor)
			LoggerWarn("Rename", "The handle of '{1}' could not be released.", NewExe)
	} finally {
		for Name in Environment
			EnvSet(Name, "")
	}
}

_LegacyRenameExit() {
	LifecycleNoteExitRequester("the move to " . Identifiers.App.EXE)
	ExitApp(0)
}

; The move runs on the idle loop, never while paused or while an update is
; being downloaded: the exit would cut either short.
LegacyRename_HandoffTick(*) {
	global _UpdaterDownloadInProgress
	if A_IsSuspended || (IsSet(_UpdaterDownloadInProgress) && _UpdaterDownloadInProgress) {
		LoggerInfo("Rename", "The move to '{1}' waits: the driver is paused or downloading an update.", Identifiers.App.EXE)
		TimerArmOneShotMs(LegacyRename_HandoffTick, LEGACY_RENAME_HANDOFF_DELAY_MS)
		return
	}
	try {
		LegacyRename_Handoff({
			Exe: A_ScriptFullPath,
			Pid: ProcessExist(),
			StartupFolder: A_Startup,
			SendToFolder: A_AppData . "\Microsoft\Windows\SendTo",
			Approval: _LegacyRenameApprovalPorts(),
			Version: FileGetVersion,
			Launch: _LegacyRenameLaunch,
			Exit: _LegacyRenameExit
		})
	} catch as Err {
		LoggerError("Rename", "The move to '{1}' stopped: {2}. This copy keeps running; its next start tries again.",
			Identifiers.App.EXE, Err.Message)
	}
}





; ==================================
; ==================================
; ======= 3/ The successor =========
; ==================================
; ==================================

/**
 * Validates an inherited retirement request: only the former executable beside
 * this one, started from that folder by the copy it replaces.
 * @param {String} RetirePath - The inherited former path.
 * @param {String} ParentPid - The inherited process id of the former copy.
 * @param {String} ScriptPath - This executable.
 * @returns {String} "" when valid, else why it is refused.
 */
LegacyRename_RetireRefusal(RetirePath, ParentPid, ScriptPath) {
	SplitPath(ScriptPath, &Name, &Directory)
	if !(Name = Identifiers.App.EXE)
		return "this executable is not " . Identifiers.App.EXE
	if !(RetirePath = Directory . "\" . LEGACY_EXE_NAME)
		return "'" . RetirePath . "' is not the former executable beside this one"
	if !RegExMatch(ParentPid, "^[1-9][0-9]{0,9}$")
		return "the former copy's process id '" . ParentPid . "' is malformed"
	return ""
}

/**
 * Takes the retirement request the former copy handed over and waits for that
 * copy to exit, before the single-owner mutex it still holds. Runs before the
 * logger: the outcome is logged once the driver is ready.
 * @param {VarRef} Outcome - Receives what happened, for the log.
 * @returns {String} The former executable to delete, or "".
 */
LegacyRename_TakeInheritedRetire(&Outcome) {
	RetirePath := EnvGet(LEGACY_RENAME_RETIRE_ENV)
	ParentPid := EnvGet(LEGACY_RENAME_PARENT_ENV)
	EnvSet(LEGACY_RENAME_RETIRE_ENV, "")
	EnvSet(LEGACY_RENAME_PARENT_ENV, "")
	Outcome := ""
	if RetirePath == "" && ParentPid == ""
		return ""
	Refusal := LegacyRename_RetireRefusal(RetirePath, ParentPid, A_ScriptFullPath)
	if Refusal != "" {
		Outcome := "refused: " . Refusal
		return ""
	}
	Handle := PLC_OpenProcessHandle(Integer(ParentPid), LEGACY_RENAME_SYNCHRONIZE)
	if !Handle {
		Outcome := "the former copy had already exited"
		return RetirePath
	}
	try Wait := PLC_WaitHandle(Handle, LEGACY_RENAME_PARENT_WAIT_MS)
	finally PLC_CloseNativeHandle(Handle)
	Outcome := Wait == 0 ? "the former copy exited"
		: "the former copy was still running after " . LEGACY_RENAME_PARENT_WAIT_MS . " ms (wait " . Wait . ")"
	return RetirePath
}

/**
 * One attempt at deleting the former executable.
 * @param {String} Path - The validated former executable.
 * @param {Func} DeleteFn - fn(Path) -> Boolean, FSDelete in production.
 * @returns {Boolean} Whether the file is gone.
 */
LegacyRename_RetireOnce(Path, DeleteFn := FSDelete) {
	return DeleteFn.Call(Path) && !FileExist(Path)
}

; Retries the deletion while the former file is still locked.
_LegacyRenameRetirePoll(Path, *) {
	global _LegacyRenameRetireAttempts
	_LegacyRenameRetireAttempts += 1
	if LegacyRename_RetireOnce(Path) {
		LoggerSuccess("Rename", "Removed the former executable '{1}'.", Path)
		return
	}
	if _LegacyRenameRetireAttempts < LEGACY_RENAME_DELETE_ATTEMPTS {
		LoggerWarn("Rename", "The former executable '{1}' is still locked (attempt {2}/{3}).",
			Path, _LegacyRenameRetireAttempts, LEGACY_RENAME_DELETE_ATTEMPTS)
		TimerArmOneShotMs(_LegacyRenameRetirePoll.Bind(Path), LEGACY_RENAME_DELETE_RETRY_MS)
		return
	}
	LoggerError("Rename", "The former executable '{1}' could not be removed after {2} attempts; it can be deleted by hand.",
		Path, LEGACY_RENAME_DELETE_ATTEMPTS)
}

/**
 * Called once the driver is ready: a successor deletes the former file, a copy
 * running under the former name schedules its move.
 * @param {String} RetirePath - From LegacyRename_TakeInheritedRetire.
 * @param {String} Outcome - Its outcome, for the log.
 */
LegacyRename_ArmAfterReady(RetirePath, Outcome) {
	if Outcome != "" {
		if SubStr(Outcome, 1, 8) == "refused:"
			LoggerError("Rename", "The inherited removal of the former executable was {1}.", Outcome)
		else
			LoggerInfo("Rename", "Started by the move from the former name: {1}.", Outcome)
	}
	if RetirePath != ""
		TimerArmOneShotMs(_LegacyRenameRetirePoll.Bind(RetirePath), 1)
	if LegacyRename_IsLegacyExe(A_ScriptFullPath)
		TimerArmOneShotMs(LegacyRename_HandoffTick, LEGACY_RENAME_HANDOFF_DELAY_MS)
}
