; tests/unit/core/text/toml/read_write_rules/test_rewritten_line_comments.ahk

; ==============================================================================
; MODULE: Rewritten Line Comment Tests
; DESCRIPTION:
; A save that changes a value rewrites its line. The comment the user wrote at
; the end of that line, and the blanks before it, stay: after the last line of
; a replaced multi-line value too. A '#' inside a string is no comment.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\..\support\long_temp.ahk





; =====================================
; =====================================
; ======= 1/ Configuration ============
; =====================================
; =====================================

_TRC_Set(Section, Key, Value) => { Section: Section, Key: Key, Value: Value }

_TRC_Rows() {
	return [
		["[s]`nk = 1 # note`n", _TRC_Set("s", "k", 2), "[s]`nk = 2 # note`n"],
		["[s]`nk = 1  `t# note`nj = 1 # other`n", _TRC_Set("s", "k", 2), "[s]`nk = 2  `t# note`nj = 1 # other`n"],
		["[s]`nk = 'a # b'   # note`n", _TRC_Set("s", "k", "c # d"), '[s]`nk = "c # d"   # note`n'],
		["[s]`nk = 'a # b'`n", _TRC_Set("s", "k", "c"), '[s]`nk = "c"`n'],
		["[s]`nk = [`n  1, # one`n  2`n] # end`nz = 1`n", _TRC_Set("s", "k", [3]), "[s]`nk = [3] # end`nz = 1`n"],
		["[s]`r`nk = 1 # note`r`n", _TRC_Set("s", "k", 2), "[s]`r`nk = 2 # note`r`n"],
		["[s]`nk = 1 # note", _TRC_Set("s", "k", 2), "[s]`nk = 2 # note"],
		["a.b = 1 # note`n", _TRC_Set("a", "b", 2), "a.b = 2 # note`n"],
		["t = { a = 1 } # note`n", _TRC_Set("t", "a", 2), "t = { a = 2 } # note`n"]
	]
}

_TRC_ConfigurationKeepsComments() {
	for Row in _TRC_Rows()
		AssertEqual(Row[3], TOML_BuildConfigDocumentCandidate(Row[1], [Row[2]], [])["content"], "from " . Row[1])
}
Test("toml comments: a changed configuration value keeps the comment of its line", _TRC_ConfigurationKeepsComments)





; =====================================
; =====================================
; ======= 2/ Other files ==============
; =====================================
; =====================================

_TRC_OtherFilesKeepComments() {
	Directory := TestLongTemp() . "\ergopti-comments-" . A_TickCount
	DirCreate(Directory)
	Path := Directory . "\other.toml"
	try {
		for Row in [["[s]`nk = 1 # note`nz = 3`n", "k = 2 # note`n"],
				["[s]`r`nk = 1`t# note`r`n", "k = 2`t# note`r`n"],
				["[s]`nk = [`n  1,`n] # end`n", "k = 2 # end`n"],
				["[s]`nk = 1 # note", "k = 2 # note"]] {
			if FileExist(Path)
				FileDelete(Path)
			FileAppend(Row[1], Path, "UTF-8-RAW")
			AssertTrue(TOML_BatchWrite(Path, [_TRC_Set("s", "k", 2)]) != 0, "from " . Row[1])
			Written := FileRead(Path, "UTF-8-RAW")
			AssertContains(Written, Row[2], "from " . Row[1])
			AssertEqual(2, TOML_ParseFreshFile(Path)["s"]["k"])
		}
	} finally DirDelete(Directory, true)
}
Test("toml comments: the full writer keeps the comment of a line it rewrites", _TRC_OtherFilesKeepComments)
