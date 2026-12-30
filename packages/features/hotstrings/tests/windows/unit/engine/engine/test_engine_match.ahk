; tests/unit/hotstrings/engine/engine/test_engine_match.ahk

; ==============================================================================
; MODULE: Hotstring Engine Match Logic
; DESCRIPTION:
; Star, end-char and word triggers fire on the right character with the
; right replacement, through the by-trigger and prefix indexes.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/core/timers_due.ahk





TestHSE_MatchStarTriggerOnLastChar() {
    HSE_TestReset()
    HSE_Register("*", "ct", () => 0)
    HSE_FeedChar("c")
    Match := HSE_FeedChar("t")
    AssertTrue(Match != "", "star trigger fires on its last char")
    AssertEqual("ct", Match.Trigger)
}
Test("HSE star trigger fires on the last char of its body",
    TestHSE_MatchStarTriggerOnLastChar)

; Regression for the magic-key latency optimization: HSE_FindMatchAtEnd resolves
; star triggers through the by-trigger index (O(buffer-suffix) lookups) instead of
; scanning the whole last-char bucket — the magic-key bucket alone held ~2100
; triggers and the linear scan cost ~21 ms on every magic-key press. These guard
; the index's two failure modes: not being populated, and drifting out of sync
; with the live registry when a group is toggled.
TestHSE_StarByTriggerIndexPopulated() {
    HSE_TestReset()
    HSE_Register("*", "abc", () => 0)
    AssertTrue(HSE_StarByTriggerCI.Has("abc"),
        "registering a CI star trigger must populate the by-trigger index — without it "
        . "HSE_FindMatchAtEnd would fall back to scanning the whole last-char bucket")
}
Test("HSE star by-trigger index is populated on registration",
    TestHSE_StarByTriggerIndexPopulated)

TestHSE_StarTriggerIndexSurvivesGroupToggle() {
    HSE_TestReset()
    HSE_Register("*", "qz", () => 0, Map("group", "grp_idx_test"))

    ; Enabled: the by-trigger index resolves it.
    HSE_FeedReset(true)
    HSE_FeedChar("q")
    Match := HSE_FeedChar("z")
    AssertTrue(Match != "" and Match.Trigger == "qz",
        "star trigger must match via the by-trigger index while its group is enabled")

    ; Disabled: HSE_DisableGroup rebuilds the index from the spliced star set,
    ; so the trigger must no longer resolve (the index-desync regression guard).
    HSE_DisableGroup("grp_idx_test")
    HSE_FeedReset(true)
    HSE_FeedChar("q")
    Match := HSE_FeedChar("z")
    AssertEqual("", Match,
        "disabling the group must drop the trigger from the by-trigger index")

    ; Re-enabled: HSE_EnableGroup re-inserts into the index incrementally.
    HSE_EnableGroup("grp_idx_test")
    HSE_FeedReset(true)
    HSE_FeedChar("q")
    Match := HSE_FeedChar("z")
    AssertTrue(Match != "" and Match.Trigger == "qz",
        "re-enabling the group must restore the trigger to the by-trigger index")
}
Test("HSE star by-trigger index stays in sync through group disable/enable",
    TestHSE_StarTriggerIndexSurvivesGroupToggle)

; Priority tie-break: equal-length collisions resolve by higher Priority instead
; of registration order, so a user can make a hotstring win regardless of where
; it loads. InWord ("*?") triggers are used so the word-boundary gate never
; interferes — these isolate the precedence logic itself.
TestHSE_PriorityBreaksEqualLengthTie() {
    HSE_TestReset()
    HSE_Register("*?", "zz", () => 0, Map("group", "low",  "Priority", 10))
    HSE_Register("*?", "zz", () => 0, Map("group", "high", "Priority", 90))
    HSE_FeedReset(true)
    HSE_FeedChar("z")
    Match := HSE_FeedChar("z")
    AssertTrue(Match != "", "a star trigger must fire")
    AssertEqual("high", Match.Group,
        "the higher-priority spec must win the equal-length collision, not the first-registered one")
}
Test("HSE higher priority wins an equal-length star collision",
    TestHSE_PriorityBreaksEqualLengthTie)

TestHSE_PriorityOrderIndependent() {
    HSE_TestReset()
    ; High-priority registered FIRST this time — outcome must be unchanged.
    HSE_Register("*?", "yy", () => 0, Map("group", "high", "Priority", 90))
    HSE_Register("*?", "yy", () => 0, Map("group", "low",  "Priority", 10))
    HSE_FeedReset(true)
    HSE_FeedChar("y")
    Match := HSE_FeedChar("y")
    AssertEqual("high", Match.Group,
        "priority precedence must not depend on registration order")
}
Test("HSE priority precedence is registration-order independent",
    TestHSE_PriorityOrderIndependent)

TestHSE_EqualPriorityFallsBackToSeq() {
    HSE_TestReset()
    ; No explicit priority (both default 50) → first-registered wins (Seq),
    ; preserving the historical behavior when no priorities are set.
    HSE_Register("*?", "ww", () => 0, Map("group", "first"))
    HSE_Register("*?", "ww", () => 0, Map("group", "second"))
    HSE_FeedReset(true)
    HSE_FeedChar("w")
    Match := HSE_FeedChar("w")
    AssertEqual("first", Match.Group,
        "equal priority must fall back to first-registered (Seq), the pre-priority default")
}
Test("HSE equal priority falls back to first-registered (Seq)",
    TestHSE_EqualPriorityFallsBackToSeq)

TestHSE_RegistrationOwnsSequenceAfterClear() {
    global HSE_SeqCounter
    HSE_TestReset()
    try {
        EarlierMeta := _MakeHotstringMeta("earlier construction", "seq", true, false, 0, false, "", "", HSE_PRIORITY_COMMON, false, false)
        LaterMeta := _MakeHotstringMeta("later construction", "seq", true, false, 0, false, "", "", HSE_PRIORITY_COMMON, false, false)
        AssertEqual(0, HSE_SeqCounter, "constructing metadata must not reserve a registry identity")
        HSE_Register("*?", "discarded", () => 0, EarlierMeta)
        HSE_RegistryClear()
        First := HSE_Register("*?", "seq", () => 0, LaterMeta)
        Second := HSE_Register("*?", "seq", () => 0, EarlierMeta)
        AssertEqual(1, First.Seq, "the first registration after clear starts at one, regardless of construction history")
        AssertEqual(2, Second.Seq, "reverse metadata construction order cannot reverse insertion precedence")
        AssertEqual(2, HSE_SeqCounter, "only live registry allocations own the sequence")
        AssertTrue(_HSE_Beats(First, Second), "the first real registration wins an equal-priority collision")
        AssertFalse(_HSE_Beats(Second, First), "an older metadata object cannot outrank an earlier registration")
    } finally HSE_TestReset()
}
Test("HSE registration owns insertion sequence after metadata construction and registry clear (hotstring-sequence-owner)",
    TestHSE_RegistrationOwnsSequenceAfterClear)

TestHSE_MetadataCannotReplaceRegistrationSequence() {
    global HSE_SeqCounter
    HSE_TestReset()
    try {
        MapMeta := Map("group", "sequence.map", "Seq", 999, "FutureField", "map transport")
        ObjectMeta := { group: "sequence.object", SEQ: -1, FutureField: "object transport" }
        LowercaseMeta := Map("group", "sequence.lowercase", "seq", 77, "FutureField", "lowercase transport")
        for Index, Meta in [MapMeta, ObjectMeta, LowercaseMeta] {
            Spec := HSE_Register("*?", "seq", () => 0, Meta)
            AssertEqual(Index, Spec.Seq, "Map and object metadata, including case variants, cannot assign registry identity")
            ExpectedField := Index == 1 ? "map transport" : Index == 2 ? "object transport" : "lowercase transport"
            AssertEqual(ExpectedField, Spec.FutureField, "unrelated metadata must retain its existing transport contract")
        }
        AssertEqual(3, HSE_SeqCounter)
        AssertEqual(999, MapMeta["Seq"], "the owner must not mutate caller metadata")
        AssertEqual(-1, ObjectMeta.SEQ)
        AssertEqual(77, LowercaseMeta["seq"])
    } finally HSE_TestReset()
}
Test("HSE metadata preserves arbitrary fields while the registry owns sequence identity (hotstring-sequence-owner)",
    TestHSE_MetadataCannotReplaceRegistrationSequence)

TestHSE_MixedFactoriesKeepSequenceAndGroupIsolation() {
    global _HotstringRegistrar, HSE_SeqCounter, HSE_RegistryByGroup, HSE_RegistryByLastChar, HSE_StarSpecs
    SavedRegistrar := _HotstringRegistrar
    HSE_TestReset()
    try {
        _HotstringRegistrar := 0
        RawFirst := HSE_Register("*?", "seqmix", () => 0, Map("group", "sequence.first", "Priority", 10))
        CreateHotstring("*?", "seqmix", "builder", Map("Category", "sequence", "Section", "builder", "Priority", 10))
        CreateRawCallbackHotstring("*?", "seqmix", () => 0,
            Map("Category", "sequence", "Section", "callback", "Priority", 10))
        RawLast := HSE_Register("*?", "seqmix", () => 0, Map("group", "sequence.last", "Priority", 10))
        Built := HSE_RegistryByGroup["sequence.builder"][1]
        Callback := HSE_RegistryByGroup["sequence.callback"][1]
        for Index, Spec in [RawFirst, Built, Callback, RawLast]
            AssertEqual(Index, Spec.Seq, "bare, builder and raw-callback paths share exactly one insertion order")
        AssertEqual(4, HSE_SeqCounter)
        AssertEqual(4, HSE_RegistryByLastChar["x"].Length)
        AssertEqual(4, HSE_StarSpecs.Length)
        HSE_FeedReset(true)
        for Char in StrSplit("seqmix")
            Match := HSE_FeedChar(Char)
        AssertEqual("sequence.first", Match.Group, "the first registration keeps equal-priority precedence")
        HSE_DisableGroup("sequence.builder")
        AssertEqual(3, HSE_RegistryByLastChar["x"].Length, "disabling the builder removes only its own spec")
        AssertEqual(3, HSE_StarSpecs.Length, "star identities cannot collide across registration paths")
        Seen := Map()
        for Spec in HSE_RegistryByLastChar["x"]
            Seen[Spec.Group] := true
        AssertEqual(3, Seen.Count)
        AssertTrue(Seen.Has("sequence.first") && Seen.Has("sequence.callback") && Seen.Has("sequence.last"),
            "every foreign group survives the builder disable")
        HSE_DisableGroup("sequence.first")
        HSE_DisableGroup("sequence.last")
        AssertEqual(1, HSE_RegistryByLastChar["x"].Length)
        AssertEqual("sequence.callback", HSE_RegistryByLastChar["x"][1].Group)
        HSE_EnableGroup("sequence.builder")
        HSE_EnableGroup("sequence.builder")
        AssertEqual(2, HSE_RegistryByLastChar["x"].Length, "repeated enable is idempotent across factory paths")
        AssertEqual(2, HSE_StarSpecs.Length)
        HSE_FeedReset(true)
        for Char in StrSplit("seqmix")
            Match := HSE_FeedChar(Char)
        AssertEqual("sequence.builder", Match.Group, "the earlier builder wins after its isolated group is restored")
    } finally {
        HSE_TestReset()
        _HotstringRegistrar := SavedRegistrar
    }
}
Test("HSE mixed registration factories preserve order and isolate idempotent group toggles (hotstring-sequence-owner)",
    TestHSE_MixedFactoriesKeepSequenceAndGroupIsolation)

TestHSE_GroupTogglesRejectMetadataIdentityCollisions() {
    global HSE_RegistryByLastChar, HSE_StarSpecs
    HSE_TestReset()
    try {
        Keep := HSE_Register("*?", "alias", () => 0, Map("group", "sequence.keep", "Seq", 42))
        Toggle := HSE_Register("*?", "alias", () => 0, Map("group", "sequence.toggle", "Seq", 42))
        HSE_DisableGroup("sequence.toggle")
        AssertEqual(1, HSE_RegistryByLastChar["s"].Length, "a repeated caller identity cannot remove another group's live spec")
        AssertEqual("sequence.keep", HSE_RegistryByLastChar["s"][1].Group)
        AssertEqual(1, HSE_StarSpecs.Length)
        HSE_EnableGroup("sequence.toggle")
        HSE_EnableGroup("sequence.toggle")
        AssertEqual(2, HSE_RegistryByLastChar["s"].Length, "a repeated caller identity cannot suppress the restored spec")
        AssertEqual(2, HSE_StarSpecs.Length, "repeated enable does not duplicate either owned identity")
        AssertEqual(1, Keep.Seq)
        AssertEqual(2, Toggle.Seq)
        HSE_FeedReset(true)
        for Char in StrSplit("alias")
            Match := HSE_FeedChar(Char)
        AssertEqual("sequence.keep", Match.Group, "the earlier foreign spec retains precedence after a toggle")
    } finally HSE_TestReset()
}
Test("HSE group toggles preserve foreign specs despite repeated caller sequence metadata (hotstring-sequence-owner)",
    TestHSE_GroupTogglesRejectMetadataIdentityCollisions)

TestHSE_LongerBeatsHigherPriority() {
    HSE_TestReset()
    ; Length is primary (maintainer decision 2026-12-24): a longer trigger wins
    ; against a shorter one of higher priority.
    HSE_Register("*?", "x",  () => 0, Map("group", "short", "Priority", 99))
    HSE_Register("*?", "vx", () => 0, Map("group", "long",  "Priority", 1))
    HSE_FeedReset(true)
    HSE_FeedChar("v")
    Match := HSE_FeedChar("x")
    AssertEqual("long", Match.Group,
        "length must be primary — a longer trigger beats a shorter one of higher priority")
}
Test("HSE a longer trigger wins over a shorter one of higher priority",
    TestHSE_LongerBeatsHigherPriority)

TestHSE_EqualPriorityLongerWins() {
    HSE_TestReset()
    HSE_Register("*?", "x",  () => 0, Map("group", "short", "Priority", 30))
    HSE_Register("*?", "vx", () => 0, Map("group", "long",  "Priority", 30))
    HSE_FeedReset(true)
    HSE_FeedChar("v")
    Match := HSE_FeedChar("x")
    AssertEqual("long", Match.Group, "at equal priority the longer trigger wins")
}
Test("HSE at equal priority the longer trigger wins",
    TestHSE_EqualPriorityLongerWins)

; Source-default priorities and the CreateHotstring -> HSE pass-
; through. The ranking personal > package > common is the user-facing contract —
; personal hotstrings win an equal-length collision against a package, which wins
; against a bundled common trigger, with no manual tuning.
TestHSE_SourcePriorityDefaults() {
    global HSE_PRIORITY_COMMON, HSE_PRIORITY_PACKAGE, HSE_PRIORITY_PERSONAL
    AssertEqual(10, HSE_PRIORITY_COMMON,   "common source default must be 10")
    AssertEqual(30, HSE_PRIORITY_PACKAGE,  "package source default must be 30")
    AssertEqual(50, HSE_PRIORITY_PERSONAL, "personal source default must be 50")
    AssertTrue(HSE_PRIORITY_PERSONAL > HSE_PRIORITY_PACKAGE
        and HSE_PRIORITY_PACKAGE > HSE_PRIORITY_COMMON,
        "source ranking must be personal > package > common")
}
Test("HSE source priority defaults rank personal > package > common",
    TestHSE_SourcePriorityDefaults)

TestHSE_CreateHotstringForwardsPriority() {
    HSE_TestReset()
    CreateHotstring("*?", "qp", "out", Map("Priority", 77))
    HSE_FeedReset(true)
    HSE_FeedChar("q")
    Match := HSE_FeedChar("p")
    AssertTrue(Match != "", "trigger must fire")
    AssertEqual(77, Match.Priority,
        "CreateHotstring must forward options['Priority'] into the HSE spec")
}
Test("HSE CreateHotstring forwards an explicit priority into the spec",
    TestHSE_CreateHotstringForwardsPriority)

; A tester's personal entry won its collision at priority 100 yet could not type
; its capitalized output: the cased family lowercased the replacement before
; registering, so "ppt" typed "powerpoint" and "Ppt" typed "Powerpoint". Only the
; typed casing may change the output: lower keeps the replacement as written,
; Title capitalizes its first letter, UPPER upper-cases all of it.
_HSE_FeedWordThenSpace(Word) {
    HSE_FeedReset(true)
    loop parse Word
        HSE_FeedChar(A_LoopField)
    return HSE_FeedChar(" ")
}
TestHSE_CasedFamilyKeepsReplacementCapitals() {
    global HSE_PRIORITY_COMMON
    HSE_TestReset()
    CreateCaseSensitiveHotstrings("", "ppt", "ppt", Map("Priority", HSE_PRIORITY_COMMON))
    CreateCaseSensitiveHotstrings("", "ppt", "PowerPoint", Map("Priority", 100))
    for Vector in [["ppt", "PowerPoint"], ["Ppt", "PowerPoint"], ["PPT", "POWERPOINT"]] {
        Match := _HSE_FeedWordThenSpace(Vector[1])
        AssertTrue(Match != "", "the priority 100 entry fires on '" . Vector[1] . "'")
        AssertEqual(100, Match.Priority, "the priority 100 entry wins on '" . Vector[1] . "'")
        AssertTrue(Match.Replacement == Vector[2],
            "'" . Vector[1] . "' types '" . Vector[2] . "', got '" . Match.Replacement . "'")
    }
}
Test("HSE cased family keeps the replacement's own capitals at any priority",
    TestHSE_CasedFamilyKeepsReplacementCapitals)

; HSE-003 (maintainer decision, 2026-11-12): a no-break or narrow no-break space
; typed inside a trigger counts as a space, as on macOS and Linux; a trigger
; starting with a space is a word-boundary guard and gets no variant.
TestHSE_NbspInsideTriggerFires() {
    HSE_TestReset()
    CreateCaseSensitiveHotstrings("", "la notre", "la nôtre")
    for Space in [" ", Chr(0xA0), Chr(0x202F)] {
        Match := _HSE_FeedWordThenSpace("la" . Space . "notre")
        AssertTrue(Match != "", "la + U+" . Format("{:04X}", Ord(Space)) . " + notre fires")
        AssertTrue(Match != "" && Match.Replacement == "la nôtre",
            "the space variant types the entry's own output")
    }
}
Test("HSE no-break space inside a trigger counts as a space (hse-003-nbsp-trigger)",
    TestHSE_NbspInsideTriggerFires)

TestHSE_NbspVariantsSkipLeadingSpace() {
    global HSE_StarByTriggerCI
    HSE_TestReset()
    CreateCaseSensitiveHotstrings("*", " qz k", "x")
    AssertTrue(HSE_StarByTriggerCI.Has(" qz k"), "the trigger itself registers")
    AssertFalse(HSE_StarByTriggerCI.Has(Chr(0xA0) . "qz" . Chr(0xA0) . "k"),
        "a trigger starting with a space gets no no-break variant")
    AssertFalse(HSE_StarByTriggerCI.Has(" qz" . Chr(0x202F) . "k"),
        "nor a narrow no-break variant of its inner space")
    CreateCaseSensitiveHotstrings("*", "qz k", "x")
    AssertTrue(HSE_StarByTriggerCI.Has("qz" . Chr(0xA0) . "k")
        && HSE_StarByTriggerCI.Has("qz" . Chr(0x202F) . "k"),
        "an inner space registers both no-break variants")
}
Test("HSE no-break variants skip a trigger starting with a space (hse-003-nbsp-trigger)",
    TestHSE_NbspVariantsSkipLeadingSpace)

TestHSE_NbspLiteralFamilyFires() {
    HSE_TestReset()
    HSE_RegisterFromTomlFlags(true, "", "la notre", "la nôtre", Map())
    Match := _HSE_FeedWordThenSpace("la" . Chr(0x202F) . "notre")
    AssertTrue(Match != "" && Match.Replacement == "la nôtre",
        "a literal (case-sensitive) entry fires with a narrow no-break space inside")
}
Test("HSE literal entry also takes the no-break variants (hse-003-nbsp-trigger)",
    TestHSE_NbspLiteralFamilyFires)

; The literal registration (the editor's « Case sensitive » box) emits the output
; exactly as written whatever casing was typed: that is the setting for an output
; that must never change case, at the priority that wins the collision.
TestHSE_LiteralEntryEmitsVerbatimAtPriority() {
    global HSE_PRIORITY_COMMON
    HSE_TestReset()
    CreateCaseSensitiveHotstrings("", "ppt", "ppt", Map("Priority", HSE_PRIORITY_COMMON))
    HSE_RegisterFromTomlFlags(true, "", "ppt", "PowerPoint", Map("Priority", 100))
    for Typed in ["ppt", "Ppt", "PPT"] {
        Match := _HSE_FeedWordThenSpace(Typed)
        AssertTrue(Match != "" && Match.Priority == 100, "the literal priority 100 entry wins on '" . Typed . "'")
        AssertTrue(Match.Replacement == "PowerPoint", "'" . Typed . "' types the literal output")
    }
}
Test("HSE literal entry emits its output verbatim at the winning priority",
    TestHSE_LiteralEntryEmitsVerbatimAtPriority)

; The preview indexes the same variants the engine registers, with the same
; casing, or the tooltip promises "powerpoint" while "PowerPoint" is typed.
TestHSE_PreviewVariantsKeepReplacementCapitals() {
    Index := Map(), Triggers := Map()
    _AddTriggerVariants("ppt", "PowerPoint", "personal", "s", false, false, "", Index, Triggers, 100)
    AssertTrue(Index["ppt"][1].Output == "PowerPoint", "lower-case preview keeps the capitals")
    AssertTrue(Index["Ppt"][1].Output == "PowerPoint", "Title preview keeps the inner capitals")
    AssertTrue(Index["PPT"][1].Output == "POWERPOINT", "UPPER preview upper-cases the output")
}
Test("HSE preview variants keep the replacement's own capitals",
    TestHSE_PreviewVariantsKeepReplacementCapitals)

; Regression (2026-06-12): the hand loader (hotstrings/hotstrings.ahk) calls the
; factories with NO options at all — e.g. CreateCaseSensitiveHotstrings("*", abbr, repl).
; The priority resolve must guard IsSet(options) at the CALL SITE; an earlier
; version passed the unset ``options`` variable straight into the resolve helper, which
; threw UnsetError ("This parameter has not been assigned a value", options) at boot and
; crashed RegisterAllHotstrings. Reaching the assertions proves neither factory threw.
TestHSE_FactoriesNoOptionsNoCrash() {
    global HSE_PRIORITY_COMMON
    HSE_TestReset()
    CreateHotstring("*?", "qza", "out1")                 ; no options — must not throw
    CreateCaseSensitiveHotstrings("*?", "qzb", "out2")   ; no options — the crash site
    HSE_FeedReset(true)
    HSE_FeedChar("q")
    HSE_FeedChar("z")
    M := HSE_FeedChar("a")
    AssertTrue(M != "", "a no-options CreateHotstring trigger must still register and fire")
    AssertEqual(HSE_PRIORITY_COMMON, M.Priority,
        "a no-options (no category) registration lands at the common source default")
}
Test("HSE factories register with no options (no UnsetError) and default to common priority",
    TestHSE_FactoriesNoOptionsNoCrash)

; Generated loaders pass Category/Section but NO Priority. The factory must
; fold in the section/file/source override cascade via HotstringsResolve so a user's
; per-section priority override reaches the ~3000 bundled hotstrings (previously they
; always landed at the common tier 10, ignoring the override).
TestHSE_NoExplicitPriorityResolvesOverrideCascade() {
	global _HotstringsOverrides, _HotstringsOverridesPath, HSE_PRIORITY_COMMON
	SavedOverrides := _HotstringsOverrides
	SavedPath := _HotstringsOverridesPath
	Path := A_Temp . "\hotstrings_engine_priority_overrides.toml"
	try FileDelete(Path)
	_HotstringsOverrides := _ParseOverrides(Path)
	_HotstringsOverridesPath := Path
	HotstringsResolveBumpGen()
	try {
		; No override → the common source default (synthetic non-personal/ext category).
		HSE_TestReset()
		CreateHotstring("*?", "qzc", "o", Map("Category", "phase3cat", "Section", "names"))
		HSE_FeedReset(true)
		HSE_FeedChar("q")
		HSE_FeedChar("z")
		M := HSE_FeedChar("c")
		AssertTrue(M != "", "trigger must fire")
		AssertEqual(HSE_PRIORITY_COMMON, M.Priority,
			"no override → a no-explicit-priority registration lands at the common source default")

		; A section-level override must reach the no-explicit-priority (generated-style) path.
		HotstringsSetOverride("phase3cat", "names", "priority", 42)
		HSE_TestReset()
		CreateHotstring("*?", "qzd", "o", Map("Category", "phase3cat", "Section", "names"))
		HSE_FeedReset(true)
		HSE_FeedChar("q")
		HSE_FeedChar("z")
		M2 := HSE_FeedChar("d")
		AssertTrue(M2 != "", "trigger must fire")
		AssertEqual(42, M2.Priority,
			"a per-section priority override reaches a no-explicit-priority (generated-style) registration")
	} finally {
		_HotstringsOverrides := SavedOverrides
		_HotstringsOverridesPath := SavedPath
		HotstringsResolveBumpGen()
		try FileDelete(Path)
	}
}
Test("HSE no-explicit-priority registration honors the section override cascade",
    TestHSE_NoExplicitPriorityResolvesOverrideCascade)

TestHSE_NonStarTriggerNeedsEndChar() {
    HSE_TestReset()
    HSE_Register("", "btw", () => 0)
    HSE_FeedChar("b")
    HSE_FeedChar("t")
    Match := HSE_FeedChar("w")
    AssertEqual("", Match,
        "non-star trigger does not fire on the last char alone")
    Match := HSE_FeedChar(" ")
    AssertTrue(Match != "",
        "non-star trigger fires when an end char follows the body")
    AssertEqual("btw", Match.Trigger)
}
Test("HSE non-star trigger requires an end char to fire",
    TestHSE_NonStarTriggerNeedsEndChar)

TestHSE_WordBoundaryRespectedAtBufferStart() {
    HSE_TestReset()
    HSE_Register("*", "ui", () => 0)
    Match := HSE_FeedChar("u")
    AssertEqual("", Match, "single char does not yet match the trigger body")
    Match := HSE_FeedChar("i")
    AssertTrue(Match != "",
        "trigger fires at start of buffer when boundary flag is true")
    AssertEqual("ui", Match.Trigger)
}
Test("HSE word-boundary check passes when buffer starts on a known boundary",
    TestHSE_WordBoundaryRespectedAtBufferStart)

TestHSE_WordBoundaryFailsAfterBackspaceFromEmpty() {
    HSE_TestReset()
    HSE_Register("*", "ui", () => 0)
    HSE_FeedBackspace() ; flips boundary flag false
    HSE_FeedChar("u")
    Match := HSE_FeedChar("i")
    AssertEqual("", Match,
        "trigger does not fire after backspace from empty buffer (oui+BS+UI case)")
}
Test("HSE word-boundary check fails after backspace through empty buffer",
    TestHSE_WordBoundaryFailsAfterBackspaceFromEmpty)

TestHSE_WordBoundaryPassesAfterArrowReset() {
    HSE_TestReset()
    HSE_Register("*", "ui", () => 0)
    HSE_FeedReset(true) ; arrow / mouse click — next run starts fresh
    HSE_FeedChar("u")
    Match := HSE_FeedChar("i")
    AssertTrue(Match != "",
        "navigation reset sets word boundary — trigger fires immediately after")
    AssertEqual("ui", Match.Trigger,
        "navigation reset sets word boundary — trigger fires immediately after")
}
Test("HSE word-boundary passes after navigation reset",
    TestHSE_WordBoundaryPassesAfterArrowReset)

TestHSE_WordBoundaryFailsAfterCtrlX() {
    HSE_TestReset()
    HSE_Register("*", "ui", () => 0)
    HSE_FeedReset(false) ; Ctrl+X / Ctrl+V / Ctrl+Z — unknown buffer content
    HSE_FeedChar("u")
    Match := HSE_FeedChar("i")
    AssertEqual("", Match,
        "cut/paste/undo reset clears the boundary flag — trigger stays silent")
}
Test("HSE word-boundary check fails after cut/paste/undo reset",
    TestHSE_WordBoundaryFailsAfterCtrlX)

TestHSE_WordBoundaryHonouredMidBuffer() {
    HSE_TestReset()
    HSE_Register("*", "ui", () => 0)
    HSE_FeedChar("a") ; non-terminator before "ui" → mid-word
    HSE_FeedChar("u")
    Match := HSE_FeedChar("i")
    AssertEqual("", Match,
        "trigger does not fire mid-word when InWord flag is false")
}
Test("HSE word-boundary check fails mid-buffer when previous char is a letter",
    TestHSE_WordBoundaryHonouredMidBuffer)

TestHSE_InWordTriggerFiresAnywhere() {
    HSE_TestReset()
    HSE_Register("*?", "ui", () => 0)
    HSE_FeedChar("a")
    HSE_FeedChar("u")
    Match := HSE_FeedChar("i")
    AssertTrue(Match != "",
        "InWord trigger ignores the boundary check and fires mid-word")
}
Test("HSE InWord trigger ignores the word-boundary check",
    TestHSE_InWordTriggerFiresAnywhere)

; The rule macOS and Linux share: a word-only trigger is refused only after a
; word character. Windows refused it after every character outside its boundary
; set, so "(teh" never corrected and a personal "(" never fired after "=".
TestHSE_WordStartsAfterAnyNonWordChar() {
    for Before in ["(", "=", "-", "[", "/", "<", "*", "+", "#", ")"] {
        HSE_TestReset()
        HSE_Register("*", "ui", () => 0)
        HSE_FeedChar(Before)
        HSE_FeedChar("u")
        Match := HSE_FeedChar("i")
        AssertTrue(Match != "", "a word-only trigger fires right after '" . Before . "'")
        HSE_TestReset()
        HSE_Register("*", "(", () => 0)
        HSE_FeedChar(Before)
        Match := HSE_FeedChar("(")
        AssertTrue(Match != "", "a word-only '(' fires right after '" . Before . "'")
    }
    for Before in ["a", "Z", "7", "_", "@", Chr(0xE9)] {
        HSE_TestReset()
        HSE_Register("*", "(", () => 0)
        HSE_FeedChar(Before)
        AssertEqual("", HSE_FeedChar("("), "a word character still holds the word: '" . Before . "('")
    }
}
Test("HSE word start: any non-word character opens a word, as on macOS and Linux (hse-word-start-shared-rule)",
    TestHSE_WordStartsAfterAnyNonWordChar)

TestHSE_ApostropheActsAsWordBoundaryStraight() {
    HSE_TestReset()
    ; Non-star, is_word=true trigger "ia" — only fires when a terminator is
    ; typed after AND the char preceding "i" is itself a word boundary.
    HSE_Register("", "ia", () => 0)
    ; Type "l'ia " with the ASCII apostrophe (Chr 0x27).
    HSE_FeedChar("l")
    HSE_FeedChar(Chr(0x27))
    HSE_FeedChar("i")
    HSE_FeedChar("a")
    Match := HSE_FeedChar(" ")   ; terminator fires the end-char path
    AssertTrue(Match != "",
        "trigger fires after l'ia + space — ' is treated as a word boundary")
    AssertEqual("ia", Match.Trigger)
}
Test("HSE ASCII apostrophe acts as word boundary (l'ia + space fires)",
    TestHSE_ApostropheActsAsWordBoundaryStraight)

; The typographic apostrophe opens a word on the three OSes, whatever the delimiters
; (decision-apostrophe-and-foreign-quotes-open-a-word). It ships disabled among them:
; what enabling it adds is that it also ends a word.
TestHSE_TypographicApostropheOpensAWordAndEndsOneOnceEnabled() {
    global HSE_WORD_TERMINATORS
    Saved := HSE_WORD_TERMINATORS
    try {
        for Enabled in [false, true] {
            HSE_WORD_TERMINATORS := HSE_TerminatorDefaultWordDelimiters() . (Enabled ? Chr(0x2019) : "")
            HSE_TestReset()
            HSE_Register("", "ia", () => 0)
            for Char in ["l", Chr(0x2019), "i", "a"]
                HSE_FeedChar(Char)
            Match := HSE_FeedChar(" ")
            AssertTrue(IsObject(Match), "l’ia + space fires, delimiter enabled: " . Enabled)
            AssertEqual("ia", Match.Trigger)

            HSE_TestReset()
            HSE_Register("", "ia", () => 0)
            for Char in ["i", "a"]
                HSE_FeedChar(Char)
            Match := HSE_FeedChar(Chr(0x2019))
            if Enabled {
                AssertTrue(IsObject(Match), "ia + ’ fires once the user enables the delimiter")
                AssertEqual("ia", Match.Trigger)
            } else {
                AssertEqual("", Match, "ia + ’ does not fire on the shipped delimiters")
            }
        }
    } finally {
        HSE_WORD_TERMINATORS := Saved
        HSE_TestReset()
    }
}
Test("HSE typographic apostrophe opens a word, and ends one only once enabled (l’ia + space, ia + ’)",
    TestHSE_TypographicApostropheOpensAWordAndEndsOneOnceEnabled)

TestHSE_CaseInsensitiveMatchesAnyCase() {
    HSE_TestReset()
    HSE_Register("*", "ui", () => 0)
    HSE_FeedChar("U")
    Match := HSE_FeedChar("I")
    AssertTrue(Match != "",
        "case-insensitive trigger matches uppercased input")
}
Test("HSE case-insensitive registration matches any case",
    TestHSE_CaseInsensitiveMatchesAnyCase)

TestHSE_CaseSensitiveRejectsWrongCase() {
    HSE_TestReset()
    HSE_Register("*C", "UI", () => 0)
    HSE_FeedChar("u")
    Match := HSE_FeedChar("i")
    AssertEqual("", Match,
        "case-sensitive trigger rejects lowercased input")
    HSE_FeedReset(true)
    HSE_FeedChar("U")
    Match := HSE_FeedChar("I")
    AssertTrue(Match != "",
        "case-sensitive trigger fires on the literal trigger casing")
}
Test("HSE case-sensitive registration is strict on letter case",
    TestHSE_CaseSensitiveRejectsWrongCase)

TestHSE_LongestMatchWins() {
    HSE_TestReset()
    HSE_Register("*", "re", () => 0)
    HSE_Register("*", "fre", () => 0)
    HSE_FeedChar("f")
    HSE_FeedChar("r")
    Match := HSE_FeedChar("e")
    AssertTrue(Match != "")
    AssertEqual("fre", Match.Trigger,
        "longest matching trigger wins when several share a suffix")
}
Test("HSE longest match wins when multiple triggers share a suffix",
    TestHSE_LongestMatchWins)


; ── nnbsp/nbsp + punctuation + vowel → J triggers ──
; The Ergopti shift layer sends Chr(0x202F) (nnbsp) + ';' or ':' and the ¨+s
; deadkey sends Chr(0x00A0) (nbsp). These prefixes act as a "shifted comma"
; that must expand the following vowel to a capital J form (e.g. nnbsp+;+e →
; "Je"). The triggers are star (*) + in-word (?) + case-sensitive (C). These
; tests prove the engine matches the multi-char prefix as a suffix even though
; ';' and ':' are themselves word terminators — the regression that made the
; feature silently fail on Windows.
TestHSE_NnbspSemicolonVowelFires() {
    HSE_TestReset()
    Trigger := Chr(0x202F) Chr(0x3B) "e"   ; nnbsp + ';' + 'e'
    HSE_Register("*?C", Trigger, () => 0)
    HSE_FeedChar(Chr(0x202F))
    HSE_FeedChar(Chr(0x3B))
    Match := HSE_FeedChar("e")
    AssertTrue(Match != "",
        "nnbsp+';'+'e' fires the star trigger despite ';' being a terminator")
    AssertEqual(Trigger, Match.Trigger)
}
Test("HSE nnbsp + semicolon + vowel fires the J trigger",
    TestHSE_NnbspSemicolonVowelFires)

TestHSE_NnbspColonVowelFires() {
    HSE_TestReset()
    Trigger := Chr(0x202F) ":" "e"         ; nnbsp + ':' + 'e'
    HSE_Register("*?C", Trigger, () => 0)
    HSE_FeedChar(Chr(0x202F))
    HSE_FeedChar(":")
    Match := HSE_FeedChar("e")
    AssertTrue(Match != "",
        "nnbsp+':'+'e' fires the star trigger despite ':' being a terminator")
    AssertEqual(Trigger, Match.Trigger)
}
Test("HSE nnbsp + colon + vowel fires the J trigger",
    TestHSE_NnbspColonVowelFires)

TestHSE_NbspSemicolonVowelFires() {
    HSE_TestReset()
    Trigger := Chr(0x00A0) Chr(0x3B) "e"   ; nbsp + ';' + 'e'
    HSE_Register("*?C", Trigger, () => 0)
    HSE_FeedChar(Chr(0x00A0))
    HSE_FeedChar(Chr(0x3B))
    Match := HSE_FeedChar("e")
    AssertTrue(Match != "",
        "nbsp (U+00A0) variant fires too — the deadkey ¨+s path")
    AssertEqual(Trigger, Match.Trigger)
}
Test("HSE nbsp + semicolon + vowel fires the J trigger",
    TestHSE_NbspSemicolonVowelFires)

TestHSE_NnbspPrefixFiresAfterLeadingWord() {
    HSE_TestReset()
    Trigger := Chr(0x202F) Chr(0x3B) "e"
    HSE_Register("*?C", Trigger, () => 0)
    ; Mimic the real buffer: a finished word, a space, then the prefix+vowel.
    ; InWord (?) makes the match robust to anything left of the prefix.
    for Char in StrSplit("Bonjour ") {
        HSE_FeedChar(Char)
    }
    HSE_FeedChar(Chr(0x202F))
    HSE_FeedChar(Chr(0x3B))
    Match := HSE_FeedChar("e")
    AssertTrue(Match != "",
        "suffix match fires regardless of preceding word context (InWord trigger)")
    AssertEqual(Trigger, Match.Trigger)
}
Test("HSE nnbsp J trigger fires as a suffix after a leading word",
    TestHSE_NnbspPrefixFiresAfterLeadingWord)

TestHSE_NnbspUppercaseVowelNeedsOwnTrigger() {
    HSE_TestReset()
    ; The lowercase trigger is case-sensitive (C) and must NOT match an
    ; uppercase vowel — proving the explicit uppercase registrations are
    ; required (the bug where ':E' produced nothing).
    LowerTrigger := Chr(0x202F) Chr(0x3B) "e"
    HSE_Register("*?C", LowerTrigger, () => 0)
    HSE_FeedChar(Chr(0x202F))
    HSE_FeedChar(Chr(0x3B))
    Match := HSE_FeedChar("E")
    AssertEqual("", Match,
        "case-sensitive lowercase trigger does NOT fire on an uppercase vowel")
    ; Now register the uppercase variant and confirm it fires.
    UpperTrigger := Chr(0x202F) Chr(0x3B) "E"
    HSE_Register("*?C", UpperTrigger, () => 0)
    HSE_FeedReset(true)
    HSE_FeedChar(Chr(0x202F))
    HSE_FeedChar(Chr(0x3B))
    Match := HSE_FeedChar("E")
    AssertTrue(Match != "",
        "explicit uppercase trigger fires on the uppercase vowel")
    AssertEqual(UpperTrigger, Match.Trigger)
}
Test("HSE uppercase vowel requires its own case-sensitive J trigger",
    TestHSE_NnbspUppercaseVowelNeedsOwnTrigger)

TestHSE_BareSemicolonVowelFiresInWord() {
    HSE_TestReset()
    ; The bare ";" (comma-layer key) J trigger is registered "*?C" — in-word —
    ; so the capital J is guaranteed in EVERY context, never word-boundary-gated.
    ; This locks in the deliberate design: "test;e" must still expand to "testJe".
    Trigger := Chr(0x3B) "e"   ; ";" + "e"
    HSE_Register("*?C", Trigger, () => 0)
    for Char in StrSplit("test") {
        HSE_FeedChar(Char)
    }
    HSE_FeedChar(Chr(0x3B))
    Match := HSE_FeedChar("e")
    AssertTrue(Match != "",
        "bare ';'+vowel fires unconditionally (in-word), even straight after a letter")
    AssertEqual(Trigger, Match.Trigger)
}
Test("HSE bare semicolon + vowel fires unconditionally (in-word, not gated)",
    TestHSE_BareSemicolonVowelFiresInWord)


; ── ",d → ds" SFB-reduction hotstring: shifted-comma case variants ──
; The base trigger ",d" (auto_expand=true, is_word=false, is_case_sensitive=false)
; expands to "ds". On the Ergopti Shift layer the comma key emits NNBSP + ";" and
; the period key emits NBSP + ":", so the "uppercase" comma is a no-break-space-
; prefixed punctuation — NEVER a plain ASCII space. Matching is deliberately
; lenient: "DS" must come out regardless of WHICH no-break space precedes the
; punctuation. These tests pin two regressions from when _BuildUppercasedSymbols
; used a plain space: (1) the nbsp/nnbsp-prefixed forms never matched (so caps
; never produced "DS"), and (2) a bare "<space>:D" emoji DID match and got
; swallowed into "DS".
TestHSE_CommaShiftCaseVariantsFire() {
    NNBSP := Chr(0x202F)
    NBSP  := Chr(0xA0)
    Colon := ":"
    Semi  := Chr(0x3B)

    ; "DS" must come out for every no-break-space + punctuation combination —
    ; the layout pairs NBSP with ":" and NNBSP with ";", but the deadkey path
    ; and matching leniency make all four prefixes valid "shifted commas".
    Combos := [[NNBSP, Colon], [NBSP, Colon], [NNBSP, Semi], [NBSP, Semi]]
    for _, Combo in Combos {
        HSE_TestReset()
        ; Register exactly the production ",d → ds" entry (flags: * auto, ? in-word).
        CreateCaseSensitiveHotstrings("*?", ",d", "ds")
        HSE_FeedChar(Combo[1])
        HSE_FeedChar(Combo[2])
        Match := HSE_FeedChar("D")
        AssertTrue(Match != "",
            "shifted-comma variant must fire for a no-break-space + punctuation prefix")
        AssertEqual("DS", Match.Replacement,
            "uppercase D yields uppercase replacement DS regardless of nbsp/nnbsp type")
    }

    ; Lowercase vowel after the shifted comma yields titlecase "Ds".
    HSE_TestReset()
    CreateCaseSensitiveHotstrings("*?", ",d", "ds")
    HSE_FeedChar(NNBSP)
    HSE_FeedChar(Semi)
    Match2 := HSE_FeedChar("d")
    AssertTrue(Match2 != "", "nnbsp + semicolon + d must fire the shifted-comma variant")
    AssertEqual("Ds", Match2.Replacement, "lowercase d yields titlecase replacement Ds")
}
Test("HSE comma-shift case variants fire on any nbsp/nnbsp + punctuation",
    TestHSE_CommaShiftCaseVariantsFire)

TestHSE_PlainSpaceColonDDoesNotFire() {
    HSE_TestReset()
    CreateCaseSensitiveHotstrings("*?", ",d", "ds")
    ; A plain ASCII space + ":" + "D" is the ":D" emoji typed after a normal word —
    ; it MUST NOT match the comma hotstring. Anchoring the shifted comma on
    ; nbsp/nnbsp (not a plain space) is exactly what keeps the emoji alive.
    HSE_FeedChar(" ")
    HSE_FeedChar(":")
    Match := HSE_FeedChar("D")
    AssertEqual("", Match,
        "<space> + : + D must NOT fire -- the ':D' emoji stays literal")
}
Test("HSE plain-space colon-D does not fire the comma hotstring (':D' emoji preserved)",
    TestHSE_PlainSpaceColonDDoesNotFire)

; The apostrophe key shifts to a no-break space and « ? »: its uppercase form is
; either no-break space followed by the question mark, and that sign, which an
; uppercase trigger needs, is part of both.
TestHSE_ApostropheShiftCaseVariantsFire() {
    for _, Space in [Chr(0x202F), Chr(0xA0)] {
        HSE_TestReset()
        CreateCaseSensitiveHotstrings("*?", "'d", "ds")
        HSE_FeedChar(Space)
        HSE_FeedChar("?")
        Match := HSE_FeedChar("D")
        AssertTrue(Match != "",
            "shifted-apostrophe variant " . A_Index . " must fire after its no-break space and question mark")
        AssertExact("DS", Match.Replacement, "uppercase D yields DS after shifted-apostrophe variant " . A_Index)
        HSE_TestReset()
        CreateCaseSensitiveHotstrings("*?", "'d", "ds")
        HSE_FeedChar(Space)
        AssertExact("", HSE_FeedChar("D"), "the no-break space alone is no shifted apostrophe (variant " . A_Index . ")")
    }
}
Test("HSE apostrophe-shift case variants fire on either no-break space + question mark",
    TestHSE_ApostropheShiftCaseVariantsFire)

; hotstring-deferred-rank-2026-11-11: the boot registers the emoji and symbol
; rows after ready, but a trigger they share with a later registration (a
; dynamic hotstring, the repeat key) must still resolve to the row that wins
; when everything registers inline: the first registered at equal length and
; priority. A deferred row that took the next sequence number would rank last.
_HSE_DeferredRankStep(Rows) {
    return { Rows: Rows, Register: (Run) => _HSE_DeferredRankRegister(Run) }
}

_HSE_DeferredRankRegister(Run) {
    for Row in Run
        HSE_Register("*?", Row[1], () => 0, Map("group", Row[2], "Priority", 10))
}

_HSE_DeferredRankMatch(Trigger) {
    HSE_FeedReset(true)
    Match := ""
    for Char in StrSplit(Trigger)
        Match := HSE_FeedChar(Char)
    return Match
}

TestHSE_DeferredRowsKeepTheirBootRank() {
    global HSE_RegistryByGroup
    HSE_TestReset()
    try {
        HSE_Register("*?", "before", () => 0, Map("group", "inline.before", "Priority", 10))
        HSE_DeferRegistration("Rank probe", [_HSE_DeferredRankStep([["dtx", "deferred.symbols"], ["solo", "deferred.symbols"]])])
        ; Registered after the deferred block, like the dynamic hotstrings.
        Later := HSE_Register("*?", "dtx", () => 0, Map("group", "later.dynamic", "Priority", 10))
        AssertEqual("later.dynamic", _HSE_DeferredRankMatch("dtx").Group,
            "before its slice runs only the later registration knows the trigger")
        AssertTrue(HSE_DeferredRegistrationSlice(1000), "one generous slice registers the whole job")
        AssertFalse(HSE_DeferredRegistrationPending(), "the job is done after its last row")
        Deferred := HSE_RegistryByGroup["deferred.symbols"][1]
        AssertTrue(Deferred.Seq < Later.Seq,
            "a row registered after ready keeps the sequence number of its boot position")
        AssertTrue(Deferred.Seq > HSE_RegistryByGroup["inline.before"][1].Seq,
            "and still ranks after what registered before it")
        AssertEqual("deferred.symbols", _HSE_DeferredRankMatch("dtx").Group,
            "the shared trigger resolves to the boot-order winner, the deferred row")
        AssertEqual("deferred.symbols", _HSE_DeferredRankMatch("solo").Group)
        Next := HSE_Register("*?", "after", () => 0)
        AssertTrue(Next.Seq > Later.Seq, "a registration after the job continues after the released block")
    } finally {
        HSE_DeferredRegistrationCancel()
        HSE_TestReset()
    }
}
Test("HSE deferred rows keep their boot rank in a collision (hotstring-deferred-rank)",
    TestHSE_DeferredRowsKeepTheirBootRank)

; A queued slice can run in the instant the last slice releases Critical; it
; must find the finished job gone or refuse it, never index past its segments.
TestHSE_DeferredSliceRefusesAFinishedJob() {
    global HSE_DeferredRegistration, HSE_RegistryByGroup
    HSE_TestReset()
    try {
        Rows := []
        loop 3
            Rows.Push(["finished" . A_Index, "deferred.finished"])
        HSE_DeferRegistration("Finished probe", [_HSE_DeferredRankStep(Rows)])
        Job := HSE_DeferredRegistration
        AssertTrue(HSE_DeferredRegistrationSlice(1000), "a full budget registers the whole job")
        AssertFalse(HSE_DeferredRegistrationPending(), "the finishing slice drops its job")
        AssertEqual(3, HSE_RegistryByGroup["deferred.finished"].Length)
        ; The interleaving the release allows: the finished job is still current.
        HSE_DeferredRegistration := Job
        AssertFalse(HSE_DeferredRegistrationSlice(0), "a finished job has nothing left to register")
        AssertEqual(3, HSE_RegistryByGroup["deferred.finished"].Length, "no row registers twice")
    } finally {
        HSE_DeferredRegistration := 0
        HSE_TestReset()
    }
}
Test("HSE a slice entered after the last one finishes refuses the finished job (hotstring-deferred-rank)",
    TestHSE_DeferredSliceRefusesAFinishedJob)

; A rebuild on another timer could clear the registry after the slice had checked
; its block and before it held Critical. The slice then stopped on « Invalid
; index » or opened a dropped block. Every read of the job must be protected.
TestHSE_DeferredSliceReadsItsJobUnderCritical() {
    global HSE_DeferredRegistration
    HSE_TestReset()
    try {
        HSE_DeferRegistration("Guard probe", [_HSE_DeferredRankStep([["guarded", "deferred.guarded"]])])
        Segment := HSE_DeferredRegistration.Segments[1]
        Reservation := Segment.Reservation
        Reads := []
        Segment.DefineProp("Reservation", { Get: (*) => (Reads.Push(A_IsCritical), Reservation) })
        AssertTrue(HSE_DeferredRegistrationSlice(1000), "the slice registers the job")
        AssertTrue(Reads.Length >= 3, "the slice checks, opens and closes its block, read " . Reads.Length . " time(s)")
        for Held in Reads
            AssertTrue(Held != 0, "read " . A_Index . " of the job could be interrupted by a rebuild")
        AssertEqual(0, A_IsCritical, "the slice gives Critical back")
    } finally {
        HSE_DeferredRegistrationCancel()
        HSE_TestReset()
    }
}
Test("HSE a slice reads its job where no rebuild can interrupt it (hotstring-deferred-rank)",
    TestTimersHeld.Bind(TestHSE_DeferredSliceReadsItsJobUnderCritical))

TestHSE_DeferredRowsRegisterInSlices() {
    global HSE_RegistryByGroup, HSE_SeqReservations
    HSE_TestReset()
    try {
        Rows := []
        loop 70
            Rows.Push(["slice" . A_Index, "deferred.slices"])
        HSE_DeferRegistration("Slice probe", [_HSE_DeferredRankStep(Rows)])
        AssertTrue(HSE_DeferredRegistrationSlice(0), "a spent budget ends the slice after one run of rows")
        AssertTrue(HSE_DeferredRegistrationPending(), "rows remain for the next slice")
        Registered := HSE_RegistryByGroup["deferred.slices"].Length
        AssertTrue(Registered > 0 and Registered < 70, "one slice registers part of the rows, not all of them")
        while HSE_DeferredRegistrationPending()
            HSE_DeferredRegistrationSlice(0)
        AssertEqual(70, HSE_RegistryByGroup["deferred.slices"].Length, "every row registers exactly once")
        AssertEqual(0, HSE_SeqReservations.Length, "the block is released with the last row")
    } finally {
        HSE_DeferredRegistrationCancel()
        HSE_TestReset()
    }
}
Test("HSE deferred rows register across bounded slices (hotstring-deferred-rank)",
    TestTimersHeld.Bind(TestHSE_DeferredRowsRegisterInSlices))

TestHSE_DeferredRowsStopAtARegistryClear() {
    global HSE_RegistryByGroup
    HSE_TestReset()
    try {
        HSE_DeferRegistration("Clear probe", [_HSE_DeferredRankStep([["gone", "deferred.cleared"]])])
        ; A full rebuild clears the registry and registers the sections inline.
        HSE_RegistryClear()
        AssertFalse(HSE_DeferredRegistrationSlice(1000), "the slice refuses a block the clear dropped")
        AssertFalse(HSE_DeferredRegistrationPending(), "the stale job is gone")
        AssertFalse(HSE_RegistryByGroup.Has("deferred.cleared"), "no stale row reaches the new registry")
        HSE_DeferRegistration("Cancel probe", [_HSE_DeferredRankStep([["kept", "deferred.cancelled"]])])
        AssertTrue(HSE_DeferredRegistrationCancel(), "a live rebuild cancels the pending job")
        AssertFalse(HSE_DeferredRegistrationSlice(1000), "a canceled job registers nothing")
        AssertFalse(HSE_RegistryByGroup.Has("deferred.cancelled"))
        First := HSE_Register("*?", "fresh", () => 0)
        HSE_DeferRegistration("Second probe", [_HSE_DeferredRankStep([["again", "deferred.again"]])])
        AssertTrue(HSE_DeferredRegistrationSlice(1000), "a canceled block can be reserved again")
        AssertTrue(HSE_RegistryByGroup["deferred.again"][1].Seq > First.Seq)
    } finally {
        HSE_DeferredRegistrationCancel()
        HSE_TestReset()
    }
}
Test("HSE deferred rows stop at a registry clear or cancel (hotstring-deferred-rank)",
    TestHSE_DeferredRowsStopAtARegistryClear)

; hotstring-deferred-slice-2026-12-12: a slice read the clock only after a run of
; 32 rows, so on the live driver the emoji slices took 40-50 ms against a 25 ms
; budget; and every spec it registered after ready hid the tooltip and queued a
; render, several times the registration itself. A slice now ends within one row
; of its budget and runs as one registry transition.
_HSE_DeferredSlowStep(Rows, RowMs, Depths) {
    return { Rows: Rows, Register: (Run) => _HSE_DeferredSlowRegister(Run, RowMs, Depths) }
}

_HSE_DeferredSlowRegister(Run, RowMs, Depths) {
    global HSE_RegistryTransitionDepth
    for Row in Run {
        Depths.Push(HSE_RegistryTransitionDepth)
        Deadline := PerfClockTicks() + RowMs * PerfClockFrequency() / 1000
        while (PerfClockTicks() < Deadline)
            continue
        HSE_Register("*?", Row[1], () => 0, Map("group", Row[2], "Priority", 10))
    }
}

TestHSE_DeferredSliceEndsWithinOneRowOfItsBudget() {
    global HSE_RegistryByGroup, HSE_RegistryTransitionDepth
    HSE_TestReset()
    try {
        Rows := []
        loop 40
            Rows.Push(["slow" . A_Index, "deferred.slow"])
        Depths := []
        HSE_DeferRegistration("Budget probe", [_HSE_DeferredSlowStep(Rows, 2, Depths)])
        ; Counted in rows, not milliseconds: a preempted slice registers fewer
        ; rows, never more. Rows of 2 ms pass a 5 ms budget at the third. Critical
        ; keeps the gap timer each slice arms from running a slice in between.
        MostRows := 0
        Slices := 0
        PreviousCritical := Critical("On")
        while HSE_DeferredRegistrationPending() {
            Done := HSE_RegistryByGroup.Has("deferred.slow") ? HSE_RegistryByGroup["deferred.slow"].Length : 0
            HSE_DeferredRegistrationSlice(5)
            MostRows := Max(MostRows, HSE_RegistryByGroup["deferred.slow"].Length - Done)
            Slices += 1
        }
        Critical(PreviousCritical)
        AssertEqual(40, HSE_RegistryByGroup["deferred.slow"].Length, "every row registers exactly once")
        AssertTrue(MostRows <= 3, "a slice ends within one row of its budget, one registered " . MostRows . " rows")
        AssertTrue(Slices >= 14, "40 rows of 2 ms in 5 ms slices take at least 14 slices, got " . Slices)
        for Depth in Depths
            AssertTrue(Depth > 0, "a slice registers inside one registry transition, not one projection refresh per spec")
        AssertEqual(0, HSE_RegistryTransitionDepth, "the slice closes its transition")
    } finally {
        HSE_DeferredRegistrationCancel()
        HSE_TestReset()
    }
}
Test("HSE deferred slice ends within one row of its budget (hotstring-deferred-slice)",
    TestHSE_DeferredSliceEndsWithinOneRowOfItsBudget)

; The boot defers two segments, the autocorrection and, later, the emoji and
; symbol sections, with inline registrations between and after them: each keeps
; the sequence block of its own boot position.
TestHSE_DeferredSegmentsKeepTheirOwnRanks() {
    global HSE_RegistryByGroup, HSE_SeqReservations
    HSE_TestReset()
    try {
        Before := HSE_Register("*?", "before", () => 0, Map("group", "inline.before", "Priority", 10))
        HSE_DeferRegistration("First probe", [_HSE_DeferredRankStep([["shared", "deferred.first"], ["one", "deferred.first"]])])
        Between := HSE_Register("*?", "shared", () => 0, Map("group", "inline.between", "Priority", 10))
        HSE_DeferRegistration("Second probe", [_HSE_DeferredRankStep([["shared", "deferred.second"], ["two", "deferred.second"]])])
        After := HSE_Register("*?", "shared", () => 0, Map("group", "inline.after", "Priority", 10))
        AssertEqual(2, HSE_SeqReservations.Length, "each segment holds its own block")
        AssertEqual("inline.between", _HSE_DeferredRankMatch("shared").Group,
            "before the slices the first inline registration wins")
        while HSE_DeferredRegistrationPending()
            HSE_DeferredRegistrationSlice(1000)
        First := HSE_RegistryByGroup["deferred.first"][1], Second := HSE_RegistryByGroup["deferred.second"][1]
        AssertTrue(Before.Seq < First.Seq and First.Seq < Between.Seq, "the first segment ranks at its boot position")
        AssertTrue(Between.Seq < Second.Seq and Second.Seq < After.Seq, "the second segment ranks at its own")
        AssertEqual("deferred.first", _HSE_DeferredRankMatch("shared").Group,
            "the shared trigger resolves to the boot-order winner, the first deferred segment")
        AssertEqual(0, HSE_SeqReservations.Length, "both blocks are released")
        HSE_DeferRegistration("Started probe", [_HSE_DeferredRankStep([["late", "deferred.late"]])])
        HSE_DeferredRegistrationStart()
        Refused := false
        try HSE_DeferRegistration("Too late", [_HSE_DeferredRankStep([["x", "deferred.x"]])])
        catch
            Refused := true
        AssertTrue(Refused, "no segment joins a job whose slices began")
    } finally {
        HSE_DeferredRegistrationCancel()
        HSE_TestReset()
    }
}
Test("HSE deferred segments keep their own boot ranks (hotstring-deferred-rank)",
    TestHSE_DeferredSegmentsKeepTheirOwnRanks)

#Include test_scalar_continuation.ahk





; =======================================================
; =======================================================
; ======= Probe bound: the lengths of a last trigram ====
; =======================================================
; =======================================================

; A by-trigger index that counts its lookups.
class _HTM_CountingIndex extends Map {
	Probes := 0
	Has(Key) {
		this.Probes += 1
		return super.Has(Key)
	}
}

; Triggers of every shape the catalogue holds: star and end-character, folded and
; exact, short and long, a supplementary character last, one letter in two cases.
_HTM_RegisterProbeCorpus() {
	Index := 0
	for _, Trigger in ["e" . Chr(0xEA), "adresse" . Chr(0x2605), "ct" . Chr(0x2605), ",a", "Qu", "qui est-ce que",
			"nn" . Chr(0xD83D) . Chr(0xDE00), "aX", "l'a", "k", "ek", "sek", "osek", "abcdefghijklmnopqrstuvwxyz0123"]
		for _, Flags in ["*?:", "?:", "*?C:", "?C:"]
			HSE_Register(":" . Flags, Trigger . (Mod(Index += 1, 3) ? "" : "z"), (*) => 0,
				{ Replacement: "r" . Index, Group: "probe." . Mod(Index, 2) })
}

; What each of Texts matches, read with the indexes as they stand.
_HTM_MatchTranscript(Texts) {
	global HSE_LastEndChar
	Out := ""
	for _, Text in Texts {
		HSE_FeedReset(true)
		loop parse Text {
			Match := HSE_FeedChar(A_LoopField, true)
			Out .= (IsObject(Match) ? Match.Seq . ":" . HSE_LastEndChar : "-") . ","
		}
		Out .= "`n"
	}
	return Out
}

; Every index answering "a trigger of any length could end here".
_HTM_UnboundIndexes() {
	global HSE_StarByTriggerCI, HSE_StarByTriggerCS, HSE_EndByTriggerCI, HSE_EndByTriggerCS
	AllLengths := []
	loop 256
		AllLengths.Push(A_Index)
	for _, Index in [HSE_StarByTriggerCI, HSE_StarByTriggerCS, HSE_EndByTriggerCI, HSE_EndByTriggerCS]
		Index.LastTwoUnits := { Has: (*) => true }, Index.LengthsByTail := { Get: (*) => AllLengths, Has: (*) => false }
}

_HTM_BoundNeverHidesATrigger() {
	Texts := ["l'adresse" . Chr(0x2605) . " ct" . Chr(0x2605) . " ADRESSE" . Chr(0x2605) . ".",
		"qui est-ce que tu veux, aX ax AX QU qu Qu e" . Chr(0xEA) . "z ,a ,A.",
		"nn" . Chr(0xD83D) . Chr(0xDE00) . " abcdefghijklmnopqrstuvwxyz0123 ABCDEFGHIJKLMNOPQRSTUVWXYZ0123 z.",
		"adressez ctz l'az quz ,az.", "k ek sek osek kz ekz sekz osekz K EK SEK OSEK kosek."]
	try {
		for _, Step in ["registered", "group off", "group on again"] {
			HSE_TestReset()
			_HTM_RegisterProbeCorpus()
			if Step != "registered"
				HSE_DisableGroup("probe.1")
			if Step == "group on again"
				HSE_EnableGroup("probe.1")
			Bounded := _HTM_MatchTranscript(Texts)
			AssertTrue(RegExMatch(Bounded, "\d+:") > 0, Step . ": the corpus must match something")
			_HTM_UnboundIndexes()
			AssertEqual(_HTM_MatchTranscript(Texts), Bounded, Step . ": the bound must not change any match")
		}
	} finally HSE_TestReset()
}

; The full-trigger lookups that feeding Text costs once Count triggers are registered.
; @param Count {Integer} The size of the catalogue: half magic-key, half immediate.
_HTM_ProbesOf(Count, Text) {
	global HSE_StarByTriggerCI, HSE_StarByTriggerCS
	HSE_TestReset()
	HSE_StarByTriggerCI := _HTM_CountingIndex()
	HSE_StarByTriggerCS := _HTM_CountingIndex()
	loop Count {
		; Letters that never end like Text: "x" and "z" close every immediate one.
		Word := Chr(97 + Mod(A_Index, 26)) . Chr(97 + Mod(A_Index // 26, 26)) . Chr(97 + A_Index // 676)
		HSE_Register(Mod(A_Index, 4) ? "*?" : "*?C", Word . (Mod(A_Index, 2) ? Chr(0x2605) : "xz"), (*) => 0, { Replacement: "r" })
	}
	HSE_FeedReset(true)
	HSE_StarByTriggerCI.Probes := 0
	HSE_StarByTriggerCS.Probes := 0
	loop parse Text
		HSE_FeedChar(A_LoopField, true)
	return HSE_StarByTriggerCI.Probes + HSE_StarByTriggerCS.Probes
}

; Every letter probed all thirty lengths of the magic key's triggers, then every
; length its own last letter closes: the cost grew with the catalogue.
_HTM_LetterThatCompletesNothingProbesNothing() {
	try {
		for Count in [20, 2000]
			AssertEqual(0, _HTM_ProbesOf(Count, "bonjour monsieur le maire, voici du gaz"),
				Count . " triggers: a text that completes none looks no trigger up")
		AssertTrue(_HTM_ProbesOf(2000, "abaxz") >= 1, "a possible ending is looked up")
		; One length for the last three characters, in one index: one lookup and the read.
		AssertTrue(_HTM_ProbesOf(2000, "abaxz") <= 2, "and only at the lengths it can have")
	} finally HSE_TestReset()
}

Test("hotstring match: the last characters never hide a trigger (match-probe-bound)", _HTM_BoundNeverHidesATrigger)
Test("hotstring match: a letter that completes nothing looks no trigger up, at any size (match-probe-bound)", _HTM_LetterThatCompletesNothingProbesNothing)
