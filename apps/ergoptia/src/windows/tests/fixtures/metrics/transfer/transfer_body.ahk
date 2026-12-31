; tests/fixtures/metrics/transfer/transfer_body.ahk

; ==============================================================================
; MODULE: Backup File Child
; DESCRIPTION:
; A person's settings, words and statistics go from one computer to another in one sealed
; file: what is in it, what comes back, and what a damaged or refused step leaves.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include transfer_doubles.ahk





; =======================
; =======================
; ======= 1/ Save =======
; =======================
; =======================

; The old computer, with two devices and an open vault: {code, folder}.
Old() {
	Folder := Computer("old")
	Device(Folder, "own", "-- own`n"), Device(Folder, "second", "-- second é`n")
	Code := KL_Vault_Create()
	Logs()
	return {code: Code, folder: Folder}
}

global SECRET := "a long password"

Saved(Folder, Path, Password := SECRET) {
	Result := Backup_Save(Folder, Map("path", Path, "password", Password, "statistics", true), BackupDriver(), &Reason)
	return (Result is Map ? Result["computers"] : "") . " " . Reason
}

Case_Save() {
	From := Old(), Path := HOME . "\out.backup", Reason := "stale"
	Put(Path, "older file")
	Same("2 ", Saved(From.folder, Path))
	Same("settings of " . HOME . "\config\, enter, leave, run tar.exe|-czf files.tar.gz -C files words.txt by_device settings Hide",
		StrReplace(StrReplace(Calls(), "by_device settings words.txt", "words.txt by_device settings"), "settings by_device words.txt", "words.txt by_device settings"))
	Same("success Backup Backup written: ", SubStr(Logs(), 1, 31))
	Same("", Below(HOME . "\local"), "the work folder is gone")
	Same("no file", Read(Path . ".part"))
	Text := FileRead(Path, "CP28591")
	Same(BACKUP_FAMILY . BACKUP_VERSION . "`npassword:", SubStr(Text, 1, StrLen(BACKUP_FAMILY . BACKUP_VERSION . "`npassword:")))
	Same(true, InStr(Text, "`n" . KL_Vault_TransferText()) > 0)
	Opened := Backup_Open(Path, SECRET, &Reason), Note := Opened["note"]
	Same(FileGetSize(Path) - Opened["start"] . " 2 2.0.0", Note["bytes"] . " " . Note["computers"] . " " . Note["app_version"])
	Same("Salted__", SubStr(Text, Opened["start"] + 1, 8))
}

Case_SaveRefused() {
	Folder := Computer("old"), Path := HOME . "\out.backup"
	RefusesSave(Expected, Line) {
		Same(" " . Expected, Saved(Folder, Path))
		Same("error Keystats Backup refused (" . Expected . "): " . Line . ".", Logs())
		Same("no file ", Read(Path) . " " . Below(HOME . "\local"))
	}
	RefusesSave("vault-locked", "vault-locked")
	KL_Vault_Create(), Logs()
	Device(Folder, "own", "-- own`n")
	Child.answers["tar"] := 3
	RefusesSave("failed", "tar.exe exited with code 3")
	Child.answers.Delete("tar")
	Child.answers["enter"] := 0
	RefusesSave("failed", "the journal is busy")
	Child.answers.Delete("enter")
	Put(Path, "older file")
	Held := FileOpen(Path, "r-wd")
	try Same(" failed", Saved(Folder, Path))
	finally Held.Close()
	Same("error Keystats Backup refused (failed): ", SubStr(Logs(), 1, 40))
	Same("older file no file", Read(Path) . " " . Read(Path . ".part"), "the file that was there stays, the unfinished one does not")
}

Case_Devices() {
	Folder := Computer("old")
	for Id in ["a", "Z9._-z", "b"]
		Device(Folder, Id, "12345")
	Device(Folder, "-x", "1"), Device(Folder, "_x", "1")
	Put(Folder . "\by_device\ledger\data.sql", "1"), Put(Folder . "\by_device\named\device.json", "1"), Put(Folder . "\by_device\file", "1")
	Text := ""
	for Entry in KL_Transfer_Devices(Folder)
		Text .= Entry["id"] . " " . Entry["bytes"] . " " . (Entry["folder"] == Folder . "\by_device\" . Entry["id"]) . ", "
	Same("a 5 1, b 5 1, Z9._-z 5 1, ", Sorted(Text))
	Same("enter, leave", Calls())
	for Row in [["a", 1], ["0", 1], ["a.b", 1], [Repeat("a", 128), 1], [Repeat("a", 129), 0], ["", 0], [5, 0], [".a", 0], ["a.", 0], ["a..b", 0],
		["a/b", 0], ["a\b", 0], ["a b", 0], ["a`n", 0]]
		Same(Row[2], KL_Transfer_IsDeviceFolder(Row[1]) ? 1 : 0, "name " . A_Index)
}

Sorted(Text) => StrReplace(Sort(StrReplace(Text, ", ", "`n")), "`n", ", ")

Repeat(Letter, Count) {
	Text := ""
	loop Count
		Text .= Letter
	return Text
}





; ==========================
; ==========================
; ======= 2/ Restore =======
; ==========================
; ==========================

; "added kept words reason" of a restore, or the reason.
Restored(Folder, Opened) {
	Result := Backup_Restore(Folder, Opened, BackupDriver(), &Reason)
	return Result is Map ? Result["computers"]["added"] . " " . Result["computers"]["kept"] . " "
		. (IsObject(Result["words"]) ? Result["words"].Added : "none") . " " . Reason : Reason
}

Case_Restore() {
	From := Old(), Path := HOME . "\out.backup", Reason := ""
	Row := KL_Vault_SealText("typed")
	Saved(From.folder, Path)
	Folder := Computer("new")
	Device(Folder, "second", "-- mine`n")
	Put(Folder . "\.own.importing\left", "from a stop")
	Opened := Backup_Open(Path, SECRET, &Reason)
	Same("1 1 7 ", Restored(Folder, Opened))
	Same("run tar.exe|-xzf files.tar.gz -C files Hide, words ergoptique, settings to " . HOME . "\config\ a = 1 code:", Calls(), "the settings come last")
	Same("success Keystats Statistics imported: 1 computer(s) added, 1 already there., success Backup Backup restored: 1 computer(s) added.", Logs())
	Same("-- own`n -- mine`n", Read(Folder . "\by_device\own\data.sql") . " " . Read(Folder . "\by_device\second\data.sql"))
	Same('{"device_id":"own","host_signature":"transferred:host"}`n', Read(Folder . "\by_device\own\device.json"))
	Same("vault.key by_device\own\data.sql by_device\own\device.json by_device\second\data.sql by_device\second\device.json", Below(Folder),
		"nothing unfinished is left")
	Same("", Below(HOME . "\local"))
	Same("unlocked", KL_VAULT_State)
	Same("typed", _KL_Vault_OpenText(KL_VAULT_FolderKey, Row, &Reason))
	Same("0 2 7 ", Restored(Folder, Opened))
	Child.answers["words refusal"] := "newer"
	Same("newer", Restored(Folder, Opened))
	Child.answers.Delete("words refusal"), Child.answers["settings"] := false
	Same("settings-failed", Restored(Folder, Opened))
}

; An archive says where it writes and what before anything of it is written.
Case_Escaping() {
	From := Old(), Path := HOME . "\out.backup"
	Saved(From.folder, Path)
	Folder := Computer("new"), Opened := Backup_Open(Path, SECRET)
	Refused(Answer, Value, Reason := "damaged") {
		Calls(), Child.answers[Answer] := Value
		Same(Reason . "  ", Restored(Folder, Opened) . " " . Below(Folder) . " " . Calls(), Value)
		Child.answers.Delete(Answer)
	}
	for Entry in ["../a", "a/../../b", "a/..", "..\a", "a\..\b", "/a", "\a", "\\pc\a", "C:\a", "c:a"]
		Refused("entries", "a/`n" . Entry)
	for Kind in ["lrwx a -> /b", "hrw- a link to b", "prw- a", "crw- a"]
		Refused("kinds", "drwx a/`n" . Kind)
	Refused("listing", 1, "failed")
	Child.answers["code"] := Map("code", true, "elsewhere", [], "launchers", 2)
	Back := Backup_Restore(Folder, Opened, BackupDriver(), &Reason)
	Same("1 2  run tar.exe|-xzf files.tar.gz -C files Hide", Back.Count . " " . Back["asks_code"]["launchers"] . " " . Below(Folder) . " " . Calls(), "nothing changes before the answer about the code")
	Same("", Below(HOME . "\local"), "nothing stays unpacked while someone thinks")
	Child.answers.Delete("code")
	Same("2 0 7 ", Restored(Folder, Opened))
}

; What a restore of these files answers, and what it leaves.
Holding(Files) {
	Reset()
	From := Old(), Path := HOME . "\out.backup"
	Saved(From.folder, Path)
	Folder := Computer("new"), Opened := Backup_Open(Path, SECRET), Note := Opened["note"]
	; The same payload, holding other files
	Put(HOME . "\payload.json", KL_JsonEncode(Files))
	_KL_Transfer_Encrypt(HOME . "\payload.json", HOME . "\payload", Note["password"])
	Opened["path"] := HOME . "\payload", Opened["start"] := 0, Note["bytes"] := FileGetSize(HOME . "\payload")
	Note["sha256"] := KL_Vault_Hex(CryptoSha256File(HOME . "\payload", 0, KL_TRANSFER_SLICE_BYTES))
	Logs()
	Answer := Restored(Folder, Opened)
	return (Answer == "1 0 none " ? "1 " : " " . Answer) . " " . Below(Folder)
}

Case_RestoreOther() {
	Json := '{"host_signature":5}'
	Same("1  vault.key by_device\a\data.sql by_device\a\device.json", Holding(Map("by_device\a\data.sql", "x", "by_device\a\device.json", Json,
		"by_device\b\data.sql", "x", "by_device\c\device.json", Json)), "a folder without both files is left out")
	Same('{"host_signature":"transferred:"}`n', Read(HOME . "\new\metrics\by_device\a\device.json"))
	Same(" nothing-to-transfer ", Holding(Map("by_device\b\data.sql", "x")))
	Same(" damaged ", Holding(Map("by_device\-x\data.sql", "x", "by_device\-x\device.json", Json)))
	Same(" damaged ", Holding(Map("by_device\a\data.sql", "x", "by_device\a\device.json", "[]")))
	Same(" failed ", Holding(Map("by_device\a\data.sql", "x", "by_device\a\device.json", "{")))
	Same("1  vault.key by_device\a\data.sql by_device\a\device.json",
		Holding(Map("by_device\a\data.sql", "x", "by_device\a\device.json", '{"host_signature":"transferred:host"}')))
	Same('{"host_signature":"transferred:host"}`n', Read(HOME . "\new\metrics\by_device\a\device.json"), "a second restore adds no second mark")
}

Case_RestoreRefused() {
	From := Old(), Path := HOME . "\out.backup"
	Saved(From.folder, Path)
	Folder := Computer("new"), Opened := Backup_Open(Path, SECRET), Note := Opened["note"]
	for Name, Wrong in Map("bytes", Note["bytes"] + 1, "sha256", StrReplace(Note["sha256"], SubStr(Note["sha256"], 1, 1), "g")) {
		Right := Note[Name], Note[Name] := Wrong
		Same("damaged ", Restored(Folder, Opened) . " " . Below(Folder))
		Note[Name] := Right
	}
	_KL_Vault_Lock("needs-recovery")
	Same("locked ", Restored(Folder, Opened) . " " . Below(Folder), "no file comes in before its key")
}





; ==========================
; ==========================
; ======= 3/ Payload =======
; ==========================
; ==========================

Case_Payload() {
	global KL_TRANSFER_SLICE_BYTES
	Slice := KL_TRANSFER_SLICE_BYTES
	KL_TRANSFER_SLICE_BYTES := 32
	try {
		for Size in [0, 1, 15, 16, 17, 31, 32, 33, 64, 100] {
			Put(HOME . "\plain", Repeat("p", Size))
			_KL_Transfer_Encrypt(HOME . "\plain", HOME . "\sealed", "pass")
			Same(16 + (Size // 16 + 1) * 16, FileGetSize(HOME . "\sealed"), "size " . Size)
			Bytes := FileRead(HOME . "\sealed", "RAW"), Moved := FileOpen(HOME . "\moved", "w")
			Moved.RawWrite(_KL_Vault_Utf8("before")), Moved.RawWrite(Bytes), Moved.Close()
			_KL_Transfer_Decrypt(HOME . "\moved", 6, HOME . "\again", "pass")
			Same(Repeat("p", Size), Read(HOME . "\again"), "size " . Size)
		}
		; A salt of its own: under a drawn one, another key passes for the right one now and then
		Salt := "saltsalt", Fixed := FileOpen(HOME . "\fixed", "w")
		Fixed.RawWrite(_KL_Vault_Utf8(KL_TRANSFER_SALT_MARK . Salt))
		_KL_Transfer_Cipher(HOME . "\plain", 0, Fixed, _KL_Transfer_Derive("pass", _KL_Vault_Utf8(Salt)), true), Fixed.Close()
		_KL_Transfer_Decrypt(HOME . "\fixed", 0, HOME . "\again", "pass")
		Same(Repeat("p", 100), Read(HOME . "\again"))
		Same("AES refused", Told(() => _KL_Transfer_Decrypt(HOME . "\fixed", 0, HOME . "\again", "other")))
		Same("the payload has no salt", Told(() => _KL_Transfer_Decrypt(HOME . "\moved", 5, HOME . "\again", "pass")))
		Same("the payload has no salt", Told(() => _KL_Transfer_Decrypt(HOME . "\plain", 90, HOME . "\again", "pass")))
	} finally KL_TRANSFER_SLICE_BYTES := Slice
	Derived := _KL_Transfer_Derive("pass", _KL_Vault_Utf8("salt"))
	Same("'" . HOME . "\plain' ended early", Told(() => _KL_Transfer_Cipher(HOME . "\plain", -1, 0, Derived, true)))
	Failure := 0
	try _KL_Transfer_Cipher(HOME . "\plain", 0, {RawWrite: (*) => 0}, Derived, true)
	catch OSError as Err
		Failure := Err
	Same("short write", Failure.Extra)
	Derived := _KL_Transfer_Derive("password", _KL_Vault_Utf8("saltsalt"))
	Same("32 16", Derived[1].Size . " " . Derived[2].Size)
}

Child_RunCases(Reset, Case_Save, Case_SaveRefused, Case_Devices, Case_Restore, Case_Escaping, Case_RestoreOther, Case_RestoreRefused, Case_Payload)
