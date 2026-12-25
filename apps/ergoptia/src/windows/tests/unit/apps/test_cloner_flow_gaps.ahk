; tests/unit/apps/test_cloner_flow_gaps.ahk

; ==============================================================================
; MODULE: App Cloner Dialog Flow and Entry (Windows)
; DESCRIPTION:
; What the App Cloner dialogs of apps/bundled_apps.ahk ask, refuse and report
; for each answer, with scripted ports, and how the bundled apps' command line
; and strings (apps/strings.ahk) are read.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk

_CFG_Strings() {
	global _SharedDir
	if !BundledAppStrings.loaded
		BundledAppStrings_Load(_SharedDir . "\core\i18n\data\locales", "en")
}

; Runs the clone flow with these answers. Options override the ports.
_CFG_Run(Entries, Choices, Options := 0) {
	global _SharedDir
	_CFG_Strings()
	Seen := { messages: [], entries: [], choices: [], written: [], exists: [] }
	Entry(Title, Prompt, Initial := "", Hidden := false) {
		Seen.entries.Push(Prompt . "|" . Initial)
		return Entries.RemoveAt(1)
	}
	Choice(Title, Text, Ok, Cancel) {
		Seen.choices.Push(Text)
		return Choices.RemoveAt(1)
	}
	Ports := Map("catalogue", AppCloner_LoadFamilies(_SharedDir), "entry", Entry, "choice", Choice,
		"message", (Kind, Title, Text) => Seen.messages.Push(Kind . ":" . Text),
		"pick_source", (Title) => "C:\Mozilla\firefox.exe",
		"read_shortcut", (Path) => Map("target", "", "arguments", "", "icon", ""),
		"pick_icon", (Title) => "",
		"exists", (Path) => (Seen.exists.Push(Path), false),
		"write", (Plan) => Seen.written.Push(Plan),
		"data_home", "C:\L", "roaming", "C:\R", "home", "C:\H", "programs", "C:\P", "has_marker", 0)
	if IsObject(Options)
		for Key, Value in Options
			Ports[Key] := Value
	Seen.outcome := AppCloner_Run(Ports)
	Seen.ports := Ports
	return Seen
}

TestClonerFlow_Source() {
	Seen := _CFG_Run([], [], Map("pick_source", (Title) => ""))
	AssertTrue(Seen.outcome == "cancelled" && Seen.entries.Length == 0 && Seen.messages.Length == 0)
	for Source in ["C:\a\notes.txt", "C:\a\tool.exe.bak"] {
		Name := Source
		Seen := _CFG_Run([], [], Map("pick_source", (Title) => Name))
		AssertEqual("failed", Seen.outcome, Name)
		AssertEqual("error:" . AppText("apps.cloner.err_source_unreadable"), Seen.messages[1])
	}
	Seen := _CFG_Run([], [], Map("pick_source", (Title) => "C:\a\link.lnk"))
	AssertEqual("failed", Seen.outcome, "a shortcut with no target")
}
Test("app cloner flow: no source or an unreadable one stops there (bundled-apps)", TestClonerFlow_Source)

TestClonerFlow_Shortcut() {
	Link := Map("target", "C:\Mozilla\firefox.exe", "arguments", "-private", "icon", "C:\f.ico,0")
	Seen := _CFG_Run(["Mine", ""], [true, true], Map("pick_source", (Title) => "C:\s\Fox.LNK",
		"read_shortcut", (Path) => Link))
	AssertEqual("created", Seen.outcome)
	AssertContains(Seen.entries[1], AppText("apps.cloner.default_clone_name", "Fox"))
	Plan := Seen.written[1]
	AssertEqual("C:\f.ico,0", Plan["icon"], "the shortcut's icon is kept")
	AssertContains(Plan["arguments"], "-private --no-remote", "the shortcut's arguments come first")
	Plain := _CFG_Run(["Mine", ""], [true, true])
	AssertEqual("C:\Mozilla\firefox.exe,0", Plain.written[1]["icon"])
	AssertEqual("--no-remote", SubStr(Plain.written[1]["arguments"], 1, 11), "an executable has no own arguments")
}
Test("app cloner flow: a shortcut source keeps its arguments and icon (bundled-apps)", TestClonerFlow_Shortcut)

TestClonerFlow_Answers() {
	AssertEqual("cancelled", _CFG_Run([false], []).outcome, "the name dialog cancelled")
	Seen := _CFG_Run(["   ", "  Mine  ", false], [])
	AssertEqual("cancelled", Seen.outcome, "the item dialog cancelled")
	AssertEqual("warning:" . AppText("apps.cloner.err_open_empty"), Seen.messages[1])
	AssertEqual(3, Seen.entries.Length)
	Seen := _CFG_Run(["Mine", "localhost:3000", "  https://a.example  "], [true, true])
	AssertEqual("warning:" . AppText("apps.cloner.err_url_format", ""), Seen.messages[1])
	AssertContains(Seen.written[1]["arguments"], " https://a.example")
	Seen := _CFG_Run(["Mine", "~\docs"], [true, true], Map("exists", (Path) => Path == "C:\H\docs"))
	AssertEqual("C:\H\docs", SubStr(Seen.written[1]["arguments"], -9), "~ is expanded in the clone")
}
Test("app cloner flow: empty names and bad items are asked again (bundled-apps)", TestClonerFlow_Answers)

TestClonerFlow_IconAndSummary() {
	Seen := _CFG_Run(["Mine", ""], [false, true], Map("pick_icon", (Title) => "C:\my.ico,0"))
	AssertEqual("C:\my.ico,0", Seen.written[1]["icon"])
	Seen := _CFG_Run(["Mine", ""], [false, true])
	AssertEqual("C:\Mozilla\firefox.exe,0", Seen.written[1]["icon"], "no custom icon picked")
	Summary := Seen.choices[2]
	Line(Key, Value) => AppText("common.label_value", AppText(Key), Value)
	AssertEqual(Line("apps.cloner.summary_source", "C:\Mozilla\firefox.exe") . "`n"
		. Line("apps.cloner.summary_name", "Mine") . "`n" . Line("apps.cloner.summary_url", "—") . "`n"
		. Line("apps.cloner.summary_icon", "C:\Mozilla\firefox.exe,0"), Summary)
	Seen := _CFG_Run(["Mine", "https://a.example"], [true, true], Map("pick_source", (Title) => "C:\a\tool.exe"))
	AssertContains(Seen.choices[2], Line("apps.cloner.summary_url", "https://a.example"))
	AssertContains(Seen.choices[2], "`n`n" . AppText("apps.cloner.msg_no_isolation"))
}
Test("app cloner flow: the summary states what will be written (bundled-apps)", TestClonerFlow_IconAndSummary)

TestClonerFlow_Outcomes() {
	Seen := _CFG_Run(["Mine", ""], [true, false])
	AssertTrue(Seen.outcome == "cancelled" && Seen.written.Length == 0, "nothing is written when refused")
	Fail(Plan) {
		throw Error("disk full, by the test")
	}
	Seen := _CFG_Run(["Mine", ""], [true, true], Map("write", Fail))
	AssertEqual("failed", Seen.outcome)
	AssertEqual("error:disk full, by the test", Seen.messages[1])
	AssertFalse(Seen.ports.Has("last_plan"))
	Seen := _CFG_Run(["Mine", ""], [true, true])
	AssertEqual("info:" . AppText("apps.cloner.msg_created", "Mine", Seen.written[1]["profile"]), Seen.messages[1])
	AssertTrue(Seen.ports["last_plan"] == Seen.written[1])
}
Test("app cloner flow: refusal, failure and success are each reported (bundled-apps)", TestClonerFlow_Outcomes)

TestClonerFlow_TakenOnDisk() {
	Profile := "C:\L\" . AppDirsFolderName() . "\app_cloner\mine"
	Seen := _CFG_Run(["Mine", ""], [true, true], Map("exists", (Path) => Path == Profile))
	AssertEqual("mine-2", Seen.written[1]["id"], "an existing profile folder takes the name")
	Shortcut := "C:\P\" . AppDirsFolderName() . "\Mine.lnk"
	Seen := _CFG_Run(["Mine", ""], [true, true], Map("exists", (Path) => Path == Shortcut))
	AssertEqual("mine-2", Seen.written[1]["id"], "an existing Start menu entry takes it too")
}
Test("app cloner flow: an existing profile or entry is never reused (bundled-apps)", TestClonerFlow_TakenOnDisk)

TestClonerFlow_NativePorts() {
	Ports := AppCloner_NativePorts()
	AssertTrue(Ports["exists"].Call(A_AhkPath))
	AssertFalse(Ports["exists"].Call(TestLongTemp() . "\cfg_absent_" . A_TickCount))
	SplitPath(A_AhkPath, &Name)
	AssertTrue(Ports["has_marker"].Call("C:\x.exe", "y") == false)
	AssertTrue(Ports["has_marker"].Call(A_AhkPath, Name), "a marker is looked for beside the program")
	AssertTrue(Ports["write"] == AppCloner_Write && Ports["read_shortcut"] == BundledAppsNative_ReadShortcut)
	AssertTrue(Ports["entry"] == BundledAppUi_Entry && Ports["choice"] == BundledAppUi_Choice)
	AssertTrue(Ports["message"] == BundledAppUi_Message && Ports["reveal"] == BundledAppsNative_Reveal)
	AssertEqual(EnvGet("LOCALAPPDATA"), Ports["data_home"])
	AssertEqual(A_AppData, Ports["roaming"])
	AssertEqual(EnvGet("USERPROFILE"), Ports["home"])
	AssertEqual(A_Programs, Ports["programs"])
}
Test("app cloner flow: the real ports look at the real filesystem (bundled-apps)", TestClonerFlow_NativePorts)

; Answers a two-button question by pressing its button number Button.
_CFG_Press(Caption, Button, Tries := [0]) {
	Window := WinExist(Caption . " ahk_pid " . DllCall("GetCurrentProcessId", "UInt"))
	if Window {
		PostMessage(0xF5, 0, 0, "Button" . Button, "ahk_id " . Window)
		return
	}
	if ++Tries[1] < 200
		SetTimer(() => _CFG_Press(Caption, Button, Tries), -20)
}

TestClonerFlow_Choice() {
	for Button in [1, 2] {
		Number := Button
		SetTimer(() => _CFG_Press(WindowTitle("Cfg question"), Number), -300)
		Answer := BundledAppUi_Choice("Cfg question", "Text", "Yes", "No")
		AssertEqual(Number == 1 ? 1 : 0, Answer, "button " . Number)
	}
}
Test("app cloner flow: only the first button of a question answers yes (bundled-apps)", TestClonerFlow_Choice)

TestClonerFlow_Invocation() {
	Saved := A_Args.Clone()
	Set(Values*) {
		A_Args.Length := 0
		A_Args.Push(Values*)
	}
	try {
		Set()
		AssertFalse(BundledApp_IsInvocation())
		Set("/x", "--bundled-app", "encryptor")
		AssertTrue(BundledApp_IsInvocation())
		Set("--", "--bundled-app")
		AssertFalse(BundledApp_IsInvocation(), "a file named like the switch is a file")
	} finally Set(Saved*)
}
Test("app cloner flow: a bundled app is recognised from the command line (bundled-apps)", TestClonerFlow_Invocation)

TestClonerFlow_Arguments() {
	Options := BundledApp_ParseArguments(["/force", "--bundled-app", "app-cloner", "a.txt", "--locales-dir", "C:\l",
		"b c.txt"])
	AssertEqual("app-cloner", Options["app"])
	AssertEqual("C:\l", Options["locales_dir"])
	AssertEqual("", Options["locale"])
	AssertTrue(Options["files"].Length == 2 && Options["files"][1] == "a.txt" && Options["files"][2] == "b c.txt",
		"the interpreter's own switches are not files")
	Said(Words) {
		try {
			BundledApp_ParseArguments(Words)
			return ""
		} catch as Err
			return Err.Message
	}
	Head := ["--bundled-app", "encryptor", "--locales-dir", "C:\l"]
	AssertContains(Said(["--locales-dir", "C:\l", "--bundled-app"]), "--bundled-app needs a value.")
	AssertContains(Said(["--bundled-app", "encryptor", "--locales-dir", ""]), "--locales-dir needs a value.")
	AssertContains(Said(["--locale"]), "--locale needs a value.")
	Head.Push("--nope")
	AssertContains(Said(Head), "Unknown option --nope.")
	AssertContains(Said(["--locales-dir", "C:\l"]), "Unknown bundled app ''.")
	AssertContains(Said(["--bundled-app", "encryptor"]), "--locales-dir is required.")
}
Test("app cloner flow: a bad command line is refused by name (bundled-apps)", TestClonerFlow_Arguments)

TestClonerFlow_Strings() {
	Saved := [BundledAppStrings.active, BundledAppStrings.english, BundledAppStrings.loaded]
	Dir := TestLongTemp() . "\cfg_locales_" . A_TickCount
	DirCreate(Dir)
	try {
		FileAppend('{"a":"A {1} {2}","b":"B","c":"C"}', Dir . "\en.json", "UTF-8-RAW")
		FileAppend('{"a":"Ä {2} {1}","b":""}', Dir . "\fr.json", "UTF-8-RAW")
		FileAppend('{"c":"bad"}', Dir . "\xyz.json", "UTF-8-RAW")
		BundledAppStrings.loaded := false
		AssertThrows(() => AppText("a"), "nothing is read before the load")
		BundledAppStrings_Load(Dir, "fr")
		AssertEqual("Ä 2 x", AppText("a", "x", 2))
		AssertEqual("B", AppText("b"), "an empty string reads English")
		AssertEqual("C", AppText("c"), "a missing key reads English")
		AssertThrows(() => AppText("d"), "a key English lacks")
		AssertThrows(() => BundledAppStrings_Load(Dir, "fr"), "loaded once")
		for Locale in ["", "de", "xyz", "en"] {
			BundledAppStrings.loaded := false
			BundledAppStrings_Load(Dir, Locale)
			AssertEqual("C", AppText("c"), "locale « " . Locale . " » reads English")
		}
	} finally {
		BundledAppStrings.active := Saved[1], BundledAppStrings.english := Saved[2]
		BundledAppStrings.loaded := Saved[3]
		DirDelete(Dir, true)
	}
}
Test("app cloner flow: the strings fall back to English (bundled-apps)", TestClonerFlow_Strings)
