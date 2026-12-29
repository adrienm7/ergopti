; tests/unit/metrics/ui/test_wpm_color_resolution.ahk

; ==============================================================================
; MODULE: WPM Widget Color Resolution
; DESCRIPTION:
; Runs _WPMWidget_ReadTomlColor. The WPM tick asks for a color every ~100 ms, so
; the fallback file read is memoized, while a color the user changes in the
; config window must still reach the widget (wpm-color-cache): the resolver is
; asked first on every call, its answer is never memoized, and a memoized
; fallback from early init cannot shadow it later.
; ==============================================================================

#Requires AutoHotkey v2.0

; A category of this run alone: the fallback cache lives for the whole process.
_WCR_Category() {
	static Serial := 0
	Serial += 1
	return "wpmcolortest" . A_TickCount . Serial
}

; A resolver failing as in early init: a record whose color cannot be read makes
; the resolver throw, and the reader's own try falls back to the file. The throw is
; asserted: a record the resolver merely skips let it answer the default color as
; soon as an earlier test had loaded one.
_WCR_BreakResolver(Category) {
	global _HotstringsOverrides
	Unreadable := _HotstringsNewOverrideEntry()
	Unreadable.DefineProp("Color", { Get: _WCR_RefuseColor })
	_HotstringsOverrides[Category] := Unreadable
	HotstringsResolveBumpGen()
	Refusal := ""
	try HotstringsResolve(Category, "")
	catch as Err
		Refusal := Err.Message
	AssertEqual("unreadable override record", Refusal, "the resolver must fail for the fallback to answer")
}

_WCR_RefuseColor(*) {
	throw Error("unreadable override record")
}

_WCR_SetColor(Category, Color) {
	global _HotstringsOverrides
	Entry := _HotstringsNewOverrideEntry()
	Entry.Color := Color
	_HotstringsOverrides[Category] := Entry
	HotstringsResolveBumpGen()
}

_WCR_WithCategory(Body) {
	global _HotstringsOverrides, _SharedDir, GLOBAL_DEFAULT_COLOR
	Category := _WCR_Category()
	SavedShared := _SharedDir
	Root := A_Temp . "\" . Category
	DirCreate(Root . "\hotstrings\data\catalogue")
	File := Root . "\hotstrings\data\catalogue\" . Category . ".toml"
	; The path owner reads the language packs here, and the logger its redaction rules.
	DirCreate(Root . "\diagnostics\data")
	FileCopy(SavedShared . "\hotstrings\data\catalogue\_index.toml", Root . "\hotstrings\data\catalogue\_index.toml")
	FileCopy(SavedShared . "\diagnostics\data\redaction.json", Root . "\diagnostics\data\redaction.json")
	; The logger admits its privacy policy once per shared source and refuses a
	; later swap, so the body runs under a policy admitted from the temporary root
	; (a missing-file read logs) and the inherited admission comes back after it.
	Policy := _LoggerPrivacyState(), SavedPolicy := [Policy["config"], Policy["root"]]
	try {
		_SharedDir := Root
		Policy["config"] := 0, Policy["root"] := ""
		Body.Call(Category, File)
	} finally {
		_SharedDir := SavedShared
		Policy["config"] := SavedPolicy[1], Policy["root"] := SavedPolicy[2]
		_HotstringsOverrides.Delete(Category)
		HotstringsResolveBumpGen()
		DirDelete(Root, true)
	}
}

_WCR_Write(File, Color) {
	if FileExist(File)
		FileDelete(File)
	FileAppend('[_meta]`ncolor = "' . Color . '"`n', File, "UTF-8-RAW")
}

; A color changed in the config window reaches the very next read.
_WCR_ResolverAnswersEveryCall() {
	_WCR_WithCategory(_Body)
	_Body(Category, File) {
		_WCR_SetColor(Category, "AA0001")
		AssertEqual("AA0001", _WPMWidget_ReadTomlColor(Category))
		_WCR_SetColor(Category, "AA0002")
		AssertEqual("AA0002", _WPMWidget_ReadTomlColor(Category), "the resolver's answer is never memoized")
	}
}
Test("WPM widget: a changed color reaches the next read (wpm-color-cache)", _WCR_ResolverAnswersEveryCall)

; The bug: the first answer from the fallback was memoized above the resolver, so
; the resolver was skipped for that category for the life of the process.
_WCR_FallbackCannotShadowTheResolver() {
	_WCR_WithCategory(_Body)
	_Body(Category, File) {
		_WCR_Write(File, "BB0001")
		_WCR_BreakResolver(Category)
		AssertEqual("BB0001", _WPMWidget_ReadTomlColor(Category), "early init serves the file")
		_WCR_SetColor(Category, "BB0002")
		AssertEqual("BB0002", _WPMWidget_ReadTomlColor(Category), "a memoized fallback cannot shadow the resolver")
	}
}
Test("WPM widget: a memoized fallback never shadows the resolver (wpm-color-cache)", _WCR_FallbackCannotShadowTheResolver)

; A line that opens another section ends this one, whatever stands after the bracket.
_WCR_SectionEnds() {
	_WCR_WithCategory(_Body)
	_Body(Category, File) {
		FileAppend('[_meta]`n# color = "DD0001"`n[# x`ncolor = "DD0002"`n', File, "UTF-8")
		_WCR_BreakResolver(Category)
		AssertEqual("", _WPMWidget_ReadTomlColor(Category))
	}
}
Test("WPM widget: only the color of its own section is read (wpm-color-cache)", _WCR_SectionEnds)

; The tick must not read the file again: a changed file proves no second read.
_WCR_FallbackReadsTheFileOnce() {
	_WCR_WithCategory(_Body)
	_Body(Category, File) {
		_WCR_Write(File, "CC0001")
		_WCR_BreakResolver(Category)
		AssertEqual("CC0001", _WPMWidget_ReadTomlColor(Category))
		_WCR_Write(File, "CC0002")
		AssertEqual("CC0001", _WPMWidget_ReadTomlColor(Category), "a cache hit reads no file")
	}
}
Test("WPM widget: the fallback reads its file once (wpm-color-cache)", _WCR_FallbackReadsTheFileOnce)

; A category with no file is remembered as such, so the tick does not probe the disk.
_WCR_MissingFileIsMemoized() {
	_WCR_WithCategory(_Body)
	_Body(Category, File) {
		_WCR_BreakResolver(Category)
		AssertEqual("", _WPMWidget_ReadTomlColor(Category))
		_WCR_Write(File, "DD0001")
		AssertEqual("", _WPMWidget_ReadTomlColor(Category), "a miss is memoized too")
	}
}
Test("WPM widget: a missing file is memoized (wpm-color-cache)", _WCR_MissingFileIsMemoized)
