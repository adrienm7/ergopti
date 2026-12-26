; tests/unit/hotstrings/engine/personal/saving/test_file_as_read.ahk

; ==============================================================================
; MODULE: The Personal Hotstrings File, As Read
; DESCRIPTION:
; What the editor shows for a personal file someone wrote by hand: which lines
; are hotstrings, in which section, under which name and in which order.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================
; =======================
; ======= 1/ Rows =======
; =======================
; =======================

; One hotstring line: Trigger and Output as written, Flags a text with w (word),
; a (at once), c (exact case), f (final), Extra the keys after them.
_PFR_Line(Trigger, Output, Flags := "", Extra := "") {
	Flag(Letter) => InStr(Flags, Letter) ? "true" : "false"
	return '"' . Trigger . '" = { output = "' . Output . '", is_word = ' . Flag("w") . ", auto_expand = " . Flag("a")
		. ", is_case_sensitive = " . Flag("c") . ", final_result = " . Flag("f") . Extra . " }"
}

; A model as one text: « name=description: trigger>output flags priority @line; … | ».
_PFR_Text(Data) {
	Text := ""
	for Name in Data["sections_order"] {
		Section := Data["sections"][Name]
		Text .= (Text == "" ? "" : " | ") . Name . "=" . Section["description"] . ":"
		for Entry in Section["entries"]
			Text .= " " . _PFR_Entry(Entry) . "@" . Entry["line_index"]
	}
	return Text
}

_PFR_Entry(Entry) {
	Text := Entry["trigger"] . ">" . Entry["output"] . "/"
	for Letter, Field in Map("a", "auto_expand", "c", "is_case_sensitive", "f", "final_result",
		"s", "is_case_sensitive_strict", "w", "is_word")
		Text .= Entry[Field] == true ? Letter : ""
	Text .= Entry["priority"]
	for Field in ["template", "enabled", "pick", "action", "workflow", "erase_trigger"]
		if Entry.Has(Field)
			Text .= "," . Field . "=" . Entry[Field]
	if Entry.Has("alternatives")
		Text .= ",or=" . _JoinParts(Entry["alternatives"])
	return Text
}

_PFR_Read(Source) => _PFR_Text(ReadPersonalToml(true, 0, Source))





; =================================
; =================================
; ======= 2/ What is a row? =======
; =================================
; =================================

_PFR_Rows() {
	Q := Chr(34)
	Same(Expected, Line, Message := "") => AssertTrue(_PFR_Read("[[a]]`n" . Line . "`n") == "a=a:" . Expected,
		Message . " / " . Line . " gives " . _PFR_Read("[[a]]`n" . Line . "`n"))
	for Row in [["x", "y", "", "", " x>y/@2"], ["x", "y", "w", "", " x>y/w@2"], ["x", "y", "a", "", " x>y/a@2"],
		["x", "y", "c", "", " x>y/c@2"], ["x", "y", "f", "", " x>y/f@2"],
		["x", "y", "", ", is_case_sensitive_strict = true", " x>y/s@2"],
		["x", "y", "", ", is_case_sensitive_strict = false", " x>y/@2"],
		["x", "y", "", ", priority = 7", " x>y/7@2"], ["x", "y", "", ", is_case_sensitive_strict = true, priority = 0", " x>y/s0@2"],
		["x", "y", "", ", is_case_sensitive_strict = true, priority = 101", " x>y/s@2"], ["x", "y", "", ", priority = 101", " x>y/@2", "no such rank, the usual one applies"], ["x", "y", "", ", priority = -1", "", "not a rank"],
		["x", "y", "", ", note = 3", " x>y/@2", "an unknown key does not hide the row"],
		["x", "y", "", ", template = true", " x>y/,template=1@2"], ["x", "y", "", ", template = false", " x>y/,template=0@2"],
		["x", "y", "", ", enabled = false", " x>y/,enabled=0@2"], ["x", "y", "", ", enabled = 0", ""],
		["x", "y", "", ", template = 1", ""], ["x", "y", "", ", is_case_sensitive_strict = 1", ""],
		["x", "y", "", ', alternatives = ["z", "t"], pick = "random"', " x>y/,pick=random,or=z t@2"],
		["x", "y", "", ", alternatives = [3]", ""], ["x", "y", "", ", pick = 3", ""],
		["a\" . Q . "b\\", "l\" . Q . "m\\n", "", "", " a" . Q . "b\>l" . Q . "m\n/@2", "escapes are read"]]
		Same(Row[5], _PFR_Line(Row[1], Row[2], Row[3], Row[4]), Row.Length == 6 ? Row[6] : "")
	Same(" x>y/w@2", Q . "x" . Q . "={output=" . Q . "y" . Q . ",is_word=true,auto_expand=false,is_case_sensitive=false,final_result=false}", "without a space")
	Same(" x>y/@2", "`t " . _PFR_Line("x", "y") . " # note", "indented, with a note")
	Same(" x>y/@2", "x = " . SubStr(_PFR_Line("x", "y"), 7), "a bare trigger")
	Same(" x>y/a@2", "x = { auto_expand = true, output = 'y', final_result = false, is_word = false, is_case_sensitive = false }", "in another order")
	Typed := "{ auto_expand = true, output = 'y', final_result = false, is_word = false, is_case_sensitive = false }"
	Same(" x>y/a@2", "x=" . Typed, "without a space before the table")
	Same("", '"a\q" = ' . Typed, "a trigger with an escape that does not exist")
	for Line in ["", "# " . _PFR_Line("x", "y"), "junk " . _PFR_Line("x", "y"), "x", "x = 3", "x.y = " . SubStr(_PFR_Line("x", "y"), 7), "x = [1",
		"x = { output = 3, is_word = false, auto_expand = false, is_case_sensitive = false, final_result = false }",
		"x = { is_word = false, auto_expand = false, is_case_sensitive = false, final_result = false }",
		"x = { output = 'y', auto_expand = false, is_case_sensitive = false, final_result = false }",
		"x = { output = 'y', is_word = 0, auto_expand = false, is_case_sensitive = false, final_result = false }"]
		Same("", Line, "not a hotstring")
}
Test("personal file: which lines are hotstrings, and what they say (personal-file-read)", _PFR_Rows)

_PFR_Actions() {
	Same(Expected, Line) => AssertEqual("a=a:" . Expected, _PFR_Read("[[a]]`n" . Line))
	Same(" x>/,action=volume_up@2", 'x = { action = "volume_up" }')
	Same(" x>/a,action=volume_up,erase_trigger=0@2", 'x = { action = "volume_up", auto_expand = true, erase_trigger = false }')
	Same(" x>/,action=volume_up@2", 'x = { action = "volume_up", erase_trigger = true }')
	Same("", 'x = { action = 3 }')
	Same("", _PFR_Line("x", "y", "", ", action = 3"))
	Same("", 'x = { action = "volume_up", erase_trigger = "no" }')
	Same("", 'x = { action = "volume_up", is_word = "no" }')
}
Test("personal file: a row that runs an action needs no text (personal-file-read)", _PFR_Actions)





; ===========================
; ===========================
; ======= 3/ Sections =======
; ===========================
; ===========================

_PFR_Sections() {
	X := _PFR_Line("x", "y"), Z := _PFR_Line("z", "t")
	for Row in [["", ""], ["# only a note", ""], [X, "", "a row under no section"],
		["[a]`n" . X, "", "a table is not a section"], ["[[a]]`n[b]`n" . X, "a=a:", "a table ends the section"],
		["[[a]]", "a=a:"], ["[[A]] # note`n" . X, "a=a: x>y/@2", "names are shown in small letters"],
		["[[a]]`n" . X . "`n[[b]]`n`n" . Z . "`n[[a]]`n" . Z, "a=a: x>y/@2 z>t/@7 | b=b: z>t/@5", "a section written twice is one"],
		["[[a]]`r`n" . X . "`r`n" . Z, "a=a: x>y/@2 z>t/@3", "Windows line ends"], ["[[a]]`r" . X . "`r" . Z, "a=a: x>y/@2 z>t/@3", "old Mac line ends"],
		[Chr(0xFEFF) . "[[a]]`n" . X, "a=a: x>y/@2", "a byte order mark"],
		['[_meta]`nsections_order = ["b", "gone", "A", "b", 3]`n[[a]]`n[[c]]`n[[b]]', "b=b: | a=a: | c=c:", "the saved order, then the others"],
		['[other]`nsections_order = ["b", "a"]`n[_meta]`nsections_order = ["a", "b"]`n[[a]]`n[[b]]', "a=a: | b=b:", "the order of another table is not the user's"],
		["[_meta]`nsections_order = [3]`n[[a]]`n[[3]]", "a=a: | 3=3:", "a number names no section"], ["[[a]]`nk = [[1]]`n" . X, "a=a: x>y/@3", "a list ends no section"],
		['[_meta.sections]`nA = "First"`nb = "Say \"hi\""`n[[a]]`n[[b]]', 'a=First: | b=Say "hi":', "descriptions"],
		['[_meta.sections.a]`ndescription = "Deep"`n[_meta.sections.b]`ndescription = 3`n[[a]]`n[[b]]', "a=Deep: | b=b:"]]
		AssertTrue(_PFR_Read(Row[1]) == Row[2], (Row.Length == 3 ? Row[3] . " / " : "") . _PFR_Read(Row[1]))
}
Test("personal file: sections, their names and their order (personal-file-read)", _PFR_Sections)

; A file with one line TOML refuses still shows what it holds; only saving is refused.
_PFR_DamagedFile() {
	X := _PFR_Line("x", "y"), Broken := "`nbroken line`n"
	for Row in [['[_meta]`nsections_order = [ "b" ,`n"A", "" ]' . Broken . "[[a]]`n[[b]]`n" . X, "b=b: x>y/@7 | a=a:"],
		['[_meta.sections]`nA = "First \"one\""`nb="Second"' . Broken . "[[a]]`n[[b]]", 'a=First "one": | b=Second:'],
		['[_meta.sections]`na = "First"`n[other]`nb = "Not a name"' . Broken . "[[a]]`n[[b]]", "a=First: | b=b:"],
		["[[a]]`n" . X . Broken . X, "a=a: x>y/@2 x>y/@4"],
		["[[a]]`n" . X . '`n"half = { output = 1 }`n' . X, "a=a: x>y/@2 x>y/@4", "a quote never closed"],
		["[[a]]`nk ] = 3`n" . X, "a=a: x>y/@3", "a bracket never opened"]]
		AssertTrue(_PFR_Read(Row[1]) == Row[2], _PFR_Read(Row[1]))
}
Test("personal file: a damaged file still shows its hotstrings (personal-file-read)", _PFR_DamagedFile)
