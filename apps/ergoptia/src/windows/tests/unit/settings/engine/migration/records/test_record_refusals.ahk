; tests/unit/settings/engine/migration/records/test_record_refusals.ahk

; ==============================================================================
; MODULE: Migration Record Refusals
; DESCRIPTION:
; Each edit, source and target the record owner must refuse, one row per reason,
; with the reason it gives: the detail of a refused migration is all the user and
; the log have to tell why config.toml was left as it was.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Refused edits =======
; ================================
; ================================

_RCR_Set(Section, Key, Value := 1) {
	return { Section: Section, Key: Key, Value: Value }
}

_RCR_Delete(Section, Key) {
	return { Section: Section, Key: Key, Delete: 1 }
}

_RCR_EditsSayWhyTheyAreRefused() {
	Opaque := "migration cannot drop an opaque TOML header"
	Unaddressable := "migration delta has an unaddressable TOML identity"
	for Row in [
		[Unaddressable, "", [_RCR_Set("a b", "k")], []],
		[Unaddressable, "", [_RCR_Set("a", "k k")], []],
		["migration delta repeats a TOML identity", "", [_RCR_Set("a", "k"), _RCR_Set("a", "k", 2)], []],
		["migration cannot edit an opaque quoted TOML header", '["source"]`n', [_RCR_Set("source", "choice")], []],
		[Opaque, '[source."x y"]`n', [], ["source"]],
		[Opaque, "[[source]]`n", [], ["source"]],
		["migration cannot drop a section containing opaque TOML records", '[source]`n"k" = 1`n', [], ["source"]],
		["migration cannot edit an opaque quoted or dotted TOML key", '[source]`n"k" = 1`n', [_RCR_Delete("source", "k")], []],
		["migration cannot edit an opaque quoted or dotted TOML key", "[source]`nk.x = 1`n", [_RCR_Delete("source", "k")], []],
		["migration source repeats an edited TOML identity", "[s]`na = 1`na = 2`n", [_RCR_Set("s", "a", 3)], []],
		["migration cannot delete an opaque or missing TOML record", "[s]`nk = 1`n", [_RCR_Delete("s", "gone")], []]
	]
		_RCA_Refuses(_ConfigMigrateRenderRecords.Bind(Row[2], Row[3], Row[4]), Row[1])
}
Test("config migrate records: a refused edit names its reason (record-refusal-reason)", _RCR_EditsSayWhyTheyAreRefused)

; A form feed is a blank for one reading of a header and not for the other: a new
; table is added, and the table array of that name is left alone.
_RCR_ATableArrayNeverTakesAnEdit() {
	Source := "[[a" . Chr(12) . ".b]]`nk = 1`n[c]`nz = 1`n"
	Written := _ConfigMigrateRenderRecords(Source, [_RCR_Set("a.b", "n", 5)], [])["content"]
	AssertEqual(1, InStr(Written, Source, true), "what was there stays as it was: " . Written)
	AssertContains(Written, "[a.b]`nn = 5`n")
}
Test("config migrate records: an edit never lands in a table array (record-array-edit)",
	_RCR_ATableArrayNeverTakesAnEdit)

_RCR_OccupiedTargetsAreNamed() {
	for Row in [
		["the migration target occupies a physical TOML table namespace", "[foo.bar]`n", [_RCR_Set("foo", "bar")]],
		["the migration target occupies a physical TOML value namespace", '[foo]`n"bar" = 1`n', [_RCR_Set("foo", "bar")]],
		; Both rules refuse this one: the clash between the two new values comes first.
		["the migration targets overlap a physical TOML value namespace", "[foo.bar]`n",
			[_RCR_Set("foo", "bar"), _RCR_Set("foo.bar", "child")]]
	]
		_RCA_Refuses(_ConfigMigrateRenderRecords.Bind(Row[2], Row[3], []), Row[1])
}
Test("config migrate records: an occupied target is refused by what occupies it (record-target-reason)",
	_RCR_OccupiedTargetsAreNamed)





; ===========================================
; ===========================================
; ======= 2/ Strings on several lines =======
; ===========================================
; ===========================================

; What the current-file check answers for Source: "" when it is admitted.
_RCR_Model(Source, Current := true) {
	Scan := _ConfigMigrateRecordScan(Source), Before := _ConfigMigrateParse(Source, "record refusal fixture")
	try {
		if Current
			_ConfigMigrateRecordValidateModel(Scan, Before, true, TOML_ParseDocument(Source))
		else
			_ConfigMigrateRecordValidateModel(Scan, Before)
	} catch as Err
		return Err.Message
	return ""
}

_RCR_OnlyUnreadStringsMayStay() {
	Consumed := "the native multiline string model has consumed physical ownership"
	Triple := Chr(34) . Chr(34) . Chr(34)
	for Row in [
		["an unknown value is the user's", "[future]`nt = '''a`nb'''`n", ""],
		["an unknown member of a known inline table is too", "layout = { future = '''a`nb''' }`n", ""],
		["a value in a table array has no single owner", "[[future]]`nt = '''a`nb'''`n", Consumed],
		["a text whose lines read as another setting", "[future]`nt = '''a`n[source]`nchoice = 1`n'''`n",
			"the native multiline string model contains values outside physical ownership"],
		["a string inside an array on several lines", "[future]`na = [`n'''x`ny'''`n]`n",
			"physical current ownership has 1 unterminated array(s)"],
		; Every line below reads the same to both readers, so nothing is supplied by the string.
		["a string whose last line looks like a comment", '[future]`na = [' . Triple . 'x`n# ' . Triple . ']`nz = "]"`n', ""],
		["a file with a second byte order mark", Chr(0xFEFF) . Chr(0xFEFF) . "[x]`nq = 1`n[future]`nt = '''a`nb'''`n", ""]
	]
		AssertEqual(Row[3], _RCR_Model(Row[2]), Row[1])
	AssertEqual("the native TOML reader cannot represent multiline string ownership",
		_RCR_Model("[future]`nt = '''a`nb'''`n", false), "a file to migrate may hold none")
}
Test("config migrate records: a string on several lines stays only when nothing reads it (record-multiline-reason)",
	_RCR_OnlyUnreadStringsMayStay)

_RCR_TheManifestTreeIsBuiltOnce() {
	; The tree holds every setting; building it for each string would slow the boot.
	Built := 0
	Count(*) {
		Built += 1
		return Map()
	}
	ManifestBuildFeaturesMap.DefineProp("Call", { Call: Count })
	try Answer := _RCR_Model("[future]`nt = '''a`nb'''`nu = '''c`nd'''`n")
	finally ManifestBuildFeaturesMap.DeleteProp("Call")
	AssertEqual("", Answer)
	AssertEqual(1, Built, "one tree judges every string of the file")
}
Test("config migrate records: one manifest tree judges every string (record-multiline-tree)",
	_RCR_TheManifestTreeIsBuiltOnce)

_RCR_NoManifestNoOpaqueString() {
	global FEATURES_MANIFEST
	AssertTrue(ManifestEnsureLoaded())
	Saved := FEATURES_MANIFEST
	try {
		FEATURES_MANIFEST := unset
		Answer := _RCR_Model("[future]`nt = '''a`nb'''`n")
	} finally FEATURES_MANIFEST := Saved
	AssertEqual("the opaque physical ownership manifest is unavailable", Answer,
		"without the manifest nothing proves the string unread")
}
Test("config migrate records: without the manifest no opaque string is admitted (record-multiline-manifest)",
	_RCR_NoManifestNoOpaqueString)

_RCR_EveryValueNeedsItsRecord() {
	Reason := "the native TOML model contains a value outside physical record ownership"
	for Source in ["", "[a]`nj = 1`n", "[b]`nk = 1`n"]
		_RCA_Refuses(_ConfigMigrateRecordValidateModel.Bind(_ConfigMigrateRecordScan(Source), Map("a", Map("k", 1))), Reason)
	_ConfigMigrateRecordValidateModel(_ConfigMigrateRecordScan("[a]`n'k' = 1`n"), Map("a", Map("k", 1)))
}
Test("config migrate records: a value no physical record holds is refused (record-model-reason)",
	_RCR_EveryValueNeedsItsRecord)





; =======================================
; =======================================
; ======= 3/ Sources of the steps =======
; =======================================
; =======================================

; What the source check answers for one step reading Source: "" when admitted.
_RCR_Sources(Source, Op, From := 2, Driver := "ahk") {
	Registry := Map("steps", [Map("from", From, "drivers", Map(Driver, true), "ops", [Op])])
	Before := _ConfigMigrateParse(Source, "record source fixture")
	try _ConfigMigrateRecordValidateSources(_ConfigMigrateRecordScan(Source), Before, Registry, "ahk", 2)
	catch as Err
		return Err.Message
	return ""
}

_RCR_OnlyReadSourcesNeedARecord() {
	Refused := "the migration source is not an addressable physical TOML record"
	Quoted := '[a]`n"k" = 1`n'
	Rename := Map("op", "rename", "section", "a", "key", "k", "to_key", "n")
	Prefix := Map("op", "rename_prefix", "section", "a", "prefix", "old_", "to_prefix", "new_")
	AssertEqual(Refused, _RCR_Sources(Quoted, Rename), "a renamed value must be one plain record")
	AssertEqual("", _RCR_Sources(Quoted, Rename, 1), "a step already applied reads nothing")
	AssertEqual("", _RCR_Sources(Quoted, Rename, 2, "hs"), "a step of another system reads nothing here")
	for Name in ["set_if_absent", "set_if_absent_when", "delete"]
		AssertEqual("", _RCR_Sources(Quoted, Map("op", Name, "section", "a", "key", "k", "value", 1)), Name . " reads no value")
	AssertEqual("", _RCR_Sources('[a]`nk = 1`n[a.b]`n"k" = 2`n', Rename), "the same key of a child table is not read")
	AssertEqual(Refused, _RCR_Sources('[a]`n"old_x" = 1`n', Prefix), "a prefixed key is read")
	AssertEqual("", _RCR_Sources('[a]`n"x" = 1`nold_x = 2`n[a.b]`n"y" = 1`n', Prefix), "keys without the prefix are not read")
	AssertEqual("", _RCR_Sources("[b]`nk = 1`n", Prefix), "a file without the section holds nothing to rename")
}
Test("config migrate records: only a value a pending step reads needs a plain record (record-source-reads)",
	_RCR_OnlyReadSourcesNeedARecord)
