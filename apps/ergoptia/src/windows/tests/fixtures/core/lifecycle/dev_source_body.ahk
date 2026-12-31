; tests/fixtures/core/lifecycle/dev_source_body.ahk

; ==============================================================================
; MODULE: Source Of A Developer
; DESCRIPTION:
; Finds the clone a driver runs from and its Git folder, then watches its files
; and reloads once they settle, over stand-ins of the clock and of the notice of
; changes, with real files. Arguments: the report file, then an empty folder.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

; Where the driver lies in a clone, and what it shares there, as this file tells it.
global Windows := RegExReplace(A_LineFile, "i)^.*(\\apps\\[^\\]+\\src\\windows)\\.*$", "$1"), Common := StrReplace(Windows, "\windows", "\common")
global Home := A_Args[2], _SharedDir := Home . "\shared", Clock := 1000
Updater_IsLocalSource() => Story.Ask("local", 1)
TimingsGet(Section, Key) => Map("dev_source_bulk_threshold", 2, "dev_source_bulk_settle_ms", 500, "dev_source_git_hold_report_ms", 700)[Key]
EnvGet(Name) => Story.Ask("environment", "", Name)
FSChangeNotificationOpen(Folder, Deep, Filter) => Story.Ask("watch", "notice", Tidy(Folder) . "," . Deep . "," . Filter)
FSChangeNotificationTaken(Notice) => Story.Ask("changed", 1, Notice)
FSChangeNotificationClose(Notice) => Story.Ask("unwatch", 1, Notice)
#Include ..\..\..\..\_generated\repo_paths.ahk
#Include ..\..\..\..\core\logger\engine\tick_count.ahk
#Include ..\..\..\..\core\text\engine\json.ahk
#Include ..\..\..\..\core\lifecycle\engine\dev_source.ahk
Tidy(Text) => RegExReplace(StrReplace(StrReplace(Text, Home, "HOME"), Windows, "\DRIVER"), "Win32 \d+", "Win32 N")
Story.Tidy := Tidy

Put(Path, Text := "x") {
	SplitPath(Home . "\" . Path, , &Folder)
	DirCreate(Folder), Kept := FileOpen(Home . "\" . Path, "w", "UTF-8-RAW"), Kept.Write(Text), Kept.Close()
}
Drop(Path) => DirExist(Home . "\" . Path) ? DirDelete(Home . "\" . Path, true) : FileExist(Home . "\" . Path) ? FileDelete(Home . "\" . Path) : 0
Shown(Value) => IsObject(Value) ? Type(Value) : Value == "" ? "-" : Tidy(Value)
; What a piece of work gives, or its error with the folder of this run left out.
Given(Work) {
	try return Shown(Work())
	catch as Err
		throw %Type(Err)%(Tidy(Err.Message), , Err.Extra)
}
Run(Label, Work, Said := 0, Every := false) => Every ? Story.Each(Label, () => Given(Work), Said) : Story.One(Label, () => Given(Work), Said)

; The variable that names the clone, and the clone.
Named(Text) => (Put("shared\core\text\data\identifiers.json", Text), DevSource_EnvironmentName(_SharedDir))
for Name, Text in Map("whole", '{"dev_source":{"environment":"DEV"}}', "empty", '{"dev_source":{"environment":""}}', "a number", '{"dev_source":{"environment":5}}', "absent", "{}")
	Run("name, " . Name, Named.Bind(Text))
Clone(Marker := ".git\HEAD", Declared := true) => (Drop("clone"), Marker == "" ? 0 : Put("clone\" . Marker), Declared ? Put("clone" . Common . "\core\text\data\identifiers.json") : DirCreate(Home . "\clone" . Common), Home . "\clone")
Run("clone, installed", () => DevSource_ResolveRoot("C:\a", "C:\b", false)), Run("clone, derived", () => DevSource_ResolveRoot("", Clone() . Windows, true)), Run("clone, derived in slashes", () => DevSource_ResolveRoot("", StrReplace(Clone() . Windows, "\", "/"), true)), Run("clone, derived in capitals", () => DevSource_DeriveRoot(Clone() . StrUpper(Windows))), Run("clone, elsewhere", () => DevSource_DeriveRoot(Clone() . "\apps")), Run("clone, without Git", () => DevSource_DeriveRoot(Clone("") . Windows)), Run("clone, without its shared folder", () => DevSource_DeriveRoot(Clone(, false) . Windows)), Run("clone, its declaration a folder", () => (Root := Clone(, false), DirCreate(Root . Common . "\core\text\data\identifiers.json"), DevSource_DeriveRoot(Root . Windows)))
for Name, Pair in Map("named", ["C:\dev", "C:\dev"], "named in slashes", ["C:/dev", "C:/dev"], "named in another case", ["c:\DEV", "C:\dev"], "named on a server", ["\\host\dev", "\\host\dev"], "named by a drive", ["C:\", "C:"], "named with an end", ["C:\dev\", "C:\dev"], "named beside", ["dev", "dev"], "named by one slash", ["\dev", "\dev"], "named elsewhere", ["C:\dev", "C:\other"])
	Run("clone, " . Name, DevSource_ResolveRoot.Bind(Pair[1], Pair[2] . Windows, true))
Run("origin of none", () => DevSource_RootOrigin("", "x")), Run("origin named", () => DevSource_RootOrigin("r", "x")), Run("origin derived", () => DevSource_RootOrigin("r", ""))

; Its Git folder.
Git(Text) => (Clone(""), Put("clone\.git", Text), DevSource_GitDir(Home . "\clone"))
Run("Git folder", () => DevSource_GitDir(Clone())), Run("no Git folder", () => DevSource_GitDir(Clone(""))), Run("Git file without folder", () => Git("nothing")), Run("Git file to nowhere", () => Git("gitdir: C:\nowhere\at\all"))
Put("work\HEAD")
Run("Git file", () => Git("gitdir: " . Home . "\work`n")), Run("Git file in slashes", () => Git("gitdir: " . StrReplace(Home, "\", "/") . "/work`r`n")), Run("Git file beside", () => Git("other: x`ngitdir:`t..\work  `nlast")), Run("Git file to a file", () => Git("gitdir: ..\work\HEAD"))
Run("no operation", () => DevSource_GitOperation(Home . "\work")), Run("operation nowhere", () => DevSource_GitOperation("")), Run("operation nowhere, with every file there", Everywhere)
Everywhere() {
	FileExist.DefineProp("Call", {call: (*) => "A"})
	try return DevSource_GitOperation("")
	finally FileExist.DeleteProp("Call")
}
for Marker in ["index.lock", "MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "rebase-merge\head-name", "rebase-apply\head-name"]
	Run("operation " . Marker, Operated.Bind(Marker))
Operated(Marker) {
	Drop("work"), Put("work\" . Marker), Found := DevSource_GitOperation(Home . "\work"), Drop("work"), Put("work\HEAD")
	return Found
}

; Its files.
Sources() => (Drop("tree"), Put("tree\main.ahk"), Put("tree\note.txt"), Put("tree\core\a.ahk"), Put("tree\core\deep\b.ahk"), Put("tree\core\c.txt"), Put("tree\tests\t.ahk"), Put("tree\_generated\g.ahk"), Put("tree\core\tests\d.ahk"), Home . "\tree")
Listed(Found) {
	Text := ""
	for Path, Stamp in Found
		Text .= " " . Path . (RegExMatch(Stamp, "^\d{14}\|1$") ? "" : " stamped " . Stamp)
	return Found.Count . Text
}
Run("files", () => Listed(DevSource_Snapshot(Sources()))), Run("files of nowhere", () => Listed(DevSource_Snapshot(Home . "\none")))
Changes(Old, New) {
	Text := ""
	for Path in DevSource_SnapshotChanges(Old, New)
		Text .= " " . Path
	return LTrim(Text)
}
Run("changes", () => Changes(Map("a", 1, "b", 1, "c", 1), Map("a", 1, "b", 2, "d", 1))), Run("no change", () => Changes(Map("a", 1), Map("a", 1)))

; The watcher.
Arm(Fn, Delay) => Story.Say("timer(" . Fn.Name . "," . Delay . ")")
Reload() => (Story.Ask("reload", 1), "reloaded")
State() {
	W := _DevSourceWatcher
	return W is Map ? " files " . W["snapshot"].Count . " burst " . W["burst"].Count . " last " . W["last_change"] . " held '" . W["git_hold"] . "' since " . W["git_hold_since"] . " said " . W["git_hold_reported"] : " idle"
}
Begin(GitDir := Home . "\work") {
	global _DevSourceWatcher := 0, Clock := 1000
	DevSourceWatcher_Start(Sources(), GitDir, Reload, Arm, () => Clock)
}
; Work whose calls are neither told nor refused.
Quietly(Work) {
	Fault := Story.Fault, Kind := Story.Kind, Said := Story.Said, Story.Fault := "", Story.Said := Map(), Answer := Work(), Story.Reset(Said, Fault, Kind)
	return Answer
}
Run("watch", () => (Begin(), "watching" . State()), , true), Run("watch without Git", () => (Begin(""), "watching" . State())), Run("watch twice", () => (Begin(), DevSourceWatcher_Start(Home . "\tree", "", Reload, Arm))), Run("watch a Git folder gone", () => Begin(Home . "\gone")), Run("watch a Git file", () => Begin(Home . "\work\HEAD")), Run("watch by the clock of Windows", () => (_DevSourceNow() - A_TickCount) ~= "^0$|^-\d\d?$")
; One tick of the clock at Now, after Work; what it left.
Tick(Now, Work := () => 0) {
	global Clock := Now
	Work()
	return Shown(_DevSourceWatcherTick()) . State()
}
Steps(Rows*) {
	Quietly(Begin), Text := ""
	for Row in Rows
		Text .= " / " . Tick(Row*)
	return Text
}
Save(Names*) => () => SaveAll(Names)
SaveAll(Names) {
	for Name in Names
		Put("tree\" . Name, "longer " . Clock)
}
Run("tick idle", () => (Forget(), Shown(_DevSourceWatcherTick()))), Run("tick unchanged", () => Steps([1000]), Map("changed1", 0)), Run("tick for nothing", () => Steps([1000])), Run("saved", () => Steps([1000, Save("main.ahk")], [2000], [3000])), Run("saved, no notice", () => Steps([1000, Save("main.ahk")], [2000]), Map("changed1", 0, "changed2", 0)), Run("saved, notice once", () => Steps([1000, Save("main.ahk")], [2000], [3000]), Map("changed2", 0, "changed3", 0)), Run("saved twice", () => Steps([1000, Save("main.ahk")], [2000, Save("core\a.ahk")], [3000], [3100])), Run("another file", () => Steps([1000, Save("note.txt", "tests\t.ahk")], [2000])), Run("removed", () => Steps([1000, () => Drop("tree\core\a.ahk")], [2000]))
Run("many saved", () => Steps([1000, Save("main.ahk", "core\a.ahk", "core\deep\b.ahk")], [1499], [1500], [1600])), Run("two saved", () => Steps([1000, Save("main.ahk", "core\a.ahk")], [1001]))
Lock(Name := "index.lock") => () => Put("work\" . Name)
Free(Name := "index.lock") => () => Drop("work\" . Name)
Run("Git at work", () => (Free()(), Steps([1000, Save("main.ahk")], [1100, Lock()], [1799], [1800], [2500], [3000, Free()], [3001]))), Run("Git at work again", () => Steps([1000, Save("main.ahk")], [1100, Lock()], [1800], [1900, Free()], [1901, Lock()], [2000], [2700], [2800, Free()], [2801])), Run("Git at work, then another operation", () => Steps([1000, Save("main.ahk")], [1100, Lock()], [1200, () => (Free()(), Lock("MERGE_HEAD")())], [1300, Free("MERGE_HEAD")])), Run("Git at work, many saved", () => Steps([1000, Save("main.ahk", "core\a.ahk", "core\deep\b.ahk")], [1600, Lock()], [1700, Free()], [2199], [2200]))
Forget() {
	global _DevSourceWatcher := 0
}
Stopped() => (Quietly(Begin), Shown(DevSourceWatcher_Stop()) . State())
Run("stop", Stopped, , true), Run("stop idle", () => (Forget(), Shown(DevSourceWatcher_Stop()))), Run("stop held", () => (Quietly(Begin), _DevSourceWatcher["git_hold"] := "index.lock", Shown(DevSourceWatcher_Stop()) . State()))

; What this driver is, asked last: it is asked once.
Put("shared\core\text\data\identifiers.json", '{"dev_source":{"environment":"DEV"}}')
Run("installed paths, not local", DevSource_UsesInstalledPaths, Map("local1", 0)), Run("root", DevSource_Root), Run("root again", () => DevSource_Resolution()["root"] . "|" . DevSource_Resolution()["origin"]), Run("installed paths", DevSource_UsesInstalledPaths)
ExitApp(0)
