; tests/unit/apps/test_cloner_core_answers.ahk

; ==============================================================================
; MODULE: App Cloner Core Answers (Windows)
; DESCRIPTION:
; What apps/cloner_core.ahk says when a catalogue or a link cannot be used, when
; it asks for a junction, and what the written shortcut shows. Each rule is met
; by a small in-memory catalogue.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

_CLA_Message(Body) {
	try Body.Call()
	catch as Err
		return Err.Message
	return "no error"
}

_CLA_Dir() {
	static Serial := 0
	Dir := TestLongTemp() . "\cla_" . A_TickCount . "_" . (++Serial)
	DirCreate(Dir)
	return Dir
}

; The folders of a family whose program is not known: none may be looked up.
class _CLA_NoLookup extends Map {
	Get(Name, Default?) {
		throw Error("looked up <" . Name . ">")
	}
}

_CLA_Catalogue(Arguments, UserFolders := 0) {
	Family := Map("executables", ["web"], "web_app", "--app={url}", "arguments", Arguments)
	if IsObject(UserFolders)
		Family["user_folders"] := UserFolders
	return Map("detection_order", ["web"], "profile_folder", "clones", "window_class_prefix", "pre-",
		"families", Map("web", Family))
}

TestClonerAnswers_Catalogue() {
	Dir := _CLA_Dir()
	try {
		DirCreate(Dir . "\apps\data\app_cloner")
		File := Dir . "\apps\data\app_cloner\families.json"
		Body := '"detection_order":[],"families":{},"window_class_prefix":"p"'
		FileAppend("{" . Body . ',"profile_folder":"clonés ★"}', File, "UTF-8-RAW")
		AssertEqual("clonés ★", AppCloner_LoadFamilies(Dir)["profile_folder"], "the catalogue is read as UTF-8")
		FileDelete(File)
		FileAppend("{" . Body . "}", File, "UTF-8-RAW")
		AssertEqual("The shared App Cloner families lack profile_folder.",
			_CLA_Message(() => AppCloner_LoadFamilies(Dir)))
	} finally DirDelete(Dir, true)
}
Test("app cloner answers: the catalogue's text and its missing section (bundled-apps)", TestClonerAnswers_Catalogue)

TestClonerAnswers_Arguments() {
	Unfilled := _CLA_Catalogue([Map("value", "--class={window_class}")])
	AssertEqual("No value for {window_class}.",
		_CLA_Message(() => AppCloner_Arguments(Unfilled, "web", Map("profile", "p"))))
	Unknown := _CLA_Catalogue([Map("value", "--ext={home}/e", "user_folder", "extensions")], _CLA_NoLookup())
	Values := Map("home", "C:\h")
	AssertEqual("--ext=C:\h\e", AppCloner_Arguments(Unknown, "web", Values)[1],
		"a program that is not named has no folders of its own")
	AssertEqual(0, AppCloner_UserFolders(Unknown, "web", ""))
	AssertEqual("looked up <web>", _CLA_Message(() => AppCloner_Arguments(Unknown, "web", Values, "C:\WEB.exe")),
		"a named one is looked up")
}
Test("app cloner answers: an argument that cannot be filled is named (bundled-apps)", TestClonerAnswers_Arguments)

; Only a web address goes to the window option of a browser.
TestClonerAnswers_OpenItem(Item, Expected) {
	Plan := AppCloner_Plan(Map("program", "C:\p\web.exe", "name", "My App", "catalogue", _CLA_Catalogue([]),
		"data_home", "C:\d", "roaming", "C:\r", "home", "C:\h", "programs", "C:\s",
		"taken", (Id, Shortcut) => false, "open_item", Item))
	AssertEqual(Expected, Plan["arguments"])
}
for _CLA_Item in [
	["https://a.example/x", "--app=https://a.example/x"],
	["C:\docs", "C:\docs"],
	["C:\see http://a.example", '"C:\see http://a.example"'],
	["httpx://a.example", "httpx://a.example"]
]
	Test("app cloner answers: opening « " . _CLA_Item[1] . " » in a clone (bundled-apps)",
		TestClonerAnswers_OpenItem.Bind(_CLA_Item*))

; Writes a clone whose junctions are recorded; Answer is what mklink reports.
_CLA_Write(Dir, Links, Answer) {
	Asked := []
	Target := A_WinDir . "\System32\notepad.exe"
	Seams := _TXM_Seams()
	try {
		Seams.Stub(BundledAppsNative_Junction, (Link, Place) => (Asked.Push(Link . "|" . Place), Answer))
		AppCloner_Write(Map("folders", [], "shortcut", Dir . "\Clone.lnk", "target", Target,
			"arguments", "", "icon", Target . ",3", "links", Links))
	} finally Seams.Restore()
	return Asked
}

TestClonerAnswers_Links() {
	Dir := _CLA_Dir()
	try {
		DirCreate(Dir . "\settings")
		DirCreate(Dir . "\kept")
		Link(Name, Place) => Map("link", Dir . "\" . Name, "target", Dir . "\" . Place)
		Asked := _CLA_Write(Dir, [Link("new", "settings"), Link("kept", "settings"), Link("other", "absent")], true)
		AssertEqual(1, Asked.Length, "an existing folder is never replaced, a missing target never linked")
		AssertEqual(Dir . "\new|" . Dir . "\settings", Asked[1])
		FileGetShortcut(Dir . "\Clone.lnk", , , , , &IconFile, &IconNumber)
		AssertEqual(StrLower(A_WinDir . "\System32\notepad.exe"), StrLower(IconFile))
		AssertEqual(4, Integer(IconNumber), "the shortcut shows the chosen icon")
		FileDelete(Dir . "\Clone.lnk")
		AssertEqual("Cannot link " . Dir . "\new.",
			_CLA_Message(() => _CLA_Write(Dir, [Link("new", "settings")], false)))
		AssertEqual("", FileExist(Dir . "\Clone.lnk"), "no shortcut to a clone without its settings")
	} finally DirDelete(Dir, true)
}
Test("app cloner answers: only what is missing is linked, and a refusal is named (bundled-apps)",
	TestClonerAnswers_Links)
