; core/lifecycle/engine/reload/handover.ahk

; ==============================================================================
; MODULE: Reload Hand-Over
; DESCRIPTION:
; Both sides of a prepared reload. The running driver starts its successor beside
; itself and goes on serving the keys; the successor boots up to its hotstrings,
; asks for the keys, takes them the moment they are released, and starts the rest
; once the previous driver has ended.
;
; FEATURES & RATIONALE:
; 1. Off unless script.prepared_reload is true: a reload then replaces the driver as
;    AutoHotkey does.
; 2. The same exit. The successor posts the request AutoHotkey's own /restart sends,
;    so every gate, refusal and retry of the exit stays in charge.
; 3. Every doubt ends in the ordinary reload, and the log says which one: a paused
;    driver and an unsettled save before the launch, a changed file or a previous
;    driver that does not answer after it. The user gets no notice.
; ==============================================================================

#Requires AutoHotkey v2.0

; Kept by the driver that offers its keys: the event it signals when it releases them.
class ReloadHandoverOffered {
	static Event := 0
}

; Kept by the driver that prepares: who runs, and the files it has read.
class ReloadHandoverPrepared {
	static Offer := 0
	static Files := []
}

; The variables a successor inherits: the offer, and why a prepared one gave up.
ReloadHandover_OfferEnv() => "ERGOPTI_RELOAD_OFFER"
ReloadHandover_FallbackEnv() => "ERGOPTI_RELOAD_FALLBACK"

; What the name of a release event starts with; the driver's process id and a tick follow.
ReloadHandover_EventPrefix() => "Local\" . Identifiers.App.NAME . "KeysReleased-"





; ======================================
; ======================================
; ======= 1/ The Previous Driver =======
; ======================================
; ======================================

/**
 * Prepares to hand the keys over, unless this reload must be an ordinary one.
 * @param {Object} Bundle The configuration bundle the reload owns.
 * @param {Boolean} Enabled Whether the setting is on.
 * @param {Boolean} IsPaused Whether the user paused the driver.
 * @param {Func} SettleFn Writes the save that waits; 1 when none is left.
 * @returns {String} What the successor inherits, "" for an ordinary reload.
 */
ReloadHandover_Offer(Bundle, Enabled := Features["script"][ConfigLeaf.PREPARED_RELOAD],
		IsPaused := A_IsSuspended, SettleFn := _ConfigFullSaveSettleTerminal) {
	if !Enabled
		return ""
	if IsPaused
		return _ReloadHandover_Ordinary("the driver is paused")
	; The successor reads the configuration while this instance runs, and this
	; instance writes none from here on: the bundle refuses every other write.
	Settled := SettleFn.Call(Bundle)
	if !((Settled is Integer) && Settled == 1)
		return _ReloadHandover_Ordinary("a configuration save could not be settled")
	if ReloadHandoverOffered.Event
		PLC_CloseNativeHandle(ReloadHandoverOffered.Event)
	ReloadHandoverOffered.Event := 0
	Name := ReloadHandover_EventPrefix() . ProcessExist() . "-" . A_TickCount
	try ReloadHandoverOffered.Event := PLC_CreateNamedManualResetEvent(Name)
	catch as Err
		return _ReloadHandover_Ordinary(Err.Message)
	return ProcessExist() . "|" . A_ScriptHwnd . "|" . Name
}

_ReloadHandover_Ordinary(Reason) {
	LoggerInfo("Lifecycle", "This reload replaces the driver without preparing the next one: {1}.", Reason)
	return ""
}

/**
 * Launches a child that inherits one variable, which no later child does.
 * @param {String} Name The variable.
 * @param {String} Value Its value, "" for none.
 * @param {Func} LaunchFn Starts the child.
 * @returns {Any} What LaunchFn returned.
 */
ReloadHandover_LaunchWith(Name, Value, LaunchFn) {
	EnvSet(Name, Value)
	try return LaunchFn.Call()
	finally EnvSet(Name, "")
}

/**
 * Ends AutoHotkey's hooks, then the native one. The hotkeys that work while suspended keep
 * the first otherwise: this thread is busy with the exit, so each key would wait a second
 * for its answer, and the native hook's thread, which is joined here, behind that key.
 * @param {Func} RemoveFn Test seam: removes AutoHotkey's hooks, and returns whether they
 *     are gone.
 * @param {Func} JoinFn Test seam: ends the native hook's thread.
 * @returns {Boolean} Whether AutoHotkey's hooks are gone.
 */
ReloadHandover_EndHooks(RemoveFn := KeyboardHookGuard_RemoveHooks, JoinFn := () => LLM_NavEventOwner_Stop(false, true)) {
	Removed := RemoveFn.Call()
	JoinFn.Call()
	return Removed
}

/**
 * Releases the keys to the prepared successor: retires every owner of the keyboard
 * and says so. The exit goes on afterwards, and stops them a second time for nothing.
 * @returns {Boolean} Whether a successor was waiting.
 */
ReloadHandover_ReleaseKeys() {
	if !ReloadHandoverOffered.Event
		return false
	; Its guard would install the hook again.
	KeyboardHookGuard_Stop()
	HotstringPrefixWatcherStop()
	HookDispatcher.Stop()
	if !ReloadHandover_EndHooks()
		LoggerWarn("Lifecycle", "The previous driver's keyboard hook could not be removed; the first keys may wait for it.")
	Signaled := PLC_SetEventHandle(ReloadHandoverOffered.Event)
	LoggerInfo("Lifecycle", "Keys released to the prepared driver (signaled={1}).", Signaled ? "true" : "false")
	return Signaled
}





; ===========================
; ===========================
; ======= 2/ The Next =======
; ===========================
; ===========================

/**
 * Takes the offer this process inherited and, with one, holds its own hotkeys: the
 * previous driver still serves them.
 * @returns {Boolean} Whether this boot prepares.
 */
ReloadHandover_TakeInherited() {
	Text := EnvGet(ReloadHandover_OfferEnv())
	if Text == ""
		return false
	EnvSet(ReloadHandover_OfferEnv(), "")
	ReloadHandoverPrepared.Offer := ReloadHandover_Parse(Text)
	if !(ReloadHandoverPrepared.Offer is Map)
		return false
	KeyboardHookGuard_KeepHook()
	BootHotkeyWindowOpen()
	; AutoHotkey armed the static hotkeys before the first statement. A key struck
	; since then waits in the hook for this thread, and the user's key with it.
	loop 3 {
		KeyboardHookGuard_AnswerNow()
		Sleep(-1)
	}
	return true
}

/**
 * Reads an offer.
 * @param {String} Text
 * @returns {Map|Integer} "pid", "hwnd" and "event", 0 for anything else.
 */
ReloadHandover_Parse(Text) {
	if !RegExMatch(Text, "^([1-9]\d{0,9})\|([1-9]\d{0,18})\|(\D+\d+-\d+)$", &Offer)
			|| InStr(Offer[3], ReloadHandover_EventPrefix(), true) != 1
		return 0
	return Map("pid", Integer(Offer[1]), "hwnd", Integer(Offer[2]), "event", Offer[3])
}

/**
 * Keeps the file that names the user's folders, before it is read.
 * @param {String} PathsFile
 */
ReloadHandover_KeepLocator(PathsFile) {
	if !(ReloadHandoverPrepared.Offer is Map)
		return
	Locator := ReloadPreparedFiles()
	Locator.AddFile(PathsFile)
	ReloadHandoverPrepared.Files.Push(Locator)
}

/**
 * Keeps the user's files, before the first of them is read. What cannot be compared
 * later is no preparation: the boot then takes over at once.
 * @param {String} ConfigDir The configuration folder.
 * @param {String} LogsDir The logs folder, which may be inside it.
 */
ReloadHandover_KeepFiles(ConfigDir, LogsDir) {
	if !(ReloadHandoverPrepared.Offer is Map)
		return
	StartedAt := PLC_CurrentProcessIdentity()["created_filetime"]
	; AutoHotkey read these two as it loaded the script.
	Parsed := ReloadPreparedFiles()
	Parsed.AddParsed((A_IsCompiled ? AppFoldersRoot() : A_ScriptDir . "\") . "_generated\personal_shortcuts.ahk", StartedAt)
	Parsed.AddParsed(ConfigDir . "autohotkey\personal_shortcuts.ahk", StartedAt)
	ReloadHandoverPrepared.Files.Push(Parsed)
	Folder := ReloadPreparedFiles()
	Folder.AddFolder(RTrim(ConfigDir, "\"), [KL_MetricsDirFor(ConfigDir), LogsDir])
	if Folder.Refusal != ""
		ReloadTakeOver(Folder.Refusal)
	else
		ReloadHandoverPrepared.Files.Push(Folder)
}

/**
 * Asks the previous driver for its keys and waits for them. Returns once they are
 * free and what this boot read is still true; otherwise starts an ordinary boot in
 * its place and ends.
 * @param {String} Reason Why now, for the log.
 */
ReloadHandover_Ask(Reason) {
	global _ReloadSuccessorStartTick, DRIVER_TAKEOVER_WAIT_MS, PLC_SYNCHRONIZE
	Offer := ReloadHandoverPrepared.Offer
	LoggerInfo("Lifecycle", "The prepared driver asks for the keys: {1}.", Reason)
	Started := A_TickCount
	Process := PLC_OpenProcessHandle(Offer["pid"], PLC_SYNCHRONIZE)
	Released := PLC_OpenNamedEvent(Offer["event"])
	try {
		PLC_AskReloadClose(Offer["hwnd"])
		Answer := ReloadHandover_Await(Map(
			"released", () => PLC_WaitHandle(Released, 0) == PLC_WAIT_OBJECT_0,
			"ended", () => !Process || PLC_WaitHandle(Process, 0) == PLC_WAIT_OBJECT_0,
			"pause", () => PLC_WaitServing(Process ? [Released, Process] : [Released], DRIVER_TAKEOVER_WAIT_MS),
			"now", () => A_TickCount), DRIVER_TAKEOVER_WAIT_MS)
	} finally {
		PLC_CloseNativeHandle(Process)
		PLC_CloseNativeHandle(Released)
	}
	_ReloadSuccessorStartTick := A_TickCount
	Changed := ""
	for Files in ReloadHandoverPrepared.Files {
		if Changed == ""
			Changed := Files.Change()
	}
	if Answer == "" || Changed != "" {
		_ReloadHandover_StartAgain(Changed != "" ? Changed
			: "the previous driver did not release its keys in " . DRIVER_TAKEOVER_WAIT_MS . " ms")
		ExitApp(0)
	}
	LoggerInfo("Lifecycle", "The previous driver {1} after {2} ms.",
		Answer == "released" ? "released its keys" : "ended", A_TickCount - Started)
}

/**
 * Waits for the keys.
 * @param {Map} Ports released () and ended () -> Boolean, pause (), now () -> ms.
 * @param {Integer} BudgetMs
 * @returns {String} "released", "ended", or "" when the time ran out.
 */
ReloadHandover_Await(Ports, BudgetMs) {
	Started := Ports["now"].Call()
	loop {
		if Ports["released"].Call()
			return "released"
		; A process that ended has released everything, whatever it said.
		if Ports["ended"].Call()
			return "ended"
		if Ports["now"].Call() - Started >= BudgetMs
			return ""
		Ports["pause"].Call()
	}
}

; Starts an ordinary boot instead of this one. Nothing opened the log yet, so the
; reason goes with it.
_ReloadHandover_StartAgain(Reason) {
	global _ReloadInheritedLaunchTick
	Command := ReloadSuccessorCommand(A_IsCompiled, A_AhkPath, A_ScriptFullPath, true)
	ReloadHandover_LaunchWith(ReloadHandover_FallbackEnv(), Reason,
		() => ReloadTimingLaunchStamped(() => ReloadSuccessorLaunch(Command, A_InitialWorkingDir),
			_ReloadInheritedLaunchTick))
}

/** Logs why this ordinary boot replaces a prepared one, if it does. */
ReloadHandover_ReportFallback() {
	Reason := EnvGet(ReloadHandover_FallbackEnv())
	if Reason == ""
		return
	EnvSet(ReloadHandover_FallbackEnv(), "")
	LoggerWarn("Lifecycle", "The prepared reload started again as an ordinary one: {1}.", Reason)
}
