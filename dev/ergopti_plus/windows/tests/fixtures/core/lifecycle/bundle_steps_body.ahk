; tests/fixtures/core/lifecycle/bundle_steps_body.ahk

; ==============================================================================
; MODULE: Steps Of A Bundle Installation
; DESCRIPTION:
; Installs an archive, puts the previous files back, retires and sweeps the
; workspaces with each move, removal and process refused in turn, over stand-ins
; of the folders. Arguments: the report file, then an empty folder.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

LEGACY_EXE_NAME := "Older.exe"
global Home := A_Args[2], Folders := Map(), _BundleRetryRoots := []
AppDirsWindowsSupportRelative() => "App"
LoggerAppendBootstrapLine(Severity, Source, Text) => Story.Ask("boot-log", 1, Severity . "," . Source . "," . Text)
Ui_MsgBox(Text, Title, Options) => Story.Ask("box", "OK", Text . "," . Title . "," . Options)
ExitApp(Code := 0) => Story.Ask("exit", 0, Code)
OutputDebug(Text) => Story.Say("debug<" . Tidy(Text) . ">")
DirExist(Path) => Story.Ask("folder", Folders.Has(Path) ? "D" : "", Tidy(Path))
DirMove(From, To, Over) => Story.Ask("move", 1, Tidy(From) . "," . Tidy(To) . "," . Over)
DirDelete(Path, Whole) => Story.Ask("remove", 1, Tidy(Path) . "," . Whole)
DirCreate(Path) => Story.Ask("make", 1, Tidy(Path))
FileDelete(Path) => Story.Ask("unlink", 1, Tidy(Path))
FileExist(Path) => Story.Ask("extractor", "A", Tidy(Path))
RunWait(Command, Dir := "", Options := "", *) => Story.Ask("extract", 0, Tidy(Command) . "," . Options)
ProcessExist(Pid := 0) => Story.Ask("process", Pid || 4, Pid)
ProcessGetName(Pid) => Story.Ask("image", Pid == 4 ? "me.exe" : "other.exe", Pid)
ReloadTakeOver_Own(Work) => Story.Ask("own", 1)
TimerArmOneShotMs(Work, Delay) => Story.Ask("arm", 1, Work.Name . "," . Delay)
TimingsGet(Section, Name) => 50
#Include ..\..\..\..\core\lifecycle\engine\bundle.ahk
; The folder of this run, the one of Windows and a workspace named by the clock.
Tidy(Text) => RegExReplace(StrReplace(StrReplace(Text, Home, "HOME"), A_WinDir, "WINDOWS"), "workspace-4-\d{3,}", "workspace-4-NOW")
Story.Tidy := Tidy
Replace(Fn, Name, Usual) => Fn.DefineProp("Call", {call: (Self, Given*) => Story.Ask(Name, Usual, Listed(Given))})
Listed(Items) {
	Text := ""
	for Index in Range(Items.Length)
		Text .= (Index > 1 ? "," : "") . (Items.Has(Index) ? IsObject(Items[Index]) ? Type(Items[Index]) : Tidy(Items[Index]) : "unset")
	return Text
}
Range(Count) {
	Numbers := []
	loop Count
		Numbers.Push(A_Index)
	return Numbers
}
Replace(PLC_CurrentProcessIdStrict, "myself", 4), Replace(FSCreateDirectoryExclusiveStrict, "reserve", 1), Replace(FSWriteDurable, "write", 1)
_Bundle_AssetIsShipped.DefineProp("Call", {call: (Self, Dir, Row) => Story.Ask("shipped", 1, Dir . "," . Row[1])})

Space(Owned := true) => Map("root", "W:", "owned", Owned, "staging", "W:\staging", "rollback", "W:\rollback", "zip", "W:\archive.zip")
Retry() {
	Text := " retry"
	for Root in _BundleRetryRoots
		Text .= " " . Tidy(Root)
	return Text
}
; The folders Names exist while Work runs.
With(Names, Work) {
	Folders.Clear(), _BundleRetryRoots.Length := 0
	for Name in StrSplit(Names, " ")
		Folders[Name] := 1
	return Work()
}
Digest := Format("{:064}", 0), Rows := [["a.dll", 1, Digest]]
Installed(Names) => With(Names, () => (Workspace := Space(), "<" . Tidy(_Bundle_InstallArchive("B:", Workspace, Rows)) . "> owned " . Workspace["owned"] . Retry()))
Story.Each("install", () => Installed("W:\staging")), Story.Each("install over another", () => Installed("W:\staging B:"))
Story.One("install over another, the move refused, its files kept", () => Installed("W:\staging B: W:\rollback"), Map("move2", Error("busy")))
Story.One("install over another, both moves refused", () => Installed("W:\staging B: W:\rollback"), Map("move2", Error("busy"), "move3", Error("still busy")))
Story.One("install, the move and the removal refused", () => Installed("W:\staging"), Map("move1", Error("busy"), "remove1", Error("held")))
Story.One("install over another, the first move and the removal refused", () => Installed("W:\staging B:"), Map("move1", Error("busy"), "remove1", Error("held")))
Story.One("install without staging", () => Installed(""))

; The archive's list, row by row.
Verified(Inventory) => With("S:", () => _Bundle_VerifyStaging("S:", Inventory))
Story.One("list", () => Verified(Rows)), Story.One("list of nothing", () => Verified([])), Story.One("list that is none", () => Verified(5)), Story.One("list of no folder", () => With("", () => _Bundle_VerifyStaging("S:", Rows)))
Story.One("list left out", () => With("S:", () => _Bundle_VerifyStaging("S:"))), Story.One("list of a file that raises", () => Verified(Rows), Map("shipped1", Error("no")))
for Name, Row in Map("one short", ["a", 1], "one long", ["a", 1, Digest, 1], "no name", ["", 1, Digest], "a number for a name", [5, 1, Digest], "a backslash", ["a\b", 1, Digest], "a drive", ["c:a", 1, Digest], "a line end", ["a`n", 1, Digest], "a return", ["a`r", 1, Digest], "a root", ["/a", 1, Digest], "a parent", ["../a", 1, Digest], "a parent inside", ["a/../b", 1, Digest], "a parent last", ["a/..", 1, Digest], "itself", ["./a", 1, Digest], "itself last", ["a/.", 1, Digest], "an empty folder", ["a//b", 1, Digest], "three dots", ["a/.../b", 1, Digest], "a dot file", [".a/..b", 1, Digest], "an empty file", ["a", 0, Digest], "a negative size", ["a", -1, Digest], "a size in letters", ["a", "1", Digest], "a short digest", ["a", 1, SubStr(Digest, 2)], "a long digest", ["a", 1, Digest . "0"], "a capital digest", ["a", 1, "A" . SubStr(Digest, 2)], "no digest", ["a", 1, 5])
	Story.One("list row of " . Name, Verified.Bind([Row]))
Story.One("list row that is none", () => Verified([5])), Story.One("list with the same name", () => Verified([["a", 1, Digest], ["A", 1, Digest]])), Story.One("list with two names", () => Verified([["a", 1, Digest], ["b", 1, Digest]])), Story.One("list with a file changed", () => Verified([["a", 1, Digest], ["b", 1, Digest]]), Map("shipped2", 0))

; The workspace: reserved, cleaned, restored and retired.
Reserved(Given*) => (Workspace := _Bundle_AcquireWorkspace("B:", Given*), Workspace["root"] . " " . Workspace["staging"] . " " . Workspace["rollback"] . " " . Workspace["zip"] . " " . Workspace["owned"])
Story.Each("reserve", () => Reserved(7)), Story.One("reserve for another", () => Reserved(7, 9)), Story.One("reserve, the folder and its removal refused", () => Reserved(7), Map("make1", Error("full"), "remove1", Error("held")))
Story.One("reserve now", () => Tidy(Reserved()))
Cleaned(Names, Given*) => With(Names, () => (Workspace := Given.RemoveAt(1), _Bundle_CleanupWorkspace(Workspace, Given*), "owned " . Workspace["owned"]))
Restored(Names, Workspace) => With(Names, () => (_Bundle_RestoreRollback(Workspace, "B:"), "restored"))
Retired(Names, Given*) => With(Names, () => _Bundle_RetireWorkspace(Space(), Given*) . Retry())
for Name, Workspace in Map("nobody", 0, "a workspace of nobody", Space(false), "an empty workspace", Map())
	Story.One("clean " . Name, Cleaned.Bind("", Workspace)), Story.One("restore " . Name, Restored.Bind("", Workspace))
Story.One("clean", () => Cleaned("", Space())), Story.One("clean before the files are back", () => Cleaned("W:\rollback", Space())), Story.One("clean once committed", () => Cleaned("W:\rollback", Space(), true))
Story.One("restore nothing", () => Restored("", Space())), Story.One("restore", () => Restored("W:\rollback", Space()))
Raised() {
	try return Restored("W:\rollback", Space())
	catch as Err
		return Err.Message . " because " . Err.Extra
}
Story.One("restore refused", Raised, Map("move1", Error("busy")))
Story.Each("retire", () => Retired("")), Story.One("retire before the files are back", () => Retired("W:\rollback")), Story.One("retire once committed", () => Retired("W:\rollback", true))

; Whether the owner of a workspace still runs.
Alive() => _Bundle_WorkspaceOwnerAlive(9)
Story.Each("owner", Alive), Story.One("owner whose image is itself", Alive, Map("image1", "ME.exe")), Story.One("owner whose image is the driver", Alive, Map("image1", Identifiers.App.EXE)), Story.One("owner whose image is the former driver", Alive, Map("image1", "older.EXE")), Story.One("owner whose image has no name", Alive, Map("image1", "", "image2", "")), Story.One("owner whose number is another", Alive, Map("process1", 8))
Story.One("owner called mutated", Alive, Map("image1", "mutated", "image2", Error("no")))

; The workspaces left by others.
Real := Home . "\bundle"
for Name in ["9-1", "4-2", "10-3", "9-1x", "0-1", "x-1", "11-4", "12345678901-1"]
	FSMake(Real . ".workspace-" . Name)
FSMake(Path) {
	ComObject("Scripting.FileSystemObject").CreateFolder(Path)
}
FileAppend("", Real . ".workspace-13-1")
Swept(Own*) => (Found := _Bundle_SweepStaleWorkspaces(Real, 4, Own), "removed " . Found["removed"] . " kept " . Found["kept"] . " failed " . Joined(Found["failed"]))
Joined(Items) {
	Text := ""
	for Item in Items
		Text .= "<" . Tidy(Item) . ">"
	return Text
}
Unlisted() {
	_Bundle_WorkspaceOwnerAlive.DefineProp("Call", {call: (*) => Raise("no process list")})
	try return Swept()
	finally _Bundle_WorkspaceOwnerAlive.DeleteProp("Call")
}
Raise(Text) {
	throw Error(Text)
}
FSMake(Home . "\BUNDLE.WORKSPACE-15-1")
Story.One("sweep without a process list", Unlisted), Story.One("sweep", Swept), Story.One("sweep with an owner alive", Swept, Map("image1", "me.exe")), Story.One("sweep of its own", () => Swept("X:\BUNDLE.workspace-4-2")), Story.One("sweep of a name without a folder", () => Swept("bundle.workspace-4-2")), Story.One("sweep refused", Swept, Map("remove1", Error("held"), "remove2", Error("held too")))
Deferred(Before) {
	global _BundleDir := Real, _BundleRetryRoots := ["X:\bundle.workspace-4-2"], _BundleBootSweep := Before
	_Bundle_DeferredSweep()
	return "left " . _BundleRetryRoots.Length
}
Story.One("later sweep", () => Deferred(Map("removed", 5))), Story.One("later sweep without a first", () => Deferred("")), Story.One("later sweep refused", () => Deferred(Map("removed", 5)), Map("remove1", Error("held")))
AtBoot() {
	global _BundleRetryRoots := ["X:\bundle.workspace-4-2"], _BundleBootSweep := ""
	_Bundle_SweepAtBoot(Real)
	return "left " . _BundleRetryRoots.Length . " removed " . _BundleBootSweep["removed"]
}
Story.One("sweep at boot", AtBoot)

; The extractor's command, and the end of a boot that failed.
for Row in [["Z:\a.zip", "D:\d"], ["", "D:\d"], ["Z:\a.zip", ""], ['Z:\a".zip', "D:\d"], ["Z:\a.zip", "D:\"], ["Z:\a\", "D:\d"]]
	Story.One("command " . A_Index, ((Zip, Into) => Tidy(_Bundle_BuildUnzipCommand(Zip, Into))).Bind(Row*))
Story.Each("extract", () => _Bundle_Unzip("Z:\a.zip", "D:\d"), , , [0, 1, "raise"]), Story.One("extract nowhere", () => _Bundle_Unzip("Z:\a.zip", ""))
Failed(Given*) => (_Bundle_Fail("stage", "detail", Given*), "went on")
Story.Each("fail", () => Failed(OSError(5))), Story.One("fail without an error", Failed), Story.One("fail for another error", () => Failed(Error("x")))
Ports := Map("log", (Given*) => Story.Ask("own log", 1, Listed(Given)), "show", (Text) => Story.Ask("own show", 1, Text), "exit", (Code) => Story.Ask("own exit", 1, Code))
Story.Each("fail by its ports", () => Failed(OSError(6), Ports))
for Row in [["", "x"], ["__A__", "A"], ["__B__", "A"], ["1.2", "A"]]
	Story.One("stamped <" . Row[1] . "> " . Row[2], _Bundle_IsStamped.Bind(Row*))
