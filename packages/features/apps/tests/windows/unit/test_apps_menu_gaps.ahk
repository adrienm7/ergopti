; tests/unit/apps/test_apps_menu_gaps.ahk

; ==============================================================================
; MODULE: Applications Submenu Tests
; DESCRIPTION:
; What the Applications submenu shows and what one of its rows leaves behind:
; the two rows, the command that starts an app with this driver's locale, the
; Send To drop target of the Encryptor only, and the log lines of an opening, a
; failed start and an icon that cannot be drawn.
;
; FEATURES & RATIONALE:
; 1. No app is started and no shortcut written: both go to a seam.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Launch ==================
; ====================================
; ====================================

_AMG_Env(Locale) {
	return Map("compiled", false, "script_path", "C:\E\driver.ahk", "ahk_path", "C:\AHK\AutoHotkey64.exe",
		"entry", "C:\E\bundled_app_entry.ahk", "locales_dir", "C:\S\data\locales", "locale", Locale)
}

_AMG_NoLocale() {
	Line := BundledAppsNative_CommandLine(BundledApps_Command(BUNDLED_APPS[1], _AMG_Env(""))["args"])
	AssertEqual("/force C:\E\bundled_app_entry.ahk --bundled-app app-cloner --locales-dir C:\S\data\locales", Line,
		"an app with no locale to hand over gets no --locale at all")
}
Test("apps menu: no active locale, no --locale option (bundled-apps)", _AMG_NoLocale)

_AMG_OwnEnvironment() {
	Started := [], Shortcuts := []
	BundledApps_Launch(BUNDLED_APPS[1], , (Exe, Args) => Started.Push([Exe, Args]),
		(Path, Fields) => Shortcuts.Push(Path))
	AssertEqual(1, Started.Length)
	AssertEqual(0, Shortcuts.Length, "only the Encryptor is a Send To drop target")
	AssertEqual(A_AhkPath, Started[1][1], "a script driver starts its app with its own interpreter")
	Args := Started[1][2]
	Entry := Args[2]
	Tail := "\apps\bundled_app_entry.ahk"
	AssertEqual(A_ScriptDir . Tail, Entry, "the entry is the one beside the running script")
	AssertTrue(FileExist(A_ScriptDir . "\.." . Tail) != "", "and the driver ships it at that place")
	AssertEqual("app-cloner", Args[4])
	AssertTrue(FileExist(Args[6] . "\en.json") != "", "the locales folder holds the catalogue: " . Args[6])
	AssertEqual("--locale", Args[7])
	AssertEqual(I18nGetLocale(), Args[8], "the app speaks the driver's language")
}
Test("apps menu: a click starts the app with this driver's script and language (bundled-apps)", _AMG_OwnEnvironment)

_AMG_CompiledStartsItself() {
	Env := BundledApps_Environment()
	Env["compiled"] := true
	AssertEqual(A_ScriptFullPath, BundledApps_Command(BUNDLED_APPS[1], Env)["executable"],
		"a compiled driver starts its own executable")
}
Test("apps menu: a compiled driver is its own bundled app launcher (bundled-apps)", _AMG_CompiledStartsItself)

_AMG_Logs() {
	Fields := [], Result := ""
	Lines := _OBLOG_Capture(() => BundledApps_Launch(BUNDLED_APPS[2], _AMG_Env("fr"), (*) => 0,
		(Path, Given) => Fields.Push(Given)))
	AssertEqual(t("menu.apps.encrypt_desc"), Fields[1]["description"], "the drop target says what it does")
	AssertEqual(1, _OBLOG_Count(Lines, "Opening bundled app 'Encryptor'…"))
	Refuse(*) {
		throw Error("Windows refused the start")
	}
	Lines := _OBLOG_Capture(() => Result := BundledApps_Launch(BUNDLED_APPS[1], _AMG_Env("fr"), Refuse))
	AssertEqual(false, Result, "a start that fails is answered as such")
	AssertEqual(1, _OBLOG_Count(Lines, "Bundled app 'App Cloner' could not start: Windows refused the start"))
	AssertEqual(0, _OBLOG_Count(Lines, "Bundled app 'App Cloner' opened."))
}
Test("apps menu: the log names an opening and a start that failed (bundled-apps)", _AMG_Logs)





; ====================================
; ====================================
; ======= 2/ Icons ===================
; ====================================
; ====================================

; Runs Body with an empty icon cache and puts the loaded icons back.
_AMG_WithFreshIcons(Body) {
	Cache := BundledApps_IconCache()
	Saved := Cache.Clone()
	try {
		Cache.Clear()
		Body()
	} finally {
		Cache.Clear()
		for Id, Icon in Saved
			Cache[Id] := Icon
	}
}

_AMG_IconFailures() {
	Missing := Map("id", "amg-no-such-app", "name", "No Such App")
	Lines := _OBLOG_Capture(() => BundledApps_MenuIcon(Missing))
	AssertEqual(1, _OBLOG_Count(Lines, "the file " . BundledApps_IconPath(Missing) . " is missing"),
		"a missing icon is reported with its file")
	BundledApps_IconCache().Clear()
	Options := []
	Lines := _OBLOG_Capture(() => BundledApps_MenuIcon(BUNDLED_APPS[1], (Path, Asked) => (Options.Push(Asked), 0)))
	AssertEqual(1, _OBLOG_Count(Lines, "no icon could be read from " . BundledApps_IconPath(BUNDLED_APPS[1])))
	AssertTrue(RegExMatch(Options[1], "^w(\d+) h(\d+)$", &Size), "a width and a height are asked: " . Options[1])
	AssertEqual(SysGet(49), Integer(Size[1]), "at the menu's small-icon width")
	AssertEqual(Size[1], Size[2], "as a square")
}
Test("apps menu: an icon that cannot be drawn is reported in words (bundled-apps)",
	_AMG_WithFreshIcons.Bind(_AMG_IconFailures))

; A one-pixel bitmap: a picture Windows reads, but not as an icon.
_AMG_BitmapNotAnIcon() {
	static Serial := 0
	Path := A_Temp . "\amg_" . A_TickCount . "_" . (++Serial) . ".bmp"
	Data := Buffer(58, 0)
	StrPut("BM", Data, 2, "CP0")
	for Field in [[2, 58], [10, 54], [14, 40], [18, 1], [22, 1], [26, 0x180001], [34, 4]]
		NumPut("UInt", Field[2], Data, Field[1])
	File := FileOpen(Path, "w")
	File.RawWrite(Data)
	File.Close()
	try {
		Message := ""
		try _BundledApps_LoadIcon(Path, "w16 h16")
		catch as Err
			Message := Err.Message
		AssertEqual(Path . " was read as image type 0, not as an icon", Message)
	} finally FileDelete(Path)
}
Test("apps menu: a picture that is not an icon is refused by name (bundled-apps)", _AMG_BitmapNotAnIcon)





; ====================================
; ====================================
; ======= 3/ Submenu =================
; ====================================
; ====================================

_AMG_Labels(Target) {
	Labels := []
	loop DllCall("GetMenuItemCount", "Ptr", Target.Handle, "Int") {
		Text := Buffer(1024, 0)
		DllCall("GetMenuStringW", "Ptr", Target.Handle, "UInt", A_Index - 1, "Ptr", Text, "Int", 512, "UInt", 0x400)
		Labels.Push(StrGet(Text))
	}
	return Labels
}

_AMG_Submenu() {
	global _TrayMenuStage
	Saved := _TrayMenuStage
	try {
		_TrayMenuStage := false
		TrayMenuStage_Begin()
		_MI_StageApps()
		Records := _TrayMenuStage
	} finally _TrayMenuStage := Saved
	AssertEqual(1, Records.Length, "the tray gets one Applications row")
	AssertEqual(t("menu.apps.title"), Records[1]["label"])
	Labels := _AMG_Labels(Records[1]["target"])
	AssertEqual(2, Labels.Length, "its submenu lists both bundled apps")
	AssertEqual("App Cloner — " . t("menu.apps.clone_desc"), Labels[1])
	AssertEqual("Encryptor — " . t("menu.apps.encrypt_desc"), Labels[2])
}
Test("apps menu: the Applications row opens the list of the bundled apps (bundled-apps)", _AMG_Submenu)

_AMG_ShortcutRefused() {
	Refuse(*) {
		throw Error("the folder is read-only")
	}
	Started := [], Result := ""
	Lines := _OBLOG_Capture(() => Result := BundledApps_Launch(BUNDLED_APPS[2], _AMG_Env("fr"),
		(*) => Started.Push(1), Refuse))
	AssertEqual(1, _OBLOG_Count(Lines,
		"The Send To shortcut of 'Encryptor' could not be written: the folder is read-only"))
	AssertEqual(1, Started.Length, "the app opens all the same")
	AssertTrue(Result)
}
Test("apps menu: an app opens even without its Send To shortcut (bundled-apps)", _AMG_ShortcutRefused)

_AMG_RowClick() {
	Opened := []
	_LMDB_Watching(Map("BundledApps_Launch", (Args*) => Opened.Push(Args)), (Log) => Click())
	Click() {
		for Index, Row in BundledApps_Rows()
			Row["action"].Call("Row name", Index, Menu())
	}
	AssertEqual(BUNDLED_APPS.Length, Opened.Length)
	for Index, Args in Opened {
		AssertEqual(1, Args.Length, "what the menu passes is not taken for a launch option")
		AssertEqual(BUNDLED_APPS[Index]["id"], Args[1]["id"], "each row opens its own app")
	}
}
Test("apps menu: a row opens its own app (bundled-apps)", _AMG_RowClick)
