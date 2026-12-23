; tests/meta/core/text/test_toml_read_failure_is_loud.ahk

; ==============================================================================
; MODULE: Regression — an unreadable TOML must never read as an empty one
; DESCRIPTION:
; Two readers swallowed their FileRead with a bare `try` and no catch, so a
; file that could not be opened produced exactly what a genuinely empty file
; produces. Nothing distinguished them, nothing was logged, and the callers had
; no way to ask.
;
; ROOT CAUSE ENCODED:
;
; 1. ParseTomlFile returned an empty Map on a failed read, and TOML_BatchWrite
;    seeds its rewrite from that Map — it serializes what it holds and moves the
;    result over the original. So "I could not read your config" silently became
;    "your config was empty", and the next tray toggle wrote a config.toml
;    containing one section and one key. Strict canonicalization re-inflates
;    most of it from the in-memory Features tree, but it is SKIPPED for
;    boot-phase writes, so the loss is real and permanent exactly when the user
;    is least able to notice.
;
; 2. ReadTomlFile cached the empty string under the file's path, so one
;    transient lock at boot hid a whole hotstring file for the entire session —
;    every consumer saw zero entries and the menu showed a count of 0, with the
;    load logged at DONE level, indistinguishable from success.
;
; A read that FAILED must be distinguishable from a file that is genuinely
; empty. The fix keeps both functions non-throwing — the fuzz corpus requires
; ParseTomlFile never to raise — and signals failure out of band instead.
;
; SCOPE: behavioural where the failure can be provoked, source introspection
; for the write-abort wiring.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==================================================
; ==================================================
; ======= 1/ A failed read is never memoised =======
; ==================================================
; ==================================================

; A missing file and an unreadable one are different facts. Caching the empty
; result for either means the very first failure is permanent for the session;
; only a successful read may be remembered.
_TRF_FailedReadIsNotCached() {
	Path := A_Temp . "\ergopti_test_toml_absent_" . A_TickCount . ".toml"
	try FileDelete(Path)

	First := ReadTomlFile(Path)
	Assert(First == "", "a missing file must read as empty")

	; The file appears after the first read. If the miss had been memoised the
	; content would stay invisible for the rest of the session — which is
	; exactly how a boot-time lock used to hide a whole hotstring file.
	FileAppend("[s]`nk = 1`n", Path, "UTF-8")
	Second := ReadTomlFile(Path)
	try FileDelete(Path)

	Assert(InStr(Second, "k = 1") > 0,
		"a read that returned nothing must NOT be cached — the file became readable and its content must now be visible, but the memoised empty string hid it for the whole session")
}

; The read must still be memoised once it succeeds, or every consumer re-reads
; the file from disk and the loader's whole purpose is gone.
_TRF_SuccessfulReadIsStillCached() {
	Path := A_Temp . "\ergopti_test_toml_cached_" . A_TickCount . ".toml"
	try FileDelete(Path)
	FileAppend("[s]`nk = 1`n", Path, "UTF-8")

	First := ReadTomlFile(Path)
	Assert(InStr(First, "k = 1") > 0, "the file must read back")

	; Deleting it must not change what a cached read returns.
	try FileDelete(Path)
	Second := ReadTomlFile(Path)
	Assert(Second == First,
		"a successful read must stay memoised — dropping the cache entirely would make every consumer hit the disk again")
}





; =============================================================
; =============================================================
; ======= 2/ A write never rebuilds from an unread file =======
; =============================================================
; =============================================================

_TRF_ClearReadFlags(Path) {
	global _TomlReadFailures, _TomlUnreadableFiles, _ParseTomlCache
	for Cache in [_TomlReadFailures, _TomlUnreadableFiles, _ParseTomlCache]
		if Cache.Has(Path)
			Cache.Delete(Path)
}

; The dangerous step is not the failed read, it is the write that follows it.
; TOML_BatchWrite seeds its rewrite from ParseTomlFile and then moves the result
; over the original, so it must be able to tell "empty" from "unreadable" and
; refuse in the second case.
;
; The read is the writer's own: the failed image (a non-string, as
; FSReadUtf8Exact returns it) is handed to the shared implementation while the
; file itself stays readable and replaceable, so only the writer's refusal
; keeps the user's settings. A file lock cannot stage this: the same lock also
; stops the atomic replace, and the test would pass with every guard removed.
; Three checks refuse this write — the unread image itself and the source
; comparisons before and at publication — and the test fails once all three
; are gone, which is the "unread means empty" bug this file encodes.
_TRF_BatchWriteRefusesToRewriteAnUnreadFile() {
	Path := A_Temp . "\ergopti_test_toml_unread_" . A_TickCount . ".toml"
	Original := "[a]`nx = 1`n[b]`ny = 2`n"
	try FileDelete(Path)
	FileAppend(Original, Path, "UTF-8-RAW")
	_TRF_ClearReadFlags(Path)
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		Written := _TOML_BatchWriteImpl(Path, [{ Section: "a", Key: "x", Value: 2 }], [], "write", false, 1)
		AssertFalse(Written, "a write seeded from an unread file must be refused")
	} finally
		LoggerClearTestSink()
	try {
		AssertEqual(Original, FileRead(Path, "UTF-8-RAW"),
			"the file must be left as it was — a rewrite from the failed read would keep only the updated key and discard [b]")
		Refused := false
		for Line in Lines
			Refused := Refused || (InStr(Line, "[ERROR]") && InStr(Line, Path))
		AssertTrue(Refused, "the refusal must be logged at ERROR")
	} finally {
		_TRF_ClearReadFlags(Path)
		try FileDelete(Path)
	}
}

; ParseTomlFile must stay non-throwing: the fuzz corpus asserts it never raises,
; so the failure has to be signalled out of band rather than by an exception —
; an ERROR line and the read-failure flag writers consult.
_TRF_ParseStaysNonThrowing() {
	Path := A_Temp . "\ergopti_test_toml_locked_" . A_TickCount . ".toml"
	try FileDelete(Path)
	FileAppend("[s]`nk = 1`n", Path, "UTF-8")
	_TRF_ClearReadFlags(Path)
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	Lock := FileOpen(Path, "r-rwd")
	Assert(IsObject(Lock), "the exclusive lock must be taken — without it this case proves nothing")
	try {
		Threw := false
		try ParseTomlFile(Path)
		catch
			Threw := true
		Assert(!Threw,
			"ParseTomlFile must not throw on an unreadable path — tests/meta/corpus/test_corpus_toml_fuzz.ahk requires this")
		AssertTrue(TOML_ReadFailed(Path), "the failed read must be reported out of band, so writers refuse to rebuild from it")
	} finally {
		Lock.Close()
		LoggerClearTestSink()
	}
	try {
		for L in Lines
			_TestPrint("# P " . L)
		Logged := false
		for Line in Lines
			Logged := Logged || (InStr(Line, "[ERROR]") && InStr(Line, Path))
		AssertTrue(Logged, "a failed read must be logged at ERROR — it was previously indistinguishable from an empty file at every level")
		MissingPath := A_Temp . "\ergopti_test_toml_missing_" . A_TickCount . ".toml"
		try FileDelete(MissingPath)
		Threw := false
		try ParseTomlFile(MissingPath)
		catch
			Threw := true
		Assert(!Threw, "ParseTomlFile must not throw on a missing path either")
	} finally {
		_TRF_ClearReadFlags(Path)
		try FileDelete(Path)
	}
}
Test("meta toml: a failed read is not memoised", _TRF_FailedReadIsNotCached)
Test("meta toml: a successful read is still memoised", _TRF_SuccessfulReadIsStillCached)
Test("meta toml: a write refuses to rebuild from an unread file", _TRF_BatchWriteRefusesToRewriteAnUnreadFile)
Test("meta toml: the parser stays non-throwing", _TRF_ParseStaysNonThrowing)
