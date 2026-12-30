; tests/unit/apps/test_bundled_apps_ports.ahk

; ==============================================================================
; MODULE: Bundled App Port Tests
; DESCRIPTION:
; What the dialogs of a bundled app ask of the system, what the drop window's
; button does, what a command line starts and how the clone, encryption and
; launch ports answer a refusal.
;
; FEATURES & RATIONALE:
; 1. Each native dialog or effect is replaced for one test and put back.
; 2. No bundled app may leave the process here: every run stops at a seam.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Harness =================
; ====================================
; ====================================

_BAP_With(Body) {
	Seams := _TXM_Seams()
	try Body.Call(Seams)
	finally Seams.Restore()
}

_BAP_Keep(Seen, Result, Args*) {
	Seen.Push(Args)
	return Result
}

_BAP_Stop(Name, *) {
	throw Error("stopped at " . Name)
}





; ====================================
; ====================================
; ======= 2/ Dialog ports ============
; ====================================
; ====================================

_BAP_Entry(Seams) {
	Seen := []
	TestInputBoxResponder(_BAP_Keep.Bind(Seen, { Result: "OK", Value: "typed" }))
	try {
		AssertEqual("typed", BundledAppUi_Entry("Title", "Prompt", "start", true))
		AssertEqual("typed", BundledAppUi_Entry("Title", "Prompt"))
	} finally TestInputBoxResponder("")
	AssertEqual("Password w480 h190", Seen[1][3], "a secret is masked in a box wide enough for its prompt")
	AssertEqual("w480 h190", Seen[2][3])
	AssertEqual("start", Seen[1][4])
}
Test("bundled app dialogs: the entry box is sized and masks a password", _BAP_With.Bind(_BAP_Entry))

_BAP_Message(Seams) {
	Seen := []
	TestMsgBoxResponder(_BAP_Keep.Bind(Seen, "OK"))
	try {
		for Kind in ["error", "warning", "info"]
			BundledAppUi_Message(Kind, "Title", "Text")
	} finally TestMsgBoxResponder("")
	for Index, Icon in ["Iconx", "Icon!", "Iconi"]
		AssertEqual(Icon, Seen[Index][3])
}
Test("bundled app dialogs: each kind of message has its icon", _BAP_With.Bind(_BAP_Message))

_BAP_IconFilter(Seams) {
	Seen := []
	Seams.Stub(Ui_FileSelect, _BAP_Keep.Bind(Seen, ""))
	AppCloner_NativePorts()["pick_icon"].Call("Pick")
	AssertEqual("(*.ico; *.exe; *.dll)", Seen[1][4], "the icon picker offers files that hold an icon")
}
Test("bundled app dialogs: the icon picker filters icon files", _BAP_With.Bind(_BAP_IconFilter))

_BAP_BrowseCancelled(Seams) {
	Processed := []
	Seams.Stub(Ui_FileSelect, (*) => "")
	Seams.Stub(Encryptor_ProcessFile, _BAP_Keep.Bind(Processed, "done"))
	_BAT_Strings()
	_Encryptor_Browse(Map())
	AssertEqual(0, Processed.Length, "a canceled choice converts nothing")
}
Test("bundled app dialogs: a canceled browse converts nothing", _BAP_With.Bind(_BAP_BrowseCancelled))

; Acts once the window has stayed up for several ticks, so the opener is already
; waiting for it to close.
_BAP_ClickBrowse(Title, Sightings) {
	Hwnd := WinExist(Title . " ahk_pid " . ProcessExist())
	if !Hwnd
		return
	Sightings.Push(Hwnd)
	if Sightings.Length != 10
		return
	SendMessage(0xF5, 0, 0, "Button1", "ahk_id " . Hwnd)
	Sleep(100) ; host-bound: the click handler runs as its own thread
	WinClose("ahk_id " . Hwnd)
}

_BAP_DropButton(Seams) {
	Browsed := []
	_BAT_Strings()
	Seams.Stub(_Encryptor_Browse, _BAP_Keep.Bind(Browsed, ""))
	Click := _BAP_ClickBrowse.Bind(WindowTitle(AppText("menu.apps.encrypt_desc")), [])
	PreviousCritical := Critical("Off")
	try {
		SetTimer(Click, 30)
		Encryptor_ShowDropWindow(Map("marker", true))
	} finally {
		SetTimer(Click, 0)
		Critical(PreviousCritical)
	}
	AssertEqual(1, Browsed.Length, "the Browse button opens the file choice")
	AssertTrue(Browsed[1][1]["marker"], "with the run's own ports")
}
Test("bundled app window: the Browse button chooses a file", _BAP_With.Bind(_BAP_DropButton))





; ====================================
; ====================================
; ======= 3/ Command line ============
; ====================================
; ====================================

_BAP_Run(Seams, Words) {
	global A_Args, _SharedDir
	Saved := A_Args
	Message := ""
	try {
		A_Args := Words
		BundledApp_Main(_SharedDir)
	} catch Error as Err {
		Message := Err.Message
	} finally A_Args := Saved
	return Message
}

_BAP_Main(Seams) {
	Loaded := [], Files := []
	Seams.Stub(BundledAppStrings_Load, _BAP_Keep.Bind(Loaded, true))
	Seams.Stub(Encryptor_ProcessFiles, (List, *) => (Files.Push(List), _BAP_Stop("files")))
	Seams.Stub(Encryptor_ShowDropWindow, _BAP_Stop.Bind("window"))
	Base := ["--bundled-app", "encryptor", "--locales-dir", "C:\S\locales", "--locale", "fr"]
	AssertEqual("stopped at window", _BAP_Run(Seams, Base), "no file named: the drop window")
	AssertEqual("C:\S\locales", Loaded[1][1])
	AssertEqual("fr", Loaded[1][2])
	Base.Push("C:\a.pdf")
	AssertEqual("stopped at files", _BAP_Run(Seams, Base), "a dropped file is converted at once")
	AssertEqual("C:\a.pdf", Files[1][1])
}
Test("bundled app start: the strings, then the dropped files or the window", _BAP_With.Bind(_BAP_Main))





; ====================================
; ====================================
; ======= 4/ Effect ports ============
; ====================================
; ====================================

_BAP_CloneLinks(Seams) {
	Made := []
	Seams.Stub(BundledAppsNative_Junction, _BAP_Keep.Bind(Made, true))
	Seams.Stub(BundledAppsNative_WriteShortcut, (*) => true)
	Dir := _BAT_WorkDir()
	try {
		DirCreate(Dir . "\shared")
		AppCloner_Write(Map("folders", [], "shortcut", Dir . "\menu\clone.lnk", "target", Dir . "\app.exe",
			"arguments", "", "icon", "", "links", [Map("link", Dir . "\linked", "target", Dir . "\shared")]))
	} finally DirDelete(Dir, true)
	AssertEqual(1, Made.Length, "a shared folder that exists is linked into the clone")
	AssertEqual(Dir . "\linked", Made[1][1])
	AssertEqual(Dir . "\shared", Made[1][2])
}
Test("app cloner: a shared folder is linked into the clone", _BAP_With.Bind(_BAP_CloneLinks))

_BAP_PublishDenied(*) {
	DllCall("SetLastError", "UInt", 5) ; ERROR_ACCESS_DENIED
	return false
}

_BAP_LegacyPublish(Seams) {
	Envelope := _BAT_Format()
	Vectors := _BAT_Vectors()
	Vector := Vectors["legacy_containers"][Vectors["padding_container"] + 1]
	Seams.Stub(BundledAppsNative_PublishNew, _BAP_PublishDenied)
	Dir := _BAT_WorkDir()
	try {
		_BAT_WriteBytes(Dir . "\old.enc", _BAT_Bytes(Vector["container_hex"]))
		Message := ""
		try Encryptor_ConvertFile(Envelope, "decrypt", Dir . "\old.enc", Dir . "\fresh", Vector["password"])
		catch Error as Err
			Message := Err.Message
		AssertContains(Message, "Cannot publish", "a denied publication is a failure, not a kept file")
		Count := 0
		loop files Dir . "\*", "F"
			Count += 1
		AssertEqual(1, Count, "no stage survives")
	} finally DirDelete(Dir, true)
}
Test("encryptor: a former container that cannot be published reports the failure",
	_BAP_With.Bind(_BAP_LegacyPublish))

_BAP_ArgumentType(Seams) {
	Message := ""
	try AL_QuoteArgument(5)
	catch TypeError as Err
		Message := Err.Message
	AssertContains(Message, "expects a string")
}
Test("launcher: an argument that is not text is refused in words", _BAP_With.Bind(_BAP_ArgumentType))

_BAP_SourceFilter(Seams) {
	Seen := []
	Seams.Stub(Ui_FileSelect, _BAP_Keep.Bind(Seen, "C:\tool.exe"))
	AssertEqual("C:\tool.exe", AppCloner_NativePorts()["pick_source"].Call("Pick"))
	AssertEqual(A_StartMenuCommon . "\Programs", Seen[1][2], "the choice starts among the installed programs")
	AssertEqual("Pick", Seen[1][3])
	AssertEqual("(*.exe; *.lnk)", Seen[1][4])
}
Test("bundled app dialogs: the program to clone is a program or its shortcut", _BAP_With.Bind(_BAP_SourceFilter))

_BAP_BrowseChosen(Seams) {
	Processed := [], Ports := Map()
	Seams.Stub(Ui_FileSelect, (*) => "C:\a.pdf")
	Seams.Stub(Encryptor_ProcessFile, _BAP_Keep.Bind(Processed, "converted"))
	_BAT_Strings()
	_Encryptor_Browse(Ports)
	AssertEqual(1, Processed.Length)
	AssertEqual("C:\a.pdf", Processed[1][1])
	AssertTrue(Processed[1][2] == Ports, "with the run's own ports")
}
Test("bundled app dialogs: a chosen file is converted", _BAP_With.Bind(_BAP_BrowseChosen))

; Runs Open while Act(Hwnd) plays the user on the window named Title, then closes it.
_BAP_WhileOpen(Title, Act, Open) {
	Sightings := []
	Visit() {
		Hwnd := WinExist(Title . " ahk_pid " . ProcessExist())
		if !Hwnd
			return
		Sightings.Push(Hwnd)
		; The opener is already waiting once the window has stayed up for several ticks.
		if Sightings.Length == 10
			Act(Hwnd)
		else if Sightings.Length == 30
			WinClose("ahk_id " . Hwnd)
	}
	PreviousCritical := Critical("Off")
	try {
		SetTimer(Visit, 30)
		Result := Open()
	} finally {
		SetTimer(Visit, 0)
		Critical(PreviousCritical)
	}
	return { result: Result, sightings: Sightings.Length }
}

_BAP_QuestionEscape(Seams) {
	; IDCANCEL is what a dialog sends for the Escape key.
	Told := _BAP_WhileOpen(WindowTitle("Bap question"), (Hwnd) => PostMessage(0x111, 2, 0, , "ahk_id " . Hwnd),
		() => BundledAppUi_Choice("Bap question", "Text", "Yes", "No"))
	AssertEqual(0, Told.result, "Escape never answers yes")
	AssertTrue(Told.sightings < 30, "and closes the question by itself")
}
Test("bundled app dialogs: Escape answers no to a question", _BAP_With.Bind(_BAP_QuestionEscape))

; Drops Path on a window as Explorer does: a DROPFILES block and its wide list.
_BAP_Drop(Hwnd, Path) {
	Block := DllCall("GlobalAlloc", "UInt", 0x42, "Ptr", 20 + 2 * (StrLen(Path) + 2), "Ptr")
	Memory := DllCall("GlobalLock", "Ptr", Block, "Ptr")
	NumPut("UInt", 20, Memory)
	NumPut("Int", 1, Memory, 16)
	StrPut(Path, Memory + 20, "UTF-16")
	DllCall("GlobalUnlock", "Ptr", Block)
	PostMessage(0x233, Block, 0, , "ahk_id " . Hwnd)
}

_BAP_Dropped(Seams) {
	Processed := [], Ports := Map()
	_BAT_Strings()
	Seams.Stub(Encryptor_ProcessFiles, _BAP_Keep.Bind(Processed, []))
	_BAP_WhileOpen(WindowTitle(AppText("menu.apps.encrypt_desc")), (Hwnd) => _BAP_Drop(Hwnd, A_AhkPath),
		() => (Encryptor_ShowDropWindow(Ports), 0))
	AssertEqual(1, Processed.Length, "one drop, one conversion")
	AssertEqual(1, Processed[1][1].Length)
	AssertEqual(A_AhkPath, Processed[1][1][1], "of the file dropped")
	AssertTrue(Processed[1][2] == Ports)
}
Test("bundled app window: a file dropped on it is converted", _BAP_With.Bind(_BAP_Dropped))

_BAP_Leaves(Seams) {
	Ran := []
	Seams.Stub(BundledAppStrings_Load, (*) => true)
	Seams.Stub(Encryptor_ProcessFiles, _BAP_Keep.Bind(Ran, []))
	Seams.Stub(Encryptor_ShowDropWindow, _BAP_Keep.Bind(Ran, 0))
	Seams.Stub(AppCloner_Run, _BAP_Keep.Bind(Ran, "created"))
	Seams.Stub(ExitApp, (Code) => _BAP_Stop("exit " . Code))
	Words(App, Files*) => ["--bundled-app", App, "--locales-dir", "C:\S\locales", Files*]
	; A compiled release calls this from the driver's own boot: returning would start a second driver.
	AssertEqual("stopped at exit 0", _BAP_Run(Seams, Words("encryptor", "C:\a.pdf")), "after the dropped files")
	AssertEqual("stopped at exit 0", _BAP_Run(Seams, Words("encryptor")), "after the drop window")
	AssertEqual("stopped at exit 0", _BAP_Run(Seams, Words("app-cloner")), "after the cloner")
	AssertEqual(3, Ran.Length)
	AssertTrue(Ran[3][1]["catalogue"].Count > 0, "the cloner knows the families of applications")
}
Test("bundled app start: each app leaves its process once done", _BAP_With.Bind(_BAP_Leaves))

_BAP_CloneNoLink(Seams) {
	Written := []
	Seams.Stub(BundledAppsNative_Junction, (*) => false)
	Seams.Stub(BundledAppsNative_WriteShortcut, _BAP_Keep.Bind(Written, true))
	Dir := _BAT_WorkDir()
	try {
		DirCreate(Dir . "\shared")
		Plan := Map("folders", [], "shortcut", Dir . "\menu\clone.lnk", "target", Dir . "\app.exe",
			"arguments", "", "icon", "", "links", [Map("link", Dir . "\linked", "target", Dir . "\shared")])
		AssertEqual("Cannot link " . Dir . "\linked.", _MWT_Thrown(() => AppCloner_Write(Plan)).Message)
	} finally DirDelete(Dir, true)
	AssertEqual(0, Written.Length, "a clone without its data gets no shortcut")
}
Test("app cloner: a shared folder that cannot be linked stops the clone", _BAP_With.Bind(_BAP_CloneNoLink))

_BAP_NoCrypto(Seams) {
	Envelope := _BAT_Format(), Dir := _BAT_WorkDir()
	Convert() => Encryptor_ConvertFile(Envelope, "encrypt", Dir . "\a", Dir . "\a.enc", "pw")
	try {
		FileAppend("text", Dir . "\a")
		Seams.Stub(CryptoAesCbc, (*) => "")
		AssertEqual("The Encryptor could not encrypt.", _MWT_Thrown(Convert).Message)
		Seams.Stub(CryptoPbkdf2Sha256, (*) => "")
		AssertEqual("The Encryptor key could not be derived.", _MWT_Thrown(Convert).Message)
		AssertEqual("text", FileRead(Dir . "\a"), "the file is as it was")
		AssertEqual("", FileExist(Dir . "\a.enc"), "and nothing claims to be its encrypted form")
	} finally DirDelete(Dir, true)
}
Test("encryptor: a refusal of Windows' cryptography leaves the file alone", _BAP_With.Bind(_BAP_NoCrypto))

_BAP_EmptyRead(Seams) {
	Envelope := _BAT_Format(), Dir := _BAT_WorkDir()
	try {
		FileAppend("", Dir . "\a")
		; An interpreter that answers an empty text for the bytes of an empty file.
		Seams.Stub(FileRead, (*) => "")
		Outcome := Encryptor_ConvertFile(Envelope, "encrypt", Dir . "\a", Dir . "\a.enc", "pw")
		AssertEqual("converted", Outcome)
		Sealed := FileOpen(Dir . "\a.enc", "r"), Bytes := Buffer(Sealed.Length)
		Sealed.RawRead(Bytes), Sealed.Close()
		AssertEqual(0, Encryptor_Open(Envelope, Bytes, "pw").Size, "an empty file is sealed as empty")
	} finally DirDelete(Dir, true)
}
Test("encryptor: an empty read is an empty file", _BAP_With.Bind(_BAP_EmptyRead))

_BAP_NoRandom(Seams) {
	Seams.Stub(DllCall, (*) => 0xC0000001)
	AssertContains(_MWT_Thrown(() => BundledAppsNative_RandomBytes(16)).Message, "Random bytes could not be generated",
		"a salt is never the zeros of a refused draw")
}
Test("encryptor: no random bytes, no salt", _BAP_With.Bind(_BAP_NoRandom))
