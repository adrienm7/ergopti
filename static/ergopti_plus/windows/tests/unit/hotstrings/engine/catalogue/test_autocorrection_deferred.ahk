; tests/unit/hotstrings/engine/catalogue/test_autocorrection_deferred.ahk

#Requires AutoHotkey v2.0

; ==============================================================================
; MODULE: Deferred autocorrection registration (Windows)
; DESCRIPTION:
; The boot registers the autocorrection sections after ready, in slices, at
; their boot rank (maintainer decision of 12 December 2026). Once the slices
; are done the matcher table must equal the one an inline registration builds:
; same specs, same relative sequence order, same trigger indexes.
; ==============================================================================





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; Every autocorrection section on: the language packs' and the common families.
_ACD_EnableAllAutocorrection() {
	global Features
	Categories := ["autocorrection"]
	for Category in HotstringsLanguageCategoriesOfStem("autocorrection")
		Categories.Push(Category)
	for Category in Categories {
		Group := HotstringsFeatureGroup(Category)
		if !Features["hotstrings"].Has(Group)
			Features["hotstrings"][Group] := Map()
		for Section in HotstringsDeclaredSections(Category)
			Features["hotstrings"][Group][Section] := Map("enabled", true)
	}
}

; One line per spec in sequence order, the sequence replaced by its rank, then
; each trigger index with its candidates' ranks: the matcher table without the
; absolute sequence numbers a reserved block shifts.
_ACD_MatcherTable() {
	global HSE_RegistryByGroup, HSE_EndByTriggerCI, HSE_EndByTriggerCS
	global HSE_StarByTriggerCI, HSE_StarByTriggerCS, HSE_StarPrefixSetCI, HSE_StarPrefixSetCS
	global HSE_MaxEndTriggerLen, HSE_MaxStarTriggerLen
	BySeq := Map()
	for Group, Specs in HSE_RegistryByGroup
		for Spec in Specs
			BySeq[Spec.Seq] := Spec
	Rank := Map()
	Lines := []
	for Seq, Spec in BySeq {
		Rank[Seq] := A_Index
		Lines.Push(Format("{1}|{2}|{3}{4}{5}|{6}|{7}|{8}|{9}|{10}",
			Spec.Group, Spec.Trigger, Spec.Star, Spec.InWord, Spec.CaseSensitive, Spec.Priority,
			Spec.PlainRepl, Spec.HasOwnProp("TimeActivationSeconds") ? Spec.TimeActivationSeconds : "",
			Spec.FinalResult, Spec.HasOwnProp("IsRepeat") ? Spec.IsRepeat : ""))
	}
	for Name, Index in Map("end_ci", HSE_EndByTriggerCI, "end_cs", HSE_EndByTriggerCS,
			"star_ci", HSE_StarByTriggerCI, "star_cs", HSE_StarByTriggerCS) {
		for Key, Candidates in Index {
			Ranks := Map()
			for Spec in Candidates
				Ranks[Rank[Spec.Seq]] := true
			Line := Name . "|" . Key
			for CandidateRank in Ranks
				Line .= "|" . CandidateRank
			Lines.Push(Line)
		}
	}
	for Name, Set in Map("prefix_ci", HSE_StarPrefixSetCI, "prefix_cs", HSE_StarPrefixSetCS)
		for Key in Set
			Lines.Push(Name . "|" . Key)
	Lines.Push("max|" . HSE_MaxEndTriggerLen . "|" . HSE_MaxStarTriggerLen)
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return { Text: Text, Specs: BySeq.Count }
}

; How many specs the registry holds.
_ACD_SpecCount() {
	global HSE_RegistryByGroup
	Count := 0
	for Group, Specs in HSE_RegistryByGroup
		Count += Specs.Length
	return Count
}

; The registration around the autocorrection: one inline spec before and one
; after, the later one sharing a trigger with a French autocorrection row so the
; tie-break is exercised.
_ACD_Register(Defer) {
	HSE_Register("*?", "zzbefore", () => 0, Map("group", "inline.before"))
	_HS_RegisterAutocorrection(Defer)
	HSE_Register("", "aicha", () => 0, Map("group", "inline.after", "Replacement", "later"))
}





; ========================
; ========================
; ======= 2/ Tests =======
; ========================
; ========================

TestACD_DeferredTableEqualsInline() {
	global Features, HSE_RegistryByGroup
	SavedFeatures := Features
	HSE_TestReset()
	try {
		Features := _HSDeepCloneMap(SavedFeatures)
		_ACD_EnableAllAutocorrection()
		AssertEqual("", HotstringsCommonAdmissionRefusal(Features), "the fixture admits the common families")

		_ACD_Register(false)
		Inline := _ACD_MatcherTable()
		AssertTrue(HSE_RegistryByGroup.Has("french_autocorrection.proper_names"), "the inline pass registers the autocorrection")
		AssertTrue(Inline.Specs > 1000, "the fixture registers the whole autocorrection, got " . Inline.Specs)

		HSE_TestReset()
		_ACD_Register(true)
		AssertTrue(HSE_DeferredRegistrationPending(), "the boot pass queues the autocorrection")
		for Group in HSE_RegistryByGroup
			AssertFalse(InStr(Group, "autocorrection."), "no autocorrection spec registers before ready: " . Group)
		; Critical keeps the gap timer each slice arms from running one in between.
		; A spent budget ends each slice after one item, so the largest spec count
		; one slice adds is the largest item: the 26 elision guards as one item
		; held a live slice 20-38 ms.
		PreviousCritical := Critical("On")
		Slices := 0, LargestItem := 0
		while HSE_DeferredRegistrationPending() {
			Before := _ACD_SpecCount()
			HSE_DeferredRegistrationSlice(0)
			LargestItem := Max(LargestItem, _ACD_SpecCount() - Before)
			Slices += 1
		}
		Critical(PreviousCritical)
		AssertTrue(Slices > 1, "the autocorrection registers across several slices, got " . Slices)
		AssertTrue(LargestItem <= 32, "no queued item registers more than one catalogue row's variants (21 at most), the largest added " . LargestItem)
		Deferred := _ACD_MatcherTable()
		AssertEqual(Inline.Specs, Deferred.Specs, "the deferred pass registers every spec")
		AssertTrue(Inline.Text == Deferred.Text, "the deferred matcher table equals the inline one")
	} finally {
		HSE_DeferredRegistrationCancel()
		Features := SavedFeatures
		HotstringsResolveBumpGen()
		HSE_TestReset()
	}
}
Test("hotstrings: deferred autocorrection builds the inline matcher table (autocorrection-deferred)",
	TestACD_DeferredTableEqualsInline)
