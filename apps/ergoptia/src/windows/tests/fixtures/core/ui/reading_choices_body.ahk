; tests/fixtures/core/ui/reading_choices_body.ahk

; ==============================================================================
; MODULE: Reading Choices
; DESCRIPTION:
; Reads the reader's font and spacing, saves a new choice and hands it to every
; open page, over stand-ins of the settings and of the pages. Argument: the
; report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

class ConfigLeaf {
	static READING_FONT := "reading_font", READING_SPACING := "reading_spacing"
}
LoggerDebug(Owner, Text, Values*) => Story.Say("D<" . Format(Text, Values*) . ">")
class Manifest {
	static Entries := Map("script.reading_font", Map("enum_values", ["plain", "dyslexic"], "default", "plain"), "script.reading_spacing", Map("enum_values", ["normal", "wide"], "default", "normal"))
}
ManifestFindEntryByPath(Path) => Manifest.Entries.Get(Path, 0)
ConfigTomlTryReadBootValue(Cache, Section, Key, &Raw) => Cache.Has("boot " . Section . "." . Key) ? (Raw := Cache["boot " . Section . "." . Key], true) : false
IniCacheGet(Cache, Section, Key) => Cache.Get(Section . "." . Key, "_")
ConfigCommitUpdates(File, Updates, What, WriterFn, NotifyFn, Publish) {
	Saved := Story.Ask("save", 1, File . "," . Updates.Length . "," . Updates[1].Section . "." . Updates[1].Key . "=" . Updates[1].Value . "," . What . "," . WriterFn . "," . NotifyFn)
	if Saved
		Publish()
	return Saved
}
RebuildTrayMenu() => Story.Say("menu")
; A page that is open, closed, or answers its address otherwise.
class Page {
	__New(Name, Address := "https://x") => (this.Name := Name, this.Address := Address)
	Source {
		get {
			if this.Address == "closed"
				throw Error("closed")
			return this.Address
		}
	}
	ExecuteScriptAsync(Script) => (Story.Ask("script", 1, this.Name . "," . Script), this)
	onSettled(Done, Lost) => (this.Done := Done, this.Lost := Lost)
}
#Include ..\..\..\..\core\ui\engine\webview\reading_preferences.ahk

ConfigurationFile := "config.toml"
State() => (_ReadingPrefsValues is Map ? ReadingPrefs_Get("reading_font") . "," . ReadingPrefs_Get("reading_spacing") : "unread") . " " . ReadingPrefs_SeedScript()
FileAppend("before the boot: " . State() . " " . ReadingPrefs_Get("reading_font") . "`n", A_Args[1], "UTF-8-RAW")
Init(Pairs*) {
	global _ReadingPrefsValues := 0
	return ReadingPrefs_Init(Map(Pairs*)) . " " . State()
}
Story.One("defaults", () => Init()), Story.One("twice", () => ReadingPrefs_Init(Map()) . " " . State()), Story.One("from the file", () => Init("script.reading_font", "dyslexic", "boot script.reading_spacing", "wide", "script.reading_spacing", "normal"))
Story.One("unknown", () => Init("script.reading_font", "Dyslexic", "script.reading_spacing", 5))
Views := [Page("one"), Page("two", "closed"), Page("three", 5)]
Pages(Views*) {
	global _ReadingPrefsViews := Map()
	for View in Views
		ReadingPrefs_Track(View)
	return _ReadingPrefsViews.Count
}
Set(Key, Value, Rest*) => ReadingPrefs_Set(Key, Value, Rest*) . " " . State()
; The driver keeps the pages by their address, which orders them.
PagesInOrder(First, Second) {
	Lower := Page(First), Higher := Page(Second)
	if ObjPtr(Lower) > ObjPtr(Higher)
		Lower.Name := Second, Higher.Name := First
	return Pages(Lower, Higher)
}
Init(), Story.Reset(), Kept := PagesInOrder("one", "two")
Story.Each("set", () => (Init(), Set("reading_font", "dyslexic")), , , [0])
Story.One("set both", () => Set("reading_spacing", "wide", 0, 0, () => Story.Say("own menu"))), Story.One("set unknown", () => Set("reading_font", "bold")), Story.One("set a number", () => Set("reading_font", 5)), Story.One("a script refused", () => Set("reading_font", "plain"), Map("script1", Error("busy")))
Story.One("pages", () => Pages(Views*) . " " . ReadingPrefs_PushToOpen()), Story.One("the same page twice", () => Pages(Views[1], Views[1])), Story.One("no page", () => Pages(0) . " " . ReadingPrefs_PushToOpen()), Story.One("a page closed since", () => (Late := Page("late"), Pages(Late), Late.Address := "closed", ReadingPrefs_PushToOpen()))
_ReadingPrefsValues := 0, Story.One("set before the boot", () => Set("reading_font", "dyslexic"))
for Name, Entry in Map("absent", 0, "without values", Map("default", "x"), "without default", Map("enum_values", ["x"]), "empty", Map("enum_values", [], "default", "x"), "default later", Map("enum_values", ["a", "x"], "default", "x"))
	Manifest.Entries["script.other"] := Entry, Story.One("declared " . Name, () => ReadingPrefs_Values("other").Length)

; What a page's script answers, told without its text.
Ran(Settled, WithResult := false) => (View := Page("p"), WebView_RunScriptAsync(View, "12345", "label", Settled, WithResult) ? View : 0)
Heard(Values*) {
	Text := ""
	for Value in Values
		Text .= "<" . Value . ">"
	return Story.Say("heard" . Text)
}
Story.One("script done", () => (Ran(0).Done)("4")), Story.One("script lost", () => (Ran(0).Lost)(OSError(5))), Story.One("script heard", () => (Ran(Heard).Done)("4") . (Ran(Heard).Lost)("why"))
Story.One("script with its result", () => (Ran(Heard, true).Done)("4") . (Ran(Heard, true).Done)(4) . (Ran(Heard, true).Lost)("why")), Story.One("a listener that raises", () => (Ran((*) => [][1]).Done)("4"))
Story.One("script refused", () => Ran(Heard, true), Map("script1", Error("busy"))), Story.One("no listener for a result", () => Ran(0, true)), Story.One("a listener that is none", () => Ran("x")), Story.One("a listener that is 1", () => Ran(1))
