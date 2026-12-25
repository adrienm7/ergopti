; tests/unit/metrics/engine/apps/test_category_vocabulary.ahk

; ==============================================================================
; MODULE: Application Category Vocabulary Tests
; DESCRIPTION:
; What the driver ships for the applications it knows: each under the name Windows
; gives it, in a category the dashboard shows; and the store it refused to read.
; ==============================================================================

#Requires AutoHotkey v2.0

_KCV_Shipped() {
	Known := Map("productive", 0, "communication", 0, "neutral", 0, "distracting", 0)
	for Name, Label in KLAppCatConst.DEFAULTS {
		AssertTrue(RegExMatch(Name, "^[a-z0-9_.+ -]*[a-z0-9_+]\.exe$") > 0, "<" . Name . "> is a program in lower case")
		AssertTrue(Known.Has(Label), Name . " is <" . Label . ">")
		Known[Label] += 1
	}
	for Label, Count in Known
		AssertTrue(Count > 0, Label . " has its programs")
	for Name, Label in Map("winword.exe", "productive", "slack.exe", "communication", "explorer.exe", "neutral", "steam.exe", "distracting", "seen.exe", "unknown")
		AssertEqual(Label, _KL_AppCat_ShippedLabel(Name), Name)
}
Test("App category vocabulary: each known program has a category of the dashboard (category-vocabulary)", _KCV_Shipped)

_KCV_Refused() {
	Model := _KL_AppCat_RefusedModel("text", "path")
	Text := ""
	for Name, Value in Model
		Text .= Name . "=" . (Value is Map ? "{" . Value.Count . "}" : Value) . " "
	AssertEqual("categories={0} original_keys={0} path=path refused=1 source=text versioned=0 ", Text)
	Record := _KL_AppCat_NewRecord("x")
	AssertEqual("2 x 0", Record.Count . " " . Record["type"] . " " . Record["score"])
}
Test("App category vocabulary: a refused store holds nothing (category-refused)", _KCV_Refused)
