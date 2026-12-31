; tests/unit/settings/engine/migration/records/test_record_broken_lines.ahk

; ==============================================================================
; MODULE: Migration Records Beside Broken Lines And Arrays
; DESCRIPTION:
; Replays the shared TOML cases every reader answers alike through the record
; scan of the migration: a damaged line ends with its line, and a table under an
; array of tables is never rewritten by its path, however the array is spelled.
; ==============================================================================

#Requires AutoHotkey v2.0

_RBL_Register(Corpus, Prefix, Replay) {
	global _SharedDir
	Vectors := JsonParse(FileRead(_SharedDir . "\tests\corpus\toml\" . Corpus, "UTF-8"))["vectors"]
	for Vector in Vectors
		Test("config migrate " . Prefix . ": " . Vector["id"], Replay.Bind(Vector))
	Test("config migrate " . Prefix . ": the corpus holds its cases",
		() => AssertTrue(Vectors.Length >= 8, "got " . Vectors.Length))
}

_RBL_BrokenLine(Vector) {
	Scan := _ConfigMigrateRecordScan(Vector["toml"]), Expected := "", Seen := ""
	for Header in Vector["headers"]
		Expected .= "[" . Header . "]"
	for Header in Scan.Headers
		Seen .= "[" . Header.Section . "]"
	AssertExact(Expected, Seen, "the scan sees the headers after the line")
	Last := Scan.Records[Scan.Records.Length]
	AssertExact("seen.after", Last.Header.Section . "." . Last.Key)
	AssertTrue(Last.Addressable, "and may rewrite the setting below it")
}
_RBL_Register("broken_line_vectors.json", "broken line", _RBL_BrokenLine)

_RBL_ArrayOwned(Vector) {
	Addressable := Map()
	for Record in _ConfigMigrateRecordScan(Vector["toml"]).Records
		if (Record.Header is Object) && !Record.Header.Array
			Addressable[Record.Header.Section . "." . Record.Key] := Record.Addressable
	for Path in Vector["owned"]
		AssertFalse(Addressable[Path], "an element of the array keeps " . Path)
	for Path in Vector["rewritable"]
		AssertTrue(Addressable[Path], Path . " has one place only")
}
_RBL_Register("array_owned_vectors.json", "array owned", _RBL_ArrayOwned)

; The user's damaged line stays as it is, and the rest of the file is migrated.
_RBL_MigratesAround(Damage) {
	_CMU_With("[_meta]`nschema_version = 1`n[a]`n" . Damage . "`nold = 7`n", Body)
	Body(Path, Dir) {
		Result := ConfigMigrateRun(Path, _CMU_Registry())
		AssertEqual("migrated", Result["status"], Result["detail"])
		Text := FileRead(Path, "UTF-8")
		AssertContains(Text, "`n" . Damage . "`n")
		AssertEqual(7, TOML_ParseFreshFile(Path)["a"]["new"])
	}
}
for Damage in ["x = a[", "junk {"]
	Test("config migrate broken line: the file is migrated around « " . Damage . " »", _RBL_MigratesAround.Bind(Damage))
