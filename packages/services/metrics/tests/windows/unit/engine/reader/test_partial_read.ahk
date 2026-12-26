; tests/unit/metrics/engine/reader/test_partial_read.ahk

; ==============================================================================
; MODULE: Partial History Read Tests
; DESCRIPTION:
; What a dashboard read keeps when one of its queries is refused, which refusals
; it may keep going after, and how the missing part is named.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/metrics/walker_batch.ahk
#Include %A_ScriptDir%/support/metrics/reader_store.ahk

; Runs a body with no partial read open, then restores the scope it found.
_KPR_Run(Body) {
	Saved := [KLRPartialRead.active, KLRPartialRead.refused]
	KLRPartialRead.active := false, KLRPartialRead.refused := []
	try Body.Call()
	finally KLRPartialRead.active := Saved[1], KLRPartialRead.refused := Saved[2]
}

_KPR_Raise(Failure) {
	throw Failure
}

; The error a call throws, or 0.
_KPR_Caught(Callback) {
	try Callback()
	catch Error as Err
		return Err
	return 0
}

_KPR_Scope() {
	AssertEqual("No partial metrics read is open.", _KPR_Caught(KLR_EndPartialRead).Message)
	KLR_BeginPartialRead()
	KLR_PartialStep("range", "words", () => _KPR_Raise(KLRReadRefusal("gone")), 0)
	AssertEqual("A partial metrics read is already open.", _KPR_Caught(KLR_BeginPartialRead).Message)
	AssertEqual("[{label:words part:range rc:}]", _WKB_Text(KLR_EndPartialRead()), "a refused second opening loses nothing")
	AssertEqual("No partial metrics read is open.", _KPR_Caught(KLR_EndPartialRead).Message, "a read closes once")
	KLR_BeginPartialRead()
	AssertEqual("[]", _WKB_Text(KLR_EndPartialRead()), "the next read starts without the last one's refusals")
	KLRPartialRead.refused.Push(1)
	KLR_BeginPartialRead()
	AssertEqual("[]", _WKB_Text(KLR_EndPartialRead()))
}
Test("Partial read: one read is open at a time and reports its own refusals (partial-read-scope)", _KPR_Run.Bind(_KPR_Scope))

_KPR_Kept() {
	Empty := Map()
	KLR_BeginPartialRead()
	AssertEqual("rows", KLR_PartialStep("manifest", "a", () => "rows", Empty), "an answered step gives its answer")
	for Sample in [["b", Error("SQLite query prepare failed (rc=1): no such table")], ["c", Error("SQLite query step failed (rc=-11).")],
		["d", KLRReadRefusal("a worded refusal")]]
		AssertTrue(KLR_PartialStep("manifest", Sample[1], _KPR_Raise.Bind(Sample[2]), Empty) == Empty, "a refused step gives its empty value")
	AssertEqual("manifest/b rc=1, manifest/c rc=-11, manifest/d", KLR_DescribePartialRead(KLR_EndPartialRead()))
}
Test("Partial read: a refused step is named and gives its empty value (partial-read-kept)", _KPR_Run.Bind(_KPR_Kept))

_KPR_Fatal() {
	Refusal := KLRReadRefusal("gone")
	AssertTrue(_KPR_Caught(() => KLR_PartialStep("manifest", "a", _KPR_Raise.Bind(Refusal), 0)) == Refusal,
		"outside a partial read every refusal stops the reader")
	AssertEqual("rows", KLR_PartialStep("manifest", "a", () => "rows", 0))
	KLR_BeginPartialRead()
	for Message in ["Expected a Number.", "After SQLite query step failed (rc=1)", "SQLite query close failed (rc=1)", "SQLite query step failed (rc=x)"] {
		Defect := Error(Message)
		AssertTrue(_KPR_Caught(() => KLR_PartialStep("manifest", "a", _KPR_Raise.Bind(Defect), 0)) == Defect, "a defect is not a refusal: " . Message)
	}
	AssertEqual("", KLR_DescribePartialRead(KLR_EndPartialRead()), "nor is it recorded as one")
}
Test("Partial read: a defect stops the reader, inside the read too (partial-read-fatal)", _KPR_Run.Bind(_KPR_Fatal))

_KPR_Parts() {
	Refused := [Map("part", "range", "label", "words", "rc", 5), Map("part", "manifest", "label", "titles", "rc", "")]
	AssertEqual("1 1 0", KLR_PartialReadMissed(Refused, "range") . " " . KLR_PartialReadMissed(Refused, "manifest") . " "
		. KLR_PartialReadMissed([Refused[1]], "manifest"), "each dashboard part is flagged on its own")
	AssertEqual(0, KLR_PartialReadMissed([], "range"))
	AssertEqual("range/words rc=5, manifest/titles", KLR_DescribePartialRead(Refused))
	AssertEqual("range/words rc=5", KLR_DescribePartialRead([Refused[1]]))
}
Test("Partial read: the missing part of the dashboard is named (partial-read-parts)", _KPR_Run.Bind(_KPR_Parts))

_KPR_Queries() {
	Db := ReaderStore_Open()
	try {
		AssertEqual("[{n:7}]", _WKB_Text(KLR_ProjectionQuery(Db, "SELECT 7 AS n;", "range", "seven")))
		AssertTrue(_KPR_Caught(() => KLR_ProjectionQuery(Db, "SELECT * FROM missing;", "range", "none")) is Error)
		KLR_BeginPartialRead()
		AssertEqual("[]", _WKB_Text(KLR_ProjectionQuery(Db, "SELECT * FROM missing;", "range", "none")), "a refused query adds no row")
		AssertEqual("[{n:7}]", _WKB_Text(KLR_ProjectionQuery(Db, "SELECT 7 AS n;", "range", "seven")), "the next ones keep theirs")
		AssertEqual("range/none rc=1", KLR_DescribePartialRead(KLR_EndPartialRead()))
	} finally SQLite_Close(Db)
}
Test("Partial read: a refused query costs its own rows only (partial-read-queries)", _KPR_Run.Bind(_KPR_Queries))
