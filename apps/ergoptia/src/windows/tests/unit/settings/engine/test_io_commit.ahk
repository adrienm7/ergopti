; tests/unit/settings/engine/test_io_commit.ahk

; ==============================================================================
; MODULE: Commit gateway outcomes
; DESCRIPTION:
; What a targeted configuration commit answers, what it tells the user, which
; recovery callbacks run and in which order, and that a refused writer leaves
; the file, the live state and the path lease as they were.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\support\long_temp.ahk





; ===========================
; ===========================
; ======= 1/ Fixtures =======
; ===========================
; ===========================

global _TIOC_Events := []
global _TIOC_Notices := []
global _TIOC_Serial := 0

; A fresh private file holding Content, so every case owns its own path.
_TIOC_File(Content := "[keep]`nvalue = 1`n") {
	global _TIOC_Events, _TIOC_Notices, _TIOC_Serial
	_TIOC_Events := [], _TIOC_Notices := []
	_TIOC_Serial += 1
	Path := TestLongTemp() . "\io_commit_" . A_TickCount . "_" . _TIOC_Serial . ".toml"
	try FileDelete(Path)
	FileAppend(Content, Path, "UTF-8-RAW")
	return Path
}

_TIOC_Note(Name, Result, *) {
	global _TIOC_Events
	_TIOC_Events.Push(Name)
	return Result
}

_TIOC_Fn(Name, Result := true) => _TIOC_Note.Bind(Name, Result)

_TIOC_Writer(Results, Path, Updates) {
	global _TIOC_Events
	Value := Updates.Length ? Updates[1].Value : ""
	_TIOC_Events.Push("write:" . Value)
	return Results.RemoveAt(1)
}

_TIOC_Notify(Message, Options) {
	global _TIOC_Notices
	_TIOC_Notices.Push(Map("message", Message, "title", Options["title"], "level", Options["level"]))
}

_TIOC_Rows(Value) => [{ Section: "a", Key: "b", Value: Value }]

_TIOC_Trace() {
	global _TIOC_Events
	Trace := ""
	for Event in _TIOC_Events
		Trace .= (Trace == "" ? "" : ",") . Event
	return Trace
}

; Runs Callback with every log line collected, and returns the joined lines.
_TIOC_Logged(Callback) {
	global _LOGGER_TEST_SINK
	Lines := [], Prior := _LOGGER_TEST_SINK
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Callback.Call()
	finally _LOGGER_TEST_SINK := Prior
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	return Text
}

_TIOC_AssertNotice(Key) {
	global _TIOC_Notices
	AssertEqual(1, _TIOC_Notices.Length, "exactly one notice reaches the user")
	AssertEqual(t(Key), _TIOC_Notices[1]["message"])
	AssertEqual(t("paths_editor.save_failed_title"), _TIOC_Notices[1]["title"])
	AssertEqual("error", _TIOC_Notices[1]["level"])
}

_TIOC_AssertFree(Path) {
	Token := _ConfigWriteLeaseTryAcquire(Path, "io-probe")
	AssertTrue(Token is Object, "the path lease must be free afterwards")
	_ConfigWriteLeaseRelease(Token)
}

; One commit with every callback recorded. Spec keys override the defaults.
_TIOC_Commit(Path, Spec, Context := "the case") {
	return ConfigCommitUpdates(Path, _TIOC_Rows("new"), Context,
		_TIOC_Writer.Bind(Spec.Get("writes", [true])), _TIOC_Notify,
		Spec.Get("publish", _TIOC_Fn("publish")), Spec.Get("finalize", _TIOC_Fn("finalize")),
		Spec.Get("compensate", _TIOC_Fn("compensate")))
}





; ===================================
; ===================================
; ======= 2/ Targeted commits =======
; ===================================
; ===================================

_TIOC_SuccessRunsForwardPathOnly() {
	global _TIOC_Notices
	Path := _TIOC_File()
	AssertTrue(_TIOC_Commit(Path, Map()))
	AssertEqual("write:new,finalize,publish", _TIOC_Trace())
	AssertEqual(0, _TIOC_Notices.Length)
	_TIOC_AssertFree(Path)
	FileDelete(Path)
}
Test("io commit: a success writes, finalizes then publishes", _TIOC_SuccessRunsForwardPathOnly)

_TIOC_RefusedWriterCompensates() {
	for Answer in [false, 0, "1", 2] {
		Path := _TIOC_File()
		AssertFalse(_TIOC_Commit(Path, Map("writes", [Answer])))
		AssertEqual("write:new,compensate", _TIOC_Trace())
		_TIOC_AssertNotice("dialog.bulk_toggle.save_failed")
		AssertEqual("[keep]`nvalue = 1`n", FileRead(Path, "UTF-8"))
		_TIOC_AssertFree(Path)
		FileDelete(Path)
	}
}
Test("io commit: only the writer answer 1 counts as written", _TIOC_RefusedWriterCompensates)

_TIOC_FailedCompensationSaysStateMayDiffer() {
	for Compensate in [_TIOC_Fn("compensate", false), _TIOC_Fn("compensate", "1"),
			(*) => _TIOC_Raise("boom")] {
		Path := _TIOC_File()
		AssertFalse(_TIOC_Commit(Path, Map("writes", [false], "compensate", Compensate)))
		_TIOC_AssertNotice("onboarding.error.write_failed")
		FileDelete(Path)
	}
}
_TIOC_Raise(Message, *) {
	throw Error(Message)
}
Test("io commit: a failed compensation reports a partial save", _TIOC_FailedCompensationSaysStateMayDiffer)

_TIOC_FinalizeRefusalKeepsDurableButDoesNotPublish() {
	for Finalize in [_TIOC_Fn("finalize", false), _TIOC_Fn("finalize", "1"), _TIOC_Raise.Bind("native gone")] {
		Path := _TIOC_File()
		AssertFalse(_TIOC_Commit(Path, Map("finalize", Finalize)))
		AssertFalse(InStr(_TIOC_Trace(), "publish"), "a refused finalization publishes nothing")
		AssertFalse(InStr(_TIOC_Trace(), "compensate"), "no rollback batch means no compensation")
		_TIOC_AssertNotice("onboarding.error.write_failed")
		_TIOC_AssertFree(Path)
		FileDelete(Path)
	}
}
Test("io commit: a refused finalization never publishes", _TIOC_FinalizeRefusalKeepsDurableButDoesNotPublish)

_TIOC_PublishFailureIsReported() {
	Path := _TIOC_File()
	Log := _TIOC_Logged(() => AssertFalse(_TIOC_Commit(Path, Map("publish", _TIOC_Raise.Bind("swap broke")),
		"publish case")))
	_TIOC_AssertNotice("onboarding.error.write_failed")
	AssertContains(Log, "the durable write succeeded but live publication failed: swap broke")
	_TIOC_AssertFree(Path)
	FileDelete(Path)
}
Test("io commit: a throwing publication reports the durable write", _TIOC_PublishFailureIsReported)

; A background save refused for a setting written twice says so in the log only. The
; next failure is another change's, stopped before or after its own writer.
_TIOC_EarlierRefusalIsNotTheCause() {
	global _TomlCaseTwinRefusal
	for Stop in [{ Spec: Map("publish", _TIOC_Raise.Bind("swap broke")), Busy: false, Key: "onboarding.error.write_failed" },
			{ Spec: Map(), Busy: true, Key: "dialog.bulk_toggle.save_failed" }] {
		Path := _TIOC_File()
		Token := Stop.Busy ? _ConfigWriteLeaseTryAcquire(Path, "io-probe") : 0
		_TomlCaseTwinRefusal := "settings.A.enabled"
		try AssertFalse(_TIOC_Commit(Path, Stop.Spec))
		finally {
			if Stop.Busy
				_ConfigWriteLeaseRelease(Token)
		}
		_TIOC_AssertNotice(Stop.Key)
		FileDelete(Path)
	}
}
Test("io commit: a failure never names the setting an earlier write was refused for", _TIOC_EarlierRefusalIsNotTheCause)

_TIOC_BusyPathCompensatesWithoutWriting() {
	global _TIOC_Events
	Path := _TIOC_File()
	Holder := _ConfigWriteLeaseTryAcquire(Path, "io-probe")
	Log := _TIOC_Logged(() => AssertFalse(_TIOC_Commit(Path, Map(), "busy case")))
	_ConfigWriteLeaseRelease(Holder)
	AssertEqual("compensate", _TIOC_Trace())
	AssertContains(Log, "Could not persist busy case: another configuration transaction is already in progress.")
	_TIOC_AssertNotice("dialog.bulk_toggle.save_failed")
	FileDelete(Path)
}
Test("io commit: a path held elsewhere is refused before the writer", _TIOC_BusyPathCompensatesWithoutWriting)

_TIOC_UncallableCallbackRefusesBeforeWrite() {
	for Name, Key in Map("live-publication", "publish", "finalization", "finalize", "pre-commit compensation", "compensate") {
		Path := _TIOC_File()
		Spec := Map(Key, "not a function"), Context := "bad " . Key
		Log := _TIOC_Logged(() => AssertFalse(_TIOC_Commit(Path, Spec, Context)))
		AssertContains(Log, Name . " callback is not callable")
		AssertFalse(InStr(_TIOC_Trace(), "write"), "nothing is written for a malformed contract")
		AssertEqual("[keep]`nvalue = 1`n", FileRead(Path, "UTF-8"))
		FileDelete(Path)
	}
}
Test("io commit: a callback that cannot be called refuses before writing", _TIOC_UncallableCallbackRefusesBeforeWrite)
