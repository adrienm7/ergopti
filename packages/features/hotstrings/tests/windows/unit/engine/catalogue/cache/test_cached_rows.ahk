; tests/unit/hotstrings/engine/catalogue/cache/test_cached_rows.ahk

; ==============================================================================
; MODULE: The Hotstrings Kept Ready for the Next Start
; DESCRIPTION:
; The shipped hotstrings are written to one flat file so that the next start is
; fast. Its exact text, what is read from the shipped files, and every damage
; that makes the driver read the shipped files again.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Shipped files =======
; ================================
; ================================

_CRW_Escapes() {
	for Text, Written in Map("", "", "a", "a", "\", "\\", "a`tb", "a\tb", "`r`n", "\r\n", "\t", "\\t", "`t\`n", "\t\\\n", "★", "★") {
		AssertExact(Written, _HsCacheEscape(Text))
		AssertExact(Text, _HsCacheUnescape(Written))
	}
	for Written, Text in Map("a\", "a\", "\x", "\x", "\", "\", "\\\", "\\", "x\ny", "x`ny", "\N", "\N", "\\n\n", "\n`n")
		AssertExact(Text, _HsCacheUnescape(Written), Written)
}
Test("cached hotstrings: a value on one line comes back whole (cached-rows)", _CRW_Escapes)

; One row: flags, trigger, output, final, repeat, case, priority, languages.
_CRW_Row(Row) => _HUI_Join(Row, ",")

_CRW_Entry(Trigger, Fields := "", Flags := "0000") {
	Yes(At) => SubStr(Flags, At, 1) == "1" ? "true" : "false"
	return '"' . Trigger . '" = { output = "o", is_word = ' . Yes(1) . ", auto_expand = " . Yes(2) . ", is_case_sensitive = " . Yes(3) . ", final_result = " . Yes(4) . Fields . " }`n"
}

_CRW_Read(Text) {
	Folder := _LCT_TempDir()
	try {
		FileAppend(Text, Folder . "a.toml", "UTF-8-RAW")
		Rows := _HotstringsCacheBuildRows(Map("Rolls", Folder . "a.toml", "gone", Folder . "none.toml"))
		Told := ""
		for Record in Rows.SourceOrder {
			AssertTrue(Rows[Record[1]] is Array)
			Told .= (Told == "" ? "" : " ") . Record[1] . "(" . _CRW_Row(Record[2]) . ")"
		}
		Total := 0
		for Key, List in Rows
			Total += List.Length
		AssertEqual(Rows.SourceOrder.Length, Total)
		AssertTrue(Rows.SourceOrderVersion && !Rows.HasOwnProp("SourceIndex"))
		return Told
	} finally DirDelete(Folder, true)
}

_CRW_Builds() {
	for Flags, Expected in Map("0000", "?,x,o,0,0,0,,", "1000", ",x,o,0,0,0,,", "0100", "*?,x,o,0,0,0,,", "0010", "?,x,o,0,0,1,,", "0001", "?,x,o,1,0,0,,", "1111", "*,x,o,1,0,1,,")
		AssertExact("rolls.a(" . Expected . ")", _CRW_Read("[[a]]`n" . _CRW_Entry("x", "", Flags)), Flags)
	AssertExact("rolls.a(?C,x,o,0,0,0,,)", _CRW_Read("[[a]]`n" . _CRW_Entry("x", ", is_case_sensitive_strict = true")))
	AssertExact("rolls.a(?,x,o,0,0,0,7,)", _CRW_Read("[[a]]`n" . _CRW_Entry("x", ", priority = 7")))
	AssertExact("rolls.a(?,x,o,0,0,0,,de,en)", _CRW_Read("[[a]]`n" . _CRW_Entry("x", ', conflicts = ["de", "en"]')))
	AssertExact("rolls.b(?,1,o,0,0,0,,) rolls.a(?,2,o,0,0,0,,) rolls.b(?,3,o,0,0,0,,)",
		_CRW_Read(_CRW_Entry("0") . "[_meta]`n" . _CRW_Entry("0") . "[_meta.sections.b]`n" . _CRW_Entry("0") . "# x`n`n[[ B ]] # note`r`n`t" . _CRW_Entry("1") . "[[a]]`n#" . _CRW_Entry("0")
			. "other = 1`n" . _CRW_Entry("2") . "[b]`n" . _CRW_Entry("3")), "in the order of the file")
	AssertExact("rolls.a(?," . Chr(34) . " `t,o,0,0,0,,)", _CRW_Read("[[a]]`n" . _CRW_Entry('\" \t')))
	AssertExact("", _CRW_Read(""))
	Refused(Told, Fields) => AssertExact("ValueError: A bundled hotstring entry " . Told . ": " . RTrim(_CRW_Entry("x", Fields), "`n"), _EXP_Answer(() => _CRW_Read("[[a]]`n" . _CRW_Entry("x", Fields))))
	Refused("carries action fields", ', action = "volume_up"')
	Refused("carries action fields", ', action = "no such action"')
	Refused("is a template", ", template = true")
	Refused("is turned off", ", enabled = false")
}
Test("cached hotstrings: each entry of a shipped file makes one row (cached-rows)", _CRW_Builds)





; ===============================
; ===============================
; ======= 2/ Written file =======
; ===============================
; ===============================

_CRW_HASH(Text := "") => CryptoSha256(Text)

; Rows of two sections, with their sources when Whole.
_CRW_Rows(Whole := true) {
	Rows := Map()
	First := ["*?", "a`t★", "b\c", true, false, true, 5, "de,en"], Second := ["", "x", "y", false, true, false, "", ""], Third := ["C", "z", "`n", false, false, false]
	Rows["rolls.a.b"] := [First], Rows["magic"] := [Second, Third]
	Rows.SourceOrder := [["magic", Second], ["rolls.a.b", First], ["magic", Third]]
	if Whole {
		Rows.SourceIndex := { path: "C:\index.toml", hash: _CRW_HASH("i") }
		Rows.SourceInventory := [{ category: "magic", path: "C:\t.toml", present: 1, hash: _CRW_HASH("m") }, { category: "rolls", path: "C:\r.toml", present: 0, hash: "-" }]
	}
	return Rows
}

global _CRW_LINES := "# source-order-v2`nmagic`t`t`tx`ty`t0`t1`t0`t`t`nrolls`ta.b`t*?`ta\t★`tb\\c`t1`t0`t1`t5`tde,en`nmagic`t`tC`tz`t\n`t0`t0`t0`t`t`n"

_CRW_Sources() => "# index-v1`tC:\\index.toml`t" . _CRW_HASH("i") . "`n# source-v1`tmagic`tC:\\t.toml`t1`t" . _CRW_HASH("m") . "`n# source-v1`trolls`tC:\\r.toml`t0`t-`n"

; Closes a cache text with its own proof, as a save does.
_CRW_Closed(Text, Sources := 2, Records := 3) => Text . "# receipt-v1`t" . Sources . "`t" . Records . "`t" . _CRW_HASH(Text) . "`n"

_CRW_Writes() {
	global _CRW_LINES
	Folder := _LCT_TempDir(), Path := Folder . "cache.tsv", Logged := []
	Write(Rows) {
		_HUI_With([[LoggerWarn, (Tag, Text, Values*) => Logged.Push(Tag . ": " . StrReplace(Format(Text, Values*), Path, "FILE"))]], () => _HotstringsCacheWriteTsv(Path, Rows))
		Found := FileExist(Path) ? FSReadUtf8Exact(Path) : "none"
		if FileExist(Path)
			FileDelete(Path)
		Left := 0
		loop files, Folder . "*"
			Left += 1
		AssertEqual(0, Left, "no copy is left")
		return Found
	}
	Refused(Why, Change) {
		Rows := _CRW_Rows()
		Change.Call(Rows)
		AssertExact("none", Write(Rows))
		AssertExact("Hotstrings: Could not write hotstring cache 'FILE' (" . Why . "); TOML path stays active.", _PRS_Take(Logged))
	}
	try {
		AssertExact(_CRW_LINES, Write(_CRW_Rows(false)))
		AssertExact(_CRW_Closed(_CRW_LINES . _CRW_Sources()), Write(_CRW_Rows()))
		AssertEqual(0, Logged.Length)
		; Half a receipt is no receipt: the rows are still written, without it.
		for Name in ["SourceIndex", "SourceInventory"] {
			Rows := _CRW_Rows()
			Rows.DeleteProp(Name)
			AssertExact(_CRW_LINES, Write(Rows), "without " . Name)
		}
		AssertEqual(0, Logged.Length)
		Refused("Hotstring cache source order is unavailable.", (Rows) => Rows.DeleteProp("SourceOrder"))
		for Hash in ["", "x", _CRW_HASH() . "0", StrUpper(_CRW_HASH())]
			Refused("hotstring index receipt is unavailable", ((Value, Rows) => Rows.SourceIndex.hash := Value).Bind(Hash))
		for Row in [["present", 2], ["present", "1"], ["present", -1], ["hash", "-"], ["hash", ""], ["present", 0]]
			Refused("hotstring source receipt is unavailable", ((Name, Value, Rows) => Rows.SourceInventory[1].%Name% := Value).Bind(Row*))
		Refused("hotstring source receipt is unavailable", (Rows) => Rows.SourceInventory[2].hash := _CRW_HASH())
		_EXP_WithPorts(Map(CryptoSha256, (This, Text) => SubStr(Text, 1, 2) == "# " ? "no" : Format("{:064}", 0)), () => Refused("hotstring cache receipt checksum is unavailable", (*) => 0))
		Published(This, Target, Text, Suffix, &Detail, Rest*) {
			AssertExact(Path, Target)
			AssertTrue(RegExMatch(Suffix, "^\." . A_ScriptHwnd . "-\d+\.tmp$") == 1)
			Detail := "no luck"
			return 0
		}
		_EXP_WithPorts(Map(FSWriteReplaceOwned, Published), () => Refused("hotstring cache publication was not fully acknowledged: no luck", (*) => 0))
		for Read in [0, "other", StrUpper(_CRW_LINES)]
			_HUI_With([[_FSReadUtf8ExactHandle, ((Value, *) => Value).Bind(Read)]],
				() => Refused("hotstring cache publication was not fully acknowledged: owned text publication preflight refused", (*) => 0))
	} finally DirDelete(Folder, true)
}
Test("cached hotstrings: the written file is exact, proofs included (cached-rows)", _CRW_Writes)





; ============================
; ============================
; ======= 3/ Read back =======
; ============================
; ============================

_CRW_Reads() {
	global _CRW_LINES
	Told(Rows) {
		Text := ""
		for Record in Rows.SourceOrder
			Text .= Record[1] . "(" . _CRW_Row(Record[2]) . ") "
		return Text . Rows.SourceInventory.Length . Rows.SourceReceiptComplete . Rows.SourceOrderVersion . Rows.HasOwnProp("SourceIndex")
	}
	Lines := "magic.(,x,y,0,1,0,,) rolls.a.b(*?,a`t★,b\c,1,0,1,5,de,en) magic.(C,z,`n,0,0,0,,) "
	AssertExact(Lines . "0010", Told(_HotstringsCacheReadTsv(_CRW_LINES)))
	Rows := _HotstringsCacheReadTsv(_CRW_Closed(_CRW_LINES . _CRW_Sources()))
	AssertExact(Lines . "2111", Told(Rows))
	AssertExact("2 1", Rows["magic."].Length . " " . Rows["rolls.a.b"].Length)
	AssertExact("C:\index.toml " . _CRW_HASH("i"), Rows.SourceIndex.path . " " . Rows.SourceIndex.hash)
	Text := ""
	for Source in Rows.SourceInventory
		Text .= Source.category . "|" . Source.path . "|" . Source.present . "|" . Source.hash . " "
	AssertExact("magic|C:\t.toml|1|" . _CRW_HASH("m") . " rolls|C:\r.toml|0|- ", Text)
	AssertTrue(Rows.SourceInventory[1].present is Integer)
	Spaced := _CRW_LINES . "`n" . _CRW_Sources()
	AssertExact(Lines . "2111", Told(_HotstringsCacheReadTsv(_CRW_Closed(Spaced) . "`n`n")), "empty lines count in the proof")
	AssertExact("0010", Told(_HotstringsCacheReadTsv("# source-order-v2`n")))
	Head := "# source-order-v2`n"
	Windows := Head . StrReplace(SubStr(_CRW_LINES, StrLen(Head) + 1), "`n", "`r`n")
	AssertExact(Lines . "0010", Told(_HotstringsCacheReadTsv(Windows)), "records ended by CR LF")
	for Priority, Read in Map("0", "0", "100", "100")
		AssertExact(Read, _HotstringsCacheReadTsv("# source-order-v2`na`tb`t`tx`ty`t0`t0`t0`t" . Priority . "`t`n")["a.b"][1][7])
}
Test("cached hotstrings: the written file is read back whole (cached-rows)", _CRW_Reads)

_CRW_Damages() {
	global _CRW_LINES
	Head := "# source-order-v2`n", Sources := _CRW_Sources(), Whole := _CRW_LINES . Sources
	Refused(Why, Text) => AssertExact("ValueError: Hotstring cache " . Why, _EXP_Answer(() => _HotstringsCacheReadTsv(Text)), "« " . StrReplace(Text, "`n", " / ") . " »")
	Header := "source-order header is invalid."
	Refused(Header, ""), Refused(Header, "# source-order-v1`n"), Refused(Header, "# Source-order-v2`n"), Refused(Header, "# source-order-v2`r`n"), Refused(Header, "# source-order-v2")
	Refused("receipt is not terminal.", _CRW_Closed(Whole) . "x")
	Proof := "source receipt is incomplete.", Hash := _CRW_HASH(Whole)
	Refused(Proof, _CRW_Closed(_CRW_LINES, 0)), Refused(Proof, _CRW_Closed(Whole, 1)), Refused(Proof, _CRW_Closed(Whole, 2, 4)), Refused(Proof, _CRW_Closed(Whole, "02"))
	Refused(Proof, _CRW_Closed(Whole, 2, "03")), Refused(Proof, Whole . "# receipt-v1`t2`t3`t" . Hash . "`tx`n"), Refused(Proof, Whole . "# receipt-v1`t2`t3`t" . _CRW_HASH("x") . "`n")
	Refused(Proof, Whole . "# receipt-v1`t2`t3`tx`n"), Refused(Proof, StrReplace(_CRW_Closed(Whole), "magic`t`t`tx", "magic`t`t`tX"))
	Index := "index receipt is invalid.", Line := "# index-v1`tC:\\i`t" . _CRW_HASH()
	Refused(Index, Head . Line . "`tx`n"), Refused(Index, Head . "# index-v1`tC:\\i`n"), Refused(Index, Head . "# index-v1`tC:\\i`tx`n"), Refused(Index, Head . Line . "`n" . Line . "`n")
	Refused("index path is invalid.", Head . "# index-v1`t`t" . _CRW_HASH() . "`n")
	Entry := "source receipt is invalid.", Row := "# source-v1`tm`tC:\\m`t", Head .= Line . "`n"
	Refused(Entry, "# source-order-v2`n" . Row . "0`t-`n"), Refused(Entry, Head . Row . "0`t-`tx`n"), Refused(Entry, Head . Row . "2`t-`n"), Refused(Entry, Head . Row . "1.0`t" . _CRW_HASH() . "`n")
	Refused(Entry, Head . Row . "1`t-`n"), Refused(Entry, Head . Row . "0`t" . _CRW_HASH() . "`n"), Refused(Entry, Head . Row . "00`t-`n")
	Twice := "source receipt is duplicated or empty.", Row .= "0`t-`n"
	Refused(Twice, Head . Row . Row), Refused(Twice, Head . Row . StrReplace(Row, "`tm`t", "`tn`t")), Refused(Twice, Head . Row . StrReplace(Row, "C:\\m", "C:\\n"))
	Refused(Twice, Head . Row . StrReplace(StrReplace(Row, "`tm`t", "`tn`t"), "C:\\m", "c:/M")), Refused(Twice, Head . StrReplace(Row, "`tm`t", "`t`t")), Refused(Twice, Head . StrReplace(Row, "C:\\m", ""))
	Refused("rules cannot follow their source inventory.", Head . "a`tb`t`tx`ty`t0`t0`t0`t`t`n")
	Refused("source receipt has no terminal proof.", Whole)
	Of(Priority, Languages, Rest := "") => "# source-order-v2`na`tb`t`tx`ty`t0`t0`t0`t" . Priority . "`t" . Languages . Rest . "`n"
	Refused("record has an invalid column count.", Of("", "", "`t")), Refused("record has an invalid column count.", "# source-order-v2`na`tb`n")
	for Tag in ["DE", "d", "de,", "de en", "de,e", "deu", ",de"]
		Refused("contains an invalid conflicts tag.", Of("", Tag))
	for Priority in ["101", "x", "-1", "5.0", " 5", "99999999999999999999"]
		Refused("contains an invalid priority literal.", Of(Priority, ""))
}
Test("cached hotstrings: a damaged file is refused with its reason (cached-rows)", _CRW_Damages)
