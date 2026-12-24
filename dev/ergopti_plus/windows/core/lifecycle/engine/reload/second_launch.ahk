; core/lifecycle/engine/reload/second_launch.ahk

; ==============================================================================
; MODULE: Second Launch Takeover
; DESCRIPTION:
; What a copy of the driver does when another one already owns the single-owner
; mutex: it asks the owner to quit and takes over (MLC-003, a second launch
; restarts the running application on every OS). #SingleInstance Force covers
; only a second launch of the SAME path, because AutoHotkey finds the previous
; instance by its window title, which is that path. A renamed or relocated copy
; found nobody, waited 3 s on the mutex and left without a word.
;
; FEATURES & RATIONALE:
; 1. The owner is named, never searched. Its session.json gives one process id;
;    scanning for a program name could close an App Cloner clone, a bundled app
;    or another script.
; 2. The process id is evidence, not proof: it may be reused, or belong to the
;    user's other Windows session (the mutex is per session, the file per user).
;    SecondLaunch_OwnerRefusal checks what the process is before anything is
;    sent to it, and the caller holds its handle, so the id cannot change hands
;    in between.
; 3. A close request, never a kill. The owner runs its ordinary exit, which
;    flushes its data and may refuse.
; 4. Bounded, and never silent. Every end is a line in bootstrap.log, and a
;    refusal is shown to the user with its reason.
; ==============================================================================

#Requires AutoHotkey v2.0

; WaitForSingleObject's "still owned" answer.
global SECOND_LAUNCH_STILL_OWNED := 0x102





; =================================
; =================================
; ======= 1/ Owner Identity =======
; =================================
; =================================

; The process id a driver control session names. The text is matched whole
; against what DriverControl_SessionText writes: this runs before the JSON
; reader and the shared declaration are available.
; @param Text {Any} The session file, or a non-string when it cannot be read.
; @returns {Integer} The process id, 0 when the text is no session.
SecondLaunch_SessionPid(Text) {
	if !(Text is String) || !RegExMatch(Text,
			'\A\{"schema":1,"driver":"windows","pid":([1-9][0-9]{0,9}),"token":"[0-9a-f]{64}"\}\n?\z', &Parts)
		return 0
	return Integer(Parts[1])
}

; The script or executable a main window's title names. AutoHotkey titles the
; window with the path, followed by its own name and version for a script.
; @param Title {String}
; @returns {String}
SecondLaunch_TitlePath(Title) {
	return RegExReplace(Title, " - AutoHotkey v[0-9.]+(?:-[\w.]+)?$")
}

; Why a process is not taken for the running driver.
; @param Facts {Map} own_session and session (Windows session ids), created and
;     published (UTC FILETIMEs of the process start and of its session file),
;     image (the executable's path), product (its version resource's product
;     name) and title (its AutoHotkey main window's title, "" without one).
; @returns {String} "" when it is the driver, else a fixed reason for the log.
SecondLaunch_OwnerRefusal(Facts) {
	if Facts["session"] != Facts["own_session"]
		return "other_windows_session"
	; A driver publishes its session once started. A process younger than the
	; file inherited the id of a driver that ended without withdrawing it.
	if Facts["created"] <= 0 || Facts["created"] > Facts["published"]
		return "younger_than_its_session"
	if Facts["title"] == ""
		return "no_main_window"
	SplitPath(SecondLaunch_TitlePath(Facts["title"]), &ScriptName)
	SplitPath(Facts["image"], &ImageName)
	; Run from source, the process is the interpreter and its window names the
	; entry script; a detached worker of that entry retitles its window. An
	; executable keeps its product name whatever it is renamed to.
	if RegExMatch(ImageName, "i)^AutoHotkey\w*\.exe$") {
		for EntryScript in SecondLaunchEntryScripts()
			if ScriptName = EntryScript
				return ""
	} else if RegExMatch(ScriptName, "i)\.exe$") {
		for Product in SecondLaunchProductNames()
			if Facts["product"] == Product
				return ""
	}
	return "not_this_application"
}





; ============================
; ============================
; ======= 2/ Takeover ========
; ============================
; ============================

; Waits for the mutex, asking its owner to quit once the owner is identified.
; @param Ports {Map} wait (Ms) -> WaitForSingleObject's result; owner () -> Map
;     with "pid" when identified, or "refusal"; ask (Owner) -> "asked", "denied"
;     or "failed"; close (Owner) releases it; log (Text); now () -> Ms.
; @param BudgetMs {Integer} The whole wait.
; @returns {Map} "wait", the last result, and "reason", what to tell the user
;     when the mutex is still owned, else "".
SecondLaunch_TakeOver(Ports, BudgetMs) {
	Started := Ports["now"].Call(), Asked := Map(), Refusal := ""
	loop {
		Wait := Ports["wait"].Call(RegistryEarlyGet("ui", "second_launch_poll_ms"))
		if Wait != SECOND_LAUNCH_STILL_OWNED {
			if Asked.Count
				Ports["log"].Call("The running copy released the single-owner mutex; this launch takes over.")
			return Map("wait", Wait, "reason", "")
		}
		if Ports["now"].Call() - Started >= BudgetMs {
			; An owner asked to quit is what the user can act on, even when the
			; session it withdrew no longer names it.
			Reason := Asked.Count ? SecondLaunchText.REASON_STILL_RUNNING : SecondLaunchText.REASON_UNIDENTIFIED
			if !Asked.Count
				Ports["log"].Call("The running copy was not identified (" . Refusal . ").")
			return Map("wait", Wait, "reason", Reason)
		}
		Owner := Ports["owner"].Call()
		Refusal := Owner.Get("refusal", "")
		if Refusal != ""
			continue
		try {
			if Asked.Has(Owner["pid"])
				continue
			Asked[Owner["pid"]] := true
			Answer := Ports["ask"].Call(Owner)
		} finally Ports["close"].Call(Owner)
		if Answer == "denied" {
			Ports["log"].Call("The running copy (pid " . Owner["pid"] . ") refused the close request.")
			return Map("wait", Wait, "reason", SecondLaunchText.REASON_DENIED)
		}
		if Answer == "asked"
			Ports["log"].Call("Another copy runs (pid " . Owner["pid"] . "); asked it to quit so this launch restarts the application.")
		else
			; Its window went away since it was identified: it is already leaving.
			Ports["log"].Call("The running copy (pid " . Owner["pid"] . ") could not receive the close request.")
	}
}





; Waits for the mutex of an instance that already accepted its exit: it is asked
; nothing, and needs no identity.
; @param Ports {Map} wait, log and now, as SecondLaunch_TakeOver takes them.
; @param BudgetMs {Integer} The whole wait.
; @returns {Map} "wait", the last result, and "reason", what to tell the user when
;     the mutex is still owned, else "".
SecondLaunch_AwaitExit(Ports, BudgetMs) {
	Started := Ports["now"].Call()
	loop {
		Wait := Ports["wait"].Call(RegistryEarlyGet("ui", "second_launch_poll_ms"))
		if Wait != SECOND_LAUNCH_STILL_OWNED {
			Ports["log"].Call("The running copy released the single-owner mutex; this launch takes over.")
			return Map("wait", Wait, "reason", "")
		}
		if Ports["now"].Call() - Started >= BudgetMs
			return Map("wait", Wait, "reason", SecondLaunchText.REASON_STILL_RUNNING)
	}
}





; =============================
; =============================
; ======= 3/ Log Lines ========
; =============================
; =============================

; The line of a launch that leaves the mutex to its owner. The early privacy
; filter (_LoggerBootstrapMessage) keeps only the texts it knows, so both lines
; are composed here, where a test compares them with it.
; @param Former {Boolean} The mutex of the releases of before the rename.
; @param WaitMs {Integer} How long this launch waited.
; @returns {String}
SecondLaunch_YieldLine(Former, WaitMs) {
	return "Another instance owns the " . (Former ? "former " : "") . "single-owner mutex after " . WaitMs
		. " ms; terminating without registering any hook."
}

; The line of a launch Windows refused the mutex to.
; @param Wait {Integer} WaitForSingleObject's result.
; @param ErrorCode {Integer} The Win32 error.
; @returns {String}
SecondLaunch_LockFailureLine(Wait, ErrorCode) {
	return "Single-owner mutex acquisition failed (wait=" . Format("0x{:08X}", Wait) . ", error=" . ErrorCode
		. "); terminating without registering any hook."
}
