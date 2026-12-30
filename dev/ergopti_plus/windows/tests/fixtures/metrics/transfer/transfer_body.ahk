; tests/fixtures/metrics/transfer/transfer_body.ahk

; ==============================================================================
; MODULE: Statistics Transfer Child
; DESCRIPTION:
; A person's statistics go from one computer to another in one sealed file: what is
; in it, what comes back, and what a damaged or refused step leaves.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include transfer_doubles.ahk





; =========================
; =========================
; ======= 1/ Export =======
; =========================
; =========================

; The old computer, with two devices and an open vault: {code, folder}.
Old() {
	Folder := Computer("old")
	Device(Folder, "own", "-- own`n"), Device(Folder, "second", "-- second é`n")
	Code := KL_Vault_Create()
	Logs()
	return {code: Code, folder: Folder}
}

Case_Export() {
	From := Old(), Path := HOME . "\out.stats", Reason := "stale"
	Put(Path, "older file")
	Same(2, KL_Transfer_Export(From.folder, Path, &Reason))
	Same("", Reason)
	Same("enter, leave, run tar.exe|-czf files.tar.gz -C files by_device Hide", Calls())
	Same("success Keystats Statistics of 2 computer(s) exported.", Logs())
	Same("", Below(HOME . "\local"), "the work folder is gone")
	Same("no file", Read(Path . ".part"))
	Text := FileRead(Path, "CP28591")
	Same(KL_TRANSFER_HEADER . "`n" . KL_Vault_TransferText() . "payload:", SubStr(Text, 1, StrLen(KL_TRANSFER_HEADER . "`n" . KL_Vault_TransferText() . "payload:")))
	Opened := KL_Transfer_Open(Path, From.code, &Reason)
	Same("6 " . Path . " 1 ", Opened.Count . " " . Opened["path"] . " " . (Opened["start"] == InStr(Text, "`n`n") + 1) . " " . Reason)
	Same(FileGetSize(Path) - Opened["start"], Opened["bytes"])
	Same("Salted__", SubStr(Text, Opened["start"] + 1, 8))
}

Case_ExportRefused() {
	Folder := Computer("old"), Path := HOME . "\out.stats", Reason := ""
	RefusesExport(Expected, Line) {
		Same("", KL_Transfer_Export(Folder, Path, &Reason))
		Same(Expected . " error Keystats Statistics transfer refused (" . Expected . "): " . Line . ".", Reason . " " . Logs())
		Same("no file ", Read(Path) . " " . Below(HOME . "\local"))
	}
	RefusesExport("locked", "locked")
	KL_Vault_Create(), Logs()
	RefusesExport("nothing-to-transfer", "nothing-to-transfer")
	Device(Folder, "own", "-- own`n")
	Child.answers["tar"] := 3
	RefusesExport("failed", "tar.exe exited with code 3")
	Child.answers.Delete("tar")
	Child.answers["after tar"] := () => _KL_Vault_Lock("needs-recovery")
	RefusesExport("locked", "locked")
	Child.answers.Delete("after tar")
	KL_Vault_Load(), Logs()
	Child.answers["enter"] := 0
	RefusesExport("failed", "the journal is busy")
	Child.answers.Delete("enter")
	Put(Path, "older file")
	Held := FileOpen(Path, "r-wd")
	try Same("", KL_Transfer_Export(Folder, Path, &Reason))
	finally Held.Close()
	Same("failed", Reason)
	Same("error Keystats Statistics transfer refused (failed): ", SubStr(Logs(), 1, 53))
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





; =========================
; =========================
; ======= 2/ Import =======
; =========================
; =========================

Case_Import() {
	From := Old(), Path := HOME . "\out.stats", Reason := ""
	Row := KL_Vault_SealText("typed")
	KL_Transfer_Export(From.folder, Path)
	Folder := Computer("new")
	Device(Folder, "second", "-- mine`n")
	Put(Folder . "\.own.importing\left", "from a stop")
	Opened := KL_Transfer_Open(Path, From.code, &Reason)
	Result := KL_Transfer_Import(Folder, Opened, &Reason)
	Same("2 1 1 ", Result.Count . " " . Result["added"] . " " . Result["kept"] . " " . Reason)
	Same("run tar.exe|-xzf files.tar.gz -C files Hide", Calls())
	Same("success Keystats Statistics imported: 1 computer(s) added, 1 already there.", Logs())
	Same("-- own`n -- mine`n", Read(Folder . "\by_device\own\data.sql") . " " . Read(Folder . "\by_device\second\data.sql"))
	Same('{"device_id":"own","host_signature":"transferred:host"}`n', Read(Folder . "\by_device\own\device.json"))
	Same("vault.key by_device\own\data.sql by_device\own\device.json by_device\second\data.sql by_device\second\device.json", Below(Folder),
		"nothing unfinished is left")
	Same("", Below(HOME . "\local"))
	Same("unlocked", KL_VAULT_State)
	Same("typed", _KL_Vault_OpenText(KL_VAULT_FolderKey, Row, &Reason))
	Result := KL_Transfer_Import(Folder, Opened, &Reason)
	Same("0 2", Result["added"] . " " . Result["kept"])
}

; What an import of these files answers, and what it leaves.
Imported(Files) {
	Reset()
	From := Old(), Path := HOME . "\out.stats", Reason := ""
	KL_Transfer_Export(From.folder, Path)
	Folder := Computer("new"), Opened := KL_Transfer_Open(Path, From.code)
	; The same payload, holding other files
	Put(HOME . "\payload.json", KL_JsonEncode(Files))
	_KL_Transfer_Encrypt(HOME . "\payload.json", HOME . "\payload", Opened["password"])
	Opened["path"] := HOME . "\payload", Opened["start"] := 0, Opened["bytes"] := FileGetSize(HOME . "\payload")
	Opened["sha256"] := KL_Vault_Hex(CryptoSha256File(HOME . "\payload", 0, KL_TRANSFER_SLICE_BYTES))
	Logs()
	Result := KL_Transfer_Import(Folder, Opened, &Reason)
	return (Result is Map ? Result["added"] : "") . " " . Reason . " " . Below(Folder)
}

Case_ImportOther() {
	Json := '{"host_signature":5}'
	Same("1  vault.key by_device\a\data.sql by_device\a\device.json", Imported(Map("by_device\a\data.sql", "x", "by_device\a\device.json", Json,
		"by_device\b\data.sql", "x", "by_device\c\device.json", Json)), "a folder without both files is left out")
	Same('{"host_signature":"transferred:"}`n', Read(HOME . "\new\metrics\by_device\a\device.json"))
	Same(" nothing-to-transfer ", Imported(Map("by_device\b\data.sql", "x")))
	Same(" damaged ", Imported(Map("by_device\-x\data.sql", "x", "by_device\-x\device.json", Json)))
	Same(" damaged ", Imported(Map("by_device\a\data.sql", "x", "by_device\a\device.json", "[]")))
	Same(" failed ", Imported(Map("by_device\a\data.sql", "x", "by_device\a\device.json", "{")))
	Same("1  vault.key by_device\a\data.sql by_device\a\device.json",
		Imported(Map("by_device\a\data.sql", "x", "by_device\a\device.json", '{"host_signature":"transferred:host"}')))
	Same('{"host_signature":"transferred:host"}`n', Read(HOME . "\new\metrics\by_device\a\device.json"), "a second transfer adds no second mark")
}

Case_ImportRefused() {
	From := Old(), Path := HOME . "\out.stats", Reason := ""
	KL_Transfer_Export(From.folder, Path)
	Folder := Computer("new"), Opened := KL_Transfer_Open(Path, From.code)
	for Name, Wrong in Map("bytes", Opened["bytes"] + 1, "sha256", StrReplace(Opened["sha256"], SubStr(Opened["sha256"], 1, 1), "g")) {
		Right := Opened[Name], Opened[Name] := Wrong
		Same("", KL_Transfer_Import(Folder, Opened, &Reason))
		Same("damaged ", Reason . " " . Below(Folder))
		Opened[Name] := Right
	}
	_KL_Vault_Lock("needs-recovery")
	Same("", KL_Transfer_Import(Folder, Opened, &Reason))
	Same("locked ", Reason . " " . Below(Folder), "no file comes in before its key")
}





; =======================
; =======================
; ======= 3/ File =======
; =======================
; =======================

Case_Open() {
	From := Old(), Path := HOME . "\out.stats", Reason := ""
	KL_Transfer_Export(From.folder, Path)
	Whole := FileRead(Path, "CP28591"), Close := InStr(Whole, "`n`n"), Head := SubStr(Whole, 1, Close)
	Open(Text, Code := From.code) {
		Put(HOME . "\file", Text)
		Answer := KL_Transfer_Open(HOME . "\file", Code, &Reason)
		return (Answer is Map ? "open" : Answer) . " " . Reason
	}
	Same("open ", Open(Head . "`n"))
	Same(" not-a-transfer", Open("x" . Head . "`n"))
	Same(" not-a-transfer", Open(""))
	Same(" not-a-transfer", Open(KL_TRANSFER_HEADER))
	Same(" damaged", Open(KL_TRANSFER_HEADER . "`n"))
	Same(" damaged", Open(Head))
	Same(" damaged", Open(StrReplace(Head, "payload:") . "`n"))
	Same(" wrong-code", Open(Head . "`n", KL_Vault_RecoveryCode(Buffer(20, 1))))
	Same(" malformed", Open(Head . "`n", "typed"))
	Note := (Text) => RegExReplace(Head, "payload:[^\n]+", "payload:" . KL_Vault_SealText(Text)) . "`n"
	Hash := Repeat("a", 64)
	Same("open ", Open(Note(Hash . ":" . Hash . ":" . Repeat("1", 15))))
	for Bad in ["x", Hash . ":" . Hash . ":", Hash . ":" . Hash . ":1`n", Hash . ":" . Hash . ":" . Repeat("1", 16), Hash . "a:" . Hash . ":1",
		Hash . ":a" . Hash . ":1", "g" . SubStr(Hash, 2) . ":" . Hash . ":1"]
		Same(" damaged", Open(Note(Bad)), "note " . A_Index)
	Same("", KL_Transfer_Open(HOME . "\missing", From.code, &Reason))
	Same("unreadable", Reason)
}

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

Child_RunCases(Reset, Case_Export, Case_ExportRefused, Case_Devices, Case_Import, Case_ImportOther, Case_ImportRefused, Case_Open, Case_Payload)
