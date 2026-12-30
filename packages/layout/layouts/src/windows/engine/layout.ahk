; layouts/engine/layout.ahk

; ==============================================================================
; MODULE: Layout
; DESCRIPTION:
; Registers all physical key remappings of the Ergopti keyboard layout: the
; base layer, Shift, CapsLock, AltGr/ShiftAltGr and Control variants, and the
; dead-key state machine. What each key types is read from the Ergopti
; .keylayout (registry/ergopti.ahk); this file owns the hotkeys.
; ==============================================================================

#Include %A_LineFile%\..\..\..\_generated\config_keys.ahk





; ================================
; ================================
; ======= 1/ LAYOUT TABLES =======
; ================================
; ================================

; Every character below comes from the Ergopti .keylayout the driver ships
; (the layout registry folder), read once here, before any layer registers and
; before the hotstrings use the circumflex table (registry/ergopti.ahk).
ErgoptiLayout_Init(LayoutRegistry_BundledDir())





; ============================
; ============================
; ======= 2/ UTILITIES =======
; ============================
; ============================

global InDeadKeySequence := false

DeadKey(Mapping) {
	global InDeadKeySequence
	; "Pause = tout eteint" invariant: a live InputHook bypasses native Suspend,
	; so guard the dead-key state machine here. Without this, a dead-key keypress
	; that slips through while the driver is paused would still arm the InputHook
	; and capture/remap the user's next physical key (deadkey-inputhook-no-timeout-no-suspend-guard).
	if A_IsSuspended
		return
	EntryCritical := Critical("On")
	try {
		if InDeadKeySequence
			return
		InDeadKeySequence := true
	} finally Critical(EntryCritical)
	try {
		; Callers dispatch dead keys from inside Critical("On") (LayerDispatch's
		; SerializeSymbols path, AltGrShiftDispatch's unconditional wrap) so their
		; own SendEvent-based emits serialize against neighboring remapped keys.
		; ih.Wait() below is a blocking, message-pumping wait with up to a 2s
		; timeout ("L2 E C T2") -- running THAT under Critical stalls the ENTIRE AHK
		; message pump (every hotkey/timer in the process) for up to 2 seconds on
		; every CapsLock dead-key press, not just this key
		; (deadkey-wait-under-critical-stalls-pump). Release Critical for the wait
		; and restore whatever the caller had in a finally, so the final emit
		; below still serializes exactly as the caller intended.
		_AtCrit := Critical("Off")
		try {
			NamedKeys := "{F1}{F2}{F3}{F4}{F5}{F6}{F7}{F8}{F9}{F10}{F11}{F12}{Left}{Right}{Up}{Down}{Home}{End}{PgUp}{PgDn}{Insert}{Numlock}{PrintScreen}{Pause}{Enter}{BackSpace}{Delete}"
			ih := InputHook("L2 E C T2", _SIHO_ScalarEndKeys() . NamedKeys)
			; Ending controls are replayed below. Suppress these exact keys,
			; leaving non-ending native controls and modifiers visible.
			ih.KeyOpt(NamedKeys, "S")
			OwnerToken := SIHO_StartOwned(ih, "dead-key", true)
			if !OwnerToken
				return
			try {
				ih.Wait()
			} finally {
				CaptureSettled := SIHO_StopOwned(OwnerToken, ih)
			}
		} finally {
			Critical(_AtCrit)
		}
		; A live InputHook bypasses native Suspend, so a pause can land DURING Wait().
		; If the driver was paused mid-sequence, emit nothing — « pause = tout eteint »
		; (deadkey-inputhook-post-wait-suspend-leak). The exact owner acknowledgment
		; also rejects a pause which resumed before this older Wait unwound.
		if !CaptureSettled || A_IsSuspended
			return
		Capture := _SIHO_ReadScalar(ih, NamedKeys)
		if Capture.Reason != ""
			LoggerWarn("DeadKey", "Discarded invalid scalar capture ({1}).", Capture.Reason)
		if Capture.Kind == "invalid"
			return
		; Expiry cancels the pending dead key, like a pause: nothing is typed
		; and nothing composes later (maintainer decision, dead-key lifecycle).
		if Capture.Kind == "timeout"
			return
		for Output in DeadKeyOutputs(Mapping, Capture.Text)
			SendNewResult(Output)
		; Re-send EndKeys (Enter, BackSpace, Delete) consumed by the InputHook.
		; Without the "V" option the hook swallows them; the user's newline,
		; delete or erase would disappear silently after a dead-key sequence.
		; The modifiers held with it are replayed too (OSW-001): Ctrl+Backspace
		; must still erase a word, not one character.
		if Capture.Kind == "control" {
			CapturedPrefix := ""
			for Symbol in ["^", "!", "+", "#"] {
				if InStr(ih.EndMods, Symbol)
					CapturedPrefix .= Symbol
			}
			SendNewResult(CapturedPrefix . "{" . Capture.Name . "}", False, False)
		}
	} finally {
		InDeadKeySequence := false
	}
}

UpdateLastSentCharacter(Character) {
	; Ring-buffer push is O(1) and does not reallocate past boot — see
	; ``_LSCPush`` in hotstrings/engine/matcher/send.ahk, which also owns the
	; timestamp write (AppState_TouchLastSentKey).
	_LSCPush(Character)
	AppState_TouchLastSentKey(Character)
	; Every emit that reached the screen passes here (layers, AltGr, dead keys,
	; the shifted digit row, a hotstring's last character), much of it invisible
	; to the auto-off InputHook: a checked delimiter ends CapsWord as if typed.
	; Key names ("Space", "LControl") hold no delimiter character.
	if IsSet(CapsWordAutoOffObserveOutput)
		CapsWordAutoOffObserveOutput(Character)
}

; Serialized remap emit — the callback every remapped key fires. SendMode is
; "Event" globally (cascade relies on it), so each key re-sends its char via a
; NON-atomic, interruptible SendEvent. Without serialization two fast keys can
; start overlapping remap threads (A_MaxThreads is high; #MaxThreadsPerHotkey only
; blocks re-entry of the SAME key) whose SendEvent injections interleave in the
; single OS input queue and emit out of order (e.g. "comme" -> "cmooe"), and can
; likewise splice into an in-flight hotstring expansion. Critical("On") makes this
; callback uninterruptible, so AHK cannot start the NEXT key's remap (nor the
; render/suppress timers, nor the watcher OnChar) until this SendEvent has fully
; drained — restoring strict per-key ordering. Same SendEvent semantics
; (``{Blind}`` / AltGr / modifiers unchanged); only ordering is enforced. There is
; NO Sleep on this path, so Critical's guarantee holds (a Sleep would yield it).
; It stays a SendEvent rather than a SendInput on purpose. Measured on the live
; driver (2026-10-23, several hundred keystrokes, SetKeyDelay 0): mean 2.1 to
; 2.6 ms and worst 5.7 ms per emitted key, so SendInput could gain about 2 ms a
; key, below what typing can feel. Against that, this emit is the only trace of
; the key its level-2 hotkey suppresses and must reach the prefix watcher in
; order, {Blind} and AltGr/Kana modifier handling are those of the hook path,
; every SendInput reinstalls AutoHotkey's hook in front of the native owner, and
; with another AutoHotkey hook it falls back to SendEvent anyway. A hotstring's
; own output is the opposite case and already a SendInput (see
; project-hotstring-output-is-final in {ergoptia.docs}/memory/windows-ahk.md).
; Profiled because this is the FIRST stage of every remapped keystroke and the
; only one that had no segment at all: an "OnChar" line that looked slow could
; equally have been a slow SendEvent that had already finished before OnChar
; started, and nothing in the log distinguished the two. Two QPC reads, and the
; WARNING path only runs above the 5 ms floor. LoggerWarn queues the line rather
; than writing it, so the Critical section below never performs file I/O.
_RemapEmit(SendStr, KeyChar, *) {
	; This driver's own Send triggers none of its hotkeys: our windows' own chord
	; is asked for here (diagnostics/ui/report_shortcut.ahk).
	if ReportShortcut_Claims(SendStr)
		return
	_hpEmit := HotPath_Now()
	Critical("On")
	SendEvent(SendStr)
	if _EmitReachedScreen()
		UpdateLastSentCharacter(KeyChar)
	HotPath_LogIfSlow("RemapEmit", _hpEmit)
}

; False while a dead-key InputHook is armed. That hook runs with VisibleText at
; its default (off), so it CONSUMES the character an emit just produced — the
; character never reaches the screen, and DeadKey emits the composed result
; instead once the hook stops.
;
; Measured, not assumed: a probe registered a hotkey exactly like the remap
; hotkeys (InputLevel 2), armed an InputHook with DeadKey's own "L1 T2" shape,
; and injected one key. The hotkey FIRED, the hook captured the character the
; hotkey had emitted, and the focused edit control received nothing.
;
; Advancing the ring here therefore recorded a character the user never saw, and
; DeadKey then pushed the composed character as well — two entries for one
; visible character. Everything downstream that reads the ring as "what is on
; screen" was consequently off by one during and just after a composition: the
; roll handlers, the quote/hashtag guards and the time-gated hotstring lookups.
;
; This is the same rule SendNewResult already applies when its send throws — a
; character that did not reach the application must not advance the ring. The
; check is on live HOOK ownership, not on InDeadKeySequence: DeadKey unregisters
; the hook before emitting its own result but leaves the sequence flag set until
; afterwards, so gating on the flag would suppress the push for the one character
; that IS visible. DeadKey and OneShotShift use the shared ownership registry;
; the two remaining singleton hooks are listed below. All four are suppressive
; and consume an emitted character in exactly the same way.
;
; The magic-key editor is suppressive too: its ``InputHook("L1 I")`` captures
; one remapped output for the editor instead of letting it reach the application.
;
; Enumerated in the entry's pre-pump block rather than as a chain of ors so a
; personal hotkey can emit safely before this module's auto-execute position,
; and so the regression test can require every _*InputHook global in the driver
; to appear in the registry.

; Capture hooks that deliberately do NOT suppress, listed so every hook in the
; driver is accounted for in exactly one of the two sets and a new one cannot
; quietly default to "harmless". The prefix watcher is armed "V L0 I1": the V
; makes its text VISIBLE, so it observes the keystream instead of eating it, and
; a character it sees still reaches the application. Adding it to the set above
; would suppress every ring push for the entire life of the driver.
; The expansion burst captures (_HSE_BurstInputHook) hold the physical keys
; struck during a burst and type them again after it, but their input level lets
; every emit through (they are sent below it), and a key a remap hotkey consumes
; is never collected: no emitted character is eaten. Its global keeps the
; reused capture objects, so in the set above it would also gate every push.
global _EMIT_NONSUPPRESSING_HOOKS := ["_PrefixInputHook", "_HSE_BurstInputHook"]

_EmitReachedScreen() {
	global _EMIT_SUPPRESSING_HOOKS
	if SIHO_HasActive()
		return false
	for HookName in _EMIT_SUPPRESSING_HOOKS {
		; Read through the global namespace: these hooks live in four different
		; modules and only one of them is this file's own.
		if !IsSet(%HookName%)
			continue
		if (%HookName% != "")
			return false
	}
	return true
}

; Win + remapped-L locks the workstation. Locking is a focus-destroying,
; context-unknown event (like a mouse click or Ctrl+V), so it must reset the
; hotstring feed and prefix buffer — otherwise the pre-lock word context would
; still abut the cursor after unlock and mis-/non-fire the first word typed
; (win-l-lock-no-watcher-reset). No character is emitted (the OS lock screen
; eats the key), so we intentionally do NOT push 'l' into the last-sent ring.
; Critical("On") routes this through the same serialized emit contract as
; _RemapEmit so it cannot reorder relative to a neighboring remap, and the two
; statements are explicit lines so a refactor cannot silently drop one
; (lock-workstation-lambda-implicit-concat).
_LockWorkstationEmit(*) {
	Critical("On")
	DllCall("LockWorkStation")
	; IsPhysical=true. Locking is a real, user-initiated event, but the default
	; false makes HSE_FeedReset a NO-OP whenever HSE_Suppressed is non-zero —
	; that is, whenever Win+L lands inside the ~60 ms post-expansion suppress
	; window, which is exactly when a lock is most likely to follow a burst of
	; typing. The preview was wiped unconditionally on the line below, so the
	; two buffers ended up disagreeing across the lock: stale left-context
	; survived unlock and the first expansion afterwards backspaced into
	; unrelated text. Every other genuinely-physical reset site passes true for
	; the same reason.
	HSE_FeedReset(false, true)
	if IsSet(_ResetPrefixBuffer)
		_ResetPrefixBuffer()
}

; The plain press of a remapped key: held for as long as the physical key is,
; on the system layout's key that types the character (« Touches de jeu »,
; layouts/engine/keylayout/game_keys.ahk), so a game reads a real key it can
; bind and hold. A character the system layout cannot type as the hand holds
; keeps the serialized emit.
_RemapHeldEmit(ScanCode, SendStr, KeyChar, *) {
	Critical("On")
	if !GameKeys_TryHold(ScanCode, KeyChar)
		_RemapEmit(SendStr, KeyChar)
}

; A Ctrl or Alt chord of a remapped key: the keyboard slot set on it, else the layout's.
_RemapChordEmit(Variant, SendStr, KeyChar, *) {
	if !KeyboardShortcutRunLayoutChord(Variant)
		_RemapEmit(SendStr, KeyChar)
}

; The Win layout-fallback admission of a remapped key, one identity per scan: a
; later producer of the same key passes it to StarSlotRecordLayoutFallback to
; replace the earlier callback.
_RemapWinCriterion(ScanCode) {
	static WinCriteria := Map()
	if !WinCriteria.Has(ScanCode)
		WinCriteria[ScanCode] := (*) => LayoutEmulationIsOn() && !_LayoutRowPassthroughCriterion(ScanCode, "#" . ScanCode)
	return WinCriteria[ScanCode]
}

; The modified presses of an accented key send the letter its shortcut picks,
; else the one the layout defines (ErgoptiShortcutLetter), read at each press
; so a letter picker applies live; before, the letter was baked in at
; registration and each pick reloaded the driver (menu-live-apply-2026-12-09).
_RemapHeldLetterEmit(ScanCode, Feature, LayoutLetter, *) {
	Letter := ErgoptiShortcutLetter(Feature, LayoutLetter)
	_RemapHeldEmit(ScanCode, "{Blind}" . Letter, Letter)
}

_RemapChordLetterEmit(Variant, Modifier, Feature, LayoutLetter, *) {
	Letter := ErgoptiShortcutLetter(Feature, LayoutLetter)
	_RemapChordEmit(Variant, Modifier . Letter, Letter)
}

_RemapLetterEmit(Modifier, Feature, LayoutLetter, *) {
	Letter := ErgoptiShortcutLetter(Feature, LayoutLetter)
	_RemapEmit(Modifier . Letter, Letter)
}

; Registers a remapped key.
; @param ScanCode {String} "SCxxx".
; @param Character {String} What its modified presses send; for an accented key,
;   the letter its shortcut picks at registration.
; @param AlternativeCharacter {String} What its plain press types, or "".
; @param Feature {String} The accented key's shortcut id, or "": its modified
;   presses then read the picked letter at each press.
; @param HotkeyFn {Func} Creates each variant: the built-in emulation's owner
;   (LayoutEmulationHotkey) at boot, which records it for the live switch.
RemapKey(ScanCode, Character, AlternativeCharacter := "", Feature := "", HotkeyFn := Hotkey) {
	global RemappedList
	InputLevel := "I2"
	; An accented key's chords send the layout's letter while none is picked.
	Fallback := Feature != "" ? AccentedShortcutLayoutLetter(Feature) : AlternativeCharacter

	HotkeyFn.Call(
		"*" ScanCode,
		Feature != "" ? _RemapHeldLetterEmit.Bind(ScanCode, Feature, Fallback)
			: _RemapHeldEmit.Bind(ScanCode, "{Blind}" Character, Character),
		InputLevel
	)

	RemappedList[Character] := ScanCode
	if (Feature != "")
		ErgoptiShortcutKeyRecord(Feature, ScanCode, Character, Fallback)
	if AlternativeCharacter != "" {
		HotkeyFn.Call(
			ScanCode,
			_RemapHeldEmit.Bind(ScanCode, "{Text}" . AlternativeCharacter, AlternativeCharacter),
			InputLevel
		)
	}

	; In theory, * and {Blind} should be sufficient, but it isn't the case when we define custom hotkeys in next sections
	; For example, a new hotkey for ^b leads to ^t giving ^b in QWERTY
	; The same happens for Win shortcuts, where we can get the shortcut on the QWERTY layer and not emulated Ergopti layer
	; A keyboard slot on the same chord asks here: it cannot take a variant the
	; layout owns (KeyboardShortcutsBindAll).
	; Each chord is its own exact variant, chosen by the hook with the modifiers
	; held at key-down: under the wildcard above, Ctrl+Shift sent {Blind} with the
	; modifiers held when the thread ran, after a keyboard macro had already let
	; its Ctrl go, and typed « V » for Ctrl+Shift+V (macro-ctrl-shift-v).
	global LAYOUT_REMAP_CHORD_PREFIXES
	for Prefix in LAYOUT_REMAP_CHORD_PREFIXES {
		HotkeyFn.Call(
			Prefix ScanCode,
			Feature != "" ? _RemapChordLetterEmit.Bind(Prefix . StrUpper(ScanCode), Prefix, Feature, Fallback)
				: _RemapChordEmit.Bind(Prefix . StrUpper(ScanCode), Prefix Character, Character),
			SubStr(Prefix, 1, 1) == "!" ? "I3" : InputLevel ; Alt needs to be higher to keep the Alt shortcuts
		)
	}
	; Win variants share a broker, so the earlier row passthrough cannot win
	; their arbitration. Keep the same live row admission and magic exception
	; on this fallback without withdrawing independent shortcut assignments.
	; The magic-key producer may register this scan again: retain one context
	; identity so its later callback replaces the earlier layout fallback.
	StarSlotRecordLayoutFallback(ScanCode, Feature != "" ? _RemapLetterEmit.Bind("#", Feature, Fallback)
		: Character == "l" ? _LockWorkstationEmit
		: _RemapEmit.Bind("#" Character, Character), _RemapWinCriterion(ScanCode))
}

; Per-process UIA selection result caches.
; Avoids repeated synchronous COM round-trips on the keyboard thread for
; every wrap-symbol keystroke (uia-selection-query-on-hot-path /
; uia-selection-blocks-keyboard-thread).
;
; _UIA_NO_TP_CACHE: when IsTextPatternAvailable returns false for a process,
; cache the miss so subsequent symbol keystrokes skip UIA.GetFocusedElement()
; entirely for _UIA_NO_TP_TTL_MS.  Covers apps (games, custom win32 controls)
; that never expose TextPattern — previously those paid the full COM cost on
; every wrap-eligible keystroke.
global _UIA_NO_TP_CACHE := Map()  ; ProcessName → expiry tick (no TextPattern)

; 30 s: generous re-probe window; reset automatically when the active app changes.
_UIA_NO_TP_TTL_MS     := 30000
; Returns the currently selected text via UIA TextPattern, or "" when:
; - UIA is unavailable
; - the focused element does not support TextPattern
; - nothing is selected (degenerate/empty range)
; - the selection is all blank lines (caller usually wants to skip wrapping)
; - we are in an Electron app (VSCode etc.) where UIA TextPattern is unreliable
;
; A selection is a short-lived capability, not plain text.  Bind it to the
; foreground window and capture time, then consume it once; otherwise a poll
; can wrap text after focus/selection already changed.
global _UIA_SelectionCache := 0
global UIA_SELECTION_MAX_AGE_MS := 750
global _UIA_SelectionPollTimer := unset
; Never start a COM/UIA round-trip while the user is actively typing. The timer
; shares AHK's only message thread with the keyboard hook; a probe is useful
; only after a selection gesture has settled, not between successive keys.
global UIA_SELECTION_IDLE_REQUIRED_MS := 250
; A provider that exhausts the killable worker deadline is not retried on every
; idle tick. The focus/input gates still release immediately for another app.
global _UIA_WORKER_BACKOFF_CACHE := Map()

; Inputs of the last selection decision. A selection cannot appear unless the
; FOCUS moved or the user touched the input stream, so a probe whose inputs are
; identical to the previous one can only produce the previous answer. This also
; covers a definitive local refusal: when the output-host receipt is unavailable
; or Code is foreground, there is no safe UIA target to probe. Retrying that
; metadata read every 500 ms on an unchanged idle window only repeats the same
; failed OS query. Skipping those removed the bulk of the round trips on an idle
; machine (~80 % of ticks exceeded the 5 ms hot-path threshold before this gate).
; 0 means "no decision yet".
global _UIA_LastProbeHwnd := 0
global _UIA_LastProbeIdleEpoch := 0

_UIA_CurrentInputEpoch() {
	return KS_GetPhysicalInputEpoch()
}

_UIA_CurrentSelectionContext(ProcName := "") {
	Hwnd := WIGetForegroundHwnd()
	Control := WIGetFocusedControlToken()
	if !Hwnd || !Control
		return 0
	return Map(
		"Hwnd", Hwnd,
		"Control", Control,
		"InputEpoch", _UIA_CurrentInputEpoch(),
		"ProcName", ProcName
	)
}

_UIA_OnSelectionWorkerTerminal(Status, Context, Result) {
	global _UIA_SelectionCache, _UIA_NO_TP_CACHE, _UIA_NO_TP_TTL_MS
	global _UIA_WORKER_BACKOFF_CACHE, UIASW_DEADLINE_MS
	LogKind := ""
	LogDetail := ""
	; Validate text before entering Critical so even a maximum-sized provider
	; result cannot extend the input-ownership transaction with a regex scan.
	PublishableText := ""
	if (Status = "ok" && Result is Map) {
		CandidateText := Result.Get("Text", "")
		if CandidateText != "" && !RegExMatch(CandidateText, "^(\r\n|\r|\n)+$")
			PublishableText := CandidateText
	} else if (Status = "failed") {
		LogDetail := (Result is Map)
			? Result.Get("Error", Result.Get("Text", "unknown worker failure"))
			: "unknown worker failure"
	}

	; A keyboard/InputHook callback can interrupt an OnMessage callback. Context
	; validation and cache publication therefore form one short transaction:
	; otherwise a physical character can clear the old cache after the live check,
	; then this callback resumes and republishes a selection from the old epoch.
	PreviousCritical := A_IsCritical
	Critical("On")
	try {
		if A_IsSuspended {
			_UIA_SelectionCache := 0
		} else if (Status = "timeout") {
			_UIA_WORKER_BACKOFF_CACHE[Context["ProcName"]] := {
				Tick: A_TickCount,
				DurationMs: _UIA_NO_TP_TTL_MS
			}
			_UIA_SelectionCache := 0
			LogKind := "timeout"
		} else if (Status = "failed") {
			_UIA_SelectionCache := 0
			LogKind := "failed"
		} else if (Status = "canceled") {
			_UIA_SelectionCache := 0
		} else {
			Live := _UIA_CurrentSelectionContext(Context["ProcName"])
			if !(Live is Map) || !(Result is Map)
				|| !UIASW_ContextMatches(Context, Result, Live) {
				_UIA_SelectionCache := 0
			} else if (Status = "no_text_pattern") {
				_UIA_NO_TP_CACHE[Context["ProcName"]] := {
					Tick: A_TickCount,
					DurationMs: _UIA_NO_TP_TTL_MS
				}
				_UIA_SelectionCache := 0
			} else if (Status != "ok" || PublishableText = "") {
				_UIA_SelectionCache := 0
			} else {
				_UIA_SelectionCache := {
					Text: PublishableText,
					Hwnd: Context["Hwnd"],
					Control: Context["Control"],
					InputEpoch: Context["InputEpoch"],
					CapturedAt: A_TickCount,
					Consumed: false
				}
			}
		}
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}

	; File/log sinks never run inside the keyboard-ownership transaction.
	; A provider slower than the deadline is the case the deadline and the backoff
	; exist for, so it is INFO and names the application that was backed off; a
	; worker that failed outright still warns.
	if (LogKind = "timeout") {
		try LoggerInfo("Layout", "UIA selection worker exceeded its {1} ms deadline; the provider of '{2}' is backed off for {3} ms.",
			UIASW_DEADLINE_MS, Context["ProcName"], _UIA_NO_TP_TTL_MS)
	} else if (LogKind = "failed") {
		try LoggerWarn("Layout", "UIA selection worker failed: {1}", LogDetail)
	}
}

; The repeating tick performs only cheap state gates and one PostMessage. Every
; UIA/COM hop lives in the disposable worker process; its 60 ms owner timer can
; terminate a call already in progress instead of checking a budget after it.
_UIA_SelectionPollTick() {
	global _UIA_SelectionCache, _UIA_NO_TP_CACHE, _UIA_NO_TP_TTL_MS
	global _UIA_WORKER_BACKOFF_CACHE, UIA_SELECTION_IDLE_REQUIRED_MS
	global _DriverBootPhase
	global _UIA_LastProbeHwnd, _UIA_LastProbeIdleEpoch
	; No UIA/COM work before the driver is ready. This timer is armed at include
	; position, so without this gate it fires several times during the multi-second
	; RegisterAllHotstrings boot phase — each tick doing out-of-proc STA COM round-trips
	; that pump messages and preempt the auto-execute registration thread (the
	; no-timers-armed-mid-boot policy). It also keeps the Features read below out of the
	; pre-ready window, where a Map-shape drift would throw into the fatal error net.
	; Fails CLOSED on an unset phase. The previous form passed through when
	; _DriverBootPhase was unset, which is the opposite of the guarantee the
	; comment above states. Not reachable in production — Ergoptia.ahk seeds
	; the phase before any include — but the polarity should match the claim.
	if (!IsSet(_DriverBootPhase) || _DriverBootPhase != "ready")
		return
    ; SetTimer bypasses native Suspend. Retire an in-flight worker as well as
    ; clearing its cache; otherwise the detached process continues during pause.
	if A_IsSuspended {
		_UIA_SelectionCache := 0
		UIASW_Stop("canceled")
		return
	}
    ; The ONLY consumer of the cache is WrapTextIfSelected, gated on this flag.
    ; When the wrap feature is off, skip the COM round-trip entirely so non-users
    ; never pay the per-tick cost or the large-selection keyboard-thread stall
    ; risk (uia-poll-bypasses-suspend).
    if (!Features.Has("shortcuts") || !Features["shortcuts"].Has(ConfigLeaf.WRAP_TEXT_IF_SELECTED) || !Features["shortcuts"][ConfigLeaf.WRAP_TEXT_IF_SELECTED]) {
		_UIA_SelectionCache := 0
        return
    }
    ; Do not clear an existing short-lived snapshot here: a wrapping symbol can
    ; be the very next physical key after the selection gesture. We simply skip
    ; starting new COM work until the input stream has been quiet long enough.
    if (A_TimeIdlePhysical < UIA_SELECTION_IDLE_REQUIRED_MS)
        return
	; Nothing can have changed since the last probe unless the FOCUS moved or the
    ; user touched the input stream, and a selection cannot appear without one of
    ; those. So once a probe has answered "no selection" for this window, repeating
    ; it every 500 ms on an idle machine buys nothing and costs a cross-process COM
    ; round trip on the thread that dispatches keystrokes. Measured over one
    ; 31-minute session before this gate: 2993 round trips exceeded 5 ms, mean
    ; 14.3 ms, worst 301.0 ms — past Windows' ~300 ms LowLevelHooksTimeout, where
    ; the keystroke is delivered WITHOUT the hook's verdict.
    ;
    ; The skip is released by either signal, so correctness is preserved: making a
    ; selection IS physical input, which resets A_TimeIdlePhysical and therefore
    ; the epoch below. It only suppresses probes whose inputs are provably
    ; identical to the previous one.
	ActiveHwnd := WIGetForegroundHwnd()
    ; A_TimeIdlePhysical counts DOWN from the last input, so the moment of that
    ; input is what identifies the input stream's state, not the idle time itself.
	IdleEpoch := _UIA_CurrentInputEpoch()
	if (_UIA_LastProbeHwnd == ActiveHwnd and _UIA_LastProbeIdleEpoch == IdleEpoch
		and !IsObject(_UIA_SelectionCache))
		return
	ProcName := ""
	try {
		Host := OutputHostResolve()
		if Host["Valid"]
			ProcName := Host["Exe"]
	}
	if (ProcName == "" or ProcName == "Code.exe") {
		_UIA_SelectionCache := 0
		; No selection can appear without focus/input changing, which releases the
		; unchanged-context gate above. Remember this definite no-target result so
		; a protected or unsupported foreground process cannot make the resident
		; timer repeat its failed metadata query twice a second while idle.
		_UIA_LastProbeHwnd := ActiveHwnd
		_UIA_LastProbeIdleEpoch := IdleEpoch
		return
	}
	Now := A_TickCount
	for Cache in [_UIA_NO_TP_CACHE, _UIA_WORKER_BACKOFF_CACHE] {
		if !Cache.Has(ProcName)
			continue
		Entry := Cache[ProcName]
		if !TickExpired64(Entry.Tick, Entry.DurationMs, Now) {
			_UIA_SelectionCache := 0
			return
		}
		Cache.Delete(ProcName)
	}
	Context := _UIA_CurrentSelectionContext(ProcName)
	if !(Context is Map) {
		_UIA_SelectionCache := 0
		return
	}
	; Focus or physical input may change between the first idle check and the
	; context snapshot. Do not post a request for that split generation.
	if Context["Hwnd"] != ActiveHwnd || Context["InputEpoch"] != IdleEpoch
		|| A_TimeIdlePhysical < UIA_SELECTION_IDLE_REQUIRED_MS
		return

	; A worker that is not ready skips this tick: the poll never falls back to a
	; UIA call here, and never creates the worker inside its own segment. The
	; process start waits on the system (655 ms on a PC out of memory, field log
	; of 2026-12-17 18:59:48), so UIASW_StartWhenQuiet admits it only once input
	; has paused and memory is available, and times it as UIA.WorkerSpawn.
	if !UIASW_IsReady() {
		UIASW_StartWhenQuiet()
		return
	}
	_HpPoll := HotPath_Now()
	try {
		if UIASW_Request(Context, _UIA_OnSelectionWorkerTerminal) {
			_UIA_LastProbeHwnd := ActiveHwnd
			_UIA_LastProbeIdleEpoch := IdleEpoch
		}
	} catch as Err {
		_UIA_SelectionCache := 0
		try LoggerWarn("Layout", "UIA selection worker dispatch failed: {1}", Err.Message)
	} finally {
		HotPath_LogIfSlow("UIA.SelectionPoll", _HpPoll, "")
	}
}

; Start the background selection poll.
_UIA_StartSelectionPoll() {
    global _UIA_SelectionPollTimer
    if IsSet(_UIA_SelectionPollTimer)
        return
    _UIA_SelectionPollTimer := _UIA_SelectionPollTick.Bind()
    SetTimer(_UIA_SelectionPollTimer, TimingsGet("adapters", "uia_selection_poll_ms"))
}
_UIA_StartSelectionPoll()

; Returns a current, single-use cached UIA selection. Non-blocking
; (uia-selection-blocks-keyboard-thread). A stale/focus-mismatched snapshot is
; discarded before it can erase and wrap unrelated text.
GetUIASelection() {
	global _UIA_SelectionCache, UIA_SELECTION_MAX_AGE_MS
	PreviousCritical := Critical("On")
	try {
		Snapshot := _UIA_SelectionCache
		if !IsObject(Snapshot)
			return ""
		Elapsed := Snapshot.HasOwnProp("CapturedAt")
			? TickElapsed64(Snapshot.CapturedAt) : UIA_SELECTION_MAX_AGE_MS + 1
		Selection := UIASW_ConsumeSelectionSnapshot(Snapshot,
			WIGetForegroundHwnd(), WIGetFocusedControlToken(),
			_UIA_CurrentInputEpoch(), Elapsed, UIA_SELECTION_MAX_AGE_MS)
		if (Selection == "") {
			_UIA_SelectionCache := 0
			return ""
		}
		return Selection
	} finally {
		Critical(PreviousCritical ? PreviousCritical : "Off")
	}
}

; An epoch mismatch never authorizes the cached text. It may authorize a new
; selection read when every other part of the old selection capability matches.
_WrapSelectionNeedsFreshRead(Snapshot, Target) {
	global UIA_SELECTION_MAX_AGE_MS
	if !IsObject(Snapshot) || !(Target is Map)
		return false
	for Field in ["Text", "Hwnd", "Control", "InputEpoch", "CapturedAt", "Consumed"] {
		if !Snapshot.HasOwnProp(Field)
			return false
	}
	return Snapshot.Text is String && Snapshot.Text != "" && !Snapshot.Consumed
		&& Snapshot.Hwnd == Target["hwnd"] && Snapshot.Control == Target["control"]
		&& TickElapsed64(Snapshot.CapturedAt) <= UIA_SELECTION_MAX_AGE_MS
		&& Snapshot.InputEpoch != _UIA_CurrentInputEpoch()
}

; Both the fresh-read continuation and a proven empty timeout own the same
; command. A newer command, lifecycle teardown or target change revokes output.
_WrapSelectionReady(Request, Text) {
	; Empty/non-text copies and failed sends never authorize a bare-key fallback.
	if Text == "" || !_SendInstantTargetCurrent(Request.Target)
		return
	if SendInstant(Request.Left . Text . Request.Right, "", Request.Target)
		UpdateLastSentCharacter(SubStr(Request.Right, -_TextTailCodeUnits(Request.Right, 1)))
}

_WrapSelectionEmpty(Request) {
	PreviousCritical := Critical("On")
	try {
		if _SendInstantTargetCurrent(Request.Target)
			SendNewResult(Request.Symbol)
	} finally Critical(PreviousCritical)
}

WrapTextIfSelected(Symbol, LeftSymbol, RightSymbol) {
	global _UIA_SelectionCache
	static CommandId := 0
	EntryCritical := Critical("On")
	try {
		ThisCommand := ++CommandId
		; Native production owns both ports. A logical fast-path harness may
		; omit them, but may never start a deferred selection command.
		HasAdmission := IsSet(TapHoldNewOwner) && IsSet(KS_GetPhysicalInputGeneration)
		Owner := HasAdmission ? TapHoldNewOwner() : 0
		InputGeneration := HasAdmission ? KS_GetPhysicalInputGeneration() : 0
	} finally Critical(EntryCritical)
	; Two gates must pass before a selection is wrapped:
	;   1. The master feature flag (Raccourcis > « encadrer la sélection »).
	;   2. The per-symbol enable/disable state set from the wrap-symbols menu.
	; The opening char (LeftSymbol) is the canonical key in the disabled set, so a
	; disabled asymmetric pair (e.g. « ‹ … › ») stops wrapping from BOTH its opening
	; and closing keys. Symbols absent from the catalogue (^, -) are not user-
	; configurable and therefore always wrap — WrapSymbols_IsEnabled returns true
	; for any char that was never disabled.
	; .Has() guarded like its two siblings (hotstring_inputhook.ahk and the read
	; at the top of this file). ManifestBuildFeaturesMap seeds every declared
	; path, but it returns an empty Map when the manifest fails to load, and a
	; raw read here would throw on the keystroke thread.
	WrapEnabled := Features.Has("shortcuts")
		and Features["shortcuts"].Has(ConfigLeaf.WRAP_TEXT_IF_SELECTED)
		and Features["shortcuts"][ConfigLeaf.WRAP_TEXT_IF_SELECTED]
	if (WrapEnabled and WrapSymbols_IsEnabled(LeftSymbol)) {
		; A saved custom pair owns its key: the layout descriptor's delimiters are
		; the built-in ones, and the prefix route already wraps with the custom pair.
		CustomPair := WrapSymbols_CustomPairFor(Symbol)
		if (CustomPair is Map) {
			LeftSymbol := CustomPair["left"]
			RightSymbol := CustomPair["right"]
		}
		; Critical is RELEASED across the selection probe and the clipboard
		; round-trip, then restored.
		;
		; This function is reached from AltGrShiftDispatch, which wraps every
		; callback in Critical("On") — and 24 of the 34 ALTGR_BASE_ROWS entries
		; plus SHIFT_SYMBOLS["SC039"] are binds of this function. CB_SaveAll() is
		; ClipboardAll(): a synchronous, unbounded, all-formats snapshot. With a
		; screenshot bitmap, large HTML/RTF or a file list on the clipboard — or
		; another process holding it open — that blocks well past
		; LowLevelHooksTimeout, at which point Windows silently DROPS every key
		; typed during the window.
		;
		; Nothing here depends on holding Critical: SendInstant takes its
		; atomicity from SendInput, which the OS batches as one injection, not
		; from the caller's Critical. This is the same release-and-restore idiom
		; DeadKey uses around its InputHook wait.
		_WrapCrit := Critical("Off")
		try {
			Target := _SendInstantCaptureTarget()
			Snapshot := IsSet(_UIA_SelectionCache) ? _UIA_SelectionCache : 0
			Selection := GetUIASelection()
			if (Selection != "") {
				; Send all the text instantly and without triggering hotstrings while
				; typing it. SendInstant returns false when its clipboard path fails
				; (another process holds the clipboard open mid-transaction) and emits
				; nothing — so degrade to the bare symbol instead of swallowing the
				; keystroke entirely (the selection is untouched in the app since ^v
				; never fired, exactly like the no-selection path below).
				; SendNewResult records the character it sent, under the same
				; reached-the-screen gate as every other emit. Recording here too
				; pushed it twice and shifted every GetLastSentCharacterAt(-N)
				; lookup by one. SendInstant, in contrast, does NOT record — so
				; the explicit push belongs only to its success branch.
				if !SendInstant(LeftSymbol Selection RightSymbol, "", Target) {
					; A failed clipboard transport may also have changed the editor.
					; The bare-key fallback belongs only to the original selection.
					if _SendInstantTargetCurrent(Target)
						SendNewResult(Symbol)
				} else
					; Wrapping ends at the closing text, which can differ from the
					; pressed key and can include a no-break prefix or a surrogate pair.
					UpdateLastSentCharacter(SubStr(RightSymbol, -_TextTailCodeUnits(RightSymbol, 1)))
				return
			}
			if HasAdmission && _WrapSelectionNeedsFreshRead(Snapshot, Target) {
				; This is a new copy of the current selection, never a promotion of
				; the old snapshot's epoch or text. Preserve this original target
				; through capture, clipboard rendering and the final native send.
				Target["admission"] := () => !A_IsSuspended && CommandId == ThisCommand
					&& TapHoldOwnerCurrent(Owner) && KS_GetPhysicalInputGeneration() == InputGeneration
				Request := {Symbol: Symbol, Left: LeftSymbol, Right: RightSymbol, Target: Target}
				Ready := _WrapSelectionReady.Bind(Request)
				if !_SendInstantTargetCurrent(Target)
					return
				; A false start may already own mutation/restore debt. It never
				; authorizes a bare key; only the typed timeout continuation does.
				GetSelectionAsync(Ready, Map("on_empty", _WrapSelectionEmpty.Bind(Request)))
				return
			}
		} finally {
			Critical(_WrapCrit)
		}
	}
	; SendEvent({Text}) doesn't work everywhere, for example in Google Sheets.
	; No UpdateLastSentCharacter after it: SendNewResult already records the
	; character it sent, and doing it again here pushed one visible character
	; into the ring twice.
	SendNewResult(Symbol)
}





; =============================
; =============================
; ======= 3/ BASE LAYER =======
; =============================
; =============================

; We need to use SendEvent for symbols, otherwise it may trigger and lock AltGr. This issue happens on AZERTY at least.
; For digits, it is better to remap with sending the down event instead of using the RemapKey function.
; Otherwise, there is a problem of digit password boxes that skips to the n+2 box instead of n+2 because two down key events are sent by key
; One example is on the password box of https://github.com/login/device where they implemented an AutoShift in the boxes

; === Number row ===

; On OS layouts where digits are behind Shift (e.g. AZERTY, bépo), swap
; the layers: Shift+digit-key produces the OS native symbol (passthrough),
; while the unshifted key already sends the digit via the block above.
; SC029, SC00C, SC00D (outside the 1-0 run) are intentionally left alone.
; Registered on every layout and decided per press on the foreground window's
; layout (DigitRowSwapSymbol, layout_shift_caps.ahk): with Windows' per-window
; input methods a window switch can change the layout, and a swap fixed at
; load for one layout cost a reload per switch.
try {
	for _DigitSwapScName in _SHIFT_DIGIT_SCS {
		_DigitSwapSc := Integer("0x" . SubStr(_DigitSwapScName, 3))
		HotIf(_DigitRowSwapIsLive.Bind(_DigitSwapSc))
		Hotkey("+" . _DigitSwapScName, _DigitRowSwapSend.Bind(_DigitSwapSc), "I2")
	}
} finally {
	HotIf()
}
; The handlers these hotkeys run live in emulation/number_row_send.ahk, which the
; headless E2E harness replays on the real layouts of the machine.

; The built-in emulation's own hotkeys are created whatever its switch, at
; this place in the creation order, through their owner
; (registry/emulation_hotkeys.ahk): created on when the emulation starts
; on, off otherwise, and turned on or off together when the switch or the
; Layout category changes, with no reload (LayoutEmulationFollow). The
; character mapping comes from layouts/engine/registry/ergopti.ahk (read
; from the .keylayout) so the keystats heatmap reads the same source of truth.
LayoutEmulationHotkeysBegin(Features["layout"][ConfigLeaf.ERGOPTI_BASE])
; A row switched off types what the OS layout types there: its keys pass
; through, through variants created before every built-in layer below.
RegisterLayoutRowPassthrough(LayoutEmulationHotkey, LayoutEmulationHotIf)
; The shortcuts of another layout, before the remaps whose chords they take.
ShortcutLayout_RegisterBuiltin(LayoutEmulationHotkey, LayoutEmulationHotIf, _RemapEmit, _LockWorkstationEmit,
	StarSlotRecordLayoutFallback)
; Script-level loop variables are globals: distinctive names keep them from
; shadowing the locals of functions loaded beside this file under #Warn.
for _BaseRemapScInt, _BaseRemapEntry in ErgoptiBaseMapping() {
	_BaseRemapSc := Format("SC{:03X}", _BaseRemapScInt)
	if (_BaseRemapEntry is String) {
		RemapKey(_BaseRemapSc, _BaseRemapEntry, , , LayoutEmulationHotkey)
	} else if IsObject(_BaseRemapEntry) {
		_BaseRemapAlt := _BaseRemapEntry.HasOwnProp("alt") ? _BaseRemapEntry.alt : ""
		RemapKey(_BaseRemapSc, _BaseRemapEntry.c, _BaseRemapAlt,
			_BaseRemapEntry.HasOwnProp("feature") ? _BaseRemapEntry.feature : "", LayoutEmulationHotkey)
	}
}
; Dead keys (¨ and ^ on Ergopti) — their behavior goes through DeadKey()
; rather than RemapKey, so they stay next to their state machine. Their
; positions are also in ErgoptiBaseLabels() so the heatmap can label them.
for DeadSc, DeadKeyEntry in ErgoptiBaseDeadKeys()
	LayoutEmulationHotkey(DeadSc, _DeadKeyDispatch.Bind(DeadKeyEntry["chain"], DeadKeyEntry["table"]), "I2")
ShortcutLayout_BootRemapped(RemappedList)
LayoutEmulationHotkeysSeal(RemappedList)
; Without the emulation, the accented-letter shortcuts follow the user's own
; layout (AZERTY, BÉPO, the installed Ergopti driver…) instead of Ergopti's
; fixed positions (accented_shortcuts.ahk). Registered whatever the
; switch: their criterion stands down while the emulation's hotkeys are on.
AccentedShortcuts_Register()

; Base-layer dead-key entry point. The chained-sequence branch emits, so it has
; to serialize like every other emit in this file — otherwise a neighboring
; remapped key's SendEvent can interleave with it in the OS input queue and the
; two characters come out transposed.
;
; The identical lambdas on the CapsLock layer already run under Critical, via
; LayerDispatch's SerializeSymbols path — this base-layer pair was registered
; with a raw Hotkey() and got none. Same callback, protected on one layer and
; not the other, which is the shape of the invariant-applied-per-site bug this
; codebase keeps hitting.
;
; Wrapping the DeadKey branch too is deliberate and matches the CapsLock path:
; DeadKey releases Critical around its blocking InputHook wait and restores the
; caller's level in a finally, so the composed emit that follows serializes
; exactly as intended while the wait itself never stalls the message pump.
_DeadKeyDispatch(BareChar, Mapping, *) {
	_AtCrit := Critical("On")
	try {
		if InDeadKeySequence
			SendNewResult(BareChar)
		else
			DeadKey(Mapping)
	} finally {
		Critical(_AtCrit)
	}
}







; ==============================
; ==============================
; ======= 4/ SHIFT LAYER =======
; ==============================
; ==============================

; Shift layer — bindings registered table-driven via layouts/engine/registry/shift_caps.ahk.
RegisterShiftLayer()
; The built-in emulation's unshifted digit keys, after the direct-access ones.
RegisterBuiltinNumberRow()





; =================================
; =================================
; ======= 5/ CAPSLOCK LAYER =======
; =================================
; =================================

GetCapsLockCondition() {
	return KS_CapsLockToggleState() and not LayerEnabled
}

; CapsLock layer — bindings registered table-driven via layouts/engine/registry/shift_caps.ahk.
RegisterCapsLockLayer()





; ==============================================
; ==============================================
; ======= 6/ ALTGR AND SHIFT+ALTGR LAYER =======
; ==============================================
; ==============================================

; The AltGr roll for SC012 (= / Œ / %) is registered dynamically via
; _RegisterRollsAltGrHotkeys() below. Static ``SC138 & SC012::`` would have AHK
; promote SC138 to a prefix key at parse time, which silently breaks native
; AltGr/Kana behavior during the first-run onboarding wizard.
; AltGr roll pure-emit serialization: the roll SendEvents share the per-key Critical
; contract (remap-emit-critical-uneven / HIGH-01) so a fast follow-up key cannot
; interleave its remap SendEvent and reorder output. WrapTextIfSelected does NOT
; stay out of Critical — AltGrShiftDispatch wraps every AltGr callback, and most
; base-row entries bind it — so it releases Critical itself around its clipboard
; round-trip. The old note here claimed the exemption came from a Sleep; there is
; no Sleep any more, but ClipboardAll() blocks just as effectively.
; The Record parameter is gone. SendNewResult already records the last character
; of what it sent, so every caller that also passed Record pushed the SAME
; character into the ring twice — and its two call sites passed exactly
; SubStr(Text, -1). A doubled entry shifts every GetLastSentCharacterAt(-N)
; lookup by one, which is what the roll handlers, the quote/hashtag guards and
; the time-gated hotstring lookups all read.
_RollEmitCritical(Text) {
	_AtCrit := Critical("On")
	try {
		SendNewResult(Text)
	} finally {
		Critical(_AtCrit)
	}
}
; Serialized like AltGrShiftDispatch, which wraps EVERY base-row AltGr callback
; in Critical("On"). These two roll handlers are the exception: they are
; registered straight onto Hotkey() by _RegisterRollsAltGrHotkeys, so they never
; passed through that dispatcher. The result was one callback with two different
; concurrency contracts — WrapTextIfSelected and SendNewResult ran serialized
; when reached from a base row and bare when reached from a roll, and the bare
; path's SendEvent could interleave with a neighboring remapped key's emit in
; the single OS input queue and reorder the output.
;
; Nesting is safe and intentional: _RollEmitCritical takes its own Critical, and
; WrapTextIfSelected releases and restores Critical itself around its clipboard
; round-trip, which is precisely why it must be entered with a known state.
_RollChevronEqualHandler(*) {
	_AtCrit := Critical("On")
	try {
		AltGrLayerEmit(_RollChevronEqualEmit)
	} finally {
		Critical(_AtCrit)
	}
}
_RollChevronEqualEmit() {
	if AltGrLayerShiftHeld() {
		ErgoptiLayout_PlusIsActive() ? _RollEmitCritical(" %") : _RollEmitCritical("Œ")
	} else {
		AddRollEqual()
	}
}
; @param SinceMs {Integer|String} Time since the prior hotkey, A_TimeSincePriorHotkey
;   when omitted: "" until one has fired, which no delay makes recent.
AddRollEqual(SinceMs?) {
	SinceMs := IsSet(SinceMs) ? SinceMs : A_TimeSincePriorHotkey
	LastSentCharacter := GetLastSentCharacterAt(-1)
	if (
		LastSentCharacter == "<" or LastSentCharacter == ">")
	and SinceMs != "" and SinceMs < (HotstringsResolve("rolls", "chevron_equal").Delay * 1000
	) {
		_RollEmitCritical("=")
	} else if ErgoptiLayout_PlusIsActive() {
		WrapTextIfSelected("%", "%", "%")
	} else {
		_RollEmitCritical("œ")
	}
}

; The AltGr roll for SC017 (# / " / %) is also registered dynamically — same
; rationale as the SC012 block above.
; Same contract as _RollChevronEqualHandler above — its sibling registration,
; and the second of the only two AltGr callbacks that bypass AltGrShiftDispatch.
_RollHashtagQuoteHandler(*) {
	_AtCrit := Critical("On")
	try {
		AltGrLayerEmit(_RollHashtagQuoteEmit)
	} finally {
		Critical(_AtCrit)
	}
}
_RollHashtagQuoteEmit() {
	if AltGrLayerShiftHeld() {
		_RollEmitCritical("%")
	} else {
		HashtagOrQuote()
	}
}
; @param SinceMs {Integer|String} As for AddRollEqual.
HashtagOrQuote(SinceMs?) {
	SinceMs := IsSet(SinceMs) ? SinceMs : A_TimeSincePriorHotkey
	LastSentCharacter := GetLastSentCharacterAt(-1)
	; The "(" / "[" → quote conversion is the paren_quote / bracket_quote roll
	; ("(#" → "(\"" and "[#" → "[\""). Gate each on ITS OWN feature flag so the menu
	; toggles for those rolls actually disable it — read live, so the toggle applies
	; with no Reload. (The SC017 hotkey itself is gated by hashtag_quote, the # roll
	; master; this adds the per-bracket granularity the menu items advertise.)
	_QuoteSection := (LastSentCharacter == "(") ? "paren_quote"
		: (LastSentCharacter == "[") ? "bracket_quote"
		: ""
	if LoggerIsDebugEnabled()
		; Neither the typed character nor the prior hotkey (a key too) is logged.
		LoggerDebug("Rolls", "# roll: {1} ms after the prior hotkey, delay {2} s, section '{3}'.",
			SinceMs,
			HotstringsResolve("rolls", "hashtag_quote").Delay, _QuoteSection)
	if (_QuoteSection != ""
		and SinceMs != "" and SinceMs < (HotstringsResolve("rolls", "hashtag_quote").Delay * 1000)
		and Features["hotstrings"]["rolls"].Has(_QuoteSection)
		and Features["hotstrings"]["rolls"][_QuoteSection]["enabled"]) {
		_RollEmitCritical('"')
	} else {
		WrapTextIfSelected("#", "#", "#")
	}
}

; Dynamic registration of the two AltGr rolls. Called immediately so the
; behavior matches the previous static blocks, but kept as a function so
; the onboarding wizard can defer it (the wizard temporarily blocks it by
; registering its hotkeys AFTER Onboarding_Run() to keep SC138 native during
; first-run setup).
; Each roll takes the chord the AltGr base row binds, so it carries that row's
; own conditions too (the AltGr layer on, the row emulated): registered first,
; a roll whose criterion ignored them would type its key with the layer off.
_RegisterRollsAltGrHotkeys() {
	HotIf((Name := "", *) => Features["hotstrings"]["rolls"]["chevron_equal"]["enabled"]
		and _RollAltGrRowLive(Name))
	Hotkey("SC138 & SC012", _RollChevronEqualHandler, "I2")
	HotIf((Name := "", *) => Features["hotstrings"]["rolls"]["hashtag_quote"]["enabled"]
		and _RollAltGrRowLive(Name))
	Hotkey("SC138 & SC017", _RollHashtagQuoteHandler, "I2")
	HotIf()
}

; Whether the AltGr base row a roll shares is live: the conditions
; RegisterAltGrLayer gives its base rows.
; @param Name {String} The hotkey name the criterion receives.
; @return {Boolean}
_RollAltGrRowLive(Name) {
	return Features["layout"][ConfigLeaf.ERGOPTI_ALT_GR] and IsRealAltGrPress() and LayoutRowIsEmulatedHotkey(Name)
}

; ─────────────────────────────────────────────────────────────────────────────
; AltGr layer (ErgoptiPlus overrides + ErgoptiAltGr Number row + base rows).
; The original ~390 lines of repetitive ``SC138 & SCxxx::`` blocks are now
; defined as data in layouts/engine/registry/altgr.ahk and registered here through a
; single dispatcher. Registration order matters: when several variants of one
; hotkey are eligible, AHK fires the one CREATED EARLIEST (the #HotIf
; documentation; test_altgr_rolls_precedence proves it on the interpreter). The
; two rolls (SC138 & SC012 chevron_equal, SC138 & SC017 hashtag_quote) are
; therefore registered FIRST, so their variant wins the chord the base rows also
; bind. The roll handlers replicate the base-row/override fallback (AddRollEqual:
; "%" wrap under ergopti_plus else "œ"; HashtagOrQuote: "#" wrap), so the
; non-roll output is unchanged. The order was once reversed on the belief that
; the most recent variant wins, which left both rolls dead: « (# » typed « (# »
; (the maintainer, 2026-11-17).
; ─────────────────────────────────────────────────────────────────────────────
_RegisterRollsAltGrHotkeys()
RegisterAltGrLayer()

; Creates the hotkeys of this file. The first eligible variant of a hotkey answers,
; so their order counts. Called once by the entry script, before any other hotkey.
LayoutHotkeys() {
	Keys := CreatedHotkeys(NumberRowTypesDigits)
	; All digit-row emitters route their SendEvent through Critical("On") so they
	; share the SAME atomicity contract as _RemapEmit. SendMode is "Event" (globally
	; interruptible), so a non-Critical digit handler could start its SendEvent while
	; a neighboring remapped letter's SendEvent is still draining the OS input queue,
	; re-introducing the out-of-order emission Critical was added to prevent — only
	; with the digit as the unprotected boundary (remap-emit-critical-uneven). There
	; is no Sleep on these paths, so Critical's guarantee holds.
	; Only the ten digit keys are reordered: the edge keys (left of 1, right of 0)
	; keep what the effective layout types there (number-row-effective-edges).
	Keys.Create("SC002", (ThisHotkey) => _DigitRowDown("1"))
	Keys.Create("SC002 Up", (ThisHotkey) => _DigitRowUp("1"))
	Keys.Create("SC003", (ThisHotkey) => _DigitRowDown("2"))
	Keys.Create("SC003 Up", (ThisHotkey) => _DigitRowUp("2"))
	Keys.Create("SC004", (ThisHotkey) => _DigitRowDown("3"))
	Keys.Create("SC004 Up", (ThisHotkey) => _DigitRowUp("3"))
	Keys.Create("SC005", (ThisHotkey) => _DigitRowDown("4"))
	Keys.Create("SC005 Up", (ThisHotkey) => _DigitRowUp("4"))
	Keys.Create("SC006", (ThisHotkey) => _DigitRowDown("5"))
	Keys.Create("SC006 Up", (ThisHotkey) => _DigitRowUp("5"))
	Keys.Create("SC007", (ThisHotkey) => _DigitRowDown("6"))
	Keys.Create("SC007 Up", (ThisHotkey) => _DigitRowUp("6"))
	Keys.Create("SC008", (ThisHotkey) => _DigitRowDown("7"))
	Keys.Create("SC008 Up", (ThisHotkey) => _DigitRowUp("7"))
	Keys.Create("SC009", (ThisHotkey) => _DigitRowDown("8"))
	Keys.Create("SC009 Up", (ThisHotkey) => _DigitRowUp("8"))
	Keys.Create("SC00A", (ThisHotkey) => _DigitRowDown("9"))
	Keys.Create("SC00A Up", (ThisHotkey) => _DigitRowUp("9"))
	Keys.Create("SC00B", (ThisHotkey) => _DigitRowDown("0"))
	Keys.Create("SC00B Up", (ThisHotkey) => _DigitRowUp("0"))
	; « Symbols first » on a row no registry layout owns (the OS layout's or the
	; built-in Ergopti one): the registry emulation types its own levels swapped
	; (keylayout_emulation.ahk), so these stand down while it owns the row. Every
	; number-row hotkey also stands down under a held Kana AltGr, which AutoHotkey
	; does not count as a modifier: the layout's AltGr level must stay its own.
	Keys := CreatedHotkeys((ThisHotkey) => NumberRowEffectiveMode() == "symbols" && !NumberRowRegistryOwnsRow() && !TapHoldKanaAltGrHeld())
	Keys.Create("SC002", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x02, false))
	Keys.Create("+SC002", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x02, true))
	Keys.Create("SC003", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x03, false))
	Keys.Create("+SC003", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x03, true))
	Keys.Create("SC004", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x04, false))
	Keys.Create("+SC004", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x04, true))
	Keys.Create("SC005", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x05, false))
	Keys.Create("+SC005", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x05, true))
	Keys.Create("SC006", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x06, false))
	Keys.Create("+SC006", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x06, true))
	Keys.Create("SC007", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x07, false))
	Keys.Create("+SC007", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x07, true))
	Keys.Create("SC008", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x08, false))
	Keys.Create("+SC008", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x08, true))
	Keys.Create("SC009", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x09, false))
	Keys.Create("+SC009", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x09, true))
	Keys.Create("SC00A", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x0A, false))
	Keys.Create("+SC00A", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x0A, true))
	Keys.Create("SC00B", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x0B, false))
	Keys.Create("+SC00B", (ThisHotkey) => _NumberRowSymbolsFirstSend(0x0B, true))
	; « Also reorder the three edge keys »: the edge keys swap their own two levels,
	; read from the effective layout, while an ordering applies and each edge key
	; can be swapped (NumberRowEdgesEffective). Off by default: they then keep the
	; effective layout's levels. The tap keys' hotkeys, created earlier, keep an
	; assigned edge key. A Kana AltGr is no modifier to AutoHotkey, so under it these
	; hotkeys would replace the layout's AltGr level: they stand down there.
	; This static criterion can run during Bundle_Init, before the edge owner's
	; globals exist. The ordering's admission stays native until its sources publish.
	Keys := CreatedHotkeys((ThisHotkey) => NumberRowEffectiveMode() != "native" && NumberRowEdgesEffective() && !TapHoldKanaAltGrHeld())
	Keys.Create("SC029", (ThisHotkey) => _NumberRowEdgeSend(0x29, false))
	Keys.Create("+SC029", (ThisHotkey) => _NumberRowEdgeSend(0x29, true))
	Keys.Create("SC00C", (ThisHotkey) => _NumberRowEdgeSend(0x0C, false))
	Keys.Create("+SC00C", (ThisHotkey) => _NumberRowEdgeSend(0x0C, true))
	Keys.Create("SC00D", (ThisHotkey) => _NumberRowEdgeSend(0x0D, false))
	Keys.Create("+SC00D", (ThisHotkey) => _NumberRowEdgeSend(0x0D, true))
	; Ctrl on the QWERTY V position pastes, like Ctrl on Ergopti's own V (RemapKey).
	; Both emit through _RemapEmit: a SendEvent at this hotkey's SendLevel 2 that the
	; keystats's paste observer (level 1 and above) sees. SendInput removes the
	; script's own hook while it sends, so the paste it typed was never observed.
	; These static contexts precede the dynamic row passthrough: each must stand
	; down itself when its row belongs to the OS, including modified zoom chords.
	Keys := CreatedHotkeys((ThisHotkey) => IsSet(Features) and Features["layout"][ConfigLeaf.ERGOPTI_BASE] and LayoutRowIsEmulatedHotkey(A_ThisHotkey))
	Keys.Create("^SC02F", (ThisHotkey) => _RemapEmit("^v", "v"))
	; With Shift too it pastes as plain text, as Ctrl+Shift on Ergopti's V does: a
	; keyboard macro sending Ctrl+V on this position under a held Shift.
	Keys.Create("^+SC02F", (ThisHotkey) => _RemapEmit("^+v", "v"))
	; The first eligible context wins: leave the general zoom to non-Office hosts
	; so the Wheel variants below can handle Word, Excel and the other Office apps.
	Keys := CreatedHotkeys((ThisHotkey) => IsSet(Features) and Features["layout"][ConfigLeaf.ERGOPTI_BASE] and LayoutRowIsEmulatedHotkey(A_ThisHotkey) and !MicrosoftApps())
	Keys.Create("*^SC00C", (ThisHotkey) => SendFinalResult("^{NumpadSub}")) ; Zoom out with Ctrl + %
	Keys.Create("*^SC00D", (ThisHotkey) => SendFinalResult("^{NumpadAdd}")) ; Zoom in with Ctrl + $
	; In Microsoft apps like Word or Excel, we can't use Numpad + to zoom
	Keys := CreatedHotkeys((ThisHotkey) => IsSet(Features) and Features["layout"][ConfigLeaf.ERGOPTI_BASE] and LayoutRowIsEmulatedHotkey(A_ThisHotkey) and MicrosoftApps())
	Keys.Create("*^SC00C", (ThisHotkey) => SendFinalResult("^{WheelDown}")) ; Zoom out with (Shift +) Ctrl + %
	Keys.Create("*^SC00D", (ThisHotkey) => SendFinalResult("^{WheelUp}")) ; Zoom in with (Shift +) Ctrl + $
}
