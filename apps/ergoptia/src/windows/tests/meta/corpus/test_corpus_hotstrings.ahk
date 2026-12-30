; tests/meta/corpus/test_corpus_hotstrings.ahk

; ==============================================================================
; MODULE: Hotstring Corpus Consumer (AHK)
; DESCRIPTION:
; Loads the shared cross-driver corpus from
; common/tests/corpus/hotstrings/matcher.cases.json and validates each vector
; against the AHK hotstring engine  --  ensuring matching, backspace-count
; arithmetic, and case-sensitivity invariants are consistent with the corpus.
;
; COVERAGE:
; 1. Corpus integrity  --  every vector has required fields (id, trigger, expected).
; 2. Backspace-count arithmetic  --  expected backspace_count equals
;    trigger_length (+ 1 when terminator_consumed = true).
; 3. Registry matching  --  triggers added via Hotstring() are found in the
;    engine registry; non-matching buffers are rejected.
;
; NOTE:
; The full expansion pipeline (emit dispatch, LLM bridge) is exercised by
; test_hotstrings_full.ahk. This file focuses on pure matching and arithmetic

; invariants shared with the Hammerspoon driver.
; ==============================================================================

#Requires AutoHotkey v2.0




; ============================================
; ============================================
; ======= 1/ Corpus file loading =============
; ============================================
; ============================================

_CorpusHS_Root() {
	; Resolve the corpus path relative to the main script's directory (tests/).
	; A_ScriptDir is always the dir of run_all.ahk, i.e. windows/tests/.
	; Two levels up from tests/ reaches ergopti_plus/ where common/ lives.
	return A_ScriptDir . "\..\..\common\tests\corpus\hotstrings\matcher.cases.json"
}

; THROWS when the corpus is missing or malformed. It used to return "", and
; every consumer below opened with `if Corpus = "" { return }` — so moving or
; breaking the corpus produced ONE red (the readability test) and EIGHT silent
; greens. A cross-driver contract that can be deleted without the suite noticing
; is not a contract.
_CorpusHS_Load() {
	Path := _CorpusHS_Root()
	if not FileExist(Path)
		throw Error("hotstring corpus not found at '" . Path . "' — the shared vectors are a cross-driver contract; a missing corpus must fail this suite, never skip it")
	return FileRead(Path, "UTF-8")
}

_CorpusHS_Parse() {
	Corpus := JsonParse(_CorpusHS_Load())
	if (Corpus = "")
		throw Error("hotstring corpus at '" . _CorpusHS_Root() . "' did not parse into an object — a malformed corpus must fail this suite, never skip it")
	return Corpus
}




; ============================================
; ============================================
; ======= 2/ Corpus integrity tests ==========
; ============================================
; ============================================

_CorpusHS_FileIsReadableAndParseable() {
	; Readability and parseability are now enforced by the loader itself, which
	; throws with the resolved path — asserting them again here would only
	; restate what already cannot be false.
	Corpus := _CorpusHS_Parse()
	AssertTrue(Corpus.Has("vectors"), "corpus must have a vectors key")
	AssertTrue(Corpus["vectors"].Length > 0, "corpus must contain at least one vector")
}
Test("hotstring corpus  --  corpus file is readable and parseable", _CorpusHS_FileIsReadableAndParseable)

_CorpusHS_EveryVectorHasRequiredFields() {
	Corpus := _CorpusHS_Parse()
	for Vec in Corpus["vectors"] {
		AssertTrue(Vec.Has("id") and Vec["id"] != "",
			"vector missing id")
		AssertTrue(Vec.Has("trigger") and Vec["trigger"] != "",
			"vector '" . (Vec.Has("id") ? Vec["id"] : "?") . "' missing trigger")
		AssertTrue(Vec.Has("expected"),
			"vector '" . (Vec.Has("id") ? Vec["id"] : "?") . "' missing expected")
	}
}
Test("hotstring corpus  --  every vector has required fields: id, trigger, expected", _CorpusHS_EveryVectorHasRequiredFields)

; The trigger as it was typed: a shifted sign is two characters, so its capital
; form can be longer than the trigger, and the vector names it.
_CorpusHS_TypedTrigger(Vec) {
	return Vec.Get("typed_trigger", Vec["trigger"])
}

_CorpusHS_BackspaceCountFormula() {
	Corpus := _CorpusHS_Parse()
	for Vec in Corpus["vectors"] {
		Expected := Vec["expected"]
		if not (Expected.Has("matched") and Expected["matched"] = true) {
			continue
		}
		if not Expected.Has("backspace_count") {
			continue
		}
		TrigLen    := _TextCodepointLength(_CorpusHS_TypedTrigger(Vec))
		Consumed   := Vec.Has("terminator_consumed") and Vec["terminator_consumed"] = true
		ExpectedBC := TrigLen + (Consumed ? 1 : 0)
		AssertEqual(ExpectedBC, Expected["backspace_count"],
			"vector '" . Vec["id"] . "' backspace_count mismatch")
	}
}
Test("hotstring corpus  --  backspace_count equals trigger_length [+ 1 if consumed]", _CorpusHS_BackspaceCountFormula)




; ============================================
; ============================================
; ======= 3/ Registry matching tests =========
; ============================================
; ============================================

_CorpusHS_TriggerLengthMatchesBuffer() {
	; Validates that every matched vector has a buffer that ends with the trigger  -- 
	; this is required for a real hotstring match to fire in AHK.
	Corpus := _CorpusHS_Parse()
	for Vec in Corpus["vectors"] {
		Expected := Vec["expected"]
		if not (Expected.Has("matched") and Expected["matched"] = true) {
			continue
		}
		Buf     := Vec.Has("buffer") ? Vec["buffer"] : Vec["trigger"]
		Trigger := _CorpusHS_TypedTrigger(Vec)
		TLen    := StrLen(Trigger)
		BufTail := SubStr(Buf, -TLen)
		; Compare the way the vector says the trigger is matched. A
		; case-SENSITIVE vector must end with the trigger exactly; the default
		; mode folds case, so its buffer legitimately differs — "BTW" matching
		; "btw" is the fold working, not a malformed vector. Asserting the
		; sensitive form for both held only while no vector exercised the fold.
		if (Vec.Has("is_case_sensitive_strict") and Vec["is_case_sensitive_strict"] = true) {
			AssertEqual(Trigger, BufTail,
				"vector '" . Vec["id"] . "': strict vector's buffer must end with the trigger exactly")
		} else {
			; "=" folds A-Z only, so « ÉÊ » would not fold to « éê »; StrLower
			; folds every Unicode letter, as the engine's own case variants do.
			AssertTrue(StrLower(BufTail) == StrLower(Trigger),
				"vector '" . Vec["id"] . "': buffer must end with trigger (case-folded) for matched=true")
		}
	}
}
Test("hotstring corpus  --  matched vectors: buffer ends with trigger", _CorpusHS_TriggerLengthMatchesBuffer)

_CorpusHS_NonMatchedBuffersDontEndWithTrigger() {
	; Validates that unmatched non-word vectors have buffers that do not end
	; with the trigger (word-boundary blocking is tested elsewhere).
	Corpus := _CorpusHS_Parse()
	for Vec in Corpus["vectors"] {
		Expected := Vec["expected"]
		if not (Expected.Has("matched") and Expected["matched"] = false) {
			continue
		}
		; Skip word-boundary vectors  --  their buffer may end with the trigger
		; but the word-boundary rule blocks the expansion.
		if Vec.Has("is_word") and Vec["is_word"] = true {
			continue
		}
		Buf     := Vec.Has("buffer") ? Vec["buffer"] : ""
		Trigger := Vec["trigger"]
		TLen    := StrLen(Trigger)
		; Skip triggers longer than the rolling window  --  second legitimate
		; reason a non-matched buffer ends with its trigger, and the one this
		; enumeration was missing. The buffer holds only the last
		; HSE_MAX_BUFFER_LEN codepoints, so a longer trigger is never present in
		; full no matter what the vector's buffer text says. Read from the engine
		; constant rather than a literal, so raising the cap moves both together.
		if (TLen > HSE_MAX_BUFFER_LEN) {
			continue
		}
		if Buf = "" {
			continue
		}
		; A non-star trigger legitimately fails to match a buffer that DOES end
		; with it: without the "*" flag it waits for a terminator, so "ya" must not
		; fire inside "yaourt". The rule below assumed otherwise, and the
		; assumption held only because every vector in the corpus was a star
		; trigger — all 29 of them, until 2026-08-04. That is the same blind spot
		; that let macOS ship with no gate on the flag at all; the corpus harness
		; had it too, one layer up.
		if (Vec.Has("auto_expand") && !Vec["auto_expand"]) {
			continue
		}
		; A no-op mapping — replacement identical to the trigger — is the other
		; legitimate non-match whose buffer DOES end with its trigger. It must not
		; fire because firing consumes the triggering keystroke to inject the very
		; characters it just erased; macOS shipped without that guard once and the
		; character vanished from the screen.
		if (Vec.Has("replacement") && Vec["replacement"] == Trigger) {
			continue
		}
		BufTail := SubStr(Buf, -TLen)
		; Use !== (case-sensitive) so "btw" and "BTW" are treated as distinct
		AssertTrue(BufTail !== Trigger,
			"vector '" . Vec["id"] . "': non-matched buffer must not end with trigger")
	}
}
Test("hotstring corpus  --  non-matched vectors: buffer does not end with trigger", _CorpusHS_NonMatchedBuffersDontEndWithTrigger)

; These two used to sit at the top of the file as AssertTrue(true, "…") with the
; invariant written only in the message — and above the corpus load, so they
; could not have read a vector even if they had wanted to. They are here now,
; where the corpus exists, and they assert instead of assert nothing.

_CorpusHS_ArithmeticIsIndependentOfSuspendState() {
	; The corpus is a pure data contract: backspace_count is derived from the
	; trigger and the terminator, never from runtime state. If any of that
	; arithmetic ever consulted A_IsSuspended, a hotstring would delete a
	; different number of characters after a pause than before one — the worst
	; possible failure, because it silently eats the user's text.
	for Fn in ["IsTimeActivationExpired", "GenerateUppercaseVariants"] {
		Body := _DriverFuncBody(Fn)
		Assert(InStr(Body, "A_IsSuspended") == 0,
			Fn . "() must not read A_IsSuspended — corpus arithmetic has to hold identically "
			. "whether or not the driver is paused")
	}

	; And the vectors themselves must be self-consistent: every matched vector's
	; backspace_count equals the trigger length, plus one when the terminator is
	; consumed. Recomputed here rather than trusted.
	Checked := 0
	Corpus := _CorpusHS_Parse()
	for Vec in Corpus["vectors"] {
		Expected := Vec["expected"]
		if not (Expected.Has("matched") and Expected["matched"] = true)
			continue
		if !Expected.Has("backspace_count")
			continue
		Want := _TextCodepointLength(_CorpusHS_TypedTrigger(Vec))
		if (Vec.Has("terminator_consumed") and Vec["terminator_consumed"] = true)
			Want += 1
		AssertEqual(Want, Expected["backspace_count"],
			"vector '" . Vec["id"] . "': backspace_count must be trigger length"
			. " (+1 when the terminator is consumed)")
		Checked += 1
	}
	Assert(Checked > 0, "no matched vector carried a backspace_count — the corpus shape changed")
}
Test("hotstring corpus  --  backspace arithmetic holds, and reads no suspend state",
	_CorpusHS_ArithmeticIsIndependentOfSuspendState)

_CorpusHS_EveryVectorResolvesADelay() {
	; Every corpus trigger belongs to a category, and every category must resolve
	; a delay through the section > file > global cascade. A vector whose category
	; resolved to an empty delay would expand with no activation window at all.
	Checked := 0
	Corpus := _CorpusHS_Parse()
	for Vec in Corpus["vectors"] {
		R := HotstringsResolve("rolls", Vec["id"])
		Assert(R.Delay != "", "vector '" . Vec["id"] . "': resolution must yield a delay, never an empty one")
		Assert(R.Delay >= 0, "vector '" . Vec["id"] . "': a negative activation delay is not a window")
		Checked += 1
	}
	Assert(Checked > 0, "the corpus produced no vectors — the shared contract file is empty or unreadable")
}
Test("hotstring corpus  --  every vector's category resolves a usable delay",
	_CorpusHS_EveryVectorResolvesADelay)

_CorpusHS_Utf8BackspaceCountUsesCodepoints() {
	; For UTF-8 triggers the corpus records backspace_count as the codepoint count,
	; not the byte count. AHK v2 StrLen() counts UTF-16 code units, two for a
	; character outside the BMP: this test pins the codepoint count the driver's
	; injection plan reads (_TextCodepointLength).
	Corpus := _CorpusHS_Parse()
	Astral := 0
	for Vec in Corpus["vectors"] {
		Expected := Vec["expected"]
		if not (Expected.Has("matched") and Expected["matched"] = true) {
			continue
		}
		if not Expected.Has("backspace_count") {
			continue
		}
		Trigger    := _CorpusHS_TypedTrigger(Vec)
		Consumed   := Vec.Has("terminator_consumed") and Vec["terminator_consumed"] = true
		TrigLen    := _TextCodepointLength(Trigger)
		if (TrigLen != StrLen(Trigger))
			Astral += 1
		ExpectedBC := TrigLen + (Consumed ? 1 : 0)
		AssertEqual(ExpectedBC, Expected["backspace_count"],
			"vector '" . Vec["id"] . "': the codepoint count must equal the corpus value")
	}
	AssertTrue(Astral > 0, "a trigger outside the BMP must keep StrLen and the codepoint count apart")
}
Test("hotstring corpus  --  UTF-8 triggers: the codepoint count matches backspace_count", _CorpusHS_Utf8BackspaceCountUsesCodepoints)

_CorpusHS_CaseSensitiveVectorsHaveCorrectMatchFlag() {
	; Validates that strict vectors correctly reflect whether the buffer casing
	; matches the trigger casing.
	;
	; WHAT THIS USED TO ASSERT, AND WHY IT WAS TOO STRONG.
	; It required `matched == (buffer tail equals trigger, case-sensitively)` in
	; BOTH directions. The forward direction is sound: a tail that differs in case
	; can never fire a strict trigger. The reverse is not — casing being satisfied
	; is one condition among several, and a vector can match on casing and still be
	; refused by the word boundary or the no-op guard. The check held only because
	; no strict vector had ever been blocked for a non-casing reason, and the first
	; one that was made a correct vector look like a corpus error.
	;
	; So the reverse direction now demands an EXPLANATION rather than a match: a
	; strict vector whose casing is satisfied but which expects no match must carry
	; the rule that refuses it. That is stricter than deleting the direction and
	; catches the thing the original check was really guarding — a `matched: false`
	; written by mistake.
	Corpus := _CorpusHS_Parse()
	Checked := 0
	for Vec in Corpus["vectors"] {
		; STRICT is the flag that makes the comparison exact. is_case_sensitive on its
		; own selects literal registration and still folds, so gating this check on it
		; asserted an exact match for a vector that legitimately matches "Adn"
		; against "adn".
		if not (Vec.Has("is_case_sensitive_strict") and Vec["is_case_sensitive_strict"] = true) {
			continue
		}
		Expected := Vec["expected"]
		Buf     := Vec.Has("buffer") ? Vec["buffer"] : ""
		Trigger := Vec["trigger"]
		TLen    := StrLen(Trigger)
		BufTail := SubStr(Buf, -TLen)
		; Exact (case-sensitive) match — use == for case-sensitive comparison
		CasingSatisfied := (BufTail == Trigger)
		ExpMatch        := Expected.Has("matched") and Expected["matched"] = true
		Checked++

		if (not CasingSatisfied) {
			AssertEqual(false, ExpMatch,
				"vector '" . Vec["id"] . "': the buffer tail does not equal the trigger "
				. "case-sensitively, so a strict trigger cannot fire whatever else is true")
			continue
		}

		if (ExpMatch) {
			continue
		}

		IsWord := Vec.Has("is_word") and Vec["is_word"] = true
		IsNoop := Vec.Has("replacement") and Vec["replacement"] == Trigger
		AssertTrue(IsWord or IsNoop,
			"vector '" . Vec["id"] . "': casing is satisfied and it still expects no match, "
			. "but it declares neither is_word nor a no-op replacement. Nothing else in the "
			. "matcher can refuse it, so the expectation is unexplained")
	}
	; Floor: a filter that selects nothing passes for free.
	AssertTrue(Checked >= 4,
		"only " . Checked . " strict vector(s) were inspected — the is_case_sensitive_strict "
		. "filter is no longer selecting anything and this check means nothing")
}
Test("hotstring corpus  --  case-sensitive vectors: exact match flag is consistent", _CorpusHS_CaseSensitiveVectorsHaveCorrectMatchFlag)





; ================================================
; ================================================
; ======= 4/ Collision priority resolution =======
; ================================================
; ================================================

; Drives the shared collision corpus through the REAL engine: each mapping is
; registered under its own source group (so cross-source same-trigger specs
; compete instead of one shadowing the other), then the buffer is fed one char at
; a time. The winner is whatever the final keystroke resolves — the dispatch point
; in production. star + in-word ("*?") fires immediately on the last char and
; bypasses the word-boundary gate, isolating the collision tie-break (length >
; priority > first-registered). Must agree with the Hammerspoon registry on every
; vector — the cross-driver collision contract.

_CorpusHS_CollisionVectorsArePresent() {
	Corpus := _CorpusHS_Parse()
	AssertTrue(Corpus.Has("collision_vectors"), "corpus must expose a collision_vectors array")
	AssertTrue(Corpus["collision_vectors"].Length > 0, "collision_vectors must be non-empty")
}
Test("hotstring corpus  --  collision_vectors array is present and non-empty", _CorpusHS_CollisionVectorsArePresent)

_CorpusHS_EveryCollisionVectorResolvesToExpectedWinner() {
	global HSE_PRIORITY_COMMON
	Corpus := _CorpusHS_Parse()
	AssertTrue(Corpus.Has("collision_vectors"),
		"corpus must expose collision_vectors — skipping the replay when the key is absent is how the whole tie-break contract stopped being exercised without a single red")
	for Vec in Corpus["collision_vectors"] {
		Id := Vec.Has("id") ? Vec["id"] : "?"
		HSE_TestReset()
		for Mapping in Vec["mappings"] {
			; Flags are derived from the mapping, not hardcoded. This read "*?" for
			; every mapping, and "?" means NO word boundary — so a collision
			; vector's is_word was silently discarded here and every mapping was
			; registered unbounded. The first vector to use is_word as a
			; discriminator resolved to the wrong winner on Windows alone, which
			; looked like an engine divergence and was this line.
			IsWordM := Mapping.Has("is_word") and Mapping["is_word"] = true
			Flags := "*" . (IsWordM ? "" : "?")
				. ((Mapping.Has("is_case_sensitive") and Mapping["is_case_sensitive"] = true) ? "C" : "")
			Grp   := Mapping.Has("group")       ? Mapping["group"]       : "g"
			Prio  := Mapping.Has("priority")    ? Mapping["priority"]    : HSE_PRIORITY_COMMON
			Repl  := Mapping.Has("replacement") ? Mapping["replacement"] : ""
			HSE_Register(Flags, Mapping["trigger"], () => 0,
				Map("group", Grp, "Priority", Prio, "Repl", Repl))
		}
		HSE_FeedReset(true)
		InputBuffer := Vec["buffer"]
		Match  := ""
		loop StrLen(InputBuffer) {
			Match := HSE_FeedChar(SubStr(InputBuffer, A_Index, 1))
		}
		Expected := Vec["expected"]
		if (Expected.Has("matched") and Expected["matched"] = true) {
			AssertTrue(Match != "", "collision vector '" . Id . "': expected a match")
			AssertEqual(Expected["winner"], Match.Repl,
				"collision vector '" . Id . "': wrong winner")
		} else {
			AssertEqual("", Match, "collision vector '" . Id . "': expected no match")
		}
	}
}
Test("hotstring corpus  --  every collision vector resolves to the expected winner", _CorpusHS_EveryCollisionVectorResolvesToExpectedWinner)





; =====================================================
; =====================================================
; ======= 5/ Engine replay — all single vectors ========
; =====================================================
; =====================================================

; Replays every single vector from the vectors array through the REAL AHK engine
; (HSE_Register + HSE_FeedChar). This is the behavioral counterpart to the
; structural checks in sections 2-3: it verifies that the engine actually matches
; or rejects each vector at runtime, not just that the arithmetic is correct.
; The Linux shared-engine equivalent (test_corpus_hotstring_engine.lua) replays
; the same vectors through require('hotstring_engine').
;
; For each vector:
; 1. Register the trigger as a star-trigger with the appropriate flags (*/?/C).
; 2. Feed each character of the buffer one at a time.
; 3. Assert the final keystroke produces a match (or not) per expected.matched.
; 4. For matched vectors: assert the erase of the driver's own injection plan
;    (+1 if terminator_consumed) equals expected.backspace_count.
; 5. The word delimiters are the shipped ones, as in a new installation, whatever
;    set an earlier test or the engine's starting constant left.

_CorpusHS_EveryVectorReplayedThroughEngine() {
	global HSE_WORD_TERMINATORS, HSE_CONSUMED_DELIMITERS
	SavedWords := HSE_WORD_TERMINATORS
	SavedConsumed := HSE_CONSUMED_DELIMITERS
	HSE_WORD_TERMINATORS := HSE_TerminatorDefaultWordDelimiters()
	HSE_CONSUMED_DELIMITERS := HSE_TerminatorDefaultConsumedDelimiters()
	try _CorpusHS_ReplayEveryVector()
	finally {
		HSE_WORD_TERMINATORS := SavedWords
		HSE_CONSUMED_DELIMITERS := SavedConsumed
		HSE_TestReset()
	}
}

_CorpusHS_ReplayEveryVector() {
	Corpus := _CorpusHS_Parse()
	Failures := 0
	Total    := 0
	for Vec in Corpus["vectors"] {
		Total += 1
		Id := Vec.Has("id") ? Vec["id"] : "?"
		HSE_TestReset()

		; Build the flags EXACTLY as the TOML loader does, then hand them to the
		; single source of truth for the flag -> registrar mapping. This used to map
		; is_case_sensitive straight onto the "C" flag and register one bare spec,
		; which is a THIRD model of case handling: the real loader routes
		; is_case_sensitive to CreateHotstring (literal, no family) and only
		; is_case_sensitive_strict to "C". The harness therefore validated its own
		; reading rather than the driver's, and agreed with the Lua drivers'
		; misreading of the same flag.
		IsWord   := Vec.Has("is_word")  ? Vec["is_word"]  : true
		IsAuto   := Vec.Has("auto_expand") and Vec["auto_expand"] = true
		IsCS     := Vec.Has("is_case_sensitive") and Vec["is_case_sensitive"] = true
		IsStrict := Vec.Has("is_case_sensitive_strict") and Vec["is_case_sensitive_strict"] = true
		Repl     := Vec.Has("replacement") ? Vec["replacement"] : ""
		Flags    := ""
		if IsAuto
			Flags .= "*"
		if not IsWord
			Flags .= "?"
		if IsStrict
			Flags .= "C"

		HSE_RegisterFromTomlFlags(IsCS, Flags, Vec["trigger"], Repl, Map("Category", "corpus"))
		HSE_FeedReset(true)

		; Read the buffer and feed characters one at a time.
		InputBuffer := Vec.Has("buffer") ? Vec["buffer"] : ""
		Match  := ""
		if InputBuffer != "" {
			loop StrLen(InputBuffer) {
				Match := HSE_FeedChar(SubStr(InputBuffer, A_Index, 1))
			}
		}

		Expected := Vec["expected"]
		ExpMatch := Expected.Has("matched") and Expected["matched"] = true

		; A conform spec decides at FIRE time whether the typed casing corresponds to
		; a variant that would have been registered; a mixed casing corresponds to
		; none and the hotstring must not fire. HSE_FindMatchAtEnd still returns the
		; spec — the verdict belongs to HSE_DispatchMatch — so a replay that stops at
		; the match reports a fire that never happens.
		ActualRepl := ""
		if Match != "" {
			ActualRepl := Match.Replacement
			if (Match.HasOwnProp("CaseConform") and Match.CaseConform) {
				DoFire := true
				ActualRepl := _HSE_ConformReplacement(Match.Replacement,
					SubStr(HSE_Buffer, -Match.Length), Match.Trigger,
					(Match.HasOwnProp("ConformOneChar") and Match.ConformOneChar), &DoFire)
				if not DoFire {
					Match      := ""
					ActualRepl := ""
				}
			}
		}

		; 1. Verify matched vs not-matched.
		if ExpMatch {
			if Match = "" {
				Failures += 1
				FileAppend("  FAIL '" . Id . "': expected match, got none`n", "*")
				continue
			}
			; 2. Verify trigger identity. A vector that does not opt into strict
			; matching is registered as a cased FAMILY, so the winning spec's trigger
			; is the lower / Title / UPPER variant that matched, not the spelling in
			; the corpus. "!=" is AutoHotkey's case-insensitive comparison and "!=="
			; the case-sensitive one, which is exactly the distinction wanted here.
			Typed := _CorpusHS_TypedTrigger(Vec)
			TriggerOk := IsStrict ? (Match.Trigger == Typed) : (Match.Trigger = Typed)
			if not TriggerOk {
				Failures += 1
				FileAppend("  FAIL '" . Id . "': trigger mismatch '"
					. Match.Trigger . "' vs '" . Typed . "'`n", "*")
				continue
			}
			; 3. Verify the replacement TEXT the driver would emit — conformance
			; already applied above. Reading Spec.Replacement raw reports "by the way"
			; for a buffer of "BTW", which is precisely what the case vectors exist to
			; catch.
			if Vec.Has("replacement") and Expected.Has("replacement")
				and ActualRepl !== Expected["replacement"] {
				Failures += 1
				FileAppend("  FAIL '" . Id . "': replacement mismatch '"
					. ActualRepl . "' vs expected '" . Expected["replacement"] . "'`n", "*")
				continue
			}
			; 4. Verify backspace count.
			if Expected.Has("backspace_count") {
				Consumed   := Vec.Has("terminator_consumed") and Vec["terminator_consumed"] = true
				; What the dispatch erases, not Match.Length: that one indexes the
				; buffer in UTF-16 units and counts an emoji twice.
				ExpectedBC := _HSE_ExpansionPlan(Match, ActualRepl, "", false, false, "")["erase"]
					+ (Consumed ? 1 : 0)
				if ExpectedBC != Expected["backspace_count"] {
					Failures += 1
					FileAppend("  FAIL '" . Id . "': backspace_count " . ExpectedBC
						. " != expected " . Expected["backspace_count"] . "`n", "*")
					continue
				}
			}
		} else {
			if Match != "" {
				Failures += 1
				FileAppend("  FAIL '" . Id . "': expected no match, got '"
					. Match.Trigger . "'`n", "*")
				continue
			}
		}
	}

	if Failures > 0 {
		AssertTrue(false, "engine replay: " . Failures . "/" . Total . " vector(s) FAILED")
	} else {
		AssertTrue(Total > 0, "engine replay: no vectors loaded from corpus")
		AssertEqual(0, Failures, "engine replay: all " . Total . " vector(s) passed")
	}
}
Test("hotstring corpus  --  every single vector replayed through HSE_FeedChar matches expected", _CorpusHS_EveryVectorReplayedThroughEngine)
