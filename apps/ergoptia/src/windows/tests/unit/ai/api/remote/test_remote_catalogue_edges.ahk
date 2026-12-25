; tests/unit/ai/api/remote/test_remote_catalogue_edges.ahk

; ==============================================================================
; MODULE: Remote Catalogue Edges (Windows)
; DESCRIPTION:
; What one broken section of the provider catalogues costs: that section, and
; nothing else. The fixtures are those of test_remote_catalog_refusals.ahk.
;
; ROOT CAUSE ENCODED:
; A section read before its fields are checked raises, and the raise takes the
; whole remote backend away for a test button nobody pressed.
; ==============================================================================

#Requires AutoHotkey v2.0

; A catalogue of one provider, with this decisions_test.
_RCE_WithDecisions(Section) {
	return '{"provider_order": ["p"], "providers": {"p": ' . _RCR_Descriptor() . '}, "model_prices": {}, "decisions_test": ' . Section . "}"
}

_RCE_DecisionsTest() {
	Question := '"q": {"type": "choice", "instructions": "I"}'
	for Row in [
		['{"questions": {' . Question . '}}', "no state"],
		['{"state": "", "questions": {' . Question . '}}', "an empty state"],
		['{"state": 5, "questions": {' . Question . '}}', "a state that is no text"],
		['{"state": "S"}', "no question"],
		['{"state": "S", "questions": {}}', "an empty list of questions"],
		['{"state": "S", "questions": {"q": {"instructions": "I"}}}', "a question without a type"],
		['{"state": "S", "questions": {"q": {"type": "choice"}}}', "a question without instructions"],
		['{"state": "S", "questions": {"q": {"type": "choice", "instructions": ""}}}', "empty instructions"],
	] {
		Result := _RCR_Load(_RCE_WithDecisions(Row[1]))
		AssertEqual("", Result["thrown"], Row[2] . ": the load goes on")
		AssertTrue(Result["providers"].Has("p"), Row[2] . ": the provider is kept")
		AssertTrue(_RCR_Logged(Result, "decisions_test section missing or invalid"), Row[2] . ": the log says what is off")
	}
	Result := _RCR_Load(_RCE_WithDecisions('{"state": "S", "questions": {' . Question . "}}"))
	AssertFalse(_RCR_Logged(Result, "decisions_test section missing or invalid"), "a whole section is taken")
}
Test("remote catalogue: a broken decisions test turns off that test alone", _RCE_DecisionsTest)
