; tests/unit/hotstrings/engine/personal/test_file_scan_records.ahk

; ==============================================================================
; MODULE: What The Scan Says Of Each Personal File
; DESCRIPTION:
; The record of an additional personal file says whether its hotstrings may run and
; its settings be written. A file that cannot be read, or that its reader refuses,
; gives no text, no count and no right, and says why.
; ==============================================================================

#Requires AutoHotkey v2.0

; The record of the fixture's file after a new scan.
_PSR_Record(Fixture) {
	for Record in PersonalFileControls.Scan()
		if Record["path"] == Fixture.file
			return Record
	throw Error("The scan did not find the file.")
}

_PSR_Rights(Record) => Record["admitted"] . " " . Record["exclusive"] . " " . Record["reason"]

; The scan reads UTF-8: a file saved in another encoding has no text to show or count.
_PSR_OtherEncoding() {
	Fixture := _PFC_Fixture()
	try {
		FileDelete(Fixture.file)
		FileAppend('[[live]]`n"abcd" = "first"`n', Fixture.file, "UTF-16")
		Record := _PSR_Record(Fixture)
		AssertExact("0 0 unreadable-source", _PSR_Rights(Record))
		Assert(Record["content"] is String, "the missing text is a text")
		AssertExact("", Record["content"], "nothing stands for what could not be read")
		AssertEqual(0, Record["count"], "no hotstring of it is counted")
		AssertEqual(0, Record["left_out"].Length, "no line of it is called damaged")
	} finally _PFC_Cleanup(Fixture)
}
Test("personal-file-scan: a file in another encoding has no text and no right (personal-file-scan)", _PSR_OtherEncoding)

; A hotstring belongs to a section: one written above the first is not offered, so
; the menu does not count it.
_PSR_EntryAboveSections() {
	Fixture := _PFC_Fixture()
	try {
		Assert(FSWriteDurable(Fixture.file, '"above" = "nowhere"`n[[live]]`n"abcd" = "first"`n'))
		Record := _PSR_Record(Fixture)
		AssertEqual(1, Record["count"], "the entry under the section alone")
		AssertTrue(Record["admitted"])
	} finally _PFC_Cleanup(Fixture)
}
Test("personal-file-scan: an entry above the first section is not counted (personal-file-scan)", _PSR_EntryAboveSections)

; The reader of damaged files says a text it can make nothing of by giving no document.
; Such a file keeps its place in the menu, and neither runs nor is written.
_PSR_NoDocument() {
	Fixture := _PFC_Fixture()
	Real := HotstringReadableSource.GetOwnPropDesc("Read")
	try {
		HotstringReadableSource.DefineProp("Read", { Call: (*) => { text: "", lines: [1], document: 0, records: [], physical: [], exact: false } })
		Record := _PSR_Record(Fixture)
		AssertExact("0 0 malformed-source", _PSR_Rights(Record))
		AssertFalse(Record.Has("parsed"), "there is no parse to answer the menu from")
		PersonalFileControls.Refresh()
		AssertFalse(PersonalFileControls.owners.Has(Fixture.descriptor["id"]), "nothing may run or write that file")
	} finally {
		HotstringReadableSource.DefineProp("Read", Real)
		_PFC_Cleanup(Fixture)
	}
}
Test("personal-file-scan: a file without a document gets no right (personal-file-scan)", _PSR_NoDocument)

; A name with an escape TOML does not know is no key: it is kept as it is written, so two
; sections that only look alike once decoded stay two sections.
_PSR_NamesWithUnknownEscapes() {
	AssertExact('"a\qb"', PersonalFileControls.SectionName('"A\qB"'), "kept as written")
	AssertExact("ab", PersonalFileControls.SectionName('"A\u0042"'), "a known escape is decoded")
	AssertFalse(PersonalFileControls.IsKeyPath('"a\qb"'), "no key of TOML")
	AssertTrue(PersonalFileControls.IsKeyPath('"a\u0042"'))
}
Test("personal-file-scan: a section name with an unknown escape is kept as written (personal-file-scan)", _PSR_NamesWithUnknownEscapes)
