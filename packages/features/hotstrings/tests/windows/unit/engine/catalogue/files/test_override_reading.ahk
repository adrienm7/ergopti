; tests/unit/hotstrings/engine/catalogue/files/test_override_reading.ahk

; ==============================================================================
; MODULE: What Is Read From the Override File
; DESCRIPTION:
; Each setting of the override file, the values that are ignored and what the
; log says of them, the names that are refused, and the files a save must not
; rewrite because it would lose something the user wrote there.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ Settings read =======
; ================================
; ================================

; Every category and section with the settings that are set, in a fixed order.
_ORF_Tree(Overrides) {
	Text := ""
	for Name, Entry in Overrides {
		Text .= (Text == "" ? "" : " ") . Name . _ORF_Fields(Entry)
		for Section, Record in Entry.Sections
			Text .= " ." . Section . _ORF_Fields(Record)
	}
	return Text
}

_ORF_Fields(Record) {
	Text := ""
	for Name in ["Delay", "PendingOffset", "StoredOffset", "LegacyDelay", "Color", "ShowTooltip", "Priority"] {
		Value := Record.%Name%
		if !(Value is String) || Value != ""
			Text .= (Text == "" ? "" : ",") . ["d", "p", "s", "l", "c", "t", "r"][A_Index] . (Value is Number ? Format("{:g}", Value) : Value)
	}
	return "(" . Text . ")"
}

_ORF_Reads() {
	Q := Chr(34)
	Body(Path, Logged) {
		for Row in [
			["", ""],
			["[rolls]`ndelay_offset = -0.5`ncolor = 'red'`nshow_tooltip = false`npriority = 0`n", "rolls(p-0.5,cred,t0,r0)"],
			["[Rolls]`npriority = 100`n[rolls.Names]`nshow_tooltip = true`npriority = 5`n[ROLLS.names]`ncolor = 'x'`n", "rolls(r100) .names(cx,t1,r5)"],
			["[rolls]`ndelay_unlimited = true`ndelay_offset = 0`ndelay = 0`n", "rolls(d0,p0,l0)"],
			["[rolls]`ndelay_unlimited = false`n", "rolls()"],
			["[rolls]`ndelay_unlimited = 1`nshow_tooltip = 1`ncolor = 1`ndelay_offset = '1'`n", "rolls()"],
			["[rolls]`ndelay_offset = 4294968`n[rolls.a]`ndelay_offset = -4294968`n[rolls.b]`ndelay_offset = -4294967`n", "rolls() .a() .b(p-4.29497e+06)"],
			["[rolls.names]`npriority = 1`n", "rolls() .names(r1)"],
			["[ext.Demo]`npriority = 1`n[EXT.demo.Main]`npriority = 2`n", "ext.demo(r1) .main(r2)"],
			["ext = 5`nrolls = 5`n", ""],
			["[ext]`ndemo = 5`n", ""],
			["['a b']`npriority = 1`n[rolls.'a b']`npriority = 1`n[rolls.'']`npriority = 1`n[ext.'a b']`npriority = 1`n", "rolls()"],
			["[__global__]`npriority = 1`n[__global__.sub]`npriority = 1`n[rolls]`n", "rolls()"]] {
			_ORL_Write(Path, Row[1])
			AssertExact(Row[2], _ORF_Tree(_ParseOverrides(Path)), "« " . StrReplace(Row[1], "`n", " / ") . " »")
			AssertEqual(0, Logged.Length)
		}
		FileDelete(Path)
		AssertExact("", _ORF_Tree(_ParseOverrides(Path)), "no file")
		AssertExact("", _ORF_Tree(_ParseOverrides("")), "no place for one")
	}
	_ORL_With("", Body)
}
Test("override file: each valid setting is read, in any case (override-reading)", _ORF_Reads)

_ORF_Ignored() {
	Body(Path, Logged) {
		Told(Line, Expected) {
			_ORL_Write(Path, "[rolls]`n" . Line . "`n")
			AssertExact("rolls()", _ORF_Tree(_ParseOverrides(Path)))
			AssertExact("WARN HotstringsConfig: A hotstrings_config.toml " . Expected, _PRS_Take(Logged))
		}
		Told("delay = -1", "delay '-1' is refused (below_minimum, 0 to 3600 s); it is ignored.")
		Told("delay = 3601", "delay '3601' is refused (above_maximum, 0 to 3600 s); it is ignored.")
		Told("delay = 'x'", "delay 'x' is refused (wrong_type, 0 to 3600 s); it is ignored.")
		Told("delay = [1]", "delay 'Array' is refused (wrong_type, 0 to 3600 s); it is ignored.")
		Told("priority = 101", "priority '101' is refused (not a whole number in the declared range); it is ignored.")
		Told("priority = 'x'", "priority 'x' is refused (not a whole number in the declared range); it is ignored.")
		Told("priority = true", "priority 'TOML_Bool' is refused (not a whole number in the declared range); it is ignored.")
	}
	_ORL_With("", Body)
}
Test("override file: a wrong delay or rank is ignored and the log says so (override-reading)", _ORF_Ignored)

; A file that is not valid stops the reading of the whole file.
_ORF_Broken() {
	Body(Path, Logged) {
		Read() => _EXP_Answer(() => _ORF_Tree(_ParseOverrides(Path)))
		_ORL_Write(Path, "[rolls]`npriority = 1`nlost words`n")
		AssertExact("ValueError: The override file contains an uninterpreted TOML record.", Read())
		File := FileOpen(Path, "w"), File.RawWrite(Buffer(3, 0xFF)), File.Close()
		AssertExact("ValueError: Hotstring overrides must be readable exact UTF-8.", Read())
		_ORL_Write(Path, "[rolls")
		AssertContains(Read(), "ValueError")
	}
	_ORL_With("", Body)
}
Test("override file: a broken file is not read in part (override-reading)", _ORF_Broken)

_ORF_OlderDelimiters() {
	Body(Path, Logged) {
		for Row in [["[__global__]`nword_delimiters = 'ab'`nconsumed_delimiters = 'c'`n", "ab", "c"], ["[__global__]`nword_delimiters = 5`nconsumed_delimiters = 'c'`n", "", "c"],
			["[__global__]`nword_delimiters = 'ab'`nconsumed_delimiters = 5`n", "ab", ""], ["[__global__]`n", "", ""], ["__global__ = 'x'`n", "", ""], ["[rolls]`nword_delimiters = 'ab'`n", "", ""]] {
			_ORL_Write(Path, Row[1])
			_ParseOverrides(Path, &Older)
			AssertExact(Row[2] . "|" . Row[3], Older.Word . "|" . Older.Consumed, "file " . A_Index)
			AssertExact(Row[2] . "|" . Row[3], _ParseGlobalKey(Path, "word_delimiters") . "|" . _ParseGlobalKey(Path, "consumed_delimiters"), "one key " . A_Index)
		}
		AssertExact("", _ParseGlobalKey("", "word_delimiters") . _ParseGlobalKey(Path . ".none", "word_delimiters"))
		AssertExact("", _ParseGlobalKey("C:\a|b.toml", "word_delimiters"), "a name no file can have holds no key")
		; A name without a folder is read from the working folder, whatever it is.
		SplitPath(Path, , &Folder)
		_ORL_Write(Folder . "\mutated", "[__global__]`nword_delimiters = 'ab'`n")
		Working := A_WorkingDir
		SetWorkingDir(Folder)
		try Found := _ParseGlobalKey("mutated", "word_delimiters")
		finally SetWorkingDir(Working)
		AssertExact("ab", Found, "a file named from the working folder")
	}
	_ORL_With("", Body)
}
Test("override file: the delimiters of an earlier version are read apart (override-reading)", _ORF_OlderDelimiters)

_ORF_SortedNames() {
	Names := ["b", "A", "a", "B"]
	_SortStringsInPlace(Names)
	AssertExact("A a b B", _HUI_Join(Names, " "), "names alike but for case keep their order")
}
Test("override file: names are sorted and keep their order when alike (override-reading)", _ORF_SortedNames)





; ========================
; ========================
; ======= 2/ Names =======
; ========================
; ========================

_ORF_Names() {
	for Row in [["rolls", "", 1], ["Ro_l-1", "Na_m-2", 1], ["ext.demo", "a", 1], ["ext.De_m-1", "", 1], ["ext", "", 0], ["EXT", "", 0], ["__global__", "", 0], ["ext.", "", 0],
		["ext.a.b", "", 0], ["Ext.a", "", 0], ["a.b", "", 0], ["", "", 0], ["a b", "", 0], ["é", "", 0], [3, "", 0], ["rolls", 3, 0], ["rolls", "a.b", 0], ["rolls", " ", 0], ["rolls", "a ", 0]]
		AssertEqual(Row[3], _HotstringsOverrideIdentifiersAreValid(Row[1], Row[2]) ? 1 : 0, Row[1] . " / " . Row[2])
	Entry(Sections) => { Sections: Sections }
	for Row in [[Map(), ""], [Map("rolls", Entry(Map("a", 1))), ""], [Map("a b", Entry(Map())), "invalid category identifier"], [Map("rolls", 5), "category 'rolls' has no section Map"],
		[Map("rolls", {}), "category 'rolls' has no section Map"], [Map("rolls", Entry([])), "category 'rolls' has no section Map"],
		[Map("rolls", Entry(Map("a", 1, "a b", 1))), "invalid section identifier under category 'rolls'"]] {
		AssertEqual(Row[2] == "", _HotstringsOverrideCandidateIdentifiersAreValid(Row[1], &Why))
		AssertExact(Row[2], Why)
	}
}
Test("override file: a category or a section has a plain name (override-reading)", _ORF_Names)





; ===================================
; ===================================
; ======= 3/ Files left alone =======
; ===================================
; ===================================

; Why a save would lose something of a file, « ok » when it would not.
_ORF_Losses() {
	Section := "an unsupported category override tree", Pack := "an unsupported extension override tree"
	Older := "legacy delimiter strings have no matching durable migration receipt"
	Reason(Path, Receipt*) => _HotstringsOverrideSourceIsRepresentable(Path, &Why, Receipt*) == true ? "ok" . Why : Why
	Body(Path, Logged) {
		for Text, Expected in Map("", "ok", "[rolls]`ndelay_offset = -1`ndelay = 2`ndelay_unlimited = false`nshow_tooltip = true`ncolor = 'x'`npriority = 1`n[rolls.a]`npriority = 1`n", "ok",
			"[rolls]`ndelay_offset = 'x'`n", Section, "[rolls]`ndelay_offset = 4294968`n", Section, "[rolls]`ndelay_offset = -4294968`n", Section, "[rolls]`ndelay = -1`n", Section,
			"[rolls]`ndelay = 'x'`n", Section, "[rolls]`ndelay_unlimited = 1`n", Section, "[rolls]`nshow_tooltip = 1`n", Section, "[rolls]`ncolor = 1`n", Section, "[rolls]`npriority = 101`n", Section,
			"[rolls]`nother = 1`n", Section, "[rolls.a]`nother = 1`n", Section, "[rolls.a.b]`n", Section, "[rolls.'']`n", Section, "[rolls.'a b']`n", Section, "['a b']`n", Section, "rolls = 1`n", Section,
			"[rolls]`n[Rolls]`n", Section, "[rolls.a]`n[rolls.A]`n", Section, "[ext.demo]`npriority = 1`n[ext.demo.a]`npriority = 1`n", "ok", "[ext.demo]`nother = 1`n", Pack, "[ext]`ndemo = 1`n", Pack,
			"[ext.demo]`n[ext.Demo]`n", Pack, "ext = 1`n", Section, "lost words`n", "an uninterpreted TOML record", "__global__ = 1`n", "an unsupported reserved global value",
			"[__global__]`nother = 'x'`n", "an unowned reserved global leaf", "[__global__]`nword_delimiters = 1`n", "an unowned reserved global leaf",
			"[__global__]`nconsumed_delimiters = 1`n", "an unowned reserved global leaf", "[__global__]`nword_delimiters = ''`nconsumed_delimiters = ''`n", "ok",
			"[__global__]`nword_delimiters = 'a'`n", Older, "[__global__]`nconsumed_delimiters = 'a'`n", Older) {
			_ORL_Write(Path, Text)
			AssertExact(Expected, Reason(Path), "« " . StrReplace(Text, "`n", " / ") . " »")
		}
		_ORL_Write(Path, "[__global__]`nword_delimiters = 'a'`nconsumed_delimiters = 'b'`n[rolls]`nother = 1`n")
		Of(Word, Consumed) => { Word: Word, Consumed: Consumed }
		AssertExact(Section, Reason(Path, Of("a", "b")), "what follows the older delimiters is looked at too")
		_ORL_Write(Path, "[__global__]`nword_delimiters = 'a'`nconsumed_delimiters = 'b'`n")
		AssertExact("ok", Reason(Path, Of("a", "b")))
		for Receipt in [Of("A", "b"), Of("a", "B"), Of(1, "b"), Of("a", 1), { Word: "a" }, { Consumed: "b" }, "a", 0]
			AssertExact(Older, Reason(Path, Receipt), "receipt " . A_Index)
		_ORL_Write(Path, "[__global__]`nword_delimiters = 'a'`n")
		AssertExact("ok", Reason(Path, Of("a", "")), "one kind of delimiters alone")
		for Text in ["[__global__]`n", "[rolls]`n[ext.rolls]`n"] {
			_ORL_Write(Path, Text)
			AssertExact("ok", Reason(Path), "« " . StrReplace(Text, "`n", " / ") . " »")
		}
		FileDelete(Path)
		AssertExact("ok", Reason(Path))
	}
	_ORL_With("", Body)
}
Test("override file: a file holding something else is not rewritten (override-reading)", _ORF_Losses)
