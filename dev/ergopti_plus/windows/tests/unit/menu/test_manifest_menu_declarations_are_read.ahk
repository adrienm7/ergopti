; apps/ergoptia/src/windows/tests/unit/menu/test_manifest_menu_declarations_are_read.ahk

; ==============================================================================
; MODULE: Regression — manifest declarations that nothing read
; DESCRIPTION:
; Two keys in menu_manifest.json were declared and then ignored, each with a
; copy of the same data living in AutoHotkey source. The manifest is meant to be
; the description of what the user sees, so a key nobody reads is a config that
; lies: editing it moves nothing, and the code copy is the real source.
;
;   * ``accented_letters_group`` listed four letter_picker ids, while
;     _MR_BuildBuiltinGroup built the submenu from a hardcoded array of the same
;     four paths.
;   * ``modifier_combos_group`` (now key_combinations_group) listed three
;     feature-section paths, while the same builder read them from a
;     _SHORTCUTS_SUBMAP_V1V2 Map in shortcuts/ui/menu/shortcuts.ahk.
;
; None of this was visible as a bug: the menus rendered correctly, because the
; code copy was in sync. The failure mode is the next edit — adding a fourth
; accented letter to the manifest, or a fourth modifier combo, changes nothing
; at all and there is no error to read.
;
; These tests pin the reader side. They fail if a builder goes back to owning
; the data, because the manifest section is then no longer what drives the row.
; ==============================================================================




; ==========================================================
; ==========================================================
; ======= 1/ The built-in groups read their section ========
; ==========================================================
; ==========================================================

; _MR_BuildBuiltinGroup now resolves ``<id>_group`` and has no fallback data of
; its own, so an empty or renamed section renders an EMPTY submenu rather than
; the wrong one. That is the failure these two pin.

Test("manifest_menu: accented_letters_group carries the letter rows", () => (
	; The ids, not just the count — the builder turns each into a
	; "shortcuts.<id>" picker, so a renamed id points at a letter that does not
	; exist and the row goes missing while the count still looks right. A first
	; version of this test asserted only Length == 4 and a probe that renamed a
	; row passed it.
	AssertEqual(
		"e_grave,e_circ,e_acute,a_grave,star",
		_MM_RowValues("accented_letters_group", "id"),
		"the accented-letters submenu is built from these ids, in this order"
	)
))

Test("manifest_menu: every accented-letter row names a picker id", () => (
	AssertTrue(
		_MM_EveryRowHasKey("accented_letters_group", "id"),
		"each letter_picker row needs an id; the builder skips rows without one"
	)
))

Test("manifest_menu: key_combinations_group lists the pairs through its provider", () => (
	; The three fixed families were ``feature`` rows naming a section and a
	; group_label. Every ordered pair of tap-hold keys is listed now, as data the
	; driver supplies (KeyCombinationRows): a leftover feature row would draw a
	; submenu of toggles that no hotkey reads.
	AssertEqual(
		"combo_timings,key_combination_rows_left,key_combination_rows_right",
		_MM_AhkRowIds("key_combinations_group", "list"),
		"the key-combinations submenu lists the chord delay, then its pairs through exactly these providers, one per hand"
	),
	AssertEqual(
		"",
		_MM_AhkRowIds("key_combinations_group", "feature"),
		"no fixed family row remains"
	)
))

Test("manifest_menu: the key-combinations group opens with its own switch", () => (
	AssertEqual(
		"key_combinations_toggle",
		_MR_Get(_MR_GetMenuDef("key_combinations_group")[1], "id"),
		"the first row of the group is its KeyCombinations switch"
	)
))

; Maintainer decision of 2026-11-03: the layout menu keeps its two axes apart.
; The emulated layers follow the emulated layout under the emulation header
; (maintainer, 2026-12-19; they opened the tuning section from 2026-11-19),
; the row switches sit in a submenu; flat, the second block read as a copy of
; the first. The tuning header follows them, for the settings of every layout.
_MM_LayoutAxesAreApart() {
	Sequence := ""
	for Row in _MR_GetMenuDef("layout_menu") {
		if !_MR_IsForAhk(Row)
			continue
		Type := _MR_Get(Row, "type")
		Name := Type == "section_header" ? _MR_Get(Row, "i18n") : _MR_Get(Row, Type == "feature" ? "path" : "id")
		if InStr(Name, "layout_features_") || InStr(Name, "header_tuning") || InStr(Name, "emulated_rows")
			|| InStr(Name, "emulate_") || InStr(Name, "header_emulation") || Name == "layout_emulation"
			Sequence .= (Sequence == "" ? "" : ",") . Type . ":" . Name
	}
	AssertEqual("section_header:menu.layout.header_emulation,list:layout_emulation,list:layout_features_base,"
		. "list:layout_features_altgr,group:layout_emulated_rows,section_header:menu.layout.header_tuning", Sequence,
		"the emulation header, the emulated layout, the two layer rows, then the one row-switch submenu before "
		. "the tuning header; no row switch left inline")
	AssertEqual("layout.emulate_number_row,layout.emulate_top_row,layout.emulate_home_row,layout.emulate_bottom_row",
		_MM_AhkRowIds("layout_emulated_rows_group", "feature"), "the submenu holds the four row switches in order")
}
Test("manifest_menu: the layout menu separates emulated layers and the row submenu (layout-menu-axes)",
	_MM_LayoutAxesAreApart)

; Joins the ids (the paths, for ``feature`` rows) of the Windows rows of one type
; of a manifest section, in order.
_MM_AhkRowIds(SectionKey, RowType) {
	Joined := ""
	for Row in _MR_GetMenuDef(SectionKey) {
		if (_MR_Get(Row, "type") != RowType or !_MR_IsForAhk(Row))
			continue
		Joined .= (Joined == "" ? "" : ",") . _MR_Get(Row, RowType == "feature" ? "path" : "id")
	}
	return Joined
}





; ===============================================
; ===============================================
; ======= 2/ Shared row-inspection helper =======
; ===============================================
; ===============================================

; Returns true when every row of the named manifest section carries a non-empty
; value under ``Key``. Declared after use — AHK hoists function definitions, so
; the order here is presentation, not dependency.
_MM_EveryRowHasKey(SectionKey, Key) {
	Rows := _MR_GetMenuDef(SectionKey)
	if (Rows.Length == 0) {
		return false
	}
	for Row in Rows {
		if (_MR_Get(Row, Key) == "") {
			return false
		}
	}
	return true
}

; Joins one field of every row in a manifest section, in order. Comparing the
; joined string pins the values AND their order in a single AssertEqual, which a
; length check does not.
_MM_RowValues(SectionKey, Key) {
	Out := []
	for Row in _MR_GetMenuDef(SectionKey) {
		Out.Push(_MR_Get(Row, Key))
	}
	Joined := ""
	for Value in Out {
		Joined .= (Joined == "" ? "" : ",") . Value
	}
	return Joined
}





; ================================================
; ================================================
; ======= Rows declared greyed or hidden =========
; ================================================
; ================================================

; The text of a native menu row at a zero-based position.
_MUR_LabelAt(TargetMenu, Position) {
	static MF_BYPOSITION := 0x400
	Length := DllCall("GetMenuStringW", "ptr", TargetMenu.Handle, "uint", Position,
		"ptr", 0, "int", 0, "uint", MF_BYPOSITION, "int")
	Assert(Length >= 0, "GetMenuStringW must read row " . Position)
	Buffer_ := Buffer((Length + 1) * 2, 0)
	DllCall("GetMenuStringW", "ptr", TargetMenu.Handle, "uint", Position,
		"ptr", Buffer_, "int", Length + 1, "uint", MF_BYPOSITION, "int")
	return StrGet(Buffer_, "UTF-16")
}

; The maintainer's rule of 2026-09-30: a row declared `unavailable = "grey"`
; that this platform lacks is drawn disabled, labelled with its label and the
; short head of its reason; one declared "hide" is not drawn.
_MUR_GreyedAndHiddenRows() {
	static KEY := "_test_unavailable_menu", MF_BYPOSITION := 0x400, GREYED := 0x3
	Root := _MR_GetManifestRoot()
	Assert(Root is Map, "the shared menu manifest must load")
	Reason := "platform_reason.llm_mlx_is_apple_silicon"
	Root[KEY] := [
		Map("type", "command", "id", "ported", "i18n", "common.restore_recommended"),
		Map("type", "command", "id", "not_yet", "i18n", "common.clear_to_system",
			"platforms", ["hs"], "unavailable", "grey", "reason_key", Reason),
		Map("type", "command", "id", "not_here", "i18n", "menu.gestures.enable",
			"platforms", ["hs"], "unavailable", "hide")]
	try {
		Rendered := MenuRenderer_Build(KEY, "Test", "", "", "",
			Map("ported", (*) => 0, "not_yet", (*) => 0, "not_here", (*) => 0))
	} finally Root.Delete(KEY)
	try {
		AssertEqual(2, TrayMenuItemCount(Rendered), "the ported row and the greyed stand-in, nothing hidden")
		AssertEqual(t("common.restore_recommended"), _MUR_LabelAt(Rendered, 0))
		Head := _MR_ReasonHead(t(Reason))
		Assert(Head != "" && !InStr(Head, ":"), "the stand-in carries the short head of its reason")
		AssertEqual(t("common.clear_to_system") . " — " . Head, _MUR_LabelAt(Rendered, 1))
		State := DllCall("GetMenuState", "ptr", Rendered.Handle, "uint", 1, "uint", MF_BYPOSITION, "uint")
		Assert((State & GREYED) != 0, "the stand-in is disabled")
	} finally {
		Rendered.Delete()
		MenuDispatcher_PruneMenu(Rendered)
	}
	AssertEqual("Not on macOS yet", _MR_ReasonHead("Not on macOS yet: its key combinations"))
	AssertEqual("暂不适用于 macOS", _MR_ReasonHead("暂不适用于 macOS：在"))
	AssertEqual("Catalogue reload — Linux only", _MR_ReasonHead("Catalogue reload — Linux only"))
}
Test("menu: a greyed row is drawn disabled with its reason, a hidden one is not (menu-unavailable-rows)",
	_MUR_GreyedAndHiddenRows)

Test("inert captions: genuine translated rows retain disabled posture and section decoration", _MM_InertCaptionRows)
Test("inert captions: independent percent vectors keep literal native values", _MM_InertCaptionFormats)
Test("inert captions: missing and nonstring receipts refuse the whole template", _MM_InertCaptionRefusals)

_MM_InertCaptionCorpus() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\menus\inert_dynamic_captions.json", "UTF-8"))
}

_MM_WithInertCaption(Body) {
	Corpus := _MM_InertCaptionCorpus(), Root := _MR_GetManifestRoot()
	Key := "inert_caption_fixture"
	Present := Root.Has(Key), Previous := Present ? Root[Key] : false
	try {
		Root[Key] := Corpus["rows"]
		Body.Call(Key, Corpus, Root)
	} finally {
		if Present
			Root[Key] := Previous
		else
			Root.Delete(Key)
	}
}

_MM_InertCaptionRows() {
	_MM_WithInertCaption(_MM_InertCaptionRowsBody)
}

_MM_InertCaptionRowsBody(Key, Corpus, Root) {
	Rows := MenuRenderer_TemplateRows(Key, Map(), Map("native_detail", (*) => Corpus["value"]), Map())
	AssertTrue(Rows is Array)
	AssertEqual(2, Rows.Length)
	AssertEqual(StrReplace(t("menu.llm.model_backend"), "%s", Corpus["value"]), Rows[1]["label"])
	AssertEqual("— " . StrReplace(t("menu.llm.hw_header"), "%s", Corpus["value"]) . " —", Rows[2]["label"])
	for Row in Rows {
		AssertTrue(Row["disabled"])
		AssertFalse(Row.Has("action"))
		AssertFalse(Row.Has("items"))
	}
	AssertFalse(_MR_TemplateInertPresentation(Key, Map()), "dynamic getter rows never grant omission")
	Root[Key][1]["command"] := "foreign"
	try AssertFalse(MenuRenderer_TemplateRows(Key, Map(), Map("native_detail", (*) => Corpus["value"]), Map()))
	finally Root[Key][1].Delete("command")
}

_MM_InertCaptionFormats() {
	Corpus := _MM_InertCaptionCorpus()
	for Vector in Corpus["format_cases"] {
		Actual := _MR_CaptionFormat(Vector["format"], Corpus["value"], &HasSlot)
		AssertEqual(Vector["expected"], Actual, "handwritten full caption, including escaped percent")
		AssertEqual(Vector["slot"], HasSlot, "only a supported unescaped slot grants format admission")
	}
}

_MM_InertCaptionRefusals() {
	_MM_WithInertCaption(_MM_InertCaptionRefusalsBody)
}

_MM_InertCaptionRefusalsBody(Key, Corpus, Root) {
	AssertFalse(MenuRenderer_TemplateRows(Key, Map(), Map(), Map()))
	AssertFalse(MenuRenderer_TemplateRows(Key, Map(), Map("native_detail", (*) => 7), Map()))
	AssertFalse(MenuRenderer_TemplateRows(Key, Map(), Map("native_detail", (*) => false), Map()))
	AssertFalse(MenuRenderer_TemplateRows(Key, Map(), Map("native_detail", (*) => Map()), Map()))
	Root[Key][1]["caption_getter"] := ""
	try AssertFalse(MenuRenderer_TemplateRows(Key, Map(), Map(), Map()))
	finally Root[Key][1]["caption_getter"] := "native_detail"
	AssertTrue(MenuRenderer_TemplateRows(Key, Map(), Map("native_detail", (*) => Corpus["value"]), Map()) is Array,
		"repair restores the original native declaration")
}

Test("inert captions: raw static labels and headers refuse before native getter", _MM_InertCaptionSourceFormat)

_MM_InertCaptionSourceFormat() {
	_MM_WithInertCaption(_MM_InertCaptionSourceFormatBody)
}

_MM_InertCaptionSourceFormatBody(Key, Corpus, Root) {
	for Kind in ["label", "section_header"] {
		Calls := Map("count", 0)
		Root[Key] := [Map("type", Kind, "id", "static", "i18n", "button.ok", "caption_getter", "native_detail")]
		Getters := Map("native_detail", _MM_InertCaptionCount.Bind(Calls, Corpus["value"]))
		AssertFalse(MenuRenderer_TemplateRows(Key, Map(), Getters, Map()))
		AssertEqual(0, Calls["count"], "raw static translation refuses before the native caption getter")
		Root[Key][1]["i18n"] := "menu.llm.model_backend"
		AssertTrue(MenuRenderer_TemplateRows(Key, Map(), Getters, Map()) is Array,
			"restoring the genuine supported format repairs native admission")
		AssertEqual(1, Calls["count"])
	}
}

_MM_InertCaptionCount(Calls, Value) {
	Calls["count"] += 1
	return Value
}

_MM_WithCaptionLayout(Body) {
	global _SharedDir
	Corpus := JsonParse(FileRead(_SharedDir . "\tests\corpus\menus\inert_caption_layouts.json", "UTF-8"))
	Root := _MR_GetManifestRoot(), Key := "inert_layout_fixture"
	Present := Root.Has(Key), Previous := Present ? Root[Key] : false
	try {
		Root[Key] := Corpus["rows"]
		Body.Call(Key, Corpus, Root)
	} finally {
		if Present
			Root[Key] := Previous
		else
			Root.Delete(Key)
	}
}

/** Captures each genuine translation owner without cloning its cache identity. */
_MM_HardwareLocaleState() {
	global _I18nLocale, _I18nCache, _I18nCacheLoaded, _I18nActiveCacheIdentity, _I18nMissWarned
	global _I18nCacheEn, _I18nCacheEnLoaded, _I18nCacheFr, _I18nCacheFrLoaded
	global _I18nFallbacksWarmed, _I18nFlagExistsCache, _I18nConfiguredLocale
	return [_I18nLocale, _I18nCache, _I18nCacheLoaded, _I18nActiveCacheIdentity, _I18nMissWarned,
		_I18nCacheEn, _I18nCacheEnLoaded, _I18nCacheFr, _I18nCacheFrLoaded,
		_I18nFallbacksWarmed, _I18nFlagExistsCache, _I18nConfiguredLocale]
}

/** Restores the exact translation objects and flags retained before the fixture. */
_MM_RestoreHardwareLocale(State) {
	global _I18nLocale, _I18nCache, _I18nCacheLoaded, _I18nActiveCacheIdentity, _I18nMissWarned
	global _I18nCacheEn, _I18nCacheEnLoaded, _I18nCacheFr, _I18nCacheFrLoaded
	global _I18nFallbacksWarmed, _I18nFlagExistsCache, _I18nConfiguredLocale
	_I18nLocale := State[1]
	_I18nCache := State[2], _I18nCacheLoaded := State[3], _I18nActiveCacheIdentity := State[4]
	_I18nMissWarned := State[5]
	_I18nCacheEn := State[6], _I18nCacheEnLoaded := State[7]
	_I18nCacheFr := State[8], _I18nCacheFrLoaded := State[9]
	_I18nFallbacksWarmed := State[10], _I18nFlagExistsCache := State[11]
	_I18nConfiguredLocale := State[12]
}

/**
 * Loads the real locale while detached caches protect the preceding test cohort.
 * Kept with its one caller when the model selector page retired the hardware
 * boundary tests that also used it.
 */
_MM_WithHardwareLocale(Code, Body) {
	global _I18nCache, _I18nCacheLoaded, _I18nActiveCacheIdentity, _I18nMissWarned
	global _I18nCacheEn, _I18nCacheEnLoaded, _I18nCacheFr, _I18nCacheFrLoaded
	global _I18nFallbacksWarmed, _I18nFlagExistsCache
	Saved := _MM_HardwareLocaleState()
	try {
		_I18nCache := Map(), _I18nCacheLoaded := false, _I18nActiveCacheIdentity := false
		_I18nMissWarned := Map()
		_I18nCacheEn := Map(), _I18nCacheEnLoaded := false
		_I18nCacheFr := Map(), _I18nCacheFrLoaded := false
		_I18nFallbacksWarmed := false, _I18nFlagExistsCache := Map()
		I18nInit(Map("script", Map("locale", Code)))
		I18nPreload()
		AssertEqual(Code, I18nGetLocale(), "the real locale owner acknowledges this fixture")
		AssertTrue(_I18nCacheLoaded, "the actual locale file must load before menu construction")
		return Body.Call()
	} finally {
		_MM_RestoreHardwareLocale(Saved)
	}
}

; I18nInit also records the configured locale. Left behind, it made every full
; save of a later test write locale = "fr": nine snapshot tests failed once the
; two files ran in one process (found under Wine; the CI splits them).
_MM_HardwareLocaleLeavesNoChoice() {
	Before := I18nConfiguredLocale()
	Other := Before == "fr" ? "en" : "fr"
	_MM_WithHardwareLocale(Other, () => AssertEqual(Other, I18nConfiguredLocale(), "the fixture configures its locale"))
	AssertEqual(Before, I18nConfiguredLocale(), "the fixture restores the configured locale it found")
}
Test("inert caption layout: the locale fixture restores the configured locale (fixture-configured-locale)",
	_MM_HardwareLocaleLeavesNoChoice)

_MM_CaptionLayoutRows() {
	for Code in ["en", "fr"]
		_MM_WithHardwareLocale(Code, _MM_WithCaptionLayout.Bind(_MM_CaptionLayoutRowsBody.Bind(Code)))
}

_MM_CaptionLayoutRowsBody(Code, Key, Corpus, Root) {
	Rows := MenuRenderer_TemplateRows(Key, Map(), Map("native_detail", (*) => Corpus["value"]), Map())
	AssertTrue(Rows is Array)
	AssertEqual(2, Rows.Length)
	AssertEqual(Corpus["expected"][Code][1], Rows[1]["label"], "independent whole English/French prefix image")
	AssertEqual(Corpus["expected"][Code][2], Rows[2]["label"], "independent whole English/French suffix image")
	Native := Menu(), OriginalHandle := Native.Handle
	try {
		AssertEqual(2, MenuRenderer_AppendTemplate(Native, Key, Map(), Map("native_detail", (*) => Corpus["value"]), Map()))
		AssertEqual(OriginalHandle, Native.Handle)
		AssertEqual(2, TrayMenuItemCount(Native))
		AssertEqual(StrReplace(Rows[1]["label"], "&", "&&"), _MUR_LabelAt(Native, 0))
		AssertEqual(StrReplace(Rows[2]["label"], "&", "&&"), _MUR_LabelAt(Native, 1))
		loop 2 {
			State := DllCall("GetMenuState", "ptr", Native.Handle, "uint", A_Index - 1, "uint", 0x400, "uint")
			Assert(State != 0xFFFFFFFF, "the actual native flags receipt succeeds before disabled-bit inspection")
			Assert((State & 0x3) != 0, "the actual native label stays inert and greyed")
		}
	} finally {
		Native.Delete()
		MenuDispatcher_PruneMenu(Native)
	}
}
Test("inert caption layout: exact translated affixes, literal value, real disabled native Menu", _MM_CaptionLayoutRows)

_MM_CaptionLayoutRefusals() {
	_MM_WithCaptionLayout(_MM_CaptionLayoutRefusalsBody)
}

_MM_CaptionLayoutRefusalsBody(Key, Corpus, Root) {
	Calls := Map("getters", 0)
	Getters := Map("native_detail", _MM_LayoutRead.Bind(Calls, Corpus["value"]))
	for Mutation in [Map("caption_layout", "infix"), Map("caption_layout", 7), Map("caption_joiner", 7),
		Map("caption_joiner", "`n"), Map("type", "section_header"), Map("i18n", "future.unowned_caption"),
		Map("i18n", "menu.llm.hw_header")] {
		Root[Key] := [Corpus["rows"][1].Clone()]
		for Field, Value in Mutation
			Root[Key][1][Field] := Value
		AssertFalse(MenuRenderer_TemplateRows(Key, Map(), Getters, Map()))
		AssertEqual(0, Calls["getters"], "malformed metadata refuses before native getter work")
	}
	Root[Key] := Corpus["rows"]
	AssertFalse(MenuRenderer_TemplateRows(Key, Map(), Map(), Map()))
	AssertFalse(MenuRenderer_TemplateRows(Key, Map(), Map("native_detail", (*) => false), Map()))
	AssertFalse(MenuRenderer_TemplateRows(Key, Map(), Map("native_detail", (*) => 7), Map()))
	AssertFalse(MenuRenderer_TemplateRows(Key, Map(), Map("native_detail", (*) => Map()), Map()))
	AssertTrue(MenuRenderer_TemplateRows(Key, Map(), Getters, Map()) is Array)
	AssertEqual(2, Calls["getters"], "same genuine declaration repair restores the two readers")
}

_MM_LayoutRead(Calls, Value, *) {
	Calls["getters"] += 1
	return Value
}
Test("inert caption layout: malformed declaration and invalid native receipts refuse, exact repair", _MM_CaptionLayoutRefusals)

; The complete declared append leaves the native destination and leading separator intact.
_MM_AppendTemplateAdmitsWholeTreeBeforeDrawing() {
	global _MenuDispatchCallbacks
	Native := Menu(), FirstChild := false, Released := Map(), Calls := Map("actions", 0, "foreign", 0)
	Callback := (*) => Calls["actions"] += 1
	First := Map("label", "Hand original child", "action", Callback, "checked", true)
	Children := [First]
	; A separator then one group, the shape of the retired personal frame: the
	; probe is declared for this test alone and removed after it.
	Root := _MM_GetManifestRoot()
	Assert(!Root.Has("probe_append_frame"), "the probe template is this test's own")
	Root["probe_append_frame"] := [Map("type", "---", "platforms", ["ahk"], "unavailable", "hide"),
		Map("type", "group", "id", "probe_append_group", "i18n", "menu.shortcuts.personal",
			"platforms", ["ahk"], "unavailable", "hide")]
	try {
		OriginalHandle := Native.Handle
		AssertEqual(1, RegisterMenuItem(Native, "Existing owned destination", Callback))
		AssertEqual(1, MenuRenderer_AppendTemplate(Native, "probe_append_frame", Map(), Map(),
			Map("probe_append_group", Children)))
		AssertEqual(OriginalHandle, Native.Handle, "the declared append keeps the exact native object")
		AssertEqual(3, DllCall("GetMenuItemCount", "ptr", Native.Handle, "int"))
		AssertEqual("Existing owned destination", _MUR_LabelAt(Native, 0))
		AssertTrue(TrayMenuIsSeparatorAt(Native, 1), "existing leading-separator semantics remain literal")
		FirstChild := MenuFromHandle(DllCall("GetSubMenu", "ptr", Native.Handle, "int", 2, "ptr"))
		ChildId := DllCall("GetMenuItemID", "ptr", FirstChild.Handle, "int", 0, "uint")
		Assert(_MenuDispatchCallbacks.Has(ChildId) && _MenuDispatchCallbacks[ChildId] == Callback,
			"the existing generic dispatcher retains the exact native command")
		ChildState := DllCall("GetMenuState", "ptr", FirstChild.Handle, "uint", 0, "uint", 0x400, "uint")
		Assert(ChildState != 0xFFFFFFFF, "the actual checked child flags receipt succeeds before bit inspection")
		Assert((ChildState & 0x8) != 0, "the exact supplied checked state reaches the native child")
		AssertEqual(0, Calls["actions"], "admission and drawing do not execute child commands")
		Before := DllCall("GetMenuItemCount", "ptr", Native.Handle, "int")
		AssertEqual(0, MenuRenderer_AppendTemplate(Native, "probe_append_frame", Map(), Map(),
			Map("probe_append_group", [First, false])), "later malformed child cannot publish earlier siblings")
		AssertEqual(Before, DllCall("GetMenuItemCount", "ptr", Native.Handle, "int"))
		AssertEqual(0, MenuRenderer_AppendTemplate(Native, "missing_shortcut_template", Map(), Map(), Map()))
		AssertEqual(Before, DllCall("GetMenuItemCount", "ptr", Native.Handle, "int"))
		Cyclic := [], Nested := Map("label", "Cyclic", "items", Cyclic)
		Cyclic.Push(Nested)
		AssertEqual(0, MenuRenderer_AppendTemplate(Native, "probe_append_frame", Map(), Map(),
			Map("probe_append_group", Cyclic)))
		AssertEqual(Before, DllCall("GetMenuItemCount", "ptr", Native.Handle, "int"))
		NamedChildren := [First]
		NamedChildren.DefineProp("Length", {Get: _MM_ForeignTemplateRead.Bind(Calls)})
		AssertEqual(0, MenuRenderer_AppendTemplate(Native, "probe_append_frame", Map(), Map(),
			Map("probe_append_group", NamedChildren)))
		NamedRow := Map("label", "Unadmitted row")
		NamedRow.DefineProp("Has", {Get: _MM_ForeignTemplateRead.Bind(Calls)})
		AssertEqual(0, MenuRenderer_AppendTemplate(Native, "probe_append_frame", Map(), Map(),
			Map("probe_append_group", [NamedRow])))
		AssertEqual(0, Calls["foreign"], "intrinsic admission never invokes foreign container hooks")
		AssertEqual(Before, DllCall("GetMenuItemCount", "ptr", Native.Handle, "int"))
		AssertEqual(0, Calls["actions"])
		AssertEqual(1, MenuRenderer_AppendTemplate(Native, "probe_append_frame", Map(), Map(),
			Map("probe_append_group", Children)), "same current declared data repairs the refusal")
		AssertEqual(Before + 1, DllCall("GetMenuItemCount", "ptr", Native.Handle, "int"),
			"the original native duplicate-label update replaces the group while adding its separator")
		_MenuDispatchCallbacks[ChildId].Call()
		AssertEqual(1, Calls["actions"], "the genuine retained dispatcher invokes only the original child callback")
	} finally {
		Root.Delete("probe_append_frame")
		if FirstChild is Menu
			_CTC_ReleaseMenu(FirstChild, Released)
		_CTC_ReleaseMenu(Native, Released)
	}
}

_MM_ForeignTemplateRead(Calls, *) {
	Calls["foreign"] += 1
	throw Error("foreign native container property must not be read")
}
Test("shortcut template: complete native admission, same handle and leading separators", _MM_AppendTemplateAdmitsWholeTreeBeforeDrawing)

; The `dynamic` type is retired (2026-10-31): the menu compiler refuses it, and
; a stale one reaching the renderer is an unknown type. It is drawn as nothing
; and never handed to a handler registered under its id, so no driver code can
; place a row through it again; the declared rows around it are unaffected.
_MM_RetiredDynamicRowIsNotDispatched() {
	static KEY := "_test_retired_dynamic_menu"
	Root := _MR_GetManifestRoot()
	Root[KEY] := [Map("type", "command", "id", "dyn_before", "i18n", "menu.llm.trigger_menu_title", "platforms", ["ahk"]),
		Map("type", "dynamic", "id", "dyn_rows", "platforms", ["ahk"]),
		Map("type", "command", "id", "dyn_after", "i18n", "menu.llm.generation_menu_title", "platforms", ["ahk"])]
	Commands := Map("dyn_before", (*) => 0, "dyn_after", (*) => 0)
	Seen := []
	Rows := (Target, Category) => (Seen.Push(Target), [Map("label", "Returned row " . Category)])
	Rendered := 0
	try {
		Rendered := MenuRenderer_Build(KEY, "Probe", Map("dyn_rows", Rows), "", "", Commands)
		AssertEqual(0, Seen.Length, "a retired dynamic row is never handed to a handler")
		AssertEqual(2, TrayMenuItemCount(Rendered), "only the two declared commands are drawn")
	} finally {
		Root.Delete(KEY)
		if Rendered is Menu
			_CTC_ReleaseMenu(Rendered)
	}
}
Test("manifest_menu: a retired dynamic row is not dispatched to a handler (menu-no-dynamic)",
	_MM_RetiredDynamicRowIsNotDispatched)
