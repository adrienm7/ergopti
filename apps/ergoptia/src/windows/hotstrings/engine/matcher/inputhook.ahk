; hotstrings/engine/matcher/inputhook.ahk

; ==============================================================================
; MODULE: Hotstring Prefix Watcher — Input Hook & Public API
; DESCRIPTION:
; Globals, public lifecycle API (HotstringPrefixWatcherInit / Stop /
; RebuildIndex), and InputHook callbacks that implement the live prefix preview.
; Registry-construction helpers live in registry.ahk.
;
; FEATURES & RATIONALE:
; 1. Single InputHook in pass-through mode (V flag) so the watcher observes
;    every keystroke without intercepting it.
; 2. Throttled render ([tooltip] preview_render_throttle_ms) — the preview redraws at
;    most once per window, always from the latest buffer, and never inside a
;    keyboard callback (PREVIEW_RENDER_TIMER_PRIORITY).
; 3. Suppression depth counter (_PrefixWatcherSuppressed) — refcount semantics
;    so nested suppress/release pairs from concurrent paths balance correctly.
; 4. Deferred fire-log drain — KL_LogHotstring runs off the synchronous
;    keystroke path to prevent a logging spike from stretching the suppress
;    window and swallowing typed characters.
;
; Included by hotstrings/engine/matcher/prefix_watcher.ahk.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\platform\input\recording_field.ahk

; Auxiliary file catalogue built at boot. Map(lowerPrefix -> Array of entries),
; where each entry is { Trigger, Output, Category, Section, Length }. It is kept
; for catalogue diagnostics/tests only; visible candidate selection belongs to
; HSE_PreviewNextDecision and never reads this Map.
global _PrefixIndex := Map()

; Flat set of all known trigger strings (lower-cased) → entry object.
; Used by the near-miss detector in _ResetPrefixBuffer so it can check
; exact trigger equality and Levenshtein-1 neighbours without re-walking
; the prefix tree.
global _TriggerSet := Map()

; Live display buffer with original casing preserved. Candidate selection reads
; the engine's HSE_Buffer; this sibling tracks the same screen context for
; lifecycle invalidation, analytics and post-fire rendering. Trimmed to
; MAX_BUFFER_LEN whenever it would overflow so memory stays bounded.
global _PrefixBuffer := ""
; Monotonic owner for the exact text represented by _PrefixBuffer. Lifecycle
; generation is intentionally separate: ordinary physical typing stays in one
; lifecycle but must still invalidate a render that yielded in GUI/UIA work.
global _PrefixContentGeneration := 0

; The control identity and monotonically increasing generation to which BOTH
; HSE_Buffer and _PrefixBuffer belong. A top-level window can host several input
; controls, so foreground-window identity alone is not sufficient: Ctrl+F and
; Ctrl+L routinely move focus without producing an OnChar event. Every physical
; character verifies this token before the engine can consume it.
global _PrefixFocusedControlToken := 0
global _PrefixInputContextGeneration := 0
; A_TickCount of the last physical keystroke the watcher observed, "" before
; the first: the reference of the idle reset (_PrefixApplyIdleReset).
global _PrefixLastKeyTick := ""
; What the last idle reset forgot, with the two generations it published, so
; a Backspace right after the pause can still edit that word; 0 when none.
global _PrefixIdleForgotten := 0
; The virtual key of the end key an expansion took this press, 0 when none
; (HotstringEndKeyClaim).
global _PrefixEndKeyClaim := 0

; Set when a PRIVATE expansion has written its resolved value into the buffers.
; After a star fire the watcher takes the engine's buffer verbatim, so
; _PrefixBuffer then holds the IBAN itself rather than the six characters the
; user typed — and the render that follows needs no further keystroke to print
; it. The diagnostic lines consult this through _PrefixLogSafe.
global _PrefixPrivateResidue := false

; Reference to the running InputHook (kept global so the GC does not collect
; it and so that the watcher can be reset / stopped at shutdown).
global _PrefixInputHook := 0

; Set when HotstringPrefixWatcherRebuildIndex is asked to rebuild while the driver
; is suspended. The rebuild is deferred and replayed by Ergopti_OnSuspendResume,
; mirroring LLM_Menu_OnResume, so near-miss analytics do not stay stale.
global _PrefixIndexRebuildPending := false

; When True, OnChar / OnKeyDown callbacks short-circuit. Toggled by the
; hotstring engine while it is replaying characters via SendEvent so the
; InputHook does not mistake AHK's own output for fresh user input. After
; an expansion fires, the buffer would otherwise drift into ``c'était`` and
; surface unrelated triggers like ``taiwan`` (Taïwan) on the next refresh.
global _PrefixWatcherSuppressed := 0  ; depth counter — mirrors HSE_Suppressed refcount semantics

; Currently-suggested hotstring — populated when a tooltip transitions
; from hidden to visible, cleared when the tooltip hides (and a dismissed
; event is logged) or when a fire consumes the suggestion (silent clear).
; Object shape: { Trigger, Output, Category } or "" when no tooltip is up.
; Used to mirror Hammerspoon's M.log_hotstring_suggested / dismissed pair
; logging — HS pairs every "suggested" with exactly one "dismissed" or one
; "fired", never both, so we track state here to enforce the same contract.
global _KLLastShownSuggestion := ""

; Canonical engine decisions currently represented by visible tooltip pixels.
; They are published only after the renderer reveals the surface and cleared by
; every authorised hide. A dynamic replacement may therefore be resolved once
; for the preview and claimed by dispatch without a second, divergent call.
global _PrefixVisibleFireDecisions := []

; Configuration constants.
global _MIN_PREFIX_LEN := 2
; Mirrors the shared cap common/hotstrings/engine/matcher/init.lua BUFFER_MAX_CHARS
; (256) so a long trigger matches identically on all three drivers — Windows was
; 64, which silently failed to match triggers of 65-256 chars that macOS/Linux
; matched. Pinned equal by tools/test/test-hotstring-buffer-cap-parity.cjs.
global _MAX_BUFFER_LEN := 256

; The coalescing window of the preview render is the shared
; [tooltip] preview_render_throttle_ms (common/core/timing/data/constants.toml),
; the same on the three drivers. It separates two draws and never delays the first
; (maintainer decision 2026-12-22): a change draws on the next timer turn unless a
; preview was drawn less than a window ago, and then at the end of that window.
; ONE timer is armed; every keystroke typed before it fires is folded into it,
; because the flush reads the current buffer. A throttle, not a trailing debounce: a restart on
; every key would postpone the preview for as long as typing continues. At 1 ms
; nothing coalesced and every character paid a full render (2026-12-12: ~40 ms
; of main-thread time per character, run inside the next OnChar).
; Thread priority of the preview render timers (this flush and the tooltip
; request it queues). Below the keyboard callbacks' priority 0, so a render can
; never interrupt OnChar or a hook callback; it runs once they have returned.
global PREVIEW_RENDER_TIMER_PRIORITY := -1

; Hotstring-fired metrics logging (KL_LogHotstring: buffer flush + JSONL append +
; per-char WPM pushes) is analytics, NOT user-facing, yet it ran synchronously on
; the fire keystroke. A disk/app-lookup spike there pushes OnChar past the engine's
; 60 ms suppress window, which then stretches (the deferred release can only fire
; once OnChar returns — AHK is single-threaded) and SWALLOWS the keys typed during
; it ("abcd"->"acd"). So the fire enqueues a lightweight record (O(1)) and a
; one-shot timer drains it. The delay is deliberately GREATER than the suppress
; release (HSE_SUPPRESS_RELEASE_DELAY_MS, 60 ms) so the drain can never run before —
; and thus never delay — that release. Margin keeps it clear of timer jitter.
global HSE_FIRE_LOG_DEFER_MS := 90
global _HSE_FireLogQueue := []
global _HSE_FireLogScheduled := false
global _HSE_FireLogScheduledGeneration := -1
global _HSE_FireLogTimer := 0

; Every timer carrying captured hotstring state belongs to one lifecycle
; generation. Suspend/stop invalidates that generation before any teardown, so
; an already-dispatched callback can no longer publish a pre-transition buffer.
; Fired records are deliberately retained and transferred to a fresh owner on
; resume; near-miss/render work is derived state and is simply recomputed.
global _PrefixDeferredGeneration := 0
global _PrefixRenderScheduledGeneration := -1
global _PrefixRenderTimer := 0
; When a preview last reached the screen (BootClockWallMs), 0 before the first. A
; hide leaves it: a preview that comes back within the window does not flicker.
global _PrefixLastDrawWallMs := 0
global _PrefixRenderQueuedWallMs := 0

; What a diagnostic line may print of a keystroke buffer.
;
; Both ordinary typing and resolved expansions can contain private text.
; Keep only their lengths for synchronization diagnostics. A scalar avoids
; allocating a masked copy of every buffer on the input path.
;
; The residue is cleared lazily rather than at the fire site because neither a
; word terminator nor a backspace empties the engine's buffer (it deliberately
; keeps terminators so a trigger may contain one), so there is no single later
; event that means « the replacement is gone from both buffers ». Asking the
; buffers themselves is the only answer that cannot be wrong in the unsafe
; direction.
; @param Text {String} The buffer about to be interpolated into a log line.
; @return {Integer} UTF-16 length only; ordinary typing is private too.
_PrefixLogSafe(Text) {
	global _PrefixPrivateResidue, _PrefixBuffer, HSE_Buffer
	if (_PrefixBuffer == "" and HSE_Buffer == "") {
		_PrefixPrivateResidue := false
	}
	return StrLen(Text)
}

; The preview boundary set delegates to the matcher's own derivation, with
; no separate snapshot that could disagree about the same word boundary.
; A preview-owned cache was tried twice — first a
; compile-time snapshot, then a refreshed copy built from a WIDER expression
; than the matcher used — and both drifted, each time producing suggestions the
; engine then refused to fire.
_PrefixWordBoundaries() {
    return _HSE_WordBoundarySet()
}

; Categories scanned into the auxiliary near-miss catalogue at boot. Collision
; ordering for visible rows is owned exclusively by the live engine registry.
global _PREFIX_WATCHER_CATEGORIES := [
    "distancesreduction", "sfbsreduction", "rolls",
    "autocorrection", "magickey", "personal"
]

; ============================================================
; ============================================================
; ======= 1/ Public API =====================================
; ============================================================
; ============================================================

; Start the InputHook. The auxiliary catalogue is built later for analytics.
; Idempotent — calling it twice is a no-op (the second call only logs).
HotstringPrefixWatcherInit() {
	global _PrefixInputHook, _PrefixEndKeyProbe, _PrefixSendChordProbe
	if _PrefixInputHook {
		LoggerWarn("PrefixWatcher", "Init called twice — ignoring duplicate.")
		return
	}
	LoggerStart("PrefixWatcher", "Initializing prefix watcher…")
	_PrefixEndKeyProbe := _PrefixClaimEndKey
	_PrefixSendChordProbe := _PrefixClaimSendChord

	; The ~3180-entry analytics catalogue is deferred to the boot tail. Preview is
	; already complete during that window because it asks the live engine directly.
	_StartInputHook()
	_InstallMouseClickResetHooks()
	LoggerSuccess("PrefixWatcher", "Watcher started (index build deferred off the boot path).")
	; LLM bridge must attach to this InputHook — Ollama bootstrap often
	; completes before we exist; honour a deferred start request here.
	; It does not exist when the driver runs without its AI.
	if IsSet(LLM_Menu_TryStartBridge)
		LLM_Menu_TryStartBridge()
}

; Mouse clicks move the cursor to a position we cannot observe — the
; InputHook never sees them. Register pass-through hotkeys on the three
; primary buttons so HSE can wipe its buffer and refuse to assume a
; word boundary on the new cursor's left. ``~`` keeps the click going
; through to the active window unchanged.
_InstallMouseClickResetHooks() {
	; Subscribe via HookDispatcher — a bare Hotkey("~LButton", …) would replace
	; the dispatcher's handler, silencing every other mouse subscriber including
	; the LLM pointer-dismiss watcher (mouse-hotkey-clobber).
	HookDispatcher.Register(HookDispatcherConst.EVT_MS_LDOWN, _OnMouseClickReset.Bind())
	HookDispatcher.Register(HookDispatcherConst.EVT_MS_MDOWN, _OnMouseClickReset.Bind())
	HookDispatcher.Register(HookDispatcherConst.EVT_MS_RDOWN, _OnMouseClickReset.Bind())
}

_OnMouseClickReset(*) {
	try {
		; A click places the cursor at an unknown position. With
		; hotstrings.click_resets_word (the default) the next keystroke starts
		; a fresh word, so is_word triggers (e.g. "c★ → c'est") fire at once;
		; without it the run waits for a delimiter. The unknown focus token
		; makes _PrefixEnsureInputContext keep this verdict.
		_PrefixInvalidateInputContext(0, HSE_ClickResetsWordCurrent(), , "elsewhere")
		if IsSet(LLM_Bridge_ResetPredictions)
			LLM_Bridge_ResetPredictions()
	} catch as Err {
		LoggerError("PrefixWatcher", "Mouse-click reset failed: {1}.", Err.Message)
	}
}

; ─── Suggestion lifecycle helpers ────────────────────────────────────────
; Suggested / dismissed events are written from a single state machine so
; the JSONL never contains an unmatched dismissed event, nor two suggested
; events back-to-back for the same trigger. The state lives in
; ``_KLLastShownSuggestion``: "" when no tooltip is up, an object otherwise.
;
; Redrawing the suggestion already on screen writes nothing; another one ends the
; first, then is written.
;
; ``_NotifySuggestionDismissed`` fires when the tooltip hides for any
; reason other than a fire (buffer reset, prefix lost, word terminator,
; mouse click). The fire path uses the silent-clear variant below so the
; suggestion is not double-counted as both fired and dismissed.
; Emit the dismissal for a previously-shown suggestion — unless it was private,
; in which case the suggested/dismissed pair is withheld whole and writing only
; the second half would put the value in the log by the back door.
_KLEmitSuggestionDismissed(Rec) {
	if (Rec.HasOwnProp("IsPrivate") and Rec.IsPrivate) {
		return
	}
	; A token-aware post-present callback may be invalidated while the keystats
	; performs privacy checks. In that case no suggested row reached the queue, so
	; emitting its dismissed half would corrupt the lifecycle pair.
	if (Rec.HasOwnProp("SuggestedPublished") and !Rec.SuggestedPublished)
		return
	try KL_LogHotstringDismissed(Rec.Trigger, Rec.Output, Rec.Category)
}

; A record is detached from shared state before this phase, so deferring its
; logger work cannot clear or otherwise affect a newer suggestion owner.
_PrefixEmitDetachedSuggestionDismissal(Rec) {
	if !IsObject(Rec)
		return false
	if A_IsCritical {
		SetTimer(_PrefixEmitDetachedSuggestionDismissal.Bind(Rec), -1)
		return true
	}
	_KLEmitSuggestionDismissed(Rec)
	return true
}

_NotifySuggestionDismissed() {
	global _KLLastShownSuggestion
	PreviousCritical := Critical("On")
	try {
		Prev := _KLLastShownSuggestion
		if !IsObject(Prev)
			return false
		_KLLastShownSuggestion := ""
	} finally {
		Critical(PreviousCritical)
	}
	_PrefixEmitDetachedSuggestionDismissal(Prev)
	return true
}

; A direct (LLM/notification) surface replaces hotstring pixels by publishing
; zero FireDecisions. Close the old metric owner only while that replacement's
; immutable surface token is still current; logging happens after the pure
; detach and cannot mutate a newer owner.
_NotifySuggestionDismissedForSurfaceReplacement(SurfaceToken) {
	global _KLLastShownSuggestion
	PreviousCritical := Critical("On")
	try {
		if !TooltipSurfaceTokenIsCurrent(SurfaceToken)
			return false
		Prev := _KLLastShownSuggestion
		_KLLastShownSuggestion := ""
	} finally {
		Critical(PreviousCritical)
	}
	_PrefixEmitDetachedSuggestionDismissal(Prev)
	return true
}

; Silent clear — used by the fire path so a single user action emits
; ``hotstring`` (fired) without a paired ``hotstring_dismissed``.
_NotifySuggestionConsumed() {
	global _KLLastShownSuggestion
	PreviousCritical := Critical("On")
	try _KLLastShownSuggestion := ""
	finally Critical(PreviousCritical)
}

; A fire resolves the suggestion instead of dismissing it. Detach that metric
; owner before TooltipHide clears the visible decisions, otherwise the hide
; callback can emit a dismissed row for the same suggestion that just fired.
_PrefixRetireConsumedSuggestion(DbgTag, HideFn := unset) {
	PreviousCritical := Critical("On")
	try {
		_NotifySuggestionConsumed()
		if IsSet(HideFn)
			return HideFn.Call(DbgTag, true)
		return TooltipHide(DbgTag, true)
	} finally {
		Critical(PreviousCritical)
	}
}

_PrefixSuggestionMarkPublished(Record) {
	Record.SuggestedPublished := true
}

; A same-text surface may reuse a metric record only after its suggested row
; actually reached the keystats queue. An unpublished record is still owned by
; the yielded publisher that created it; lending it to another surface creates
; an ABA cleanup race when the first publisher resumes.
_PrefixSuggestionRecordIsPublished(Record) {
	return IsObject(Record)
		and (!Record.HasOwnProp("SuggestedPublished")
			or Record.SuggestedPublished)
}

_PrefixSuggestionRecordOwnsSurface(Record, SurfaceToken) {
	return IsObject(Record) and Record.HasOwnProp("SurfaceToken")
		and IsObject(Record.SurfaceToken) and IsObject(SurfaceToken)
		and ObjPtr(Record.SurfaceToken) == ObjPtr(SurfaceToken)
}

; Clear only the exact record + surface pair installed by this publisher. Object
; identity alone is insufficient because the historical same-text fast path
; mutated SurfaceToken in place while the original guarded log call had yielded.
_PrefixClearSuggestionIfOwned(Record, SurfaceToken) {
	global _KLLastShownSuggestion
	PreviousCritical := Critical("On")
	try {
		if (IsObject(Record) and IsObject(_KLLastShownSuggestion)
			and ObjPtr(_KLLastShownSuggestion) == ObjPtr(Record)
			and _PrefixSuggestionRecordOwnsSurface(Record, SurfaceToken)) {
			_KLLastShownSuggestion := ""
			return true
		}
	} finally {
		Critical(PreviousCritical)
	}
	return false
}

; Suggestion contents may contain typed personal data. Report only the sink
; failure itself when publication cannot complete, never the trigger or output.
_PrefixLogSuggestionPublishFailure(Err) {
	try LoggerError("PrefixWatcher",
		"Suggestion metrics publication failed: {1}.", Err.Message)
}

; Atomically bind the metric state to the surface that actually won the pixel
; commit, while leaving privacy checks and keystats work outside Critical. The
; keystats's final queue mutation rechecks the same token and marks the record
; published in that transaction, preserving suggested/dismissed pairing even if
; OnChar invalidates the surface during privacy filtering.
_NotifySuggestionShownForSurface(Trigger, Output, Category, IsPrivate,
	SurfaceToken) {
	global _KLLastShownSuggestion
	PreviousCritical := Critical("On")
	try {
		if !TooltipSurfaceTokenIsCurrent(SurfaceToken)
			return false
		Prev := _KLLastShownSuggestion
		if (IsObject(Prev) and _PrefixSuggestionRecordIsPublished(Prev)
			and Prev.Trigger == Trigger
			and Prev.Output == Output) {
			Prev.SurfaceToken := SurfaceToken
			return true
		}
		Record := { Trigger: Trigger, Output: Output, Category: Category,
			IsPrivate: IsPrivate ? true : false, SurfaceToken: SurfaceToken,
			SuggestedPublished: false }
		_KLLastShownSuggestion := Record
	} finally {
		Critical(PreviousCritical)
	}

	; Replacement dismissed the old visible suggestion at the atomic surface
	; commit. This log is about that old owner and is independent of whether the
	; new surface survives its guarded suggested publication below.
	if IsObject(Prev)
		_KLEmitSuggestionDismissed(Prev)
	if IsPrivate
		return true

	Published := false
	try Published := KL_LogHotstringSuggestedGuarded(Trigger, Output,
		Category, TooltipSurfaceTokenIsCurrent.Bind(SurfaceToken),
		_PrefixSuggestionMarkPublished.Bind(Record))
	catch as Err
		_PrefixLogSuggestionPublishFailure(Err)
	if Published
		return true

	; Guard rejection means the surface changed during privacy/context work.
	; Remove only this record; a newer callback may already own the global.
	_PrefixClearSuggestionIfOwned(Record, SurfaceToken)
	return false
}

; Decide which ``h_type`` value to log for a fired hotstring. The richest
; source is the matching active suggestion: its TOML Category names the
; group ("autocorrection", "personal", "magickey"…) and is far more
; informative than HS's generic "unknown". When the fire happens without
; a preceding suggestion (single-char-after-magic-key triggers that fire
; below the prefix watcher's MIN_PREFIX_LEN, or fires that race the
; tooltip render), fall back to a basic star/endchar tag derived from
; ``Spec.Star`` so the field is never empty.
_ResolveFireHType(Spec) {
	global _KLLastShownSuggestion
	Prev := _KLLastShownSuggestion
	if (IsObject(Prev) and Prev.Trigger == Spec.Trigger) {
		return Prev.Category
	}
	return (Spec.HasOwnProp("Star") and Spec.Star) ? "star" : "endchar"
}

; The category a fired Spec is logged and WPM-coloured with. A repeat fallback
; Spec carries the magic-key category of the registry it was built beside, so it
; is normalised here, once, for the atomic caller and every deferred owner
; (Notepad, terminal): a doubling is a neutral ``repeat_key`` source, never a
; coloured magic-key correction.
_ResolveFireCategory(Spec) {
	if (Spec.HasOwnProp("IsRepeat") and Spec.IsRepeat)
		return MenuCommand.REPEAT_KEY
	return Spec.HasOwnProp("Category") ? Spec.Category : ""
}

; Queues the row of a fired Spec. A hotstring that waited for a longer one is
; logged by its own trigger, not by the text typed since.
_PrefixJournalFire(Spec, IsPrivate) {
	_HSE_QueueFireLog(Spec.HasOwnProp("Waited") ? Spec.Waited.Trigger : Spec.Trigger,
		Spec.HasOwnProp("Replacement") ? Spec.Replacement : Spec.Trigger,
		_ResolveFireHType(Spec), _ResolveFireCategory(Spec),
		Spec.HasOwnProp("Section") ? Spec.Section : "", IsPrivate)
}

; Toggle the render/depth guard around an output transaction.  Synthetic
; provenance is enforced by the InputHook's I1 input level, so this guard must
; never suppress a physical character merely because it arrives near a send.
; The buffer reset is now done synchronously by HSE_DispatchMatch's finally
; block (via _ResetPrefixBuffer) before this deferred release fires, so we
; must NOT wipe _PrefixBuffer here — doing so would erase the first
; keystrokes of the next word if the user types quickly after the expansion.
PrefixWatcherSuppress(YesNo) {
	global _PrefixWatcherSuppressed
	if YesNo
		_PrefixWatcherSuppressed += 1
	else
		_PrefixWatcherSuppressed := Max(0, _PrefixWatcherSuppressed - 1)
	; Deliberately does NOT call HSE_Suppress. The render guard and the engine's
	; own suppression are separate on purpose: the engine window exists to filter
	; its OWN SendInput output, and physical input declares itself with
	; IsPhysical=true instead (F46). Delegating here would drop a physical
	; character typed inside a nearby output transaction — pinned by
	; tests/meta/hotstrings/engine/engine/test_hse_physical_input_provenance.ahk, which asserts this call
	; is absent. Any comment elsewhere claiming this function holds both counters
	; is stale; HSE_Suppressed is not part of this contract.
}

; Enqueue a fired-hotstring metrics record and (once) arm the drain timer. O(1)
; and allocation-light so the fire keystroke returns immediately — the heavy
; KL_LogHotstring work (buffer flush, JSONL append, WPM pushes) runs later, off
; the keystroke path, via _HSE_DrainFireLog. Called from _OnPrefixChar on every
; fire in place of a synchronous KL_LogHotstring.
;
; ``IsPrivate`` travels ON the record rather than being applied here: the drain
; is what reaches the sink, and the sink owns the redaction because it is the
; sink that writes the replacement TWICE (once as a field, once inside the
; ``tag`` marker). Redacting at the enqueue would also destroy the exact strings
; the sink measures net_saved_chars and the WPM pushes from.
_HSE_QueueFireLog(Trigger, Replacement, HType, Category, Section, IsPrivate := false) {
	global _HSE_FireLogQueue
	; InputHook callbacks and timers survive native Suspend. A fire reaching this
	; funnel after the lifecycle boundary is not owned by the active generation
	; and must not create deferred work for a paused driver.
	; A space taken back is no hotstring use (magic_key_space.ahk), nor is the
	; result of a typed sum (typed_sum.ahk).
	if A_IsSuspended or Category == MenuCommand.MAGIC_KEY_SPACE or Category == MenuCommand.TYPED_SUMS
		return false
	; Dynamic hotstrings (dt, date, the phone/SSN/IBAN prefixes…) store a
	; CALLABLE in Spec.Replacement and resolve it at fire time. HSE_DispatchMatch
	; resolves it into a local and never writes it back, so the fire paths read
	; the raw property and would hand the Func object straight to the drain —
	; where KL_LogHotstring opens with StrLen(replacement) and throws. That throw
	; lands inside the drain's try, so every date / phone / SSN / IBAN expansion
	; simply vanished from the JSONL and the WPM widget with nothing logged.
	; Neutralise here, at the one funnel every fire path shares, rather than at
	; each call site: the metric records the trigger, never the resolved PII.
	if HasMethod(Replacement)
		Replacement := ""
	_HSE_FireLogQueue.Push({ Trigger: Trigger, Replacement: Replacement,
		HType: HType, Category: Category, Section: Section,
		IsPrivate: IsPrivate ? true : false })
	_HSE_ArmFireLogDrain()
	return true
}

; Whether a deferred callback still owns the current lifecycle and may publish.
; PausedOverride is a deterministic test seam; production callers omit it and
; always read native A_IsSuspended at every mutation boundary.
_PrefixDeferredCanPublish(Generation, PausedOverride := unset) {
	global _PrefixDeferredGeneration
	if (Generation != _PrefixDeferredGeneration)
		return false
	if IsSet(PausedOverride)
		return !PausedOverride
	return !A_IsSuspended
}

; Arm exactly one fire-log owner for the current generation. ArmTimer=false is
; used only by the headless behavior test, which invokes the callback directly.
_HSE_ArmFireLogDrain(ArmTimer := true) {
	global _HSE_FireLogQueue, _HSE_FireLogScheduled
	global _HSE_FireLogScheduledGeneration, _HSE_FireLogTimer
	global _PrefixDeferredGeneration
	global HSE_FIRE_LOG_DEFER_MS
	PreviousCritical := Critical("On")
	try {
		if (_HSE_FireLogQueue.Length == 0 or _HSE_FireLogScheduled or A_IsSuspended)
			return false
		_HSE_FireLogScheduled := true
		_HSE_FireLogScheduledGeneration := _PrefixDeferredGeneration
		if ArmTimer {
			; Negative period = run once after the delay. The delay exceeds the
			; suppress release so this drain is always scheduled to fire AFTER it.
			; Bind freezes the owner: a pre-suspend message already in the queue
			; cannot impersonate a new resume timer by reading mutable globals.
			try _HSE_FireLogTimer := TimerAfter(HSE_FIRE_LOG_DEFER_MS / 1000,
				_HSE_DrainFireLog.Bind(_PrefixDeferredGeneration))
			catch {
				; TimerAfter already emitted the OS failure. Relinquish ownership so
				; the next fire/resume can retry; the durable records stay queued.
				_HSE_FireLogScheduled := false
				_HSE_FireLogScheduledGeneration := -1
				_HSE_FireLogTimer := 0
				return false
			}
		} else {
			_HSE_FireLogTimer := 0
		}
	} finally {
		Critical(PreviousCritical)
	}
	return true
}

; Retire all callbacks carrying captured state. The fired records themselves
; stay queued across suspend; resume transfers them to one fresh generation.
_PrefixInvalidateDeferredEffects() {
	global _PrefixDeferredGeneration, _HSE_FireLogScheduled
	global _HSE_FireLogScheduledGeneration, _HSE_FireLogTimer
	global _PrefixRenderScheduledGeneration, _PrefixRenderTimer
	PreviousCritical := Critical("On")
	try {
		_PrefixDeferredGeneration += 1
		_HSE_FireLogScheduled := false
		_HSE_FireLogScheduledGeneration := -1
		TimerCancel(_HSE_FireLogTimer)
		_HSE_FireLogTimer := 0
		TimerCancel(_PrefixRenderTimer)
		_PrefixRenderTimer := 0
		_PrefixRenderScheduledGeneration := -1
	} finally {
		Critical(PreviousCritical)
	}
	return _PrefixDeferredGeneration
}

; Lifecycle hooks called by core/lifecycle/engine/lifecycle.ahk. Suspend retains the fire batch;
; resume re-arms it exactly once; shutdown drains it before KL_Stop closes the
; durable keystats sinks and then invalidates every remaining timer owner.
HotstringPrefixWatcherOnSuspend() {
	_PrefixRevokeIncompleteFragments()
	_PrefixInvalidateDeferredEffects()
	HotstringPrefixWatcherClearVisibleDecisions()
}

HotstringPrefixWatcherOnResume(ArmTimer := true) {
	return _HSE_ArmFireLogDrain(ArmTimer)
}

; Drains the terminal fire batch without stopping the InputHook, invalidating
; render callbacks, or clearing visible decisions. OnExit is non-interruptible,
; so a successful drain is a reversible refusal gate; permanent teardown runs
; only after every terminal commit has accepted.
HotstringPrefixWatcherPrepareShutdown() {
	global _HSE_FireLogQueue, _HSE_FireLogScheduled
	global _HSE_FireLogScheduledGeneration, _HSE_FireLogTimer
	global _PrefixDeferredGeneration
	if (_HSE_FireLogQueue.Length == 0)
		return true
	OwnerGeneration := _PrefixDeferredGeneration
	PreviousCritical := Critical("On")
	try {
		_HSE_FireLogScheduled := true
		_HSE_FireLogScheduledGeneration := OwnerGeneration
		TimerCancel(_HSE_FireLogTimer)
		_HSE_FireLogTimer := 0
	} finally {
		Critical(PreviousCritical)
	}
	Drained := _HSE_DrainFireLog(OwnerGeneration, false)
	if !Drained and !A_IsSuspended
		_HSE_ArmFireLogDrain()
	return Drained
}

HotstringPrefixWatcherOnShutdown() {
	global _HSE_FireLogQueue, _HSE_FireLogScheduled
	global _HSE_FireLogScheduledGeneration, _PrefixDeferredGeneration
	_PrefixInvalidateDeferredEffects()
	HotstringPrefixWatcherClearVisibleDecisions()
	if (_HSE_FireLogQueue.Length == 0)
		return true
	_HSE_FireLogScheduled := true
	_HSE_FireLogScheduledGeneration := _PrefixDeferredGeneration
	; The process is already terminating, so there is no future idle tick. The
	; keystats shutdown lease permits durable pre-pause rows, while its realtime
	; ROI/WPM sinks remain pause-gated.
	return _HSE_DrainFireLog(_PrefixDeferredGeneration, false)
}

; Put an unprocessed suffix back ahead of records queued by a newer callback.
; The reference swap is atomic and preserves chronological order.
_HSE_RestoreFireLogSuffix(Batch, StartIndex) {
	global _HSE_FireLogQueue
	PreviousCritical := Critical("On")
	try {
		Restored := []
		Loop Batch.Length - StartIndex + 1
			Restored.Push(Batch[StartIndex + A_Index - 1])
		for _, Rec in _HSE_FireLogQueue
			Restored.Push(Rec)
		_HSE_FireLogQueue := Restored
	} finally {
		Critical(PreviousCritical)
	}
}

; Drain every queued fired-hotstring record through KL_LogHotstring. Ownership
; and pause are checked BEFORE the queue swap and again before every sink call.
; A stale/paused callback leaves the batch untouched for one resumed owner.
_HSE_DrainFireLog(Generation := unset, PausedOverride := unset) {
	global _HSE_FireLogQueue, _HSE_FireLogScheduled
	global _HSE_FireLogScheduledGeneration, _HSE_FireLogTimer
	global _PrefixDeferredGeneration
	OwnerGeneration := IsSet(Generation)
		? Generation
		: _HSE_FireLogScheduledGeneration
	CanPublish := IsSet(PausedOverride)
		? _PrefixDeferredCanPublish(OwnerGeneration, PausedOverride)
		: _PrefixDeferredCanPublish(OwnerGeneration)
	if (!_HSE_FireLogScheduled or !CanPublish) {
		; A paused attempt relinquishes its timer lease but never its records.
		PreviousCritical := Critical("On")
		try {
			if (OwnerGeneration == _HSE_FireLogScheduledGeneration) {
				_HSE_FireLogScheduled := false
				_HSE_FireLogScheduledGeneration := -1
				TimerCancel(_HSE_FireLogTimer)
				_HSE_FireLogTimer := 0
			}
		} finally {
			Critical(PreviousCritical)
		}
		return false
	}
	PreviousCritical := Critical("On")
	try {
		CanPublish := IsSet(PausedOverride)
			? _PrefixDeferredCanPublish(OwnerGeneration, PausedOverride)
			: _PrefixDeferredCanPublish(OwnerGeneration)
		if (!_HSE_FireLogScheduled or !CanPublish)
			return false
		_HSE_FireLogScheduled := false
		_HSE_FireLogScheduledGeneration := -1
		TimerCancel(_HSE_FireLogTimer)
		_HSE_FireLogTimer := 0
		Batch := _HSE_FireLogQueue
		_HSE_FireLogQueue := []
	} finally {
		Critical(PreviousCritical)
	}
	PublishGuard := IsSet(PausedOverride)
		? _PrefixDeferredCanPublish.Bind(OwnerGeneration, PausedOverride)
		: _PrefixDeferredCanPublish.Bind(OwnerGeneration)
	for Index, Rec in Batch {
		CanPublish := PublishGuard.Call()
		if !CanPublish {
			_HSE_RestoreFireLogSuffix(Batch, Index)
			return false
		}
		; A bare try here swallowed a TypeError for weeks with no trace at all.
		; The drain is the last stop before the metrics pipeline, so a failure
		; must at least name itself instead of silently dropping the record.
		try {
			Consumed := KL_LogHotstring(Rec.Trigger, Rec.Replacement, Rec.HType,
				"", Rec.Category, Rec.Section, Rec.IsPrivate, PublishGuard)
			; A false return caused by lifecycle loss means none of this fire is
			; owned any more. Put it and the untouched suffix back for resume.
			if (Consumed is Integer and !Consumed) {
				_HSE_RestoreFireLogSuffix(Batch, Index)
				; A non-lifecycle refusal means an older typing snapshot still owns
				; publication. Re-arm the retained suffix; suspend itself leaves the
				; queue dormant until the explicit resume transfer.
				if !IsSet(PausedOverride)
					_HSE_ArmFireLogDrain()
				return false
			}
		} catch as Err {
			; The failure line names the trigger so the dropped record is
			; identifiable — but a private trigger is itself a fragment of the
			; secret ("@iban★" says which secret followed), and this log rotates
			; alongside the one the redaction exists to protect.
			Named := Rec.IsPrivate ? PersonalInfoRedactForLog(Rec.Trigger) : Rec.Trigger
			try LoggerError("PrefixWatcher", "Fire-log drain failed for trigger '{1}': {2}.", Named, Err.Message)
			; The row has no durable owner yet. Retain it and the untouched suffix;
			; shutdown consumes the false result and refuses process teardown rather
			; than turning a sink exception into silent telemetry loss.
			_HSE_RestoreFireLogSuffix(Batch, Index)
			if !IsSet(PausedOverride)
				_HSE_ArmFireLogDrain()
			return false
		}
	}
	; A fire can arrive while the detached batch drains. Its enqueue normally
	; arms the next owner; this fallback closes the re-entrancy edge if lifecycle
	; invalidation landed between that push and its arm.
	_HSE_ArmFireLogDrain()
	return true
}

; Rebuild the auxiliary file catalogue from CURRENT Features without restarting
; the InputHook. _TriggerSet feeds deferred near-miss analytics; _PrefixIndex is
; retained for catalogue diagnostics and compatibility tests. Neither selects a
; tooltip row — HSE_PreviewNextDecision owns that live answer. No-op when the
; watcher is not running (both catalogues are intentionally empty then).
HotstringPrefixWatcherRebuildIndex() {
	global _PrefixInputHook, _PrefixIndex, _TriggerSet, _PREFIX_WATCHER_CATEGORIES
	global _HS_CACHE_ROWS
	if !_PrefixInputHook {
		return
	}
	; Pause invariant: SetTimer callbacks bypass native Suspend, and the sibling
	; InputHook callbacks (_OnPrefixChar / _OnPrefixKeyDown) all early-return on
	; A_IsSuspended. Mirror that here so a rebuild armed before Pause does not
	; quietly churn the index while the user expects the watcher to be silent.
	; Record the deferred request so Ergopti_OnSuspendResume can replay it — a live
	; section toggle made during pause must not leave near-miss analytics stale after
	; resume (deferred-replay pattern, like LLM_Menu_OnResume).
	if A_IsSuspended {
		global _PrefixIndexRebuildPending := true
		return
	}
	; Build-then-swap so a deferred near-miss scan never observes an empty or
	; partially-populated catalogue mid-rebuild. The reader sees either the old
	; complete maps or the new complete maps.
	NewIndex := Map()
	NewSet := Map()
	_rebuildStart := A_TickCount
	; Make sure the precompiled cache is loaded BEFORE we decide per category which
	; path to take. HotstringsCacheEnsure is idempotent (a no-op after the first
	; call, which normally happens during boot HSE registration), but the boot-tail
	; warm-up rebuild is armed by its own SetTimer and could, on an unlucky ordering,
	; fire before any LoadHotstringsSection has loaded the cache — in which case
	; _PrefixWatcherCategoryIsCached would wrongly fall back to the cold-disk TOML
	; scan (the 6422 ms boot-tail rebuild seen in the logs). Ensuring it here makes
	; the in-memory path the guaranteed choice for every bundled category.
	_ensureStart := A_TickCount
	try HotstringsCacheEnsure()
	_ensureMs := TickElapsed(_ensureStart)
	; Build each category from the in-memory precompiled cache when available
	; (_HS_CACHE_ROWS, populated once at boot for the HSE fast path) instead of
	; re-reading + regex-parsing its TOML from disk. The disk rescan was the cost
	; of the multi-second deferred rebuild: the SAME 3180-trigger index measured
	; 157 ms once the OS file cache was warm but 3031 ms on the cold read right
	; after a reload (magickey.toml alone is ~2119 entries), and that 3 s monopolised
	; the thread so the tray menu could not open. Personal (never cached — its TOML
	; is user-relocatable) and any cache-miss still take the TOML path; both feed the
	; identical _AddTriggerVariants pipeline so the index is byte-identical to the
	; old behaviour (pinned by test_prefix_index_cache_equiv).
	_cachedCats := 0
	_tomlCats := 0
	_buildStart := A_TickCount
	; The language packs are bundled categories too; they are declared in the
	; shared index rather than listed here, so a new language needs no code.
	_WatchedCategories := _PREFIX_WATCHER_CATEGORIES.Clone()
	for _, Pack in HotstringsLanguagePacks() {
		for _, Stem in Pack["categories"]
			_WatchedCategories.Push(HotstringsLanguageGroupId(Pack["id"], Stem))
	}
	for _, Category in _WatchedCategories {
		if _PrefixWatcherCategoryIsCached(Category) {
			_RegisterCategoryTriggersFromCache(Category, NewIndex, NewSet)
			_cachedCats += 1
		} else {
			_RegisterCategoryTriggers(Category, NewIndex, NewSet)
			_tomlCats += 1
		}
		; A section a layout extension binds (the magic key's repeat corrections
		; on Ergopti) is indexed from the extension's file, as it is registered.
		for Section, BoundPath in HotstringsBoundSections(Category) {
			_RegisterCategoryTriggers(Category, NewIndex, NewSet, BoundPath, Section)
			_tomlCats += 1
		}
	}
	; Extension packs. The six categories above enumerate FILES the driver ships;
	; the engine additionally registers every other *.toml under
	; PersonalHotstringsDir. Indexing only the six meant a pack expanded correctly
	; and could never be previewed — and the config window still offered it a
	; per-pack tooltip colour, a setting with nothing behind it.
	PersonalFileControls.BuildPreview(NewIndex, NewSet)
	_extPacks := PersonalFileControls.inventory.Length
	global _HotstringExtensionPacks, Features
	for Request in HotstringExtensions_RegistrationPlan(Features, _HotstringExtensionPacks, IsCategoryGated("Hotstrings")) {
		_RegisterExtPackTriggers(Request.path, Request.category, NewIndex, NewSet, Request.section)
		_extPacks += 1
	}
	_buildMs := TickElapsed(_buildStart)
	; Listed here, on the deferred rebuild, rather than after the first word typed.
	_NearMissEnds(NewSet)
	_PrefixIndex := NewIndex
	_TriggerSet := NewSet
	; Bundled categories now rebuild from memory (no FileRead, no regex); only
	; personal still parses TOML. Permanent instrumentation: the trigger count +
	; wall time catch a regression that reintroduces the cold-disk cost, while the
	; ensure/build split + cache/toml tally localise any residual wall-clock
	; (cache-load vs the in-memory build loop) and confirm the fast path stays live
	; (cache=0 toml=6 would mean the cache path silently broke).
	try LoggerInfo("PrefixWatcher",
		"Index rebuilt: {1} trigger(s) in {2} ms (ensure={3}ms build={4}ms cache={5} toml={6} ext={7} rows={8}).",
		NewSet.Count, TickElapsed(_rebuildStart), _ensureMs, _buildMs, _cachedCats, _tomlCats, _extPacks,
		(IsSet(_HS_CACHE_ROWS) ? _HS_CACHE_ROWS.Count : "unset"))
	; A just-disabled section may still have a tooltip on screen — hide it so the
	; preview cannot outlive the expansion it was advertising.
	TooltipHide("LiveToggleRebuild", true)
}

; Stop the InputHook and clear the index. Useful when the user disables the
; preview from the tray menu or before reloading.
HotstringPrefixWatcherStop() {
	global _PrefixInputHook, _PrefixIndex
	_PrefixRevokeIncompleteFragments()
	TooltipPositionWarmStop()
	if IsSet(LLM_Bridge_CancelPrefixObserver)
		LLM_Bridge_CancelPrefixObserver()
	; Stop is a terminal lifecycle boundary (the sole production caller is the
	; global shutdown handler). Retire every timer owner before clearing state so
	; no captured callback can publish after teardown.
	_PrefixInvalidateDeferredEffects()
	try _PrefixInputHook.Stop()
	_PrefixInputHook := 0
	_PrefixIndex := Map()
	_PrefixSetBuffer("")
	TooltipHide("WatcherStop")
	; Close out any tooltip that was on screen — the user disabling the
	; watcher mid-suggestion is functionally a dismissal, not a fire.
	_NotifySuggestionDismissed()
}




; ============================================================
; ============================================================
; ======= 2/ InputHook & buffer logic =======================
; ============================================================
; ============================================================

; Configure and start the pass-through InputHook. Visible mode (``V``) means
; every keystroke also reaches its normal destination — the watcher only
; observes. ``L0 I0`` disables length-based termination; the hook stays alive
; until HotstringPrefixWatcherStop is called.
_StartInputHook() {
	global _PrefixInputHook
	_PrefixRevokeIncompleteFragments()
	; I1 filters only low-level synthetic input (the driver's SendInput/Event
	; bursts use the default SendLevel 0) while preserving every physical key.
	; This is event provenance, unlike the former 60-ms time window that also
	; discarded real typing after a hotstring expansion.
	Hook := InputHook("V L0 I1")
	Hook.KeyOpt("{All}", "+N")            ; notify OnKeyDown for every key
	Hook.OnChar    := _OnPrefixCharGuarded
	Hook.OnKeyDown := _OnPrefixKeyDownGuarded
	_PrefixInputHook := Hook
	try Hook.Start()
	catch {
		_PrefixInputHook := 0
		throw
	}
}

; InputHook permanently disables one of its callbacks when an exception escapes
; that callback. Keep this boundary outside both the profiler and the workers so
; setup calls added before their narrower try regions cannot silence the hook.
; Critical from the first line: on a busy machine the checks before _OnPrefixChar can
; outlive the time a new thread is left alone, and the next character overtook this one.
_OnPrefixCharGuarded(IH, Char) {
	PreviousCritical := Critical("On")
	try {
		if !_PrefixHookStillCurrent(IH)
			return
		try _OnPrefixCharProfiled(IH, Char)
		catch as Err
			try LoggerError("PrefixWatcher", "OnChar callback failed: {1}.", Err.Message)
	} finally Critical(PreviousCritical)
}

; Critical as for a character: a Backspace the next letter overtook erased that letter
; from the buffers, and left on the screen the one it had erased there.
_OnPrefixKeyDownGuarded(IH, VK, SC) {
	PreviousCritical := Critical("On")
	try {
		if !_PrefixHookStillCurrent(IH)
			return
		try _OnPrefixKeyDown(IH, VK, SC)
		catch as Err
			try LoggerError("PrefixWatcher", "OnKeyDown callback failed: {1}.", Err.Message)
	} finally Critical(PreviousCritical)
}

; Queued callbacks cannot acquire the replacement hook's input context.
_PrefixHookStillCurrent(IH) {
	global _PrefixInputHook
	return IsObject(IH) && IsObject(_PrefixInputHook)
		&& ObjPtr(IH) == ObjPtr(_PrefixInputHook)
}

; Existing buffers own incomplete visible units; no second pending-text queue.
_PrefixHasIncompleteFragment() {
	global HSE_Buffer, _PrefixBuffer
	return (HSE_Buffer != "" && _TextCompleteTailScalar(HSE_Buffer) == "")
		|| (_PrefixBuffer != "" && _TextCompleteTailScalar(_PrefixBuffer) == "")
		|| (IsSet(LLM_Bridge_HasIncompleteInput) && LLM_Bridge_HasIncompleteInput())
}

; Caret/lifecycle boundaries cannot join a low unit to a previous input owner.
_PrefixRevokeIncompleteFragments() {
	global HSE_Buffer, _PrefixBuffer, _PrefixFocusedControlToken
	if (HSE_Buffer != "" && _TextCompleteTailScalar(HSE_Buffer) == "")
		|| (_PrefixBuffer != "" && _TextCompleteTailScalar(_PrefixBuffer) == "")
		_PrefixInvalidateInputContext(_PrefixFocusedControlToken, false)
	else if IsSet(LLM_Bridge_DiscardIncompleteInput)
		LLM_Bridge_DiscardIncompleteInput()
}

; Context probes are needed before a split scalar can join the old mirrors.
; Complete BMP/chunk admission keeps its existing single context check.
_PrefixPrepareScalarContext(Char, ContextFn := unset, IH := 0) {
	if !_PrefixHasIncompleteFragment() && (Char == "" || _TextCompleteTailScalar(Char) != "")
		return 0
	_PrefixApplyIdleReset(A_TickCount)
	if !(IsSet(ContextFn) ? ContextFn.Call() : _PrefixEnsureInputContext())
		return -1
	if A_IsSuspended || (IsObject(IH) && !_PrefixHookStillCurrent(IH))
		return -1
	if _PrefixHasIncompleteFragment() && Char != "" {
		FirstUnit := NumGet(StrPtr(Char), 0, "UShort")
		if !(FirstUnit >= 0xDC00 && FirstUnit <= 0xDFFF)
			_PrefixRevokeIncompleteFragments()
	}
	return 1
}

; Stamp only completed characters, including a pair split across callbacks.
_PrefixStampCompletedInput(Char) {
	global HSE_Buffer
	; A half waiting at the end of the buffer goes with this key; alone, it is
	; no character and the loop leaves it out.
	Waiting := _TextCompleteTailScalar(HSE_Buffer) == ""
	Observed := Waiting ? SubStr(HSE_Buffer, -1) . Char : Char
	ObservedTick := A_TickCount
	for DeliveredChar in _TextCodepoints(Observed) {
		if _TextCompleteTailScalar(DeliveredChar) != ""
			AppState_TouchLastSentKey(DeliveredChar, ObservedTick)
	}
}

; Profiling shim around _OnPrefixChar: times the entire per-keystroke match +
; render path with sub-millisecond precision and logs only keystrokes slower than
; the threshold (see metrics/engine/perf/hotpath_profiler.ahk). The InputHook binds here rather
; than directly to _OnPrefixChar so the timing wraps every one of the hot
; function's return paths without touching the function itself. Timing does not
; require the character: passing it would disclose typing at WARNING level.
_OnPrefixCharProfiled(IH, Char) {
	_HotStart := HotPath_Now()
	_OnPrefixChar(IH, Char)
	HotPath_LogIfSlow("OnChar", _HotStart)
}

; Snapshot the exact tooltip owner alongside a RAM mutation. Generations alone
; are not sufficient: an active surface can be replaced without the buffer text
; changing, and the request serial closes the pending-request half of that ABA.
_PrefixCaptureTooltipOwner() {
	global _TooltipGeneration, _TooltipActiveSurface, _TooltipRequestSerial
	return {
		Generation: _TooltipGeneration,
		Surface: _TooltipActiveSurface,
		RequestSerial: _TooltipRequestSerial
	}
}

_PrefixTooltipOwnerStillCurrent(Owner) {
	global _TooltipGeneration, _TooltipActiveSurface, _TooltipRequestSerial
	if !(IsObject(Owner) and Owner.HasOwnProp("Generation")
		and Owner.HasOwnProp("Surface")
		and Owner.HasOwnProp("RequestSerial"))
		return false
	if (!(Owner.Generation is Integer)
		or !(Owner.RequestSerial is Integer)
		or Owner.Generation != _TooltipGeneration
		or Owner.RequestSerial != _TooltipRequestSerial)
		return false
	if IsObject(Owner.Surface) {
		return IsObject(_TooltipActiveSurface)
			and ObjPtr(Owner.Surface) == ObjPtr(_TooltipActiveSurface)
	}
	return !IsObject(_TooltipActiveSurface)
}

; Commit the in-memory half of an input-context invalidation. The caller owns
; serialization: production callers enter Critical before invoking this helper.
; Keeping the state transition separate from its tooltip/analytics effects lets
; a synthetic sender commit BOTH buffers and its OS keystroke in one short
; transaction without dragging GUI or file-backed logging under Critical.
; @param FocusToken {Integer} New focused-control identity, or 0 while unknown.
; @param KnownBoundary {Boolean} Whether the new run starts at a word boundary.
; @param AtLineStart {Boolean} Whether the caret is at the start of an empty
;        input line (HSE_StartIsLineStart).
; @return {Object} Immutable state needed by the post-commit effects phase.
_PrefixCommitInputContext(FocusToken := 0, KnownBoundary := true, AtLineStart := false, WordCaret := "unsure") {
	global _PrefixBuffer, _PrefixFocusedControlToken, _PrefixInputContextGeneration
	ClearedBuffer := _PrefixBuffer
	HSE_FeedReset(KnownBoundary, true, AtLineStart, WordCaret)
	ContentGeneration := _PrefixSetBuffer("")
	_PrefixFocusedControlToken := FocusToken
	_PrefixInputContextGeneration += 1
	if IsSet(LLM_Bridge_DiscardIncompleteInput)
		LLM_Bridge_DiscardIncompleteInput()
	return {
		ClearedBuffer: ClearedBuffer,
		Generation: _PrefixInputContextGeneration,
		ContentGeneration: ContentGeneration,
		TooltipOwner: _PrefixCaptureTooltipOwner()
	}
}

; Run the side effects for a committed context transition. This stays separate
; from _PrefixCommitInputContext so a synthetic sender can emit its OS key first,
; then enters one short Critical transaction to validate and retire the exact
; tooltip owner. TooltipHide detaches pixels synchronously and defers disposal.
_PrefixFinishInputContext(Commit) {
	PreviousCritical := Critical("On")
	try {
		if !_PrefixInputCommitStillCurrent(Commit)
			return false
		_ResetPrefixBuffer(false, Commit.ClearedBuffer)
	} finally {
		Critical(PreviousCritical)
	}
	return true
}

; A RAM commit and its presentation work are separated specifically to keep GUI
; and analytics outside Critical. That creates an async boundary: a newer input
; can publish another context before the old finalizer runs. Both generations
; are required because text can return to the same value (ABA) while focus or
; boundary knowledge changes independently. The tooltip owner additionally
; rejects a new surface/request published without another text mutation.
_PrefixInputCommitStillCurrent(Commit) {
	global _PrefixInputContextGeneration, _PrefixContentGeneration
	if !IsObject(Commit)
		return false
	if !Commit.HasOwnProp("Generation") or !(Commit.Generation is Integer)
			or !Commit.HasOwnProp("ContentGeneration")
			or !(Commit.ContentGeneration is Integer)
		return false
	if (Commit.Generation != _PrefixInputContextGeneration
		or Commit.ContentGeneration != _PrefixContentGeneration)
		return false
	return Commit.HasOwnProp("TooltipOwner")
		and _PrefixTooltipOwnerStillCurrent(Commit.TooltipOwner)
}

; Clear the engine and preview as one input-context transaction. The RAM commit
; stays separate from its finalizer so a synthetic sender can emit atomically;
; the finalizer then uses its own short Critical owner-check + pure pixel detach.
; Logging and retired-Gui disposal remain deferred off the keyboard transaction.
; @param FocusToken {Integer} New focused-control identity, or 0 while unknown.
; @param KnownBoundary {Boolean} Whether the new run starts at a word boundary.
; @param AtLineStart {Boolean} Whether the caret is at the start of an empty
;        input line (HSE_StartIsLineStart).
; @return {Integer} Published input-context generation.
_PrefixInvalidateInputContext(FocusToken := 0, KnownBoundary := true, AtLineStart := false, WordCaret := "unsure") {
	PreviousCritical := Critical("On")
	try {
		Commit := _PrefixCommitInputContext(FocusToken, KnownBoundary, AtLineStart, WordCaret)
	} finally {
		Critical(PreviousCritical)
	}
	_PrefixFinishInputContext(Commit)
	return Commit.Generation
}

; Starts a new word when the user paused longer than hotstrings.idle_reset_seconds
; since the previous observed keystroke, then stamps this one. Both InputHook
; callbacks call it: OnKeyDown sees every physical key (characters, Backspace,
; navigation) first, and OnChar covers a character whose keydown it did not
; observe; the second call of one keystroke reads a zero gap.
; @param NowTick {Integer} Tick of the current keystroke.
; @returns {Boolean} True when the context was reset.
_PrefixApplyIdleReset(NowTick) {
	global _PrefixLastKeyTick, _PrefixBuffer, _PrefixFocusedControlToken
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart
	global _PrefixIdleForgotten, _PrefixInputContextGeneration, _PrefixContentGeneration
	LastTick := _PrefixLastKeyTick
	_PrefixLastKeyTick := NowTick
	IdleSeconds := HSE_IdleResetSecondsCurrent()
	if !HSE_IdleResetsWord(LastTick, NowTick, IdleSeconds)
		return false
	; Nothing to forget: keep the generations and the tooltip owner untouched.
	if (HSE_Buffer == "" and _PrefixBuffer == "" and HSE_StartIsWordBoundary
		and !_PrefixHasIncompleteFragment())
		return false
	Forgotten := { Buffer: HSE_Buffer, Preview: _PrefixBuffer,
		Boundary: HSE_StartIsWordBoundary, LineStart: HSE_StartIsLineStart,
		Fragment: _PrefixHasIncompleteFragment() }
	; The caret has not moved: a quotation opened before the pause stays open.
	if (HSE_PrivateAncestry == "")
		TypographyLayer_Hold(HSE_Buffer)
	Forgotten.Held := HSE_PrivateAncestry == "" ? StrLen(HSE_Buffer) : 0
	_PrefixInvalidateInputContext(_PrefixFocusedControlToken, true, , "here")
	; A Backspace that follows still edits the word typed before the pause:
	; _PrefixRestoreIdleForgottenWord gives it back as long as nothing else
	; changed the context since this reset.
	Forgotten.Generation := _PrefixInputContextGeneration
	Forgotten.ContentGeneration := _PrefixContentGeneration
	_PrefixIdleForgotten := Forgotten
	if LoggerIsDebugEnabled()
		LoggerDebug("PrefixWatcher", "Idle reset: {1} ms without typing (limit {2} s) — new word.",
			NowTick - LastTick, IdleSeconds)
	return true
}

; Verify that the next character still targets the control which owns the two
; buffers. An explicit token is a deterministic test seam; production callers
; omit it and use the WindowInfo adapter. Failure to resolve focus is fail-closed:
; discard any armed expansion and ignore this character rather than backspacing
; against an unverifiable target.
; @param FocusToken {Integer} Optional focused-control token override.
; @return {Boolean} True when the character may safely enter the buffers.
_PrefixEnsureInputContext(FocusToken := unset) {
	global _PrefixBuffer, _PrefixFocusedControlToken, HSE_Buffer, HSE_StartIsWordBoundary
	global HSE_StartIsLineStart
	if !IsSet(FocusToken)
		FocusToken := WIGetFocusedControlToken()
	if !FocusToken {
		if (_PrefixFocusedControlToken or _PrefixBuffer != "" or HSE_Buffer != "")
			_PrefixInvalidateInputContext(0, false)
		return false
	}
	if (_PrefixFocusedControlToken != FocusToken) {
		; An unresolved probe deliberately marks the left context unknown. Preserve
		; that verdict when focus becomes observable again; otherwise ignored text
		; could be mistaken for a word boundary and a suffix could backspace it.
		; A terminal Enter publishes the unknown token too, and the empty prompt
		; line it promised (HSE_StartIsLineStart) is still the one being bound.
		Unbound := (_PrefixFocusedControlToken == 0)
		KnownBoundary := Unbound ? HSE_StartIsWordBoundary : true
		_PrefixInvalidateInputContext(FocusToken, KnownBoundary, Unbound and HSE_StartIsLineStart,
			Unbound ? "rebound" : "elsewhere")
	}
	return true
}

; Whether a held Ctrl is AltGr's own and not the user's. On a standard AltGr
; layout Windows adds a fake LCtrl to every AltGr press, so Ctrl held with AltGr
; is AltGr typing a character. A Kana-style AltGr (SC138 on VK_OEM_8) adds no
; Ctrl at all: a Ctrl held with it is the user's, and Ctrl+AltGr+V pasted while
; the hotstring buffers kept a context no longer on screen, so a later
; expansion could backspace over the pasted text. QWERTY's right Alt is a
; plain Alt and adds none either: a real Ctrl+RAlt+V is the user's Ctrl chord.
; @param RAltDown {Boolean} RAlt physically down.
; @param AltGrKeyDown {Boolean} SC138 physically down.
; @return {Boolean}
_PrefixAltGrMasksCtrl(RAltDown, AltGrKeyDown) {
	return KS_AltGrAddsFakeLCtrl() and (RAltDown or AltGrKeyDown)
}

; Whether a modifier key itself went down: Shift, Ctrl, Alt, Win, either side.
; @param VK {Integer} The virtual key.
; @returns {Boolean}
_PrefixIsModifierVK(VK) {
	return (VK >= 0x10 and VK <= 0x12) or (VK >= 0xA0 and VK <= 0xA5) or VK == 0x5B or VK == 0x5C
}

; Whether modifier key Name is down, physically or logically: a tap-hold's
; synthetic hold (CapsLock held as Ctrl) is down for the application without
; any physical Ctrl. A global holding a function so tests can stand in for the
; keyboard.
global _PrefixModifierIsDown := (Name) => (GetKeyState(Name, "P") or GetKeyState(Name)) ? true : false

; Whether the key going down is struck as a shortcut: Ctrl, Alt or Win held,
; Shift added or not. AltGr is typing: on a standard AltGr layout the right Alt
; is AltGr and Windows adds a fake LCtrl to it; on a Kana-style layout AltGr
; is VK_OEM_8, no modifier at all. On a layout without AltGr the right Alt is
; a plain Alt.
; @returns {Boolean}
_PrefixShortcutModifierHeld() {
	global _PrefixModifierIsDown
	IsDown := _PrefixModifierIsDown
	RAltIsAltGr := KS_AltGrAddsFakeLCtrl()
	if ((IsDown.Call("LControl") or IsDown.Call("RControl"))
			and !(RAltIsAltGr and IsDown.Call("RAlt")))
		return true
	if (IsDown.Call("LAlt") or (!RAltIsAltGr and IsDown.Call("RAlt")))
		return true
	return IsDown.Call("LWin") or IsDown.Call("RWin")
}

; Takes the expansion undo record on the key after an expansion. A modifier
; pressed alone keeps it, so Shift+Backspace still restores; Ctrl, Alt or Win
; with Backspace stay the application's, as on macOS and Linux.
; @param VK {Integer} The key going down.
; @returns {Boolean} True when HSE_UndoExpansion owns this Backspace.
_PrefixTakeUndoOnKeyDown(VK) {
	global HSE_Undoable, _MagicKeySpacePending
	if (!IsObject(HSE_Undoable) && !IsObject(_MagicKeySpacePending)) || _PrefixIsModifierVK(VK)
		return false
	Undo := HSE_Undoable
	HSE_Undoable := ""
	; The space after a magic-key expansion goes first, as any character does.
	if MagicKeySpace_OnKeyDown(Undo, VK == 0x08 && !_PrefixShortcutModifierHeld()) || !IsObject(Undo)
		return false
	; The application's own undo brings an erased text back: the user keeps it.
	if (VK == 0x5A && Undo.HasOwnProp("OnUndone") && _PrefixShortcutModifierHeld())
		Undo.OnUndone.Call()
	if (VK != 0x08 || _PrefixShortcutModifierHeld())
		return false
	return HSE_UndoExpansion(Undo)
}

; Whether a key relocates the focus under Ctrl without an OnChar.
; @param VK {Integer} The key going down.
; @returns {Boolean}
_PrefixIsFocusChordVK(VK) {
	return VK == 0x46   ; F — Find box
		or VK == 0x4C   ; L — browser address/location control
}

; Handle the two genuine Ctrl chords proven to relocate focus without OnChar.
; AltGr synthesizes Ctrl on a standard layout, so RAlt/SC138 ownership is
; resolved by the caller (_PrefixAltGrMasksCtrl) and excludes that path.
; @return {Boolean} True when the chord consumed the context-reset decision.
_PrefixHandleCtrlContextChord(VK, CtrlHeld, AltGrHeld) {
	if (!CtrlHeld or AltGrHeld or !_PrefixIsFocusChordVK(VK))
		return false
	; Focus usually moves only after this keydown callback returns. Publish an
	; unknown token now; the next OnChar binds the new control generation.
	; Ctrl+L selects the whole address of a browser's address bar: typing or a
	; Backspace replaces it, and a further Backspace finds an empty field. In a
	; terminal Ctrl+L redraws the screen and keeps the line being typed.
	_PrefixInvalidateInputContext(0, true, VK == 0x4C and !_PrefixTerminalHostFocused())
	return true
}

; Whether the key going down is struck with Ctrl as the delete-previous-word
; and select-all modifier: a real Ctrl (never AltGr's fake LCtrl, which
; _PrefixShortcutModifierHeld already reads as typing), Shift allowed, and no
; Alt or Win, which make other commands of the same key.
; @returns {Boolean}
_PrefixWordDeleteChordHeld() {
	global _PrefixModifierIsDown
	IsDown := _PrefixModifierIsDown
	; AltGr holds the right Alt, which the Alt reading below refuses.
	CtrlDown := IsDown.Call("LControl") or IsDown.Call("RControl")
	AltDown := IsDown.Call("LAlt") or IsDown.Call("RAlt")
	WinDown := IsDown.Call("LWin") or IsDown.Call("RWin")
	return CtrlDown and !AltDown and !WinDown
}

; Whether the focused window is a terminal (Windows Terminal, conhost,
; mintty…), whose line editor submits on Enter and ignores a Backspace at the
; start of an empty prompt. Reads the output-host owner the dispatch uses.
; @returns {Boolean}
_PrefixTerminalHostFocused() {
	Host := OutputHostResolve(false)
	return Host["Valid"] and _HSE_IsTerminalInputHost(Host["Exe"])
}

; Replace the physical wrapping symbol with a selection wrapper as one
; status-bearing transaction. SendInstant prepares the clipboard before its Prefix
; is injected, so a failed preparation leaves the already-visible symbol intact.
; Both buffers are invalidated only after the wrapped text was actually emitted.
_PrefixTryWrapSelection(Selection, Pair) {
	global _PrefixFocusedControlToken
	Left := Pair["left"]
	Right := Pair["right"]
	PrefixWatcherSuppress(true)
	try {
		; The pass-through InputHook already delivered Char. Keeping its erase in
		; SendInstant's Prefix prevents a clipboard failure from deleting the only
		; output that still truthfully represents the user's keystroke.
		Wrapped := SendInstant(Left . Selection . Right, "{BackSpace}")
		; A physical InputHook callback can interrupt TooltipHide. Resetting the
		; preview first and the engine second therefore exposed a window where the
		; next key entered only one buffer. Publish the new input context through
		; the shared atomic pair, while retaining ownership of the focused control.
		if Wrapped
			_PrefixInvalidateInputContext(_PrefixFocusedControlToken, true, , "gone")
	} finally {
		PrefixWatcherSuppress(false)
	}
	return Wrapped
}

; Decide the watcher state from the engine's already-committed screen effect.
; The completion key is not itself proof of a boundary: a consumed delimiter is
; absent from the screen, so its replacement can immediately prefix a cascade.
_PrefixPostFireDecision(Effect, EngineBuffer, MaxBufferLen) {
	if !(IsObject(Effect) and Effect.HasOwnProp("ClearAll")
		and Effect.HasOwnProp("KnownBoundaryAfter"))
		return { Reset: true, Buffer: "", Schedule: false }
	if Effect.ClearAll or Effect.KnownBoundaryAfter
		return { Reset: true, Buffer: "", Schedule: false }
	NextBuffer := _TextTailWithinUnits(EngineBuffer, MaxBufferLen)
	return {
		Reset: NextBuffer == "",
		Buffer: NextBuffer,
		Schedule: NextBuffer != ""
	}
}

_PrefixCommitPostFireEffect(Effect) {
	global HSE_Buffer, _MAX_BUFFER_LEN
	Decision := _PrefixPostFireDecision(Effect, HSE_Buffer, _MAX_BUFFER_LEN)
	if Decision.Reset {
		_ResetPrefixBuffer(true)
		return false
	}
	; Retire the pre-fire pixels and decision owner before publishing the cascade
	; buffer. Leaving them visible through the render/UIA debounce window made the
	; old answer claimable after its trigger had already fired.
	_PrefixRetireConsumedSuggestion("PostFire")
	_PrefixSetBuffer(Decision.Buffer)
	; A buffer that is not reset holds a word, so it is always asked about.
	_PrefixScheduleRender()
	return Decision.Schedule
}

; OnChar — called for every printable character produced by the active
; keyboard layout. We keep this fast: append, trim, lookup, render. Anything
; heavy belongs out of the hot path.
; Wrapped in try so that any exception from _LookupAndRender / TooltipShow
; does not silently kill the InputHook callback chain — AHK v2 stops invoking
; the OnChar callback permanently if an unhandled error propagates out of it.
_OnPrefixChar(IH, Char, PrefeedFn := unset, ContextFn := unset) {
	global _PrefixBuffer, _MAX_BUFFER_LEN, _PrefixWatcherSuppressed, HSE_Suppressed, HSE_Buffer
	global _PrefixPrivateResidue, HSE_LastEndChar, HSE_TypoNbspStripped
	global _HSE_TerminalOwner, _UIA_SelectionCache
	; Serialize from admission, before any observer can yield and reorder ★.
	; LLM mirroring is RAM-only; its ancillary work owns a deferred callback.
	PreviousCritical := Critical("On")
	; A hook's own callback began interruptible and its guard took Critical: the wrap of a
	; selection must still give it back.
	if IsObject(IH)
		PreviousCritical := "Off"
	; Every stretch of this callback is a segment of its own, so a slow OnChar line
	; names the stretch that grew instead of leaving it unattributed own time.
	WrapStarted := 0
	GatesStarted := HotPath_Now()
	try {
		; No hotstring preview tooltip and no expansion dispatch while the script is
		; paused or the Hotstrings master gate is off — this watcher uses its OWN
		; InputHook, so the HookDispatcher guard does not cover it.
		if A_IsSuspended {
			_PrefixRevokeIncompleteFragments()
			_PrefixRecordMagicOutcome(Char, "paused")
			return
		}
		; A game in game mode: no hotstring, no AI mirror, no dictionary
		; (layouts/engine/keylayout/game_chat_mode.ahk).
		if !GameChatMode_TypingOn() {
			_PrefixRevokeIncompleteFragments()
			_PrefixRecordMagicOutcome(Char, "game_mode")
			return
		}
		; A focused recording field takes the raw keys: a trigger typed there is
		; recorded, never expanded (platform/input/recording_field.ahk).
		if RecordingFieldHeld() {
			_PrefixRevokeIncompleteFragments()
			_PrefixRecordMagicOutcome(Char, "recording_field")
			return
		}
		; A partial native SendInput can already have delivered a replay prefix while
		; the remaining physical edges stay owned for retry. Retain those deferred
		; callbacks without mutating either canonical buffer; the successful retry
		; replays the pre-admission suffix first, then this exact observed prefix.
		if _HSE_RetainTerminalReplayChar(Char) {
			_PrefixRecordMagicOutcome(Char, "terminal_replay")
			return
		}
		; A split scalar must bind its screen context before either mirror appends
		; the low unit. Ordinary complete BMP/chunk admission retains its ordering.
		ContextStatus := _PrefixPrepareScalarContext(Char,
			IsSet(ContextFn) ? ContextFn : unset, IH)
		HotPath_LogIfSlow("Prefix.Gates", GatesStarted)
		GatesStarted := 0
		if ContextStatus < 0
			return
		ContextChecked := ContextStatus > 0
		; I1 excludes this driver's synthetic output before OnChar.  Keep the HSE
		; fallback guard for standalone/manual HSE suppression, but do not treat the
		; prefix render guard as evidence that this physical character is synthetic.
		; LLM predictions stay on even when the Hotstrings master gate is off.
		MirrorStarted := HotPath_Now()
		if IsSet(PrefeedFn)
			PrefeedFn.Call(Char)
		else if IsSet(LLM_Bridge_FeedCharForPrefix)
			LLM_Bridge_FeedCharForPrefix(Char)
		HotPath_LogIfSlow("LLM.PrefixMirror", MirrorStarted)
		; The pass-through character is already on screen. Before it can participate
		; in a match, prove that the screen target still owns the buffered prefix. This
		; guard sits before the main dispatch try, so contain it independently: an
		; unhandled InputHook callback error permanently silences later characters.
		try {
			; A character whose keydown the watcher did not observe still gets
			; the idle rule; after OnKeyDown the gap reads zero.
			_PrefixApplyIdleReset(A_TickCount)
			FocusStarted := HotPath_Now()
			ContextReady := ContextChecked || (IsSet(ContextFn) ? ContextFn.Call() : _PrefixEnsureInputContext())
			HotPath_LogIfSlow("Prefix.FocusAdmission", FocusStarted)
			if !ContextReady || A_IsSuspended || (IsObject(IH) && !_PrefixHookStillCurrent(IH)) {
				_PrefixRecordMagicOutcome(Char, "focus_refused")
				return
			}
		} catch as ContextErr {
			try LoggerError("PrefixWatcher", "Input-context verification failed: {1}.", ContextErr.Message)
			return
		}
		; UIA selection-wrap: when the user types a symbol while text is selected,
		; wrap the selection instead of inserting the bare symbol.
		; Active pairs come from WrapSymbols_GetActivePairs() so the user's enabled/
		; disabled choices and custom symbols are respected without a Reload.
		; IsSet(_WS_ACTIVE_PAIRS) guards against loading order issues — the global
		; is defined in wrap_symbols_config.ahk which is #Include'd before this file.
		ContextReleased := false
		WrapStarted := HotPath_Now()
		if (IsSet(Features) and Features.Has("shortcuts")
			and Features["shortcuts"].Has(ConfigLeaf.WRAP_TEXT_IF_SELECTED)
			and Features["shortcuts"][ConfigLeaf.WRAP_TEXT_IF_SELECTED]
			and IsSet(_WS_ACTIVE_PAIRS)
		) {
			; Snapshot the active-pairs map once so the pair lookup is consistent
			; with the membership check even if WrapSymbols_Rebuild() runs concurrently.
			_ActivePairsSnap := WrapSymbols_GetActivePairs()
			; A physical character after a selection has collapsed it, even when the
			; UIA poll has not run again yet.  Preserve the snapshot only for the
			; wrapping symbol itself; any other printable input invalidates it.
			if (IsSet(_UIA_SelectionCache) and IsObject(_UIA_SelectionCache) and !_ActivePairsSnap.Has(Char))
				_UIA_SelectionCache := 0
			if _ActivePairsSnap.Has(Char) {
				try {
					; Selection wrapping owns a separate paced send; never hold the
					; ordinary-character transaction across its Sleep.
					Critical(PreviousCritical)
					ContextReleased := true
					UIASel := GetUIASelection()
					if (UIASel != "") {
						Pair := _ActivePairsSnap[Char]
						if _PrefixTryWrapSelection(UIASel, Pair)
							return
					}
				} catch as _UIAErr {
					LoggerError("PrefixWatcher", "Wrapping the selection failed: {1}.", _UIAErr.Message)
				}
			}
		}
		HotPath_LogIfSlow("Prefix.SelectionWrap", WrapStarted)
		WrapStarted := 0
		; A declined selection wrap may have yielded. Revalidate its screen target
		; before returning to canonical input admission.
		Critical("On")
		if ContextReleased && !(IsSet(ContextFn) ? ContextFn.Call() : _PrefixEnsureInputContext())
			return
		if A_IsSuspended || (IsObject(IH) && !_PrefixHookStillCurrent(IH))
			return
		; The Hotstrings gate comes after the wrap: wrapping a selection is a
		; shortcut of its own, and with an OS layout it worked only while
		; Hotstrings was also on (selection-wrap-without-hotstrings).
		; hotstrings.disabled_apps turns them off in the application in front.
		HotstringGateStarted := HotPath_Now()
		HotstringsOn := IsCategoryGated("Hotstrings") && GameChatMode_HotstringsOn()
		HotPath_LogIfSlow("Prefix.HotstringGate", HotstringGateStarted)
		if !HotstringsOn {
			_PrefixRecordMagicOutcome(Char, "disabled")
			return
		}
		try {
			; Serialize the whole match -> fire -> buffer-sync region: Critical makes
			; this keystroke uninterruptible, so AHK cannot start the NEXT physical
			; key's layout-remap SendEvent thread (nor a render/suppress timer) until
			; this keystroke — including the synchronous HSE_DispatchMatch expansion
			; burst below — has fully completed. That guarantees the expansion is
			; emitted IN FULL before any following keystroke (no interleave / lost key
			; / "outpubct"). The UIA-wrap branch temporarily restores the caller
			; scheduler before its paced send. The Notepad clipboard path
			; does NOT release Critical — it takes its own on top (hotstring_dispatch)
			; and holds it across the whole clipboard transaction, which is why that
			; transaction is now gated on a contention probe rather than allowed to
			; retry for #ClipboardTimeout with the keyboard hook starved behind it.
			; Critical holds since the selection wrap above gave it back.
			; Lengths and suppression depths diagnose buffer synchronization without
			; persisting either ordinary typing or resolved private expansions.
			if LoggerIsDebugEnabled()
				LoggerDebug("PrefixWatcher", "OnChar: input_units={1} prefix_units={2} engine_units={3} suppressed={4}/{5}.", StrLen(Char), _PrefixLogSafe(_PrefixBuffer), _PrefixLogSafe(HSE_Buffer), _PrefixWatcherSuppressed, HSE_Suppressed)
			; Time every character the engine is fed, emulated or not. The layout
			; emulation stamps what it types, but a key typed through the OS layout
			; (the neutral layout setting) was never stamped, so every time-gated
			; hotstring failed closed in _HSE_PrepareDispatchDecision: no expansion
			; and no preview bubble (hotstring-preview-shows).
			StampStarted := HotPath_Now()
			_PrefixStampCompletedInput(Char)
			HotPath_LogIfSlow("Prefix.StampInput", StampStarted)
			; Feed HSE — when HSE_FeedChar reports a match, fire the
			; expansion right here. HSE_LastEndChar is the authoritative end
			; character: empty for star (immediate) triggers, the just-typed
			; terminator for end-char-gated triggers. We can no longer derive
			; it from « is Char a terminator? » alone because the new HSE
			; keeps terminators in its buffer, which means a terminator may
			; trigger a STAR match (e.g. a personal ``,a → ja`` rule fires
			; on the « a », not on the comma).
			_HseFeedTick := HotPath_Now()
			BufferBeforeChar := HSE_Buffer
			AfterMagicSpace := MagicKeySpace_Take()
	                HSEMatch := HSE_FeedChar(Char, true)
			HotstringReminder_Typed(BufferBeforeChar, Char)
			HotPath_LogIfSlow("HSE.FeedChar", _HseFeedTick)
			; Physical input cannot pass the native hook after capture admission. A
			; callback already posted just before admission can still arrive here; it is
			; retained as visible trailing text. The owner erases/reinserts it on screen,
			; then re-feeds it through this callback after canonical commit so a suffix
			; can complete another hotstring exactly once.
			if HSE_TerminalTransactionPending() {
				if (_HSE_TerminalOwner is Map) && _HSE_TerminalOwner["Pending"] {
					_HSE_TerminalOwner["TrailingText"] .= Char
					_HSE_TerminalOwner["TrailingChars"].Push(Char)
				}
				_PrefixAppendTypedChar(Char)
				return
			}
			; Raw visible halves belong in both buffers, never in user-code,
			; fallback, preview or dispatch decisions before scalar completion.
			if _TextCompleteTailScalar(HSE_Buffer) == "" && Char != "" {
				_PrefixAppendTypedChar(Char)
				return
			}
			; A hotstring that waits for the next key keeps every fallback out.
			if (HSEMatch == "" and HSE_LongerIsWaiting()) {
				_PrefixAppendTypedChar(Char)
				return
			}
			; A registered winner whose time gate has expired is no match: the
			; magic-key fallbacks below answer instead, as on macOS and Linux
			; (decision of 2026-11-06). Dispatching it only to be refused on time
			; masked the repeat behind a hotstring the user was too slow for. Its place
			; stays taken for the reminder and the dictionary: an expired winner fires
			; nothing (decision HCD-1), so neither edits the word it ends.
			WinnerExpired := false
			FallbacksStarted := HotPath_Now()
			if (HSEMatch != "" and HSE_TimeGateExpired(HSEMatch, IsObject(HSE_LongerWin) ? HSE_LongerWin.Record.Raw : HSE_Buffer,
					HSE_LastEndChar, HSE_TypoNbspStripped)) {
				_PrefixRecordMagicOutcome(Char, "expired_winner")
				HSEMatch := "", WinnerExpired := true
			}
			; When no registered hotstring matched, try the engine-level repeat
			; fallback: <x><MagicKey> repeats <x> when x is at least the 2nd
			; letter of the current word. This replaces the now-removed [[repeat]]
			; TOML entries and fires at the lowest priority (only on no-match).
			if (HSEMatch == "" and IsSet(ScriptInformation) and ScriptInformation.Has("MagicKey")) {
				; The @-combo resolver first: it is the more specific of the two
				; fallbacks (it requires a leading "@" and letters that all alias a
				; personal_info field), so letting the repeat fallback see @nn★ before
				; it would double the "n" instead of expanding two fields.
				HSEMatch := HSE_TryPersonalInfoCombo(ScriptInformation["MagicKey"])
			}
			if (HSEMatch == "" and IsSet(ScriptInformation) and ScriptInformation.Has("MagicKey")) {
				if UserHotstringsOnChar(HSE_Buffer) {
					HotPath_LogIfSlow("Prefix.Fallbacks", FallbacksStarted)
					_PrefixCancelRender()
					_PrefixAppendTypedChar(Char)
					_PrefixRecordMagicOutcome(Char, "user_code_pending")
					return
				}
				HSEMatch := HSE_TryRepeatKey(ScriptInformation["MagicKey"])
			}
			; The dictionary layer is told of an end character that no hotstring and no
			; fallback answered: its correction comes on a later turn of the driver, and
			; is sent only if nothing was typed since (dictionary/engine/layer.ahk).
			HotPath_LogIfSlow("Prefix.Fallbacks", FallbacksStarted)
			; Above it, the space after a magic-key expansion: a sign of the word takes
			; it back.
			if (HSEMatch == "" and AfterMagicSpace) {
				HSEMatch := MagicKeySpace_Spec(Char)
				if (HSEMatch != "")
					HSE_LastEndChar := "", HSE_TypoNbspStripped := false
			}
			; Then the result of a sum, after its « = » (hotstrings.typed_sums).
			if (HSEMatch == "") {
				HSEMatch := TypedSum_Spec(Char)
				if (HSEMatch != "")
					HSE_LastEndChar := "", HSE_TypoNbspStripped := false
			}
			; Then hotstrings.reminder_mode, above it too: a text typed by hand although a
			; hotstring produces it is reminded, or erased with this character.
			if (HSEMatch == "" and !WinnerExpired and HotstringReminder_OnChar(Char)) {
				_PrefixRecordMagicOutcome(Char, "typed_text_erased")
				return
			}
			if (HSEMatch == "" and !WinnerExpired) {
				DictionaryStarted := HotPath_Now()
				DictionaryLayer_WordFinished(Char)
				HotPath_LogIfSlow("Prefix.Dictionary", DictionaryStarted)
			}
			; Typography comes last of all: apostrophes, quotes, spaces, ellipsis and
			; dashes (design page typography.md), an immediate Spec with no end character.
			; It writes the character typed, not the word: an expired winner leaves it on.
			if (HSEMatch == "") {
				HSEMatch := TypographyLayer_Spec(Char)
				if (HSEMatch != "")
					HSE_LastEndChar := "", HSE_TypoNbspStripped := false
			}
			if (HSEMatch != "") {
				; Kill the obsolete pre-expansion preview before the send burst so it
				; cannot fire reentrantly inside HSE_DispatchMatch's message pump.
				_PrefixCancelRender()
				HotPath_SpanTrace("hotstring.expand")
				_HseDispatchTick := HotPath_Now()
				; A match is not necessarily a FIRE: a raw callback may decline (the
				; E-circumflex deadkey guard refuses in the wrong context), and
				; the time-activation / mixed-case gates bail too. HSE_DispatchMatch reports
				; which happened so we do not log an expansion the user never saw.
				; A personal-info mapping carries the user's IBAN / card / SSN in its
				; replacement AND a fragment of it in its trigger. The flag rides the
				; Spec from registration so this path never has to recognise the value.
				; Read BEFORE the profiler line below, not after it: the profiler logs at
				; WARNING, which is ABOVE the default INFO level, so its detail reaches
				; the driver's rotating log with no user action at all — unlike the DEBUG
				; sites, which at least need the user to switch the level on.
				HotstringIsPrivate := HSEMatch.HasOwnProp("IsPrivate") && HSEMatch.IsPrivate
				_HseFired := HSE_DispatchMatch(
					HSEMatch, HSE_LastEndChar, &CommittedScreenEffect)
				; The trigger is the profiler's only context here, and a slow-dispatch
				; warning without it cannot be attributed to a mapping — so it is
				; redacted, not dropped. The redaction preserves length, which is the
				; part that actually correlates with dispatch cost.
				HotPath_LogIfSlow("HSE.Dispatch", _HseDispatchTick,
					HotstringIsPrivate ? PersonalInfoRedactForLog(HSEMatch.Trigger) : HSEMatch.Trigger)
				HotPath_SpanDone("hotstring.expand", _HseDispatchTick, HotstringDispatchOutcome(_HseFired))
				if (_HseFired is Map) && _HseFired.Has("Pending") {
					_PrefixRecordMagicOutcome(Char, "pending")
					; Scheduling is not a fire verdict. The owner will commit buffers,
					; preview, metrics, and ring state after successful output.
					if !_HSE_RetainNotepadPrefixChar(_HseFired, Char)
						_PrefixAppendTypedChar(Char)
					return
				}
				; Metrics logging is analytics — enqueue it and return; the heavy
				; KL_LogHotstring work runs off the keystroke path (see
				; _HSE_QueueFireLog) so a disk/lookup spike can never stall the fire
				; keystroke and stretch the suppress window into a key-swallow.
				; Only a real expansion is a fire. A declined match must not reach the
				; metrics/WPM pipeline as one — it inflated the hotstring counters and the
				; per-section stats with expansions that never appeared on screen.
				if _HseFired
					_PrefixJournalFire(HSEMatch, HotstringIsPrivate)
				; From here on the two keystroke buffers may hold the resolved value:
				; the engine already applied the expansion to HSE_Buffer, and the sync
				; below copies it into the watcher's. Raised for BOTH fire shapes — the
				; end-char branch wipes the preview buffer but leaves the engine's.
				if (_HseFired and HotstringIsPrivate)
					_PrefixPrivateResidue := true
				; The same rule the metrics pipeline above already follows, applied to
				; the buffer: a match that did not FIRE changed nothing on screen. The
				; trigger characters and the just-typed char are all still there, so
				; rewriting the watcher buffer as though the replacement had been
				; inserted made the tooltip describe text that does not exist — and
				; every later lookup anchored on that fiction. Take the same path an
				; outright no-match takes instead.
				if !_HseFired {
					_PrefixRecordMagicOutcome(Char, "dispatch_refused")
					_PrefixAppendTypedChar(Char)
					return
				}
				; ── Sync the watcher buffer to the post-expansion screen state ──
				; The naive "wipe to empty" used to drop the in-word context the
				; user is still typing inside of. After a STAR fire (no end-char),
				; the cursor sits IMMEDIATELY after the replacement and the user
				; usually keeps typing the same word — so the next keystroke
				; needs the post-expansion prefix as its lookup context. Without
				; this sync, typing ``l`` then the apostrophe trigger (``l'``)
				; would erase the watcher's memory of the ``l'`` boundary, and
				; subsequent ``ia`` would never surface the ``ia`` trigger
				; preview because the word-anchored lookup had no terminator to
				; anchor against.
				;
				; The engine effect owns whether the screen now ends at a boundary.
				; A consumed end character is absent from that screen, so it follows
				; the same cascade path as a star fire. Send-key payloads and emitted
				; terminators remain conservative resets.
				_PrefixCommitPostFireEffect(CommittedScreenEffect)
				_PrefixRecordMagicOutcome(Char, "sent")
				return
			}

			; Word-terminator characters: the trigger index only contains
			; word-internal sequences, and a leading terminator would prevent any
			; match. OnKeyDown handles VK-only keys (arrows, Escape…); this guard
			; covers printable terminators (space, punctuation, …) that produce a
			; char event — including those arriving via tap-hold or AltGr layers
			; whose VK event may be swallowed before reaching the InputHook.
			;
			; The terminator was ALREADY fed to HSE by the single HSE_FeedChar at
			; the top of this function — that is where end-char hotstrings fire
			; (e.g. "ia"+space → "IA", handled above when HSEMatch != ""). Reaching
			; here means nothing matched, so we must NOT feed the terminator a
			; second time: re-feeding doubled it in HSE_Buffer (e.g. "nnbsp::e"),
			; which silently broke every trigger that CONTAINS a terminator as a
			; non-final char — the nnbsp/nbsp + ';'/':' + vowel "J" triggers. We
			; only reset the UI prefix buffer here; HSE_Buffer keeps the single
			; terminator so such triggers still match on the next keystroke.
			_PrefixRecordMagicOutcome(Char, "no_match")
			AppendStarted := HotPath_Now()
			_PrefixAppendTypedChar(Char)
			HotPath_LogIfSlow("Prefix.AppendChar", AppendStarted)
		} catch as Err {
			LoggerError("PrefixWatcher", "OnChar failed: {1}.", Err.Message)
		}
	} finally {
		; A return between the open and the close of a stretch still closes it.
		if WrapStarted
			HotPath_LogIfSlow("Prefix.SelectionWrap", WrapStarted)
		if GatesStarted
			HotPath_LogIfSlow("Prefix.Gates", GatesStarted)
		Critical(PreviousCritical)
	}
}

; Numeric outcome counts expose silent no-match/refusal paths without storing text.
_PrefixRecordMagicOutcome(Char, Outcome) {
	global ScriptInformation
	if IsSet(ScriptInformation) && ScriptInformation.Has("MagicKey")
		&& Char == ScriptInformation["MagicKey"]
		HotPath_RecordLatency("HSE.Magic." . Outcome, 0, 5)
}

; OnKeyDown — handles word-breaking / navigation keys that should reset the
; buffer regardless of whether they produce a visible character. The VK list
; covers Space/Enter/Tab/Escape/Backspace and the four arrows. Mouse clicks
; are not handled here; the InputHook does not see them. We rely on the
; tooltip's auto-hide timer for that case.
_OnPrefixKeyDown(IH, VK, SC) {
	global _PrefixWatcherSuppressed, HSE_Suppressed, _PrefixFocusedControlToken
	global _PrefixEndKeyClaim
	; The prefix watcher is the newest InputHook and normally authorizes Tab
	; acceptance before HookDispatcher sees the same physical down. Record it
	; here; the shared key-state owner deduplicates the later dispatcher callback.
	KS_RecordPhysicalKeyDown(VK, SC, "prefix")
	UserHotstringsObserveInput()
	; Inert while paused — pairs with the _OnPrefixChar guard so this watcher's
	; private InputHook is fully silent during suspend.
	if A_IsSuspended
		return
	; A key the prediction tooltip does not own is user activity: the pending
	; prediction stops before this key's typing arms the next pause.
	if IsSet(LLM_Bridge_OnKeyActivity)
		try LLM_Bridge_OnKeyActivity(VK)
		catch as Err
			LoggerError("PrefixWatcher", "Prediction activity cancel failed for VK {1}: {2}.", VK, Err.Message)
	; This press belongs to the expansion it completes (HotstringEndKeyClaim).
	if (VK == _PrefixEndKeyClaim) {
		_PrefixEndKeyClaim := 0
		return
	}
	; This Tab takes a dictionary completion or the result of a sum: that reads the buffers
	; (or has already updated them), so the Tab must not reset them.
	if (VK == 0x09 and (DictionaryLayer_ClaimTabKeyDown() or LocalOffer_ClaimTabKeyDown(_TypedSumOffer)))
		return
	; Synthetic key events are rejected by InputHook I1.  Only an explicit
	; engine-level suppression (used by standalone/manual callers) blocks a
	; physical keydown from updating the buffer.
	; One key-state class owns the shared context-reset membership. The
	; watcher retains its existing Space and configurable arrow policies.
	; Same try guard as _OnPrefixChar — an unhandled error here permanently
	; silences the OnKeyDown callback for all subsequent keystrokes.
	try {
		; The very next key after an expansion decides its undo: a plain or Shift
		; Backspace restores the trigger and owns its buffer effect; any other key
		; voids it (HSE_UndoExpansion).
		if _PrefixTakeUndoOnKeyDown(VK)
			return
		HotstringReminder_OnKeyDown(VK)
		if (VK == 0x0D or VK == 0x09)
			DictionaryLayer_EndKeyPassed(VK == 0x0D ? "`n" : "`t")
		; A long enough pause before this key starts a new word, whatever the
		; key does next (a Backspace or a navigation key then applies on top).
		_PrefixApplyIdleReset(A_TickCount)
		; Shortcuts and arrows first, so they never fall through to the
		; plain-VK branches below. Held modifiers are read off the live
		; keyboard state since the InputHook does not surface modifier flags.
		; Ctrl+F and Ctrl+L move the focus to another control: they always
		; publish an unknown focus token.
		; Only those two keys read the modifiers for it.
		if _PrefixIsFocusChordVK(VK) {
			CtrlHeld := KS_IsDown("Control")
			AltGrHeld := _PrefixAltGrMasksCtrl(KS_IsDown("RAlt"), KS_IsDown("SC138"))
			if _PrefixHandleCtrlContextChord(VK, CtrlHeld, AltGrHeld)
				return
		}
		; An arrow key is an arrow under any modifier: it belongs to
		; hotstrings.arrow_resets_word, in the ResetVKs branch below.
		IsArrow := (VK >= 0x25 and VK <= 0x28)
		; One reading of the modifiers decides the whole key: it takes a dozen
		; key-state calls, on every character typed.
		ShortcutHeld := !IsArrow and !_PrefixIsModifierVK(VK) and _PrefixShortcutModifierHeld()
		if KS_IsContextResetKey(VK) || ShortcutHeld
			_PrefixRevokeIncompleteFragments()
		if ShortcutHeld {
			if (VK == 0x08) {
				; Ctrl+Backspace deletes the word before the caret, by an amount
				; this watcher cannot observe: both buffers are wiped whatever the
				; settings say, and the caret now sits where that word started, so
				; the next character starts a word. Alt+Backspace (undo in many
				; editors) and Win+Backspace promise no such boundary. Falling
				; through to the plain VK==0x08 branch below would chop only ONE
				; char, leaving the buffer ahead of the screen and later firing an
				; expansion with backspaces into unrelated text.
				DeletesWord := _PrefixWordDeleteChordHeld()
				_PrefixInvalidateInputContext(_PrefixFocusedControlToken, DeletesWord, , DeletesWord ? "word_deleted" : "gone")
				; The AI context describes text that is no longer there.
				if IsSet(LLM_Bridge_OnUnknownEdit)
					LLM_Bridge_OnUnknownEdit("Modified Backspace")
				return
			}
			; Insert and Delete keep their own reset below, modifiers or not.
			if !(VK == 0x2D or VK == 0x2E) {
				; Any other shortcut (Ctrl+V, Ctrl+Shift+Z, Alt+F4, Win+Shift+S…):
				; a new word, or the word left open, as
				; hotstrings.shortcut_resets_word says — or
				; hotstrings.tap_hold_resets_word when a tap-hold made it.
				; Ctrl+A selects the whole text outside a terminal: a Backspace
				; then empties the field and the next one deletes nothing.
				SelectsAll := (VK == 0x41 and _PrefixWordDeleteChordHeld()
					and !_PrefixTerminalHostFocused())
				if HS_ApplyEventWordReset(HS_ShortcutWordResetKey(), "Shortcut", SelectsAll)
						and IsSet(LLM_Bridge_OnUnknownEdit)
					LLM_Bridge_OnUnknownEdit("Shortcut")
				return
			}
		}

		; Publish every context mutation to HSE_Buffer and _PrefixBuffer as one
		; transaction. A hook/timer callback may interrupt this keydown thread;
		; separate engine and preview writes exposed a window where the next
		; physical character entered only one side. Space is the deliberate
		; exception: HSE_FeedChar must keep its terminator and left context for
		; triggers that contain a boundary internally, while the preview starts a
		; fresh word.
		if (VK == 0x08) {
			; The preview must shrink by exactly one character too. It used to be
			; WIPED here (VK_BACK sat in ResetVKs) while the engine merely
			; decremented — preserving in-word context is the whole point of
			; HSE_FeedBackspace. So after a single backspace the engine would
			; still fire a hotstring the tooltip had stopped offering: the same
			; tooltip-versus-engine divergence as the boundary-set bug, skewed
			; the other way.
			_PrefixFeedBackspace()
			if (IsSet(LLM_Bridge_FeedKeyDownIfActive))
				LLM_Bridge_FeedKeyDownIfActive(VK, true)
		} else if (VK == 0x20) {
			_ResetPrefixBuffer()
		} else if KS_IsContextResetKey(VK) {
			_PrefixLeaveOnKey(VK, IsArrow)
		}
	} catch as Err {
		LoggerError("PrefixWatcher", "OnKeyDown error for VK {1}: {2}.", VK, Err.Message)
	}
}

; What a key that moves the caret or leaves the field does to both buffers.
; @param VK {Integer} The key.
; @param IsArrow {Boolean} Whether it is an arrow.
_PrefixLeaveOnKey(VK, IsArrow := false) {
	global _PrefixFocusedControlToken
	; Insert/Delete rewrite text without promising a boundary. Tab/Enter
	; and Escape may move or destroy the focused control, so publish an
	; unknown focus token; cursor movers and Space retain the current owner.
	KnownBoundary := !(VK == 0x2D or VK == 0x2E)
	FocusToken := (VK == 0x09 or VK == 0x0D or VK == 0x1B)
		? 0
		: _PrefixFocusedControlToken
	; A bare Enter in a terminal submits the line: the prompt that
	; follows is empty, and a Backspace there deletes nothing. Shift+Enter
	; inserts a newline in the multi-line TUIs and keeps no such promise.
	; Enter starts a new line of the same text.
	if (VK == 0x0D and HSE_PrivateAncestry == "")
		TypographyLayer_Hold(HSE_Buffer)
	AtLineStart := (VK == 0x0D and !_PrefixModifierIsDown.Call("LShift")
		and !_PrefixModifierIsDown.Call("RShift") and _PrefixTerminalHostFocused())
	; An arrow leaves the word open when hotstrings.arrow_resets_word
	; is off; the prediction still learns that the caret moved.
	if (!IsArrow or HSE_WordResetFlagCurrent(ConfigLeaf.ARROW_RESETS_WORD))
		_PrefixInvalidateInputContext(FocusToken, KnownBoundary, AtLineStart,
			VK == 0x09 or AtLineStart ? "elsewhere" : VK == 0x0D ? "new_line" : "unsure")
	else {
		HotstringReminder_CaretMoved()
		TypographyLayer_Forget()
		if LoggerIsDebugEnabled()
			LoggerDebug("PrefixWatcher", "Arrow key: hotstrings.arrow_resets_word is off — the word stays open.")
	}
	; Tab may insert a whole prediction, which needs its own timers; the
	; buffers already hold what this key did.
	if (VK == 0x09)
		Critical("Off")
	if IsSet(LLM_Bridge_FeedKeyDownIfActive)
		LLM_Bridge_FeedKeyDownIfActive(VK, true)
}

; Enter and Tab act before a watcher could see them: Enter submits a line, Tab
; moves the focus, and either wipes the buffers in OnKeyDown before OnChar brings
; their character. So `ko` + Space expanded and `ko` + Enter or Tab never did,
; although both are catalogue end characters. They must not be treated like Space
; (typed, then erased): erasing after Enter would edit the next prompt. The driver
; holds such a key back when, and only when, it completes an expansion; the
; expansion's tail then types it.
; @param Char {String} The end character of the key: "`n" or "`t".
; @returns {Boolean} True when this key press would fire an end-character entry.
HotstringEndKeyCompletes(Char) {
	global HSE_Buffer
	if (A_IsSuspended or !IsSet(HSE_Buffer) or HSE_Buffer == "" or !IsCategoryGated("Hotstrings")
			or !GameChatMode_HotstringsOn() or RecordingFieldHeld())
		return false
	; Enter's and Tab's own word reset applies to any key that takes no expansion.
	Decision := HSE_PreviewNextDecision(HSE_Buffer, Char)
	if !IsObject(Decision) or Decision.EndChar == ""
		return false
	; In a password field the key stays the application's: nothing would expand.
	if HSE_ExpansionWithheld()
		return false
	; The Notepad worker verifies the end character it erases, which is not there.
	; A prediction on screen keeps Tab: it is what the user is accepting.
	Host := OutputHostResolve(_HSE_OutputHostNeedsTitle)
	if !Host["Valid"] or OutputHostTakesTextByPaste(Host)
		return false
	return !(Char == "`t" and LLM_Tooltip_GetText() != "")
}

; The hotkey criterion of a physical end key. It also records that the key belongs
; to the expansion: OnKeyDown must not wipe the word the hotkey is about to read.
; @param VK {Integer} The virtual key.
; @param Char {String} The end character of the key.
; @returns {Boolean} Whether the hotkey takes this press.
HotstringEndKeyClaim(VK, Char) {
	global _PrefixEndKeyProbe
	; A #HotIf runs from the first message pump, long before the engine has state:
	; it reaches the engine only once the watcher has started and published this.
	return IsSet(_PrefixEndKeyProbe) ? _PrefixEndKeyProbe.Call(VK, Char) : false
}

; The live half of HotstringEndKeyClaim, published by the watcher's start.
_PrefixClaimEndKey(VK, Char) {
	global _PrefixEndKeyClaim
	Completes := MagicKeySpace_HoldsEnter(Char) || HotstringEndKeyCompletes(Char) || DictionaryLayer_HoldsEndKey(Char)
	_PrefixEndKeyClaim := Completes ? VK : 0
	return Completes
}

; Fires the expansion an end key completes, before the key reaches the application.
; @param Char {String} The end character of the key.
; @param GateTick {Integer} When the key went down, 0 for now.
; @returns {Boolean} True when the expansion owns the key, whose tail types it; on
;   false the caller sends the key and nothing has changed on screen.
HotstringCompleteEndKey(Char, GateTick := 0) {
	global HSE_LastEndChar, _PrefixPrivateResidue
	PreviousCritical := Critical("On")
	try {
		if MagicKeySpace_HoldsEnter(Char)
			return _PrefixEnsureInputContext() ? MagicKeySpace_CompleteEnter() : false
		if !HotstringEndKeyCompletes(Char)
			return _PrefixCorrectBeforeKey(Char, Char)
		if !_PrefixEnsureInputContext()
			return false
		_PrefixCancelRender()
		Match := HSE_FeedChar(Char, true)
		if !IsObject(Match)
			return false
		IsPrivate := Match.HasOwnProp("IsPrivate") && Match.IsPrivate
		Effect := 0
		SpanStart := HotPath_SpanTrace("hotstring.expand")
		Fired := HSE_DispatchMatch(Match, HSE_LastEndChar, &Effect, false, unset, GateTick, false)
		HotPath_SpanDone("hotstring.expand", SpanStart, HotstringDispatchOutcome(Fired))
		if (Fired is Map) && Fired.Has("Pending")
			return true
		if !Fired
			return false
		if IsPrivate
			_PrefixPrivateResidue := true
		_PrefixCommitPostFireEffect(Effect)
		_PrefixJournalFire(Match, IsPrivate)
		return true
	} finally {
		Critical(PreviousCritical)
	}
}

; Corrects the last word before a held key reaches the application (dictionary/engine/layer.ahk).
; @param Char {String} The end character of the key.
; @param Typed {String} What the correction types after the word: that character, or "" for a shortcut, which its
;   caller sends.
; @returns {Boolean} True when the word was corrected, and Typed is on its way.
_PrefixCorrectBeforeKey(Char, Typed) {
	global HSE_LastEndChar, HSE_TypoNbspStripped, HSE_Undoable
	if !DictionaryLayer_HoldsEndKey(Char) or !_PrefixEnsureInputContext()
		return false
	Spec := DictionaryLayer_EndKeySpec(Char)
	if !IsObject(Spec)
		return false
	_PrefixCancelRender()
	if Typed != ""
		HSE_FeedChar(Typed, true)
	HSE_LastEndChar := Typed, HSE_TypoNbspStripped := false
	Effect := 0
	; An atomic burst: the hosts that answer later are refused above, except an address bar completing by itself,
	; whose owner types the key.
	SpanStart := HotPath_SpanTrace("hotstring.expand")
	Fired := HSE_DispatchMatch(Spec, Typed, &Effect, false, unset, 0, false)
	HotPath_SpanDone("hotstring.expand", SpanStart, HotstringDispatchOutcome(Fired))
	if (Fired is Map) && Fired.Has("Pending")
		return true
	if !Fired {
		if Typed != ""
			HSE_FeedBackspace(true, true)
		return false
	}
	_PrefixJournalFire(Spec, false)
	_PrefixCommitPostFireEffect(Effect)
	; Tab moves to another field, and what a shortcut leaves there is unknown: no Backspace takes the word back.
	if Char == "`t" || Typed == "" {
		HSE_Undoable := ""
		_PrefixInvalidateInputContext(0, true, false, "elsewhere")
	} else if IsObject(HSE_Undoable) {
		; Backspace gives the word back as it was typed, never Enter again: it could send the text.
		HSE_Undoable.Restored := HSE_Undoable.Trigger
	}
	return true
}

; A held key goes to the application as it was typed: it does to both buffers what its key down was kept from doing.
; @param VK {Integer} The virtual key.
HotstringEndKeyPassed(VK) {
	try {
		HotstringReminder_OnKeyDown(VK)
		_PrefixLeaveOnKey(VK)
	} catch as Err
		LoggerError("PrefixWatcher", "A held key (VK {1}) was passed with an error: {2}.", VK, Err.Message)
}

; The hotkey criterion of Ctrl+Enter and Shift+Enter: whether the word before one must be corrected first.
; @returns {Boolean}
HotstringSendChordClaim() {
	global _PrefixSendChordProbe
	; Published by the watcher's start, as HotstringEndKeyClaim's own half is.
	return IsSet(_PrefixSendChordProbe) ? _PrefixSendChordProbe.Call() : false
}

; The live half of HotstringSendChordClaim.
_PrefixClaimSendChord() {
	global _PrefixEndKeyClaim
	if !DictionaryLayer_HoldsEndKey("`n")
		return false
	_PrefixEndKeyClaim := 0x0D
	return true
}

; Corrects the last word, then sends the shortcut the hotkey held back.
; @param Modifier {String} The modifier held with Enter, as TextPressKey names it.
HotstringSendAfterCorrection(Modifier) {
	PreviousCritical := Critical("On")
	try {
		if !_PrefixCorrectBeforeKey("`n", "")
			HotstringEndKeyPassed(0x0D)
		TextPressKey("Enter", Modifier)
	} finally Critical(PreviousCritical)
}

; The end character of a tap-hold key's tap, "" when it is anything else: a tap
; types through the driver's own send, which the watcher never sees.
; @param KeyId {String} Canonical tap-hold key id.
; @returns {String} "`n", "`t" or "".
HotstringEndCharOfTap(KeyId) {
	global GESTURE_ACTIONS, TapHold
	ActionId := TapHoldTapAction(TapHold, KeyId)
	if (ActionId == "")
		ActionId := KeyId
	if (ActionId != "enter" and ActionId != "tab")
		return ""
	if (GESTURE_ACTIONS.Has(ActionId) and GESTURE_ACTIONS[ActionId].HasOwnProp("Mods")
			and GESTURE_ACTIONS[ActionId].Mods.Length > 0)
		return ""
	return ActionId == "enter" ? "`n" : "`t"
}

; The trailing word of the ENGINE buffer, using the same boundary set the
; preview uses. The two buffers deliberately hold different things: the engine
; keeps the terminator and everything before it (a trigger may contain a
; terminator as a non-final character), while the preview tracks only the word
; being typed. Deriving one from the other is how they are reconciled without
; the preview having to remember anything the engine already knows.
_PrefixWordTailFromEngine() {
	global HSE_Buffer
	return _PrefixWordTail(HSE_Buffer)
}

; The trailing word of an arbitrary buffer, using the matcher's word-opening
; predicate. ASCII symbols open a word even when they do not complete a
; hotstring; consulting the delimiter set alone leaves those symbols in previews.
_PrefixWordTail(Buf) {
	global _MAX_BUFFER_LEN
	Boundaries := _PrefixWordBoundaries()
	Tail := ""
	Position := StrLen(Buf)
	while Position {
		Start := _TextCodepointStart(Buf, Position)
		Ch := SubStr(Buf, Start, Position - Start + 1)
		if _HSE_CharOpensWord(Ch, Boundaries)
			break
		Tail := Ch . Tail
		Position := Start - 1
	}
	return _TextTailWithinUnits(Tail, _MAX_BUFFER_LEN)
}

; Commit one backspace to both in-memory buffers. The caller owns serialization;
; the physical wrapper and synthetic transaction both hold Critical here.
; @return {Object} The preview value plus immutable content/tooltip owners.
_PrefixCommitBackspace() {
	global _PrefixBuffer
	_PrefixRestoreIdleForgottenWord()
	BufferBefore := HSE_Buffer
	DictionaryLayer_Erased(BufferBefore)
	HSE_FeedBackspace(true, true)
	TypographyLayer_Backspaced(SubStr(BufferBefore, -1), HSE_Buffer == "")
	HotstringReminder_Backspaced(BufferBefore)
	if (_PrefixBuffer == "") {
		; Empty does not always mean "nothing to step back over". Typing a
		; terminator resets the preview while the engine keeps it, so deleting
		; that terminator re-exposes the previous word. Recover the authoritative
		; engine tail after its decrement.
		NextPrefixBuffer := _PrefixWordTailFromEngine()
	} else {
		NextPrefixBuffer := SubStr(_PrefixBuffer, 1,
			StrLen(_PrefixBuffer) - _TextTailCodeUnits(_PrefixBuffer, 1))
	}
	ContentGeneration := _PrefixSetBuffer(NextPrefixBuffer)
	return {
		Buffer: NextPrefixBuffer,
		ContentGeneration: ContentGeneration,
		TooltipOwner: _PrefixCaptureTooltipOwner()
	}
}

; Give a Backspace back the word an idle reset forgot just before it.
;
; The pause rule makes the next key start a new word, but a Backspace is no
; new word: it edits the one typed before the pause. Without the word it found
; the buffer empty and declared the word start unknown, so « ab », a pause,
; Backspace, Backspace, « c★ » stayed silent. Restored only while nothing
; else touched the context since that reset (both generations unchanged).
; The caller owns Critical, as for _PrefixCommitBackspace.
; @return {Boolean} True when the forgotten word was restored.
_PrefixRestoreIdleForgottenWord() {
	global _PrefixIdleForgotten, _PrefixInputContextGeneration, _PrefixContentGeneration
	global HSE_Buffer, HSE_StartIsWordBoundary, HSE_StartIsLineStart
	Forgotten := _PrefixIdleForgotten
	_PrefixIdleForgotten := 0
	if !IsObject(Forgotten) or Forgotten.Fragment
		return false
	if (Forgotten.Generation != _PrefixInputContextGeneration
			or Forgotten.ContentGeneration != _PrefixContentGeneration or HSE_Buffer != "")
		return false
	TypedWord_Restored()
	TypographyLayer_Erased(Forgotten.Held)
	HSE_Buffer := Forgotten.Buffer
	HSE_StartIsWordBoundary := Forgotten.Boundary
	HSE_StartIsLineStart := Forgotten.LineStart
	_PrefixSetBuffer(Forgotten.Preview)
	return true
}

_PrefixBackspaceCommitStillCurrent(Commit) {
	global _PrefixContentGeneration
	if !IsObject(Commit) or !Commit.HasOwnProp("Buffer")
			or !Commit.HasOwnProp("ContentGeneration")
			or !(Commit.ContentGeneration is Integer)
			or Commit.ContentGeneration != _PrefixContentGeneration
		return false
	return Commit.HasOwnProp("TooltipOwner")
		and _PrefixTooltipOwnerStillCurrent(Commit.TooltipOwner)
}

; Validate and retire the exact pre-backspace surface in one transaction. The
; RAM commit remains separate so synthetic senders can preserve their shorter
; engine+preview+OS-send Critical span without giving an old finalizer authority
; over pixels published after that span.
_PrefixFinishBackspace(Commit) {
	PreviousCritical := Critical("On")
	try {
		if !_PrefixBackspaceCommitStillCurrent(Commit)
			return false
		; The suggestion that was showing described the pre-backspace text, so it is
		; stale the moment the character disappears. Drop it before re-rendering so a
		; stale tooltip is never left standing if the new buffer matches nothing.
		TooltipHide("Backspace", true)
		_NotifySuggestionDismissed()
		if (Commit.Buffer != "")
			_PrefixScheduleRender()
	} finally {
		Critical(PreviousCritical)
	}
	return true
}

; Shrink the engine and watcher buffers by one character as one input-context
; transaction. The tooltip is re-rendered from the shortened buffer rather than
; merely hidden: after deleting a typo the user is usually back on a live
; trigger prefix, and that suggestion should reappear.
;
; An empty buffer stays empty — there is nothing on screen to step back over,
; and the engine's own buffer is equally unable to go negative.
_PrefixFeedBackspace() {
	PreviousCritical := Critical("On")
	try {
		Commit := _PrefixCommitBackspace()
	} finally {
		Critical(PreviousCritical)
	}
	_PrefixFinishBackspace(Commit)
}

; Record a character that is now on screen into the watcher buffer. The ONE
; place that grows the preview buffer, shared by the plain no-match path and by
; a match that declined to fire — those two cases leave the screen in exactly
; the same state, so they must leave the buffer in the same state too. Handling
; them separately is how the declined case came to rewrite the buffer with a
; replacement that was never typed.
_PrefixAppendTypedChar(Char) {
	global _PrefixBuffer, _MAX_BUFFER_LEN
	NextBuffer := _TextTailWithinUnits(_PrefixBuffer . Char, _MAX_BUFFER_LEN)
	CompletedScalar := _TextCompleteTailScalar(NextBuffer)
	if CompletedScalar == "" && NextBuffer != "" {
		_PrefixSetBuffer(NextBuffer)
		_PrefixCancelRender()
		_PrefixDismissStaleSuggestion("IncompleteScalar")
		return
	}
	; A callback chunk is already visible in full. Derive its final word
	; once rather than dispatching edits between virtual character steps.
	if StrLen(Char) > 1 || StrLen(CompletedScalar) > 1 {
		Tail := _PrefixWordTail(NextBuffer)
		if Tail == "" {
			_ResetPrefixBuffer(false)
		} else {
			_PrefixInvalidateVisibleSuggestion()
			_PrefixSetBuffer(Tail)
		}
		_PrefixScheduleRender()
		return
	}
	; A boundary character ends the word: nothing typed before it can still be a
	; live trigger prefix. HSE_Buffer deliberately keeps the terminator (triggers
	; may contain one as a non-final char); the preview only tracks the current
	; word, so it starts fresh here.
	if _HSE_CharOpensWord(CompletedScalar, _PrefixWordBoundaries()) {
		_ResetPrefixBuffer(false)
		; The boundary itself may be the body of a boundary-leading star trigger
		; (for example " ★"). HSE_Buffer retains it, so ask the canonical oracle
		; after the normal reset instead of assuming no next action can start here.
		_PrefixScheduleRender()
		return
	}
	; A visible or already-requested row describes the text BEFORE Char. Its
	; decisions stop being claimable now; its pixels stay until the throttled
	; render updates the same window in place or hides it when nothing is left.
	_PrefixInvalidateVisibleSuggestion()
	NextPrefixBuffer := NextBuffer
	_PrefixSetBuffer(NextPrefixBuffer)
	if LoggerIsDebugEnabled()
		LoggerDebug("PrefixWatcher", "Render scheduled: buffer_units={1}.", _PrefixLogSafe(_PrefixBuffer))
	_PrefixScheduleRender()
}

; ConsumedByFire ─ true when the reset is the consequence of a hotstring
; firing. The currently-suggested entry is then cleared silently so the
; logger does not emit a ``hotstring_dismissed`` event paired with the
; ``hotstring`` (fired) one — HS treats the fire as the resolution of the
; suggestion, never a parallel dismissal. Every other caller (word
; terminator, mouse click, navigation key, prefix lost) leaves the default
; in place so the tooltip's disappearance is properly logged.
_ResetPrefixBuffer(ConsumedByFire := false, AlreadyClearedBuffer := unset) {
	global _PrefixBuffer, _TriggerSet, _TooltipDequeueActive
	global _PrefixDeferredGeneration
	if IsSet(AlreadyClearedBuffer) {
		Buf := AlreadyClearedBuffer
	} else {
		Buf := _PrefixBuffer
		_PrefixSetBuffer("")
	}
	if ConsumedByFire {
		; Consume first: TooltipHide clears visible decisions and would otherwise
		; publish a dismissal for the suggestion resolved by this same fire.
		_PrefixRetireConsumedSuggestion("ResetBuf")
	} else {
		TooltipHide("ResetBuf", true)
		_NotifySuggestionDismissed()
		; Near-miss / manual-trigger detection is pure keystats analytics with no
		; ordering requirement, so (a) skip it entirely when the keystats is inactive
		; — the default case pays zero — and (b) defer the O(n) trigger-set scan off the
		; synchronous, Critical keystroke thread to the next idle tick, so a logging
		; session never pays it on the typing path (near-miss-on-hotpath-scan). Buf is a
		; value copy, so the deferred scan sees the buffer as it was at reset time.
		if (StrLen(Buf) >= 2 and Keystats.initialized)
			SetTimer(_CheckNearMiss.Bind(Buf, _PrefixDeferredGeneration), -1)
	}
}

; The only writer for preview text. Every mutation receives a new immutable
; generation so an older render cannot pass an ABA buffer comparison after a
; type/backspace pair restores the same characters.
_PrefixSetBuffer(Value) {
	global _PrefixBuffer, _PrefixContentGeneration
	_PrefixBuffer := Value
	_PrefixContentGeneration += 1
	return _PrefixContentGeneration
}

; Hide only when a suggestion lifecycle is actually armed. This keeps the
; ordinary no-match keystroke path allocation-free while immediately removing
; pixels that stopped describing the engine's next outcome.
_PrefixDismissStaleSuggestion(DbgTag := "PrefixChanged", HideFn := TooltipHide) {
	global _KLLastShownSuggestion, _PrefixVisibleFireDecisions
	HasVisibleDecision := IsObject(_PrefixVisibleFireDecisions)
		and _PrefixVisibleFireDecisions.Length > 0
	; A dictionary completion carries no hotstring decision but is hidden the same way.
	HadSum := LocalOffer_Drop(_TypedSumOffer)
	HadOffer := DictionaryLayer_TakeOffer() or HadSum
	if !IsObject(_KLLastShownSuggestion) and !HasVisibleDecision and !HadOffer
		return false
	HideFn.Call(DbgTag, true)
	_NotifySuggestionDismissed()
	return true
}

; The prefix moved on while a suggestion is on screen. Its decisions and any
; dictionary offer stop being claimable at once, and a request queued for the old
; text is dropped; the window and the suggestion metric stay open, because the
; render this keystroke schedules either updates the window in place (same
; trigger: no dismissed/suggested pair) or hides it. Hiding here instead made
; every character destroy and rebuild the window. O(1): runs on OnChar.
_PrefixInvalidateVisibleSuggestion() {
	global _PrefixVisibleFireDecisions
	PreviousCritical := Critical("On")
	try _PrefixVisibleFireDecisions := []
	finally Critical(PreviousCritical)
	DictionaryLayer_TakeOffer()
	LocalOffer_Drop(_TypedSumOffer)
	TooltipCancelPendingRequest()
}

_PrefixRenderStillCurrent(PrefixSnapshot, ContentGeneration) {
	global _PrefixBuffer, _PrefixContentGeneration
	return ContentGeneration == _PrefixContentGeneration
		&& PrefixSnapshot == _PrefixBuffer
}

_PrefixFireDecisionStillCurrent(Decision, CompletedBuffer := unset,
		ExpectedEndChar := unset) {
	global HSE_RegistryGeneration, HSE_RuntimeDecisionGeneration
	global HSE_RegistryTransitionDepth
	global HSE_RebuildInProgress, HSE_Buffer
	global _PrefixContentGeneration, _PrefixInputContextGeneration
	if !(IsObject(Decision)
		and Decision.HasOwnProp("RegistryGeneration")
		and Decision.HasOwnProp("BufferBefore")
		and Decision.HasOwnProp("BufferAfterCompletion")
		and Decision.HasOwnProp("EndChar")
		and Decision.HasOwnProp("RuntimeDecisionGeneration")
		and Decision.HasOwnProp("PrefixContentGeneration")
		and Decision.HasOwnProp("PrefixInputContextGeneration"))
		return false
	; Text equality alone is not an owner: reset/Home followed by retyping the
	; same characters is an ABA transition and can change the engine's word-start
	; context. The decision must retain both epochs through pixel publication and
	; the later dispatch claim.
	if Decision.HasOwnProp("UserCodeGeneration")
		&& !UserHotstringsPreviewStillCurrent(Decision)
		return false
	if (Decision.PrefixContentGeneration != _PrefixContentGeneration
		or Decision.PrefixInputContextGeneration
			!= _PrefixInputContextGeneration)
		return false
	if (HSE_RebuildInProgress or HSE_RegistryTransitionDepth > 0
		or Decision.RuntimeDecisionGeneration
			!= HSE_RuntimeDecisionGeneration
		or Decision.RegistryGeneration != HSE_RegistryGeneration)
		return false
	if IsSet(CompletedBuffer) {
		if Decision.BufferAfterCompletion !== CompletedBuffer
			return false
		if IsSet(ExpectedEndChar) and Decision.EndChar !== ExpectedEndChar
			return false
		return true
	}
	return Decision.BufferBefore == HSE_Buffer
}

; Renderer callback: every FireDecision row must still describe the exact live
; engine buffer and registry generation. Non-hotstring surfaces carry no such
; rows and are valid; presenting one will clear the prior snapshot at publish.
HotstringPrefixWatcherDecisionItemsStillCurrent(Items) {
	if !IsObject(Items)
		return true
	PreviousCritical := Critical("On")
	try {
		for _, Item in Items {
			if (IsObject(Item) and Item.HasOwnProp("FireDecision")
				and !_PrefixFireDecisionStillCurrent(Item.FireDecision))
				return false
		}
	} finally {
		Critical(PreviousCritical)
	}
	return true
}

; Renderer callback invoked at the pixel commit point. Publish only decisions
; that were revalidated in the same Critical span as reveal; otherwise clear the
; old owner and make the renderer tear the just-revealed stale surface down.
HotstringPrefixWatcherPublishVisibleDecisions(Items) {
	global _PrefixVisibleFireDecisions
	Next := []
	PreviousCritical := Critical("On")
	try {
		if IsObject(Items) {
			for _, Item in Items {
				if !(IsObject(Item) and Item.HasOwnProp("FireDecision"))
					continue
				if !_PrefixFireDecisionStillCurrent(Item.FireDecision) {
					_PrefixVisibleFireDecisions := []
					return false
				}
				Next.Push(Item.FireDecision)
			}
		}
		_PrefixVisibleFireDecisions := Next
	} finally {
		Critical(PreviousCritical)
	}
	return true
}

HotstringPrefixWatcherClearVisibleDecisions(EmitDismissed := true) {
	global _PrefixVisibleFireDecisions, _KLLastShownSuggestion
	PreviousCritical := Critical("On")
	try {
		_PrefixVisibleFireDecisions := []
		DismissedRecord := _KLLastShownSuggestion
		_KLLastShownSuggestion := ""
	} finally {
		Critical(PreviousCritical)
	}
	if EmitDismissed
		_PrefixEmitDetachedSuggestionDismissal(DismissedRecord)
	return DismissedRecord
}

; TooltipHide uses the pure clear mode inside its pixel transaction, then calls
; this only after restoring interruptibility. Kept public so the renderer never
; reaches into the watcher's private metric state.
HotstringPrefixWatcherEmitDismissedRecord(DismissedRecord) {
	return _PrefixEmitDetachedSuggestionDismissal(DismissedRecord)
}

; Renderer post-commit callback, intentionally outside its Critical pixel swap.
; TooltipShow is asynchronous, so scheduling/logging at request time produced
; phantom suggestion rows and LLM timers when UIA later rejected the render.
HotstringPrefixWatcherOnSurfacePresented(Items, SurfaceToken) {
	global _PrefixVisibleFireDecisions, _PrefixLastDrawWallMs
	if !IsObject(Items) or !IsObject(SurfaceToken)
		return false
	; A surface already replaced was drawn all the same. A prediction carries no row.
	if Items.Length > 0
		_PrefixLastDrawWallMs := BootClockWallMs()
	ClosesHotstringSuggestion := false
	PreviousCritical := Critical("On")
	try {
		if !TooltipSurfaceTokenIsCurrent(SurfaceToken)
			return false
		if (_PrefixVisibleFireDecisions.Length == 0) {
			ClosesHotstringSuggestion := true
		} else {
		for _, Item in Items {
			if !(IsObject(Item) and Item.HasOwnProp("FireDecision"))
				continue
			if Item.FireDecision !== _PrefixVisibleFireDecisions[1]
				return false
			PrimaryItem := Item
			break
		}
		}
	} finally {
		Critical(PreviousCritical)
	}
	if ClosesHotstringSuggestion {
		; What the driver offers becomes acceptable only once its bubble is painted.
		DictionaryLayer_CompletionPresented(Items, SurfaceToken)
		LocalOffer_Presented(_TypedSumOffer, Items, SurfaceToken)
		return _NotifySuggestionDismissedForSurfaceReplacement(SurfaceToken)
	}
	if !IsSet(PrimaryItem)
		return false
	if PrimaryItem.HasOwnProp("PreviewStartedWallMs") && PrimaryItem.PreviewStartedWallMs > 0
		HotPath_RecordLatency("Prefix.InputToVisible",
			BootClockWallMs() - PrimaryItem.PreviewStartedWallMs, 50)
	; This callback is deliberately outside the renderer Critical span. The metric
	; helper binds its state + final keystats queue push to SurfaceToken without
	; running privacy work under Critical.
	if !_NotifySuggestionShownForSurface(PrimaryItem.Trigger, PrimaryItem.Text,
		PrimaryItem.Category, PrimaryItem.IsPrivate, SurfaceToken)
		return false
	if IsSet(LLM_Bridge_ScheduleAfterHotstring)
		try LLM_Bridge_ScheduleAfterHotstring(Items, SurfaceToken)
	return true
}

; Dispatch callback. Registered Specs match by object identity; transient
; fallbacks are recreated on every probe, so they match by their engine-owned
; kind + trigger. Only the personal combo is ever visible: a repeat is never
; published (_PrefixDecisionIsDoubling), so its dispatch prepares a fresh
; decision. Exact completed-buffer and end-char equality prevents an old
; visible row from donating its frozen dynamic value elsewhere.
HotstringPrefixWatcherClaimVisibleDecision(Spec, EndChar, BufferAfterCompletion) {
	global _PrefixVisibleFireDecisions
	if !IsObject(Spec) or !IsObject(_PrefixVisibleFireDecisions)
		return 0
	PreviousCritical := Critical("On")
	try {
		for _, Decision in _PrefixVisibleFireDecisions {
			if !_PrefixFireDecisionStillCurrent(
				Decision, BufferAfterCompletion, EndChar)
				continue
			IdentityMatches := false
			if (Decision.HasOwnProp("SpecIdentity") and Decision.SpecIdentity != 0) {
				IdentityMatches := ObjPtr(Spec) == Decision.SpecIdentity
			} else if (Decision.HasOwnProp("TransientKind")
				and Spec.HasOwnProp("TransientKind")
				and Decision.HasOwnProp("Spec")
				and IsObject(Decision.Spec)
				and Decision.Spec.HasOwnProp("Trigger")
				and Spec.HasOwnProp("Trigger")) {
				IdentityMatches := Spec.TransientKind == Decision.TransientKind
					and Spec.Trigger == Decision.Spec.Trigger
			}
			if IdentityMatches
				return Decision
		}
	} finally {
		Critical(PreviousCritical)
	}
	return 0
}

; A batch registry writer calls this after raising its transition fence. The
; existing pixels and queued render belong to the old generation and are torn
; down synchronously; no matcher/index reconstruction is performed here.
HotstringPrefixWatcherInvalidateRegistryProjection() {
	global _PrefixBuffer, _PrefixInputHook, _PrefixVisibleFireDecisions
	if !_PrefixInputHook and (!IsObject(_PrefixVisibleFireDecisions)
		or _PrefixVisibleFireDecisions.Length == 0)
		return false
	_PrefixSetBuffer(_PrefixBuffer)
	_PrefixCancelRender()
	TooltipHide("RegistryProjection", true)
	_NotifySuggestionDismissed()
	return true
}

; Once the outermost registry transition commits, recompute the current answer
; without waiting for another physical key. The render remains debounced and
; runs only while the watcher lifecycle is active.
HotstringPrefixWatcherRefreshRegistryProjection() {
	global _PrefixInputHook, HSE_Buffer
	if A_IsSuspended or !_PrefixInputHook or HSE_Buffer == ""
		return false
	return _PrefixScheduleRender()
}

; Whether a near-miss record must be withheld whole rather than written.
;
; The near-miss row is PERSISTED — it reaches today.log, the metrics store and
; every replicated device — and it carries both columns, so the rule is the one
; the suggested/dismissed pair already follows: a private mapping is withheld
; entirely, because redacting the trigger while keeping the replacement (which
; IS the IBAN) leaks anyway.
;
; HONEST SCOPE: this guard is defence in depth, not a fix for a demonstrated
; leak. Today _TriggerSet is built only by _AddTriggerToIndex from the TOML /
; cache pipeline, whose rows carry no private values; imperative personal-info
; registrations live only in the engine registry and never enter this analytics
; set. The guard exists because that is one registration change away and every
; sibling persisted sink already honours the same flag.
; @param Entry {Object} A _TriggerSet entry.
; @return {Boolean} True when the row must not be written.
_NearMissIsWithheld(Entry) {
	return (IsObject(Entry) and Entry.HasOwnProp("IsPrivate") and Entry.IsPrivate) ? true : false
}

; Checks whether the typed buffer (at word boundary) is a known trigger
; typed manually (manual_typed_known_trigger) or within edit distance 1
; of a known trigger (hotstring_near_miss).
_CheckNearMiss(Buf, Generation := unset, PausedOverride := unset) {
	global _TriggerSet, _PrefixDeferredGeneration
	if !IsSet(Generation)
		Generation := _PrefixDeferredGeneration
	CanPublish := IsSet(PausedOverride)
		? _PrefixDeferredCanPublish(Generation, PausedOverride)
		: _PrefixDeferredCanPublish(Generation)
	if !CanPublish
		return
	; Defense in depth: the sole consumer (KL_LogHotstringNearMiss) is inert when the
	; keystats is off, so the whole O(n) scan is dead work then. _ResetPrefixBuffer
	; already gates + defers this, but guard here too in case the keystats stopped
	; between the deferred schedule and this firing (near-miss-on-hotpath-scan).
	if !Keystats.initialized
		return
	; Compare the last WORD, not the whole buffer. Since the star-fire path
	; re-seeds the preview from HSE_Buffer, this buffer can hold several words
	; plus the replacement that was just inserted — and every registered trigger
	; is a single word, so a whole-buffer comparison could never match anything
	; again after the first star fire of a sentence. The near-miss analytics went
	; quiet without a single error.
	Word := _PrefixWordTail(Buf)
	if (StrLen(Word) < 2)
		return
	key := StrLower(Word)
	; Exact match → user typed a known trigger without using the expansion
	if _TriggerSet.Has(key) {
		Entry := _TriggerSet[key]
		if _NearMissIsWithheld(Entry)
			return
		CanPublish := IsSet(PausedOverride)
			? _PrefixDeferredCanPublish(Generation, PausedOverride)
			: _PrefixDeferredCanPublish(Generation)
		if !CanPublish
			return
		try KL_LogHotstringNearMiss("manual_typed_known_trigger",
			Entry.Trigger, Entry.Output, Entry.Category)
		return
	}
	; Only report the first near-miss per reset to avoid spam
	Near := _NearMissFirst(_TriggerSet, key)
	if Near == ""
		return
	Entry := _TriggerSet[Near]
	if _NearMissIsWithheld(Entry)
		return
	CanPublish := IsSet(PausedOverride)
		? _PrefixDeferredCanPublish(Generation, PausedOverride)
		: _PrefixDeferredCanPublish(Generation)
	if !CanPublish
		return
	try KL_LogHotstringNearMiss("hotstring_near_miss",
		Entry.Trigger, Entry.Output, Entry.Category)
}

; The first trigger, in the set's own order, one edit away from Key.
;
; This runs after every word, as the next one starts: comparing the word with the
; whole catalogue took about 3 ms. One edit cannot touch both ends of a word, so
; the two texts share their first character or their last one, and only the
; triggers of a fitting length that do are compared.
; @param Triggers {Map} Lowercased trigger -> entry.
; @param Key {String} The typed word, lowercased, two characters or more.
; @returns {String} The trigger, "" when none is that close.
_NearMissFirst(Triggers, Key) {
	Ends := _NearMissEnds(Triggers)
	Length := StrLen(Key)
	First := SubStr(Key, 1, 1), Last := SubStr(Key, -1)
	Best := ""
	loop 3 {
		Near := Length + A_Index - 2
		for Bucket in [Near . "^" . First, Near . "$" . Last]
			if Ends.Has(Bucket)
				for Trigger in Ends[Bucket]
					; A map lists its lowercase texts in this order.
					if (Best == "" || StrCompare(Trigger, Best) < 0) && Triggers.Has(Trigger)
							&& _EditDistance1(Key, Trigger)
						Best := Trigger
	}
	return Best
}

; The triggers of a set by length and end character. It is a property of the set,
; so the rebuild that swaps the set drops it, and it is built again when the set
; has grown or shrunk since. A name it lists is checked in the set before use.
; @param Triggers {Map} Lowercased trigger -> entry.
; @returns {Map} "<length>^<first>" and "<length>$<last>" -> triggers.
_NearMissEnds(Triggers) {
	if Triggers.HasOwnProp("NearMissEnds") && Triggers.NearMissEnds.Count == Triggers.Count
		return Triggers.NearMissEnds.Buckets
	Buckets := Map()
	for Trigger in Triggers {
		Length := StrLen(Trigger)
		for Bucket in [Length . "^" . SubStr(Trigger, 1, 1), Length . "$" . SubStr(Trigger, -1)] {
			if !Buckets.Has(Bucket)
				Buckets[Bucket] := []
			Buckets[Bucket].Push(Trigger)
		}
	}
	Triggers.NearMissEnds := { Count: Triggers.Count, Buckets: Buckets }
	return Buckets
}

; Returns true when the Levenshtein distance between a and b is exactly 1: past
; their common start, what is left differs by its first character only, which was
; changed, or which one of the two does not have.
_EditDistance1(a, b) {
	if (a == b)
		return false
	At := 1
	while (SubStr(a, At, 1) == SubStr(b, At, 1))
		At += 1
	RestA := SubStr(a, At), RestB := SubStr(b, At)
	return SubStr(RestA, 2) == SubStr(RestB, 2) || SubStr(RestA, 2) == RestB || RestA == SubStr(RestB, 2)
}

KL_LogHotstringNearMiss(kind, trigger, replacement, h_type) {
	if !Keystats.initialized
		return
	KL_AppendLog(Map(
		"type",        kind,
		"app",         Keystats.session_app,
		"trigger",     trigger,
		"replacement", replacement,
		"h_type",      KL_HotstringFamily(h_type)
	))
}

; Ask the canonical engine oracle for the current completion decisions and
; project them into tooltip rows. The file catalogue is deliberately absent.
; How long a preview asked for at NowMs waits before it is drawn.
; @param NowMs {Number} The clock of the request, in milliseconds.
; @param LastDrawMs {Number} The same clock at the last draw, 0 when none was made.
; @param WindowMs {Number} The least time between two draws.
; @returns {Number} 0 to draw on the next timer turn.
_PrefixRenderWaitMs(NowMs, LastDrawMs, WindowMs) {
	return LastDrawMs == 0 ? 0 : Max(0, WindowMs - (NowMs - LastDrawMs))
}

; Throttled render scheduler — see [tooltip] preview_render_throttle_ms. A keystroke
; arms a one-shot timer; the next ones find it armed and leave it, so
; a burst collapses into one render per window. The flush re-runs the lookup
; against the CURRENT buffer, so the coalesced render always reflects the latest
; typed state. Only the visual preview is deferred — the expansion/fire path
; (HSE_DispatchMatch) stays fully synchronous, and _ResetPrefixBuffer keeps its
; immediate hide so a fired hotstring's tooltip vanishes at once.
_PrefixScheduleRender() {
	global _PrefixRenderScheduledGeneration, _PrefixRenderTimer
	global _PrefixDeferredGeneration
	global _PrefixRenderQueuedWallMs, _PrefixLastDrawWallMs
	QueuedWallMs := BootClockWallMs()
	; Read outside the arming try below: a missing registry key must fail loudly,
	; not read as a refused timer that leaves the preview silently undrawn.
	ThrottleMs := TimingsGet("tooltip", "preview_render_throttle_ms")
	PreviousCritical := Critical("On")
	try {
		_PrefixRenderQueuedWallMs := QueuedWallMs
		; Throttle: a render already armed for this lifecycle will read the
		; current buffer when it fires, so it absorbs this keystroke as is.
		if (_PrefixRenderTimer is Map
			and _PrefixRenderScheduledGeneration == _PrefixDeferredGeneration)
			return true
		; A new lifecycle gets a new immutable owner.
		TimerCancel(_PrefixRenderTimer)
		_PrefixRenderScheduledGeneration := _PrefixDeferredGeneration
		WaitMs := _PrefixRenderWaitMs(QueuedWallMs, _PrefixLastDrawWallMs, ThrottleMs)
		; At once is the next timer turn, once the key's own callback has returned.
		try _PrefixRenderTimer := TimerAfter(Max(1, Ceil(WaitMs)) / 1000,
			_PrefixRenderFlush.Bind(_PrefixDeferredGeneration),
			PREVIEW_RENDER_TIMER_PRIORITY)
		catch {
			_PrefixRenderTimer := 0
			_PrefixRenderScheduledGeneration := -1
			return false
		}
	} finally {
		Critical(PreviousCritical)
	}
	return true
}
; Cancel any pending debounced render. Called the instant a hotstring fires:
; the preview armed for the PRE-expansion buffer is now obsolete, and leaving
; the timer armed lets it fire reentrantly inside HSE_DispatchMatch's SendInput
; message pump — drawing a throwaway tooltip in the middle of the magic-key
; expansion (~35 ms added to that keystroke at speed). The fire path schedules a
; fresh render for the POST-expansion state itself, so nothing wanted is lost.
_PrefixCancelRender() {
	global _PrefixRenderScheduledGeneration, _PrefixRenderTimer
	PreviousCritical := Critical("On")
	try {
		TimerCancel(_PrefixRenderTimer)
		_PrefixRenderTimer := 0
		_PrefixRenderScheduledGeneration := -1
	} finally {
		Critical(PreviousCritical)
	}
}
_PrefixRenderFlush(Generation := unset) {
	global _PrefixWatcherSuppressed, HSE_Suppressed
	global _PrefixRenderScheduledGeneration, _PrefixRenderTimer
	global _PrefixRenderQueuedWallMs
	QueuedWallMs := 0
	if !IsSet(Generation)
		Generation := _PrefixRenderScheduledGeneration
	; Belt-and-suspenders: retire only this exact owner. A stale callback must
	; never cancel the fresh timer that resume installed in the same global slot.
	PreviousCritical := Critical("On")
	try {
		if (Generation == _PrefixRenderScheduledGeneration) {
			QueuedWallMs := _PrefixRenderQueuedWallMs
			TimerCancel(_PrefixRenderTimer)
			_PrefixRenderTimer := 0
			_PrefixRenderScheduledGeneration := -1
		}
	} finally {
		Critical(PreviousCritical)
	}
	; A render queued before suspend/stop belongs to the previous lifecycle even
	; if it happens to dispatch after resume. Gate on both generation and native
	; pause so the old state can never repaint itself into the new context.
	if !_PrefixDeferredCanPublish(Generation)
		return
	if QueuedWallMs > 0
		HotPath_RecordLatency("Prefix.RenderQueue", BootClockWallMs() - QueuedWallMs,
			TimingsGet("tooltip", "preview_render_throttle_ms"))
	; Skip while a send burst is in flight: TooltipShow is a ~20-55 ms Gui rebuild
	; (Build + Present + DWM border) that pumps the message loop, so running it
	; during an expansion could let the preview straddle the burst. The fire path
	; schedules a fresh render for the post-expansion state once suppression clears.
	if (_PrefixWatcherSuppressed or HSE_Suppressed) {
		; The keystroke that armed this render left the visible suggestion in
		; place for it to replace; with no render coming, its pixels are stale.
		if TooltipIsVisible() {
			TooltipHide("RenderSuppressed", true)
			_NotifySuggestionDismissed()
		}
		return
	}
	; Runs from a timer (outside _OnPrefixChar's try), so guard it — an unhandled
	; exception in a timer callback would surface a blocking error dialog.
	; The render is a timer thread that runs inside whichever thread next checks
	; messages (a key-down or OnChar callback): without a segment of its own, its
	; unsegmented time was billed to that callback as own time.
	RenderStarted := HotPath_Now()
	try {
		; A password field shows no suggestion of what it would not expand.
		if HSE_ExpansionWithheld() {
			if TooltipIsVisible() {
				TooltipHide("SecureField", true)
				_NotifySuggestionDismissed()
			}
		} else
			_LookupAndRender()
	}
	catch as Err
		try LoggerError("PrefixWatcher", "Deferred render failed: {1}.", Err.Message)
	HotPath_LogIfSlow("Prefix.RenderFlush", RenderStarted)
}

; Project one immutable engine decision into a display row. Candidate discovery,
; collision ordering and all fire gates stay owned by HSE_PreviewNextDecision;
; this layer only formats what that oracle already decided.
_PrefixDecisionDisplayText(Decision) {
	if !(IsObject(Decision) and Decision.HasOwnProp("Spec")
		and IsObject(Decision.Spec))
		return ""
	Spec := Decision.Spec
	; Personal values carry an immutable field/value snapshot on the same Spec
	; that will fire. Mask that snapshot for display without re-reading mutable
	; personal state or changing the complete value frozen for dispatch.
	if (Spec.HasOwnProp("PreviewFields") and Spec.HasOwnProp("PreviewValues")) {
		try return _PIPreviewMaskedText(Spec.PreviewFields, Spec.PreviewValues)
		catch
			return ""
	}
	; A Replacement with keys is a Send string, not screen text. The row shows what
	; it types, as on macOS and Linux: the decision carries that text in the typed
	; case. Keys alone type nothing, so they have no row.
	if !(Decision.HasOwnProp("OnlyText") and Decision.OnlyText) {
		return Decision.HasOwnProp("PreviewOutput") ? Decision.PreviewOutput : ""
	}
	return (Decision.HasOwnProp("Replacement") and Decision.Replacement is String)
		? Decision.Replacement : ""
}

_PrefixDecisionCategory(Spec) {
	if (Spec.HasOwnProp("Category") and Spec.Category != "")
		return Spec.Category
	if Spec.HasOwnProp("PreviewFields")
		return "personal"
	return ""
}

; Whether an engine decision doubles the character before the magic key. The
; bubble never offers one (no-repeat-preview): the repeat fallback can double
; almost every letter that is not the first of its word, so its row sat on
; nearly every keystroke and buried the expansions worth announcing. IsRepeat is
; the engine's own marker for the whole class, set by the transient fallback
; (HSE_TryRepeatKey) and by any Spec registered with the IsRepeat option, so no
; replacement text is inspected here. The engine still fires the doubling when
; the magic key is pressed; only the advance notice is withheld.
_PrefixDecisionIsDoubling(Decision) {
	return (IsObject(Decision) and Decision.HasOwnProp("Spec")
		and IsObject(Decision.Spec) and Decision.Spec.HasOwnProp("IsRepeat")
		and Decision.Spec.IsRepeat) ? true : false
}

_PrefixCandidateFromDecision(Decision, ContentGeneration,
		InputContextGeneration) {
	if !(IsObject(Decision) and Decision.HasOwnProp("Spec")
		and IsObject(Decision.Spec))
		return ""
	; The HSE answer is local to this lookup. Clone it before adding the preview
	; owner's epochs so no renderer mutation leaks back into engine state.
	Decision := Decision.Clone()
	Decision.PrefixContentGeneration := ContentGeneration
	Decision.PrefixInputContextGeneration := InputContextGeneration
	Text := _PrefixDecisionDisplayText(Decision)
	if !(Text is String) or Text == ""
		return ""
	Spec := Decision.Spec
	Category := _PrefixDecisionCategory(Spec)
	Section := Spec.HasOwnProp("Section") ? Spec.Section : ""
	return {
		Trigger: Spec.HasOwnProp("Trigger") ? Spec.Trigger : "",
		Output: Text,
		Category: Category,
		Section: Section,
		Length: Spec.HasOwnProp("Length") ? Spec.Length : 0,
		Priority: Spec.HasOwnProp("Priority") ? Spec.Priority : "",
		GroupOrder: Spec.HasOwnProp("GroupOrder") ? Spec.GroupOrder : 0,
		Seq: Spec.HasOwnProp("Seq") ? Spec.Seq : 0,
		Delay: Decision.HasOwnProp("GateDurationMs")
			? Decision.GateDurationMs / 1000 : 0,
		IsPrivate: (Spec.HasOwnProp("IsPrivate") and Spec.IsPrivate) ? true : false,
		Completion: Decision.HasOwnProp("Completion") ? Decision.Completion : "",
		FireDecision: Decision
	}
}

; Ask the engine the only two questions represented by the bubble: what fires
; on a normal end character, and what fires on the configured magic key. The
; old collector walked a second file-derived index, ranked its own candidate
; union, then asked the matcher whether the chosen row happened to be valid.
; That could never discover a different live winner or a same-trigger reload.
; A doubling winner is withheld rather than replaced: the engine's answer stays
; the only candidate for its completion key, so no lower row can take its place.
_PrefixCollectCandidates(ContentGeneration := unset,
		InputContextGeneration := unset) {
	global HSE_Buffer, HSE_WORD_TERMINATORS, ScriptInformation
	global _PrefixContentGeneration, _PrefixInputContextGeneration
	Candidates := []
	if !IsSet(HSE_Buffer) or HSE_Buffer == ""
		return Candidates
	if !IsSet(ContentGeneration)
		ContentGeneration := _PrefixContentGeneration
	if !IsSet(InputContextGeneration)
		InputContextGeneration := _PrefixInputContextGeneration

	; Delimiter selection is by scalar; a UTF-16 high half cannot complete an END body.
	EndCompletion := SubStr(HSE_WORD_TERMINATORS, 1, _TextCodepointWidth(
		HSE_WORD_TERMINATORS, 1, StrLen(HSE_WORD_TERMINATORS)))
	if EndCompletion != "" {
		EndDecision := HSE_PreviewNextDecision(HSE_Buffer, EndCompletion)
		if !_PrefixDecisionIsDoubling(EndDecision) {
			EndCandidate := _PrefixCandidateFromDecision(EndDecision,
				ContentGeneration, InputContextGeneration)
			if IsObject(EndCandidate)
				Candidates.Push(EndCandidate)
		}
	}

	MagicKey := (IsSet(ScriptInformation) and ScriptInformation.Has("MagicKey"))
		? ScriptInformation["MagicKey"] : ""
	if MagicKey != "" and MagicKey !== EndCompletion {
		MagicDecision := HSE_PreviewNextDecision(HSE_Buffer, MagicKey)
		if !_PrefixDecisionIsDoubling(MagicDecision) {
			MagicCandidate := _PrefixCandidateFromDecision(MagicDecision,
				ContentGeneration, InputContextGeneration)
			if IsObject(MagicCandidate)
				Candidates.Push(MagicCandidate)
		}
	}
	return Candidates
}

_LookupAndRender(CollectFn := unset, ResolveFn := unset) {
	global _PrefixBuffer
	global _PrefixRenderQueuedWallMs
	global _PrefixContentGeneration, _PrefixInputContextGeneration, _PrefixDeferredGeneration
	; Capture text and both ownership epochs as one in-memory context. Candidate
	; resolution may yield in a callable; these immutable values follow every
	; FireDecision through the renderer's final commit oracle.
	PreviousCritical := Critical("On")
	try {
		PrefixSnapshot := _PrefixBuffer
		ContentGeneration := _PrefixContentGeneration
		InputContextGeneration := _PrefixInputContextGeneration
		EmptyOwner := { Generation: InputContextGeneration,
			ContentGeneration: ContentGeneration,
			TooltipOwner: _PrefixCaptureTooltipOwner(),
			DeferredGeneration: _PrefixDeferredGeneration }
		PreviewStartedWallMs := _PrefixRenderQueuedWallMs
	} finally {
		Critical(PreviousCritical)
	}
	Len := StrLen(PrefixSnapshot)
	; A flush already dispatched before the high unit can take its snapshot
	; after that unit. Timer cancellation alone cannot revoke this invocation.
	if Len > 0 && _TextCompleteTailScalar(PrefixSnapshot) == ""
		return false
	; This render is scheduled by the post-fire buffer sync, so it prints the
	; resolved replacement without the user typing anything further — the one
	; DEBUG site that fires on the expansion itself rather than on a keystroke.
	if LoggerIsDebugEnabled()
		LoggerDebug("PrefixWatcher", "Lookup and render: buffer_units={1} len={2}.", _PrefixLogSafe(PrefixSnapshot), Len)
	CandidateStarted := HotPath_Now()
	Candidates := IsSet(CollectFn) ? CollectFn.Call(ContentGeneration, InputContextGeneration)
		: _PrefixCollectCandidates(ContentGeneration, InputContextGeneration)
	HotPath_LogIfSlow("Prefix.PreviewDecisions", CandidateStarted)
	if (Candidates.Length == 0) {
		if LoggerIsDebugEnabled()
			LoggerDebug("PrefixWatcher", "No prefix match: buffer_units={1}.", _PrefixLogSafe(PrefixSnapshot))
		_PrefixRenderDictionaryOrRetire(EmptyOwner, "LookupNoMatch", PrefixSnapshot, ContentGeneration, InputContextGeneration)
		return
	}
	if LoggerIsDebugEnabled()
		LoggerDebug("PrefixWatcher", "Prefix match: buffer_units={1} candidates={2}.", _PrefixLogSafe(PrefixSnapshot), Candidates.Length)

	; Candidate collection already returns the engine's one canonical winner for
	; each completion key, ordered end-char then magic. There are no speculative
	; losers to dim and no trigger-suffix heuristic to classify.
	Items := []
	MetadataStarted := HotPath_Now()
	for _, Entry in Candidates {
		Cfg := IsSet(ResolveFn) ? ResolveFn.Call(Entry.Category, Entry.Section)
			: HotstringsResolve(Entry.Category, Entry.Section)
		if !Cfg.ShowTooltip
			continue
		Decision := Entry.FireDecision
		; The preview switches decide which family may paint at all: the star
		; family (magic-key completion) and the autocorrect family (end character)
		; each have their own, as on macOS and Linux. Dispatch is unaffected.
		if !HSE_PreviewSwitchCurrent(HSE_PreviewFamilySwitch(Decision))
			continue
		; The tint is the colour switch's: off, every bubble is neutral.
		Color := HSE_PreviewSwitchCurrent(ConfigLeaf.PREVIEW_COLORED_TOOLTIPS)
			? Cfg.Color : ""
		GateDurationMs := Decision.HasOwnProp("GateDurationMs")
			? Decision.GateDurationMs : 0
		RemainingMs := Decision.HasOwnProp("RemainingMs")
			? Decision.RemainingMs : 0
		; Equality is technically fireable in the dispatch gate, but a row with no
		; remaining interaction window cannot be honestly painted after a debounce.
		if (GateDurationMs > 0 and RemainingMs <= 0)
			continue
		TriggerLabel := (Decision.EndChar == "") ? Decision.Completion : "↵"
		; The category glyph tells the categories apart where the tint cannot
		; (category_glyph.ahk); its switch hides it. Resolved with the colour, so
		; the cached Cfg costs nothing more here.
		ShowGlyph := Cfg.HasOwnProp("Glyph") && Cfg.Glyph != ""
			&& HSE_PreviewSwitchCurrent(ConfigLeaf.PREVIEW_CATEGORY_GLYPHS)
		Item := { Text: Entry.Output, TriggerLabel: TriggerLabel,
		          Glyph: ShowGlyph ? Cfg.Glyph : "", GlyphNameKey: ShowGlyph ? Cfg.GlyphNameKey : "",
		          ColorHex: Color, DurationSec: GateDurationMs / 1000,
		          Trigger: Entry.Trigger, Category: Entry.Category,
		          IsDimmed: false, FireDecision: Decision,
		          IsPrivate: (Entry.HasOwnProp("IsPrivate") and Entry.IsPrivate) ? true : false }
		Item.PreviewStartedWallMs := PreviewStartedWallMs
		if GateDurationMs > 0 {
			Item.ExpireOriginTick := Decision.GateOriginTick
			Item.ExpireDurationMs := GateDurationMs
		}
		Items.Push(Item)
	}
	HotPath_LogIfSlow("Prefix.PreviewMetadata", MetadataStarted)
	if (Items.Length == 0) {
		if LoggerIsDebugEnabled()
			LoggerDebug("PrefixWatcher", "DBG no candidate may be shown (ShowTooltip=false or its preview switch off), hiding.")
		_PrefixRenderDictionaryOrRetire(EmptyOwner, "LookupNoItems", PrefixSnapshot, ContentGeneration, InputContextGeneration)
		return
	}
	if LoggerIsDebugEnabled() {
		; A private row's TEXT is the user's own IBAN, card number or SSN, and
		; DEBUG is exactly the level a user is asked to switch on when reporting a
		; bug — so the count is logged and the content is not. The bubble itself is
		; unaffected: showing the user their own data on their own screen is the
		; whole feature.
		if Items[1].IsPrivate
			LoggerDebug("PrefixWatcher", "DBG calling TooltipShow: {1} item(s), first is a private mapping (content withheld).", Items.Length)
		else
			LoggerDebug("PrefixWatcher", "DBG calling TooltipShow: {1} item(s), first='{2}'.", Items.Length, Items[1].Text)
	}
	; Candidate collection and config resolution can yield to a physical OnChar.
	; Refuse the old answer at the last boundary before it becomes a tooltip
	; request; comparing the content generation also closes ABA mutations.
	if !_PrefixRenderStillCurrent(PrefixSnapshot, ContentGeneration)
		return
	if !HotstringPrefixWatcherDecisionItemsStillCurrent(Items)
		return
	TooltipShow(Items, 0, true, 0, PREVIEW_RENDER_TIMER_PRIORITY)
}

; Types a hotstring decided after its end character, on a later turn (the word engine's correction), and syncs the
; watcher as for one that fires on the character: Ending is what the screen already shows after its trigger.
; @param Spec {Object} The Spec to dispatch.
; @param Ending {String} The end character, with what typography put before it.
; @returns {Boolean} True once it is typed, or on its way.
_PrefixFireLater(Spec, Ending) {
	global HSE_LastEndChar, HSE_TypoNbspStripped
	_PrefixCancelRender()
	HSE_LastEndChar := Ending, HSE_TypoNbspStripped := false
	Effect := 0
	Fired := HSE_DispatchMatch(Spec, Ending, &Effect)
	if (Fired is Map) && Fired.Has("Pending")
		return true
	if !Fired
		return false
	_PrefixJournalFire(Spec, false)
	_PrefixCommitPostFireEffect(Effect)
	return true
}

; With no hotstring row to show, the sum just typed may offer its result
; (typed_sum.ahk), or the dictionary layer the completion of the word
; (dictionary/engine/layer.ahk); otherwise the empty answer retires
; the surface. The offer passes the same last currency check as a hotstring row.
_PrefixRenderDictionaryOrRetire(Owner, DbgTag, PrefixSnapshot, ContentGeneration, InputContextGeneration) {
	Items := TypedSumOffer_Items(ContentGeneration, InputContextGeneration)
	; The word engine answers on a later turn, which asks for the row again.
	if !IsObject(Items)
		Items := DictionaryLayer_CompletionItems(PrefixSnapshot, ContentGeneration, InputContextGeneration,
			() => _PrefixRenderDictionaryOrRetire(Owner, DbgTag, PrefixSnapshot, ContentGeneration, InputContextGeneration))
	; Meanwhile the pixels of the letter before stay, as while a render is throttled: nothing claims them.
	if Items == DICTIONARY_ANSWER_AWAITED
		return true
	if !IsObject(Items)
		return _PrefixRetireEmptyLookup(Owner, DbgTag)
	if !_PrefixRenderStillCurrent(PrefixSnapshot, ContentGeneration)
		return false
	return TooltipShow(Items, 0, true, 0, PREVIEW_RENDER_TIMER_PRIORITY)
}

; An empty answer is still a publication: it retires pixels and their metric.
; Reuse the input/context/surface ownership rule, plus the lookup lifecycle, so
; a yielded old answer cannot erase a newer surface or act after a pause.
_PrefixRetireEmptyLookup(Owner, DbgTag) {
	PreviousCritical := Critical("On")
	try {
		if !_PrefixDeferredCanPublish(Owner.DeferredGeneration)
			or !_PrefixInputCommitStillCurrent(Owner)
			return false
		; The renderer detaches its exact metric record with the pixels. A second
		; dismissal after that call could target a replacement published by logging.
		return TooltipHide(DbgTag, true)
	} finally Critical(PreviousCritical)
}
