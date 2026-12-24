; tests/unit/core/ui/webview/page_hosting/test_reading_choice_edges.ahk

; ==============================================================================
; MODULE: Reading Choice Edge Tests
; DESCRIPTION:
; The reader's font and spacing at their edges: a second start, the values the
; manifest accepts, a saved choice from the file to the open windows and the
; menu, and the windows that closed meanwhile.
; ==============================================================================

#Requires AutoHotkey v2.0

_RCE_Lines(Body) {
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Body()
	finally LoggerClearTestSink()
	return Lines
}

; Runs Body with these live values and no open window.
_RCE_With(Values, Body) {
	global _ReadingPrefsValues, _ReadingPrefsViews
	Saved := [_ReadingPrefsValues, _ReadingPrefsViews]
	_ReadingPrefsValues := Values, _ReadingPrefsViews := Map()
	try Body()
	finally _ReadingPrefsValues := Saved[1], _ReadingPrefsViews := Saved[2]
}

_RCE_StartsOnce() {
	AssertTrue(ReadingPrefs_Init(Map("script", Map("reading_font", "dyslexic"))) == true)
	Lines := _RCE_Lines(() => AssertTrue(ReadingPrefs_Init(Map("script", Map("reading_font", "hyperlegible"))) == false))
	AssertEqual(1, Lines.Length)
	AssertContains(Lines[1], "ERROR")
	AssertEqual("dyslexic", ReadingPrefs_Get("reading_font"), "the first reading stays")
	AssertEqual("default", ReadingPrefs_Get("reading_spacing"))
}
Test("reading choice: it is read once at start (reading-choice-edges)", (*) => _RCE_With(0, _RCE_StartsOnce))

_RCE_AcceptedValues() {
	AssertEqual("default,hyperlegible,dyslexic", ArrayJoin(ReadingPrefs_Values("reading_font"), ","))
	AssertEqual("default", ReadingPrefs_Default("reading_font"))
	AssertTrue(ReadingPrefs_Accepts("reading_font", "dyslexic") == true)
	AssertFalse(ReadingPrefs_Accepts("reading_font", "Dyslexic"), "a value is spelled as declared")
	AssertFalse(ReadingPrefs_Accepts("reading_font", ""))
	AssertFalse(ReadingPrefs_Accepts("reading_font", 1))
	AssertFalse(ReadingPrefs_Accepts("reading_spacing", "dyslexic"), "each choice has its own values")
	for Key in ["no_such_setting", "reading"] {
		Told := ""
		try ReadingPrefs_Values(Key)
		catch ValueError as Err
			Told := Err.Message
		AssertEqual("The features manifest declares no enum with its default first for script." . Key . ".", Told)
	}
}
Test("reading choice: only the declared values are accepted (reading-choice-edges)", _RCE_AcceptedValues)

_RCE_LiveValue() {
	global _ReadingPrefsValues
	AssertEqual("default", ReadingPrefs_Get("reading_font"), "a choice not read yet is the default")
	_ReadingPrefs_Publish("reading_font", "hyperlegible")
	AssertEqual("hyperlegible", ReadingPrefs_Get("reading_font"))
	AssertEqual('window.__ergopti_reading={"font":"hyperlegible"};', ReadingPrefs_SeedScript())
	_ReadingPrefs_Publish("reading_spacing", "wide")
	AssertEqual('window.__ergopti_reading={"font":"hyperlegible","spacing":"wide"};', ReadingPrefs_SeedScript())
	_ReadingPrefs_Publish("reading_font", "default")
	AssertEqual('window.__ergopti_reading={"spacing":"wide"};', ReadingPrefs_SeedScript())
}
Test("reading choice: a published value reaches the next window (reading-choice-edges)", (*) => _RCE_With(0, _RCE_LiveValue))

; A page double: Source answers a value or throws, scripts are recorded.
class _RCE_View {
	__New(Source, Runs := true) {
		this.Address := Source, this.Runs := Runs, this.Scripts := []
	}
	Source {
		get {
			if (this.Address == "closed")
				throw OSError("closed")
			return this.Address
		}
	}
	ExecuteScriptAsync(Script) {
		if !this.Runs
			throw Error("refused")
		this.Scripts.Push(Script)
		return { onSettled: (*) => 0 }
	}
}

_RCE_OpenWindows() {
	global _ReadingPrefsViews
	Live := _RCE_View("https://page"), Refusing := _RCE_View("https://page", false)
	Closed := _RCE_View("https://page"), Odd := _RCE_View(5)
	ReadingPrefs_Track("not a page")
	AssertEqual(0, _ReadingPrefsViews.Count)
	for View in [Live, Refusing, Closed, Odd]
		ReadingPrefs_Track(View)
	Closed.Address := "closed"
	ReadingPrefs_Track(Live)
	AssertEqual(2, _ReadingPrefsViews.Count, "the pages that no longer answer an address are dropped")
	Lines := _RCE_Lines(() => AssertEqual(1, ReadingPrefs_PushToOpen(), "a page that refuses the script is not counted"))
	AssertContains(Lines[Lines.Length], "reached 1 open window(s)")
	AssertEqual("window.ErgoptiA11yPrefs&&window.ErgoptiA11yPrefs.receiveHost({});", Live.Scripts[1])
	AssertEqual(0, Closed.Scripts.Length + Odd.Scripts.Length)
}
Test("reading choice: only the pages still open are told (reading-choice-edges)",
	(*) => _RCE_With(Map(), _RCE_OpenWindows))

_RCE_SaveOrder() {
	global ConfigurationFile, _ReadingPrefsViews
	SavedPath := ConfigurationFile
	Fixture := _ScopeOwnerFixture()
	Page := _RCE_View("https://page")
	Steps := []
	Writer(Path, Updates) {
		Steps.Push("write " . Updates.Length . " " . Updates[1].Section . "." . Updates[1].Key . "=" . Updates[1].Value
			. " live " . ReadingPrefs_Get("reading_font"))
		return true
	}
	Rebuild := () => Steps.Push("menu live " . ReadingPrefs_Get("reading_font") . " told " . Page.Scripts.Length)
	try {
		ConfigurationFile := Fixture.path
		ReadingPrefs_Track(Page)
		AssertTrue(ReadingPrefs_Set("reading_font", "dyslexic", Writer, (*) => 0, Rebuild) == true)
		AssertEqual("write 1 script.reading_font=dyslexic live default|menu live dyslexic told 1", ArrayJoin(Steps, "|"),
			"the file first, then the live value, the open windows and the menu")
		AssertContains(Page.Scripts[1], '{"font":"dyslexic"}')
		Lines := _RCE_Lines(() => AssertTrue(
			ReadingPrefs_Set("reading_font", "hyperlegible", (*) => false, (*) => 0, Rebuild) == false))
		AssertEqual("dyslexic", ReadingPrefs_Get("reading_font"), "a refused save keeps the live value")
		AssertEqual(2, Steps.Length, "and the menu as it was")
		Told := false
		for Line in Lines
			Told := Told || InStr(Line, "script.reading_font could not be saved; it is unchanged.") > 0
		AssertTrue(Told)
	} finally {
		ConfigurationFile := SavedPath
		_ScopeOwnerCleanup(Fixture)
	}
}
Test("reading choice: a saved choice goes from the file to the menu (reading-choice-edges)",
	(*) => _RCE_With(Map(), _RCE_SaveOrder))
