; metrics/engine/journal/hotstring_log.ahk

; ==============================================================================
; MODULE: Keystats — Fired-Hotstring Record
; DESCRIPTION:
; The single sink for a hotstring that actually fired: it flushes the typing
; buffer, appends one ``hotstring`` row to today.log, feeds the ROI accumulator
; and pushes one WPM sample per replacement character.
;
; WHY IT IS ITS OWN FILE:
; This row is the one place in the driver where a personal-info expansion could
; be written out verbatim, and it writes the replacement TWICE — once as a
; field, once inside the ``tag`` marker. That contract needs a regression test
; that inspects the row itself, and the rest of metrics/engine/keystats.ahk
; installs OS hooks at load, so the headless suite cannot include it. Splitting
; the record out is what lets tests/unit/hotstrings/engine/engine/test_fire_log_privacy.ahk
; drive the real function against a recording KL_AppendLog instead of asserting
; on a copy of it.
;
; FEATURES & RATIONALE:
; 1. Privacy without losing the metric. A private mapping is redacted, never
;    dropped: the WPM widget and the ROI counter need LENGTHS, not text, so the
;    arithmetic is computed from the real strings and only what is PERSISTED is
;    replaced. Skipping the call outright would trade a privacy bug for a
;    metrics bug — macOS forwards its is_private flag for the same reason.
; 2. Both columns are withheld, not just the replacement. The trigger of a
;    personal mapping is a fragment of the same secret, and "@iban★" tells a
;    reader which secret followed it.
; 3. Mirrors hammerspoon/modules/keystats/init.lua (M.log_hotstring)
;    byte-for-byte for the non-private case: buffer flushed FIRST so the fire is
;    ordered after the trigger characters that produced it, ``net_saved_chars``
;    auto-computed from StrLen (HS uses utf8.len), the session app as the
;    fallback, and the same ``tag`` marker.
; ==============================================================================

#Requires Autohotkey v2.0+

#Include ../privacy/hotstring_family.ahk





; =========================================
; =========================================
; ======= 1/ Fired-hotstring record =======
; =========================================
; =========================================

/**
 * Logs a hotstring expansion event.
 *
 * ``is_private`` is set by the fire path from the matched Spec (see
 * _MakeHotstringMeta). When it is true the persisted row keeps the SHAPE of the
 * expansion — same field count, same string lengths, so net_saved_chars and the
 * WPM pushes are unchanged — and none of its content. today.log is ingested
 * into the metrics store, replicated to every other device and kept for
 * fourteen days, which is why "it is only a local scratch file" was never a
 * reason to write an IBAN into it.
 *
 * @param {String} trigger - The abbreviation that fired.
 * @param {String} replacement - The resolved expansion.
 * @param {String} h_type - Category tag ("star", "endchar", or the TOML group),
 *     stored as its family when category is empty.
 * @param {String} app_name - Overrides the session app when non-empty.
 * @param {String} category - TOML category, for the WPM widget's colouring.
 * @param {String} section - TOML section, for the WPM widget's colouring.
 * @param {Boolean} is_private - True when trigger and replacement are the
 *     user's own personal data.
 * @param {Func} publish_guard - Optional lifecycle predicate supplied by the
 *     deferred queue. It is re-checked at every mutation boundary.
 * @return {Boolean} True once the fire is consumed; false when lifecycle
 *     ownership expired before publication.
 */
KL_LogHotstring(trigger, replacement, h_type := "unknown", app_name := "", category := "", section := "", is_private := false, publish_guard := unset) {
	; This sink mutates three independent stores. The deferred queue owns a fire
	; only while the driver is live; native Suspend does not stop its timer, so the
	; guard must precede KL_FlushBuffer (the first destructive mutation), not live
	; solely in KL_AppendLog below. Shutdown is the explicit exception: its lease
	; persists pre-pause rows before the process loses the in-memory batch.
	if A_IsSuspended && !Keystats._shutting_down
		return false
	if IsSet(publish_guard) && !publish_guard.Call()
		return false
	; The diagnostic line reaches the same rotating log as the row below, and
	; DEBUG is the level a user is asked to switch on when reporting a bug — so
	; a private trigger is withheld here exactly as it is withheld from the row.
	if is_private {
		LoggerDebug("WPMWidget", "KL_LogHotstring: private mapping cat='{1}' sec='{2}' init={3} (trigger withheld).", HotstringCategoryLogName(category), section, Keystats.initialized)
	} else {
		LoggerDebug("WPMWidget", "KL_LogHotstring: trigger='{1}' cat='{2}' sec='{3}' init={4}", trigger, HotstringCategoryLogName(category), section, Keystats.initialized)
	}
	if !Keystats.initialized
		return true
	if IsSet(publish_guard)
		KL_FlushBuffer(publish_guard, &FlushDeferred)
	else
		KL_FlushBuffer(, &FlushDeferred)
	; Another detached flush owns the older typing snapshot. Retain this fire and
	; retry after that owner publishes, otherwise its canonical row can overtake
	; the keystrokes that preceded it.
	if FlushDeferred
		return false
	; A slow flush may yield after taking its buffer snapshot. Re-check before the
	; fired row and every realtime sink so a pause transition cannot continue the
	; deferred pipeline under native Suspend.
	if A_IsSuspended && !Keystats._shutting_down
		return false
	if IsSet(publish_guard) && !publish_guard.Call()
		return false
	app := (app_name != "") ? app_name : Keystats.session_app
	; Measured on the REAL strings, before any redaction: this is the number the
	; ROI counter accumulates and it must not change because the mapping is
	; private. PersonalInfoRedactForLog preserves StrLen, so the row stays
	; internally consistent with it either way.
	net_saved := StrLen(replacement) - StrLen(trigger)
	logged_trigger := is_private ? PersonalInfoRedactForLog(trigger) : trigger
	logged_replacement := is_private ? PersonalInfoRedactForLog(replacement) : replacement
	FireAccepted := KL_AppendLog(Map(
		"type",            "hotstring",
		"app",             app,
		"trigger",         logged_trigger,
		"replacement",     logged_replacement,
		"h_type",          KL_HotstringFamily(category != "" ? category : h_type),
		"net_saved_chars", net_saved,
		; The SECOND place the replacement is written. A fix that redacts the
		; field above and forgets this marker leaves the value in the log in
		; full, one column to the right.
		"tag",             "<hotstring>" . logged_replacement . "</hotstring>"
	), &FireRejectedBySuspend, publish_guard?)
	; A pause or owner revocation may win after the pre-call generation check.
	; The append reports that exact lifecycle refusal so the drain preserves its
	; fire and untouched suffix. Privacy/validation drops remain terminal.
	if FireRejectedBySuspend
		return false
	; A lifecycle refusal remains queued for a fresh owner; an accepted row or a
	; terminal privacy/validation drop must never be duplicated in a later context.
	if IsSet(publish_guard) && !publish_guard.Call()
		return true
	; A privacy/validation drop consumes the queued fire but must not leak into
	; derived ROI or WPM stores after the canonical row was refused.
	if !FireAccepted
		return true
	Keystats.last_flush_time := A_TickCount
	; On a suspended shutdown the durable rows above are terminalized under the
	; shutdown lease, but live ROI/WPM state must remain inert: no UI or session
	; accumulator is allowed to mutate while the user sees the driver as paused.
	if KL_CaptureHeld()
		return true
	; The ROI accumulator gets the REDACTED trigger and is told why. It does not
	; "only need net_saved": KL_Roi_OnHotstring stores the trigger as a key of
	; trigger_last_use and KL_Roi_HalflifeTick writes that key back out into a
	; trigger_halflife row — so handing it the redaction alone would collapse
	; every private trigger of the same length onto one key (@cb★, @cc★ and @ss★
	; are all four bullets), and one of them being used today would keep the other
	; two looking fresh forever. The flag makes it skip the half-life map instead,
	; which is the honest answer: the savings still accumulate, and "this trigger
	; is stale, consider pruning it" was never advice anyone would take about
	; their own IBAN.
	try KL_Roi_OnHotstring(logged_trigger, net_saved, is_private)
	; Feed the real-time WPM widget — pass the TOML category so the widget
	; can resolve the correct color and skip coloring for neutral groups.
	; Counted from the real replacement: the widget measures keystrokes saved,
	; and a private expansion saved exactly as many as a public one.
	; The live speed counts the produced text: the erased trigger leaves the
	; window first (maintainer decision MET-17, 21 November 2026, as on macOS).
	try WPMWidget_Retract(StrLen(trigger))
	repl_len := StrLen(replacement)
	Loop repl_len
		try WPMWidget_Push(true, false, false, category, section)
	return true
}
