; hotstrings/engine/matcher/dispatch.ahk

; ==============================================================================
; MODULE: Hotstring Engine — Dispatch
; DESCRIPTION:
; Expansion dispatch for the custom hotstring engine: owns the full
; backspace+replacement burst, suppression lifecycle, AltGr fixup, Notepad
; clipboard route, case-conform resolution, and deferred KL marker release.
;
; FEATURES & RATIONALE:
; 1. Atomic SendInput burst — backspaces + replacement + end-char injected
;    as one unit so no physical keystroke can splice into the middle.
; 2. Raw-callback path — migrated native AHK Hotstring() registrations (e.g.
;    E-circumflex deadkey) dispatch through _HSE_DispatchRawCallback
;    with their own variable-length send contract.
; 3. Suppression via PrefixWatcherSuppress (refcount) so the InputHook ignores
;    AHK-generated characters during the burst.
;
; Included by hotstrings/engine/matcher/engine_main.ahk.
; ==============================================================================

; HSE_TERMINAL_INPUT_EXES reads the policy while this file loads, so the
; dependency cannot wait for another module to include it.
#Include %A_LineFile%\..\..\expander\insertion_policy.ahk

; Number of milliseconds we wait after the SendEvent burst before
; releasing HSE_Suppressed. Just enough margin for the OS message loop
; to drain the BackSpace/Replacement events through the InputHook so
; they are filtered out instead of polluting the buffer with our own
; replayed characters.
global HSE_SUPPRESS_RELEASE_DELAY_MS := 60

; The InputHook that holds what the user types while an expansion burst is on
; its way (_HSE_SendBurstUnpaced). Not visible, so a text key it collects never
; reaches the window; B0 keeps a Backspace from deleting held text, since a
; Backspace is held as a key of its own. Its input level, set at its first use,
; lets through the burst (level 0) and the held text it types again (the roll
; replay's level). A key a hotkey consumes is not collected (AutoHotkey offers a
; key to its InputHooks only once no hotkey suppressed it, hook.cpp AllowIt): the
; hotkey runs after the burst anyway, its thread waiting for the dispatch's
; Critical section, so nothing a hotkey takes is held and typed a second time.
global HSE_BURST_CAPTURE_OPTIONS := "L1023 B0"
; The non-text keys a capture holds too. An InputHook keeps no record of a
; non-text key's place among the text it collects, so each one ends its capture
; (an end key, suppressed) and records itself with the modifiers held, and the
; next older capture, started before it, holds what comes after. A key struck
; once every stage has ended reaches the window as before.
global HSE_BURST_HELD_NON_TEXT_KEYS := "{BackSpace}{Delete}{Left}{Right}{Up}{Down}{Home}{End}{PgUp}{PgDn}"
; How many non-text keys one burst can hold, one capture each: the burst lasts
; 10 to 15 ms beside another hook, and two such keys in that time is already a
; deliberate roll.
global HSE_BURST_CAPTURE_STAGES := 2
; The captures every burst reuses (_HSE_BurstCaptures), newest first: one is
; started per stage, the newest receiving keys first. Constructing an InputHook
; per burst stalled 75 to 220 ms about three times in 2,000 on the PC, against
; at most 9 ms for restarting one (a restart clears its Input).
global _HSE_BurstInputHook := 0

; Terminal/TUI inputs commonly update their edit state once per render turn.
; A zero-delay run of Backspaces can therefore collapse onto one stale snapshot,
; after which the replacement is appended to the untouched trigger. Keep the
; host list narrow: ordinary GUI controls retain the faster SendInput path.
global HSE_TERMINAL_INPUT_EXES := InsertionPolicyProcesses("terminal")
global _HSE_TerminalOwner := 0
global _HSE_TerminalOwnerSerial := 0
global _HSE_TerminalReplayPending := 0
global _HSE_TerminalReplaying := false
; The literal expansion an immediate Backspace may still undo (HSE_UndoExpansion),
; "" when none: set when a literal expansion commits, taken by the very next key.
global HSE_Undoable := ""
; A test's recorder of the actions action entries schedule (Fields), 0 in
; production, where the action runs on the next timer turn.
global _HSE_EntryActionHook := 0
; The restored characters the undo gives the last-sent ring: as many as the
; catalogue's previous-character gates read (GetLastSentCharacterAt(-4)).
global _HSE_UNDO_LSC_UNITS := 4

; Test seam: () => Boolean, 0 for the desktop's focused field.
global _HSE_SecureFieldProbe := 0

; Whether the focused field takes no expansion (SFD_WithholdsExpansion).
; @returns {Boolean}
HSE_ExpansionWithheld() {
		global _HSE_SecureFieldProbe
		if HasMethod(_HSE_SecureFieldProbe, "Call")
				return _HSE_SecureFieldProbe.Call() ? true : false
		; IsSet-guarded: a headless runner may load the matcher without the detector.
		return IsSet(SFD_WithholdsExpansion) && SFD_WithholdsExpansion()
}

/** Known terminal executables need no cross-process caption to select pacing. */
_HSE_OutputHostNeedsTitle(Exe) {
		global HSE_TERMINAL_INPUT_EXES
		return !HSE_TERMINAL_INPUT_EXES.Has(StrLower(Trim(Exe)))
}

_HSE_IsTerminalInputHost(Exe, Title := "") {
		if !_HSE_OutputHostNeedsTitle(Exe)
				return true
		; Covers an embedded terminal hosting the two known OpenTUI products without
		; slowing every editor field in the parent IDE process.
		NormalizedTitle := StrLower(Title)
		return InStr(NormalizedTitle, "freebuff") > 0
				|| InStr(NormalizedTitle, "codebuff") > 0
}

; Build explicit key tokens because AHK does not apply SetKeyDelay between the
; internal repetitions of compact ``{BackSpace N}`` syntax.
_HSE_BuildTerminalBurst(BSCount, Tail) {
		BSCount := Max(0, Floor(BSCount))
		Burst := ""
		loop BSCount
				Burst .= "{BackSpace}"
		return Burst . Tail
}

_HSE_SetTerminalKeyDelay(DelayMs, DurationMs, DelayFn := 0) {
		if HasMethod(DelayFn, "Call")
				return DelayFn.Call(DelayMs, DurationMs)
		SetKeyDelay(DelayMs, DurationMs)
		return true
}

; Run one expansion output. A Kana-style layout's AltGr modifies every
; character typed while it is down, and a user or a tap-hold may hold it when a
; trigger completes, so there the output goes out with it up: the tap-hold
; owner lifts it (through TextSender's SendInput, which adds no hook-chain
; latency) and afterwards presses a tap-hold's own hold again; a raw
; "{SC138 Up}" ended that hold for good while its owner still counted it down.
; Elsewhere AltGr is LCtrl+RAlt (or RAlt is Alt). A non-blind Send lifts the
; ones the user holds around its output, but keeps the ones the driver pressed
; itself: a tap-hold holding AltGr (CapsLock held as AltGr) turned the
; expansion's Backspaces into Ctrl+Alt+Backspace, or Alt+Backspace where right
; Alt is a plain Alt, so its synthetic hold is lifted there too, masked.
; Every expansion path sends through here.
; @param SendFn {Func} Zero-argument sender; its result is returned.
; @return The sender's result, or false when the lift failed and nothing was sent.
_HSE_SendWithAltGrUp(SendFn) {
		if !(IsSet(_ALTGR_KANA_FIXUP) and _ALTGR_KANA_FIXUP)
				return TapHoldSendWithOwnedKeyUp(KS_AltGrKeyName(), SendFn)
		return TapHoldSendWithKeyUp(KS_AltGrKeyName(), SendFn)
}

; Sends one expansion burst at TEXT_SENDER_SEND_LEVEL with no key delay and no
; press duration. SendInput is atomic only while no other AutoHotkey keyboard
; hook runs; beside one it falls back to SendEvent, which keeps no delay between
; keys but a press duration of 0 whenever the script's key delay is not -1
; (keyboard_mouse.cpp SendKeys), and the driver's global SetKeyDelay(0) is not.
; Each key then yielded between its press and its release: an eight-character
; burst took 80 to 90 ms on the PC, and the next word's letters landed between
; its keys (« asa », Space, « a » typed « AaSAASA », 2026-11-18). Unpaced, it
; took 10 to 15 ms (asa-space-burst-unpaced), and a key struck in those
; milliseconds still landed inside it. So InputHooks hold what the user types
; for the length of the burst, text and non-text keys (a Backspace, an arrow),
; and the held keys are typed after it in the order they were struck
; (burst-holds-struck-keys, burst-holds-non-text-keys).
; @param Burst {String} The Send string of the whole edit.
_HSE_SendBurstUnpaced(Burst) {
		global _AHK_SendBatch
		PreviousKeyDelay := A_KeyDelay
		PreviousKeyDuration := A_KeyDuration
		SetKeyDelay(-1, -1)
		Captures := 0
		try {
				Captures := _HSE_BurstCaptures()
				; A burst sent while another holds the keys leaves them to that one,
				; which types them after both.
				if _HSE_BurstCaptureRunning(Captures)
						Captures := 0
				else
						; The oldest first: the last started receives keys first.
						loop Captures.Length
								Captures[Captures.Length - A_Index + 1].Start()
				return _TextSenderAtSendLevel(_AHK_SendBatch.Bind(Burst))
		} finally {
				try {
						if IsObject(Captures)
								_HSE_ReleaseBurstCaptures(Captures)
				} finally SetKeyDelay(PreviousKeyDelay, PreviousKeyDuration)
		}
}

; Types a browser owner's burst (inline_completion.ahk) the way the atomic
; branch types any other expansion, once the field's selection was read.
; @param Burst {String} The Send string of the whole edit.
; @return {Boolean} true once the burst was sent.
_HSE_SendInlineBurst(Burst) {
		_HSE_SendBurstUnpaced(Burst)
		return true
}

; Whether a burst already holds the keys: one of its captures still runs.
; @param Captures {Array} The burst captures.
; @return {Boolean}
_HSE_BurstCaptureRunning(Captures) {
		for Capture in Captures
				if Capture.InProgress
						return true
		return false
}

; Types what every capture held, newest first, which is the order the keys were
; struck in, and stops each one once it is typed.
; @param Captures {Array} The started burst captures, newest first.
_HSE_ReleaseBurstCaptures(Captures) {
		try {
				for Capture in Captures
						_HSE_ReleaseBurstCapture(Capture)
		} finally {
				; A capture left running by a failed replay would hide every key after it.
				for Capture in Captures
						Capture.Stop()
		}
}

; Types the held text while the capture still holds the keys struck meanwhile,
; until it holds none, and only then stops it: a key struck between the stop
; and the typing would otherwise reach the window before the held ones. The
; non-text key that ended the capture, if one did, comes after its text; the
; next older capture holds what was struck after that key.
; @param Capture {InputHook} The started burst capture.
_HSE_ReleaseBurstCapture(Capture) {
		Typed := 0
		try {
				loop {
						Held := SubStr(Capture.Input, Typed + 1)
						if (Held == "")
								break
						_HSE_TypeHeldText(Held)
						Typed += StrLen(Held)
				}
		} finally Capture.Stop()
		; A key struck in the instant before the stop.
		_HSE_TypeHeldText(SubStr(Capture.Input, Typed + 1))
		if (Capture.EndReason == "EndKey")
				_HSE_TypeHeldKey(Capture.EndKey, Capture.EndMods)
}

; The burst captures, built at their first use from the injectable InputHook.
; @return {Array} HSE_BURST_CAPTURE_STAGES captures, newest first, stopped
;   unless a burst is on its way.
_HSE_BurstCaptures() {
		global _HSE_BurstInputHook, _AHK_InputHookFactory, HSE_BURST_CAPTURE_OPTIONS
		global HSE_BURST_CAPTURE_STAGES, HSE_BURST_HELD_NON_TEXT_KEYS, TAPHOLD_ROLL_REPLAY_SEND_LEVEL
		if IsObject(_HSE_BurstInputHook)
				return _HSE_BurstInputHook
		Captures := []
		loop HSE_BURST_CAPTURE_STAGES {
				Capture := _AHK_InputHookFactory.Call(
						"I" . (TAPHOLD_ROLL_REPLAY_SEND_LEVEL + 1) . " " . HSE_BURST_CAPTURE_OPTIONS)
				Capture.KeyOpt(HSE_BURST_HELD_NON_TEXT_KEYS, "+E +S")
				Captures.Push(Capture)
		}
		_HSE_BurstInputHook := Captures
		return Captures
}

; Types a non-text key a burst capture held, with the modifiers that were down
; when it was struck, at the level _HSE_TypeHeldText types the held text.
; @param KeyName {String} The capture's EndKey.
; @param Mods {String} The capture's EndMods, such as "<^<+".
_HSE_TypeHeldKey(KeyName, Mods) {
		global _AHK_SendEvent, TAPHOLD_ROLL_REPLAY_SEND_LEVEL
		; Send names each modifier once; EndMods names a side, both when both are down.
		Prefix := ""
		for Symbol in ["^", "!", "+", "#"]
				if InStr(Mods, Symbol)
						Prefix .= Symbol
		PreviousLevel := A_SendLevel
		SendLevel(TAPHOLD_ROLL_REPLAY_SEND_LEVEL)
		try
				_AHK_SendEvent.Call(Prefix . "{" . KeyName . "}")
		finally
				SendLevel(PreviousLevel)
}

; Types the text a burst capture held, the way the layout emulation types a
; struck key: a SendEvent the driver's InputHooks observe as typed input, at a
; level above every hotkey's (the roll replay's), since the key that typed it
; reached no hotkey.
; @param Text {String} The held text, "" when nothing was struck.
_HSE_TypeHeldText(Text) {
		global _AHK_SendEvent, TAPHOLD_ROLL_REPLAY_SEND_LEVEL
		if Text == ""
				return
		PreviousLevel := A_SendLevel
		SendLevel(TAPHOLD_ROLL_REPLAY_SEND_LEVEL)
		try
				_AHK_SendEvent.Call("{Text}" . Text)
		finally
				SendLevel(PreviousLevel)
}

; One SendEvent call retains real SetKeyDelay pacing inside the terminal. The
; native keyboard arbiter owns physical edges for the whole call; BlockInput's
; Send mode is deliberately absent because it discards rather than buffers them.
_HSE_SendTerminalPaced(BSCount, Tail, DelayMs, EmitFn := 0,
		DelayFn := 0) {
		return _HSE_SendWithAltGrUp(
				_HSE_SendTerminalPacedBurst.Bind(BSCount, Tail, DelayMs, EmitFn, DelayFn))
}

; Body of _HSE_SendTerminalPaced, run with the Kana AltGr up.
_HSE_SendTerminalPacedBurst(BSCount, Tail, DelayMs, EmitFn, DelayFn) {
		Burst := _HSE_BuildTerminalBurst(BSCount, Tail)
		PreviousKeyDelay := A_KeyDelay
		PreviousKeyDuration := A_KeyDuration
		PreviousSendLevel := A_SendLevel
		try {
				; The prefix watcher accepts input above I1. Pin output below that
				; boundary instead of inheriting the completing hotkey thread's level.
				SendLevel(0)
				_HSE_SetTerminalKeyDelay(Max(1, Floor(DelayMs)), 0, DelayFn)
				if HasMethod(EmitFn, "Call")
						return _SendVerdictSucceeded(EmitFn.Call(Burst))
				SendEvent(Burst)
				return true
		} finally {
				try _HSE_SetTerminalKeyDelay(
						PreviousKeyDelay, PreviousKeyDuration, DelayFn)
				finally SendLevel(PreviousSendLevel)
		}
}

HSE_TerminalTransactionPending() {
	global _HSE_TerminalOwner, _HSE_TerminalReplayPending
	return ((_HSE_TerminalOwner is Map) && _HSE_TerminalOwner["Pending"])
		|| (_HSE_TerminalReplayPending is Map)
}

; Optional authority comes only from an explicitly adopted native producer.
; Ordinary and built-in Specs retain their existing sender behavior.
_HSE_PublicationGuardCurrent(Spec) {
	if !Spec.HasOwnProp("PublicationCurrent")
		return true
	try {
		Receipt := Spec.PublicationCurrent.Call()
		return (Receipt is Integer) && Receipt == 1
	}
	catch
		return false
}

_HSE_PublishGuarded(Spec, SendFn) {
	return _HSE_PublicationGuardCurrent(Spec) ? SendFn.Call() : false
}

_HSE_TerminalOwnerIsCurrent(Owner) {
	global _HSE_TerminalOwner, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration
	global _PrefixInputContextGeneration, _PrefixDeferredGeneration, HSE_Buffer
	if !(_HSE_TerminalOwner is Map) || _HSE_TerminalOwner != Owner || !Owner["Pending"]
		return false
	if A_IsSuspended
		return false
	if Owner.Has("PublicationCurrent") {
		try {
			Receipt := Owner["PublicationCurrent"].Call()
			if !(Receipt is Integer) || Receipt != 1
				return false
		} catch
			return false
	}
	if (HSE_RegistryGeneration != Owner["RegistryGeneration"]
			|| HSE_RuntimeDecisionGeneration != Owner["DecisionGeneration"]
			|| _PrefixInputContextGeneration != Owner["InputGeneration"]
			|| _PrefixDeferredGeneration != Owner["LifecycleGeneration"])
		return false
	Host := OutputHostResolve()
	if !Host["Valid"]
			|| Host["Hwnd"] != Owner["Hwnd"] || Host["Pid"] != Owner["Pid"]
		return false
	Snapshot := Owner["BufferSnapshot"]
	return StrLen(HSE_Buffer) >= StrLen(Snapshot)
		&& SubStr(HSE_Buffer, 1, StrLen(Snapshot)) == Snapshot
}

_HSE_CommitTerminalOwner(Owner, TrailingText) {
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_MAX_BUFFER_LEN
	global HSE_PrivateAncestry
	global _PrefixPrivateResidue
	if HasMethod(Owner.Get("CommitFn", 0), "Call")
		return Owner["CommitFn"].Call(Owner, TrailingText)
	if Owner.Has("RawEffect")
		return _HSE_CommitTerminalRawOwner(Owner, TrailingText)
	DeleteCount := Owner["EraseUnits"] + StrLen(TrailingText)
	; TrailingText was already visible before capture admission.  The paced burst
	; erases and restores it on screen, but the canonical buffers deliberately
	; stop at the replacement.  After native release, the exact characters are
	; fed through _OnPrefixChar again in order, so each one can complete a second
	; hotstring instead of being frozen into the first transaction's result.
	InsertedText := Owner["OnlyText"] ? Owner["PlainInsertedText"] : ""
	ClearAll := !Owner["OnlyText"]
	Effect := {
		IsPrivate: Owner["IsPrivate"],
		ClearAll: ClearAll,
		DeleteFromEnd: DeleteCount,
		InsertedText: InsertedText,
		EndCharEmitted: Owner["EndCharPart"] != "",
		EndCharText: ClearAll ? "" : Owner["EndCharPart"],
		KnownBoundaryAfter: !ClearAll && InsertedText != "" && (Owner.Get("OpensWord", false)
			|| _HSE_CharOpensWord(SubStr(InsertedText, -_TextTailCodeUnits(InsertedText, 1)), _HSE_WordBoundarySet()))
	}
	BufferCritical := Critical("On")
	PreviousBuffer := HSE_Buffer
	PreviousAncestry := HSE_PrivateAncestry
	PreviousBoundary := HSE_StartIsWordBoundary
	try {
		try {
			if ClearAll {
				TypedWord_Leave("gone")
				HSE_Buffer := ""
				HSE_PrivateAncestry := ""
				HSE_StartIsWordBoundary := false
			} else {
				CurrentLength := StrLen(HSE_Buffer)
				HSE_Buffer := CurrentLength >= DeleteCount
					? SubStr(HSE_Buffer, 1, CurrentLength - DeleteCount) : ""
				HSE_Buffer .= InsertedText
				_HSE_TrimBufferToCapacity()
				HSE_PrivateAncestry := Effect.IsPrivate ? HSE_Buffer : ""
				if Owner.Get("OutputIsFinal", false)
					_HSE_ForgetFinalOutput(Effect)
				; Characters typed before the capture are typed again after the
				; expansion and fed afterwards, which would void the record anyway.
				if TrailingText == "" && Owner.Has("Longer")
					HSE_LongerNote(Owner["Longer"].Spec, Owner["Longer"].Covered, PreviousBuffer,
						PreviousBoundary, Effect, Owner["Longer"].Letters)
				if TrailingText == "" && Owner.Get("UndoTriggerUnits", 0)
					_HSE_RememberUndoRecord(Owner["UndoTriggerUnits"], PreviousBuffer,
						PreviousBoundary, Effect, Owner["Hwnd"], Owner.Get("UndoRoute", "terminal"),
						Owner.Has("Longer") ? Owner["Longer"].Letters : "")
			}
			_HSE_MirrorCanonicalEffectToLlm(Effect)
		} catch {
			HSE_Buffer := PreviousBuffer
			HSE_PrivateAncestry := PreviousAncestry
			HSE_StartIsWordBoundary := PreviousBoundary
			throw
		}
	} finally {
		Critical(BufferCritical)
	}
	try {
		if Owner["OnlyText"]
			UpdateLastSentCharacter(SubStr(
				TrailingText != "" ? TrailingText : InsertedText,
		-_TextTailCodeUnits(TrailingText != "" ? TrailingText : InsertedText, 1)))
		else
			_LSCResetFrom([])
	} catch as Err {
		try LoggerError("HSE", "Terminal last-character publication failed: {1}.", Err.Message)
	}
	if IsSet(_PrefixCommitPostFireEffect) {
		try _PrefixCommitPostFireEffect(Effect)
		catch as Err
			try LoggerError("HSE", "Terminal prefix publication failed: {1}.", Err.Message)
	}
	if Owner["IsPrivate"] && IsSet(_PrefixPrivateResidue)
		_PrefixPrivateResidue := true
	if IsSet(_HSE_QueueFireLog) {
		try _HSE_QueueFireLog(Owner["Trigger"], Owner["ReplacementForLog"],
				Owner["HType"], Owner["Category"], Owner["Section"], Owner["IsPrivate"])
		catch as Err
			try LoggerError("HSE", "Terminal fire-log publication failed: {1}.", Err.Message)
	}
	return Effect
}

_HSE_CommitTerminalRawOwner(Owner, TrailingText := "") {
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_MAX_BUFFER_LEN
	global _PrefixPrivateResidue, TypedWordWithheld
	RawEffect := Owner["RawEffect"]
	BufferCritical := Critical("On")
	PreviousBuffer := HSE_Buffer
	PreviousBoundary := HSE_StartIsWordBoundary
	try {
		try {
			BufferLength := StrLen(HSE_Buffer)
			Backspaces := Max(0, Min(
				Owner["EraseUnits"] + StrLen(TrailingText), BufferLength))
			InsertedText := RawEffect.Ins
			HSE_Buffer := (BufferLength >= Backspaces
				? SubStr(HSE_Buffer, 1, BufferLength - Backspaces) : "")
				. InsertedText
			if Owner["IsPrivate"]
				TypedWordWithheld := true
			_HSE_TrimBufferToCapacity()
			Effect := {
				IsPrivate: Owner["IsPrivate"],
				ClearAll: false,
				DeleteFromEnd: Backspaces,
				InsertedText: InsertedText,
				EndCharEmitted: false,
				KnownBoundaryAfter: HSE_Buffer != ""
					&& _HSE_CharOpensWord(SubStr(HSE_Buffer, -_TextTailCodeUnits(HSE_Buffer, 1)), _HSE_WordBoundarySet())
			}
			_HSE_MirrorCanonicalEffectToLlm(Effect)
		} catch {
			HSE_Buffer := PreviousBuffer
			HSE_StartIsWordBoundary := PreviousBoundary
			throw
		}
	} finally Critical(BufferCritical)
	try UpdateLastSentCharacter(SubStr(
		TrailingText != "" ? TrailingText : InsertedText,
		-_TextTailCodeUnits(TrailingText != "" ? TrailingText : InsertedText, 1)))
	catch as Err
		try LoggerError("HSE", "Terminal raw last-character publication failed: {1}.", Err.Message)
	if IsSet(_PrefixCommitPostFireEffect) {
		try _PrefixCommitPostFireEffect(Effect)
		catch as Err
			try LoggerError("HSE", "Terminal raw prefix publication failed: {1}.", Err.Message)
	}
	if Owner["IsPrivate"] && IsSet(_PrefixPrivateResidue)
		_PrefixPrivateResidue := true
	if IsSet(_HSE_QueueFireLog) {
		try _HSE_QueueFireLog(Owner["Trigger"], Owner["ReplacementForLog"],
				Owner["HType"], Owner["Category"], Owner["Section"], Owner["IsPrivate"])
		catch as Err
			try LoggerError("HSE", "Terminal raw fire-log publication failed: {1}.", Err.Message)
	}
	return Effect
}

_HSE_DispatchTerminalRawCallback(Spec, EndChar, OutputHost, SchedulerFn := 0,
		EmitOverride := 0) {
	global _HSE_TerminalOwnerSerial, HSE_Buffer
	global HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration
	global _PrefixInputContextGeneration, _PrefixDeferredGeneration
	global _SendHook
	Prepared := 0
	try Prepared := (Spec.Callback)(EndChar, true)
	catch as Err {
		try LoggerError("HSE", "Terminal raw callback preparation failed: {1}.", Err.Message)
		return false
	}
	if !(IsObject(Prepared) && Prepared.HasOwnProp("Prepared")
			&& Prepared.Prepared && Prepared.HasOwnProp("Ok") && Prepared.Ok
			&& Prepared.HasOwnProp("Bs") && Prepared.HasOwnProp("Ins"))
		return false
	if Prepared.Bs <= 0 && Prepared.Ins == ""
		return false
	if IsSet(PrefixWatcherSuppress)
		PrefixWatcherSuppress(true)
	else
		HSE_Suppress(true)
	SyntheticOwner := KL_MarkSynthetic("hotstring",
		Spec.HasOwnProp("IsPrivate") && Spec.IsPrivate)
	if HasMethod(EmitOverride, "Call")
		EmitFn := EmitOverride
	else if _SendHook {
		Hook := _SendHook
		EmitFn := (Payload) => Hook("SendTerminalResult", Payload, false)
	} else
		EmitFn := 0
	Owner := Map(
		"Id", ++_HSE_TerminalOwnerSerial,
		"Pending", true,
		"Backspaces", Prepared.Bs,
		"EraseUnits", _TextTailCodeUnits(HSE_Buffer, Prepared.Bs),
		"PlainInsertedText", Prepared.Ins,
		"SendPayload", "{Text}" . Prepared.Ins,
		"EndCharPart", "",
		"OnlyText", true,
		"RawEffect", Prepared,
		"DelayMs", TimingsGet("debounce", "terminal_hotstring_key_delay_ms"),
		"EmitFn", EmitFn,
		"DelayFn", 0,
		"BufferSnapshot", HSE_Buffer,
		"Hwnd", OutputHost["Hwnd"],
		"Pid", OutputHost["Pid"],
		"RegistryGeneration", HSE_RegistryGeneration,
		"DecisionGeneration", HSE_RuntimeDecisionGeneration,
		"InputGeneration", _PrefixInputContextGeneration,
		"LifecycleGeneration", _PrefixDeferredGeneration,
		"Trigger", Spec.HasOwnProp("Trigger") ? Spec.Trigger : "",
		"ReplacementForLog", Prepared.Ins,
		"HType", IsSet(_ResolveFireHType) ? _ResolveFireHType(Spec) : "star",
		"Category", _ResolveFireCategory(Spec),
		"Section", Spec.HasOwnProp("Section") ? Spec.Section : "",
		"IsPrivate", Spec.HasOwnProp("IsPrivate") && Spec.IsPrivate,
		"SyntheticOwner", SyntheticOwner,
		"Port", 0)
	try {
		Result := _HSE_BeginOwnedTerminalTransaction(Owner, SchedulerFn)
		if Result is Map {
			return Result["Pending"] ? Result : Result["FinalSucceeded"]
		}
		return false
	} catch as Err {
		try LoggerError("HSE", "Terminal raw callback scheduling failed: {1}.", Err.Message)
		return false
	}
}

_HSE_ReleaseTerminalCapture(Owner, Committed) {
	global _HSE_TerminalReplayPending, _HSE_TerminalReplaying
	; Only the paced burst erases and re-types the characters that were visible
	; before capture; the native Notepad edit leaves them in place, already fed.
	ReplayTrailing := Committed && !Owner.Get("NativeLiteral", false)
	Replay := Map("Token", Owner["Id"], "Committed", Committed,
		"Port", Owner.Get("Port", 0),
		"TrailingText", ReplayTrailing ? Owner.Get("TrailingText", "") : "",
		"UserCodeOwned", Owner.Get("UserCodeOwned", false),
		"TrailingChars", ReplayTrailing ? Owner.Get("TrailingChars", []) : [],
		"ObservedChars", [],
		"ReplayVisibleFn", Owner.Get("ReplayVisibleFn", 0))
	_HSE_TerminalReplayPending := Replay
	_HSE_TerminalReplaying := true
	Released := false
	PreviousCritical := Critical("On")
	try {
		Released := LLM_NavEventOwner_ReleaseTerminalCapture(
			Replay["Token"], Replay["Committed"], Replay["Port"])
		if Released && _HSE_TerminalReplayPending == Replay {
			_HSE_TerminalReplayPending := 0
			_HSE_ReplayVisibleTerminalChars(
				_HSE_TerminalReplayChars(Replay), Replay["ReplayVisibleFn"])
		}
	}
	finally {
		_HSE_TerminalReplaying := false
		Critical(PreviousCritical)
	}
	return Released
}

_HSE_RetryTerminalReplay() {
	global _HSE_TerminalReplayPending, _HSE_TerminalReplaying
	if !(_HSE_TerminalReplayPending is Map) || _HSE_TerminalReplaying
		return true
	Replay := _HSE_TerminalReplayPending
	_HSE_TerminalReplaying := true
	Released := false
	PreviousCritical := Critical("On")
	try {
		Released := LLM_NavEventOwner_ReleaseTerminalCapture(
			Replay["Token"], Replay["Committed"], Replay["Port"])
		if Released && _HSE_TerminalReplayPending == Replay {
			_HSE_TerminalReplayPending := 0
			_HSE_ReplayVisibleTerminalChars(
				_HSE_TerminalReplayChars(Replay), Replay["ReplayVisibleFn"])
		}
	}
	finally {
		_HSE_TerminalReplaying := false
		Critical(PreviousCritical)
	}
	return Released
}

_HSE_RetainTerminalReplayChar(Char) {
	global _HSE_TerminalReplayPending
	if !(_HSE_TerminalReplayPending is Map)
		return false
	_HSE_TerminalReplayPending["ObservedChars"].Push(Char)
	return true
}

_HSE_TerminalReplayChars(Replay) {
	Chars := []
	for Char in Replay["TrailingChars"]
		Chars.Push(Char)
	for Char in Replay["ObservedChars"]
		Chars.Push(Char)
	return Chars
}

_HSE_ReplayVisibleTerminalChars(Chars, ReplayFn := 0) {
	if !(Chars is Array) || Chars.Length == 0
		return true
	for Char in Chars {
		if HasMethod(ReplayFn, "Call")
			ReplayFn.Call(Char)
		else
			_OnPrefixChar(0, Char)
	}
	return true
}

_HSE_ClearTerminalOutputOwnership(Owner) {
	try {
		if IsSet(PrefixWatcherSuppress)
			PrefixWatcherSuppress(false)
		else
			HSE_Suppress(false)
	} catch as Err {
		try LoggerError("HSE", "Terminal prefix ownership release failed: {1}.", Err.Message)
	}
	try KL_ClearSynthetic(Owner.Get("SyntheticOwner", 0))
	catch as Err {
		try LoggerError("HSE", "Terminal synthetic ownership release failed: {1}.", Err.Message)
	}
	return true
}

_HSE_FinishTerminalOwner(Owner, OutputSucceeded, TrailingText := "") {
	global _HSE_TerminalOwner
	Committed := false
	try {
		if OutputSucceeded {
			_HSE_CommitTerminalOwner(Owner, TrailingText)
			Committed := true
		}
	} catch as Err {
		try LoggerError("HSE", "Terminal canonical commit failed: {1}.", Err.Message)
	} finally {
		Owner["Pending"] := false
		Owner["FinalSucceeded"] := Committed
		if !Committed && Owner.Get("UndoRestore", false)
			try LoggerError("HSE", "Undo: restoring the trigger in the terminal failed; the context is reset.")
		if (_HSE_TerminalOwner == Owner)
			_HSE_TerminalOwner := 0
		_HSE_ClearTerminalOutputOwnership(Owner)
		_HSE_ReleaseTerminalCapture(Owner, Committed)
	}
	return Committed
}

_HSE_EmitOwnedTerminalBurst(Owner, Payload) {
	PreviousCritical := Critical("On")
	try {
		if !_HSE_TerminalOwnerIsCurrent(Owner)
			return false
		if HasMethod(Owner["EmitFn"], "Call")
			return _SendVerdictSucceeded(Owner["EmitFn"].Call(Payload))
		SendEvent(Payload)
		return true
	} finally Critical(PreviousCritical)
}

_HSE_RunOwnedTerminalTransaction(Owner) {
	global HSE_Buffer
	RunnerCritical := Critical("On")
	try {
		if Owner.Get("RunnerClaimed", false)
			return Owner.Get("FinalSucceeded", false)
		Owner["RunnerClaimed"] := true
	} finally Critical(RunnerCritical)
	OutputSucceeded := false
	TrailingText := ""
	try {
		if _HSE_TerminalOwnerIsCurrent(Owner) {
			TrailingText := SubStr(
				HSE_Buffer, StrLen(Owner["BufferSnapshot"]) + 1)
			if TrailingText != Owner.Get("TrailingText", "")
				return _HSE_FinishTerminalOwner(Owner, false)
			Owner["TrailingText"] := TrailingText
			Tail := Owner["OnlyText"]
				? "{Text}" . Owner["PlainInsertedText"] . TrailingText
				: Owner["SendPayload"]
					. (TrailingText != "" ? "{Text}" . TrailingText : "")
			OutputSucceeded := Owner.Has("InsertionSteps")
				? _HSE_SendWithAltGrUp(HSE_InsertionPlay.Bind(Owner,
					Owner["Backspaces"] + _TextCodepointLength(TrailingText), TrailingText))
				: _HSE_SendTerminalPaced(
				Owner["Backspaces"] + _TextCodepointLength(TrailingText),
				Tail, Owner["DelayMs"],
				Owner.Has("PublicationCurrent") ? _HSE_EmitOwnedTerminalBurst.Bind(Owner) : Owner["EmitFn"],
				Owner["DelayFn"])
			if !OutputSucceeded
				try LoggerError("HSE", "Terminal expansion sender refused an event.")
		}
	} catch as Err {
		try LoggerError("HSE", "Terminal expansion transaction failed: {1}.", Err.Message)
	}
	return _HSE_FinishTerminalOwner(Owner, OutputSucceeded, TrailingText)
}

_HSE_DefaultTerminalScheduler(Runner, DelayMs) {
	SetTimer(Runner, -Max(1, Floor(DelayMs)))
	return true
}

_HSE_BeginOwnedTerminalTransaction(Owner, SchedulerFn := 0) {
	global _HSE_TerminalOwner
	if HSE_TerminalTransactionPending() {
		_HSE_ClearTerminalOutputOwnership(Owner)
		return false
	}
	Owner["Pending"] := true
	Owner["FinalSucceeded"] := false
	Owner["CaptureAdmitted"] := false
	Owner["TrailingText"] := ""
	Owner["TrailingChars"] := []
	Owner["RunnerClaimed"] := false
	_HSE_TerminalOwner := Owner
	if !LLM_NavEventOwner_BeginTerminalCapture(Owner["Id"], Owner.Get("Port", 0)) {
		PreviousCritical := Critical("On")
		try {
			Owner["Pending"] := false
			; Admission callbacks may publish a successor before refusing this owner.
			if _HSE_TerminalOwner == Owner
				_HSE_TerminalOwner := 0
		} finally Critical(PreviousCritical)
		_HSE_ClearTerminalOutputOwnership(Owner)
		return false
	}
	Owner["CaptureAdmitted"] := true
	Runner := _HSE_RunOwnedTerminalTransaction.Bind(Owner)
	if !HasMethod(SchedulerFn, "Call")
		SchedulerFn := _HSE_DefaultTerminalScheduler
	try Scheduled := _SendVerdictSucceeded(
		SchedulerFn.Call(Runner, Owner["DelayMs"]))
	catch as Err {
		if !Owner["Pending"]
			return Owner
		_HSE_RejectTerminalOwner(Owner)
		throw Err
	}
	if !Scheduled {
		if !Owner["Pending"]
			return Owner
		_HSE_RejectTerminalOwner(Owner)
		return false
	}
	return Owner
}

/** Captures local dispatch authority before preflight or host-resolution callouts. */
_HSE_CaptureNotepadDispatchState() {
	global HSE_Buffer, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration
	global _PrefixInputContextGeneration, _PrefixDeferredGeneration, _PrefixContentGeneration
	PreviousCritical := Critical("On")
	try {
		if !IsSet(HSE_Buffer) || !IsSet(HSE_RegistryGeneration)
				|| !IsSet(HSE_RuntimeDecisionGeneration) || !IsSet(_PrefixInputContextGeneration)
				|| !IsSet(_PrefixDeferredGeneration) || !IsSet(_PrefixContentGeneration)
			return 0
		return Map("Buffer", HSE_Buffer, "RegistryGeneration", HSE_RegistryGeneration,
			"DecisionGeneration", HSE_RuntimeDecisionGeneration,
			"InputGeneration", _PrefixInputContextGeneration,
			"LifecycleGeneration", _PrefixDeferredGeneration,
			"ContentGeneration", _PrefixContentGeneration)
	} finally Critical(PreviousCritical)
}

/** Freezes the literal Notepad edit while dispatch still owns its typed suffix. */
_HSE_NewNotepadOwner(Spec, Replacement, EndCharPart, EraseUnits, Backspaces,
		OutputHost, SyntheticOwner, DispatchState) {
	global _HSE_TerminalOwnerSerial
	if !(DispatchState is Map)
		throw Error("The Notepad request requires initialized prefix ownership.")
	Snapshot := DispatchState["Buffer"]
	if !(EraseUnits is Integer) || EraseUnits < 0 || EraseUnits > StrLen(Snapshot)
		throw ValueError("The Notepad erasure must fit the captured hotstring buffer.")
	Owner := Map(
		"Id", ++_HSE_TerminalOwnerSerial, "Pending", true, "NativeLiteral", true,
		"FinalSucceeded", false, "Committed", false, "CompletionClaimed", false,
		"OutputOwnershipReleased", false, "EraseUnits", EraseUnits,
		"Backspaces", Backspaces, "BufferSnapshot", Snapshot,
		"DeletedText", EraseUnits ? SubStr(Snapshot, StrLen(Snapshot) - EraseUnits + 1) : "",
		"PlainInsertedText", Replacement . EndCharPart, "EndCharPart", EndCharPart,
		"FinalizerClaimed", false, "CaptureAdmitted", false,
		"OnlyText", true, "TrailingText", "", "TrailingChars", [],
		"Hwnd", OutputHost["Hwnd"], "Pid", OutputHost["Pid"],
		"RegistryGeneration", DispatchState["RegistryGeneration"],
		"DecisionGeneration", DispatchState["DecisionGeneration"],
		"InputGeneration", DispatchState["InputGeneration"],
		"ContentGeneration", DispatchState["ContentGeneration"],
		"LifecycleGeneration", DispatchState["LifecycleGeneration"],
		"Trigger", Spec.Trigger, "ReplacementForLog", Replacement,
		"HType", IsSet(_ResolveFireHType) ? _ResolveFireHType(Spec) : "star",
		"Category", _ResolveFireCategory(Spec),
		"Section", Spec.HasOwnProp("Section") ? Spec.Section : "",
		"IsPrivate", Spec.HasOwnProp("IsPrivate") && Spec.IsPrivate,
		"SyntheticOwner", SyntheticOwner)
	if Spec.HasOwnProp("PublicationCurrent")
		Owner["PublicationCurrent"] := Spec.PublicationCurrent
	if Spec.HasOwnProp("UserCodeGeneration")
		Owner["UserCodeOwned"] := true
	return Owner
}

/** Admission preserves the original suffix; a later visible character revokes it. */
_HSE_NotepadOwnerIsCurrent(Owner) {
	global HSE_Buffer, _PrefixContentGeneration
	return _HSE_TerminalOwnerIsCurrent(Owner)
		&& HSE_Buffer == Owner["BufferSnapshot"]
		&& _PrefixContentGeneration == Owner["ContentGeneration"]
}

/** The initiating callback already fed HSE and LLM; preview waits for completion. */
_HSE_RetainNotepadPrefixChar(Owner, Char) {
	if !(Owner is Map) || !Owner.Get("NativeLiteral", false)
		return false
	if Owner["Pending"]
		Owner["PendingPrefixChar"] := Char
	return true
}

/** TextSender calls this after its native output verdict, before completion. */
_HSE_CommitNotepadOwner(Owner) {
	global _HSE_TerminalOwner, HSE_Buffer, HSE_StartIsWordBoundary
	global HSE_PrivateAncestry
	global HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration
	global _PrefixInputContextGeneration, _PrefixDeferredGeneration, _PrefixPrivateResidue
	global _PrefixContentGeneration
	if !A_IsCritical
		throw Error("The Notepad canonical commit requires a Critical transaction.")
	if Owner.Has("PublicationCurrent") {
		try PublicationReceipt := Owner["PublicationCurrent"].Call()
		catch
			throw Error("The Notepad canonical commit lost its publication authority.")
		if !(PublicationReceipt is Integer) || PublicationReceipt != 1
			throw Error("The Notepad canonical commit lost its publication authority.")
	}
	if _HSE_TerminalOwner != Owner || !Owner["Pending"] || Owner["CompletionClaimed"]
		throw Error("The Notepad canonical commit has no current owner.")
	if Owner["Committed"]
		return 0
	if A_IsSuspended || HSE_Buffer != Owner["BufferSnapshot"]
			|| HSE_RegistryGeneration != Owner["RegistryGeneration"]
			|| HSE_RuntimeDecisionGeneration != Owner["DecisionGeneration"]
			|| _PrefixInputContextGeneration != Owner["InputGeneration"]
			|| _PrefixContentGeneration != Owner["ContentGeneration"]
			|| _PrefixDeferredGeneration != Owner["LifecycleGeneration"]
		throw Error("The Notepad canonical commit lost its original input context.")
	InsertedText := Owner["PlainInsertedText"]
	Effect := { IsPrivate: Owner["IsPrivate"], ClearAll: false, DeleteFromEnd: Owner["EraseUnits"],
		InsertedText: InsertedText, EndCharEmitted: Owner["EndCharPart"] != "",
		EndCharText: Owner["EndCharPart"],
		KnownBoundaryAfter: InsertedText != "" && (Owner.Get("OpensWord", false)
			|| _HSE_CharOpensWord(SubStr(InsertedText, -_TextTailCodeUnits(InsertedText, 1)), _HSE_WordBoundarySet())) }
	PreviousBuffer := HSE_Buffer
	PreviousAncestry := HSE_PrivateAncestry
	PreviousBoundary := HSE_StartIsWordBoundary
	try {
		HSE_Buffer := SubStr(HSE_Buffer, 1, StrLen(HSE_Buffer) - Owner["EraseUnits"]) . InsertedText
		_HSE_TrimBufferToCapacity()
		HSE_PrivateAncestry := Effect.IsPrivate ? HSE_Buffer : ""
		if Owner.Get("OutputIsFinal", false)
			_HSE_ForgetFinalOutput(Effect)
		_HSE_MirrorCanonicalEffectToLlm(Effect)
		UpdateLastSentCharacter(SubStr(InsertedText, -_TextTailCodeUnits(InsertedText, 1)))
	} catch {
		HSE_Buffer := PreviousBuffer
		HSE_PrivateAncestry := PreviousAncestry
		HSE_StartIsWordBoundary := PreviousBoundary
		throw
	}
	if Owner["IsPrivate"]
		_PrefixPrivateResidue := true
	if Owner.Has("Longer")
		HSE_LongerNote(Owner["Longer"].Spec, Owner["Longer"].Covered, PreviousBuffer, PreviousBoundary,
			Effect, Owner["Longer"].Letters)
	if Owner.Get("UndoTriggerUnits", 0)
		_HSE_RememberUndoRecord(Owner["UndoTriggerUnits"], PreviousBuffer, PreviousBoundary, Effect,
			Owner["Hwnd"], "notepad", Owner.Has("Longer") ? Owner["Longer"].Letters : "")
	Owner["Effect"] := Effect
	Owner["CommitBuffer"] := HSE_Buffer
	Owner["CommitContextGeneration"] := _PrefixInputContextGeneration
	Owner["CommitContentGeneration"] := _PrefixContentGeneration
	Owner["Committed"] := true
	return _HSE_FinishNotepadCommit.Bind(Owner)
}

/** Presentation and metrics run after the RAM transaction, once per output. */
_HSE_FinishNotepadCommit(Owner) {
	global HSE_Buffer, _PrefixInputContextGeneration, _PrefixContentGeneration
	if Owner["FinalizerClaimed"]
		return
	Owner["FinalizerClaimed"] := true
	if HSE_Buffer == Owner["CommitBuffer"]
			&& _PrefixInputContextGeneration == Owner["CommitContextGeneration"]
			&& _PrefixContentGeneration == Owner["CommitContentGeneration"]
		_PrefixCommitPostFireEffect(Owner["Effect"])
	_HSE_QueueFireLog(Owner["Trigger"], Owner["ReplacementForLog"],
		Owner["HType"], Owner["Category"], Owner["Section"], Owner["IsPrivate"])
}

/** An unverified edit invalidates mirrors; it never retries or reports a fire. */
_HSE_RecoverNotepadOwner(Owner, CommitError := "") {
	if !A_IsCritical
		throw Error("The Notepad mirror recovery requires a Critical transaction.")
	Owner["Committed"] := false
	Owner["Recovered"] := true
	_LLM_Bridge_ApplyBufferEdit()
	Commit := _PrefixCommitInputContext(0, false)
	_LSCResetFrom([])
	return _PrefixFinishInputContext.Bind(Commit)
}

/** Claims completion once; native worker memory remains backend-owned. */
_HSE_CompleteNotepadOwner(Owner, Ok := true, ErrorMessage := "") {
	global _HSE_TerminalOwner, HSE_Buffer, _PrefixContentGeneration
	global HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration
	global _PrefixInputContextGeneration, _PrefixDeferredGeneration
	AppendTrigger := false
	Yielded := false
	PreviousCritical := Critical("On")
	try {
		if Owner["CompletionClaimed"]
			return Owner["FinalSucceeded"]
		Owner["CompletionClaimed"] := true
		Owner["Pending"] := false
		Owner["FinalSucceeded"] := (Ok is Integer) && Ok == true && Owner["Committed"]
		Unchanged := !Owner["Committed"] && !Owner.Get("Recovered", false)
			&& HSE_RegistryGeneration == Owner["RegistryGeneration"]
			&& HSE_RuntimeDecisionGeneration == Owner["DecisionGeneration"]
			&& _PrefixInputContextGeneration == Owner["InputGeneration"]
			&& _PrefixDeferredGeneration == Owner["LifecycleGeneration"]
		; A key that passed the native hook just before capture admission is
		; already on screen and fed after the trigger. The worker never edits
		; around it, so a refusal leaves the document and HSE in agreement: the
		; expansion yielded to typing, it did not fail.
		Yielded := Unchanged && Owner["TrailingText"] != ""
			&& HSE_Buffer == Owner["BufferSnapshot"] . Owner["TrailingText"]
		AppendTrigger := Unchanged && Owner.Has("PendingPrefixChar")
			&& (Yielded || (HSE_Buffer == Owner["BufferSnapshot"]
				&& _PrefixContentGeneration == Owner["ContentGeneration"]))
		if AppendTrigger
			Owner["RefusalContentGeneration"] := _PrefixSetBuffer(_PrefixWordTail(HSE_Buffer))
		if _HSE_TerminalOwner == Owner
			_HSE_TerminalOwner := 0
	} finally Critical(PreviousCritical)
	try {
		if AppendTrigger && _PrefixContentGeneration == Owner["RefusalContentGeneration"]
			_PrefixScheduleRender()
		if Owner.Get("UndoRestore", false) {
			if !Owner["FinalSucceeded"]
				LoggerError("HSE", "Undo: restoring the trigger in Notepad failed ({1}); the context is reset.",
					ErrorMessage != "" ? ErrorMessage : "not committed")
		} else if Yielded
			LoggerWarn("HSE", "Notepad expansion yielded to {1} character(s) typed before its keyboard capture: {2}.",
				_TextCodepointLength(Owner["TrailingText"]), ErrorMessage)
		else if !Owner["FinalSucceeded"]
			LoggerError("HSE", "Notepad expansion did not complete its canonical commit: {1}.", ErrorMessage)
		else if ErrorMessage != ""
			LoggerWarn("HSE", "Notepad expansion completed with a non-retryable warning: {1}.", ErrorMessage)
	} finally {
		if !Owner["OutputOwnershipReleased"] {
			Owner["OutputOwnershipReleased"] := true
			_HSE_ClearTerminalOutputOwnership(Owner)
			; Keys held during the edit replay only now, after its canonical commit
			; or refusal, so they land after the expansion and never revoke it.
			if Owner["CaptureAdmitted"]
				_HSE_ReleaseTerminalCapture(Owner, Owner["FinalSucceeded"])
		}
	}
	return Owner["FinalSucceeded"]
}

/** Publishes before calling the sender so inline completion sees the same owner. */
_HSE_BeginOwnedNotepadTransaction(Owner, SendFn := unset) {
	global _HSE_TerminalOwner
	if !IsSet(SendFn)
		SendFn := TextSend
	if !HasMethod(SendFn, "Call") {
		_HSE_CompleteNotepadOwner(Owner, false, "the native text sender is not callable")
		throw TypeError("The native text sender must be callable.")
	}
	PreviousCritical := Critical("On")
	try {
		Occupied := HSE_TerminalTransactionPending()
		if !Occupied
			_HSE_TerminalOwner := Owner
	} finally Critical(PreviousCritical)
	if Occupied {
		_HSE_CompleteNotepadOwner(Owner, false, "another hotstring output owns completion")
		return false
	}
	; The worker edits a few polls after this keystroke. A key typed meanwhile
	; would revoke its admission or land inside the edit, so the native hook holds
	; physical input from here until completion, exactly as for a terminal.
	if !LLM_NavEventOwner_BeginTerminalCapture(Owner["Id"], Owner.Get("Port", 0)) {
		PreviousCritical := Critical("On")
		try {
			Owner["Pending"] := false
			Owner["CompletionClaimed"] := true
			if _HSE_TerminalOwner == Owner
				_HSE_TerminalOwner := 0
		} finally Critical(PreviousCritical)
		Owner["OutputOwnershipReleased"] := true
		_HSE_ClearTerminalOutputOwnership(Owner)
		LoggerWarn("HSE", "Notepad expansion declined: the keyboard capture that orders later keys after it was refused.")
		return false
	}
	Owner["CaptureAdmitted"] := true
	Opts := Map("mode", "native", "erase_before", Owner["Backspaces"],
		"deleted_text", Owner["DeletedText"],
		"admission", _HSE_NotepadOwnerIsCurrent.Bind(Owner),
		"atomic_commit", Owner.Has("CommitFn") ? Owner["CommitFn"] : _HSE_CommitNotepadOwner.Bind(Owner),
		"commit_failure", _HSE_RecoverNotepadOwner.Bind(Owner))
	try SendFn.Call(Owner["PlainInsertedText"], Opts,
		_HSE_CompleteNotepadOwner.Bind(Owner))
	catch as Err {
		if Owner["Pending"]
			_HSE_CompleteNotepadOwner(Owner, false, Err.Message)
		throw Err
	}
	return Owner["Pending"] || Owner["FinalSucceeded"] ? Owner : false
}

_HSE_RejectTerminalOwner(Owner) {
	global _HSE_TerminalOwner
	if !(Owner is Map)
		return false
	Owner["Pending"] := false
	if _HSE_TerminalOwner == Owner
		_HSE_TerminalOwner := 0
	_HSE_ClearTerminalOutputOwnership(Owner)
	return _HSE_ReleaseTerminalCapture(Owner, false)
}




; ===============================================
; ===============================================
; ======= 1/ Dispatch ===========================
; ===============================================
; ===============================================

; Fire the expansion attached to a matched Spec. Owns the entire
; replacement burst end-to-end:
;   1. Optional time-activation gate.
;   2. Suppression on, AltGr Kana fixup if needed.
;   3. BackSpace ``Spec.Length + (EndChar != "" ? 1 : 0)`` characters off
;      the screen — when an end character is involved, the OS already
;      typed it through the InputHook so we have to delete it too.
;   4. SendEvent / SendInput / SendInstant the replacement and the end
;      character, mirroring the three branches of the original
;      _HotstringDispatch (Notepad clipboard route, FinalResult, default).
;   5. HSE_ApplyExpansion to mirror the new screen state into the buffer.
;   6. Deferred Suppress(false) so in-flight events stay filtered.
;
; Specs without dispatch metadata (Replacement undefined — the unit-test
; path) fall through to invoking Spec.Callback for backwards
; compatibility with the test-only registrations.
; Mirror one already-resolved screen edit into the longer LLM context. The
; caller owns the Critical span which also commits the matching HSE edit, so a
; physical character can never reach only one buffer. Both normal replacements
; and raw callbacks route here; neither is allowed to re-derive the edit.
_HSE_MirrorCanonicalEffectToLlm(Effect) {
		if !A_IsCritical
				throw Error("_HSE_MirrorCanonicalEffectToLlm requires a Critical buffer transaction.")
		if !(IsObject(Effect) and Effect.HasOwnProp("DeleteFromEnd")
				and Effect.HasOwnProp("InsertedText") and Effect.HasOwnProp("IsPrivate")
				and Effect.IsPrivate is Integer and (Effect.IsPrivate == true or Effect.IsPrivate == false))
				throw Error("Canonical hotstring effect requires DeleteFromEnd, InsertedText and Boolean IsPrivate.")
		; Every canonical hotstring edit passes here with its exact inserted text,
		; which the auto-off InputHook never sees (SendLevel 0, SendInput, paste):
		; a checked delimiter in an expansion ends CapsWord as if typed.
		if IsSet(CapsWordAutoOffObserveOutput)
				CapsWordAutoOffObserveOutput(Effect.InsertedText)
		; The screen/matcher keeps the committed replacement. AI contexts restart
		; after private output, so no later prompt can inherit that expansion.
		ClearContext := Effect.IsPrivate or (Effect.HasOwnProp("ClearAll") and Effect.ClearAll)
		if (IsSet(_LLM_Bridge_Active) and _LLM_Bridge_Active
				and IsSet(_LLM_Bridge_ApplyBufferEdit)) {
				if ClearContext
						_LLM_Bridge_ApplyBufferEdit()
				else
						_LLM_Bridge_ApplyBufferEdit(Effect.DeleteFromEnd, Effect.InsertedText)
				; Hotstrings win over live mode: it asks again on the expanded text
				if IsSet(LLM_Bridge_ReissueLiveAfterExpansion)
						LLM_Bridge_ReissueLiveAfterExpansion()
		} else if IsSet(LLM_Bridge_MirrorAgentEdit) {
				; Predictions are off: only the AI agent's own context follows it
				LLM_Bridge_MirrorAgentEdit(Effect.DeleteFromEnd, Effect.InsertedText,
						ClearContext)
		}
}

/** Resolves a declared prepare-only raw callback before scheduling native output. */
_HSE_DispatchNotepadRawCallback(Spec, EndChar, OutputHost, DispatchState,
		SendFn := unset) {
	if !Spec.HasOwnProp("SupportsPreparation")
			|| !(Spec.SupportsPreparation is Integer) || Spec.SupportsPreparation != true
		return false
	if !(DispatchState is Map) || !Spec.HasOwnProp("Callback")
			|| !HasMethod(Spec.Callback, "Call")
		return false
	try Prepared := (Spec.Callback)(EndChar, true)
	catch {
		LoggerError("HSE", "Notepad raw preparation failed; exception detail withheld.")
		return false
	}
	if !IsObject(Prepared) || !Prepared.HasOwnProp("Prepared")
			|| !(Prepared.Prepared is Integer) || Prepared.Prepared != true
			|| !Prepared.HasOwnProp("Ok") || !(Prepared.Ok is Integer) || Prepared.Ok != true
			|| !Prepared.HasOwnProp("Bs") || !(Prepared.Bs is Integer) || Prepared.Bs < 0
			|| !Prepared.HasOwnProp("Ins") || !(Prepared.Ins is String)
		return false
	if Prepared.Bs > _TextCodepointLength(DispatchState["Buffer"])
			|| (Prepared.Bs == 0 && Prepared.Ins == "")
		return false
	EraseUnits := _TextTailCodeUnits(DispatchState["Buffer"], Prepared.Bs)
	if IsSet(PrefixWatcherSuppress)
		PrefixWatcherSuppress(true)
	else
		HSE_Suppress(true)
	SyntheticOwner := 0
	Transferred := false
	try {
		SyntheticOwner := KL_MarkSynthetic("hotstring",
			Spec.HasOwnProp("IsPrivate") && Spec.IsPrivate)
		Owner := _HSE_NewNotepadOwner(Spec, Prepared.Ins, "", EraseUnits,
			Prepared.Bs, OutputHost, SyntheticOwner, DispatchState)
		Transferred := true
		return _HSE_BeginOwnedNotepadTransaction(Owner, SendFn?)
	} finally {
		if !Transferred {
			try {
				if IsSet(PrefixWatcherSuppress)
					PrefixWatcherSuppress(false)
				else
					HSE_Suppress(false)
			} finally KL_ClearSynthetic(SyntheticOwner)
		}
	}
}

; Dispatch a "raw callback" hotstring (the native migrated into the HSE: the
; E-circumflex deadkey). The callback does ALL of its own
; conditional, variable-length sending/backspacing and returns an { Ok, Bs, Ins }
; transaction. Ok is true only after output succeeds; Bs chars are then removed
; from the buffer's right and Ins appended. A false Ok means either a deliberate
; decline or a contained send failure. We wrap it with the same prefix suppression +
; keystats synthetic-marking the Replacement path uses, and resync HSE_Buffer from
; the effect so the next keystroke matches the post-expansion screen. This is what
; lets that former native AHK Hotstring() registration live in the HSE — no
; A_InputLevel dependency remains, so it registers on the normal (and live-rebuild)
; path like every other section.
_HSE_DispatchRawCallback(Spec, EndChar, &CommittedEffect := 0) {
		global HSE_SUPPRESS_RELEASE_DELAY_MS, HSE_Buffer, HSE_MAX_BUFFER_LEN, HSE_StartIsWordBoundary
		global TypedWordWithheld
		CommittedEffect := 0
		if !(Spec.HasOwnProp("Callback") and Spec.Callback) {
				return false
		}
		; Whether the callback actually expanded. A raw callback is allowed to DECLINE
		; (the E-circumflex deadkey guard refuses in the wrong context) by
		; returning {Ok:false, Bs:0, Ins:""} — the caller must not then log a fire or
		; strip the preview buffer for an expansion the user never saw.
		Fired := false
		; Route through PrefixWatcherSuppress when available — it delegates to
		; HSE_Suppress internally, so a SINGLE matched pair (true/false) keeps
		; HSE_Suppressed balanced at depth 1. The direct HSE_Suppress(true) path is
		; the fallback for contexts where the prefix watcher is not loaded (tools/,
		; standalone tests). Mixing both paths would double-increment HSE_Suppressed
		; to 2, requiring two release timers to fire — a timing assumption that breaks
		; in CI environments where timer ordering is not guaranteed.
		if IsSet(PrefixWatcherSuppress) {
				try PrefixWatcherSuppress(true)
		} else {
				HSE_Suppress(true)
		}
		; The privacy flag rides along: the keystats's InputHook observes the
		; characters this callback is about to type, and without it they land in
		; the typing row verbatim.
		SyntheticOwner := 0
		try SyntheticOwner := KL_MarkSynthetic("hotstring",
			Spec.HasOwnProp("IsPrivate") and Spec.IsPrivate)
		try {
				Effect := (Spec.Callback)(EndChar)
				; A falsy Effect means the callback declined to expand — leave the buffer
				; (with the trigger chars still in it) untouched.
				if (IsObject(Effect) and Effect.HasOwnProp("Ok") and Effect.HasOwnProp("Bs")) {
						EffectOk := Effect.Ok
						; The raw callback owns the screen transaction, so its buffer effect is
						; publishable only with an explicit successful Boolean verdict. This
						; prevents a failed sender from rewriting HSE_Buffer as if output landed.
						if !((EffectOk is Integer) and EffectOk)
								return false
						BufLen := StrLen(HSE_Buffer)
						KeyCount := _TextCodepointLength(HSE_Buffer)
						Bs := Max(0, Min(Effect.Bs, KeyCount))
						EraseUnits := _TextTailCodeUnits(HSE_Buffer, Bs)
						if (Bs != Effect.Bs)
								try LoggerWarn("HSE", "Raw callback returned Bs={1} out of range [0,{2}] — clamped.", Effect.Bs, KeyCount)
						Ins := Effect.HasOwnProp("Ins") ? Effect.Ins : ""
						; Deleted nothing AND inserted nothing == the callback declined.
						Fired := (Bs > 0 or Ins != "")
						if Fired {
								_BufferCrit := Critical("On")
								try {
										HSE_Buffer := SubStr(HSE_Buffer, 1, BufLen - EraseUnits) . Ins
										if (Spec.HasOwnProp("IsPrivate") && Spec.IsPrivate)
												TypedWordWithheld := true
										; Mirror HSE_ApplyExpansion's cap so a future raw callback with a large
										; Ins can never grow the buffer unbounded or drift the boundary flag.
										_HSE_TrimBufferToCapacity()
										CanonicalEffect := {
												IsPrivate: Spec.HasOwnProp("IsPrivate") && Spec.IsPrivate,
												ClearAll: false,
												DeleteFromEnd: EraseUnits,
												InsertedText: Ins,
												EndCharEmitted: false,
												KnownBoundaryAfter: HSE_Buffer != ""
														and _HSE_CharOpensWord(SubStr(HSE_Buffer, -_TextTailCodeUnits(HSE_Buffer, 1)), _HSE_WordBoundarySet())
										}
										_HSE_MirrorCanonicalEffectToLlm(CanonicalEffect)
										CommittedEffect := CanonicalEffect
								} finally {
										Critical(_BufferCrit)
								}
						}
				}
		} finally {
				; Gated on Fired. A raw callback that DECLINED changed nothing on screen:
				; the trigger characters are all still there and HSE_Buffer still holds
				; them (the branch above leaves it untouched). Wiping the preview anyway
				; made the tooltip describe a word the engine was still matching against,
				; so the suggestion vanished for text that would still have expanded.
				if (Fired and IsSet(_ResetPrefixBuffer)) {
						try _ResetPrefixBuffer(true)
				}
				; Release via the same path used to suppress — a single matched pair keeps
				; HSE_Suppressed balanced. The PrefixWatcherSuppress path handles both the
				; prefix-watcher counter and HSE_Suppressed in one call.
				if IsSet(PrefixWatcherSuppress) {
						if Fired
								SetTimer((*) => PrefixWatcherSuppress(false), -HSE_SUPPRESS_RELEASE_DELAY_MS)
						else
								PrefixWatcherSuppress(false)
				} else {
						if Fired
								SetTimer((*) => HSE_Suppress(false), -HSE_SUPPRESS_RELEASE_DELAY_MS)
						else
								HSE_Suppress(false)
				}
				if Fired
						SetTimer((*) => KL_ClearSynthetic(SyntheticOwner),
							-HSE_SUPPRESS_RELEASE_DELAY_MS)
				else
						KL_ClearSynthetic(SyntheticOwner)
		}
		return Fired
}

; The factor that widens the expansion delay for a complex keystroke (PAR-7);
; the same rule as hotstring_engine.complex_delay_multiplier on macOS and Linux.
; The factor and the carry are the shared timing registry's
; [hotstrings] complex_key_delay_multiplier / complex_key_carry_ms.
; @param ExpanderComplex {Boolean} Shift/Alt/AltGr held on the expander keystroke.
; @param ReferenceComplex {Boolean} The same for the reference (last letter) keystroke.
; @param GapMs {Integer} Reference-to-expander gap in milliseconds.
; @param Widenable {Boolean} False for a category that is never widened (autocorrection).
; @returns {Integer} The registry's multiplier, or 1.
HSE_ComplexDelayMultiplier(ExpanderComplex, ReferenceComplex, GapMs, Widenable) {
		Multiplier := TimingsGet("hotstrings", "complex_key_delay_multiplier")
		CarryMs := TimingsGet("hotstrings", "complex_key_carry_ms")
		if (Multiplier < 1 or CarryMs < 0)
				throw ValueError("HSE_ComplexDelayMultiplier: the registry values are out of range.")
		if !Widenable
				return 1
		if ExpanderComplex
				return Multiplier
		if (ReferenceComplex and GapMs <= CarryMs)
				return Multiplier
		return 1
}

; The time-activation gate of one matched Spec, raw callbacks included: whether
; its reference character was typed within the Spec's delay at NowTick. One
; owner for the dispatcher's decision and the keystroke preflight, so an expired
; winner is known before dispatch and the magic-key fallbacks can still answer.
; @param Spec {Object} The matched Spec; no delay means no gate.
; @param BufferAfterCompletion {String} The engine buffer with the completing char.
; @param EndChar {String} The end character, "" on the auto path.
; @param TypoNbspStripped {Boolean} Whether a no-break space preceded it.
; @param GateOriginTick {Integer} Output: the reference character's tick, 0 without a gate.
; @param GateDurationMs {Integer} Output: the widened delay, 0 without a gate.
; @param RemainingMs {Integer} Output: what is left of it at NowTick.
; @param NowTick {Integer} The instant measured; now when unset.
; @returns {Boolean} False when the gate refuses (expired or unprovable).
_HSE_EvaluateTimeGate(Spec, BufferAfterCompletion, EndChar, TypoNbspStripped,
		&GateOriginTick, &GateDurationMs, &RemainingMs, NowTick := unset) {
		global LastSentCharacterKeyTime, LastSentCharacterKeyComplex
		GateOriginTick := 0
		GateDurationMs := 0
		RemainingMs := 0
		if Spec.HasOwnProp("TimeActivationSeconds")
				and Spec.TimeActivationSeconds > 0 {
				if !TickTryDurationMsFromSeconds(
						Spec.TimeActivationSeconds, &GateDurationMs)
						return false
				if !Spec.HasOwnProp("PrevCharKey") or !IsSet(LastSentCharacterKeyTime)
						or !(LastSentCharacterKeyTime is Map)
						return false
				PrevKey := Spec.PrevCharKey
				if (Spec.HasOwnProp("CaseConform") and Spec.CaseConform) {
						CompletionStripLen := StrLen(EndChar) + (TypoNbspStripped ? 1 : 0)
						TriggerStart := StrLen(BufferAfterCompletion)
								- CompletionStripLen - Spec.Length + 1
						TypedPrev := TriggerStart >= 1
								? HSE_TimeGateReferenceChar(SubStr(BufferAfterCompletion, TriggerStart, Spec.Length),
										Spec.HasOwnProp("Star") and Spec.Star)
								: ""
						if (TypedPrev != "")
								PrevKey := TypedPrev
				}
				if !LastSentCharacterKeyTime.Has(PrevKey)
						return false
				GateOriginTick := LastSentCharacterKeyTime[PrevKey]
				ElapsedMs := TickElapsed64(GateOriginTick, NowTick?)
				; A complex keystroke widens the allowed delay, never the measured gap.
				Widenable := !(Spec.HasOwnProp("Category") and Spec.Category = "autocorrection")
				GateDurationMs := Min(0xFFFFFFFF, GateDurationMs * HSE_ComplexDelayMultiplier(
						HSE_KeyIsComplex(),
						LastSentCharacterKeyComplex.Has(PrevKey) and LastSentCharacterKeyComplex[PrevKey],
						ElapsedMs, Widenable))
				; Preserve the engine's existing strict comparison: equality is the last
				; fireable instant. The renderer separately refuses RemainingMs == 0 so
				; it never paints a promise with no usable interaction window.
				if (ElapsedMs > GateDurationMs)
						return false
				RemainingMs := Max(0, GateDurationMs - ElapsedMs)
		}
		return true
}

; Whether the dispatcher would refuse Spec on its time gate alone. The keystroke
; path asks before dispatch, so an expired registered winner falls through to the
; magic-key fallbacks, as on macOS and Linux (decision of 2026-11-06).
; @returns {Boolean}
HSE_TimeGateExpired(Spec, BufferAfterCompletion, EndChar, TypoNbspStripped := false, NowTick := unset) {
		if !IsObject(Spec)
				return false
		return !_HSE_EvaluateTimeGate(Spec, BufferAfterCompletion, EndChar, TypoNbspStripped,
				&OriginTick, &DurationMs, &RemainingMs, NowTick?)
}

; Resolve every dispatch gate into one immutable decision shared by the preview
; and the fire path. Keeping time, casing and callable resolution below in one
; owner prevents a tooltip from advertising a matcher winner that dispatch will
; subsequently refuse — or from showing one dynamic value and resolving another
; after the user presses the completion key.
; @param FrozenResolvedBase Optional value captured by a decision that is still
;   visibly presented. When supplied, the callable is not invoked a second time.
; @return Canonical decision object, or "" when dispatch must decline.
_HSE_PrepareDispatchDecision(Spec, BufferAfterCompletion, EndChar,
		TypoNbspStripped := false, FrozenResolvedBase := unset, NowTick := unset) {
		if !IsObject(Spec) or !Spec.HasOwnProp("Replacement")
				return ""
		if (Spec.HasOwnProp("RawCallback") and Spec.RawCallback)
				return ""

		if !_HSE_EvaluateTimeGate(Spec, BufferAfterCompletion, EndChar, TypoNbspStripped,
				&GateOriginTick, &GateDurationMs, &RemainingMs, NowTick?)
				return ""

		if IsSet(FrozenResolvedBase) {
				ResolvedBase := FrozenResolvedBase
		} else {
				ResolvedBase := Spec.Replacement
				if HasMethod(ResolvedBase) {
						try ResolvedBase := ResolvedBase.Call()
						catch as Err {
						try LoggerError("HSE", "Resolving a dynamic replacement failed; exception detail withheld.")
								return ""
						}
				}
		}
		if !(ResolvedBase is String) {
				try LoggerError("HSE", "A hotstring replacement resolved to '{1}', not String; dispatch declined.", Type(ResolvedBase))
				return ""
		}

		IsConform := Spec.HasOwnProp("CaseConform") and Spec.CaseConform
		Replacement := ResolvedBase
		PreviewOutput := Spec.HasOwnProp("PreviewOutput") ? Spec.PreviewOutput : ""
		if IsConform {
				CompletionStripLen := StrLen(EndChar) + (TypoNbspStripped ? 1 : 0)
				TriggerStart := StrLen(BufferAfterCompletion)
						- CompletionStripLen - Spec.Length + 1
				if (TriggerStart < 1)
						return ""
				TypedTrigger := SubStr(BufferAfterCompletion, TriggerStart, Spec.Length)
				DoFire := true
				Replacement := _HSE_ConformReplacement(ResolvedBase, TypedTrigger, Spec.Trigger,
						(Spec.HasOwnProp("ConformOneChar") and Spec.ConformOneChar), &DoFire)
				if !DoFire
						return ""
				if PreviewOutput != ""
						PreviewOutput := _HSE_ConformReplacement(PreviewOutput, TypedTrigger, Spec.Trigger,
								(Spec.HasOwnProp("ConformOneChar") and Spec.ConformOneChar), &DoFire)
		}

		return {
				Spec: Spec,
				ResolvedBase: ResolvedBase,
				Replacement: Replacement,
				PreviewOutput: PreviewOutput,
				OnlyText: Spec.HasOwnProp("OnlyText") ? Spec.OnlyText : true,
				IsConform: IsConform,
				GateOriginTick: GateOriginTick,
				GateDurationMs: GateDurationMs,
				RemainingMs: RemainingMs
		}
}

; The plan path of a completed match: an end character makes it the terminator path.
_HSE_ExpansionPath(EndChar) {
		return EndChar != "" ? HSE_PLAN_PATH_TERMINATOR : HSE_PLAN_PATH_AUTO
}

; Whether the end character stays off the screen: explicitly listed as consumed,
; or forced by the caller.
_HSE_EndCharConsumed(EndChar, ForceConsumeEndChar) {
		global HSE_CONSUMED_DELIMITERS
		return ForceConsumeEndChar or (EndChar != "" and !!InStr(HSE_CONSUMED_DELIMITERS, EndChar, true))
}

; The UTF-16 units an expansion strips from the engine buffer: the plan's erase
; rule read in the units the buffer is indexed by.
; @param TriggerUnits {Integer} Code units of the trigger, and of any cascade reach.
; @param EndChar {String} The end character, "" on the auto path.
; @param NbspStripped {Boolean} Whether a no-break space preceded it.
; @returns {Integer}
_HSE_ExpansionStripUnits(TriggerUnits, EndChar, NbspStripped) {
		return HSE_PlanEraseCount(_HSE_ExpansionPath(EndChar), TriggerUnits, StrLen(EndChar), true, NbspStripped)
}

; The injection plan of one fire (injection_plan.ahk), in codepoints.
; @param Spec {Object} The matched spec.
; @param Replacement {String} The first spec's resolved replacement.
; @param EndChar {String} The end character, "" on the auto path.
; @param NbspStripped {Boolean} Whether a no-break space preceded it.
; @param ForceConsumeEndChar {Boolean} The caller swallows the end character.
; @param CascadePlan {Object|String} The net edit of _HSE_PlanCascade, or "".
; @param EndCharOnScreen {Boolean} Whether the application already holds the end
;   character. A watched key does; an end key the driver holds back does not.
; @returns {Map} The plan of HSE_PlanBuild.
_HSE_ExpansionPlan(Spec, Replacement, EndChar, NbspStripped, ForceConsumeEndChar, CascadePlan,
		EndCharOnScreen := true) {
		Path := _HSE_ExpansionPath(EndChar)
		Consume := _HSE_EndCharConsumed(EndChar, ForceConsumeEndChar)
		TriggerLen := _TextCodepointLength(Spec.Trigger)
		Request := Map("path", Path, "trigger_len", TriggerLen,
				"event_len", _TextCodepointLength(EndChar), "event_on_screen", EndCharOnScreen ? 1 : 0,
				"nbsp_stripped", NbspStripped, "replacement", Replacement,
				"terminator", EndChar, "consume_terminator", Consume,
				"final_result", Spec.HasOwnProp("FinalResult") and Spec.FinalResult)
		if IsObject(CascadePlan)
				Request["cascade"] := Map("replacement", CascadePlan.Replacement,
						"trigger_len", TriggerLen + CascadePlan.ExtraCodepoints,
						"tail", HSE_PlanTail(Path, Consume, EndChar),
						"final_result", CascadePlan.FinalResult)
		return HSE_PlanBuild(Request)
}

; The edit of an action entry before its action (HSE_ActionEntryPlan): the
; trigger erased as a text entry's, or kept as typed with the output after it.
; @param Spec {Object} The matched spec, with EntryAction.
; @param Replacement {String} The resolved output.
; @param EndChar {String} The end character, "" on the auto path.
; @param NbspStripped {Boolean} Whether a no-break space preceded it.
; @param ForceConsumeEndChar {Boolean} The caller swallows the end character.
; @param EndCharOnScreen {Boolean} Whether the application already holds the end character.
; @returns {Map} The plan.
_HSE_ActionEntryExpansionPlan(Spec, Replacement, EndChar, NbspStripped, ForceConsumeEndChar, EndCharOnScreen) {
		return HSE_ActionEntryPlan(Map("path", _HSE_ExpansionPath(EndChar),
				"trigger_len", _TextCodepointLength(Spec.Trigger),
				"event_len", _TextCodepointLength(EndChar), "event_on_screen", EndCharOnScreen ? 1 : 0,
				"event_text", EndChar, "terminator", EndChar,
				"consume_terminator", _HSE_EndCharConsumed(EndChar, ForceConsumeEndChar),
				"nbsp_stripped", NbspStripped, "output", Replacement,
				"erase_trigger", Spec.EntryAction["erase_trigger"]))
}

; The canonical effect of an action entry: the buffer is dropped, as on macOS
; and Linux, since the action changes the context and nothing may chain off it
; or undo it. The caller holds the buffer transaction's Critical span.
; @param Spec {Object} The matched spec.
; @param Plan {Map} Its HSE_ActionEntryPlan.
; @returns {Object} The effect HSE_ApplyExpansion would return.
_HSE_ApplyActionEntryEffect(Spec, Plan) {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_PrivateAncestry
		TypedWord_Leave("gone")
		HSE_Buffer := ""
		HSE_PrivateAncestry := ""
		HSE_StartIsWordBoundary := false
		return { IsPrivate: Spec.HasOwnProp("IsPrivate") && Spec.IsPrivate ? true : false, ClearAll: true,
				DeleteFromEnd: 0, InsertedText: Plan["text"] . Plan["tail"], EndCharEmitted: Plan["tail"] != "",
				EndCharText: "", KnownBoundaryAfter: false }
}

; Runs an action entry's action on the next timer turn, out of the key
; callback, through the driver's executors (WorkflowsRunEntryAction).
; @param Fields {Map} The entry's action fields.
_HSE_ScheduleEntryAction(Fields) {
		global _HSE_EntryActionHook
		if _HSE_EntryActionHook
				return _HSE_EntryActionHook.Call(Fields)
		if !IsSet(WorkflowsRunEntryAction) {
				LoggerError("HSE", "The action '{1}' of a hotstring cannot run: no action executor is loaded.",
						Fields["action"])
				return
		}
		Executor := WorkflowsRunEntryAction
		TimerArmOneShotMs(() => Executor(Fields), 1)
}

; The outcome of one HSE_DispatchMatch verdict for the « hotstring.expand » span
; line: an asynchronous owner still types it, a decline typed nothing.
; @param Verdict {Map|Boolean} What HSE_DispatchMatch returned.
; @returns {String} "pending", "fired" or "declined".
HotstringDispatchOutcome(Verdict) {
	if (Verdict is Map) && Verdict.Has("Pending")
		return "pending"
	return Verdict ? "fired" : "declined"
}

; Returns TRUE when the match actually produced an expansion, FALSE when it declined
; (no spec, a raw callback that refused, a time-activation timeout, or a mixed-case
; conform verdict). Callers use this to decide whether a fire really happened: logging
; a fire — or stripping the preview buffer — for a decline reports an expansion the
; user never saw.
; @param GateNowTick {Integer} The A_TickCount the time-activation gate is measured
;   at; 0 means now. A completion typed later than the user pressed its end
;   character (a tap-hold Space is typed when it comes up) passes the press tick,
;   so the time the key stayed down is not held against the typist.
; @param EndCharOnScreen {Boolean} False for an end key the driver holds back: the
;   expansion erases only the trigger and its tail types the key.
HSE_DispatchMatch(Spec, EndChar, &CommittedEffect := 0,
		ForceConsumeEndChar := false, NativeSendFn := unset, GateNowTick := 0,
		EndCharOnScreen := true) {
		global HSE_SUPPRESS_RELEASE_DELAY_MS, _SendHook, HSE_TypoNbspStripped, HSE_Buffer
		global _HSE_TerminalOwnerSerial, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration
		global _PrefixInputContextGeneration, _PrefixDeferredGeneration, HSE_Undoable
		CommittedEffect := 0
		; A new fire attempt ends the previous expansion's undo, whatever it does.
		HSE_Undoable := ""
		if (Spec == "") {
				return false
		}
		; Nothing expands in a password field or a password manager, whatever fired
		; it: a hotstring, the repeat key, the dictionary or the user's own code.
		if HSE_ExpansionWithheld() {
				HotPath_RecordLatency("HSE.Refused.secure_field", 0, 5)
				return false
		}
		; « Ne plus jamais corriger ce mot » offers the last bundled entry fired, and
		; the per-application languages name the executable it fired in.
		LanguageConflicts_NoteFired(Spec)
		; Raw-callback specs (the native migrated into the HSE: the E-circumflex
		; deadkey) do all their own conditional, variable-length send/backspace;
		; route them to _HSE_DispatchRawCallback so the engine never auto-strips a
		; trigger the callback may have left in place.
		if (Spec.HasOwnProp("RawCallback") and Spec.RawCallback) {
				RawDispatchState := _HSE_CaptureNotepadDispatchState()
				RawHostStarted := HotPath_Now()
				RawHost := OutputHostResolve(_HSE_OutputHostNeedsTitle)
				HotPath_LogIfSlow("HSE.OutputHost", RawHostStarted, "raw=true")
				if !RawHost["Valid"]
					return false
				if OutputHostTakesTextByPaste(RawHost)
					return _HSE_DispatchNotepadRawCallback(Spec, EndChar, RawHost,
						RawDispatchState, NativeSendFn?)
				if _HSE_IsTerminalInputHost(RawHost["Exe"], RawHost["Title"])
					return _HSE_DispatchTerminalRawCallback(Spec, EndChar, RawHost)
				; Propagate the callback's own verdict: it alone knows whether it expanded.
				return _HSE_DispatchRawCallback(Spec, EndChar, &CommittedEffect)
		}
		if !Spec.HasOwnProp("Replacement") {
				if Spec.HasOwnProp("Callback") and Spec.Callback {
						try return _SendVerdictSucceeded((Spec.Callback)(EndChar))
				}
				return false
		}

		; Over a shorter hotstring, the case and the chain read the letters as typed;
		; HSE_Buffer keeps reading the screen, so a refusal has nothing to put back.
		LongerWin := HSE_LongerTake(Spec)
		MatchedBuffer := IsObject(LongerWin) ? LongerWin.Record.Raw : HSE_Buffer
		; If the currently visible row owns a resolved dynamic value, claim it only
		; when its registry identity and exact input context still match. Preflight
		; then rechecks the live time/case gates while reusing that shown value.
		DispatchState := _HSE_CaptureNotepadDispatchState()
		VisibleDecision := 0
		PreflightStarted := HotPath_Now()
		if IsSet(HotstringPrefixWatcherClaimVisibleDecision)
				try VisibleDecision := HotstringPrefixWatcherClaimVisibleDecision(
						Spec, EndChar, MatchedBuffer)
		GateTick := GateNowTick > 0 ? GateNowTick : A_TickCount
		Prepared := IsObject(VisibleDecision)
				? _HSE_PrepareDispatchDecision(Spec, MatchedBuffer, EndChar,
						HSE_TypoNbspStripped, VisibleDecision.ResolvedBase, GateTick)
				: _HSE_PrepareDispatchDecision(
						Spec, MatchedBuffer, EndChar, HSE_TypoNbspStripped, , GateTick)
		HotPath_LogIfSlow("HSE.Preflight", PreflightStarted, "")
		; A refusal changes nothing on screen, and the caller only knows it happened.
		; These counts name the gate behind each one, with no text of the input.
		if !IsObject(Prepared) {
				HotPath_RecordLatency("HSE.Refused.preflight", 0, 5)
				return false
		}
		; What cannot be taken back waits for the next key while a longer one is possible.
		if !IsObject(LongerWin) and (!Prepared.OnlyText
				or Spec.HasOwnProp("EntryAction") and IsObject(Spec.EntryAction)
				or Spec.HasOwnProp("EntryTemplate") and IsObject(Spec.EntryTemplate))
				and HSE_LongerWait(Spec, Prepared.Replacement, EndChar, HSE_TypoNbspStripped,
						_HSE_EndCharConsumed(EndChar, ForceConsumeEndChar) ? "" : EndChar)
				return false
		; A template entry (template/expansion.ahk) is decided here like any entry
		; (trigger, case, delay), then runs on its own timer turn: its sources may
		; need a copy, the UIA worker or a file, which the key callback never waits
		; for. It never chains, and its output is not this Spec's Replacement.
		if Spec.HasOwnProp("EntryTemplate") && IsObject(Spec.EntryTemplate) {
				LongerPlan := IsObject(LongerWin)
						? HSE_LongerPlan(LongerWin, "", EndChar, HSE_TypoNbspStripped, "") : ""
				; Letters replaced before its trigger cannot come back with its values.
				if IsObject(LongerPlan) and LongerPlan.Kept != ""
						return false
				return HsTplDispatch(Spec, EndChar, ForceConsumeEndChar, EndCharOnScreen,
						IsObject(LongerPlan) ? LongerPlan.ExtraCodepoints : 0)
		}
		IsConform := Prepared.IsConform
		Replacement := Prepared.Replacement
		OnlyText := Prepared.OnlyText
		; The cascade (cascade.ahk): the text this hotstring produces may
		; complete further hotstrings. The whole chain is resolved here and goes out
		; as THIS burst: the same erase plus whatever typed text a later link
		; reaches back over, and the last link's text as the replacement.
		; An action entry never chains (action_entry.ahk).
		EntryAction := Spec.HasOwnProp("EntryAction") ? Spec.EntryAction : 0
		CascadePlan := IsObject(EntryAction) ? "" : HSE_LongerOnLetters(LongerWin,
				() => _HSE_PlanCascade(Spec, Prepared, EndChar, GateTick))
		LongerLetters := "", LongerErase := 0
		if IsObject(LongerWin) {
				CascadePlan := HSE_LongerPlan(LongerWin, Replacement, EndChar, HSE_TypoNbspStripped, CascadePlan)
				if CascadePlan.Kept != "" and (!OnlyText or IsObject(EntryAction))
						return false
				LongerLetters := CascadePlan.Letters, LongerErase := CascadePlan.ExtraCodepoints
		}
		LongerCovered := _HSE_ExpansionStripUnits(Spec.Length, EndChar, HSE_TypoNbspStripped)
		CascadeUnits := IsObject(CascadePlan) ? CascadePlan.ExtraUnits : 0
		OutputIsFinal := IsObject(CascadePlan) ? CascadePlan.FinalResult
				: (Spec.HasOwnProp("FinalResult") and Spec.FinalResult)
		; Sender choice and terminal ownership must share one foreground receipt.
		; Acquire it before suppression/synthetic ownership so an ambiguous focus or
		; title probe declines with no output-side mutation.
		HostStarted := HotPath_Now()
		OutputHost := OutputHostResolve(_HSE_OutputHostNeedsTitle)
		HotPath_LogIfSlow("HSE.OutputHost", HostStarted, "raw=false")
		if !OutputHost["Valid"] {
			HotPath_RecordLatency("HSE.Refused.output_host", 0, 5)
			return false
		}

		Fired := false
		DeferredOwner := 0
		TerminalOwnershipTransferred := false
		; Route through PrefixWatcherSuppress when available — it delegates to
		; HSE_Suppress internally, so a SINGLE matched pair (true/false) keeps
		; HSE_Suppressed balanced at depth 1. The direct HSE_Suppress(true) path is
		; the fallback for contexts where the prefix watcher is not loaded (tools/,
		; standalone tests). Mixing both paths would double-increment HSE_Suppressed
		; to 2, requiring two release timers to fire — a timing assumption that breaks
		; in CI environments where timer ordering is not guaranteed.
		; Mirror _HotstringDispatch's PrefixWatcherSuppress guard: mute the
		; prefix watcher for the duration of the send burst so the backspaces
		; and replacement characters do not pollute _PrefixBuffer and stale the
		; tooltip state. Without this, calling HSE_DispatchMatch from outside the
		; InputHook callback (e.g. SpaceTapHold) leaves _PrefixBuffer pointing at
		; the pre-expansion context, causing incorrect tooltip lookups afterward.
		if IsSet(PrefixWatcherSuppress) {
				try PrefixWatcherSuppress(true)
		} else {
				HSE_Suppress(true)
		}
		; Tag the backspace+replacement burst as synthetic so the keystats keeps
		; it out of the manual `chars` count and attributes the resulting n-grams
		; to the hotstring source (esrc). Released on the same deferred timer as
		; the suppression below so it covers the OS message-loop flush window.
		;
		; The second argument is not bookkeeping: the burst below is typed through
		; the OS, the keystats's own InputHook sees every character of it, and the
		; typing row it writes is a SECOND sink for the same secret the fire row
		; already redacts.
		SyntheticOwner := 0
		try SyntheticOwner := KL_MarkSynthetic("hotstring",
			Spec.HasOwnProp("IsPrivate") and Spec.IsPrivate)
		try {
				; A Kana-style layout's AltGr modifies every character typed while it is
				; down, so each branch below sends through _HSE_SendWithAltGrUp: the
				; tap-hold owner lifts it (through TextSender's SendInput, which adds no
				; hook-chain latency) and presses a tap-hold's own hold again after.

				; The plan counts the NNBSP/NBSP that was stripped before matching when
				; the end-char is a typographic punctuation (``:`` / `` ; ``).
				Plan := IsObject(EntryAction)
						? _HSE_ActionEntryExpansionPlan(Spec, Replacement, EndChar, HSE_TypoNbspStripped,
								ForceConsumeEndChar, EndCharOnScreen)
						: _HSE_ExpansionPlan(Spec, Replacement, EndChar, HSE_TypoNbspStripped,
								ForceConsumeEndChar, CascadePlan, EndCharOnScreen)
				Replacement := Plan["text"]
				EraseUnits := _HSE_ExpansionStripUnits(Spec.Length + CascadeUnits, EndChar, HSE_TypoNbspStripped)
				; An action entry's plan knows nothing of a chain.
				BSCount := Plan["erase"] + (IsObject(EntryAction) and Plan["erase"] ? LongerErase : 0)
				BackSpaceSeq := "{BackSpace " . BSCount . "}"
				; Replacement, casing and OnlyText were frozen by the shared decision
				; preflight above. Never resolve a callable again here: when the tooltip
				; supplied the visible decision, this exact value is what it promised.
				; (KLHook global removed)
				exe := OutputHost["Exe"]
				HostTitle := OutputHost["Title"]
				; An action entry's edit goes out as one atomic burst, its action after
				; it: the Notepad and terminal owners commit a text the action replaces.
				IsNotepadApp := OutputHostTakesTextByPaste(OutputHost) && !IsObject(EntryAction)
				IsTerminalApp := !IsObject(EntryAction) && _HSE_IsTerminalInputHost(exe, HostTitle)
					; The clipboard route can only paste literal text. A Send-key payload such
					; as '""{Left}' must keep its interpreted cursor movement in Notepad;
					; pasting it would silently put the five characters "{Left}" on screen.
					; Reuse the normal atomic SendInput branch for those entries.
					IsNotepadApp := IsNotepadApp and OnlyText
					; A browser's address bar may hold an inline completion the first
					; Backspace would only clear (inline_completion.ahk): its selection is
					; read first, and the deferred owner below types the expansion then.
					IsInlineProbe := !IsObject(EntryAction) && !IsNotepadApp && !IsTerminalApp
						&& HSE_InlineCompletionWanted(OutputHost, BSCount)
					; An application that cuts a fast burst, a text too long to type, or a
					; line break that must not press Enter leaves the burst for the
					; deferred owner (insertion_output.ahk). An action entry keeps its
					; burst: the soft line breaks alone are taken from the plan.
					InsertionRule := InsertionPolicyRule(exe)
					InsertionSteps := (IsNotepadApp || IsTerminalApp) ? 0
						: HSE_InsertionSteps(InsertionRule, Replacement, OnlyText)
					if (InsertionSteps is Array) && IsObject(EntryAction) {
						Replacement := InsertionPolicyTypedKeys(InsertionSteps)
						OnlyText := false
						InsertionSteps := 0
					}
					IsInsertion := InsertionSteps is Array
					SentBurst := ""   ; exactly what we injected — captured for the fire-trace
					ReplacementPart := OnlyText ? ("{Text}" . Replacement) : Replacement
					; Consume the end-char when it is explicitly listed as consumed —
					; otherwise always re-inject it so the user sees what they typed.
					EndCharPart := Plan["tail"]
					; Outside {Text} a replayed "!" would press Alt instead of typing itself.
					; A Send payload's plain text is never read: its buffer effect clears.
					if !OnlyText
							EndCharPart := SendEscapeLiteral(EndCharPart)
					Burst := BackSpaceSeq . ReplacementPart . EndCharPart

				if IsNotepadApp {
					; Literal native output owns completion; scheduling is never a fire.
					DeferredOwner := _HSE_NewNotepadOwner(Spec, Replacement,
						EndCharPart, EraseUnits, BSCount, OutputHost, SyntheticOwner, DispatchState)
					DeferredOwner["OutputIsFinal"] := OutputIsFinal
					DeferredOwner["OpensWord"] := Spec.HasOwnProp("OpensWord") && Spec.OpensWord
					DeferredOwner["UndoTriggerUnits"] := _HSE_UndoTriggerUnits(Spec, CascadeUnits)
					DeferredOwner["Longer"] := { Spec: Spec, Covered: LongerCovered, Letters: LongerLetters }
					TerminalOwnershipTransferred := true
					return _HSE_BeginOwnedNotepadTransaction(DeferredOwner, NativeSendFn?)
				} else if IsTerminalApp || IsInlineProbe || IsInsertion {
						; OpenTUI/React-style prompts commit deletion state once per render
						; turn. SendInput's zero-delay Backspace array makes every handler see
						; the same pre-deletion value; the following text then appends to the
						; trigger (``xgboostXGBoost``). AHK does not apply SetKeyDelay between
						; repetitions in ``{BackSpace N}``, so emit explicit keys and yield after
						; each one. The timer hand-off lets the completing physical key reach the
						; terminal before the native capture replays later physical input.
						; A browser's owner is not paced: it waits only for the field's
						; selection, then types the burst unpaced as the atomic branch does.
						TerminalDelayMs := (IsInlineProbe || IsInsertion) ? 1 : TimingsGet("debounce", "terminal_hotstring_key_delay_ms")
						_AtCrit := Critical("On")
						try {
								if _SendHook {
										Hook := _SendHook
										HookName := IsInlineProbe ? "SendInlineCompletionResult" : "SendTerminalResult"
										EmitFn := (Payload) => Hook(HookName, Payload, false)
								} else if IsInlineProbe {
										EmitFn := _HSE_SendInlineBurst
								} else {
										EmitFn := 0
								}
								DeferredOwner := Map(
									"Id", ++_HSE_TerminalOwnerSerial,
									"Pending", true,
									"Backspaces", BSCount,
									"EraseUnits", EraseUnits,
									"PlainInsertedText", Plan["buffer_suffix"],
									"SendPayload", ReplacementPart . EndCharPart,
									"EndCharPart", EndCharPart,
									"OnlyText", OnlyText,
									"OutputIsFinal", OutputIsFinal,
									"OpensWord", Spec.HasOwnProp("OpensWord") && Spec.OpensWord,
									"UndoTriggerUnits", _HSE_UndoTriggerUnits(Spec, CascadeUnits),
									"Longer", { Spec: Spec, Covered: LongerCovered, Letters: LongerLetters },
									"DelayMs", TerminalDelayMs,
									"EmitFn", EmitFn,
									"DelayFn", 0,
									"BufferSnapshot", HSE_Buffer,
									"Hwnd", OutputHost["Hwnd"],
									"Pid", OutputHost["Pid"],
									"RegistryGeneration", HSE_RegistryGeneration,
									"DecisionGeneration", HSE_RuntimeDecisionGeneration,
									"InputGeneration", _PrefixInputContextGeneration,
									"LifecycleGeneration", _PrefixDeferredGeneration,
									"Trigger", Spec.HasOwnProp("Waited") ? Spec.Waited.Trigger : Spec.Trigger,
									"ReplacementForLog", Spec.Replacement,
									"HType", IsSet(_ResolveFireHType) ? _ResolveFireHType(Spec) : (EndChar != "" ? "endchar" : "star"),
									"Category", _ResolveFireCategory(Spec),
									"Section", Spec.HasOwnProp("Section") ? Spec.Section : "",
									"IsPrivate", Spec.HasOwnProp("IsPrivate") && Spec.IsPrivate,
									"SyntheticOwner", SyntheticOwner,
									"Port", 0
								)
								if Spec.HasOwnProp("PublicationCurrent")
									DeferredOwner["PublicationCurrent"] := Spec.PublicationCurrent
								if Spec.HasOwnProp("UserCodeGeneration")
									DeferredOwner["UserCodeOwned"] := true
								if IsInlineProbe || IsInsertion
									DeferredOwner["UndoRoute"] := _HSE_UndoRoute(OutputHost)
								if IsInsertion {
									DeferredOwner["InsertionRule"] := InsertionRule
									DeferredOwner["InsertionSteps"] := InsertionSteps
									DeferredOwner["InsertionTail"] := Plan["tail"]
								}
								TerminalOwnershipTransferred := true
								BeginResult := IsInlineProbe
									? _HSE_BeginOwnedTerminalTransaction(DeferredOwner,
										HSE_InlineCompletionSchedule.Bind(DeferredOwner, OutputHost))
									: _HSE_BeginOwnedTerminalTransaction(DeferredOwner)
								if BeginResult is Map {
									Fired := BeginResult["Pending"]
										? BeginResult : BeginResult["FinalSucceeded"]
								}
						} catch as Err {
								try LoggerError("HSE", "Terminal expansion scheduling failed: {1}", Err.Message)
						} finally {
								Critical(_AtCrit)
						}
						if !Fired {
								HotPath_RecordLatency("HSE.Refused.terminal_admission", 0, 5)
								return false
						}
						; Admission is not output success. The timer owner revalidates,
						; emits, commits all canonical state, records metrics, and releases
						; suppression only after its sender returns a true verdict.
						return Fired
				} else {
						; SendInput is atomic: the ENTIRE backspace+replacement+endchar burst is
						; injected as one unit, so any physical keystroke the user types during
						; the expansion is buffered by the OS and delivered AFTER it — never
						; spliced into the middle (the race that produced "outpubct" /
						; "Cha[letter]tGPT"). This single path now also serves former
						; final_result triggers: post the SendInput migration every expansion is
						; non-cascading anyway, so the old 3-call SendFinalResult branch (which
						; sent BackSpace, Replacement and EndChar as SEPARATE SendInputs with
						; interleave gaps between them) was both redundant and the interleave
						; source — folded into this one atomic send, which additionally grants
						; those triggers the {Text} wrapping, consumed-delimiter handling and
						; UpdateLastSentCharacter the split branch silently skipped.
						; Critical so AHK cannot start the next physical key's layout-remap
						; SendEvent thread between issuing this burst and it draining — keeping
						; the expansion atomic even when dispatched from a caller that is NOT
						; already Critical (e.g. the Space tap-hold path). Save/restore nests
						; safely under _OnPrefixChar's Critical. No Sleep here, so it is safe to
						; hold. Route through _SendHook when present (test harness) so the entire
						; atomic burst is recorded and assertions can inspect it; in production
						; _SendHook is unset and SendInput fires directly.
						SendError := ""
						AtomicStarted := HotPath_Now()
						_AtCrit := Critical("On")
						try {
								; Nested so the burst runs inside _HSE_SendWithAltGrUp; it reads the
								; burst and the hook from this call.
								SendAtomicBurst() {
										if !_HSE_PublicationGuardCurrent(Spec)
												return false
										if _SendHook {
												Hook := _SendHook
												return _SendVerdictSucceeded(Hook("SendFinalResult", Burst, false))
										}
										; At TEXT_SENDER_SEND_LEVEL, never the caller's: the Space
										; tap-hold completes a trigger from its #InputLevel 2 hotkey
										; thread, and SendInput falls back to SendEvent whenever another
										; AutoHotkey keyboard hook runs, so a burst typed at level 2 came
										; back through the prefix watcher as typed input and cascaded
										; (hotstring-output-is-final).
										_HSE_SendBurstUnpaced(Burst)
										return true
								}
								Fired := _HSE_SendWithAltGrUp(SendAtomicBurst)
						} catch as Err {
								SendError := Err.Message
						} finally {
								Critical(_AtCrit)
						}
						HotPath_LogIfSlow("HSE.NativeSend", AtomicStarted, "branch=atomic")
						if !Fired {
								if SendError != ""
										try LoggerError("HSE", "Atomic expansion injection failed: {1}", SendError)
								return false
						}
						if OnlyText
								UpdateLastSentCharacter(SubStr(EndCharPart != "" ? EndCharPart : Replacement,
									-_TextTailCodeUnits(EndCharPart != "" ? EndCharPart : Replacement, 1)))
						else
								_LSCResetFrom([])
						SentBurst := Burst
				}

				; ── Diagnostic fire-trace (debug only) ──────────────────────────────────
				; One line per expansion capturing the shape of the injected burst, its
				; branch and context, so a reproduction of an interleave/drop can be
				; read straight off the log. Debug-gated so normal
				; typing stays silent; enable via tray Debug -> Log level -> DEBUG.
				if LoggerIsDebugEnabled() {
						; The burst IS the replacement (plus the erase sequence) and the
						; trigger is what the user typed, so neither is ever logged: DEBUG is
						; exactly the level a user is asked to switch on when reporting a bug.
						; The shape of the fire is enough to read an interleave or a drop.
						try LoggerDebug("HSEFire",
								"FIRE trigger={1} char(s) end={2} char(s) bs={3} branch={4} conform={5} burst={6} char(s).",
								StrLen(Spec.Trigger), StrLen(EndChar), BSCount,
								IsNotepadApp ? "notepad-clip" : (IsTerminalApp ? "terminal-paced" : "atomic"),
								IsConform ? 1 : 0, StrLen(SentBurst))
				}

					; The engine computes the one canonical screen edit, including consumed
					; delimiters and a stripped typographic nbsp. Apply that SAME immutable
					; edit to the longer LLM context instead of asking the bridge to predict
					; the effect again. Keep both state commits in one short Critical span so
					; a physical OnChar cannot land between the two buffers.
					_BufferCrit := Critical("On")
					try {
							BufferBeforeFire := HSE_Buffer
							BoundaryBeforeFire := HSE_StartIsWordBoundary
							if IsObject(EntryAction)
									ExpansionEffect := _HSE_ApplyActionEntryEffect(Spec, Plan)
							else
									ExpansionEffect := HSE_ApplyExpansion(
											Spec, Replacement, EndChar, ForceConsumeEndChar, CascadeUnits, OutputIsFinal)
							_HSE_MirrorCanonicalEffectToLlm(ExpansionEffect)
							CommittedEffect := ExpansionEffect
							HSE_LongerNote(Spec, LongerCovered, BufferBeforeFire, BoundaryBeforeFire,
									ExpansionEffect, LongerLetters)
							_HSE_RememberUndo(Spec, BufferBeforeFire, BoundaryBeforeFire, ExpansionEffect,
									CascadeUnits, OutputHost, LongerLetters)
					} finally {
							Critical(_BufferCrit)
					}
		} finally {
				; Reset the prefix watcher buffer synchronously so the post-expansion
				; state is immediately clean. This must happen before the deferred
				; Suppress(false) fires so that PrefixWatcherSuppress(false) does not
				; find a stale buffer and clear it 60 ms later — which would erase the
				; first keystrokes of the next word if the user types quickly.
				if (!TerminalOwnershipTransferred and Fired and IsSet(_ResetPrefixBuffer)) {
						try _ResetPrefixBuffer(true)
				}
				; Release via the same path used to suppress — a single matched pair keeps
				; HSE_Suppressed balanced. The PrefixWatcherSuppress path handles both the
				; prefix-watcher counter and HSE_Suppressed in one call.
				if TerminalOwnershipTransferred {
						; The deferred transaction owns both releases.
				} else if IsSet(PrefixWatcherSuppress) {
						if Fired
								SetTimer((*) => PrefixWatcherSuppress(false), -HSE_SUPPRESS_RELEASE_DELAY_MS)
						else
								PrefixWatcherSuppress(false)
				} else {
						if Fired
								SetTimer((*) => HSE_Suppress(false), -HSE_SUPPRESS_RELEASE_DELAY_MS)
						else
								HSE_Suppress(false)
				}
				; Release the synthetic flag on the same flush window as the suppression
				; — clearing inline would let trailing replacement keystrokes look manual.
				if TerminalOwnershipTransferred {
						; The deferred transaction owns the synthetic marker.
				} else if Fired
						SetTimer((*) => KL_ClearSynthetic(SyntheticOwner),
							-HSE_SUPPRESS_RELEASE_DELAY_MS)
				else
						KL_ClearSynthetic(SyntheticOwner)
		}
		; Reached only when the replacement was actually emitted.
		if IsObject(EntryAction)
				_HSE_ScheduleEntryAction(EntryAction)
		return true
}

; How many typed units of a literal expansion an immediate Backspace may bring
; back, as Linux and macOS do (decision of 2026-11-06): that Backspace means
; « not what I wanted » and restores the trigger. Only literal text is kept: a
; Send-key payload, a dynamic or user-code replacement does not say what it
; typed, and a raw callback never reaches this path.
; @param Spec {Object} The matched Spec.
; @param CascadeUnits {Integer} Typed units a cascade erased beyond the trigger.
; @returns {Integer} The trigger's typed units, 0 when no undo may be kept.
_HSE_UndoTriggerUnits(Spec, CascadeUnits) {
		if HasMethod(Spec.Replacement) or Spec.HasOwnProp("UserCodeGeneration")
				return 0
		if (Spec.HasOwnProp("KeepsUndo") and !Spec.KeepsUndo)
				return 0
		return Spec.Length + CascadeUnits
}

; Which owned output an expansion to Host goes through; its undo takes the same.
; @param Host {Map} An output host receipt.
; @returns {String} "notepad", "terminal" or "atomic".
_HSE_UndoRoute(Host) {
		if OutputHostTakesTextByPaste(Host)
				return "notepad"
		return _HSE_IsTerminalInputHost(Host["Exe"], Host["Title"]) ? "terminal" : "atomic"
}

; Keeps the atomic expansion's undo record (see _HSE_RememberUndoRecord).
; @param Spec {Object} The matched Spec.
; @param BufferBefore {String} HSE_Buffer before the expansion was applied.
; @param BoundaryBefore {Boolean} HSE_StartIsWordBoundary before it.
; @param Effect {Object} The committed canonical effect of HSE_ApplyExpansion.
; @param CascadeUnits {Integer} Typed units a cascade erased beyond the trigger.
; @param OutputHost {Map} The receipt of the window the burst went to.
; @param Letters {Object|String} The letters typed, over a shorter hotstring.
_HSE_RememberUndo(Spec, BufferBefore, BoundaryBefore, Effect, CascadeUnits, OutputHost, Letters := "") {
		_HSE_RememberUndoRecord(_HSE_UndoTriggerUnits(Spec, CascadeUnits), BufferBefore,
				BoundaryBefore, Effect, OutputHost["Hwnd"], "atomic", Letters)
}

; Keeps a committed literal expansion for an immediate Backspace. The atomic
; burst commits on its keystroke; the Notepad and terminal owners commit when
; their output is verified, and their undo goes out through the same owner. The
; typed trigger is read from the buffer the fire erased, so a case-conformed or
; cascaded trigger comes back as typed. The buffer before the trigger and its
; word start come back with it (_HSE_ApplyRestoredBuffer).
; @param TriggerUnits {Integer} The trigger's typed units, 0 for no undo.
; @param BufferBefore {String} HSE_Buffer before the expansion was applied.
; @param BoundaryBefore {Boolean} HSE_StartIsWordBoundary before it.
; @param Effect {Object} The committed canonical effect.
; @param Hwnd {Integer} The window the expansion went to.
; @param Route {String} The owned output: "atomic", "notepad" or "terminal".
; @param Letters {Object|String} Over a shorter hotstring, the letters typed
;   (HSE_LongerPlan), which come back instead of what that one wrote.
_HSE_RememberUndoRecord(TriggerUnits, BufferBefore, BoundaryBefore, Effect, Hwnd, Route, Letters := "") {
		global HSE_Undoable, HSE_Buffer, _PrefixInputContextGeneration, _PrefixFocusedControlToken
		global ScriptInformation
		HSE_Undoable := ""
		if !Effect.HasOwnProp("EndCharText")
				throw Error("An undoable hotstring effect must say which terminator it typed (EndCharText).")
		; hotstrings.backspace_restore_enabled off: the Backspace stays a Backspace.
		if (TriggerUnits < 1 or Effect.ClearAll or Effect.InsertedText == ""
				or !HSE_BackspaceRestoreEnabledCurrent()
				or !IsSet(_PrefixInputContextGeneration) or !IsSet(_PrefixFocusedControlToken))
				return
		Deleted := Effect.DeleteFromEnd
		if IsObject(Letters)
				BufferBefore := Letters.Raw, BoundaryBefore := Letters.Boundary
						, TriggerUnits := Letters.TriggerUnits, Deleted := Letters.Delete
		Start := StrLen(BufferBefore) - Deleted + 1
		if (Start < 1 or TriggerUnits > Deleted)
				return
		Trigger := SubStr(BufferBefore, Start, TriggerUnits)
		MagicKey := (IsSet(ScriptInformation) and ScriptInformation.Has("MagicKey"))
				? ScriptInformation["MagicKey"] : ""
		HSE_Undoable := {
				Trigger: Trigger,
				; What the Backspace types back: the trigger less a final magic key,
				; then the terminator typed after the output (decision of 2026-11-19).
				Restored: HSE_BackspaceRestoredText(Trigger, MagicKey, Effect.EndCharText),
				CommittedTick: A_TickCount,
				; What the buffer held before the trigger, and its word start.
				BufferBeforeTrigger: SubStr(BufferBefore, 1, Start - 1),
				BoundaryBefore: BoundaryBefore ? true : false,
				Typed: Effect.InsertedText,
				IsPrivate: Effect.IsPrivate,
				BufferAfter: HSE_Buffer,
				InputGeneration: _PrefixInputContextGeneration,
				FocusToken: _PrefixFocusedControlToken,
				Hwnd: Hwnd,
				Route: Route
		}
}

; Puts the trigger back for a Backspace pressed right after an expansion. The
; physical Backspace has already reached the application and removed the last
; step of what the expansion typed, so the burst erases what is left of it and
; types the trigger. The trigger comes back without a final magic key and
; followed by the terminator the expansion typed back (HSE_BackspaceRestoredText),
; and the buffer reads the line again, so the trigger key typed next expands at
; once: « adn★ », Backspace, « ★ » gives « ADN » again (decision of 2026-11-20),
; as on macOS and Linux. Only within
; hotstrings.backspace_restore_window_ms of the expansion and while
; hotstrings.backspace_restore_enabled is on: otherwise the Backspace stays the
; application's and deletes the last character. A step is what the focused host
; erases per Backspace: a code point in an EDIT, a whole emoji in a RichEdit or
; Chromium (HSE_BackspaceSegments).
; Any edit, click, focus change or other window in between voids the record, and
; the burst takes the expansion's own output: Notepad's verified editor, the
; terminal's paced capture or the atomic SendInput.
; @param Undo {Object} The record _HSE_RememberUndoRecord kept, already taken.
; @param FocusToken {Integer} The focused control, probed live when unset.
; @param NativeSendFn {Func} The Notepad editor sender, TextSend when unset.
; @param SchedulerFn {Func|0} The terminal owner's scheduler, a timer when 0.
; @param NowTick {Integer} The Backspace's A_TickCount, now when unset.
; @returns {Boolean} True when this function owns the Backspace's buffer effect:
;   the trigger went out or is going out, or a failure left the context reset.
HSE_UndoExpansion(Undo, FocusToken := unset, NativeSendFn := unset, SchedulerFn := 0, NowTick := unset) {
		global HSE_Buffer, _PrefixInputContextGeneration, _PrefixFocusedControlToken
		if !IsObject(Undo) or A_IsSuspended or !IsSet(_PrefixInputContextGeneration)
				return false
		; An erased text (reminder.ahk) keeps its own window, the banner's.
		WindowMs := Undo.HasOwnProp("WindowMs") ? Undo.WindowMs : HSE_BackspaceRestoreWindowMsCurrent()
		if (!HSE_BackspaceRestoreEnabledCurrent() or !HSE_BackspaceRestoreWithinWindow(
				Undo.CommittedTick, IsSet(NowTick) ? NowTick : A_TickCount, WindowMs)) {
				LoggerDebug("HSE", "Undo: the Backspace came after the undo window; it deletes a character.")
				return false
		}
		if !_PrefixEnsureInputContext(FocusToken?)
				return false
		if (HSE_Buffer !== Undo.BufferAfter or _PrefixInputContextGeneration != Undo.InputGeneration
				or _PrefixFocusedControlToken != Undo.FocusToken)
				return false
		Host := OutputHostResolve(_HSE_OutputHostNeedsTitle)
		if !Host["Valid"] or Host["Hwnd"] != Undo.Hwnd or _HSE_UndoRoute(Host) != Undo.Route
				return false
		Family := HSE_BackspaceFamilyOfFocus(Undo.FocusToken, Host["Class"])
		Segments := HSE_BackspaceSegments(Undo.Typed, Family)
		Remaining := Segments.Length
		if (Remaining < 1)
				return false
		; What the physical Backspace left on screen.
		Left := SubStr(Undo.Typed, 1, StrLen(Undo.Typed) - StrLen(Segments[Remaining]))
		LoggerDebug("HSE", "Undo: {1} Backspace step(s) in a {2} host.", Remaining - 1, Family)
		; The repeat key's lone ★ gives nothing back: the physical Backspace
		; already removed the repeated character, which is the whole undo.
		if (Remaining == 1 and Undo.Restored == "") {
				_HSE_ResetUndoContext(true)
				_HSE_ApplyRestoredBuffer(Undo)
				_HSE_LogUndoRestored(Undo)
				return true
		}
		if Undo.Route != "atomic"
				return _HSE_UndoThroughOwner(Undo, Remaining - 1, Left, Host, NativeSendFn?, SchedulerFn)
		Burst := (Remaining > 1 ? "{BackSpace " . (Remaining - 1) . "}" : "")
				. (Undo.Restored != "" ? "{Text}" . Undo.Restored : "")
		Sent := _HSE_SendOwnedBurst(Burst, Undo.IsPrivate, "Undo")
		_HSE_ResetUndoContext(Sent)
		if !Sent
				return true
		_HSE_ApplyRestoredBuffer(Undo)
		_HSE_LogUndoRestored(Undo)
		return true
}

; Sends one atomic edit of the driver's own outside a hotstring's dispatch: an
; expansion's undo, or the erase of a text typed by hand (reminder.ahk). The
; watcher and the metrics hold it as synthetic until its echoes have drained.
; @param Burst {String} The Send string of the whole edit.
; @param IsPrivate {Boolean} Whether its text may not be recorded.
; @param What {String} What the edit is, for the failure log.
; @returns {Boolean} False, logged, when the sender refused or raised.
_HSE_SendOwnedBurst(Burst, IsPrivate, What) {
		global HSE_SUPPRESS_RELEASE_DELAY_MS, _SendHook
		PrefixWatcherSuppress(true)
		SyntheticOwner := 0
		try SyntheticOwner := KL_MarkSynthetic("hotstring", IsPrivate)
		Sent := false
		SendError := ""
		try {
				AtCritical := Critical("On")
				try {
						if _SendHook {
								Hook := _SendHook
								Sent := _SendVerdictSucceeded(Hook("SendFinalResult", Burst, false))
						} else {
								_HSE_SendBurstUnpaced(Burst)
								Sent := true
						}
				} finally Critical(AtCritical)
		} catch as Err {
				SendError := Type(Err)
		} finally {
				SetTimer((*) => PrefixWatcherSuppress(false), -HSE_SUPPRESS_RELEASE_DELAY_MS)
				SetTimer((*) => KL_ClearSynthetic(SyntheticOwner), -HSE_SUPPRESS_RELEASE_DELAY_MS)
		}
		if !Sent
				LoggerError("HSE", "{1}: the edit was not sent ({2}); the context is reset.", What,
						SendError != "" ? SendError : "send refused")
		return Sent
}

; Starts a new input context for the undo: the preview, the last sent
; characters and the AI context no longer describe the line. A failed or
; partial send leaves it unknown; a restore that went out then gives the
; hotstring buffer the restored line (_HSE_ApplyRestoredBuffer).
; @param KnownBoundary {Boolean} Whether the caret's left context is known.
_HSE_ResetUndoContext(KnownBoundary) {
		global _PrefixFocusedControlToken
		; The text the undo erased is no last word, in the buffer or out of it.
		TypedWord_Restored()
		_PrefixInvalidateInputContext(_PrefixFocusedControlToken, KnownBoundary ? true : false, , "gone")
		_LSCResetFrom([])
		if IsSet(LLM_Bridge_OnUnknownEdit)
				try LLM_Bridge_OnUnknownEdit("Backspace undo")
}

; Gives the hotstring buffer what the line reads after the undo: the buffer
; before the trigger, then the restored text, from the word start the trigger
; was typed at. A restored terminator ends the word, and deleting it leaves the
; trigger for the next terminator to fire; a word-start rule typed after a
; trigger restored without one continues that word (« pk★ », Backspace,
; « adn » and Space stays « pkadn »). The caller holds the context current.
; @param Undo {Object} The record, already taken.
_HSE_ApplyRestoredBuffer(Undo) {
		global HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart, HSE_FinalNoOpPending
		PreviousCritical := Critical("On")
		try {
				HSE_Buffer := Undo.BufferBeforeTrigger . Undo.Restored
				HSE_StartIsWordBoundary := Undo.BoundaryBefore
				HSE_StartIsLineStart := false
				HSE_FinalNoOpPending := false
				_HSE_TrimBufferToCapacity()
				_PrefixSetBuffer(_PrefixWordTail(HSE_Buffer))
				if IsSet(TypographyLayer_Undone)
						TypographyLayer_Undone(Undo.Restored)
		} finally Critical(PreviousCritical)
		if Undo.HasOwnProp("OnUndone")
				Undo.OnUndone.Call()
		; The restored characters are the last ones sent, stamped now: the time
		; gate of a trigger typed again (« ★ » after « adn ») measures from them,
		; as it measures from the letters when the trigger is typed.
		Tail := _TextTailWithinUnits(HSE_Buffer, _HSE_UNDO_LSC_UNITS)
		Position := 1
		while Position <= StrLen(Tail) {
				Units := (Ord(SubStr(Tail, Position, 1)) >= 0xD800 and Ord(SubStr(Tail, Position, 1)) <= 0xDBFF) ? 2 : 1
				UpdateLastSentCharacter(SubStr(Tail, Position, Units))
				Position += Units
		}
}

; Sends the undo through Notepad's verified editor. The physical Backspace may
; reach the document after the request: the editor then still shows the last
; typed character and refuses before any change. The same request is asked
; again within [debounce] notepad_undo_settle_ms, while the keyboard capture
; holds the later keys; an effect the editor could not verify is never retried.
; @param SendFn {Func} The native text sender.
; @param Owner {Map} The undo's Notepad owner.
; @param Started {Integer} A_TickCount of the first request.
_HSE_UndoNativeSend(SendFn, Owner, Started, Text, Opts, Callback) {
		SendFn.Call(Text, Opts,
				_HSE_UndoNativeSettled.Bind(SendFn, Owner, Started, Text, Opts, Callback))
}

_HSE_UndoNativeSettled(SendFn, Owner, Started, Text, Opts, Callback, Ok, Message := "") {
		if (!Ok && Owner["Pending"] && !Owner["Committed"] && !Owner.Get("Recovered", false)
				&& A_TickCount - Started < TimingsGet("debounce", "notepad_undo_settle_ms")) {
				SetTimer(_HSE_UndoNativeSend.Bind(SendFn, Owner, Started, Text, Opts, Callback),
						-TimingsGet("debounce", "notepad_undo_retry_ms"))
				return
		}
		Callback.Call(Ok, Message)
}

; The undo's Notepad commit: it publishes no expansion, its context being reset
; already, and only claims the verified output for the same owner and context.
; @returns {Func} The success log, run after the transaction.
_HSE_CommitUndoNotepadOwner(Owner, Undo) {
		if !A_IsCritical
				throw Error("The Notepad undo commit requires a Critical transaction.")
		if Owner["CompletionClaimed"] || Owner["Committed"] || !_HSE_NotepadOwnerIsCurrent(Owner)
				throw Error("The Notepad undo commit lost its owner or its context.")
		Owner["Committed"] := true
		_HSE_ApplyRestoredBuffer(Undo)
		return _HSE_LogUndoRestored.Bind(Undo)
}

; The undo's terminal commit: the paced burst went out, and the line reads the
; restored text while nothing changed the reset context since the undo began.
; @param Undo {Object} The record, already taken.
; @param Owner {Map} The undo's terminal owner.
_HSE_CommitUndoTerminalOwner(Undo, Owner, *) {
		global HSE_Buffer, _PrefixInputContextGeneration
		if (_PrefixInputContextGeneration == Owner["InputGeneration"] and HSE_Buffer == Owner["BufferSnapshot"])
				_HSE_ApplyRestoredBuffer(Undo)
		_HSE_LogUndoRestored(Undo)
}

_HSE_LogUndoRestored(Undo) {
		if Undo.IsPrivate
				LoggerInfo("HSE", "Undo: restored a private trigger (content withheld).")
		else
				LoggerInfo("HSE", "Undo: restored the trigger ({1} char(s)).", _TextCodepointLength(Undo.Restored))
}

; Sends the undo through the Notepad editor or the terminal capture, as the
; expansion went. The context is reset first, so each owner admits its output
; against that reset context: a key typed meanwhile revokes it, and a refusal
; leaves the line unknown as a failed atomic undo does.
; @param Undo {Object} The record, already taken.
; @param Erased {Integer} Backspace steps of the expansion still on screen.
; @param Left {String} The expansion's text still on screen.
; @param Host {Map} The output host the undo was admitted on.
; @param NativeSendFn {Func} The Notepad editor sender, TextSend when unset.
; @param SchedulerFn {Func|0} The terminal owner's scheduler, a timer when 0.
; @returns {Boolean} Always true: the Backspace's buffer effect is the reset.
_HSE_UndoThroughOwner(Undo, Erased, Left, Host, NativeSendFn := unset, SchedulerFn := 0) {
		global _HSE_TerminalOwnerSerial, HSE_Buffer, HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration
		global _PrefixInputContextGeneration, _PrefixDeferredGeneration, _PrefixContentGeneration
		global _SendHook
		; The Notepad editor replaces the exact text, counted in code points; the
		; terminal types one Backspace per step.
		Owner := Map("Id", ++_HSE_TerminalOwnerSerial, "Pending", true, "UndoRestore", true,
			"Backspaces", Undo.Route == "notepad" ? _TextCodepointLength(Left) : Erased,
			"EraseUnits", 0, "DeletedText", Left,
			"PlainInsertedText", Undo.Restored, "SendPayload", "{Text}" . Undo.Restored,
			"EndCharPart", "", "OnlyText", true, "TrailingText", "", "TrailingChars", [],
			"Hwnd", Host["Hwnd"], "Pid", Host["Pid"], "IsPrivate", Undo.IsPrivate, "Port", 0)
		if Undo.Route == "notepad" {
			for Name, Value in Map("NativeLiteral", true, "FinalSucceeded", false, "Committed", false,
					"CompletionClaimed", false, "OutputOwnershipReleased", false,
					"FinalizerClaimed", false, "CaptureAdmitted", false)
				Owner[Name] := Value
			Owner["CommitFn"] := _HSE_CommitUndoNotepadOwner.Bind(Owner, Undo)
		} else {
			Hook := _SendHook
			Owner["DelayMs"] := TimingsGet("debounce", "terminal_hotstring_key_delay_ms")
			Owner["EmitFn"] := Hook ? (Payload) => Hook("SendTerminalResult", Payload, false) : 0
			Owner["DelayFn"] := 0
			Owner["CommitFn"] := _HSE_CommitUndoTerminalOwner.Bind(Undo)
		}
		; From here the owner holds both releases, as for the expansion.
		PrefixWatcherSuppress(true)
		Owner["SyntheticOwner"] := 0
		try Owner["SyntheticOwner"] := KL_MarkSynthetic("hotstring", Undo.IsPrivate)
		_HSE_ResetUndoContext(true)
		Owner["BufferSnapshot"] := HSE_Buffer
		Owner["RegistryGeneration"] := HSE_RegistryGeneration
		Owner["DecisionGeneration"] := HSE_RuntimeDecisionGeneration
		Owner["InputGeneration"] := _PrefixInputContextGeneration
		Owner["ContentGeneration"] := _PrefixContentGeneration
		Owner["LifecycleGeneration"] := _PrefixDeferredGeneration
		; Each owner logs its own refusal of a Notepad output.
		if Undo.Route == "notepad" {
			SendFn := IsSet(NativeSendFn) ? NativeSendFn : TextSend
			try _HSE_BeginOwnedNotepadTransaction(Owner,
				_HSE_UndoNativeSend.Bind(SendFn, Owner, A_TickCount))
			return true
		}
		try Begun := _HSE_BeginOwnedTerminalTransaction(Owner, SchedulerFn)
		catch
			Begun := false
		if !Begun
			LoggerError("HSE", "Undo: the terminal output refused the restoration; the context is reset.")
		return true
}
