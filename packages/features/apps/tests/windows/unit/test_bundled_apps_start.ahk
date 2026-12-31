; tests/unit/apps/test_bundled_apps_start.ahk

; ==============================================================================
; MODULE: Bundled App Starts and Choices (Windows)
; DESCRIPTION:
; What apps/bundled_apps.ahk hands to the system and to its flows: the file
; pickers, the answers of the text box, a source shortcut's own values, and
; which flow a command line starts before the process ends.
; ==============================================================================

#Requires AutoHotkey v2.0

_BAS_Strings() {
	global _SharedDir
	if !BundledAppStrings.loaded
		BundledAppStrings_Load(_SharedDir . "\core\i18n\data\locales", "en")
}





; ==========================
; ==========================
; ======= 1/ Choices =======
; ==========================
; ==========================

_BAS_EntryAnswers() {
	Asked := []
	Reply(Result, Value, Prompt, Title, Options, Initial) {
		Asked.Push([Prompt, Title, Initial])
		return { Result: Result, Value: Value }
	}
	try {
		for Row in [["OK", "typed", "typed"], ["OK", "", ""], ["Cancel", "typed", false], ["Timeout", "typed", false]] {
			TestInputBoxResponder(Reply.Bind(Row[1], Row[2]))
			AssertEqual(Row[3], BundledAppUi_Entry("Title", "Prompt"), Row[1])
		}
	} finally TestInputBoxResponder("")
	AssertEqual("Prompt", Asked[1][1])
	AssertEqual(WindowTitle("Title"), Asked[1][2])
	AssertEqual("", Asked[1][3], "a box starts empty unless told otherwise")
}
Test("bundled app choices: a text box left without OK is a cancel (bundled-apps)", _BAS_EntryAnswers)

_BAS_Pickers() {
	_BAS_Strings()
	Asked := [], Processed := [], Ports := Map("marker", "own")
	Seams := _TXM_Seams()
	try {
		Seams.Stub(Ui_FileSelect, (Words*) => (Asked.Push(Words), "C:\picked.pdf"))
		Seams.Stub(Encryptor_ProcessFile, (Path, Given) => (Processed.Push([Path, Given]), "done"))
		Native := AppCloner_NativePorts()
		AssertEqual("C:\picked.pdf", Native["pick_source"].Call("Source title"))
		AssertEqual("C:\picked.pdf", Native["pick_icon"].Call("Icon title"))
		_Encryptor_Browse(Ports)
	} finally Seams.Restore()
	Expected := [
		[1, A_StartMenuCommon . "\Programs", "Source title", "(*.exe; *.lnk)"],
		[1, "", "Icon title", "(*.ico; *.exe; *.dll)"],
		[1, "", AppText("apps.encryptor.lbl_file")]
	]
	AssertEqual(3, Asked.Length)
	for Number, Words in Expected {
		AssertEqual(Words.Length, Asked[Number].Length)
		for Index, Word in Words
			AssertEqual(Word, Asked[Number][Index], "picker " . Number . ", argument " . Index)
	}
	AssertEqual(1, Processed.Length, "a browsed file is converted")
	AssertEqual("C:\picked.pdf", Processed[1][1])
	AssertEqual(Ports, Processed[1][2])
}
Test("bundled app choices: each picker opens on existing files of its kind (bundled-apps)", _BAS_Pickers)

; Every password box is empty and hidden, whatever the last answer was.
_BAS_PasswordBoxes() {
	_BAS_Strings()
	global _SharedDir
	Boxes := [], Answers := ["first", "second", "pw", false]
	Entry(Title, Prompt, Initial, Hidden) {
		Boxes.Push(Initial . "|" . Hidden)
		return Answers.RemoveAt(1)
	}
	Ports := Map("format", Encryptor_LoadFormat(_SharedDir), "entry", Entry, "message", (*) => 0,
		"choice", (*) => false)
	Dir := A_Temp . "\ergopti_bas_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Dir)
	try {
		FileAppend("data", Dir . "\doc")
		AssertEqual("cancel", SubStr(Encryptor_ProcessFile(Dir . "\doc", Ports), 1, 6))
		AssertEqual("", FileExist(Dir . "\doc.enc"))
	} finally DirDelete(Dir, true)
	AssertEqual(4, Boxes.Length)
	for Box in Boxes
		AssertEqual("|1", Box)
}
Test("bundled app choices: a password is never shown nor offered again (bundled-apps)", _BAS_PasswordBoxes)

; A clone of a shortcut that has no arguments and no icon of its own.
_BAS_PlainShortcut() {
	global _SharedDir
	_BAS_Strings()
	Written := [], Boxes := [], Answers := ["Mine", ""]
	Entry(Title, Prompt, Initial := "", Hidden := false) {
		Boxes.Push(Initial)
		return Answers.RemoveAt(1)
	}
	Ports := Map("catalogue", AppCloner_LoadFamilies(_SharedDir), "entry", Entry, "choice", (*) => true,
		"message", (*) => 0, "pick_source", (Title) => "C:\s\Tool.lnk",
		"read_shortcut", (Path) => Map("target", "C:\t\tool.exe", "arguments", "", "icon", ""),
		"pick_icon", (*) => "", "exists", (*) => false, "write", (Plan) => Written.Push(Plan),
		"data_home", "C:\L", "roaming", "C:\R", "home", "C:\H", "programs", "C:\P", "has_marker", 0)
	AssertEqual("created", AppCloner_Run(Ports))
	AssertEqual("", Written[1]["arguments"], "no empty argument is passed to the program")
	AssertEqual("C:\t\tool.exe,0", Written[1]["icon"])
	AssertEqual("", Boxes[2], "nothing to open is proposed")
}
Test("bundled app choices: a plain shortcut's clone starts the program alone (bundled-apps)", _BAS_PlainShortcut)





; =========================
; =========================
; ======= 2/ Starts =======
; =========================
; =========================

; Runs the entry with these words. Story holds what started, then the exit.
_BAS_Start(Words) {
	global A_Args, _SharedDir
	Saved := A_Args
	Story := { steps: "", ports: 0 }
	Step(Name, Ports) {
		Story.steps .= Name . " "
		Story.ports := Ports
	}
	Leave(Code) {
		Story.steps .= "exit " . Code
		throw Error("the process ends here")
	}
	Seams := _TXM_Seams()
	try {
		A_Args := Words
		Seams.Stub(BundledAppStrings_Load, (*) => true)
		Seams.Stub(AppCloner_Run, (Ports) => Step("cloner", Ports))
		Seams.Stub(Encryptor_ProcessFiles, (Files, Ports) => Step("files", Ports))
		Seams.Stub(Encryptor_ShowDropWindow, (Ports) => Step("window", Ports))
		Seams.Stub(ExitApp, Leave)
		try BundledApp_Main(_SharedDir)
		catch as Err
			AssertEqual("the process ends here", Err.Message)
	} finally {
		Seams.Restore()
		A_Args := Saved
	}
	return Story
}

_BAS_Starts() {
	Cloner := _BAS_Start(["--bundled-app", "app-cloner", "--locales-dir", "C:\l"])
	AssertEqual("cloner exit 0", Cloner.steps, "the driver never boots after an app")
	AssertTrue(Cloner.ports["catalogue"]["families"].Has("firefox"), "with the shared families")
	AssertEqual(AppCloner_Write, Cloner.ports["write"], "and the real filesystem")
	Window := _BAS_Start(["--bundled-app", "encryptor", "--locales-dir", "C:\l"])
	AssertEqual("window exit 0", Window.steps)
	AssertEqual("ErgoptiEnc", Window.ports["format"]["magic"], "with the shared container format")
	AssertEqual(BundledAppUi_Entry, Window.ports["entry"])
	AssertEqual("files exit 0", _BAS_Start(["--bundled-app", "encryptor", "--locales-dir", "C:\l", "C:\a"]).steps)
}
Test("bundled app start: one flow runs, then the process ends (bundled-apps)", _BAS_Starts)

_BAS_Refusals() {
	Said(Words) {
		try BundledApp_ParseArguments(Words)
		catch as Err
			return Err.Message
		return "accepted"
	}
	Base := ["--bundled-app", "encryptor", "--locales-dir", "C:\l"]
	With(Extra*) {
		Words := Base.Clone()
		Words.Push(Extra*)
		return Words
	}
	AssertEqual("--locale needs a value.", Said(With("--locale")))
	AssertEqual("--locale needs a value.", Said(With("--locale", "")))
	AssertEqual("Unknown option --nope.", Said(With("--nope")))
	AssertEqual("Unknown bundled app 'x'.", Said(["--bundled-app", "x", "--locales-dir", "C:\l"]))
	AssertEqual("--locales-dir is required.", Said(["--bundled-app", "encryptor"]))
	for Row in [[["--"], ""], [["-a"], "-a"], [["a--b", "/x", "c"], "a--b|c"], [["a", "--", "/x", "--nope"], "a|/x|--nope"]] {
		Files := ""
		for File in BundledApp_ParseArguments(With(Row[1]*))["files"]
			Files .= (Files == "" ? "" : "|") . File
		AssertEqual(Row[2], Files, "files, case " . A_Index)
	}
}
Test("bundled app start: a command line is read word by word (bundled-apps)", _BAS_Refusals)
