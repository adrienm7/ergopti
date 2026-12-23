; apps/ergoptia/src/windows/tests/unit/apps/test_bundled_apps.ahk

; ==============================================================================
; MODULE: Bundled Apps Tests (Windows)
; DESCRIPTION:
; Pins the Windows App Cloner and Encryptor (windows/apps/) to the shared
; contracts. The Encryptor decrypts every shared container the macOS and Linux
; Encryptors write (_shared/tests/corpus/encryptor/vectors.json) and, with the
; same salt, writes the same bytes; a wrong password is always refused, even
; one that passes the CBC padding, and leaves an approved destination intact; a
; former, untagged container still opens but never replaces a file;
; destinations follow the macOS names. App Cloner
; detects the shared families, quotes arguments as CommandLineToArgvW reads
; them, isolates each family's profile and says when a program cannot be
; isolated. The dialog flows and the tray launch run with scripted ports.
; ==============================================================================




; ==================================
; ==================================
; ======= 1/ Helpers ===============
; ==================================
; ==================================

_BAT_Hex(Bytes) {
	Out := ""
	loop Bytes.Size
		Out .= Format("{:02x}", NumGet(Bytes, A_Index - 1, "UChar"))
	return Out
}

_BAT_Bytes(Hex) {
	Out := Buffer(StrLen(Hex) // 2)
	loop Out.Size
		NumPut("UChar", Integer("0x" . SubStr(Hex, A_Index * 2 - 1, 2)), Out, A_Index - 1)
	return Out
}

_BAT_Vectors() {
	global _SharedDir
	return JsonParse(FileRead(_SharedDir . "\tests\corpus\encryptor\vectors.json", "UTF-8"))
}

_BAT_Format() {
	global _SharedDir
	return Encryptor_LoadFormat(_SharedDir)
}

_BAT_Strings() {
	global _SharedDir
	if !BundledAppStrings.loaded
		BundledAppStrings_Load(_SharedDir . "\core\i18n\data\locales", "en")
}

_BAT_WorkDir() {
	Dir := A_Temp . "\ergopti_bundled_apps_" . A_TickCount . "_" . Random(1000, 9999)
	DirCreate(Dir)
	return Dir
}

_BAT_WriteBytes(Path, Bytes) {
	File := FileOpen(Path, "w")
	File.RawWrite(Bytes, Bytes.Size)
	File.Close()
}




; ==================================
; ==================================
; ======= 2/ Encryptor =============
; ==================================
; ==================================

_BAT_DecryptsSharedContainers() {
	Envelope := _BAT_Format()
	Vectors := _BAT_Vectors()
	for Group in ["containers", "legacy_containers"] {
		for Vector in Vectors[Group] {
			Plain := Encryptor_Open(Envelope, _BAT_Bytes(Vector["container_hex"]), Vector["password"])
			AssertTrue(Plain is Buffer, Group . " " . Vector["id"] . ": the shared container must open")
			AssertEqual(Vector["plaintext_hex"], _BAT_Hex(Plain), Group . " " . Vector["id"])
		}
	}
}
Test("(bundled-apps-encryptor-vectors) decrypts every shared container the other drivers write", _BAT_DecryptsSharedContainers)

_BAT_SealsSharedBytes() {
	Envelope := _BAT_Format()
	for Vector in _BAT_Vectors()["containers"] {
		Sealed := Encryptor_Seal(Envelope, _BAT_Bytes(Vector["plaintext_hex"]), Vector["password"], _BAT_Bytes(Vector["salt_hex"]))
		AssertEqual(Vector["container_hex"], _BAT_Hex(Sealed), Vector["id"] . ": same salt, same bytes")
		AssertEqual("current", Encryptor_Kind(Envelope, Sealed), Vector["id"] . ": a new file is the tagged container")
	}
}
Test("(bundled-apps-encryptor-vectors) writes the shared container byte for byte", _BAT_SealsSharedBytes)

_BAT_RefusesWrongPassword() {
	Vectors := _BAT_Vectors()
	Opened := Encryptor_Open(_BAT_Format(), _BAT_Bytes(Vectors["containers"][1]["container_hex"]), Vectors["wrong_password"])
	AssertFalse(Opened is Buffer, "a wrong password must not decode to garbage")
}
Test("(bundled-apps-encryptor-vectors) refuses a wrong password", _BAT_RefusesWrongPassword)

; The vectors' padding_wrong_password decrypts the envelope to valid PKCS#7
; padding: the former container accepted it, the tag must refuse it.
_BAT_RefusesPaddingWrongPassword() {
	Envelope := _BAT_Format()
	Vectors := _BAT_Vectors()
	Index := Vectors["padding_container"] + 1
	Password := Vectors["padding_wrong_password"]
	Legacy := Encryptor_Open(Envelope, _BAT_Bytes(Vectors["legacy_containers"][Index]["container_hex"]), Password)
	AssertTrue(Legacy is Buffer, "the crafted password passes the CBC padding of the former container")
	AssertEqual(Vectors["padding_legacy_plaintext_hex"], _BAT_Hex(Legacy), "and decodes garbage there")
	Opened := Encryptor_Open(Envelope, _BAT_Bytes(Vectors["containers"][Index]["container_hex"]), Password)
	AssertFalse(Opened is Buffer, "the tag refuses a wrong password the padding lets through")
}
Test("(encryptor-wrong-password-always-refused) refuses a wrong password that passes the CBC padding", _BAT_RefusesPaddingWrongPassword)

; Hundreds of wrong passwords at a cheap iteration count: about one in 256 passes
; the CBC padding, so the run holds several such passwords and every one is refused.
_BAT_RefusesManyWrongPasswords() {
	Envelope := _BAT_Format().Clone()
	Envelope["iterations"] := 1000
	Plain := _BAT_Bytes("000102030405060708090a0b0c0d0e0f10")
	Sealed := Encryptor_Seal(Envelope, Plain, "right", _BAT_Bytes("0011223344556677"))
	PaddingPassed := 0
	loop 1024 {
		Password := "wrong-" . A_Index
		Secret := _Encryptor_Derive(Envelope, Password, Sealed.Ptr + 16 + 8)
		Body := Sealed.Size - 16 - 8 - 8 - 32
		if _Encryptor_Decrypt(Envelope, Secret, Sealed.Ptr + 16 + 8 + 8, Body) is Buffer
			PaddingPassed += 1
		_Encryptor_Forget(Secret)
		AssertFalse(Encryptor_Open(Envelope, Sealed, Password) is Buffer, Password . " must be refused")
	}
	AssertTrue(PaddingPassed > 0, "some wrong passwords pass the CBC padding, so the tag is what refuses them")
	AssertEqual(_BAT_Hex(Plain), _BAT_Hex(Encryptor_Open(Envelope, Sealed, "right")))
}
Test("(encryptor-wrong-password-always-refused) refuses every one of many wrong passwords", _BAT_RefusesManyWrongPasswords)

_BAT_RefusesTamperedContainer() {
	Envelope := _BAT_Format()
	Vector := _BAT_Vectors()["containers"][2]
	Sealed := _BAT_Bytes(Vector["container_hex"])
	for Offset in [12, 20, Sealed.Size - 33, Sealed.Size - 1] {
		Copy := _BAT_Bytes(Vector["container_hex"])
		NumPut("UChar", NumGet(Copy, Offset, "UChar") ^ 1, Copy, Offset)
		AssertFalse(Encryptor_Open(Envelope, Copy, Vector["password"]) is Buffer, "a flipped byte at " . Offset . " is refused")
	}
	Short := Buffer(Sealed.Size - 16)
	BundledAppsNative_Copy(Short.Ptr, Sealed.Ptr, Short.Size)
	AssertFalse(Encryptor_Open(Envelope, Short, Vector["password"]) is Buffer, "a truncated container is refused")
}
Test("(encryptor-wrong-password-always-refused) refuses a tampered or truncated container", _BAT_RefusesTamperedContainer)

_BAT_NamesDestinations() {
	Envelope := _BAT_Format()
	for Vector in _BAT_Vectors()["names"] {
		Target := Encryptor_Destination(Envelope, StrReplace(Vector["source"], "/", "\"))
		AssertEqual(Vector["mode"], Target["mode"], Vector["source"])
		AssertEqual(StrReplace(Vector["destination"], "/", "\"), Target["destination"], Vector["source"])
	}
}
Test("(bundled-apps-encryptor-names) names destinations as the macOS Encryptor does", _BAT_NamesDestinations)

_BAT_ConvertsFilesSafely() {
	Envelope := _BAT_Format()
	Dir := _BAT_WorkDir()
	try {
		Plain := _BAT_Bytes("00ff10e2889a0a")
		_BAT_WriteBytes(Dir . "\note.bin", Plain)
		AssertEqual("converted", Encryptor_ConvertFile(Envelope, "encrypt", Dir . "\note.bin", Dir . "\note.bin.enc", "pässwörd"))
		AssertEqual("converted", Encryptor_ConvertFile(Envelope, "decrypt", Dir . "\note.bin.enc", Dir . "\back.bin", "pässwörd"))
		AssertEqual(_BAT_Hex(Plain), _BAT_Hex(FileRead(Dir . "\back.bin", "RAW")))
		FileAppend("previous", Dir . "\kept.bin")
		AssertEqual("refused", Encryptor_ConvertFile(Envelope, "decrypt", Dir . "\note.bin.enc", Dir . "\kept.bin", "wrong"))
		AssertEqual("previous", FileRead(Dir . "\kept.bin"), "a refused password leaves the destination intact")
		Count := 0
		loop files Dir . "\*", "F"
			Count += 1
		AssertEqual(4, Count, "no stage survives a refused conversion")
	} finally DirDelete(Dir, true)
}
Test("(bundled-apps-encryptor-files) round-trips a file and keeps an approved destination on refusal", _BAT_ConvertsFilesSafely)

; The former container has no tag: a wrong password that passes its padding
; decodes garbage, so its result never replaces an existing file.
_BAT_LegacyKeepsDestination() {
	Envelope := _BAT_Format()
	Vectors := _BAT_Vectors()
	Vector := Vectors["legacy_containers"][Vectors["padding_container"] + 1]
	Dir := _BAT_WorkDir()
	try {
		_BAT_WriteBytes(Dir . "\old.enc", _BAT_Bytes(Vector["container_hex"]))
		FileAppend("valuable", Dir . "\old")
		AssertEqual("legacy_keeps_destination",
			Encryptor_ConvertFile(Envelope, "decrypt", Dir . "\old.enc", Dir . "\old", Vectors["padding_wrong_password"]))
		AssertEqual("legacy_keeps_destination",
			Encryptor_ConvertFile(Envelope, "decrypt", Dir . "\old.enc", Dir . "\old", Vector["password"]))
		AssertEqual("valuable", FileRead(Dir . "\old"), "an existing file is never replaced by a former container")
		AssertEqual("converted", Encryptor_ConvertFile(Envelope, "decrypt", Dir . "\old.enc", Dir . "\fresh", Vector["password"]))
		AssertEqual(Vector["plaintext_hex"], _BAT_Hex(FileRead(Dir . "\fresh", "RAW")), "a former container still opens")
		Count := 0
		loop files Dir . "\*", "F"
			Count += 1
		AssertEqual(3, Count, "no stage survives")
		AssertEqual("converted", Encryptor_ConvertFile(Envelope, "encrypt", Dir . "\fresh", Dir . "\old.enc", Vector["password"]))
		AssertEqual("current", Encryptor_Kind(Envelope, FileRead(Dir . "\old.enc", "RAW")), "saving again writes the tagged container")
	} finally DirDelete(Dir, true)
}
Test("(encryptor-legacy-keeps-destination) a former container never replaces an existing file", _BAT_LegacyKeepsDestination)

_BAT_EncryptorFlow() {
	_BAT_Strings()
	Dir := _BAT_WorkDir()
	try {
		FileAppend("pdf bytes", Dir . "\doc.pdf")
		Answers := ["one", "two", "pw", "pw"]
		Seen := []
		State := Map("revealed", "")
		Ports := Map("format", _BAT_Format(),
			"entry", (Title, Prompt, Initial := "", Hidden := false) => (Seen.Push("entry"), Answers.RemoveAt(1)),
			"message", (Kind, Title, Text) => Seen.Push(Kind . ":" . Text),
			"choice", (Title, Text, Ok, Cancel) => true,
			"reveal", (Path) => (State["revealed"] := Path))
		AssertEqual("done", Encryptor_ProcessFile(Dir . "\doc.pdf", Ports))
		AssertEqual("warning:" . AppText("apps.encryptor.err_password_mismatch"), Seen[3])
		AssertEqual("converted", Encryptor_ConvertFile(Ports["format"], "decrypt", Dir . "\doc.pdf.enc", Dir . "\check", "pw"))
		AssertEqual("pdf bytes", FileRead(Dir . "\check"))
		AssertEqual(Dir . "\doc.pdf.enc", State["revealed"], "Show in folder reveals the result")
	} finally DirDelete(Dir, true)
}
Test("(bundled-apps-encryptor-flow) confirms the password, retries a mismatch and converts", _BAT_EncryptorFlow)




; ==================================
; ==================================
; ======= 3/ App Cloner ============
; ==================================
; ==================================

_BAT_QuotesArguments() {
	AssertEqual("plain", BundledAppsNative_QuoteArg("plain"))
	AssertEqual('""', BundledAppsNative_QuoteArg(""))
	AssertEqual('"C:\Program Files\App"', BundledAppsNative_QuoteArg("C:\Program Files\App"))
	AssertEqual('"a \"b\""', BundledAppsNative_QuoteArg('a "b"'))
	AssertEqual('"C:\x y\\"', BundledAppsNative_QuoteArg("C:\x y\"))
	AssertEqual('"a\\\"b c"', BundledAppsNative_QuoteArg('a\"b c'))
}
Test("(bundled-apps-quoting) quotes each argument as CommandLineToArgvW reads it back", _BAT_QuotesArguments)

_BAT_ShortcutRoundTrip() {
	Dir := _BAT_WorkDir()
	try {
		Target := A_WinDir . "\System32\notepad.exe"
		Icons := A_WinDir . "\System32\shell32.dll"
		for Icon in [Icons . ",0", Icons . ",3", ""] {
			Link := Dir . "\clone_" . A_Index . ".lnk"
			BundledAppsNative_WriteShortcut(Link, Map("target", Target, "arguments", '--profile "a b"',
				"working_directory", Dir, "icon", Icon, "description", "Ergopti clone"))
			Read := BundledAppsNative_ReadShortcut(Link)
			; The shell stores the target in the folder's on-disk case (C:\Windows)
			; while A_WinDir can read C:\WINDOWS: one path, compared as Windows does.
			AssertEqual(StrLower(Target), StrLower(Read["target"]))
			AssertEqual('--profile "a b"', Read["arguments"])
			AssertEqual(Icon, Read["icon"], "the IconLocation index survives the native shortcut round trip")
		}
		AssertThrows(() => BundledAppsNative_WriteShortcut(Dir . "\bad.lnk", Map("target", Target, "icon", Icons)))
	} finally DirDelete(Dir, true)
}
Test("(bundled-apps-shortcut) writes and reads a shortcut's target, arguments and icon index", _BAT_ShortcutRoundTrip)

_BAT_Request(Program, Extra := 0) {
	global _SharedDir
	Request := Map("program", Program, "arguments", [], "name", "Work Browser", "open_item", "",
		"catalogue", AppCloner_LoadFamilies(_SharedDir), "data_home", "C:\Users\u\AppData\Local",
		"roaming", "C:\Users\u\AppData\Roaming", "home", "C:\Users\u", "programs", "C:\Start\Programs",
		"taken", (Id, Shortcut) => false)
	if IsObject(Extra)
		for Key, Value in Extra
			Request[Key] := Value
	return Request
}

_BAT_ChromiumPlan() {
	Plan := AppCloner_Plan(_BAT_Request("C:\Apps\Google\chrome.exe", Map("open_item", "https://mail.example.com/")))
	AssertEqual("chromium", Plan["family"])
	AssertTrue(Plan["isolated"])
	App := AppDirsFolderName()
	AssertEqual("--user-data-dir=C:\Users\u\AppData\Local\" . App . "\app_cloner\work-browser\profile --app=https://mail.example.com/",
		Plan["arguments"], "the Linux-only --class is not passed on Windows")
	AssertEqual("C:\Start\Programs\" . App . "\Work Browser.lnk", Plan["shortcut"])
	AssertEqual("C:\Apps\Google\chrome.exe,0", Plan["icon"])
}
Test("(bundled-apps-cloner-plan) gives a Chromium clone its own profile and web-app window", _BAT_ChromiumPlan)

_BAT_VsCodeAndFirefoxPlans() {
	Code := AppCloner_Plan(_BAT_Request("C:\Code\Code.exe"))
	AssertEqual("vscode", Code["family"])
	AssertContains(Code["arguments"], '--extensions-dir=C:\Users\u\.vscode\extensions')
	AssertEqual("C:\Users\u\AppData\Roaming\Code\User", Code["links"][1]["target"])
	Fox := AppCloner_Plan(_BAT_Request("C:\Mozilla\firefox.exe"))
	AssertEqual("firefox", Fox["family"])
	App := AppDirsFolderName()
	AssertContains(Fox["arguments"], "--no-remote --profile C:\Users\u\AppData\Local\" . App . "\app_cloner\work-browser\profile")
	Spaced := AppCloner_Plan(_BAT_Request("C:\Mozilla\firefox.exe", Map("data_home", "C:\Users\A B\Local")))
	AssertContains(Spaced["arguments"], '--profile "C:\Users\A B\Local\' . App . '\app_cloner\work-browser\profile"')
}
Test("(bundled-apps-cloner-plan) shares VS Code settings and gives Firefox its own profile", _BAT_VsCodeAndFirefoxPlans)

; BAP-004 (maintainer decision, 2026-11-12): VSCodium and the Insiders build keep
; their own settings and extensions, read from the catalogue's user_folders per
; executable, as macOS and Linux do.
_BAT_VsCodeVariantFolders() {
	for Row in [
			["C:\Codium\VSCodium.exe", "VSCodium", ".vscode-oss"],
			["C:\Codium\codium.exe", "VSCodium", ".vscode-oss"],
			["C:\Insiders\Code - Insiders.exe", "Code - Insiders", ".vscode-insiders"],
			["C:\Code\Code.exe", "Code", ".vscode"]] {
		Plan := AppCloner_Plan(_BAT_Request(Row[1]))
		AssertEqual("vscode", Plan["family"], Row[1] . " is a VS Code family program")
		AssertContains(Plan["arguments"], "--extensions-dir=C:\Users\u\" . Row[3] . "\extensions")
		AssertEqual("C:\Users\u\AppData\Roaming\" . Row[2] . "\User", Plan["links"][1]["target"],
			Row[1] . " links its own settings")
	}
	Oss := AppCloner_Plan(_BAT_Request("C:\Codium\VSCodium.exe"))
	AssertFalse(InStr(Oss["arguments"], "\.vscode\extensions") > 0, "VSCodium never reads VS Code's extensions")
}
Test("(bundled-apps-cloner-plan) gives VSCodium and Insiders their own folders (bap-004-vscode-variants)", _BAT_VsCodeVariantFolders)

_BAT_NativeAndTaken() {
	Native := AppCloner_Plan(_BAT_Request("C:\Windows\notepad.exe", Map("has_marker", (P, M) => false)))
	AssertEqual("native", Native["family"])
	AssertFalse(Native["isolated"], "a native program's clone is not presented as isolated")
	AssertEqual("", Native["arguments"])
	Electron := AppCloner_Plan(_BAT_Request("C:\Obsidian\Obsidian.exe",
		Map("has_marker", (P, M) => M == "resources\app.asar")))
	AssertEqual("electron", Electron["family"])
	Second := AppCloner_Plan(_BAT_Request("C:\Apps\chrome.exe", Map("taken", (Id, Shortcut) => Id == "work-browser")))
	AssertEqual("work-browser-2", Second["id"])
	AssertEqual("C:\Start\Programs\" . AppDirsFolderName() . "\Work Browser (2).lnk", Second["shortcut"])
}
Test("(bundled-apps-cloner-plan) detects Electron by marker, names native clones and suffixes taken names", _BAT_NativeAndTaken)

_BAT_ClonerFlow() {
	global _SharedDir
	_BAT_Strings()
	Answers := ["Firefox Work", "C:\does\not\exist", "https://example.com"]
	Messages := []
	State := Map("written", 0)
	Ports := Map("catalogue", AppCloner_LoadFamilies(_SharedDir),
		"pick_source", (Title) => "C:\Start\Firefox.lnk",
		"read_shortcut", (Path) => Map("target", "C:\Mozilla\firefox.exe", "arguments", "", "icon", ""),
		"entry", (Title, Prompt, Initial := "", Hidden := false) => Answers.RemoveAt(1),
		"choice", (Title, Text, Ok, Cancel) => true,
		"message", (Kind, Title, Text) => Messages.Push(Kind . ":" . Text),
		"pick_icon", (Title) => "",
		"exists", (Path) => false,
		"write", (Plan) => (State["written"] := Plan),
		"data_home", "C:\L", "roaming", "C:\R", "home", "C:\H", "programs", "C:\P", "has_marker", 0)
	AssertEqual("created", AppCloner_Run(Ports))
	AssertEqual("warning:" . AppText("apps.cloner.err_path_missing", "C:\does\not\exist"), Messages[1])
	AssertEqual("firefox", State["written"]["family"])
	AssertContains(State["written"]["arguments"], "https://example.com")
}
Test("(bundled-apps-cloner-flow) reads the shortcut, refuses a missing path and writes the clone", _BAT_ClonerFlow)

; The item to open follows macOS validateOpenArg and the Linux invalid_open_item
; (maintainer decision, 2026-11-12): « ~ » is the profile folder, and a URL needs
; « :// » or a Teams link, so « https:/x » and « localhost:3000 » are refused.
_BAT_OpenItemValidation() {
	Exists := (Path) => (Path == "C:\H" || Path == "C:\H\Docs")
	for Row in [
			["https://example.com", [], "https://example.com"],
			["msteams:/l/meetup-join/x", [], "msteams:/l/meetup-join/x"],
			["msteams:/calendar", [], "msteams:/calendar"],
			["~", [], "C:\H"],
			["~\Docs", [], "C:\H\Docs"],
			["~/Docs", [], "C:\H\Docs"],
			["C:\H\Docs", [], "C:\H\Docs"],
			["~\Missing", ["apps.cloner.err_path_missing", "~\Missing"], ""],
			["https:/x", ["apps.cloner.err_url_format", ""], ""],
			["localhost:3000", ["apps.cloner.err_url_format", ""], ""],
			["msteams:/other", ["apps.cloner.err_url_format", ""], ""]] {
		Invalid := _AppCloner_InvalidOpenItem(Row[1], Exists, "C:\H", &Resolved)
		AssertEqual(Row[2].Length, Invalid.Length, "verdict for '" . Row[1] . "'")
		if Row[2].Length {
			AssertEqual(Row[2][1], Invalid[1], "error key for '" . Row[1] . "'")
			AssertEqual(Row[2][2], Invalid[2], "error value for '" . Row[1] . "'")
		} else {
			AssertEqual(Row[3], Resolved, "item to open for '" . Row[1] . "'")
		}
	}
}
Test("(bundled-apps-cloner-open-item) expands ~ and refuses an item without :// as macOS and Linux", _BAT_OpenItemValidation)




; ==================================
; ==================================
; ======= 4/ Entry and tray ========
; ==================================
; ==================================

_BAT_ParsesArguments() {
	Options := BundledApp_ParseArguments(["--bundled-app", "encryptor", "--locales-dir", "C:\l", "--locale", "fr",
		"--", "--locale", "C:\a b.pdf"])
	AssertEqual("encryptor", Options["app"])
	AssertEqual("fr", Options["locale"])
	AssertEqual(2, Options["files"].Length, "files after -- stay files")
	AssertThrows(() => BundledApp_ParseArguments(["--bundled-app", "other", "--locales-dir", "C:\l"]))
	AssertThrows(() => BundledApp_ParseArguments(["--bundled-app", "encryptor"]))
}
Test("(bundled-apps-entry) reads the app, the locale and the files of its command line", _BAT_ParsesArguments)

_BAT_TrayLaunch() {
	Env := Map("compiled", false, "script_path", "C:\E\Ergoptia.ahk", "ahk_path", "C:\AHK\AutoHotkey64.exe",
		"entry", "C:\E\bundled_app_entry.ahk", "locales_dir", "C:\S\data\locales", "locale", "fr")
	Started := [], Shortcuts := []
	AssertTrue(BundledApps_Launch(BUNDLED_APPS[2], Env, (Exe, Args) => Started.Push([Exe, Args]),
		(Path, Fields) => Shortcuts.Push([Path, Fields])))
	AssertEqual("C:\AHK\AutoHotkey64.exe", Started[1][1])
	AssertEqual("/force C:\E\bundled_app_entry.ahk --bundled-app encryptor --locales-dir C:\S\data\locales --locale fr",
		BundledAppsNative_CommandLine(Started[1][2]))
	AssertContains(Shortcuts[1][1], "\Microsoft\Windows\SendTo\Encryptor.lnk")
	AssertEqual("/force C:\E\bundled_app_entry.ahk --bundled-app encryptor --locales-dir C:\S\data\locales --locale fr --",
		Shortcuts[1][2]["arguments"])
	Env["compiled"] := true
	Command := BundledApps_Command(BUNDLED_APPS[1], Env)
	AssertEqual("C:\E\Ergoptia.ahk", Command["executable"])
	AssertEqual("/force --bundled-app app-cloner --locales-dir C:\S\data\locales --locale fr",
		BundledAppsNative_CommandLine(Command["args"]))
	Rows := BundledApps_Rows()
	AssertEqual(2, Rows.Length)
	AssertEqual("App Cloner — " . t("menu.apps.clone_desc"), Rows[1]["label"])
	AssertEqual("Encryptor — " . t("menu.apps.encrypt_desc"), Rows[2]["label"])
	AssertEqual(0, Rows[1]["action"].MinParams, "a menu action takes the menu's own arguments")
}
Test("(bundled-apps-tray) starts each app in its own process and writes the Encryptor drop target", _BAT_TrayLaunch)

; Each Applications row shows its app's own icon on its left, as the language
; rows show their flag (the maintainer, 2026-12-12). The icon is loaded once,
; and one that cannot be loaded is logged, never dropped in silence: the row
; still shows, without an icon.
_BAT_RowsCarryAppIcons() {
	Cache := BundledApps_IconCache()
	Saved := Cache.Clone()
	Lines := []
	try {
		Cache.Clear()
		for App in BUNDLED_APPS
			AssertTrue(FileExist(BundledApps_IconPath(App)) != "", "the icon of " . App["name"] . " ships")
		Rows := BundledApps_Rows()
		AssertEqual(BUNDLED_APPS.Length, Rows.Length)
		for Index, Row in Rows {
			AssertTrue(Row.Has("icon") && RegExMatch(Row["icon"], "^HICON:\*-?[1-9]\d*$"),
				"the row of " . BUNDLED_APPS[Index]["name"] . " carries its loaded icon, got " . Row.Get("icon", "<none>"))
			Probe := Menu()
			Probe.Add("probe", (*) => "")
			Probe.SetIcon("probe", Row["icon"])
		}
		Again := BundledApps_Rows()
		for Index, Row in Rows
			AssertEqual(Row["icon"], Again[Index]["icon"], "a rebuild reuses the loaded icon")

		LoggerSetTestSink((Line) => Lines.Push(Line))
		Missing := Map("id", "no-such-app", "name", "No Such App")
		AssertEqual("", BundledApps_MenuIcon(Missing), "an icon that cannot be loaded leaves the row without one")
		AssertEqual(1, Lines.Length, "the missing icon is logged")
		AssertTrue(InStr(Lines[1], "No Such App") && InStr(Lines[1], "no-such-app.ico"), "the log names the app and its file: " . Lines[1])
		AssertEqual("", BundledApps_MenuIcon(Missing))
		AssertEqual(1, Lines.Length, "the failure is logged once, not at every rebuild")
		Unreadable := Map("id", BUNDLED_APPS[1]["id"], "name", "Unreadable")
		Cache.Clear()
		AssertEqual("", BundledApps_MenuIcon(Unreadable, (Path, Options) => 0), "an unreadable icon draws none")
		AssertEqual(2, Lines.Length, "the unreadable icon is logged")

		; The renderer says so too when Windows refuses to draw a row's icon.
		AssertEqual(1, _MR_RenderRows(Menu(), [Map("label", "Undrawable", "icon", A_Temp . "\no_such_icon_" . A_TickCount . ".ico")], "bat_icons", 1),
			"a row whose icon cannot be drawn is still added")
		AssertEqual(3, Lines.Length, "the refused icon is logged")
		AssertTrue(InStr(Lines[3], "Undrawable"), "the log names the row: " . Lines[3])
	} finally {
		LoggerClearTestSink()
		Cache.Clear()
		for Id, Icon in Saved
			Cache[Id] := Icon
	}
}
Test("(bundled-apps-icons) each Applications row carries its app's icon and a missing one is logged", _BAT_RowsCarryAppIcons)

; Each production entry point the driver starts as its own process loads under
; the real interpreter. The structure migration moved crypto.ahk and left the
; App Cloner and Encryptor entry including the old path: the driver logged
; « opened » while the app died on its missing #Include (the maintainer,
; 2026-11-17). /validate loads a script without running it.
; Entries are found by base name, so a structure move cannot strand the test.
_BAT_EntryPath(Name) {
	Found := []
	for Path in _DriverProductionSourceCensus().Paths {
		SplitPath(Path, &Base)
		if Base = Name
			Found.Push(Path)
	}
	AssertEqual(1, Found.Length, "exactly one production entry point is named " . Name)
	return Found[1]
}

_BAT_EntryPointsLoad() {
	for Entry in ["bundled_app_entry.ahk", "uia_selection_worker_entry.ahk"] {
		Path := _BAT_EntryPath(Entry)
		AssertTrue(FileExist(Path) != "", "the entry point " . Entry . " exists")
		Output := A_Temp . "\ergopti_entry_validate_" . A_TickCount . ".txt"
		try {
			Code := RunWait(A_ComSpec . ' /c ""' . A_AhkPath . '" /ErrorStdOut /validate "' . Path . '" > "' . Output . '" 2>&1"', , "Hide")
			Said := FileExist(Output) ? FileRead(Output) : ""
		} finally {
			try FileDelete(Output)
		}
		AssertEqual(0, Code, Entry . " loads: " . Said)
	}
}
Test("(bundled-apps-entry) every separate-process entry point loads under the interpreter", _BAT_EntryPointsLoad)
