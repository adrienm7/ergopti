; tests/fixtures/core/text/config_loading_body.ahk

; ==============================================================================
; MODULE: Configuration Applied To The Settings
; DESCRIPTION:
; Applies one configuration text after another to settings of every kind, over a
; stand-in of the manifest and of the catalogues, and writes the settings that
; result, what was refused and what the log says. Argument: the report file.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn All, Off
#Include ..\stand_ins\stories.ahk
#Include ..\..\..\..\core\text\engine\toml\helpers.ahk
#Include ..\..\..\..\core\logger\engine\tick_count.ahk
#Include ..\..\..\..\core\text\engine\toml\config_loader.ahk

; One setting of each kind, and a feature that holds others.
class Manifest {
	static Rows := Map("t.yes", "boolean", "t.count", "number", "t.wait", "non-negative number", "t.time_activation_seconds", "non-negative number", "t.word", "string", "t.act", "action", "t.list", "array", "t.free", "", "t.nothing", "nothing", "metrics.disabled_apps", "array", "feats.f", "feature", "feats.f.deep", "feature")
	static Enums := Map("t.switch", [0, 1], "t.words", ["on", "off"], "t.numbers", [1, 2], "t.halves", [0.5, 2], "t.zero", [0, "x"], "t.one", [1, "y"], "t.none", [])
}
ManifestFindEntryByPath(Path) {
	if Manifest.Enums.Has(Path)
		return Map("path", Path, "type", "enum", "enum_values", Manifest.Enums[Path])
	return Manifest.Rows.Has(Path) ? Map("path", Path, "type", Manifest.Rows[Path]) : Path == "t.odd" ? Map("path", Path) : 0
}
ManifestSections() => ["t", "feats", "metrics"]
ManifestFeatures() => []
PerfCount(Name, Count := 1) => 0
UnescapeTomlString(Text) => TOML_UnescapeBasicStringContents(Text)
TomlCoerceValue(Raw) => TOML_CoerceValue(Raw)
HotstringsLanguageCategories() => [Map("categories", [Map("v2", "french")]), Map("categories", [Map("v2", "greek"), Map("v2", "latin")])]
GestureSlotIds() => Story.Said.Get("slots", ["left", "right"])
GestureBindingId(Kind, Slot) => Kind . "__" . Slot
KeyboardSlotCatalogueIds() => Story.Said.Get("keys", ["ctrl_a"])
KeyboardSlotIsCatalogued(Key) => Key == "ctrl_a"
PersonalShortcutSavedNameKind(Key) => Key == "gone" ? "leaf" : ""
; The file is the text of the case.
ConfigTomlReadBootServedSnapshot.DefineProp("Call", {call: (Self, Path) => Given()})
Given() {
	Text := Story.Ask("read", Source.Text)
	if Text == ""
		return {Present: false}
	Snapshot := ConfigTomlDecodeSnapshot(StrReplace(Text, "¶", "`n")), Snapshot.Present := true
	return Snapshot
}
class Source {
	static Text := ""
}
_ConfigBootReadFailed := false, _ConfigBootRejectedOverrides := 0, _ConfigBootOutdatedEntries := Map(), _TomlReadFailures := Map(), _TomlUnreadableFiles := Map()

class Knobs {
	knob := 1
}
Settings() => Map("t", Map("yes", true, "count", 1, "wait", 1, "time_activation_seconds", 1, "word", "w", "act", "a", "list", [], "free", 0, "table", Map("x", 1), "switch", 0, "words", "on", "numbers", 1, "halves", 0.5, "zero", 0, "one", 1, "none", 0, "odd", 0, "nothing", 0), "feats", Map("f", Map("enabled", true, "time_activation_seconds", 0.5, "note", "n", "deep", Map("enabled", false))), "metrics", Map("disabled_apps", Map()), "knobs", Knobs(), "leaf", 5, "hotstrings", Map("personal", Map("known", Map("enabled", true))), "shortcuts", Map("personal", Map("mine", 1), "keyboard", Map()), "action_parameters", Map(), "gestures", Map("auto_configure_on_next_start", false))
Show(Value) {
	if Value is TOML_Bool
		return Value.Value ? "yes" : "no"
	if Value is String
		return "'" . Value . "'"
	if Value is Array || Value is Map || Value is Knobs {
		Text := ""
		for Name, Item in Value is Knobs ? Value.OwnProps() : Value
			Text .= (A_Index > 1 ? "," : "") . (Value is Array ? "" : StrReplace(Name, "`n", ".") . "=") . Show(Item)
		return (Value is Array ? "[" : "{") . Text . (Value is Array ? "]" : "}")
	}
	return IsObject(Value) ? Type(Value) : Value is Float ? "~" . Round(Value, 4) : Value
}
; Only what differs from the settings at the start.
Changed(Now, Before, Path := "") {
	Text := ""
	for Name, Item in Now is Knobs ? Now.OwnProps() : Now {
		Was := Before is Map ? Before.Get(Name, "nothing") : Before is Knobs && Before.HasOwnProp(Name) ? Before.%Name% : "nothing"
		if (Item is Map || Item is Knobs) && (Was is Map || Was is Knobs)
			Text .= Changed(Item, Was, Path . Name . ".")
		else if Show(Item) != Show(Was)
			Text .= " " . Path . Name . "=" . Show(Item)
	}
	return Text
}
Applied(Text) {
	Source.Text := Text, Features := Settings()
	Count := ApplyConfigToml(Features, "C:\c", &Rejected, &Migrated, &Outdated, &Snapshot)
	Said := Story.Trace, Story.Trace := ""
	; What each line of the log would say again is left out.
	Said := RegExReplace(Said, " (S<Applying[^>]*>|I<Config summary for 'C:\\c': )", ""), Said := RegExReplace(Said, " D<\[[^>]* = [^>]*>")
	return Count . " rejected " . Rejected . " migrated " . Migrated . " outdated " . Show(Outdated) . " now" . Changed(Features, Settings()) . " |" . StrReplace(Said, "`n", "¶")
}
LoggerDebug(Owner, Text, Values*) => Story.Say("D<" . Format(Text, Values*) . ">")
Tell(Text, Said := 0) => Story.One("apply " . (Text == "" ? "nothing" : Text), Applied.Bind(Text), Said, "^$")
Values := ["true", "false", "0", "1", "2", "-1", "1.5", "-0.5", "100000000", '"on"', '"ON"', '"1"', '"true"', "[]", '["A", " b ", ""]', "[1]", "{}", "{x = 2}", "{y = 2}"]
for Name in ["yes", "count", "wait", "time_activation_seconds", "word", "act", "list", "free", "nothing", "odd", "table", "switch", "words", "numbers", "halves", "zero", "one", "none"]
	Tell("[t]¶" . Name . " = " . Values[1], ), Several(Name)
Several(Name) {
	Story.Reset(), Line := ""
	for Value in Values {
		Source.Text := "[t]`n" . Name . " = " . Value, Features := Settings(), ApplyConfigToml(Features, "C:\c", &Rejected, &Migrated, &Outdated)
		Line .= ", " . Value . (Outdated.Count ? " outdated" : Rejected ? " rejected" : " as " . Show(Features["t"][Name])) . (Migrated ? " migrated" : "")
	}
	Story.One("values of " . Name, () => SubStr(Line, 3))
}
for Text in ["", "[t]¶yes = 0 # c", "[t]¶unknown = 1", "[t]¶unknown = 1¶other = 2", "[nowhere]¶a = 1", "a = 1", "leaf = 6", "[leaf]¶a = 1", "[t.word]¶a = 1", "[knobs]¶knob = 2", "[knobs]¶other = 2", "[knobs]¶knob = {a = 1}", "[t]¶table = 1", "[t]¶yes = {a = 1}", "[t.table]¶x = 2", "[t.table]¶y = 2",
		"[_meta]¶schema = 1", "_x = 1", "[updater]¶a = 1", "updater = 1", "[ahk]¶a = 1¶b = 2", "[ahk.x]¶a = 1¶[ahk.y]¶a = 1", "ahk = 1", "[ahkx]¶a = 1", "[hotstrings]¶terminators = {a = 1}", "[hotstrings.terminator_states]¶a = 1", "[hotstrings.terminator_consume.b]¶a = 1", "[hotstrings]¶other = 1", "[gestures]¶auto_configure_on_next_start = true", "[personal_editor]¶compact_view = [1, 2]", "[personal_editor]¶close_on_add = {a = 1}", "[category_enabled]¶french = true¶latin = false¶russian = true",
		"[hotstrings.personal.known]¶enabled = false", "[hotstrings.personal.known]¶enabled = 2", "[hotstrings.personal.fresh]¶enabled = false¶time_activation_seconds = 0.2¶note = 5", "[hotstrings.personal.fresh.deep]¶enabled = 1", "[hotstrings.personal.known]¶time_activation_seconds = -1", "[hotstrings.personal]¶loose = 1", "[hotstrings.personal.known.enabled]¶x = 1", '[hotstrings.personal."a.b"]¶enabled = false',
		"[shortcuts.personal]¶mine = false¶gone = true¶new = 1¶odd = 3", "[shortcuts.keyboard]¶ctrl_a = 1¶ctrl_b = 1", "[shortcuts.sequences]¶a = 1", "[shortcuts.key_combination_taps]¶tab_then_space = 1¶tab_then_x = 1", "[shortcuts.key_combination_holds]¶tab_then_space = 1", "[mod_combos.config.tab_then_space]¶combo = 1¶other = 1", "[mod_combos.config.x_then_space]¶combo = 1",
		"[feats]¶f = {enabled = false, note = 'm'}", "[feats]¶f = {enabled = 0, unknown = 1}", "[feats]¶f = {enabled = 'x', time_activation_seconds = -1}", "[feats]¶f = {deep = {enabled = 1, more = 2}}", "[feats]¶f = {deep = {enabled = 5}}", "[feats]¶f = {deep = 1}", "[feats]¶f = 1", "[feats.f]¶enabled = 1", "[feats.f]¶deep = {enabled = true}", "[feats.f.deep]¶enabled = 0", "[feats]¶f = {}",
		"[metrics]¶disabled_apps = ['A']", "[metrics]¶disabled_apps = [1]", "[metrics]¶disabled_apps = 1", "[[t]]¶yes = 1", "[[t.list]]¶a = 1¶[[t.list]]¶a = 2", "[[t.unknown]]¶a = 1", "[[nowhere]]¶a = 1", "[[nowhere.x]]¶a = 1¶[[nowhere.y]]¶a = 1", "[[_x]]¶a = 1", "[[hotstrings.terminators]]¶a = 1", "[[hotstrings.personal.l]]¶a = 1", "[[gestures.auto_configure_on_next_start]]¶a = 1", "[[ahk.x]]¶a = 1", '["a.b"]¶c = 1', '["a.b"]¶c = 1¶[t]¶count = 9']
	Tell(Text)
Tell("[t]¶count = 2", Map("read1", Error("disk")))
Unreadable() {
	global _TomlUnreadableFiles := Map("C:\c", true), _ConfigBootReadFailed := false
	Answer := Applied("[t]¶count = 2") . _ConfigBootReadFailed, _TomlUnreadableFiles := Map(), _ConfigBootReadFailed := false
	return Answer
}
Story.One("a file that cannot be read", Unreadable), Story.One("a file that cannot be read, raising", Unreadable, Map("read1", Error("disk")))
Booted() {
	global _ConfigBootRejectedOverrides := 2, _ConfigBootOutdatedEntries := Map("before", "x")
	Source.Text := "[t]¶count = 'x'¶wait = 2", Answer := ApplyBootConfigToml(Settings(), "C:\c", &Snapshot), Story.Trace := ""
	return Answer . " " . _ConfigBootRejectedOverrides . Show(_ConfigBootOutdatedEntries) . (IsObject(Snapshot) ? Snapshot.Present : " none")
}
Story.One("at boot", Booted), Story.One("at boot, refused", Booted, Map("read1", Error("disk")))
class Stubborn {
	__Item[Name] {
		set {
			throw Error("no room")
		}
	}
}
Stuck() {
	Features := Settings(), Features["t"].DefineProp("__Item", {get: (Self, Name) => Map.Prototype.GetOwnPropDesc("__Item").get.Call(Self, Name), set: (Self, Value, Name) => Raise()})
	Source.Text := "[t]¶count = 2¶wait = 3", Answer := ApplyConfigToml(Features, "C:\c", &Rejected), Story.Trace := RegExReplace(Story.Trace, " S<[^>]*>")
	return Answer . " " . Rejected
}
Raise() {
	throw Error("no room")
}
Story.One("a setting that takes nothing", Stuck)

; The names of sections and of parameters.
for Header in ["a", "a.b", " a . b ", '"a b".c', "'a.b'.c", '"a\"b"', '""', "", "  ", "a.", ".a", "a..b", "a b", '"a', "a.'b", "é", 5, "a-b_c.1"]
	Story.One("section " . Type(Header) . " " . Header, Named.Bind(Header))
Named(Header) => Show(TomlConfigSectionParts(Header)) . " " . TomlConfigManifestPath(Header) . "|" . TomlSectionIsDynamicPersonalNamespace(Header) . "|" . TomlConfigSectionSkipKind(Header)
Story.One("script slots before any is published", () => Show(TomlConfigScriptSlotCatalogue())), Story.One("tap slots before any is published", () => Show(TomlConfigTapSlotCatalogue()))
SCRIPT_SHORTCUT_SLOTS := ["one", "two"], _ScriptShortcutBindingPublication := ConfigBindingIdentityScriptPublication(SCRIPT_SHORTCUT_SLOTS), TAP_KEY_ORDER := ["k1", "k2"], TAP_KEY_SCANCODES := Map("k1", 2, "k2", 3), _TapKeyBindingPublication := ConfigBindingIdentityTapPublication(TAP_KEY_ORDER, TAP_KEY_SCANCODES)
Status(Key) => TomlConfigActionParameterBindingStatus(Key) . " " . TomlConfigActionParameterIsOwned(Key) . " " . TomlConfigForeignOwner("action_parameters", Key)
Keys := []
for Key in ["gesture__left__open_url", "gesture__up__open_url", "gesture__left__left_click", "gesture__left__nothing", "keyboard__ctrl_a__open_url", "keyboard__ctrl_b__open_url", "script__one__open_url", "script__three__open_url", "tap_key__k1__open_url", "tap_key__k9__open_url", "combination__a__open_url", "tap_hold__a_b__open_url", "Gesture__left__open_url", "gesture__left__open_url ", "gesture____open_url", "open_url", "other__left__open_url", 5]
	Story.One("parameter " . Key, Status.Bind(Key)), Tell("[action_parameters]¶" . Key . ' = "x"')
Reported(Path, Key) => TomlConfigReportRetiredGestureParameter(Path, Key) . TomlConfigReportRetiredGestureParameter(Path, Key)
for Row in [["C:\1", "gesture__up__open_url"], ["C:\1", "script__three__open_url"], ["C:\2", "script__three__open_url"], ["C:\1", "tap_key__k9__open_url"], ["C:\1", "keyboard__ctrl_b__open_url"], ["", "a"], ["C:\1", ""], [5, "a"], ["C:\1", 5]]
	Story.One("reported " . Row[1] . " " . Row[2], Reported.Bind(Row*))

; The catalogues others publish.
for Name, Slots in Map("a text", "left", "none", [], "a number", [1], "an empty name", [""], "two parts", ["a__b"], "twice", ["a", "a"], "two cases", ["a", "A"], "good", ["left"])
	Story.One("gesture slots, " . Name, () => Show(TomlConfigGestureSlotCatalogue()), Map("slots", Slots)), Story.One("keyboard slots, " . Name, () => Show(TomlConfigKeyboardSlotCatalogue()) . TomlConfigParameterBindingStatus("keyboard__left"), Map("keys", Slots))
Holed() => (List := ["a"], List.Length := 2, List)
Story.One("gesture slots, with a hole", () => Show(TomlConfigGestureSlotCatalogue()), Map("slots", Holed()))
Published(Script, Change) {
	global _ScriptShortcutBindingPublication := ConfigBindingIdentityScriptPublication(SCRIPT_SHORTCUT_SLOTS), _TapKeyBindingPublication := ConfigBindingIdentityTapPublication(TAP_KEY_ORDER, TAP_KEY_SCANCODES)
	Held := Script ? _ScriptShortcutBindingPublication : _TapKeyBindingPublication, Any := Map("one", true, "two", true, "k1", true, "k2", true)
	switch Change {
		case "nobody": Script ? (_ScriptShortcutBindingPublication := 0) : (_TapKeyBindingPublication := 0)
		case "no source": Held.DeleteProp("Source")
		case "no scan source": Held.DeleteProp("ScanSource")
		case "no scans": Held.DeleteProp("Scans")
		case "scans that are none": Held.Scans := 5
		case "scans of any case": Held.Scans := Map("k1", 2, "k2", 3)
		case "another scan": Held.Scans["k2"] := 9
		case "a scan less": Held.Scans.Delete("k2")
		case "another scan name": Held.Scans.Delete("k2"), Held.Scans["k3"] := 3
		case "no catalogue": Held.DeleteProp("Catalogue")
		case "another source": Held.Source := ["one", "two"]
		case "another scan source": Held.ScanSource := Map("k1", 2, "k2", 3)
		case "a catalogue that is none": Held.Catalogue := 5
		case "no prefix": Held.Catalogue.Delete("prefix")
		case "another prefix": Held.Catalogue["prefix"] := "other__"
		case "no slots": Held.Catalogue.Delete("slots")
		case "slots that are none": Held.Catalogue["slots"] := 5
		case "slots of any case": Held.Catalogue["slots"] := Any
		case "a slot less": Held.Catalogue["slots"].Delete(Script ? "two" : "k2")
		case "another slot": Held.Catalogue["slots"].Delete(Script ? "two" : "k2"), Held.Catalogue["slots"]["new"] := true
	}
	Found := Script ? TomlConfigScriptSlotCatalogue() : TomlConfigTapSlotCatalogue()
	return Show(Found) . (Found is Map && Found["slots"] == Held.Catalogue["slots"] ? " the same slots" : "") . " " . TomlConfigParameterBindingStatus(Script ? "script__two" : "tap_key__k2")
}
for Change in ["nothing", "nobody", "no source", "no scan source", "no scans", "scans that are none", "scans of any case", "another scan", "a scan less", "another scan name", "no catalogue", "another source", "another scan source", "a catalogue that is none", "no prefix", "another prefix", "no slots", "slots that are none", "slots of any case", "a slot less", "another slot"]
	for Name, Script in Map("script", true, "tap", false)
		if !Script || !InStr(Change, "scan")
			Story.One(Name . " slots, " . Change, Published.Bind(Script, Change))
for Raw in ["'a'", " 'a' ", "'", "''", "{a = 'b'}", "[1, 'b', [true]]", "[1", "1]", "[", "[]", '"x"', "1.5", "'a", "a'"]
	Story.One("value " . Raw, Coerced.Bind(Raw))
Coerced(Raw) => Show(TomlCoerceValueExt(Raw))
for Value in [1, "x", [1, 2], Map("a", 1), Knobs()]
	Story.One("in the log " . A_Index, TomlConfigLogValue.Bind(Value))
