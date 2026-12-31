; tests/unit/apps/test_bundled_apps_answers.ahk

; ==============================================================================
; MODULE: Bundled App Answers (Windows)
; DESCRIPTION:
; What the dialogs of apps/bundled_apps.ahk do with each thing a person can
; answer: two passwords that differ, a result to show in its folder, an item to
; open written in each accepted way, and an icon that is finally not chosen.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/long_temp.ahk

TestBundledAnswers_Mismatch() {
	Dir := TestLongTemp() . "\baa_" . A_TickCount
	DirCreate(Dir)
	try {
		FileAppend("data", Dir . "\doc", "UTF-8-RAW")
		Seen := []
		AssertEqual("done", Encryptor_ProcessFile(Dir . "\doc", _ENG_Ports(["one", "two", "pw", "pw"], [true], Seen)))
		AssertEqual("warning:" . AppText("apps.encryptor.title_encrypt") . "|"
			. AppText("apps.encryptor.err_password_mismatch"), Seen[3], "two passwords that differ are a warning")
		AssertEqual("reveal:" . Dir . "\doc.enc", Seen[Seen.Length], "the new file is the one shown")
	} finally DirDelete(Dir, true)
}
Test("bundled app answers: a mismatch is asked again, and the result can be shown (bundled-apps)",
	TestBundledAnswers_Mismatch)

; @returns {String} « item > what it opens » or « item ! refusal | its value ».
_BAA_Item(Item, Known := "") {
	Asked := []
	Exists(Path) {
		Asked.Push(Path)
		return Path == Known
	}
	Invalid := _AppCloner_InvalidOpenItem(Item, Exists, "C:\H", &Resolved)
	Probed := Asked.Length ? " (" . Asked[1] . ")" : ""
	return (Invalid.Length ? "! " . Invalid[1] . "|" . Invalid[2] : "> " . Resolved) . Probed
}

TestBundledAnswers_Items() {
	Missing := "! apps.cloner.err_path_missing|"
	for Row in [
		["", "", "> "],
		["~", "C:\H", "> C:\H (C:\H)"],
		["~/a/b", "C:\H\a\b", "> C:\H\a\b (C:\H\a\b)"],
		["~\a", "", Missing . "~\a (C:\H\a)"],
		["C:\gone", "", Missing . "C:\gone (C:\gone)"],
		["C:/there", "C:/there", "> C:/there (C:/there)"],
		["\\server\share", "\\server\share", "> \\server\share (\\server\share)"],
		["https://a.example", "", "> https://a.example"],
		["msteams:/l/meeting", "", "> msteams:/l/meeting"],
		["msteams:/calendar", "", "> msteams:/calendar"],
		["msteams:/chat", "", "! apps.cloner.err_url_format|"],
		["~user", "", "! apps.cloner.err_url_format|"],
		["https:/x", "", "! apps.cloner.err_url_format|"]
	]
		AssertEqual(Row[3], _BAA_Item(Row[1], Row[2]), "« " . Row[1] . " »")
}
Test("bundled app answers: an item to open is a path that exists or an address (bundled-apps)",
	TestBundledAnswers_Items)

TestBundledAnswers_MissingPath() {
	Seen := _CFG_Run(["Mine", "C:\gone", "  C:\there  "], [true, true], Map("exists", (Path) => Path == "C:\there"))
	AssertEqual("warning:" . AppText("apps.cloner.err_path_missing", "C:\gone"), Seen.messages[1],
		"a path that is not there is named")
	AssertEqual(" C:\there", SubStr(Seen.written[1]["arguments"], -9), "spaces around an item are not part of it")
}
Test("bundled app answers: a missing path is named and asked again (bundled-apps)", TestBundledAnswers_MissingPath)

; A shortcut's own icon stays when the user opens the icon choice, then leaves it.
TestBundledAnswers_IconKept() {
	Link := Map("target", "C:\t\tool.exe", "arguments", "", "icon", "C:\own.ico,0")
	Options := Map("pick_source", (Title) => "C:\s\Tool.lnk", "read_shortcut", (Path) => Link)
	AssertEqual("C:\own.ico,0", _CFG_Run(["Mine", ""], [false, true], Options).written[1]["icon"])
}
Test("bundled app answers: leaving the icon choice keeps the shortcut's icon (bundled-apps)",
	TestBundledAnswers_IconKept)

; What the run knows of this computer reaches the plan.
TestBundledAnswers_Computer() {
	Editor := _CFG_Run(["Mine", ""], [true, true], Map("pick_source", (Title) => "C:\e\Code.exe"))
	AssertEqual("C:\R\Code\User", Editor.written[1]["links"][1]["target"],
		"an editor's clone reads the settings of this account")
	Renamed := _CFG_Run(["Mine", ""], [true, true], Map("pick_source", (Title) => "C:\e\renamed.exe",
		"has_marker", (Program, Marker) => Program == "C:\e\renamed.exe" && Marker == "resources\app.asar"))
	AssertEqual(true, Renamed.written[1]["isolated"], "a renamed program is known by the files beside it")
}
Test("bundled app answers: the account and the program's files shape the clone (bundled-apps)",
	TestBundledAnswers_Computer)
