; tests/meta/settings/persistence/test_typed_foreign_producers.ahk

; ==============================================================================
; MODULE: Foreign Configuration Boolean Producer Guards
; DESCRIPTION:
; Foreign category gates have no manifest type. Their producers must explicitly
; retain Boolean intent. These guards cover live-engine paths without invoking
; their side effects; unit tests separately prove sentinel rendering.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================================
; =========================================
; ======= 1/ Foreign Type Ownership =======
; =========================================
; =========================================

_CTFP_CategoryProducersRetainBooleanIntent() {
	Builder := _StripFullLineComments(_DriverFuncBody("_ConfigBuildCategoryIntentPlan"))
	Collector := _StripFullLineComments(_DriverFuncBody("_ConfigCollectFullSaveUpdates"))
	Assert(Builder != "" && Collector != "", "both category persistence producers must exist")
	Assert(InStr(Builder, '_ConfigSparseOperation("category_enabled",') > 0,
		"category writes use the canonical sparse baseline before typed serialization")
	Assert(RegExMatch(Collector, 'Section:\s*"category_enabled"[^\r\n]+Value:\s*TOML_Bool\(') > 0,
		"full-save category values retain Boolean intent until sparse normalization")
	for Name in ["ToggleCategoryAllSections", "HS_TogglePersonalAllSections"] {
		Body := _DriverFuncBody(Name)
		Assert(Body != "" && InStr(Body, "_ConfigCommitHotstringIntent(") > 0,
			"section selection must use its independent transaction: " . Name)
	}
	; A category submenu's « check all » switches that category's own gate, as
	; the shared category scope does (its tick is unclickable), and a language
	; switch sets the gate of every category it holds (bulk_scope_vectors
	; « enable-language »). The dynamic and personal selections and the
	; Hotstrings master are never written.
	Sections := _StripFullLineComments(_DriverFuncBody("_ConfigBuildHotstringIntentPlan"))
	Assert(Sections != "", "the section selection builder must exist")
	Assert(StrSplit(Sections, '"category_enabled"').Length == 2
		&& InStr(Sections, '_ConfigSparseOperation("category_enabled", _CategoryEnabledKey(Gate), Bool)') > 0,
		"selecting children writes only the selected category gates")
	CategoryAt := InStr(Sections, 'case "category":')
	DynamicAt := InStr(Sections, 'case "dynamic":')
	LanguageAt := InStr(Sections, 'case "language":')
	PersonalAt := InStr(Sections, 'case "personal":')
	Assert(CategoryAt > 0 && CategoryAt < DynamicAt && DynamicAt < LanguageAt && LanguageAt < PersonalAt,
		"the selection kinds keep their order")
	; FlippedGates.Push records a gate already named; it names none itself.
	GateNames := 0, At := 1
	while At := RegExMatch(Sections, "(?<![A-Za-z_])Gates\.Push\(", , At)
		GateNames += 1, At += 1
	Assert(GateNames == 2, "exactly the category and the language selections name gates")
	OwnGate := InStr(Sections, "Gates.Push(Selector)")
	Assert(OwnGate > CategoryAt && OwnGate < DynamicAt,
		"the category selection names its own gate")
	PackGates := InStr(Sections, 'Gates.Push(Category["v1"])')
	Assert(PackGates > LanguageAt && PackGates < PersonalAt,
		"the language selection names the gate of each of its categories")
}
Test("config: every category producer retains foreign Boolean intent "
	. "(config-typed-foreign-categories)", _CTFP_CategoryProducersRetainBooleanIntent)
