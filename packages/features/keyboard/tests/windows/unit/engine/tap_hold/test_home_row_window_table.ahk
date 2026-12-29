; tests/unit/keyboard/engine/tap_hold/test_home_row_window_table.ahk

; ==============================================================================
; MODULE: The table the home row window writes
; DESCRIPTION:
; What the page sends becomes changes of tap_hold.toml (HomeRowWindowSections,
; HomeRowWindowChanges, _HomeRowWindowWrite). The file is the user's: the changes
; name the values that differ and nothing else, and a refused write is told.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==============================
; ==============================
; ======= 1/ The changes =======
; ==============================
; ==============================

; The changes that make the [home_row] of Content the page's Table, one per line.
_THHI_Changes(Content, Table) {
	Changes := HomeRowWindowChanges(Content, HomeRowWindowSections(Table)), Text := ""
	for Row in Changes["rows"]
		Text .= (Text == "" ? "" : ", ") . (Row.HasOwnProp("Delete") ? "-" : "") . Row.Section . "." . Row.Key
			. (Row.HasOwnProp("Delete") ? "" : "=" . (IsObject(Row.Value) ? "a switch" : Row.Value))
	for Name in Changes["drops"]
		Text .= (Text == "" ? "" : ", ") . "drop " . Name
	return Text
}

_THHI_EachChange() {
	Hands := '[home_row]`nhold_ms = 300`n`n[home_row.hands]`nKeyB = "right"`nKeyN = "left"`n'
	Keys := '[home_row.keys]`nKeyA = "ctrl"`n'
	Cases := [
		["the defaults take the whole table away", Hands, Map(), "drop home_row"],
		["a value alone is written", "", Map("hold_ms", 300), "home_row.hold_ms=300"],
		["a switch is one", "", Map("enabled", 1), "home_row.enabled=a switch"],
		["keys alone are no defaults", "", Map("keys", Map("KeyA", "shift")), "home_row.keys.KeyA=shift"],
		["not even when none holds anything", "", Map("keys", Map()), ""],
		["a value gone is removed", Hands, Map("quick_tap_ms", 90, "hands", Map("KeyB", "right", "KeyN", "left")),
			"home_row.quick_tap_ms=90, -home_row.hold_ms, home_row.hands.KeyB=right, home_row.hands.KeyN=left"],
		["a key gone from a table kept is removed alone", Hands, Map("hold_ms", 300, "hands", Map("KeyB", "right")),
			"home_row.hold_ms=300, home_row.hands.KeyB=right, -home_row.hands.KeyN"],
		["and so is one of the keys", Keys, Map("hold_ms", 300, "keys", Map("KeyS", "alt")),
			"home_row.hold_ms=300, home_row.keys.KeyS=alt, -home_row.keys.KeyA"],
		["a table gone goes whole", Hands, Map("hold_ms", 300), "home_row.hold_ms=300, -home_row.hands"],
		["a file whose home_row is no table has nothing to keep", "home_row = 3`n", Map("hold_ms", 300), "home_row.hold_ms=300"],
	]
	for Step in Cases
		AssertEqual(Step[4], _THHI_Changes(Step[2], Step[3]), Step[1])
}
Test("home row window: the changes name what differs and nothing else (home-row-window)", _THHI_EachChange)

_THHI_OtherShapes() {
	AssertEqual("", HomeRowWindowSections(Map("keys", "all")), "keys are a table")
	AssertEqual("", HomeRowWindowSections(Map("hands", 1)), "hands are a table")
	AssertEqual("", HomeRowWindowSections(Map("enabled", [1])), "a value is no table")
	Sections := HomeRowWindowSections(Map("hold_ms", 300, "hands", Map("KeyB", "right")))
	AssertEqual("right", Sections["home_row.hands"]["KeyB"])
	AssertEqual(1, Sections["home_row"].Count, "the hands are no value of the first table")
}
Test("home row window: a table of another shape is refused whole (home-row-window)", _THHI_OtherShapes)





; ============================
; ============================
; ======= 2/ The write =======
; ============================
; ============================

_THHI_RefusedWrite(TargetPath) {
	SplitPath(TargetPath, , &Folder)
	DirCreate(Folder)
	Before := "# mine`n[home_row]`nenabled = true`n", Lines := []
	FileAppend(Before, TargetPath, "UTF-8-RAW")
	Other := _ConfigWriteLeaseTryAcquire(TargetPath, "thhi-other")
	AssertTrue(Other is Object)
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		AssertEqual(false, _HomeRowWindowWrite(HomeRowWindowSections(Map("hold_ms", 300))), "the page is told it is not saved")
		AssertEqual(Before, FileRead(TargetPath, "UTF-8-RAW"), "and the file keeps its bytes")
		AssertFalse(HomeRowIsOn(), "nothing is put in force")
	} finally {
		LoggerClearTestSink()
		_ConfigWriteLeaseRelease(Other)
		HomeRowInstall("")
		DirDelete(Folder, true)
	}
	Told := ""
	for Line in Lines
		if InStr(Line, "Cannot persist")
			Told := Line
	AssertContains(Told, "tap-hold change 'home-row': another configuration transaction is in progress")
}
Test("home row window: a write another transaction holds back is refused (home-row-window)",
	() => _THHS_WithNativeFixture(_THHI_RefusedWrite))

; Bytes that are no UTF-8 cannot be kept: the window must not write over them.
_THHI_UnreadableFile(TargetPath) {
	SplitPath(TargetPath, , &Folder)
	DirCreate(Folder)
	Bytes := Buffer(3)
	NumPut("UChar", 0x23, "UChar", 0xE9, "UChar", 0x0A, Bytes)
	File := FileOpen(TargetPath, "w")
	File.RawWrite(Bytes)
	File.Close()
	try {
		AssertEqual(false, _HomeRowWindowContent(HomeRowWindowSections(Map("hold_ms", 300)), TargetPath, 0),
			"a file that cannot be read gives nothing to write")
		AssertEqual(false, _HomeRowWindowWrite(HomeRowWindowSections(Map("hold_ms", 300))))
		AssertEqual(3, FileGetSize(TargetPath), "the file is left as it is")
	} finally {
		HomeRowInstall("")
		DirDelete(Folder, true)
	}
}
Test("home row window: a file that cannot be read is not written over (home-row-window)",
	() => _THHS_WithNativeFixture(_THHI_UnreadableFile))
