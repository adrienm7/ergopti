; tests/unit/metrics/engine/apps/test_category_records.ahk

; ==============================================================================
; MODULE: App Category Record Tests
; DESCRIPTION:
; What the category file may hold and what each edit of it changes: a record is a
; label and a score, a wrong one is refused before anything moves, and the file
; written is the one read back.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/category_home.ahk

_KCR_Store(Apps, Head := '"schema":"ergopti.app_categories","version":1') => '{' . Head . ',"apps":' . Apps . '}'

_KCR_Refuses(Kind, Reason, Callback) {
	Failure := 0
	try Callback.Call()
	catch Any as Err
		Failure := Err
	AssertTrue(Failure is Kind, Reason . ": got " . (Failure is Error ? Failure.Message : "no refusal"))
	AssertContains(Failure.Message, Reason)
}

; Every application the driver ships is a program with one of the four labels.
_KCR_Shipped() {
	Labels := Map("productive", 0, "communication", 0, "neutral", 0, "distracting", 0)
	for Name, Label in KLAppCatConst.DEFAULTS {
		AssertTrue(RegExMatch(Name, "^[a-z0-9][^A-Z]*\.exe$") > 0, "<" . Name . "> is a program name in lower case")
		AssertTrue(Labels.Has(Label), Name . " has the label <" . Label . ">")
		Labels[Label] += 1
		AssertEqual(Label, _KL_AppCat_ShippedLabel(Name))
	}
	for Label, Count in Labels
		AssertTrue(Count > 0, Label . " is used")
	AssertEqual("unknown", _KL_AppCat_ShippedLabel("nobody.exe"))
}
Test("App category records: each shipped application is a program with a label (category-records)", _KCR_Shipped)

_KCR_Decodes() {
	Model := _KL_AppCat_DecodeStore(Chr(0xFEFF) . _KCR_Store('{"Code.exe":{"type":"mine","score":-2,"note":1}}'), "p")
	AssertEqual("p", Model["path"])
	AssertTrue(Model["versioned"])
	AssertFalse(Model["refused"])
	AssertEqual(1, Model["categories"].Count)
	AssertEqual("mine", Model["categories"]["code.exe"]["type"])
	AssertEqual(-2, Model["categories"]["code.exe"]["score"])
	AssertEqual(2, Model["categories"]["code.exe"].Count, "a record holds a label and a score")
	AssertEqual("Code.exe", Model["original_keys"]["code.exe"])
	Model := _KL_AppCat_DecodeStore('{"a.exe":{"type":"x","score":2},"schema":{"type":"y","score":0}}')
	AssertFalse(Model["versioned"])
	AssertEqual("y", Model["categories"]["schema"]["type"], "an application may be named schema")
	AssertEqual("", Model["path"])
	AssertEqual(0, _KL_AppCat_DecodeStore("{}")["categories"].Count)
}
Test("App category records: a store reads back as records (category-records)", _KCR_Decodes)

_KCR_RefusedStores() {
	Schema := '"schema":"ergopti.app_categories"'
	Cases := [
		[TypeError, "require a JSON object", "[]"],
		[ValueError, "Unsupported app category store version", "{" . Schema . ',"apps":{}}'],
		[TypeError, "require an apps object", "{" . Schema . ',"version":1}'],
		[TypeError, "require an apps object", _KCR_Store("[]")],
		[TypeError, "nonempty process name", _KCR_Store('{"":{"type":"x","score":0}}')],
		[ValueError, "distinct case-insensitive", _KCR_Store('{"A":{"type":"x","score":0},"a":{"type":"x","score":0}}')],
		[KLAppCatFlatFormError, "'a.exe' is a flat string", _KCR_Store('{"a.exe":"x"}')],
		[TypeError, "Invalid app category entry", _KCR_Store('{"a.exe":3}')]]
	for Version in ["2", '"1"', "true", "1.0"]
		Cases.Push([ValueError, "Unsupported app category store version", _KCR_Store("{}", Schema . ',"version":' . Version)])
	for Record in ['{"score":0}', '{"type":"x"}', '{"type":" \t","score":0}', '{"type":3,"score":0}',
		'{"type":"x","score":"1"}', '{"type":"x","score":true}', '{"type":"x","score":3}', '{"type":"x","score":-2.5}']
		Cases.Push([ValueError, "a label and a finite score", _KCR_Store('{"a.exe":' . Record . '}')])
	for Case_ in Cases
		_KCR_Refuses(Case_[1], Case_[2], _KL_AppCat_DecodeStore.Bind(Case_[3]))
}
Test("App category records: a store that says something else is refused (category-records)", _KCR_RefusedStores)

_KCR_Edits() {
	Records := Map("a.exe", Map("type", "x", "score", 1), "b.exe", Map("type", "X", "score", 2),
		"c.exe", Map("type", "x", "score", 0))
	for Bad in [["", "x", 0], [5, "x", 0], ["a.exe", " ", 0], ["a.exe", "x", 2.5], ["a.exe", "x", "high"]]
		_KCR_Refuses(ValueError, "a name, a label and a score in range", _KL_AppCat_SetRecord.Bind(Records, Bad*))
	AssertEqual("x", Records["a.exe"]["type"])
	_KL_AppCat_SetRecord(Records, "D.EXE", "z", -2)
	AssertEqual("z", Records["d.exe"]["type"])
	AssertEqual(-2, Records["d.exe"]["score"])
	_KCR_Refuses(ValueError, "nonblank string", _KL_AppCat_RenameCategory.Bind(Records, "x", "`t"))
	AssertEqual(2, _KL_AppCat_RenameCategory(Records, "x", "work"))
	AssertEqual("work", Records["a.exe"]["type"])
	AssertEqual(1, Records["a.exe"]["score"], "a new name keeps the score")
	AssertEqual("X", Records["b.exe"]["type"], "names are compared exactly")
	AssertEqual(0, _KL_AppCat_RenameCategory(Records, "nobody", "work"))
}
Test("App category records: an edit changes one label or score, and a rename every holder (category-records)", _KCR_Edits)

_KCR_Imports() {
	Records := Map("a.exe", Map("type", "mine", "score", 1))
	Good := Map("type", "x", "score", 2)
	for Bad in [Map("", Good), Map(5, Good), Map("b.exe", "x"), Map("b.exe", Map("type", "x")),
		Map("b.exe", Map("score", 1)), Map("b.exe", Map("type", "", "score", 1)),
		Map("b.exe", Map("type", "x", "score", 9)), Map("0.exe", Good, "b.exe", 1)] {
		_KCR_Refuses(ValueError, "An imported app category requires", _KL_AppCat_ImportMissing.Bind(Records, Bad))
		AssertEqual(1, Records.Count, "one wrong entry imports none")
	}
	AssertEqual(1, _KL_AppCat_ImportMissing(Records, Map("A.exe", Good, "B.exe", Good)))
	AssertEqual("mine", Records["a.exe"]["type"], "an entry already there is newer")
	AssertEqual("x", Records["b.exe"]["type"])
	AssertEqual(2, Records["b.exe"]["score"])
	AssertEqual(0, _KL_AppCat_ImportMissing(Records, Map("b.exe", Good)))
}
Test("App category records: an import adds what is missing and nothing else (category-records)", _KCR_Imports)

_KCR_Writes() {
	Records := Map("b.exe", Map("type", 'q"', "score", 0), "a.exe", Map("type", "é", "score", -1))
	Expected := _KCR_Store('{"a.exe":{"type":"é","score":-1},"b.exe":{"type":"q\"","score":0}}')
	AssertEqual(Expected, _KL_AppCat_RenderStore(Records))
	Model := Map("original_keys", Map("b.exe", "B.exe"))
	AssertEqual(StrReplace(Expected, '"b.exe"', '"B.exe"'), _KL_AppCat_RenderStore(Records, Model))
	AssertEqual(_KCR_Store("{}"), _KL_AppCat_RenderStore(Map()))
}
Test("App category records: the file is written in the order of the names (category-records)", _KCR_Writes)

_KCR_Projection() {
	Model := Map("categories", Map("code.exe", Map("type", "productive", "score", 0),
		"slack.exe", Map("type", "communication", "score", 1), "new.exe", Map("type", "unknown", "score", 0),
		"excel.exe", Map("type", "leisure", "score", 0)))
	Out := _KL_AppCat_ProjectStore(Model, ["Code.exe", "Slack.exe", "new.exe", "excel.exe", "absent.exe"])
	AssertEqual(2, Out.Count, "only what the user changed overrides the history")
	AssertEqual("communication", Out["Slack.exe"]["type"], "the name is the one the history holds")
	AssertEqual(1, Out["Slack.exe"]["score"])
	AssertEqual("leisure", Out["excel.exe"]["type"])
	Model["categories"]["new.exe"] := Map("type", "Unknown", "score", 0)
	AssertEqual(1, _KL_AppCat_ProjectStore(Model, ["new.exe"]).Count)
}
Test("App category records: a record the user never edited changes no history (category-records)", _KCR_Projection)

_KCR_Compares() {
	One := Map("type", "x", "score", 1)
	AssertTrue(_KL_AppCat_MapsEqual(Map("a", One), Map("a", One)))
	AssertFalse(_KL_AppCat_MapsEqual(Map("a", One), Map("a", One.Clone())), "another record is another edit")
	AssertFalse(_KL_AppCat_MapsEqual(Map("a", One), Map("b", One)))
	AssertFalse(_KL_AppCat_MapsEqual(Map("a", One), Map("a", One, "b", One)))
	AssertFalse(_KL_AppCat_MapsEqual(Map("a", One, "b", One), Map("a", One)))
	AssertFalse(_KL_AppCat_MapsEqual(Map("a", 1), Map("a", "1")))
	New := Map("type", "unknown", "score", 0)
	AssertTrue(_KL_AppCat_IsDiscovery("new.exe", New, 0))
	AssertTrue(_KL_AppCat_IsDiscovery("new.exe", New, Map("categories", Map())))
	AssertFalse(_KL_AppCat_IsDiscovery("new.exe", New, Map("categories", Map("new.exe", New))))
	AssertFalse(_KL_AppCat_IsDiscovery("code.exe", New, 0), "a shipped application is no discovery")
	AssertFalse(_KL_AppCat_IsDiscovery("new.exe", Map("type", "unknown", "score", 1), 0))
	AssertFalse(_KL_AppCat_IsDiscovery("new.exe", Map("type", "mine", "score", 0), 0))
	Model := _KL_AppCat_RefusedModel("text", "p")
	AssertEqual("p", Model["path"])
	AssertEqual("text", Model["source"])
	AssertTrue(Model["refused"])
	AssertFalse(Model["versioned"])
	AssertEqual(0, Model["categories"].Count + Model["original_keys"].Count)
}
Test("App category records: an edit and a discovery are told apart (category-records)", _KCR_Compares)

_KCR_Sorts() {
	for Case_ in [["", ""], ["a", "a"], ["b a", "a b"], ["c b a", "a b c"], ["b c a a", "a a b c"], ["d a c b", "a b c d"]] {
		Out := ""
		for Name in KL_SortArray(StrSplit(Case_[1], " "))
			Out .= (Out = "" ? "" : " ") . Name
		AssertEqual(Case_[2], Out)
	}
	AssertEqual(0, KL_SortArray([]).Length)
}
Test("App category records: names are sorted whatever their first order (category-records)", _KCR_Sorts)
