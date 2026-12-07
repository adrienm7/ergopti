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
; Called once by RegisterAllHotstrings() in hotstrings/hotstrings.ahk.
_HS_RegisterAutocorrection() {
	global Features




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
; @param Companions {Map} "category.section" → function run after that section.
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
			Companions[Key].Call()
	}
}





; ====================================================
; ====================================================
; ======= 3/ Autocorrection section companions =======
; ====================================================
; ====================================================

; The Windows companions of the French autocorrection sections.
; @returns {Map} "category.section" → companion function.
_HS_AutocorrectionCompanions() {
	static Companions := Map(
		"french_autocorrection.elision", _HS_RegisterElisionGuards,
		"french_autocorrection.multiple_punctuation_marks", _HS_RegisterEllipsis)
	return Companions
}

; Creates all hotstrings y'a → y'a, y'b → y'b, etc. This prevents false
; positives like writing ['key'] ➜ ['key’].
_HS_RegisterElisionGuards() {
	for _, Letter in StrSplit("abcdefghijklmnopqrstuvwxyz") {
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
