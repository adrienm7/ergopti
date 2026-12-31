; tests/unit/updater/engine/test_config_backup_files.ahk

; ==============================================================================
; MODULE: Configuration Backup File Tests
; DESCRIPTION:
; The backup of the user's settings on real files of a temporary folder: what is
; copied and listed, what a failure leaves behind, which backup is offered and
; what putting it back changes. A backup that is not whole is never used.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/scripted_request.ahk





; ==============================
; ==============================
; ======= 1/ The fixture =======
; ==============================
; ==============================

; Runs Fn(Folder, Rules) with an empty temporary settings folder.
_UpdBkf_With(Fn) {
	static Sequence := 0
	Sequence += 1
	Root := A_Temp . "\updater_backup_" . DllCall("GetCurrentProcessId", "UInt") . "_" . A_TickCount . "_" . Sequence
	try {
		DirCreate(Root . "\settings")
		Fn.Call(Root . "\settings", ConfigBackup_Rules())
	} finally {
		if DirExist(Root)
			DirDelete(Root, true)
	}
}

_UpdBkf_Write(Path, Text) {
	SplitPath(Path, , &Dir)
	DirCreate(Dir)
	if FileExist(Path)
		FileDelete(Path)
	FileAppend(Text, Path, "UTF-8-RAW")
}

; A clock stopped at one second of the same day.
_UpdBkf_Clock(Second := 0) => () => Map("stamp", Format("20260102-0304{:02}", Second),
	"iso", Format("2026-01-02T03:04:{:02}Z", Second))

_UpdBkf_Join(List) {
	Text := ""
	for Item in List
		Text .= (Text == "" ? "" : " ") . Item
	return Text
}

; What Fn refuses with, "" when it returns.
_UpdBkf_Refusal(Fn) {
	try Fn.Call()
	catch Error as Refusal
		return Refusal.Message
	return ""
}





; =========================
; =========================
; ======= 2/ Saving =======
; =========================
; =========================

_UpdBkf_Saved(Folder, Rules) {
	for Name in ["config.toml", "B.JSON", "notes.txt", ".toml", "sub\a.toml", "sub\metrics\kept.toml", "sub\deep\c.json",
		"metrics\counts.toml", "Backups\old\config\config.toml"]
		_UpdBkf_Write(Folder . "\" . Name, Name)
	Record := 0
	Log := UpdaterLog_Of(() => Record := ConfigBackup_Create(Folder, "pre_install", "v1/2 é", "1.0", Rules, _UpdBkf_Clock()))
	Path := Folder . "\backups\pre-install-20260102-030400-v12"
	AssertEqual("[START] [ConfigBackup] Backing up the configuration (pre_install)…`n"
		. "[SUCCESS] [ConfigBackup] Configuration backed up to " . Path . " (5 file(s)).`n", Log)
	AssertEqual("pre-install-20260102-030400-v12", Record["id"], "a tag's odd characters stay out of the folder name")
	AssertEqual(Path, Record["path"])
	AssertEqual("pre_install 2026-01-02T03:04:00Z v1/2 é 1.0", Record["kind"] . " " . Record["created_at"] . " " . Record["tag"]
		. " " . Record["from_version"])
	Files := Record["files"]
	AssertEqual(5, Files.Length)
	Seen := Map(), Seen.CaseSense := "Off"
	Listed := ""
	for File in Files {
		Seen[File] := true
		AssertEqual(StrReplace(File, "/", "\"), FileRead(Path . "\config\" . StrReplace(File, "/", "\"), "UTF-8"), "the bytes")
		Listed .= (A_Index > 1 ? "," : "") . '{"root":"config","path":"' . File . '"}'
	}
	for File in ["config.toml", "B.JSON", "sub/a.toml", "sub/metrics/kept.toml", "sub/deep/c.json"]
		AssertTrue(Seen.Has(File), "saved: " . File)
	AssertEqual('{"schema_version":1,"id":"' . Record["id"] . '","kind":"pre_install","created_at":"2026-01-02T03:04:00Z",'
		. '"tag":"v1/2 é","from_version":"1.0","files":[' . Listed . "]}", FileRead(Path . "\backup.json", "UTF-8"))
	Plain := ConfigBackup_Create(Folder, "pre_restore")
	AssertTrue(RegExMatch(Plain["id"], "^pre-restore-\d{8}-\d{6}$") > 0, "without a tag: " . Plain["id"])
	AssertEqual("", Plain["tag"] . Plain["from_version"])
	AssertEqual(5, Plain["files"].Length, "earlier backups are not saved again")
	AssertEqual("Unknown configuration backup kind 'other'.",
		_UpdBkf_Refusal(() => ConfigBackup_Create(Folder, "other", , , Rules)))
}
Test("Settings backup: every settings file is copied and listed (config-backup-files)", () => _UpdBkf_With(_UpdBkf_Saved))

; What the user drew or wrote, by the rules the application ships with.
_UpdBkf_Own(Folder, Rules) {
	Own := ["layouts\user_mine.keylayout", "autohotkey\personal_shortcuts.ahk", "personal_dynamic_hotstrings.lua"]
	for Name in Own
		_UpdBkf_Write(Folder . "\" . Name, Name)
	Record := ConfigBackup_Create(Folder, "pre_install")
	for Name in Own
		AssertEqual(Name, FileExist(Record["path"] . "\config\" . Name)
			? FileRead(Record["path"] . "\config\" . Name, "UTF-8") : "", "saved: " . Name)
}
Test("Settings backup: the user's layouts and code are copied too (config-backup-files)", () => _UpdBkf_With(_UpdBkf_Own))

_UpdBkf_Travel(Folder, Rules) {
	Result := 0
	SplitPath(Folder, , &Root)
	Work := Root . "\work"
	Read(Path) => FileExist(Path) ? FileRead(Path, "UTF-8") : ""
	_UpdBkf_Write(Folder . "\config.toml", "a")
	_UpdBkf_Write(Folder . "\layouts\mine.keylayout", "b")
	; The keys of the AI providers (Windows, Linux) and what this computer alone chose (Linux)
	Own := ["api_entries.json", "api_keys.json", "storage.json"]
	for Name in Own
		_UpdBkf_Write(Folder . "\" . Name, "of this computer")
	_UpdBkf_Write(Folder . "\metrics\by_device\x\device.json", "{}")
	AssertEqual(2, ConfigBackup_CopyOut(Folder, Work, Rules))
	AssertEqual("a", Read(Work . "\config.toml"))
	AssertEqual("b", Read(Work . "\layouts\mine.keylayout"))
	; A file made elsewhere brings neither its keys nor its own backups
	for Name in Own {
		AssertFalse(FileExist(Work . "\" . Name), Name)
		_UpdBkf_Write(Work . "\" . Name, "of another computer")
	}
	_UpdBkf_Write(Work . "\backups\old\backup.json", "{}")
	_UpdBkf_Write(Folder . "\config.toml", "what is here")
	_UpdBkf_Write(Folder . "\only_here.toml", "stays")
	_UpdBkf_Replacing(Folder, () => Result := ConfigBackup_BringIn(Folder, Work, Rules, _UpdBkf_Clock()))
	AssertTrue(Result["ok"], Result["reason"])
	AssertEqual("a", Read(Folder . "\config.toml"))
	AssertEqual("stays", Read(Folder . "\only_here.toml"))
	for Name in Own
		AssertEqual("of this computer", Read(Folder . "\" . Name), Name)
	AssertEqual("", Read(Folder . "\backups\old\backup.json"))
	AssertEqual("what is here", Read(Result["pre"]["path"] . "\config\config.toml"), "what is replaced is kept")
	AssertEqual("missing", ConfigBackup_BringIn(Folder, Root . "\nowhere", Rules, _UpdBkf_Clock(1))["reason"])
	AssertEqual("a", Read(Folder . "\config.toml"))
}
Test("Settings backup: another computer receives what it can use, and nothing else (config-travel)",
	() => _UpdBkf_With(_UpdBkf_Travel))

; What bringing a copy in answers and leaves, with this answer about its code.
_UpdBkf_Bring(Folder, Work, Rules, Incoming, Current, WithCode) {
	Result := 0
	for Path, Text in Map(Work . "\config.toml", Incoming, Folder . "\config.toml", Current, Folder . "\mine.ahk", "mine")
		_UpdBkf_Write(Path, Text)
	UpdaterLog_Of(() => _UpdBkf_Replacing(Folder, () => Result := ConfigBackup_BringIn(Folder, Work, Rules, , WithCode)))
	return Result["reason"] . "|" . FileRead(Folder . "\config.toml", "UTF-8") . "|" . FileRead(Folder . "\mine.ahk", "UTF-8")
}

_UpdBkf_Found(Folder, Work, Rules) {
	Found := ConfigBackup_HoldsCode(Folder, Work, Rules)
	return Found is Map ? Found["code"] . " " . Found["launchers"] : ""
}

_UpdBkf_Code(Folder, Rules) {
	SplitPath(Folder, , &Root), Work := Root . "\work"
	On := "[hotstrings.dynamic.user_code]`nenabled = true`n", Off := StrReplace(On, "true", "false")
	_UpdBkf_Write(Work . "\config.toml", On), _UpdBkf_Write(Work . "\mine.ahk", "mine"), _UpdBkf_Write(Folder . "\mine.ahk", "mine")
	AssertEqual("", ConfigBackup_HoldsCode(Folder, Work, Rules), "the very code that is here asks nothing")
	AssertEqual("|" . On . "|mine", _UpdBkf_Bring(Folder, Work, Rules, On, Off, ""))
	_UpdBkf_Write(Work . "\mine.ahk", "other")
	AssertEqual("1 0", _UpdBkf_Found(Folder, Work, Rules))
	AssertEqual("asks-code|" . Off . "|mine", _UpdBkf_Bring(Folder, Work, Rules, On, Off, ""), "nothing changes without an answer")
	_UpdBkf_Write(Work . "\sub\new.LUA", "x")
	AssertEqual("|" . Off . "|mine", _UpdBkf_Bring(Folder, Work, Rules, On, Off, false), "a switch that was off stays off")
	AssertFalse(FileExist(Folder . "\sub\new.LUA"))
	AssertEqual("|" . On . "|mine", _UpdBkf_Bring(Folder, Work, Rules, On, On, false), "a switch that was on stays on")
	AssertEqual("|a = 1`n|mine", _UpdBkf_Bring(Folder, Work, Rules, "a = 1`n", Off, false), "settings without the switch come whole")
	for Spelling in ["hotstrings.dynamic.user_code.enabled = true`n", "[hotstrings]`ndynamic.user_code.enabled = 1`n",
		"[hotstrings.dynamic]`nuser_code = { enabled = true }`n", '["hotstrings".dynamic.user_code]`n"enabled" = "true"`n'] {
		Answer := _UpdBkf_Bring(Folder, Work, Rules, Spelling, Off, false)
		if SubStr(Answer, 1, 1) == "|" {
			Kept := _ConfigBackup_Spelled(TOML_ParseDocument(FileRead(Folder . "\config.toml", "UTF-8")), ["hotstrings", "dynamic", "user_code", "enabled"])
			AssertTrue(Kept.Length == 1 && _ConfigBackup_IsOn(Kept[1].Value, false), Spelling . Answer)
		} else
			AssertEqual("code-switch|" . Off . "|mine", Answer, Spelling)
	}
	for Refused in ["[Hotstrings.dynamic.user_code]`nenabled = true`n", "[hotstrings`n"]
		AssertEqual("code-switch|" . Off . "|mine", _UpdBkf_Bring(Folder, Work, Rules, Refused, Off, false), Refused)
	AssertEqual("|" . On . "|other", _UpdBkf_Bring(Folder, Work, Rules, On, Off, true), "with the code, everything comes")
	AssertEqual("x", FileRead(Folder . "\sub\new.LUA", "UTF-8"))
}
Test("Settings backup: the code of someone else comes only when asked for (config-travel)",
	() => _UpdBkf_With(_UpdBkf_Code))

; The cases both Lua ports replay for their own system.
_UpdBkf_Questions(Folder, Rules) {
	SplitPath(Folder, , &Root), Replayed := 0
	for _, Row in JsonParse(FileRead(_SharedDir . "\tests\corpus\backup\code_question_vectors.json", "UTF-8"))["cases"] {
		if Row["system"] != "windows"
			continue
		Replayed += 1
		Here := Folder . "\" . Row["id"], Work := Root . "\work\" . Row["id"]
		DirCreate(Here)
		for Path, Text in Row["files"]
			_UpdBkf_Write(Work . "\" . StrReplace(Path, "/", "\"), Text)
		for Path, Text in Row["here"]
			_UpdBkf_Write(Here . "\" . StrReplace(Path, "/", "\"), Text)
		Found := ConfigBackup_HoldsCode(Here, Work, Rules), Expected := Row["found"]
		AssertEqual(Expected is Map, Found is Map, Row["id"])
		if !(Expected is Map)
			continue
		AssertEqual(_UpdBkf_Answer(Expected), _UpdBkf_Answer(Found), Row["id"])
		AssertEqual("asks-code", _UpdBkf_Unasked(Here, Work, Rules), Row["id"])
	}
	AssertTrue(Replayed > 0)
}
_UpdBkf_Unasked(Here, Work, Rules) {
	Result := 0
	UpdaterLog_Of(() => Result := ConfigBackup_BringIn(Here, Work, Rules))
	return Result["reason"]
}
_UpdBkf_Answer(Found) {
	Text := (Found["code"] ? "here" : "") . " " . Found["launchers"]
	for _, System in Found["elsewhere"]
		Text .= " " . System
	return Text
}
Test("Settings backup: the code of every system is asked about (config-code-here)",
	() => _UpdBkf_With(_UpdBkf_Questions))

; A key bound to an action that starts a program, as each system stores its value.
_UpdBkf_Launchers(Folder, Rules) {
	SplitPath(Folder, , &Root), Work := Root . "\work"
	Settings := Map(
		'[action_parameters]`n"tap_key__a\u005F_run_command" = "theirs"`ntap_key__b__send_text = "kept"`n', 1,
		'[gesture_parameters]`ntap_3__run_program = "theirs"`ntap_4__send_text = "kept"`n', 1,
		'[gestures.action_parameters]`nkeyboard__cmd_a__open_path = "/theirs"`nkeyboard__cmd_b__open_url = "kept"`n', 1,
		'[gestures]`naction_parameters = { a__open_app = "theirs", b__run_program = "theirs", c__send_text = "kept" }`n', 2)
	for Text, Count in Settings {
		_UpdBkf_Write(Work . "\config.toml", Text), _UpdBkf_Write(Folder . "\config.toml", "a = 1`n")
		AssertEqual("0 " . Count, _UpdBkf_Found(Folder, Work, Rules), Text)
		AssertEqual("asks-code|a = 1`n|mine", _UpdBkf_Bring(Folder, Work, Rules, Text, "a = 1`n", ""), "nothing changes without an answer")
		Left := _UpdBkf_Bring(Folder, Work, Rules, Text, "a = 1`n", false)
		AssertTrue(SubStr(Left, 1, 1) == "|" && !InStr(Left, "theirs") && InStr(Left, "kept"), Text . Left)
		AssertEqual("|" . Text . "|mine", _UpdBkf_Bring(Folder, Work, Rules, Text, "a = 1`n", true))
		AssertEqual("|" . Text . "|mine", _UpdBkf_Bring(Folder, Work, Rules, Text, Text, ""), "the very keys that are here ask nothing")
	}
	Mine := '[action_parameters]`na__run_program = "mine"`n'
	Left := _UpdBkf_Bring(Folder, Work, Rules, Mine . 'b__open_path = "theirs"`n', Mine, false)
	AssertTrue(InStr(Left, '"mine"') && !InStr(Left, "theirs"), Left)
	AssertEqual("|a__run_programs = 1`nrun_program = 1`n|mine", _UpdBkf_Bring(Folder, Work, Rules, "a__run_programs = 1`nrun_program = 1`n", "", ""))
	for _, Refused in ["[action_parameters`na__run_program = 1`n", '[[x]]`na__run_program = "theirs"`n']
		AssertEqual("code-switch|" . Mine . "|mine", _UpdBkf_Bring(Folder, Work, Rules, Refused, Mine, false), Refused)
	_UpdBkf_Write(Work . "\config.toml", ""), _UpdBkf_Write(Work . "\workflows.json", "{}")
	AssertEqual("1 0", _UpdBkf_Found(Folder, Work, Rules), "a workflow can run a command")
	_UpdBkf_Bring(Folder, Work, Rules, "", Mine, false)
	AssertFalse(FileExist(Folder . "\workflows.json"))
}
Test("Settings backup: the keys that start a program come only when asked for (config-launch)",
	() => _UpdBkf_With(_UpdBkf_Launchers))

_UpdBkf_Empty(Folder, Rules) {
	Record := ConfigBackup_Create(Folder, "pre_install", , , Rules, _UpdBkf_Clock())
	AssertEqual(0, Record["files"].Length)
	AssertContains(FileRead(Record["path"] . "\backup.json", "UTF-8"), ',"files":[]}')
	AssertEqual(Record["id"], ConfigBackup_Latest(Folder, "pre_install", Rules)["id"])
}
Test("Settings backup: a new user's empty settings are a backup too (config-backup-files)", () => _UpdBkf_With(_UpdBkf_Empty))

_UpdBkf_Links(Folder, Rules) {
	_UpdBkf_Write(Folder . "\config.toml", "a")
	_UpdBkf_Write(Folder . "\linked\b.toml", "b")
	_UpdBkf_Write(Folder . "\sub\linked\c.toml", "c")
	_UpdBkf_Write(Folder . "\sub\d.toml", "d")
	Files := 0
	IsLink(Path) => RegExMatch(Path, "\\linked$") > 0
	Log := UpdaterLog_Of(() => UpdaterDoubles_With([[FSIsReparsePoint, IsLink]], () => Files := _ConfigBackup_Walk(Folder, Rules)))
	AssertEqual("config.toml sub/d.toml", _UpdBkf_Join(Files))
	AssertEqual("[WARNING] [ConfigBackup] Backup skips '" . Folder . "\linked': a link is never walked.`n"
		. "[WARNING] [ConfigBackup] Backup skips '" . Folder . "\sub\linked': a link is never walked.`n", Log)
}
Test("Settings backup: a link is never followed (config-backup-files)", () => _UpdBkf_With(_UpdBkf_Links))

_UpdBkf_NotSaved(Folder, Rules) {
	_UpdBkf_Write(Folder . "\config.toml", "a")
	Save(Second) => ConfigBackup_Create(Folder, "pre_install", , , Rules, _UpdBkf_Clock(Second))
	Path(Second) => Folder . "\backups\pre-install-20260102-0304" . Format("{:02}", Second)
	Without(Fn, Second) => _UpdBkf_Refusal(() => UpdaterDoubles_With([[Fn, (*) => false]], () => Save(Second)))
	AssertEqual("Configuration backup failed copying 'config.toml' to '" . Path(1) . "\config\config.toml'.",
		Without(FSCopyCreateVerified, 1))
	AssertEqual("Configuration backup failed writing its manifest in '" . Path(2) . "'.", Without(FSWriteCreateDurable, 2))
	AssertEqual("Configuration backup failed verifying its manifest.", Without(FSUtf8ExactMatches, 3))
	AssertFalse(FileExist(Path(1) . "\backup.json"), "a backup cut short has no list")
	AssertFalse(FileExist(Path(2) . "\backup.json"))
	Unreadable(*) {
		throw Error("the disk is busy")
	}
	AssertEqual("Configuration backup failed verifying its manifest.",
		_UpdBkf_Refusal(() => UpdaterDoubles_With([[FSUtf8ExactMatches, Unreadable]], () => Save(4))))
	AssertEqual("the disk is busy",
		_UpdBkf_Refusal(() => UpdaterDoubles_With([[FSListDirectoryStrict, Unreadable]], () => Save(5))))
}
Test("Settings backup: one that is not whole is a failure (config-backup-files)", () => _UpdBkf_With(_UpdBkf_NotSaved))

_UpdBkf_Names(Folder, Rules) {
	Saves := Folder . "\saves"
	DirCreate(Saves)
	Next() => _ConfigBackup_NextId(Saves, "a")
	AssertEqual("a", Next())
	for Name in ["ab", "b-7", "a-", "a-x", "a-07", "a-0", "a-3x", "ab-9"]
		DirCreate(Saves . "\" . Name)
	AssertEqual("a", Next(), "other names leave the first one free")
	DirCreate(Saves . "\A")
	AssertEqual("a-2", Next())
	FileAppend("x", Saves . "\a-4")
	DirCreate(Saves . "\a-2")
	AssertEqual("a-5", Next(), "a file takes a number as a folder does")
	DirDelete(Saves . "\A")
	AssertEqual("a-5", Next(), "and a number once passed is not used again")
	DirCreate(Saves . "\a-9223372036854775807")
	AssertEqual("Configuration backup collision counter cannot be incremented.", _UpdBkf_Refusal(Next))
	DirCreate(Saves . "\a-9223372036854775808")
	AssertEqual("Configuration backup collision counter exceeds the supported Integer range.", _UpdBkf_Refusal(Next))
}
Test("Settings backup: each one has a name of its own (config-backup-files)", () => _UpdBkf_With(_UpdBkf_Names))





; ===================================
; ===================================
; ======= 3/ Finding the last =======
; ===================================
; ===================================

; The stored list with one change is no backup any more.
_UpdBkf_Lists(Folder, Rules) {
	_UpdBkf_Write(Folder . "\a.toml", "a"), _UpdBkf_Write(Folder . "\b.toml", "b")
	Saved := ConfigBackup_Create(Folder, "pre_install", "t", "f", Rules, _UpdBkf_Clock())
	Id := Saved["id"], List := Saved["path"] . "\backup.json"
	Text := FileRead(List, "UTF-8")
	Read(Name := Id) => _ConfigBackup_Load(Folder, Name, Rules)
	Record := Read()
	AssertEqual(Id . " " . Saved["path"] . " pre_install 2026-01-02T03:04:00Z t f a.toml b.toml", Record["id"] . " " . Record["path"]
		. " " . Record["kind"] . " " . Record["created_at"] . " " . Record["tag"] . " " . Record["from_version"] . " "
		. _UpdBkf_Join(Record["files"]))
	Row := '{"root":"config","path":"a.toml"}'
	for Pair in [['"schema_version":1,', ""], ['"schema_version":1,', '"schema_version":2,'], ['"schema_version":1,', '"schema_version":true,'],
		['"id":"' . Id . '",', ""], ['"id":"' . Id, '"id":"x'], ['"kind":"pre_install",', ""], ['"kind":"pre_install"', '"kind":"other"'],
		['"tag":"t",', ""], ['"tag":"t"', '"tag":7'], ['"from_version":"f",', ""], ['"created_at":"2026-01-02T03:04:00Z",', ""],
		["03:04:00Z", "03:04:00"], ["2026-01", "x2026-01"], [Row . ",", '"a",'], [Row, '{"path":"a.toml"}'],
		[Row, '{"root":"other","path":"a.toml"}'], [Row, '{"root":"config"}'], ['"a.toml"', '"../a.toml"'], ['"a.toml"', '"C:/a.toml"'],
		['"a.toml"', '"B.toml"'], ["{", ""], ["]}", '],"x":}']] {
		Changed := StrReplace(Text, Pair[1], Pair[2], true, &Count, 1)
		AssertEqual(1, Count, "case " . A_Index)
		_UpdBkf_Write(List, Changed)
		AssertEqual(0, Read(), "refused, case " . A_Index)
	}
	_UpdBkf_Write(List, RegExReplace(Text, ',"files":.*\]', ""))
	AssertEqual(0, Read(), "without its files")
	_UpdBkf_Write(List, RegExReplace(Text, '"files":.*\]', '"files":{}'))
	AssertEqual(0, Read())
	_UpdBkf_Write(List, "[]")
	AssertEqual(0, Read())
	_UpdBkf_Write(List, Text)
	AssertTrue(IsObject(Read()))
	; A whole list outside the backups folder, or deeper in it, under its own name.
	for Name in ["..", "deep/one"] {
		_UpdBkf_Write(Folder . "\backups\" . StrReplace(Name, "/", "\") . "\backup.json", StrReplace(Text, Id, Name))
		AssertEqual(0, Read(Name), "a backup is one folder of the backups: " . Name)
	}
	_UpdBkf_Write(Folder . "\backups\in\" . Id . "\backup.json", Text)
	for Name in ["", "..", "in/" . Id, "in\" . Id, 7, "missing"]
		AssertEqual(0, Read(Name), "no backup is named so, case " . A_Index)
}
Test("Settings backup: a damaged list is no backup (config-backup-files)", () => _UpdBkf_With(_UpdBkf_Lists))

_UpdBkf_Newest(Folder, Rules) {
	Last(Kind := "pre_install") => ConfigBackup_Latest(Folder, Kind, Rules)
	AssertEqual(0, Last(), "no backup yet")
	_UpdBkf_Write(Folder . "\a.toml", "a"), _UpdBkf_Write(Folder . "\b.toml", "b")
	Save(Kind, Second) => ConfigBackup_Create(Folder, Kind, , , Rules, _UpdBkf_Clock(Second))
	First := Save("pre_install", 1), Third := Save("pre_install", 3), Second := Save("pre_install", 2)
	Undo := Save("pre_restore", 9)
	AssertEqual(Third["id"], Last()["id"])
	AssertEqual(Undo["id"], Last("pre_restore")["id"])
	AssertEqual(Third["id"], ConfigBackup_Latest(Folder, "pre_install")["id"])
	; A later one, in a folder of a kind's name only in part.
	for Name in ["mine", "pre-installed"] {
		Later := StrReplace(StrReplace(FileRead(Third["path"] . "\backup.json", "UTF-8"), Third["id"], Name), "T03:", "T09:")
		_UpdBkf_Write(Folder . "\backups\" . Name . "\backup.json", Later)
		for File in Third["files"]
			_UpdBkf_Write(Folder . "\backups\" . Name . "\config\" . File, "x")
		AssertEqual(Third["id"], Last()["id"], "a folder that is not named as a backup: " . Name)
	}
	; A folder of one kind whose list says the other.
	List := FileRead(Third["path"] . "\backup.json", "UTF-8")
	_UpdBkf_Write(Third["path"] . "\backup.json", StrReplace(List, '"kind":"pre_install"', '"kind":"pre_restore"'))
	AssertEqual(Second["id"], Last()["id"])
	AssertEqual(Undo["id"], Last("pre_restore")["id"])
	FileDelete(Second["path"] . "\config\b.toml")
	AssertEqual(First["id"], Last()["id"], "a backup without all its files is passed over")
	FileDelete(First["path"] . "\config\a.toml")
	AssertEqual(0, Last())
	_UpdBkf_Write(Third["path"] . "\backup.json", List)
	AssertEqual(Third["id"], Last()["id"])
	; A tag puts an older one after it in the folder's order.
	Other := ConfigBackup_Create(Folder, "pre_install", "z", , Rules, () => Map("stamp", "20260102-030409", "iso", "2025-01-02T03:04:09Z"))
	AssertEqual(Third["id"], Last()["id"], "the date decides, not the name of " . Other["id"])
}
Test("Settings backup: the newest whole one is offered (config-backup-files)", () => _UpdBkf_With(_UpdBkf_Newest))





; ===============================
; ===============================
; ======= 4/ Putting back =======
; ===============================
; ===============================

; Runs Fn while each file is put back by a plain copy, the native replacement
; having its own tests; Held is the one file another program keeps open.
; @param CutAt {Integer} The replacement a power cut stops, 0 for none.
_UpdBkf_Replacing(Folder, Fn, Held := "", CutAt := 0) {
	Calls := 0
	Replace(This, Source, Root, Relative, &Detail) {
		Calls += 1
		if Calls == CutAt
			throw Error("power cut")
		AssertEqual(Folder, Root)
		if Relative == Held {
			Detail := "another program holds it"
			return false
		}
		_UpdBkf_Write(Root . "\" . StrReplace(Relative, "/", "\"), FileRead(Source, "UTF-8"))
		return true
	}
	; Named parameters: a list of arguments would lose the variable of the reason.
	FSCopyReplaceAtomic.DefineProp("Call", {Call: Replace})
	try return Fn.Call()
	catch Error as Err {
		if !(Err.Message == "power cut")
			throw Err
	} finally FSCopyReplaceAtomic.DeleteProp("Call")
}

; The settings under Folder, without its backups.
_UpdBkf_Image(Folder) {
	Image := ""
	loop files Folder . "\*", "FR" {
		if !InStr(A_LoopFileFullPath, "\backups\")
			Image .= SubStr(A_LoopFileFullPath, StrLen(Folder) + 2) . "=" . FileRead(A_LoopFileFullPath, "UTF-8") . " "
	}
	return Image
}

_UpdBkf_Dies(*) {
	throw Error("power cut")
}

; Runs Body with a file function that stops the program.
_UpdBkf_Stopped(Victim, Body) => UpdaterDoubles_With([[Victim, _UpdBkf_Dies]], Body)

; Stops Bring at a file (0: elsewhere), then starts the program again.
_UpdBkf_CutThenStart(Folder, Rules, Bring, CutAt) {
	Marker := Folder . "\backups\" . Rules["unfinished"]
	UpdaterLog_Of(() => _UpdBkf_Replacing(Folder, Bring, , CutAt))
	if CutAt
		AssertTrue(FileExist(Marker) != "", "cut at file " . CutAt)
	UpdaterLog_Of(() => _UpdBkf_Replacing(Folder, () => ConfigBackup_Recover(Folder, Rules)))
	AssertFalse(FileExist(Marker) || ConfigBackup_Recover(Folder, Rules), "the next start has nothing to undo")
}

_UpdBkf_Untouched(Folder, Rules) => UpdaterLog_Of(() => AssertFalse(ConfigBackup_Recover(Folder, Rules)))

; A restore that stops in the middle (power, disk) leaves either all the old settings or all the new ones.
_UpdBkf_Cut(Folder, Rules) {
	SplitPath(Folder, , &Root), Work := Root . "\work", Marker := Folder . "\backups\" . Rules["unfinished"]
	Prepare() {
		DirDelete(Folder, true)
		for Name in ["a.toml", "b.toml", "same\only.toml"]
			_UpdBkf_Write(Folder . "\" . Name, "old")
		for Name in ["a.toml", "b.toml", "new\c.toml", "z.toml"]
			_UpdBkf_Write(Work . "\" . Name, "new")
	}
	Bring() => ConfigBackup_BringIn(Folder, Work, Rules, _UpdBkf_Clock())
	Prepare(), Old := _UpdBkf_Image(Folder)
	AssertTrue(_UpdBkf_Replacing(Folder, Bring)["ok"])
	New := _UpdBkf_Image(Folder)
	AssertTrue(New != Old && !FileExist(Marker))
	; Stops before the marker, at each file, and before the marker goes away
	Stops := [[FSWriteDurable, 0]]
	loop 4
		Stops.Push([0, A_Index])
	Stops.Push([FSDeleteStrict, 0])
	for Stop in Stops {
		Prepare()
		_UpdBkf_CutThenStart(Folder, Rules, Stop[1] ? _UpdBkf_Stopped.Bind(Stop[1], Bring) : Bring, Stop[2])
		AssertEqual(Old, _UpdBkf_Image(Folder), "cut " . A_Index)
	}
	; A file the disk refuses: the others are put back at once
	Prepare(), Result := 0
	UpdaterLog_Of(() => _UpdBkf_Replacing(Folder, () => Result := Bring(), "b.toml"))
	AssertEqual("write " . Old, Result["reason"] . " " . _UpdBkf_Image(Folder))
	AssertFalse(FileExist(Marker))
	; A marker nobody can trust touches nothing
	Id := ConfigBackup_Create(Folder, "pre_restore", , , Rules, _UpdBkf_Clock(9))["id"]
	_UpdBkf_Write(Folder . "\a.toml", "changed"), Kept := _UpdBkf_Image(Folder)
	for Text in ["text", '{"schema_version":2,"pre":"' . Id . '","added":[]}', '{"schema_version":1,"pre":"' . Id . '","added":["../x"]}',
		'{"schema_version":1,"pre":"' . Id . '"}', '{"schema_version":1,"pre":"gone","added":[]}'] {
		_UpdBkf_Write(Marker, Text)
		_UpdBkf_Untouched(Folder, Rules)
		AssertEqual(Kept, _UpdBkf_Image(Folder), Text)
	}
	_UpdBkf_Write(Marker, '{"schema_version":1,"pre":"' . Id . '","added":[]}')
	AssertTrue(_UpdBkf_Replacing(Folder, () => ConfigBackup_Recover(Folder, Rules)))
	AssertEqual(Old, _UpdBkf_Image(Folder))
	_UpdBkf_Told()
	; It is told once, and a notice that cannot show is logged
	_UpdBkf_Write(Marker, '{"schema_version":1,"pre":"' . Id . '","added":[]}')
	AssertTrue(_UpdBkf_Replacing(Folder, () => ConfigBackup_Recover(Folder, Rules)))
	AssertContains(UpdaterLog_Of(() => ConfigBackup_TellUndone(_UpdBkf_Dies)), "was not shown: power cut.")
}
_UpdBkf_Told() {
	Told := []
	loop 2
		ConfigBackup_TellUndone((Message, Options) => Told.Push(Options["level"] . " " . Message))
	AssertEqual(1, Told.Length)
	AssertEqual("warning " . t("dialog.backup.restore_undone"), Told[1])
}
Test("Settings backup: a restore cut in the middle leaves all the old settings (config-cut)", () => _UpdBkf_With(_UpdBkf_Cut))

_UpdBkf_Restored(Folder, Rules) {
	_UpdBkf_Write(Folder . "\config.toml", "old"), _UpdBkf_Write(Folder . "\sub\a.toml", "old a")
	Saved := ConfigBackup_Create(Folder, "pre_install", "t", "1.0", Rules, _UpdBkf_Clock(1))
	_UpdBkf_Write(Folder . "\config.toml", "new"), _UpdBkf_Write(Folder . "\later.toml", "later")
	FileDelete(Folder . "\sub\a.toml")
	Result := 0
	Log(Id := Saved["id"], Second := 2) => UpdaterLog_Of(() => Result := ConfigBackup_Restore(Folder, Id, Rules, _UpdBkf_Clock(Second)))
	Start := "[START] [ConfigBackup] Restoring the configuration backup " . Saved["id"] . "…`n"
	Text := _UpdBkf_Replacing(Folder, () => Log())
	AssertEqual(Start, SubStr(Text, 1, StrLen(Start)))
	AssertContains(Text, "[SUCCESS] [ConfigBackup] Configuration restored from " . Saved["path"] . " (2 file(s)).`n")
	AssertTrue(Result["ok"])
	AssertEqual("", Result["reason"])
	AssertEqual("old|old a|later", FileRead(Folder . "\config.toml") . "|" . FileRead(Folder . "\sub\a.toml") . "|"
		. FileRead(Folder . "\later.toml"), "a file made since then stays")
	Undo := Result["pre"]
	AssertEqual("pre-restore-20260102-030402 pre_restore 1.0", Undo["id"] . " " . Undo["kind"] . " " . Undo["from_version"])
	AssertEqual("", Undo["tag"])
	AssertEqual("new", FileRead(Undo["path"] . "\config\config.toml"), "what was replaced can be put back too")
	AssertEqual(StrReplace(Start, Saved["id"], "x") . "[ERROR] [ConfigBackup] Restore refused: backup 'x' is incomplete or invalid.`n",
		Log("x"))
	AssertEqual(false, Result["ok"])
	AssertEqual("missing", Result["reason"])
	AssertEqual(0, Result["pre"])
	FileDelete(Saved["path"] . "\config\sub\a.toml")
	_UpdBkf_Write(Folder . "\config.toml", "newer")
	AssertEqual(Start . "[ERROR] [ConfigBackup] Restore refused: 'sub/a.toml' is missing from the backup.`n", Log(, 3))
	AssertEqual(false, Result["ok"])
	AssertEqual("missing", Result["reason"])
	AssertEqual(0, Result["pre"])
	AssertEqual("newer", FileRead(Folder . "\config.toml"), "nothing is replaced by half a backup")
	AssertFalse(DirExist(Folder . "\backups\pre-restore-20260102-030403"))
}
Test("Settings backup: putting one back saves the current settings first (config-backup-files)",
	() => _UpdBkf_With(_UpdBkf_Restored))

; The widgets of the desktop are in the store of the computer, not in the settings folder.
_UpdBkf_WidgetsKept(Folder, Rules) {
	_UpdBkf_Write(Folder . "\config.toml", "a")
	Store := Map("desktop_widgets", "ergopti-widgets`n1`té`n"), IsRefused := false
	ReadStore(Key) => { Ok: true, Value: Store.Get(Key, "") }
	WriteStore(Key, Value) {
		if IsRefused
			return false
		Store[Key] := Value
		return true
	}
	Doubles := [[ST_ReadExact, ReadStore], [ST_Set, WriteStore]]
	UpdaterDoubles_With(Doubles, () => _UpdBkf_Replacing(Folder, Play))
	Play() {
		Kept := Store["desktop_widgets"]
		Record := ConfigBackup_Create(Folder, "pre_install", , , Rules, _UpdBkf_Clock())
		Copy := Record["path"] . "\desktop_widgets\desktop_widgets.txt"
		AssertEqual(Kept, FileRead(Copy, "UTF-8"))
		AssertContains(FileRead(Record["path"] . "\backup.json", "UTF-8"),
			'{"root":"desktop_widgets","path":"desktop_widgets.txt"}')
		Store["desktop_widgets"] := "others"
		AssertEqual(Record["id"], ConfigBackup_Latest(Folder, "pre_install", Rules)["id"])
		AssertTrue(ConfigBackup_Restore(Folder, Record["id"], Rules, _UpdBkf_Clock(1))["ok"])
		AssertEqual(Kept, Store["desktop_widgets"], "the widgets of the backup are back")
		IsRefused := true
		AssertEqual("write", ConfigBackup_Restore(Folder, Record["id"], Rules, _UpdBkf_Clock(2))["reason"])
		FileDelete(Copy)
		AssertEqual(0, ConfigBackup_Latest(Folder, "pre_install", Rules), "a backup that lost them is not whole")
		AssertEqual("missing", ConfigBackup_Restore(Folder, Record["id"], Rules, _UpdBkf_Clock(3))["reason"])
	}
}
Test("Settings backup: the widgets of the desktop are saved and put back (config-backup-files)", () => _UpdBkf_With(_UpdBkf_WidgetsKept))

_UpdBkf_NotRestored(Folder, Rules) {
	_UpdBkf_Write(Folder . "\a.toml", "old a"), _UpdBkf_Write(Folder . "\b.toml", "old b")
	Saved := ConfigBackup_Create(Folder, "pre_install", , , Rules, _UpdBkf_Clock(1))
	_UpdBkf_Write(Folder . "\a.toml", "new a"), _UpdBkf_Write(Folder . "\b.toml", "new b")
	Result := 0
	Log(Second) => UpdaterLog_Of(() => Result := ConfigBackup_Restore(Folder, Saved["id"], Rules, _UpdBkf_Clock(Second)))
	Full(*) {
		throw Error("the disk is full")
	}
	Text := UpdaterDoubles_With([[FSWriteCreateDurable, Full]], () => Log(2))
	AssertContains(Text, "[ERROR] [ConfigBackup] Restore refused: the current configuration could not be backed up (the disk is full).`n")
	AssertEqual(false, Result["ok"])
	AssertEqual("backup", Result["reason"])
	AssertEqual(0, Result["pre"])
	AssertEqual("new a", FileRead(Folder . "\a.toml"), "nothing is replaced without a way back")
	Text := _UpdBkf_Replacing(Folder, () => Log(3), "b.toml")
	Undo := Folder . "\backups\pre-restore-20260102-030403"
	AssertContains(Text, "[ERROR] [ConfigBackup] Restore failed writing 'b.toml': another program holds it; the replaced "
		. "configuration is in " . Undo . ".`n")
	AssertEqual(false, Result["ok"])
	AssertEqual("write", Result["reason"])
	AssertEqual(Undo, Result["pre"]["path"])
	AssertEqual("new a|new b", FileRead(Folder . "\a.toml") . "|" . FileRead(Folder . "\b.toml"), "nothing is half restored")
	AssertEqual("new a", FileRead(Undo . "\config\a.toml"))
}
Test("Settings backup: one that cannot be put back says where the settings are (config-backup-files)",
	() => _UpdBkf_With(_UpdBkf_NotRestored))
