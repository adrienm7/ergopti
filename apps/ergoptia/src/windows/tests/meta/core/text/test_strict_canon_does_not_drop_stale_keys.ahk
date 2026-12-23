; tests/meta/core/text/test_strict_canon_does_not_drop_stale_keys.ahk

; ==============================================================================
; MODULE: Canonical Batch Writer Ownership
; DESCRIPTION:
; TOML_BatchWrite applies its updates to the complete document: it keeps the
; keys no update names, and renders a new file in canonical section/key order. Calling SaveFullConfig afterward was both redundant and
; unsafe: candidate-first callers had not published their globals yet, so the
; nested full save serialized stale state over the successful targeted commit.
; The real writer is driven over a private file whose sections and keys are out
; of order and hold keys no update names.
; ==============================================================================

#Requires AutoHotkey v2.0





; =======================================
; =======================================
; ======= 1/ One canonical writer =======
; =======================================
; =======================================

_SCDD_BatchWriterKeepsKeysAndOrdersNewFiles() {
	Root := A_Temp . "\ergopti_canon_writer_" . A_TickCount . "_" . Random(1000, 999999)
	DirCreate(Root)
	Path := Root . "\targeted.toml"
	FileAppend("[zeta]`nkept = 1`n[alpha]`ny = 2`nx = 1`n", Path, "UTF-8-RAW")
	try {
		AssertTrue(TOML_BatchWrite(Path, [{ Section: "alpha", Key: "x", Value: 5 }]),
			"the targeted write must be accepted")
		Written := FileRead(Path, "UTF-8")
		Parsed := TOML_ParseFreshFile(Path)
		AssertEqual(5, Parsed["alpha"]["x"], "the update is applied")
		AssertEqual(2, Parsed["alpha"]["y"], "a key no update names is kept")
		AssertEqual(1, Parsed["zeta"]["kept"], "a section no update names is kept")
		AssertTrue(InStr(Written, "[zeta]") < InStr(Written, "[alpha]") && InStr(Written, "y = ") < InStr(Written, "x = "),
			"a targeted write keeps the file's own order rather than rewriting it")
		Fresh := Root . "\fresh.toml"
		AssertTrue(TOML_BatchWrite(Fresh, [{ Section: "zeta", Key: "b", Value: 1 }, { Section: "alpha", Key: "d", Value: 2 },
			{ Section: "alpha", Key: "c", Value: 3 }]), "a first write must be accepted")
		Created := FileRead(Fresh, "UTF-8")
		AssertTrue(InStr(Created, "[alpha]") < InStr(Created, "[zeta]"), "a new file's sections are written in canonical order")
		AssertTrue(InStr(Created, "c = ") < InStr(Created, "d = "), "and its keys too")
	} finally {
		try _TOML_InvalidateParseCache(Path)
		try _TOML_InvalidateParseCache(Root . "\fresh.toml")
		DirDelete(Root, true)
	}
}
Test("toml_helpers: the batch writer keeps unnamed keys and orders a new file canonically",
	_SCDD_BatchWriterKeepsKeysAndOrdersNewFiles)

; A nested SaveFullConfig has no observable effect in the headless runner, which
; boots no configuration owner for it to serialize: the write above passes with
; one inserted. The re-entry is therefore read from the writer's source.
_SCDD_BatchWriterNeverSavesTheFullConfig() {
	Body := _DriverFuncBody("_TOML_BatchWriteImpl")
	Assert(Body != "", "the shared TOML writer must exist")
	Assert(InStr(Body, "SaveFullConfig") = 0 and InStr(Body, "TOML_RunStrictCanonicalization") = 0,
		"a low-level targeted write must never re-enter stale live globals through a second full save")
}
Test("toml_helpers: canonical batch writer never re-enters stale full state",
	_SCDD_BatchWriterNeverSavesTheFullConfig)
