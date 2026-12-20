; tests/meta/core/text/test_toml_batchwrite_cache_coherence.ahk

; =============================================================================
; MODULE: TOML BatchWrite Cache Coherence
; DESCRIPTION:
; Behaviour guard for the "toml-batchwrite-cache-mutation" finding.
; TOML_BatchWrite must never mutate a parsed snapshot a reader already holds,
; and must retire the reader cache on success and on a refused publication, so
; the next ParseTomlFile reads the file instead of a stale snapshot.
; =============================================================================

#Requires AutoHotkey v2.0





; =============================================
; =============================================
; ======= 1/ Cache coherence assertions =======
; =============================================
; =============================================

_TBCC_NewFile(Name) {
	Path := A_Temp . "\ergopti_tbcc_" . Name . "_" . A_TickCount . "_" . Random(1000, 999999) . ".toml"
	try FileDelete(Path)
	FileAppend("[a]`nx = 1`n", Path, "UTF-8-RAW")
	_TOML_InvalidateParseCache(Path)
	return Path
}

; The snapshot a reader holds stays as it was read, and the next read sees the
; committed value.
_TBCC_DeepCopyPresent() {
	Path := _TBCC_NewFile("success")
	try {
		Before := ParseTomlFile(Path)
		AssertEqual(1, Before["a"]["x"], "the reader caches the original value")
		AssertTrue(TOML_BatchWrite(Path, [{ Section: "a", Key: "x", Value: 2 }, { Section: "b", Key: "y", Value: 3 }]),
			"the write must be accepted")
		AssertEqual(1, Before["a"]["x"], "the snapshot a reader holds must not be mutated by the write (F37)")
		AssertFalse(Before.Has("b"), "nor gain the written section")
		After := ParseTomlFile(Path)
		AssertEqual(2, After["a"]["x"], "the next read must see the committed value, not the cached snapshot")
		AssertEqual(3, After["b"]["y"], "and the committed section")
	} finally {
		_TOML_InvalidateParseCache(Path)
		try FileDelete(Path)
	}
}
Test("toml_helpers: TOML_BatchWrite deep-copies parsed Map before mutation", _TBCC_DeepCopyPresent)

; A lock that shares reading but not replacement: the write reads its source
; and is refused at publication, which must still retire the cached snapshot.
_TBCC_FailurePathsInvalidateCache() {
	Path := _TBCC_NewFile("refused")
	try {
		AssertEqual(1, ParseTomlFile(Path)["a"]["x"], "the reader caches the original value")
		Lock := FileOpen(Path, "r -wd")
		Assert(IsObject(Lock), "the replace-denying lock must be taken — without it this case proves nothing")
		try
			AssertFalse(TOML_BatchWrite(Path, [{ Section: "a", Key: "x", Value: 2 }]),
				"a locked target must refuse the write")
		finally
			Lock.Close()
		Edit := FileOpen(Path, "w", "UTF-8-RAW")
		Edit.Write("[a]`nx = 9`n")
		Edit.Close()
		AssertEqual(9, ParseTomlFile(Path)["a"]["x"],
			"a refused write must retire the cached snapshot, so the next read sees the file (F37)")
	} finally {
		_TOML_InvalidateParseCache(Path)
		try FileDelete(Path)
	}
}
Test("toml_helpers: TOML_BatchWrite invalidates cache on all failure paths", _TBCC_FailurePathsInvalidateCache)
