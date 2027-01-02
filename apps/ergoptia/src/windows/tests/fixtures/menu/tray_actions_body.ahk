; tests/fixtures/menu/tray_actions_body.ahk

; ==============================================================================
; MODULE: Tray Actions Child
; DESCRIPTION:
; Runs the tray rows of menu/ui/builder/actions.ahk, the application list rows
; of menu/ui/builder/hotstring_app_rows.ahk and the disabled-entry rows of
; menu/ui/builder/language_rows.ahk with no port given, so each
; reaches the function production calls, in a process where that function is a
; recorded double: Notepad, the picker and the settings file are never touched.
; Writes one line per case to the file named on the command line.
;
; FEATURES & RATIONALE:
; 1. The suite holds a refusing EnsurePersonalShortcutsFile for every test, so
;    the launch that follows a created file can only be watched here.
; ==============================================================================

#Requires AutoHotkey v2.0
#NoTrayIcon
#SingleInstance Off
#Warn All, Off

#Include ../../../_generated/config_keys.ahk
#Include ../../../menu/ui/builder/actions.ahk
#Include ../../../menu/ui/builder/hotstring_app_rows.ahk
#Include ../../../menu/ui/builder/language_rows.ahk





; ==========================
; ==========================
; ======= 1/ Doubles =======
; ==========================
; ==========================

class Child {
	static calls := []
	static answers := Map()
}

; Records a call as "name argument argument" and answers what the case asked for, 1 by default.
Called(Name, Args*) {
	Text := Name
	for Value in Args
		Text .= " " . (IsObject(Value) ? Type(Value) : Value)
	Child.calls.Push(Text)
	Answer := Child.answers.Get(Name, 1)
	return HasMethod(Answer, "Call") ? Answer.Call(Args*) : Answer
}

global ScriptInformation := Map("PersonalAhkPath", "C:\Users\Someone\personal_shortcuts.ahk")
global Features := Map("hotstrings", Map("disabled_apps", ["game.exe", "chat.exe"]))
global PickerOptions := 0

t(Key) => Key
EnsurePersonalShortcutsFile(Path, AllowReload := true) => Called("ensure", Path, AllowReload)
ConfigReportPersistenceFailure(What) => Called("persistence", What)
ShellRunner_SystemProgramCommand(Name, Arguments := "") => "<" . Name . "> " . Arguments
Run(Command, *) => Called("run", Command)
LoggerError(Area, Message, Args*) => Called("error", Area, Format(Message, Args*))
LoggerInfo(Area, Message, Args*) => Called("info", Area, Format(Message, Args*))
LogOpeners_OpenFolder() => Called("folder")
LogOpeners_OpenTodayLog() => Called("today")
LogOpeners_OpenTodayErrors() => Called("errors")
WriteFeatureV2(Source, Path, List) => Called("write", Path, List.Length)
GameChatMode_Refresh() => Called("game-chat")
RebuildTrayMenu() => Called("rebuild")
LanguageConflicts_DisabledWith(Settings, Key, Off) => [Key . (Off ? " off" : " on")]
LanguageConflicts_ParseEntryKey(Key) => Map("trigger", Key, "group", "g", "section", "s")
LanguageConflicts_Settings() => Map("languages", ["fr"], "apps", Map(), "disabled", [])
LanguageConflicts_Publish(Section) => Called("publish", Section["disabled_entries"][1])
RebuildHotstringsLive() => Called("hotstrings")
AppPicker_Show(Options) {
	global PickerOptions := Options
	return Called("picker")
}

Expect(Wanted, Got, What) {
	if Wanted !== Got
		throw Error(What . ": expected <" . Wanted . ">, got <" . Got . ">")
}

Calls() {
	Text := ""
	for Call in Child.calls
		Text .= (A_Index > 1 ? " | " : "") . Call
	return Text
}





; ========================
; ========================
; ======= 2/ Cases =======
; ========================
; ========================

Case_PersonalOpens() {
	Expect(true, OpenPersonalShortcuts(), "a created file opens")
	Expect('ensure C:\Users\Someone\personal_shortcuts.ahk 0 | run <notepad.exe> "C:\Users\Someone\personal_shortcuts.ahk"',
		Calls(), "the file is made without a reload, then opened in Notepad by its quoted path")
}

Case_PersonalLaunchFails() {
	Child.answers["run"] := NoNotepad
	Expect(false, OpenPersonalShortcuts(), "a launch that fails opens nothing")
	Expect('ensure C:\Users\Someone\personal_shortcuts.ahk 0 | run <notepad.exe> "C:\Users\Someone\personal_shortcuts.ahk"'
		. " | error Menu Could not open personal shortcuts at 'C:\Users\Someone\personal_shortcuts.ahk': no Notepad here.",
		Calls(), "and the log says which file and why")
}

Case_PersonalNotCreated() {
	Child.answers["ensure"] := false
	Expect(false, OpenPersonalShortcuts(), "a file that cannot be made is not opened")
	Expect("ensure C:\Users\Someone\personal_shortcuts.ahk 0 | persistence the personal shortcuts bootstrap", Calls(),
		"the user is told the file could not be written")
}

Case_LogRows() {
	Child.answers["folder"] := "folder answer", Child.answers["today"] := "today answer"
	Child.answers["errors"] := "errors answer"
	Expect("folder answer", OpenLogsFolder(), "the folder row answers what its opener did")
	Expect("today answer", OpenTodayLog(), "the today row answers what its opener did")
	Expect("errors answer", OpenErrorLog(), "the errors row answers what its opener did")
	Expect("folder | today | errors", Calls(), "each row reaches its own opener")
}

Case_PickerOpensOnTheList() {
	Rows := _HS_DisabledAppRows()
	Rows[1]["action"].Call()
	Expect("picker", Calls(), "the row opens the shared picker")
	Expect("hotstrings:disabled_apps", PickerOptions["owner"], "the picker belongs to this list")
	Expect("menu.hotstrings.disabled_apps", PickerOptions["title"], "it carries the row's title")
	Initial := PickerOptions["initial"]
	Expect("game.exe chat.exe", Initial[1] . " " . Initial[2], "it starts on the listed applications")
	Child.calls := []
	Expect(true, PickerOptions["on_save"].Call([" Game.EXE ", ""]), "a save is written")
	Expect("write hotstrings.disabled_apps 1 | info Menu hotstrings.disabled_apps updated (1 applications). | game-chat | rebuild",
		Calls(), "the saved list reaches the settings, the watcher and the tray")
}

Case_PersonalOnlyPicker() {
	Rows := _HS_PersonalOnlyAppRows()
	Rows[1]["action"].Call()
	Expect("hotstrings:personal_only_apps", PickerOptions["owner"], "the second row opens its own list")
	Expect(0, PickerOptions["initial"].Length, "an empty list starts empty")
	Child.calls := []
	Child.answers["write"] := false
	Expect(false, PickerOptions["on_save"].Call(["a.exe"]), "a refused write is no save")
	Expect("write hotstrings.personal_only_apps 1", Calls(), "and nothing is published after it")
}

Case_EntryTurnedOff() {
	Settings := Map("disabled_set", Map(), "disabled", [])
	Rows := _HS_DisabledEntryRows(Settings, Map("key", "french/accents/cote", "trigger", "cote"))
	Expect(true, Rows[1]["action"].Call(), "the row's click is saved")
	Expect("write hotstrings.disabled_entries 1 | publish french/accents/cote off | info Menu hotstrings.disabled_entries updated."
		. " | hotstrings", Calls(), "the entry is written, published, logged, and the hotstrings registered again")
	Child.calls := [], Child.answers["hotstrings"] := "registered"
	Expect(false, Rows[1]["action"].Call(), "only a registration that answers true is a save")
}

Case_NotALanguageSetting() {
	try {
		_HS_LanguageWrite("hotstrings.enabled", true)
		Refused := ""
	} catch ValueError as Err
		Refused := Err.Message
	Expect("Not a hotstring language setting: hotstrings.enabled", Refused, "another setting is refused by name")
	Expect("", Calls(), "and nothing is written")
}

Case_NotAList() {
	try {
		_HS_AppListWrite(ConfigLeaf.DISABLED_APPS, Map("a.exe", true))
		Refused := ""
	} catch TypeError as Err
		Refused := Err.Message
	Expect("The applications of a hotstring list must be a list.", Refused, "a map of names is refused, not saved as an empty list")
	Expect("", Calls(), "and nothing is written")
}

NoNotepad(*) {
	throw Error("no Notepad here")
}





; ======================
; ======================
; ======= 3/ Run =======
; ======================
; ======================

Child_Main() {
	Report := ""
	for Body in [Case_PersonalOpens, Case_PersonalLaunchFails, Case_PersonalNotCreated, Case_LogRows,
		Case_PickerOpensOnTheList, Case_PersonalOnlyPicker, Case_NotAList, Case_EntryTurnedOff,
		Case_NotALanguageSetting] {
		Child.calls := [], Child.answers := Map()
		try {
			Body.Call()
			Report .= "pass " . Body.Name . "`n"
		} catch Any as Failure
			Report .= "FAIL " . Body.Name . ": " . (Failure is Error ? Failure.Message . " [" . Failure.Line . "]" : "") . "`n"
	}
	FileAppend(Report . "end`n", A_Args[1], "UTF-8-RAW")
}

; A child that a change makes endless must not hold the suite
SetTimer(() => ExitApp(3), -EnvGet("ERGOPTI_TEST_SETTLE_MS"))
Child_Main()
ExitApp(0)
