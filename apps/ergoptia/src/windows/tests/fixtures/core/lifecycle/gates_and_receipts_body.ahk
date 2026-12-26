; tests/fixtures/core/lifecycle/gates_and_receipts_body.ahk

; ==============================================================================
; MODULE: Gates, Receipts And Releases
; DESCRIPTION:
; Projects the masters onto the features, keeps and reads the receipt of a build,
; times a reload and gives the keys back before an exit, over stand-ins that write
; every call down. Arguments: the report file, then an empty folder.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

global Home := A_Args[2], _SharedDir := "S:", Entries := [], Selected := "", Now := 1000
DateDiff(Late, Early, Unit) => Story.Ask("age", 9, Early . "," . Unit)
PerfCount(Name) => Story.Say("count(" . Name . ")")
JsonKnownRoot(Text) => Story.Ask("known", 0, Text)
JsonParse(Text) => Story.Ask("parse", Decoded(Text), Text)
FileExist(Path) => Story.Ask("exists", "A", Path)
FileRead(Path, Options) => Story.Ask("read", "keys=Text:text", Path . "," . Options)
FSReadStrict(Path) => Story.Ask("receipt", "", Tidy(Path))
FSWriteDurable(Path, Text) => Story.Ask("write", 1, Tidy(Path) . "," . Tidy(Text))
FSDelete(Path) => Story.Ask("delete", 1, Tidy(Path))
OutputDebug(Text) => Story.Say("debug<" . Text . ">")
_Bundle_BuildMarker() => Story.Ask("marker", "build")
_Bundle_ReadMarker(Folder) => Story.Ask("marker there", "build", Tidy(Folder))
_Bundle_AssetIsShipped(Folder, Row) => Story.Ask("shipped", 1, Tidy(Folder) . "," . Row[1])
_Bundle_VerifyStaging(Folder, Inventory) => Story.Ask("verify", 1, Tidy(Folder) . "," . Inventory.Length)
TimerArmOneShotMs(Work, Delay) => Story.Ask("arm", 1, Work.Name . "," . Delay)
TimingsGet(Section, Name) => Story.Ask("timing", 50, Section . "." . Name)
TickExpired(Since, Budget) => Story.Ask("expired", 0, (Since > 0 ? "tick" : "none") . "," . Budget)
PerfBudget_Report(Module, Name, Spent, Budget) => Story.Ask("budget", 1, Module . "," . Name . "," . Spent . "," . Budget)
EnvSet(Name, Value) => Story.Ask("set", 1, Name . "=" . Value)
EnvGet(Name) => Story.Ask("environment", "12", Name)
KeyboardHookGuard_RemoveHooks() => Story.Ask("hooks out", 1)
KeyboardHookGuard_RestoreHooks() => Story.Ask("hooks in", 1)
KeyboardHookGuard_KeysQueued() => Story.Ask("queued", 1)
KeyboardHookGuard_AnswerUntilQuiet() => Story.Ask("answered", 1)
Suspend(On) => Story.Ask("suspend", 1, On)
ManifestFindEntryByPath(Path) => Story.Ask("entry", Kinds(Path), Path)
ManifestFeatures() => Story.Ask("features", Entries)
KeylayoutEmulation_SelectedId(Features := "") => Story.Ask("emulated", Selected, Features is Map ? "given" : "live")
ErgoptiLayout_LayoutIsSelected(Features) => Story.Ask("selected", 1)
_HSDeepCloneMap(Source) {
	Copy := Map()
	for Key, Value in Source
		Copy[Key] := Value is Map ? _HSDeepCloneMap(Value) : Value
	return Copy
}
#Include ..\..\..\..\core\lifecycle\engine\master_gates.ahk
#Include ..\..\..\..\core\lifecycle\engine\bundle_receipt.ahk
#Include ..\..\..\..\core\timing\engine\reload_timing.ahk
#Include ..\..\..\..\core\lifecycle\engine\shutdown\key_release.ahk
; The folder of this run is not told, and a tab is made visible.
Tidy(Text) => StrReplace(StrReplace(Text, Home, "HOME"), "`t", "\t")
Story.Tidy := Tidy

; « keys=Label:group Label:group » as a manifest, « [] » as a list, « none » as an empty one.
Decoded(Text) {
	if Text == "[]"
		return []
	Root := Map()
	if !RegExMatch(Text, "^(\w+)=(.*)$", &Given)
		return Root
	Groups := Map()
	for Pair in StrSplit(Given[2], " ")
		Cut := StrSplit(Pair, ":"), Groups[Cut[2] == "7" ? 7 : Cut[2]] := Cut[1] == "8" ? 8 : Cut[1]
	return Root.Set(Given[1] == "keys" ? "hotstring_category_keys" : Given[1], Given[2] == "" ? Map() : Given[2] == "list:x" ? [] : Groups)
}
Kinds(Path) {
	if InStr(Path, "word")
		return Map("type", "string", "family", InStr(Path, "option") ? "option" : "feature", "default", "usual")
	return InStr(Path, "flag") ? Map("type", "boolean") : InStr(Path, "bare") ? Map() : 0
}
Shown(Value) {
	if Value is Map {
		Text := ""
		for Name, Item in Value
			Text .= (A_Index > 1 ? " " : "") . Name . "=" . Shown(Item)
		return "{" . Text . "}"
	}
	if Value is Array {
		Text := ""
		for Item in Value
			Text .= (A_Index > 1 ? " " : "") . Shown(Item)
		return "[" . Text . "]"
	}
	return Value is Func ? Value.Name : IsObject(Value) ? Type(Value) : Value == "" ? "-" : StrReplace(Tidy(Value), "`n", "\n")
}
Set(Name, Value) {
	global
	return %Name% := Value
}

; What the masters leave of the features; Closed names the categories that are off.
Gate(Closed, Features, TapHold := Map("keys", Map("a", 1), "delay", 5), Log := 0) => (
	ApplyMasterGatesToFeatures(Features, TapHold, (Name) => (Story.Say("gate(" . Name . ")"), !InStr("," . Closed . ",", "," . Name . ",")), Log),
	Shown(Features) . " " . Shown(TapHold))
Layout() => Map("layout", Map("ergopti_base", 1, "ergopti_alt_gr", 1, "ergopti_variant", "other", "flag", 1, "bare", 1, "count", 3))
Shortcuts() => Map("shortcuts", Map("personal", Map("one", 1, "none", 0, "two", 2, "text", "1"), "group", Map("enabled", 1, "delay", 4, "flag", 1), "nested", Map("enabled", 1, "deep", Map("enabled", 1, "flag", 1)), "word", "chosen", "option_word", "chosen", "enabled", 1))
Hotstrings() => Map("hotstrings", Map("text", Map("one", Map("enabled", 1), "two", Map("other", 1), "three", 1), "more", Map("one", Map("enabled", 1)), "word", "chosen", "flag", 1))
Dynamic(On) => Map("hotstrings", Map("dynamic", Map("enabled", On, "date", Map("enabled", 1), "plain", 3, "other", Map("delay", 1))))

for Off in [["", "none closed"], ["Layout", "layout closed"], ["Shortcuts", "shortcuts closed"], ["Hotstrings", "hotstrings closed"], ["Text", "text closed"], ["TapHolds", "tap-holds closed"]] {
	Closed := Off[1]
	Story.One("gates, layout, " . Off[2], ((Shut) => Gate(Shut, Layout())).Bind(Closed))
	Story.One("gates, shortcuts, " . Off[2], ((Shut) => Gate(Shut, Shortcuts())).Bind(Closed))
	Story.One("gates, hotstrings, " . Off[2], ((Shut) => Gate(Shut, Hotstrings())).Bind(Closed))
}
for On in [0, 1]
	Story.One("gates, dynamic " . On, ((Value) => Gate("", Dynamic(Value))).Bind(On))
Story.One("gates, dynamic without switch", () => Gate("", Map("hotstrings", Map("dynamic", Map("date", Map("enabled", 1))))))
Story.One("gates, nothing", () => Gate("Layout,Shortcuts,Hotstrings,TapHolds", Map(), Map()))
Story.Each("gates, told", () => Gate("Text", Hotstrings(), , (Given*) => Story.Ask("said", 1, Shown(Given))))
Story.One("gates of no features", () => ApplyMasterGatesToFeatures(0, Map(), (*) => 1))
Story.One("gates of no tap-hold", () => ApplyMasterGatesToFeatures(Map(), 0, (*) => 1))
Story.One("gates of no question", () => ApplyMasterGatesToFeatures(Map(), Map(), 0))
; Kinds of node.
Story.One("node at the root", () => (Node := Map("enabled", 1, "other", 1), _MG_DisableFeatureNode(Node, "root"), Shown(Node)))
Story.One("node below, alone", () => (Node := Map("enabled", 1, "flag", 1), _MG_DisableFeatureNode(Node, "root.node"), Shown(Node)))
Story.One("node below, with others", () => (Node := Map("enabled", 1, "flag", 1, "sub", Map()), _MG_DisableFeatureNode(Node, "root.node"), Shown(Node)))
Story.One("node of a word elsewhere", () => (Node := Map("word", "chosen"), _MG_DisableFeatureNode(Node, "short"), Shown(Node)))

; A registry layout selected, and the layers without a layout.
Entry(Section, Id, Reason := "why") => (Row := Map("section", Section, "id", Id), Reason == "" ? 0 : Row["superseded_reason_key"] := Reason, Row)
Declared := [Entry("layout", "ergopti_variant"), Entry("layout", "direct_access_digits"), Entry("layout", "flag"), Entry("shortcuts.group", "delay"), Entry("shortcuts.group.delay", "x"), Entry("shortcuts.gone", "x"), Entry("shortcuts", "off"), Entry("shortcuts", "missing"), Entry("shortcuts", "direct_access_digits"), Entry("shortcuts", "ergopti_variant"), Entry("shortcuts", "kept", "")]
Many() => Map("layout", Map("ergopti_variant", "other", "direct_access_digits", 1, "flag", 1), "shortcuts", Map("group", Map("delay", 4), "off", 0, "direct_access_digits", 1, "ergopti_variant", "other", "kept", 1))
Superseded(Features, Given*) => _MG_SupersedeForEmulatedLayout(Features, Given*) . " " . Shown(Features)
Story.One("superseded by none", () => Superseded(Many()))
Set("Entries", Declared), Set("Selected", "bepo")
Story.One("superseded", () => Superseded(Many()))
Story.One("superseded, usual variant", () => Superseded(Map("layout", Map("ergopti_variant", "ergopti"))))
Story.One("superseded, no variant", () => Superseded(Map("layout", Map("other", 1))))
Story.One("superseded, given", () => Superseded(Many(), [Declared[3]]))
Story.One("superseded in the gates", () => Gate("", Many()))
Story.One("superseded entries", () => LayoutSupersededFeatures().Length)
for Row in [Declared[1], Declared[3], Entry("shortcuts", "ergopti_variant"), Entry("shortcuts", "x", "")]
	Story.One("reason of " . Row["section"] . " " . Row["id"], ((R) => Shown(LayoutSupersededReason(R)) . " " . Shown(LayoutSupersededReason(R, Map()))).Bind(Row))
Set("Entries", []), Set("Selected", "")
Story.One("reason without layout", () => Shown(LayoutSupersededReason(Declared[3])))
Layers(Features) => _MG_GateLayersOnSelection(Features) . " " . Shown(Features)
Story.One("layers with a layout", () => Layers(Layout()))
Story.One("layers without layout", () => Layers(Layout()), Map("selected1", 0))
Story.One("layers without layout, one off", () => Layers(Map("layout", Map("ergopti_base", 0, "ergopti_alt_gr", 1))), Map("selected1", 0))
Story.One("layers without layout nor layer", () => Layers(Map("layout", Map())), Map("selected1", 0))
Story.One("layers of nothing", () => Layers(Map()))
Story.One("layers of a word", () => Layers(Map("layout", "x")))
Story.One("layers in the gates", () => Gate("", Layout()), Map("selected1", 0))

; The categories of the hotstrings: from a manifest, read again each time.
Story.Each("categories", () => Shown(_MG_LoadSubCategories()))
Story.One("categories again", () => Shown(_MG_LoadSubCategories()))
Story.One("categories elsewhere", () => Shown(_MG_LoadSubCategories("P:\m.json")), Map("read1", "keys=More:more"))
Story.One("categories known", () => Shown(_MG_LoadSubCategories()) . Shown(_MG_LoadSubCategories()), Map("read1", "x", "read2", "x", "known1", Decoded("keys=Known:known")))
Story.One("categories after a mark", () => Shown(_MG_LoadSubCategories()), Map("read1", Chr(0xFEFF) . "keys=Marked:marked"))
for Text in ["", Chr(0xFEFF), "[]", "none", "other=A:b", "keys=", "keys=list:x", "keys=A:", "keys=:a", "keys=A:7", "keys=8:a"]
	Story.One("categories of <" . StrReplace(StrReplace(Text, Chr(0xFEFF), "mark"), ":", "/") . ">", ((T) => Shown(_MG_LoadSubCategories())).Bind(Text), Map("read1", Text))
Story.One("categories, twice a list", () => (Shown(_MG_ParseManifestContent("[]")), Shown(_MG_ParseManifestContent("[]"))))

; What the person chose stays beside what runs.
Desired() => Shown(MasterGateDesiredFeatures(Map("layout", 1, "other", 2))) . " " . Shown(MasterGateDesiredTapHold(Map("mine", 1)))
Story.One("desired before", Desired)
Story.One("desired, refused", () => MasterGateInitialize(Map(), Map(), 0))
Story.One("desired still before", Desired)
Kept := Map("layout", Map("flag", 1), "shortcuts", Map("flag", 1), "extra", 3)
Story.One("desired kept", () => MasterGateInitialize(Kept, TapKept := Map("keys", Map("a", 1)), (Name) => 0, (Given*) => Story.Say("said")) . Shown(Kept) . Shown(TapKept))
Story.One("desired after", Desired)
Story.One("desired twice", () => MasterGateInitialize(Kept, Map(), (Name) => 1))

; The receipt of a build. Two shipped files, one below a folder.
Tree := Home . "\Tree"
DirCreate(Tree . "\Sub"), FileAppend("abc", Tree . "\Sub\A.TXT"), FileAppend("hello", Tree . "\b.exe")
FileSetTime("20240102030405", Tree . "\Sub\A.TXT"), FileSetTime("20240102030406", Tree . "\b.exe")
Rows := [["sub/a.txt", 3], ["b.exe", 5]]
Story.Each("tree", () => Shown(_Bundle_DescribeTree(Tree, Rows)))
Story.One("tree, latest first", () => Shown(_Bundle_DescribeTree(Tree, [Rows[2], Rows[1]])))
for Age in [1, 2, 3]
	Story.One("tree aged " . Age, () => Shown(_Bundle_DescribeTree(Tree, Rows)), Map("age1", Age))
Story.One("tree of nothing", () => Shown(_Bundle_DescribeTree(Tree, [])))
Story.One("tree of another size", () => Shown(_Bundle_DescribeTree(Tree, [["b.exe", 6]])))
Story.One("tree without a file", () => Shown(_Bundle_DescribeTree(Tree, [["c.exe", 5]])))
Story.One("tree without a file, sized as told", () => Shown(_Bundle_DescribeTree(Tree, [["c.exe", -1]])))
Receipt := "build`nsub/a.txt`t3`t20240102030405`nb.exe`t5`t20240102030406"
Held() => _Bundle_ReceiptHolds(Tree, Rows)
Story.Each("holds", Held, Map("receipt1", Receipt))
Story.One("holds another", Held, Map("receipt1", StrUpper(Receipt)))
Story.One("holds nothing of nothing", Held, Map("receipt1", "", "age1", 0))
Story.Each("written", () => Shown(_Bundle_WriteReceipt(Tree, Rows)))
for Name in ["a.js", "a.HTML", "a.json", "a.toml", "a.txt", "a.md", "a.css", "a.keylayout", "a.woff2", "a.otf", "a.ttf", "a.bmp", "a.ico", "a.png", "x/license", "x/notice", "license", "a.dll", "a.js.exe", "xjs"]
	Story.One("trusted " . Name, ((N) => _Bundle_RunnablesAreShipped("T:", [[N, 1]])).Bind(Name))
Story.Each("runnables", () => _Bundle_RunnablesAreShipped("T:", [["a.exe", 1], ["a.txt", 1], ["b.dll", 1]]))
Seen() {
	global _BundleUnread, _BundleAdmission
	Left := _BundleUnread, How := _BundleAdmission
	return (Left ? Tidy(Left.Dir) . " " . Left.Inventory.Length . " next " . Left.Next : "-") . " " . (How ? How.Trusted . (How.FoldersMs >= 0 && How.TotalMs >= How.FoldersMs && How.TotalMs < 60000 ? " timed" : " untimed") : "-")
}
Fresh() => (Set("_BundleUnread", 0), Set("_BundleAdmission", 0))
Admit() => (Fresh(), _Bundle_Admit(Tree, Rows) . " " . Seen())
Story.Each("admit on its receipt", Admit, Map("receipt1", Receipt))
Story.Each("admit read in full", Admit)
Arm(Unread, How) => (Set("_BundleUnread", Unread), Set("_BundleAdmission", How), Shown(Bundle_ArmDeferredCheck()))
Unread(Next := 1) => {Dir: "T:", Inventory: [["a", 1], ["b", 1], ["c", 1]], Next: Next}
Story.Each("arm, trusted", () => Arm(Unread(), {Trusted: 1, FoldersMs: 3, TotalMs: 9}))
Story.One("arm, read", () => Arm(0, {Trusted: 0, FoldersMs: 3, TotalMs: 9}))
Story.One("arm, nothing", () => Arm(0, 0))
Slice(Next := 1) => (Fresh(), Set("_BundleUnread", Next ? Unread(Next) : 0), _Bundle_CheckSlice(), Seen())
Story.Each("slice", Slice)
Story.Each("slice stopped by the clock", Slice, Map("expired2", 1))
Story.One("slice stopped at the end", Slice, Map("expired3", 1))
Story.One("slice of the last", () => Slice(3))
Story.One("slice past the last", () => Slice(4))
Story.One("slice of nothing", () => Slice(0))
Story.Each("slice of an altered file", Slice, Map("shipped2", 0))
Story.One("slice of another build", Slice, Map("shipped2", 0, "marker there1", "newer"))

; A reload timed from one driver to the next.
Story.Each("launch", () => ReloadTimingLaunchStamped(() => Story.Ask("start", "started"), 77))
Story.One("launch now", () => ReloadTimingLaunchStamped(() => "started") . (Abs(A_TickCount - RegExReplace(Story.Trace, "s).*TICK=(\d+).*", "$1")) < 5000 ? " now" : " never") . (Story.Trace := ""))
Story.Each("inherited", () => Shown(ReloadTimingTakeInherited()))
Story.One("inherited nothing", () => Shown(ReloadTimingTakeInherited()), Map("environment1", ""))
Story.One("verdict before", ReloadTimingResult)
for Given in ["", "x", "12x", "x12", "100", "101", "99", "0", "123456789012345678", "1234567890123456789"] {
	Story.One("served from <" . Given . ">", ((G) => Shown(ReloadTimingKeysServed(G, 90, 100))).Bind(Given))
	Story.One("complete from <" . Given . ">", ((G) => (_ReloadTimingVerdict("old"), Shown(ReloadTimingComplete(G, 100)) . " " . Shown(ReloadTimingResult()))).Bind(Given))
}
Story.Each("complete", () => (_ReloadTimingVerdict("old"), Shown(ReloadTimingComplete("40", 100)) . " " . Shown(ReloadTimingResult())))

; The keys given back before an exit, and taken again.
Release(Given*) {
	State := ExitKeyReleaseNew()
	for Pair in Given
		State[Pair[1]] := Pair[2]
	return State
}
With(State, Work) => Shown(Work(State)) . " " . Shown(State)
Story.One("keys at first", () => Shown(ExitKeyReleaseNew()))
Through(State) => ExitKeysLetThrough(, State)
Again(State) => ExitKeysServeAgain(, State)
First(State) => ExitKeysMustServeFirst(, State)
Story.Each("keys through", () => With(Release(), Through))
for Wait in ["asked", "hooks out", "over"] {
	Story.One("keys through, last wait " . Wait, ((W) => With(Release(["last_wait", W]), Through)).Bind(Wait))
	Story.One("keys again, last wait " . Wait, ((W) => With(Release(["last_wait", W]), Again)).Bind(Wait))
	Story.One("keys again after, last wait " . Wait, ((W) => With(Release(["last_wait", W], ["let_through", true]), Again)).Bind(Wait))
}
Story.One("keys out", () => (State := Release(), ExitKeysAreOut(State) . (Through(State), ExitKeysAreOut(State)) . (Again(State), ExitKeysAreOut(State)) . ExitKeysAreOut()))
Story.One("keys again of none", () => With(Release(), Again))
Story.Each("keys again", () => With(Release(["let_through", true]), Again))
Story.Each("keys first", () => (State := Release(), Text := "", Turns(4, () => Text .= First(State)), Text . " " . Shown(State)))
Turns(Count, Work) {
	loop Count
		Work()
}
for Idle in [49, 50, 51]
	Story.One("interrupt after " . Idle, ((I) => ExitMayInterruptKey(() => Story.Ask("idle", I))).Bind(Idle))
Story.One("interrupt by the clock of Windows", () => ExitMayInterruptKey(), Map("timing1", 1 << 40))
Story.Each("release", () => (State := Release(), Shown(ExitKeyRelease(State, , , () => Story.Ask("paused", 0))) . ExitKeyReleaseHoldsSuspend(State) . " " . Shown(State)))
Story.One("release while paused", () => (State := Release(), ExitKeyRelease(State, , , () => 1) . ExitKeyReleaseHoldsSuspend(State) . " " . Shown(State)))
Story.One("release twice", () => (State := Release(), ExitKeyRelease(State), Story.Trace := "", ExitKeyRelease(State) . " " . Shown(State)))
Story.One("release of the driver", () => (ExitKeyReleaseHoldsSuspend() . ExitKeyRelease() . ExitKeyReleaseHoldsSuspend() . ExitKeysLetThrough() . ExitKeysMustServeFirst() . Shown(ExitKeysServeAgain()) . ExitKeyRelease() . " " . Shown(_ExitKeyReleaseState())))
ExitApp(0)
