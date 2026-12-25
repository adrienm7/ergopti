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
	AssertEqual(0, Processed.Length, "a cancelled choice converts nothing")
}
Test("bundled app dialogs: a cancelled browse converts nothing", _BAP_With.Bind(_BAP_BrowseCancelled))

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
