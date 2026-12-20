; hotstrings/engine/catalogue/autocorrection.ahk

; ==============================================================================
; MODULE: Hotstrings — Autocorrection
; DESCRIPTION:
; Registers the autocorrection categories: every section each language pack's
; autocorrection file declares, then the selectable common families. The
; sections come from the catalogue's [_meta] sections_order, so a section added
; to the data registers with no list to edit here. Two French sections carry a
; Windows companion registered right after them: the elision guards and the
; « … » ellipsis raw callback.
; ==============================================================================

#Include %A_LineFile%\..\..\..\..\_generated\config_keys.ahk





; ==================================================================
; ==================================================================
; ======= 1/ Autocorrection categories registration function =======
; ==================================================================
; ==================================================================

; Registers all Section 3 (autocorrection) hotstrings.
; Called once by RegisterAllHotstrings() in hotstrings/hotstrings.ahk. On the
; boot pass (Defer) the sections keep their rank but register after ready, in
; slices (maintainer decision of 12 December 2026: about a second without
; autocorrection after each load, for 0.3-0.6 s less boot).
; @param Defer {Boolean} Whether to queue the sections after ready.
_HS_RegisterAutocorrection(Defer := false) {
	global Features
	if (Defer and _HS_DeferAutocorrection()) {
		try BootProfile_Mark("HS sub: autocorrection deferred")
		return
	}




	; ================================================
	; ===== 3.1) Language packs' autocorrections =====
	; ================================================

	for Category in HotstringsLanguageCategoriesOfStem("autocorrection")
		HotstringsRegisterDeclaredSections(Category, Map(), _HS_AutocorrectionCompanions())
	try BootProfile_Mark("HS sub: language autocorrection registered")




	; ==========================================================
	; ===== 3.2) Selectable common autocorrection families =====
	; ==========================================================

	CommonSections := Map()
	for Section in HotstringsDeclaredSections("autocorrection")
		CommonSections[Section] := HotstringsSectionFeature("autocorrection", Section)
	CommonRefusal := HotstringsCommonAdmissionRefusal(Features)
	if CommonRefusal == ""
		LoadHotstringsCategory("autocorrection", CommonSections)
	else
		try LoggerError("Hotstrings", CommonRefusal)
	try BootProfile_Mark("HS sub: common autocorrection registered")
}

; The boot load of the autocorrection: the same sections, companions and common
; families _HS_RegisterAutocorrection walks, in its order, queued behind a
; sequence block reserved here (HSE_DeferRegistration), so every later
; registration loses the ties it loses inline. A section the bundled cache does
; not serve (a layout-bound file) is read from disk, which a slice under Critical
; must not do: then nothing is queued and the caller loads them all inline.
; @returns {Boolean} Whether the sections were queued.
_HS_DeferAutocorrection() {
	global Features
	Steps := []
	Companions := _HS_AutocorrectionCompanions()
	for Category in HotstringsLanguageCategoriesOfStem("autocorrection") {
		for Section in HotstringsDeclaredSections(Category) {
			Feature := HotstringsSectionFeature(Category, Section)
			if !Feature["enabled"]
				continue
			Step := HotstringsSectionCachedRows(Category, Section, Feature)
			if !Step
				return _HS_AutocorrectionNotDeferred(Category, Section)
			Steps.Push(Step)
			Key := Category . "." . Section
			if Companions.Has(Key)
				Steps.Push(Companions[Key])
		}
	}
	CommonRefusal := HotstringsCommonAdmissionRefusal(Features)
	if CommonRefusal == "" {
		CommonSections := Map()
		for Section in HotstringsDeclaredSections("autocorrection")
			CommonSections[Section] := HotstringsSectionFeature("autocorrection", Section)
		Step := HotstringsCategoryCachedRows("autocorrection", CommonSections)
		if !Step
			return _HS_AutocorrectionNotDeferred("autocorrection", "")
		Steps.Push(Step)
	} else
		try LoggerError("Hotstrings", CommonRefusal)
	if Steps.Length
		HSE_DeferRegistration("Autocorrection hotstrings", Steps)
	return true
}

; Logs why the autocorrection loads before ready.
; @param Category {String} The category the cache does not serve.
; @param Section {String} Its section, or "" for the whole category.
; @returns {Boolean} false, for the caller to return.
_HS_AutocorrectionNotDeferred(Category, Section) {
	LoggerInfo("Hotstrings", "[{1}{2}] is not served by the cache: the autocorrection sections load before ready.",
		HotstringCategoryLogName(Category), Section == "" ? "" : "." . Section)
	return false
}





; ===================================================
; ===================================================
; ======= 2/ Data-driven section registration =======
; ===================================================
; ===================================================

; The feature group a catalogue category's rows live under: the neutral magic key
; file is « magickey » on disk and « magic_key » in config.toml; every other
; category, a language group included, uses one spelling.
; @param Category The catalogue category ("autocorrection", "french_magickey"…).
; @returns {String} The key of Features["hotstrings"].
HotstringsFeatureGroup(Category) {
	return (Category == "magickey") ? ConfigLeaf.MAGIC_KEY : Category
}

; The sections a catalogue file declares, in its [_meta] order, without the
; visual separators.
; @param Category The catalogue category.
; @returns {Array} Section names.
HotstringsDeclaredSections(Category) {
	Sections := []
	for Section in ReadTomlSectionsOrder(Category) {
		if (Section != "-")
			Sections.Push(Section)
	}
	return Sections
}

; The feature node of one declared section. A section the catalogue declares
; without a manifest row is a data error the language-pack gate refuses, so it
; fails here rather than register nothing in silence.
; @param Category The catalogue category.
; @param Section The section name.
; @returns {Map} The section's feature node.
HotstringsSectionFeature(Category, Section) {
	global Features
	Group := HotstringsFeatureGroup(Category)
	if !Features["hotstrings"].Has(Group) || !Features["hotstrings"][Group].Has(Section)
		throw Error("Hotstring section " . Category . "." . Section . " has no feature row.")
	return Features["hotstrings"][Group][Section]
}

; Every language pack's category built on a neutral stem, in the packs' order
; (french_autocorrection, english_autocorrection…).
; @param Stem The neutral category stem.
; @returns {Array} Category group ids.
HotstringsLanguageCategoriesOfStem(Stem) {
	Categories := []
	for _, Pack in HotstringsLanguagePacks() {
		for _, PackStem in Pack["categories"] {
			if (PackStem == Stem)
				Categories.Push(HotstringsLanguageGroupId(Pack["id"], Stem))
		}
	}
	return Categories
}

; Registers each enabled section of a category in its declared order, then the
; Windows companion a section carries, if any.
; @param Category The catalogue category.
; @param Skip {Map} "category.section" keys registered elsewhere.
; @param Companions {Map} "category.section" → { Rows, Register } step
;     registered after that section.
HotstringsRegisterDeclaredSections(Category, Skip, Companions) {
	for Section in HotstringsDeclaredSections(Category) {
		Key := Category . "." . Section
		if Skip.Has(Key)
			continue
		Feature := HotstringsSectionFeature(Category, Section)
		if !Feature["enabled"]
			continue
		LoadHotstringsSection(Category, Section, Feature)
		if Companions.Has(Key)
			Companions[Key].Register.Call(Companions[Key].Rows)
	}
}





; ====================================================
; ====================================================
; ======= 3/ Autocorrection section companions =======
; ====================================================
; ====================================================

; The Windows companions of the French autocorrection sections, as steps a
; deferred slice can split: the elision guards register one letter per row
; (the 26 together held a boot slice 20-38 ms).
; @returns {Map} "category.section" → { Rows: Array, Register: Func(Rows) }.
_HS_AutocorrectionCompanions() {
	static Companions := Map(
		"french_autocorrection.elision",
			{ Rows: StrSplit("abcdefghijklmnopqrstuvwxyz"), Register: _HS_RegisterElisionGuards },
		"french_autocorrection.multiple_punctuation_marks",
			{ Rows: [true], Register: (*) => _HS_RegisterEllipsis() })
	return Companions
}

; Creates the hotstrings y'a → y'a, y'b → y'b, etc. for the given letters. This
; prevents false positives like writing ['key'] ➜ ['key’].
; @param Letters {Array} The letters to guard.
_HS_RegisterElisionGuards(Letters) {
	for _, Letter in Letters {
		CreateCaseSensitiveHotstrings(
			"*?", "y'" . Letter, "y'" . Letter,
			Map("TimeActivationSeconds", HotstringsResolve("french_autocorrection", "elision").Delay)
		)
	}
}

; We can't use the TimeActivationSeconds here, as previous character = current
; character = ".". An HSE raw-callback hotstring (no native Hotstring()):
; _EllipsisRawCallback expands "..." → "…" only after a letter (otherwise it
; breaks code like the JS spread « [...a, ...b] ») and returns a { Bs, Ins }
; effect for buffer resync.
_HS_RegisterEllipsis() {
	CreateRawCallbackHotstring("*?", "...", _EllipsisRawCallback,
		Map("Category", "french_autocorrection", "Section", "multiple_punctuation_marks",
			"SupportsPreparation", true))
}
