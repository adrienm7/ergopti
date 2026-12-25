; tests/fixtures/core/lifecycle/bundle_boot_body.ahk

; ==============================================================================
; MODULE: Boots Of A Compiled Build
; DESCRIPTION:
; Installs the files of a build in a folder of its own and boots on them again,
; with real files and stand-ins for the archive, its extractor, the dialogs and
; the exit. Arguments: the report file, then an empty folder.
; ==============================================================================

#Requires AutoHotkey v2.0
#SingleInstance Off
#NoTrayIcon
#Warn VarUnset, Off
#Include ..\stand_ins\stories.ahk

LEGACY_EXE_NAME := "Older.exe"
AppDirsWindowsSupportRelative() => "App"
OutputDebug(Text) => Story.Say("debug<" . Tidy(Text) . ">")
LoggerAppendBootstrapLine(Severity, Source, Text) => Story.Ask("boot-log", 1, Severity . "," . Source . "," . Text)
Ui_MsgBox(Text, Title, Options) => Story.Ask("box", "OK", Tidy(Text) . "," . Title . "," . Options)
ReloadTakeOver_Own(Work) => (Story.Say("sweep-later"), Work.Call())
TimerArmOneShotMs(Work, Delay) => Story.Ask("arm", 1, Work.Name . "," . Delay)
TimingsGet(Section, Name) => Section . "." . Name
ExitApp(Code := 0) {
	Story.Say("exit(" . Code . ")")
	throw Error("the program ended")
}
; The archive is a text; its extractor writes the files of the build.
FileInstall(Source, Destination, Overwrite) {
	Story.Ask("install", 1, Source . "," . Tidy(Destination) . "," . Overwrite)
	FileAppend("archive", Destination)
}
RunWait(Command, Dir := "", Options := "", *) {
	Status := Story.Ask("extract", 0, Tidy(Command) . "," . Options)
	if !RegExMatch(Command, '-C "(.*)"$', &Into)
		throw Error("no folder")
	if Status == 0
		DirCreate(Into[1] . "\sub"), FileAppend(Shipped.Text, Into[1] . "\sub\a.txt", "UTF-8-RAW"),
			FileSetTime(DateAdd(A_Now, Story.Said.Get("age", -1), "Days"), Into[1] . "\sub\a.txt")
	return Status
}
FileExist(Path) {
	if InStr(Path, "\System32\tar.exe")
		return Story.Ask("extractor", "A") ? "A" : ""
	loop files Path, "FD"
		return A_LoopFileAttrib
	return ""
}
class Shipped {
	static Text := "alpha", Row := 0
}
_Bundle_CompiledAssetInventory() => [Shipped.Row]
#Include ..\..\..\..\core\lifecycle\engine\bundle.ahk

Shipped.Row := ["sub/a.txt", 5, _CryptoSha256Cng("alpha")]
Home := A_Args[2]
; Names of this run, and the words Windows gives with an error number, are not told.
Tidy(Text) => RegExReplace(RegExReplace(StrReplace(StrReplace(StrReplace(Text, Home, "LOCAL"), A_WinDir, "WINDOWS"), ".workspace-" . ProcessExist() . "-", ".workspace-PID-"), "workspace-PID-\d+", "workspace-PID-TICK"), "\((\d+)\) [^.]*\.", "($1)")
; What the folder of the build holds, and whether a workspace is left.
Left() {
	Text := ""
	loop files Home . "\App\*", "DFR"
		Text .= " " . Tidy(SubStr(A_LoopFileFullPath, StrLen(Home) + 6))
	return Sort(Text, "D ")
}
Boot(IsWorker := false, IsCompiled := true) {
	global _DriverIsDetachedWorker := IsWorker, _BundleDir := "none", _BundleBootSweep := "", _BundleRetryRoots := []
	try Bundle_Init(IsCompiled), Answer := "booted"
	catch as Err
		Answer := Tidy(Err.Message)
	return Answer . " on " . Tidy(_BundleDir) . " swept " . (_BundleBootSweep is Map) . " with" . Left()
}
Told(Label, Said := 0, Arguments*) => Story.One(Label, Boot.Bind(Arguments*), Said)
EnvSet("LOCALAPPDATA", Home)
Told("from source", 0, false, false)
FileAppend("stamps of a source run: " . StrReplace(_Bundle_BuildMarker(), "`n", ",") . "`n", A_Args[1], "UTF-8-RAW")
BUNDLE_VERSION := "1.2.3", BUNDLE_COMMIT := "abc"
Told("without its archive", Map("install1", Error("no archive"))), Told("with an extractor that fails", Map("extract1", 1)), Told("without an extractor", Map("extractor1", 0))
Told("a worker first", 0, true), Told("first boot", Map("age", 1)), Told("second boot"), Told("a worker", 0, true)
Damaged := FileOpen(Home . "\App\bundle\sub\a.txt", "w", "UTF-8-RAW"), Damaged.Write("omega"), Damaged.Close()
FileSetTime(DateAdd(A_Now, -2, "Days"), Home . "\App\bundle\sub\a.txt"), Told("a damaged file"), Told("a repaired build")
BUNDLE_COMMIT := "def", Told("another build", Map("extract1", 1)), Told("a worker of another build", 0, true), Told("another build again")
Shipped.Text := "gamma", BUNDLE_COMMIT := "ghi", Told("an archive with other bytes")
FileAppend("", Home . "\file"), EnvSet("LOCALAPPDATA", Home . "\file"), Told("a folder that cannot be made")
EnvSet("LOCALAPPDATA", ""), EnvSet("USERPROFILE", ""), Told("no folder at all")
Story.One("the failure is not logged", () => (_Bundle_Fail("stage", "detail", OSError(5)), "went on"), Map("boot-log1", Error("no log")))
SecondSweep(Before) {
	global _BundleBootSweep := Before
	Bundle_ArmDeferredSweep()
	return "asked"
}
Story.One("second sweep", () => SecondSweep(Map())), Story.One("second sweep refused", () => SecondSweep(Map()), Map("arm1", 0))
Story.One("no second sweep", () => SecondSweep(""))
