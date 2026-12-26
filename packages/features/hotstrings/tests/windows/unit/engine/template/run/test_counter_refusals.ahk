; tests/unit/hotstrings/engine/template/run/test_counter_refusals.ahk

; ==============================================================================
; MODULE: Template Counters: Refusals And Order
; DESCRIPTION:
; When the file of the counters cannot be read or trusted: no value is given, the
; file is left as it is, and the log says which of the reasons it was.
; ==============================================================================

#Requires AutoHotkey v2.0





; =====================================
; =====================================
; ======= 1/ Reading and saving =======
; =====================================
; =====================================

_TCR_File(Body) {
	Folder := A_Temp . "\template_counter_refusals_" . ProcessExist()
	DirCreate(Folder)
	try return Body.Call(Folder . "\counters.json", Folder)
	finally DirDelete(Folder, true)
}

; Runs Body and returns what it logged.
_TCR_Logged(Body) {
	Lines := []
	Note := (Level) => (Args*) => Lines.Push(Level . ":" . _HUI_Join(Args))
	_HUI_With([[LoggerError, Note("error")], [LoggerDebug, Note("debug")]], Body)
	return _HUI_Join(Lines, " / ")
}

; A file with this content refuses both uses, says why and stays as it was.
_TCR_Refused(Path, Content, Why) {
	FileOpen(Path, "w", "UTF-8-RAW").Write(Content)
	AssertExact("error:HsTemplate|" . Why, _TCR_Logged(() => AssertExact("", HsTplCountersNext(Path, "a"), Content)), Content)
	AssertExact("error:HsTemplate|" . Why, _TCR_Logged(() => AssertTrue(HsTplCountersCommit(Path, [Map("counter", "a", "value", 2)]) == false)))
	AssertExact(0, _HsTplCountersRead(Path), "a file that cannot be trusted")
	AssertExact(Content, FileRead(Path, "UTF-8"), "it is left as it was")
}

_TCR_Damaged() {
	_TCR_File(Body)
	Body(Path, Folder) {
		Layout := "The template counters file has another layout; counters are refused."
		Value := "The template counters file holds an invalid value; counters are refused."
		Syntax := "The template counters file is not JSON; counters are refused until it is fixed."
		for Row in [["{", Syntax], ["", Syntax], ["[1]", Layout], ['{"counters":{}}', Layout], ['{"version":1}', Layout], ['{"counters":[],"version":1}', Layout], ['{"counters":{},"version":2}', Layout],
			['{"counters":{"a":-1},"version":1}', Value], ['{"counters":{"a":"1"},"version":1}', Value], ['{"counters":{"a":1.5},"version":1}', Value], ['{"counters":{"a":1,"b":null},"version":1}', Value]]
			_TCR_Refused(Path, Row*)
		FileOpen(Path, "w", "UTF-8-RAW").Write('{"counters":{"a":0,"B":41},"version":1}')
		AssertExact("", _TCR_Logged(() => AssertExact("1 42 1", HsTplCountersNext(Path, "a") . " " . HsTplCountersNext(Path, "B") . " " . HsTplCountersNext(Path, "b"))), "the next values, by exact name")
	}
}
Test("template counters: each way a file cannot be trusted (template-counter-refusals)", _TCR_Damaged)

_TCR_Unreadable() {
	global FS_STATUS_ABSENT, FS_STATUS_OK
	Refused := () => _HUI_With([[FSReadWithStatus, (Path) => Map("status", "denied")]], () => (AssertExact("", HsTplCountersNext("x", "a"))))
	AssertExact("error:HsTemplate|The template counters file cannot be read; counters are refused.", _TCR_Logged(Refused))
	_TCR_Logged(() => _HUI_With([[FSReadWithStatus, (Path) => Map("status", "denied")]], () => AssertExact(0, _HsTplCountersRead("x"))))
	; The write is told what was read, so that a file changed since is not overwritten.
	Asked := []
	Write(Path, Text, Source) {
		Asked.Push(Path . " " . RTrim(Text, "`n") . " " . Source["status"] . " " . Source.Get("content", "none"))
		return Map("committed", Asked.Length > 2, "detail", "changed")
	}
	Commit(Read) => () => _HUI_With([[FSReadWithStatus, (Path) => Read], [FSWriteIfUnchanged, Write]], () => HsTplCountersCommit("p", [Map("counter", "a", "value", 3), Map("counter", "c", "value", 1)]))
	Failed := "error:HsTemplate|The template counters file was not written ({1}); {2} counter(s) keep their value.|changed|2"
	AssertExact(Failed, _TCR_Logged(Commit(Map("status", FS_STATUS_ABSENT))))
	Content := '{"counters":{"b":2,"a":1},"version":1}'
	AssertExact(Failed, _TCR_Logged(Commit(Map("status", FS_STATUS_OK, "content", Content))))
	AssertExact("debug:HsTemplate|Persisted {1} template counter(s).|2", _TCR_Logged(Commit(Map("status", FS_STATUS_OK, "content", Content))))
	AssertExact('p {"counters":{"a":3,"c":1},"version":1} ' . FS_STATUS_ABSENT . " none", Asked[1])
	AssertExact('p {"counters":{"a":3,"b":2,"c":1},"version":1} ' . FS_STATUS_OK . " " . Content, Asked[2])
	Verdict(Written) => _HUI_With([[FSReadWithStatus, (Path) => Map("status", FS_STATUS_ABSENT)], [FSWriteIfUnchanged, (*) => Map("committed", Written, "detail", "")]], () => HsTplCountersCommit("p", [Map("counter", "a", "value", 3)]))
	AssertTrue(Verdict(true) == true && Verdict(false) == false, "whether it was written")
	AssertExact("", _TCR_Logged(() => AssertTrue(HsTplCountersCommit("no such folder", []) == true)), "nothing to write is a success")
}
Test("template counters: a file that cannot be read or changed meanwhile (template-counter-refusals)", _TCR_Unreadable)

_TCR_FileText() {
	global _ConfigDir
	_TXP_AssertAll("the file", (Which) => HsTplCountersEncode([Map(), Map("a", 1), Map("b", 1, "B", 2, "a", 3, "é", 4)][Which]), [[1, '{"counters":{},"version":1}' . "`n"], [2, '{"counters":{"a":1},"version":1}' . "`n"], [3, '{"counters":{"B":2,"a":3,"b":1,"é":4},"version":1}' . "`n"]])
	Saved := _ConfigDir
	try {
		_ConfigDir := "C:\Config\"
		Trimmed := HsTplCountersPath()
		_ConfigDir := "C:\Config"
		AssertExact(Trimmed, HsTplCountersPath(), "a last backslash changes nothing")
		AssertExact("C:\Config\" . Identifiers.HotstringTemplate.COUNTERS_FILE, Trimmed, "beside the configuration")
	} finally _ConfigDir := Saved
}
Test("template counters: the file, its names sorted (template-counter-refusals)", _TCR_FileText)
