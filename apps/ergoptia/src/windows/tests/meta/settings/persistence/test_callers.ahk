; tests/meta/settings/persistence/test_callers.ahk

; ==============================================================================
; MODULE: AHK-15 Persistence Caller Class Guard
; DESCRIPTION:
; Enumerates every direct production TOML/feature/gesture writer call instead
; of pinning the sites named by the audit. A new sibling automatically joins
; the scan and must consume the boolean result. What each writer then does
; (source kept, refusal, publication order) is checked by running it, in unit/.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================================
; ==========================================
; ======= 1/ Whole-class result scan =======
; ==========================================
; ==========================================

_CPC_LineConsumesResult(Lines, Index) {
	Line := Lines[Index]
	if RegExMatch(Line,
		"i)^\s*(?:try\s+return\b|return\b|if\b|else\s+if\b)")
		return true
	if !RegExMatch(Line,
		"i)^\s*(?:try\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*:=", &Assignment) {
		; Only the adjacent, assigned native dispatch pair is a continuation.
		; The existing scan below must still find consumption of that same result.
		if Index <= 1 || !RegExMatch(Line,
			'^\s*:\s*TOML_BatchWrite\(Path,\s*Updates,\s*\[\],\s*NativeAdmission\)\s*$')
			return false
		if !RegExMatch(Lines[Index - 1],
			'^\s*([A-Za-z_][A-Za-z0-9_]*)\s*:=\s*IsConfiguration\s*\?\s*TOML_ConfigBatchWrite\(Path,\s*Updates,\s*\[\],\s*NativeAdmission\)\s*$', &Assignment)
			return false
	}
	; Assignment is consumption only when the status is actually tested. Merely
	; renaming a discarded result must not satisfy this class guard.
	loop Min(20, Lines.Length - Index) {
		Candidate := Lines[Index + A_Index]
		if _CPC_IsFunctionDeclaration(Lines, Index + A_Index)
			break
		if RegExMatch(Candidate,
			"i)^\s*(?:(?:if|else\s+if)\b[^\r\n]*\b|(?:try\s+)?return\b[^\r\n]*\b)"
			. Assignment[1] . "\b")
			return true
	}
	return false
}

; Source declarations may wrap their parameter list over several lines. Treat
; only an unindented identifier as a declaration start, then require the close
; parenthesis and opening brace within a bounded signature. An indented call
; cannot disappear from the writer census merely because a later line has `){`.
_CPC_IsFunctionDeclaration(Lines, Index) {
	if !RegExMatch(Lines[Index], "^[A-Za-z_][A-Za-z0-9_]*\s*\(")
		return false
	loop Min(20, Lines.Length - Index + 1) {
		Candidate := Lines[Index + A_Index - 1]
		if RegExMatch(Candidate, "\)\s*\{\s*$")
			return true
		if InStr(Candidate, "{")
			return false
	}
	return false
}

_CPC_ResultConsumptionRecognizesTestedReturns() {
	Assert(_CPC_LineConsumesResult([
		"Committed := ConfigCommitBuilt(Path, Context, BuildFn)",
		"return (Committed is Integer) && Committed == 1"], 1),
		"a parenthesized strict status return consumes the writer result")
	AssertFalse(_CPC_LineConsumesResult([
		"Committed := ConfigCommitBuilt(Path, Context, BuildFn)",
		"return true"], 1), "an assigned but ignored status must fail")
	AssertFalse(_CPC_LineConsumesResult([
		"Committed := ConfigCommitBuilt(Path, Context, BuildFn)",
		"NextWriter() {", "return Committed"], 1),
		"a later function cannot consume this writer's result")
}
Test("AHK-15-persistence: result scan distinguishes tested and discarded status",
	_CPC_ResultConsumptionRecognizesTestedReturns)

; Include semantic public and exact-source private gateways in the same class.
_CPC_IsQualifiedTomlCaller(Line) {
	return RegExMatch(Line,
		"\b(?:TOML_(?:Write|BatchWrite|ConfigBatchWrite)|_TOML_BatchWriteImpl|ConfigCommit(?:Updates|Built))\(")
}

_CPC_EveryDirectTomlWriterConsumesItsBoolean() {
	Src := _DriverSourceNoComments()
	Assert(Src != "", "driver source must be readable for the AHK-15 TOML caller scan")
	Calls := 0
	Lines := StrSplit(Src, "`n", "`r")
	for Index, Line in Lines {
		if !_CPC_IsQualifiedTomlCaller(Line)
			continue
		if _CPC_IsFunctionDeclaration(Lines, Index)
			continue
		Calls += 1
		Assert(_CPC_LineConsumesResult(Lines, Index),
			"direct TOML writer result is discarded: '" . Trim(Line) . "'. TOML failures return false rather than throwing, so every production caller must test, assign or return that boolean")
	}
	; The audited complete inventory is 40: 32 public and 8 internal lines.
	; Two narrow captured-source writers now share the semantic public
	; gateway; the complete scan still consumes every native result.
	; Build-mode results are qualified maps; write-mode results are native ACKs.
	; The independent private-call guard and full-snapshot source audit below
	; retain the exact source/presence and strict Integer-1 receipt boundaries.
	; The admitted recovery owner expands one former ternary line into two
	; guarded/default pairs. All four lines retain the same strict Written
	; acknowledgment; tests/unit/settings/engine/persistence/ runs their answers.
	; This is three additional counted lines, not three new writer owners.
	; No production caller disappears when this source-bound gateway moves.
	; 41: the CapsWord auto-off setter (CapsWordAutoOffStore) commits through
	; ConfigCommitUpdates and returns false when that commit refuses.
	; 42: the profile opening-image publisher retains its original content,
	; presence and current-owner callback.
	; 43-44: the built-in delimiter commit (HotstringsTerminatorBuiltinCommit)
	; and the legacy delimiter migration (HotstringsTerminatorMigrateStrings)
	; commit through ConfigCommitUpdates and return false when it refuses.
	; 45: the chord writers (SetKeyCombinationChord,
	; KeyCombinationChordToggleSymmetric, KeyCombinationChordCommitDelay) share
	; one commit (_KeyCombinationChordsCommit), which returns false and publishes
	; nothing on a refusal, driven for real by test_key_combination_chord_engine.ahk.
	; The two lines this sharing removed were 46-47 (menu-live-apply-2026-12-04).
	; 48: _ProxyOverride_Store returns the commit's answer to the menu row, which says so.
	; 49: the lone tap window writer (_TH_CommitLoneTapMaxMs) returns false and
	; skips its reload on a refusal, driven for real by test_tap_hold_lone_tap.ahk.
	; 50: the chord bulk copy (KeyCombinationCopyTapsToChords) returns false and
	; skips its reload on a refusal, driven for real by
	; test_key_combination_chord_engine.ahk.
	; 51: the one-shot Shift timeout writer (_TH_CommitOneShotTimeoutMs) returns
	; false and skips its reload on a refusal, driven for real by
	; test_tap_hold_one_shot_timeout.ahk.
	; 52-53: the proxy override's boot-source seal (_ProxyOverride_Store with a
	; boot source) returns ConfigCommitBuilt's answer, and its native writer
	; (_ProxyOverride_WriteBootSource) returns TOML_ConfigBatchWrite's receipt
	; behind the same lease and source-ownership predicate.
	; The two lines 54-55, the hotstring section-order transaction and its
	; exact-source publisher, left with that menu (drop-section-order).
	; 56: the windows' reading choice (ReadingPrefs_Set) returns false and
	; neither publishes nor repaints on a refusal, driven for real by
	; test_reading_preferences.ahk.
	; 57: the script chords scope (ScriptShortcutsApplyScope) commits through
	; ConfigCommitBuilt instead of the reloading scope transaction and returns
	; false, publishing nothing, on a refusal; driven for real by
	; test_script_control_submenu.ahk.
	; 58: the live scope commit
	; (ConfigScopeCommitLive) returns a refused receipt and publishes nothing when
	; ConfigCommitBuilt refuses; driven for real by test_key_combinations.ahk.
	; 59: the AI-off variant's switch (AiOffVariant_CommitAndReload) returns
	; false and neither clears the variant nor reloads when the commit refuses;
	; driven for real by the startup smoke's ai-and-agent-off fixture.
	; 60: the Quit question's switch (QuitConfirmation_SetEnabled) returns false
	; and neither publishes nor redraws the menu on a refusal; driven for real by
	; test_quit_confirmation.ahk.
	; 61: the shortcut sequence editor (_SequenceEditorWrite) returns false and
	; reloads nothing when the commit refuses, driven for real by
	; test_sequences_editor.ahk.
	; 62: the two numbers of the statistics (KL_Presence_Store: the pause and the
	; daily goal) return false and publish nothing when the commit refuses, driven
	; for real by test_presence.ahk.
	AssertEqual(58, Calls,
		"the production TOML writer/transaction-gateway inventory changed; audit every added or removed caller before updating the expected census")
}
Test("AHK-15-persistence: every TOML writer and transaction gateway consumes its boolean",
	_CPC_EveryDirectTomlWriterConsumesItsBoolean)

_CPC_InternalTomlPublishersConsumeResult() {
	Src := _DriverSourceNoComments()
	Assert(Src != "", "internal publisher inventory requires actual readable production source")
	Lines := StrSplit(Src, "`n", "`r")
	Calls := 0
	for Index, Line in Lines {
		if !RegExMatch(Line, "\b_TOML_BatchWriteImpl\(") || _CPC_IsFunctionDeclaration(Lines, Index)
			continue
		Calls += 1
		Assert(_CPC_LineConsumesResult(Lines, Index),
			"an internal TOML builder or publisher cannot discard its qualified result: " . Trim(Line))
	}
	; The two canonical TOML gateways retain their result; the Info Bar writer
	; adds one exact-source publication beneath its existing borrowed lease.
	; Privacy adds one more publisher, exercised by the retained-source race regression.
	; The configuration-specific build/write gateways and source-bound explicit
	; cleanup add three consumers.
	; Scoped build admission adds one qualified-map consumer.
	; Info Bar and privacy now delegate their retained source to the public
	; semantic gateway instead of their two former private calls.
	AssertEqual(8, Calls, "audit every internal publisher before changing its complete inventory")
}
Test("AHK-15-persistence: every internal publisher retains its exact source and result owner",
	_CPC_InternalTomlPublishersConsumeResult)

_CPC_EveryFeatureWriterConsumesItsResult() {
	Src := _DriverSourceNoComments()
	Calls := 0
	Lines := StrSplit(Src, "`n", "`r")
	for Index, Line in Lines {
		if !RegExMatch(Line, "\bWriteFeature(?:Batch)?V2\(")
			continue
		if _CPC_IsFunctionDeclaration(Lines, Index)
			continue
		Calls += 1
		Assert(_CPC_LineConsumesResult(Lines, Index),
			"feature writer result is discarded: '" . Trim(Line) . "'. Its TOML commit can return false, so reload/publication must be gated by the returned status")
	}
	Assert(Calls >= 5,
		"the class scan must reach all production feature writer calls (found only " . Calls . ")")
}
Test("AHK-15-persistence: every feature writer gates its side effect",
	_CPC_EveryFeatureWriterConsumesItsResult)

_CPC_EveryGestureWriterConsumesItsResult() {
	Src := _DriverSourceNoComments()
	Calls := 0
	Lines := StrSplit(Src, "`n", "`r")
	for Index, Line in Lines {
		if !RegExMatch(Line,
			"\bGesture(?:SaveAssignment|SaveAllAssignments|SetActionParameter|AssignConfiguredAction)\(")
			continue
		if _CPC_IsFunctionDeclaration(Lines, Index)
			continue
		Calls += 1
		Assert(_CPC_LineConsumesResult(Lines, Index),
			"gesture persistence result is discarded: '" . Trim(Line) . "'. A false result must prevent reload and in-memory publication")
	}
	Assert(Calls >= 5,
		"the class scan must reach the production gesture writer calls (found only " . Calls . ")")
}
Test("AHK-15-persistence: every gesture writer gates reload/publication",
	_CPC_EveryGestureWriterConsumesItsResult)





; ==========================================
; ==========================================
; ======= 2/ Boot source hand-off =========
; ==========================================
; ==========================================

#Include test_indent_source_witness.ahk

; The boot handoff is structural: an otherwise correct widget reader will still
; fail on outdated source if its caller supplies the physical cache. Masking all
; non-code and excluding brace-owned bodies keeps comments or unused functions
; from supplying a fake producer; renamed cache variables remain equivalent.
_CPC_MetricsBootCacheHandoff(Source, &CacheName := "") {
	Code := _DriverMaskNonCode(&Source)
	Top := "", Depth := 0
	loop parse Code, "`n", "`r" {
		Line := A_LoopField
		if Depth == 0
			Top .= Line . "`n"
		; Depth is only read between lines, so per-line counts are equivalent.
		StrReplace(Line, "{", , , &Opens)
		StrReplace(Line, "}", , , &Closes)
		Depth += Opens - Closes
	}
	if !RegExMatch(Top,
		"m)^[\t ]*(?:global[\t ]+)?([A-Za-z_][A-Za-z0-9_]*)[\t ]*:=[\t ]*CS_Load\([\t ]*\)[\t ]*$", &Producer)
		return false
	CacheName := Producer[1]
	return !!RegExMatch(Top,
		"m)^[\t ]*WPMWidget_LoadConfig\([\t ]*" . CacheName . "[\t ]*\)[\t ]*$")
}

_CPC_MetricsBootUsesAdmittedCache() {
	Source := _DriverSourceConcat()
	Assert(Source != "", "the production driver source must be readable")
	AssertTrue(_CPC_MetricsBootCacheHandoff(Source, &CacheName),
		"the actual boot widget must consume the effective cache returned by metrics admission")
	Raw := RegExReplace(Source, "WPMWidget_LoadConfig\([\t ]*" . CacheName . "[\t ]*\)",
		"WPMWidget_LoadConfig(_IniCache)", &Changed)
	AssertEqual(1, Changed, "the negative control must alter the genuine boot handoff")
	AssertFalse(_CPC_MetricsBootCacheHandoff(Raw),
		"restoring the physical-cache caller must fail even though the readers remain correct")
	Renamed := StrReplace(Source, CacheName, "AdmittedMetricsRenamed")
	AssertTrue(_CPC_MetricsBootCacheHandoff(Renamed), "the guard must preserve a harmless variable rename")
}
Test("metrics boot: widget consumes the admitted metrics cache (metrics-secondary-handoff)",
	_CPC_MetricsBootUsesAdmittedCache)
