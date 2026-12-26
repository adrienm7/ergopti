; tests/unit/hotstrings/engine/catalogue/files/test_moved_choices.ahk

; ==============================================================================
; MODULE: Words of a Refused Settings Move
; DESCRIPTION:
; The choices of the former « caps » section move to other sections. When the
; move cannot be proved whole, the file stays as it is and the user reads the
; exact reason; the same goes for a category symbol that cannot be shown.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Reasons =======
; ==========================
; ==========================

_MVC_Reasons() {
	Wanted := Map("hotstrings", Map("autocorrection", Map("a", Map("enabled", true))))
	AssertExact("Common autocorrection override migration is unacknowledged; requested common families were not activated.",
		_COM_WithAdmission(false, () => HotstringsCommonAdmissionRefusal(Wanted)))
	AssertExact("", _COM_WithAdmission(-1, HotstringsCommonOverrideAdmitted))
	for Value in ["0", ""]
		AssertExact("", _COM_WithAdmission(Value, () => HotstringsCommonAdmissionRefusal(Wanted) . _COM_Refusal(() => HotstringsCommonRequireAdmission("autocorrection", true))), "only a clear refusal refuses")
	Logged := []
	_HUI_With([[LoggerWarn, (Tag, Text, Values*) => Logged.Push(Tag . ": " . Format(Text, Values*))], [HotstringCategoryLogName, (Name) => "<" . Name . ">"]],
		() => HotstringCategoryGlyphLogRejected("mine", { Rejected: Map("glyph", "too long", "glyph_name_key", Map()) }))
	End := ", which is not one visible symbol or not an i18n key; its preview shows the default instead."
	AssertExact("HotstringsConfig: Category '<mine>' declares glyph = 'too long'" . End . " | HotstringsConfig: Category '<mine>' declares glyph_name_key = 'Map'" . End, _PRS_Take(Logged))
}
Test("moved choices: a refusal names what is off and why (moved-choices)", _MVC_Reasons)

; A rewritten file that does not say the same thing is not used.
_MVC_Unproved() {
	Source := "[autocorrection.caps]`ndelay = 0.3`n"
	Plan() => _EXP_Answer(() => HotstringsCommonOverridePlan(Source, _COM_Operations()))
	AssertExact("Error: Common override migration does not read back as its candidate model.", _HUI_With([[ConfigMigrateSameModel, (*) => 0]], Plan))
	AssertContains(_EXP_WithPorts(Map(_ConfigMigrateRenderRecords, (*) => Map("content", "[broken")), Plan), "ValueError: ")
	AssertExact("current", _HUI_With([[ConfigMigrateSameModel, (*) => 1]], () => HotstringsCommonOverridePlan(Source, _COM_Operations()))["outcome"])
}
Test("moved choices: a rewritten file is read again before it is used (moved-choices)", _MVC_Unproved)

_MVC_Logged() {
	Former := "[autocorrection.caps]`ndelay = 0.3`n"
	Seen := _COM_Migrate(Former, "disk full")
	AssertExact("Common autocorrection override migration refused: Common hotstring override migration publication refused: disk full", _PRS_Take(Seen.log))
	Calls := []
	Body(File, Logged) {
		Publish(Target, Candidate, Source) => (Calls.Push((Target == File) . (Source == Former) . (Candidate != Former)), "")
		AssertTrue(_HUI_With([[_ConfigMigratePublish, Publish]], () => _COM_WithAdmission(-1, () => HotstringsCommonOverrideMigrate(File))) == true)
		AssertExact("111", _HUI_Join(Calls), "the driver's own rewrite is given the same three texts")
	}
	_ORL_With("", (File, Logged) => (_ORL_Write(File, Former), Body(File, Logged)))
}
Test("moved choices: a failed rewrite is logged with its cause (moved-choices)", _MVC_Logged)
