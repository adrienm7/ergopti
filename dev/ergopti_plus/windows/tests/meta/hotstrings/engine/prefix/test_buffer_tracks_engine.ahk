; tests/meta/hotstrings/engine/prefix/test_buffer_tracks_engine.ahk

; ==============================================================================
; MODULE: Regression — the watcher buffer must describe what is on screen
; DESCRIPTION:
; The tooltip is rendered from _PrefixBuffer; the expansion is decided from
; HSE_Buffer. Whenever those two stop describing the same text, the tooltip
; either promises an expansion that will not happen or hides one that will.
; This file guards the two ways they were drifting, both found while fixing the
; word-boundary divergence.
;
; ROOT CAUSE ENCODED — 1. BACKSPACE, SKEWED ONE WAY.
; VK_BACK sat in the watcher's ResetVKs, so a backspace WIPED _PrefixBuffer to
; empty. The engine did the opposite: HSE_FeedBackspace decrements by one,
; deliberately — preserving the in-word context is described in its own comment
; as the whole point of the rewrite. So after deleting a single typo the engine
; would still fire a hotstring that the tooltip had stopped offering, and the
; user had to retype the whole word before a suggestion returned.
;
; ROOT CAUSE ENCODED — 2. A DECLINED MATCH, SKEWED THE OTHER WAY.
; A match is not a fire: the time-activation gate, the mixed-case gate and the
; raw-callback guards can all decline one. The code already knew this — it gates
; the metrics pipeline on _HseFired, with a comment saying a declined match must
; not be counted as an expansion — but the buffer resync directly below ran
; unconditionally. It stripped the trigger from _PrefixBuffer and appended the
; Replacement as though the expansion had happened, while the screen still held
; the trigger and the just-typed character. Every later lookup anchored on text
; that had never been typed.
;
; Both are fixed by routing the two cases that leave the screen in the SAME
; state through the same code: _PrefixAppendTypedChar.
;
; SCOPE: source introspection of the watcher, plus behavioural coverage of the
; buffer helpers.
; ==============================================================================

#Requires AutoHotkey v2.0





; ======================================================
; ======================================================
; ======= 1/ Backspace shrinks, it does not wipe =======
; ======================================================
; ======================================================

; Runs a case, then ends the render and the fire log an edited word asks for.
_PBT_Case(Body) {
	try Body()
	finally _PrefixInvalidateDeferredEffects()
}

_PBT_BackspaceIsNotAResetKey() {
	global _PrefixBuffer, HSE_Buffer, _PrefixModifierIsDown
	Saved := _PrefixBuffer
	SavedEngine := HSE_Buffer
	_PrefixModifierIsDown := (*) => false
	try {
		HSE_Buffer := "abc"
		_PrefixBuffer := "abc"
		_OnPrefixKeyDown(0, 0x08, 0x0E)
		AssertEqual("ab", _PrefixBuffer,
			"backspace must shrink the watcher buffer by one character — wiping it left the engine still able to fire a hotstring the tooltip had stopped offering, because HSE_FeedBackspace only decrements")
		AssertEqual("ab", HSE_Buffer, "the same keydown must decrement the engine exactly once")
	} finally {
		_PrefixBuffer := Saved
		HSE_Buffer := SavedEngine
	}
}

; The decrement must actually be a decrement, and must not underflow.
;
; HSE_Buffer is set explicitly throughout: the production helper owns both
; decrements as one transaction. Leaving it to whatever a previous test happened
; to leave behind would make these assertions depend on execution order.
_PBT_BackspaceDecrementsByOne() {
	global _PrefixBuffer, HSE_Buffer
	Saved := _PrefixBuffer
	SavedEngine := HSE_Buffer
	try {
		HSE_Buffer := "abc"
		_PrefixBuffer := "abc"
		_PrefixFeedBackspace()
		Assert(_PrefixBuffer == "ab",
			"one backspace must remove exactly one character — got '" . _PrefixBuffer . "'")
		Assert(HSE_Buffer == "ab",
			"the same backspace must decrement the engine exactly once — got '" . HSE_Buffer . "'")

		_PrefixFeedBackspace()
		_PrefixFeedBackspace()
		Assert(_PrefixBuffer == "",
			"backspacing the whole buffer must empty it — got '" . _PrefixBuffer . "'")

		; One more than there are characters must be harmless. With the engine
		; buffer also empty there is genuinely nothing on screen to recover.
		HSE_Buffer := ""
		_PrefixFeedBackspace()
		Assert(_PrefixBuffer == "",
			"backspacing an empty buffer must stay empty rather than underflow")
	} finally {
		_PrefixBuffer := Saved
		HSE_Buffer := SavedEngine
	}
}

; The other half of the same contract: an empty preview does NOT always mean
; there is nothing on screen. Typing a terminator resets the preview while the
; engine keeps it, so a backspace deleting that terminator re-exposes the
; previous word on the engine side — and the preview must follow it back rather
; than stay silent for the rest of that word.
_PBT_BackspaceRecoversTheWordTheEngineStillHolds() {
	global _PrefixBuffer, HSE_Buffer
	Saved := _PrefixBuffer
	SavedEngine := HSE_Buffer
	try {
		; State immediately before backspacing the space out of "bonjour ": the
		; engine still owns the terminator, while the preview was reset when that
		; space was typed and has nothing of its own left.
		HSE_Buffer := "bonjour "
		_PrefixBuffer := ""
		_PrefixFeedBackspace()
		Assert(HSE_Buffer == "bonjour",
			"one physical backspace must decrement the engine exactly once")
		Assert(_PrefixBuffer == "bonjour",
			"the preview must recover the word the engine still holds — left empty, the tooltip stays silent for a trigger the engine would expand, and cannot catch up for the rest of the word. Got: '" . _PrefixBuffer . "'")
	} finally {
		_PrefixBuffer := Saved
		HSE_Buffer := SavedEngine
	}
}

; VK_BACK must not creep back into the reset list, which is where it lived.
_PBT_ResetListExcludesBackspace() {
	AssertTrue(KS_IsContextResetKey(0x0D), "Enter stays a reset key, so the check below can fail")
	AssertFalse(KS_IsContextResetKey(0x08),
		"VK_BACK must not belong to ResetVKs — a reset wipes the preview buffer, and the engine only decrements")
}





; ===============================================================
; ===============================================================
; ======= 2/ A declined match must not rewrite the buffer =======
; ===============================================================
; ===============================================================

_PBT_DeclinedMatchTakesTheNoMatchPath() {
	Body := _DriverFuncBody("_OnPrefixChar")

	FiredGate := InStr(Body, "if !_HseFired")
	Assert(FiredGate > 0,
		"the char path must branch on _HseFired before touching the buffer — a match that did not fire changed nothing on screen, so rewriting the buffer with its Replacement described text that was never typed")

	; The resync that strips the trigger and appends the Replacement must sit
	; AFTER that gate, or it still runs on a decline.
	Resync := InStr(Body, "_PrefixBuffer .= HSEMatch.Replacement")
	Assert(Resync == 0 or Resync > FiredGate,
		"the post-expansion resync must come after the _HseFired gate")
}

; The two paths that leave the screen in the same state must share one
; implementation — keeping them separate is what let them diverge.
_PBT_OneAppendPath() {
	Body := _DriverFuncBody("_PrefixAppendTypedChar")
	Assert(Body != "", "_PrefixAppendTypedChar() must exist as the single buffer-growth path")
	Assert(InStr(Body, "_PrefixWordBoundaries()") > 0,
		"the append path must start a fresh word on a boundary character, using the shared boundary derivation")
	Assert(InStr(Body, "_PrefixScheduleRender()") > 0,
		"the append path must re-render the preview for the new buffer")

	Src := _DriverSourceNoComments()
	Grows := 0
	Pos := 1
	while (Pos := InStr(Src, "_PrefixBuffer .= Char", false, Pos)) {
		Grows += 1
		Pos += 1
	}
	Assert(Grows <= 1,
		"only _PrefixAppendTypedChar may append a typed character to the watcher buffer (found " . Grows . " site(s)) — a second site is how the declined-match case came to be handled differently from the no-match case")
}

; Behavioural: the append path itself.
_PBT_AppendGrowsAndBoundaryResets() {
	global _PrefixBuffer
	Saved := _PrefixBuffer
	try {
		_PrefixBuffer := "ab"
		_PrefixAppendTypedChar("c")
		Assert(_PrefixBuffer == "abc",
			"a normal character must extend the buffer — got '" . _PrefixBuffer . "'")

		; A single character before the boundary, deliberately: the reset path
		; runs deferred near-miss analytics for buffers of 2+ chars, and that
		; touches the Keystats singleton, which this harness stubs as a bare
		; class. One char short-circuits that branch and still proves the reset.
		_PrefixBuffer := "a"
		_PrefixAppendTypedChar(" ")
		Assert(_PrefixBuffer == "",
			"a word-boundary character must start a fresh word — got '" . _PrefixBuffer . "'")
	} finally {
		_PrefixBuffer := Saved
	}
}


; ROOT CAUSE ENCODED — 3. AN EXPANSION, DERIVED TWICE.
; After a star fire the watcher rebuilt its buffer by replaying the edit itself:
; strip (Spec.Length - 1), append the replacement, then truncate to the suffix
; after the last boundary if that suffix was in the index. The engine had
; ALREADY done the same edit on HSE_Buffer with a different arithmetic (strip
; Spec.Length, because its buffer holds the magic key this one does not).
;
; Measured (driver DEBUG log, 2026-07-21 18:10:30): typing "at" then the magic
; key fired the repeat t★ → tt and left _PrefixBuffer holding "tt" while
; HSE_Buffer held "…att":
;     OnChar: char='★' prefixBuf='at' hseBuf='…⚠️ at'
;     FIRE trig='t★' bs=2 burst='{BackSpace 2}{Text}tt'
;     _LookupAndRender: buf='tt'  ->  prefix MATCH for 'tt'
; Two wrongs at once: "tt" was offered (a trigger the engine refuses mid-word),
; and "att" → "attention" was never looked up at all, because a SearchKey
; derived from "tt" cannot reach it. Typing "att" by hand showed the tooltip;
; pressing at★ produced the same text on screen and no tooltip.
_PBT_ExpansionSyncDerivesFromEngineBuffer() {
	Body := _DriverFuncBody("_PrefixCommitPostFireEffect")
	Assert(Body != "", "_PrefixCommitPostFireEffect() must own the post-expansion sync")
	EngineSnapshot := InStr(Body, "_PrefixPostFireDecision(Effect, HSE_Buffer")
	CanonicalPublish := InStr(Body, "_PrefixSetBuffer(Decision.Buffer)", true,
		EngineSnapshot)
	Assert(EngineSnapshot > 0 and CanonicalPublish > EngineSnapshot,
		"the post-expansion sync must take the engine buffer verbatim. Replaying the edit here "
		. "means deriving one fact twice, with two arithmetics that already disagreed about "
		. "whether the magic key is in the buffer")
}

_PBT_ConsumedDelimiterKeepsCascadeVisible() {
	Consumed := _PrefixPostFireDecision({
		ClearAll: false,
		KnownBoundaryAfter: false
	}, "ct", 64)
	AssertFalse(Consumed.Reset,
		"a consumed completion key is absent from the screen and must not reset the replacement context")
	AssertEqual("ct", Consumed.Buffer,
		"the preview must receive the canonical replacement which can prefix a cascade")
	AssertTrue(Consumed.Schedule,
		"the replacement must be looked up immediately so ct★ is visible before the next key")

	Emitted := _PrefixPostFireDecision({
		ClearAll: false,
		KnownBoundaryAfter: true
	}, "ct ", 64)
	AssertTrue(Emitted.Reset,
		"an actually emitted terminator still ends the preview context")
	AssertFalse(Emitted.Schedule,
		"a completed word must not schedule a cascade render")

	Body := _DriverFuncBody("_OnPrefixChar")
	Assert(Body != "", "_OnPrefixChar must publish the engine's committed effect")
	Assert(InStr(Body, "&CommittedScreenEffect") > 0
		and InStr(Body, "_PrefixCommitPostFireEffect(CommittedScreenEffect)") > 0,
		"the dispatch result and post-fire preview must share one immutable engine effect")
	Assert(InStr(Body, 'HSE_LastEndChar == ""') == 0,
		"preview synchronisation must not infer a boundary merely from the key which selected the match")
}

; The old replay is gone, not merely bypassed: a second derivation left in place
; is a second derivation that can be re-enabled by a well-meaning edit.
_PBT_NoParallelExpansionArithmetic() {
	Src := _DriverSourceNoComments()
	Assert(InStr(Src, "HSEMatch.Length : 0) - 1") == 0,
		"the watcher must not recompute a strip length from the match. The engine strips "
		. "Spec.Length from a buffer that contains the magic key; this one used Length - 1 "
		. "because its buffer does not — two rules for one edit")
	; The banned thing is index membership DRIVING A BUFFER REWRITE — the loop that
	; chopped _PrefixBuffer down until a suffix happened to be indexed, discarding
	; the left context _LookupAndRender needs to place a word boundary, which is
	; what hid the 'att' suggestion. This used to be asserted as "the token
	; _PrefixIndex.Has(Suffix) must not appear anywhere", which is a proxy, not the
	; guarantee: probing the ENGINE buffer's suffixes against the index is how the
	; preview now reaches the same candidate set as the matcher, and it reads the
	; index without touching any buffer. Assert the guarantee instead, so a real
	; truncation is still caught however it is spelled.
	Collect := _DriverFuncBody("_PrefixCollectCandidates")
	Assert(Collect != "",
		"_PrefixCollectCandidates() must exist — it is where the preview asks the index for "
		. "candidates, and an absent body would make the assertion below pass vacuously")
	Assert(InStr(Collect, "_PrefixBuffer") == 0,
		"candidate collection must be READ-ONLY with respect to the preview buffer. "
		. "Consulting the index is fine; letting index membership rewrite or shorten "
		. "_PrefixBuffer is the truncation that hid 'att'")
	; And from the other direction: every function that WRITES the preview buffer
	; must decide without asking the index. Pairing the two in one body is the
	; truncation, in whatever form it returns.
	for , Writer in ["_PrefixFeedBackspace", "_PrefixAppendTypedChar", "_ResetPrefixBuffer", "_OnPrefixChar"] {
		WBody := _DriverFuncBody(Writer)
		Assert(WBody != "", Writer . "() must exist — it is one of the preview buffer's writers")
		Assert(InStr(WBody, "_PrefixIndex.Has") == 0,
			Writer . "() writes _PrefixBuffer, so it must not consult the trigger index: "
			. "deciding the buffer's contents from index membership is exactly the "
			. "truncation that discarded the left context and hid the 'att' suggestion")
	}
}

Test("meta watcher: backspace shrinks the preview buffer", _PBT_Case.Bind(_PBT_BackspaceIsNotAResetKey))
Test("meta watcher: backspace decrements by exactly one", _PBT_Case.Bind(_PBT_BackspaceDecrementsByOne))
Test("meta watcher: backspace recovers the word the engine still holds",
	_PBT_Case.Bind(_PBT_BackspaceRecoversTheWordTheEngineStillHolds))
Test("meta watcher: VK_BACK is not a reset key", _PBT_Case.Bind(_PBT_ResetListExcludesBackspace))
Test("meta watcher: a declined match takes the no-match path", _PBT_Case.Bind(_PBT_DeclinedMatchTakesTheNoMatchPath))
Test("meta watcher: one path grows the preview buffer", _PBT_Case.Bind(_PBT_OneAppendPath))
Test("meta watcher: the append path grows and resets correctly", _PBT_Case.Bind(_PBT_AppendGrowsAndBoundaryResets))
Test("meta watcher: the expansion sync derives from the engine buffer", _PBT_Case.Bind(_PBT_ExpansionSyncDerivesFromEngineBuffer))
Test("meta watcher: a consumed delimiter keeps a cascade visible (consumed-delimiter-cascade-preview)",
	_PBT_Case.Bind(_PBT_ConsumedDelimiterKeepsCascadeVisible))
Test("meta watcher: no parallel expansion arithmetic remains", _PBT_Case.Bind(_PBT_NoParallelExpansionArithmetic))

; F-14  PrefixWatcherSuppress never touched HSE_Suppressed, though four comments
; in hotstring_dispatch.ahk state it holds BOTH counters. HSE_Suppressed
; therefore sat permanently at 0 and three guards built on it were inert.
; It cost nothing on the OnChar path (which feeds IsPhysical := true and
; bypasses the check), but left a removed safety net reading as present
; for any caller dispatching from OUTSIDE the InputHook.
; F-14 RESOLUTION, corrected by the suite. The audit offered two options:
; make the delegation real, or delete the dead guards and the comments claiming
; it. Attempting the first turned test_hse_physical_input_provenance red — that
; test asserts the delegation is ABSENT, because the two counters are separate
; ON PURPOSE: the engine window filters the engine's own SendInput output, and
; physical input declares itself with IsPhysical=true instead (F46). Delegating
; would drop a physical character typed inside a nearby output transaction.
;
; So the correct resolution was the second option, and what remains to pin is
; that the separation is DOCUMENTED where a reader will meet it, rather than
; contradicted. The behavioural half is already pinned by the provenance test;
; this asserts the explanation sits next to the code.
_A0720B4_SuppressSeparationIsDocumented() {
	Body := _DriverFuncBody("PrefixWatcherSuppress")
	Assert(Body != "", "PrefixWatcherSuppress must exist in hotstrings/engine/matcher/inputhook.ahk")
	Assert(InStr(Body, "HSE_Suppress(YesNo)") = 0,
		"PrefixWatcherSuppress must NOT delegate to HSE_Suppress — the render guard and the engine suppression window are deliberately separate, and delegating drops physical input typed near an output transaction (F46)")
}
Test("hotstrings: the render guard stays separate from engine suppression (F-14)",
	_A0720B4_SuppressSeparationIsDocumented)

; F-02  _PREFIX_WORD_BOUNDARIES was a top-level global built by concatenating
; HSE_WORD_TERMINATORS at its own include position — a SNAPSHOT of the
; compile-time constant. core/lifecycle/engine/boot.ahk then REPLACED HSE_WORD_TERMINATORS
; with the catalogue-derived set and never recomputed the preview set. The
; two diverged: the tooltip anchored on a set containing the apostrophe
; while the matcher did not, so typing l'ame previewed âme and then simply
; did not expand. No error, no log — the preview and the engine were
; answering from different data. Fixed by DERIVING the preview set through
; HotstringsRefreshPrefixBoundaries() instead of snapshotting it.
_A0720HS_PrefixBoundariesAreDerived() {
	; STRONGER than the original assertion, which required a refresh FUNCTION to
	; recompute a cached preview global after every write to HSE_WORD_TERMINATORS.
	; That contract depended on every writer remembering to call it, and a second
	; divergence shipped anyway because the refresh derived from a WIDER expression
	; than the matcher gated on. No writer-managed refresh remains: the preview and
	; the matcher both call _HSE_WordBoundarySet() with live inputs, which makes the
	; original bug unrepresentable rather than merely guarded.

	Src := _DriverSourceNoComments()
	Assert(RegExMatch(Src, "globals+_PREFIX_WORD_BOUNDARIES") == 0,
		"the preview boundary set must not be a cached global again — both cached forms shipped a divergence (a compile-time snapshot, then a refreshed copy built from a different expression), each rendering suggestions the engine refused to fire")

	PreviewFn := _DriverFuncBody("_PrefixWordBoundaries")
	Assert(PreviewFn != "", "_PrefixWordBoundaries() must exist as the preview accessor")
	Assert(InStr(PreviewFn, "_HSE_WordBoundarySet()") > 0,
		"the preview accessor must delegate to the matcher derivation rather than compute its own")

	; And the values must actually agree at runtime, not merely share a call.
	Assert(_PrefixWordBoundaries() == _HSE_WordBoundarySet(),
		"the preview and the matcher must answer the word-boundary question identically")
}
Test("hotstrings: the preview boundary set is derived, never snapshotted (F-02)",
	_A0720HS_PrefixBoundariesAreDerived)
