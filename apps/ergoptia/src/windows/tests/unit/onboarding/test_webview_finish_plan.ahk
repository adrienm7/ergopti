; tests/unit/onboarding/test_webview_finish_plan.ahk

; ==============================================================================
; MODULE: Onboarding Finish Plan Tests
; DESCRIPTION:
; Which answer of the wizard's last page is refused first, what the refusal says
; when several are wrong, and what each reader is asked when a field is absent.
;
; FEATURES & RATIONALE:
; 1. The readers of the answers are replaced by ones that record their question,
;    so the plan is seen apart from the catalogue it validates against.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

; Asks for the plan of Answers with readers that answer Rows and Keys.
; @returns {Object} The plan, and what each reader was asked, in order.
_OWF_Plan(Answers, Rows, Keys) {
	Asked := [], Seams := _TXM_Seams()
	Reader(Name, Answer) => (Given*) => (Asked.Push(Name . "=" . Type(Given[Given.Length]) . ":" . Given[Given.Length]), Answer)
	try {
		Seams.Stub(OnboardingCatalogue, (*) => "catalogue")
		Seams.Stub(_OnbWeb_LocaleShipped, Reader("locale", true))
		Seams.Stub(OnboardingAnswerRows, Reader("rows", Rows))
		Seams.Stub(OnboardingTapHoldKeys, Reader("keys", Keys))
		Seams.Stub(_OnboardingIsBoolean, Reader("import", true))
		Plan := _OnbWeb_FinishPlan(Answers)
	} finally Seams.Restore()
	return { plan: Plan, asked: _PEO_Join(Asked) }
}





; ==========================
; ==========================
; ======= 2/ Answers =======
; ==========================
; ==========================

_OWF_Absent() {
	Rows := ["row"], Keys := ["caps"]
	Seen := _OWF_Plan(Map(), Rows, Keys)
	AssertEqual("locale=String:`nrows=String:`nkeys=String:`nimport=String:`n", Seen.asked,
		"an absent answer reaches its reader as an empty one")
	AssertTrue(Seen.plan is Map, "each reader accepted")
	AssertEqual("", Seen.plan["config_dir"], "no folder is the default folder")
	AssertTrue(Seen.plan["rows"] == Rows && Seen.plan["tap_hold_keys"] == Keys)
}
Test("onboarding finish plan: an absent answer is read as empty (onboarding-page)", _OWF_Absent)

_OWF_FirstRefusal() {
	Seen := _OWF_Plan(Map("operations", "given"), "the rows are wrong", "the keys are wrong")
	AssertEqual("the rows are wrong", Seen.plan, "the first reader that refuses gives the reason")
	AssertEqual("locale=String:`nrows=String:given`n", Seen.asked, "and nothing after it is read")
	Seen := _OWF_Plan(Map("operations", "given"), [], "the keys are wrong")
	AssertEqual("the keys are wrong", Seen.plan)
	AssertEqual("locale=String:`nrows=String:given`nkeys=String:given`n", Seen.asked)
}
Test("onboarding finish plan: the first refusal is the one told (onboarding-page)", _OWF_FirstRefusal)
