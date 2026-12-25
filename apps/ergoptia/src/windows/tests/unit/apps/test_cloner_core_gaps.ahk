; tests/unit/apps/test_cloner_core_gaps.ahk

; ==============================================================================
; MODULE: App Cloner Core Boundaries (Windows)
; DESCRIPTION:
; How apps/cloner_core.ahk recognises a program, fills a family's arguments,
; names a clone, plans it and writes it to disk. The families are a small
; in-memory catalogue, so each rule is met by one of them.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\support\long_temp.ahk

_CLG_Dir() {
	static Serial := 0
	Dir := TestLongTemp() . "\clg_" . A_TickCount . "_" . (++Serial)
	DirCreate(Dir)
	return Dir
}

_CLG_Catalogue() {
	Editor := Map("executables", ["ed", "ed two"], "share_user_settings", true,
		"arguments", [Map("value", "--data={profile}"),
			Map("value", "--ext={home}/x/y", "user_folder", "extensions")],
		"user_folders", Map("ed", Map("settings", "Ed", "extensions", ".ed")))
	Browser := Map("executables", ["web"], "web_app", "--app={url}", "arguments", [
		Map("value", "--skip", "platforms", ["linux", "macos"]),
		Map("value", "--keep={window_class}", "platforms", ["linux", "windows"]),
		Map("value", "--url=a/b"), Map("value", "{profile}/sub/dir")])
	Shell := Map("executables", ["sh"], "markers", ["res/app.asar", "res/app"],
		"arguments", [Map("value", "--u={profile}")])
	return Map("detection_order", ["editor", "browser", "shell"], "profile_folder", "clones",
		"window_class_prefix", "pre-",
		"families", Map("editor", Editor, "browser", Browser, "shell", Shell))
}

TestClonerGaps_Families() {
	Dir := _CLG_Dir()
	try {
		DirCreate(Dir . "\apps\data\app_cloner")
		File := Dir . "\apps\data\app_cloner\families.json"
		Keys := ["detection_order", "families", "profile_folder", "window_class_prefix"]
		Loop 4 {
			Missing := A_Index
			Body := ""
			for Index, Key in Keys
				if Index != Missing
					Body .= (Body == "" ? "" : ",") . '"' . Key . '":1'
			if FileExist(File)
				FileDelete(File)
			FileAppend("{" . Body . "}", File, "UTF-8-RAW")
			try {
				AppCloner_LoadFamilies(Dir)
				Said := ""
			} catch as Err
				Said := Err.Message
			AssertContains(Said, "lack " . Keys[Missing])
		}
	} finally DirDelete(Dir, true)
}
Test("app cloner: a catalogue lacking a section is refused (bundled-apps)", TestClonerGaps_Families)

TestClonerGaps_Family() {
	Catalogue := _CLG_Catalogue()
	AssertEqual("editor", AppCloner_Family(Catalogue, "C:\p\ED.EXE"))
	AssertEqual("editor", AppCloner_Family(Catalogue, "C:\p\Ed Two.exe"))
	AssertEqual("native", AppCloner_Family(Catalogue, "C:\p\ed.exe.bak"), "only a trailing .exe is dropped")
	AssertEqual("native", AppCloner_Family(Catalogue, "C:\p\eds.exe"))
	AssertEqual("native", AppCloner_Family(Catalogue, "C:\p\other.exe"), "no marker probe")
	Asked := []
	HasMarker(Program, Marker) {
		Asked.Push(Program . "|" . Marker)
		return Marker == "res\app"
	}
	AssertEqual("shell", AppCloner_Family(Catalogue, "C:\p\other.exe", HasMarker))
	AssertTrue(Asked.Length == 2 && Asked[1] == "C:\p\other.exe|res\app.asar", "markers in Windows form")
	AssertEqual("native", AppCloner_Family(Catalogue, "C:\p\other.exe", (*) => false))
	AssertEqual("browser", AppCloner_Family(Catalogue, "C:\p\web.exe", HasMarker), "a name wins over a marker")
}
Test("app cloner: a program's family comes from its name, then a marker (bundled-apps)", TestClonerGaps_Family)

TestClonerGaps_UserFoldersAndArguments() {
	Catalogue := _CLG_Catalogue()
	AssertEqual(0, AppCloner_UserFolders(Catalogue, "editor", ""))
	AssertEqual(0, AppCloner_UserFolders(Catalogue, "absent", "C:\ed.exe"))
	AssertEqual(0, AppCloner_UserFolders(Catalogue, "browser", "C:\ed.exe"))
	AssertEqual(0, AppCloner_UserFolders(Catalogue, "editor", "C:\ed two.exe"), "an unlisted executable")
	AssertEqual("Ed", AppCloner_UserFolders(Catalogue, "editor", "C:\ED.exe")["settings"])
	Values := Map("profile", "C:\pr", "window_class", "{profile}", "home", "C:\h")
	Join(Words) => BundledAppsNative_CommandLine(Words)
	AssertEqual("--data=C:\pr --extensions-dir=C:\h\.ed\extensions",
		Join(AppCloner_Arguments(Catalogue, "editor", Values, "C:\ed.exe")))
	AssertEqual("--data=C:\pr --ext=C:\h\x\y", Join(AppCloner_Arguments(Catalogue, "editor", Values, "C:\ed two.exe")),
		"without its own folders the catalogue's path is kept")
	AssertEqual("--data=C:\pr --ext=C:\h\x\y", Join(AppCloner_Arguments(Catalogue, "editor", Values)))
	Words := AppCloner_Arguments(Catalogue, "browser", Values)
	AssertEqual(3, Words.Length, "an argument of other systems is left out")
	AssertEqual("--keep={profile}", Words[1], "a value is never read as a placeholder")
	AssertEqual("--url=a/b", Words[2], "a slash outside a folder stays")
	AssertEqual("C:\pr\sub\dir", Words[3])
	AssertEqual(0, AppCloner_Arguments(Catalogue, "native", Values).Length)
	AssertThrows(() => AppCloner_Arguments(Catalogue, "browser", Map("profile", "p")), "a placeholder with no value")
}
Test("app cloner: a family's arguments are filled for Windows (bundled-apps)", TestClonerGaps_UserFoldersAndArguments)

TestClonerGaps_Names() {
	AssertEqual("my-app-2", AppCloner_Slug("  My App!! 2 "))
	AssertEqual("clone", AppCloner_Slug("!!!"))
	AssertEqual("clone", AppCloner_Slug(""))
	Long := ""
	Loop 60
		Long .= "a"
	AssertEqual(48, StrLen(AppCloner_Slug(Long)))
	AssertEqual(SubStr(Long, 1, 47), AppCloner_Slug(SubStr(Long, 1, 47)))
	for Char in ["\", "/", ":", "*", "?", '"', "<", ">", "|", Chr(1), Chr(31)]
		AssertEqual("a-b.lnk", AppCloner_ShortcutName("a" . Char . "b"), "character " . Ord(Char))
	AssertEqual("x y.lnk", AppCloner_ShortcutName(". x y ."))
	AssertEqual("Clone.lnk", AppCloner_ShortcutName(" . "))
}
Test("app cloner: a clone name makes a safe identifier and file name (bundled-apps)", TestClonerGaps_Names)

_CLG_Request(Program, Extra := 0) {
	Request := Map("program", Program, "name", "My App", "catalogue", _CLG_Catalogue(), "data_home", "C:\d",
		"roaming", "C:\r", "home", "C:\h", "programs", "C:\s", "taken", (Id, Shortcut) => false)
	if IsObject(Extra)
		for Key, Value in Extra
			Request[Key] := Value
	return Request
}

TestClonerGaps_Plan() {
	App := AppDirsFolderName()
	Profile := "C:\d\" . App . "\clones\my-app\profile"
	Plan := AppCloner_Plan(_CLG_Request("C:\p\web.exe", Map("arguments", ["--first", "two words"],
		"open_item", "HTTP://x.example/a", "icon", "C:\i.ico,2")))
	AssertEqual("my-app", Plan["id"])
	AssertEqual(Profile, Plan["profile"])
	AssertTrue(Plan["isolated"] && Plan["folders"].Length == 1 && Plan["folders"][1] == Profile)
	AssertEqual(0, Plan["links"].Length, "a browser shares nothing")
	AssertEqual('--first "two words" --keep=pre-my-app --url=a/b ' . Profile . "\sub\dir --app=HTTP://x.example/a",
		Plan["arguments"], "the source's own arguments come first, the item last")
	AssertEqual("C:\i.ico,2", Plan["icon"])
	AssertEqual("C:\p\web.exe", Plan["target"])
	AssertEqual("C:\s\" . App . "\My App.lnk", Plan["shortcut"])
	Folder := AppCloner_Plan(_CLG_Request("C:\p\web.exe", Map("open_item", "C:\doc")))
	AssertEqual("C:\doc", SubStr(Folder["arguments"], -6), "a path opens as it is")
	Editor := AppCloner_Plan(_CLG_Request("C:\p\ed.exe", Map("open_item", "https://x", "icon", "")))
	AssertTrue(InStr(Editor["arguments"], " https://x") && !InStr(Editor["arguments"], "--app="),
		"only a family with web windows wraps a URL")
	AssertEqual("C:\p\ed.exe,0", Editor["icon"])
	AssertEqual(1, Editor["links"].Length)
	AssertEqual(Editor["profile"] . "\User", Editor["links"][1]["link"])
	AssertEqual("C:\r\Ed\User", Editor["links"][1]["target"])
	Unlisted := AppCloner_Plan(_CLG_Request("C:\p\ed two.exe"))
	AssertEqual("C:\r\Code\User", Unlisted["links"][1]["target"], "an unlisted editor reads Code's settings")
	Native := AppCloner_Plan(_CLG_Request("C:\p\tool.exe"))
	AssertTrue(!Native["isolated"] && Native["folders"].Length == 0 && Native["links"].Length == 0)
	AssertEqual("", Native["arguments"])
}
Test("app cloner: the plan of each kind of program (bundled-apps)", TestClonerGaps_Plan)

TestClonerGaps_TakenNames() {
	Tried := []
	Taken(Id, Shortcut) {
		Tried.Push(Id . "|" . Shortcut)
		return Tried.Length < 3
	}
	Plan := AppCloner_Plan(_CLG_Request("C:\p\web.exe", Map("taken", Taken)))
	Folder := "C:\s\" . AppDirsFolderName() . "\"
	AssertEqual("my-app-3", Plan["id"])
	AssertEqual(Folder . "My App (3).lnk", Plan["shortcut"])
	AssertEqual("my-app|" . Folder . "My App.lnk", Tried[1])
	AssertEqual("my-app-2|" . Folder . "My App (2).lnk", Tried[2])
}
Test("app cloner: a taken name gets the next free number (bundled-apps)", TestClonerGaps_TakenNames)

TestClonerGaps_Write() {
	Dir := _CLG_Dir()
	try {
		DirCreate(Dir . "\settings")
		DirCreate(Dir . "\kept")
		Target := A_WinDir . "\System32\notepad.exe"
		Plan := Map("folders", [Dir . "\profile\a"], "shortcut", Dir . "\menu\sub\Clone.lnk", "target", Target,
			"arguments", "--x", "icon", Target . ",0",
			"links", [Map("link", Dir . "\profile\a\User", "target", Dir . "\absent"),
				Map("link", Dir . "\kept", "target", Dir . "\settings")])
		AssertTrue(AppCloner_Write(Plan))
		AssertTrue(DirExist(Dir . "\profile\a") != "", "the profile is created")
		AssertFalse(FileExist(Dir . "\profile\a\User") != "", "nothing to link to, no link")
		FileGetShortcut(Dir . "\menu\sub\Clone.lnk", &Written, &WorkingDirectory, &Arguments)
		AssertEqual(StrLower(Target), StrLower(Written))
		AssertEqual(StrLower(A_WinDir . "\System32"), StrLower(WorkingDirectory), "it starts in the program's folder")
		AssertEqual("--x", Arguments)
	} finally DirDelete(Dir, true)
}
Test("app cloner: writing makes the profile and the shortcut and keeps what exists (bundled-apps)",
	TestClonerGaps_Write)
