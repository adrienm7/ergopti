; tests/fixtures/metrics/transfer/copies_body.ahk

; ==============================================================================
; MODULE: Daily Copy Child
; DESCRIPTION:
; The copy of the statistics in a folder the person chose: when it is due, what it
; holds, why it is refused, and the file steps it shares with the transfer.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include transfer_doubles.ahk





; =========================
; =========================
; ======= 1/ Folder =======
; =========================
; =========================

Remembered() => _KL_Backup_State()["folder"] . " " . _KL_Backup_State()["copied_at"]

Case_Untouched() {
	Same(" 0 0", Untouched)
}

Case_Remember() {
	Same(HOME . "\local\metrics_backup.json", _KL_Backup_StatePath())
	Same(" 0", Remembered())
	Same(true, KL_Backup_SetFolder("chosen"))
	Same('{"copied_at":0,"folder":"chosen"}`n', Read(_KL_Backup_StatePath()))
	Same(true, _KL_Backup_Remember("chosen", 5))
	KLBackup.state := ""
	Same("chosen 5", Remembered())
	Put(_KL_Backup_StatePath(), "{}")
	Same("chosen 5", Remembered(), "the file is read once")
	for Row in [["{}", " 0"], ["[]", " 0"], ['{"folder":5,"copied_at":7}', " 0"], ['{"folder":"a"}', "a 0"], ['{"folder":"a","copied_at":"7"}', "a 0"],
		['{"folder":"a","copied_at":7.9}', "a 7"], ['{"copied_at":7}', " 7"]] {
		KLBackup.state := "", Put(_KL_Backup_StatePath(), Row[1])
		Same(Row[2], Remembered(), "file " . A_Index)
	}
	Same("", Logs())
	KLBackup.state := "", Put(_KL_Backup_StatePath(), "{")
	Same(" 0", Remembered())
	Same("warn Keystats The remembered copy folder is unreadable: ", SubStr(Logs(), 1, 56))
	for Bad in ["", 5]
		Same("KL_Backup_SetFolder needs a folder.", Told(KL_Backup_SetFolder.Bind(Bad)))
	DirDelete(HOME . "\local", true)
	Same(false, KL_Backup_SetFolder("other"))
	Same(" 0", Remembered(), "a folder that is not remembered is not used")
	Same(true, Abs(_KL_Backup_Now() - DateDiff(A_NowUTC, "19700101000000", "Seconds")) < 5)
}

Case_Due() {
	for Row in [[0, 5, 1], [100, 99, 1], [100, 100, 0], [100, 86499, 0], [100, 86500, 1]]
		Same(Row[3], KL_Backup_IsDue(Row[1], Row[2]) ? 1 : 0, "copy " . A_Index)
}

Case_Sealed() {
	Same(false, KL_Backup_IsSealed())
	Computer("own")
	Same(false, KL_Backup_IsSealed())
	KL_Vault_Create()
	Same(true, KL_Backup_IsSealed())
	KLMigration.active := true
	Same(false, KL_Backup_IsSealed())
	KLMigration.active := false, Child.answers["marker"] := "vault:other"
	Same(false, KL_Backup_IsSealed())
}





; =======================
; =======================
; ======= 2/ Copy =======
; =======================
; =======================

; A computer with one device, one hotstring file, an open vault and a chosen folder.
Ready() {
	Folder := Computer("own")
	Device(Folder, "a", "-- a`n")
	Put(HOME . "\own\hotstrings\mine.toml", "mine"), Put(HOME . "\own\hotstrings\notes.txt", "notes")
	KL_Vault_Create()
	DirCreate(HOME . "\copy")
	KL_Backup_SetFolder(HOME . "\copy")
	Logs(), Calls()
	return Folder
}

; "ok reason copied" of one copy.
Copied(Folder, Config := HOME . "\own") {
	R := KL_Backup_Now(Folder, Config), Text := ""
	for Name in R["copied"]
		Text .= " " . Name
	Same(4, R.Count)
	return R["ok"] . " " . R["reason"] . Text
}

Case_Copy() {
	Folder := Ready()
	Child.answers["enter"] := (*) => Child.answers["running"] := KLBackup.running
	for Config in [HOME . "\own", HOME . "\own\", HOME . "\own/"] {
		Same("1  metrics/vault.key metrics/by_device/a/data.sql hotstrings/mine.toml", Copied(Folder, Config))
		Same("hotstrings\mine.toml metrics\vault.key metrics\by_device\a\data.sql", Below(HOME . "\copy"))
	}
	Same(Read(KL_VAULT_FilePath) . " -- a`n mine", Read(HOME . "\copy\metrics\vault.key") . " " . Read(HOME . "\copy\metrics\by_device\a\data.sql") . " "
		. Read(HOME . "\copy\hotstrings\mine.toml"))
	Same(1, Child.answers["running"], "no second copy starts meanwhile")
	Same(true, Abs(_KL_Backup_State()["copied_at"] - _KL_Backup_Now()) < 5)
	Same("0 " . HOME . "\copy", KLBackup.running . " " . _KL_Backup_State()["folder"] . Logs())
	KL_Backup_SetFolder(HOME . "\copy\")
	Same("1  ", SubStr(Copied(Folder), 1, 3))
	Same(3, StrSplit(Below(HOME . "\copy"), " ").Length)
	Same('{"ok":true,"folder":"a","copied":["b"],"reason":""}', KL_Backup_ResultJson(Map("ok", true, "folder", "a", "copied", ["b"], "reason", "")))
	Same('{"ok":false,"folder":"","copied":[],"reason":"c"}', KL_Backup_ResultJson(Map("ok", false, "folder", "", "copied", [], "reason", "c")))
}

Case_CopyRefused() {
	RefusesCopy(Folder, Reason) {
		Same("0 " . Reason, Copied(Folder))
		Same("warn Keystats Statistics copy refused: " . Reason . ".", Logs())
	}
	RefusesCopy("any", "no-backup-folder")
	Folder := Computer("own")
	KL_Backup_SetFolder(HOME . "\missing")
	RefusesCopy(Folder, "vault-locked")
	KL_Vault_Create(), Logs()
	Child.answers["marker"] := ""
	RefusesCopy(Folder, "copy-failed:ledger-not-sealed")
	Child.answers.Delete("marker")
	KLBackup.running := true
	RefusesCopy(Folder, "copy-failed:already-running")
	Same(1, KLBackup.running)
	KLBackup.running := false
	RefusesCopy(Folder, "copy-failed:folder")
	KL_Backup_SetFolder(HOME . "\own")
	RefusesCopy(Folder, "copy-failed:same-folder")
	Same("0 0", KLBackup.running . " " . _KL_Backup_State()["copied_at"])
}

Case_CopyStopped() {
	Folder := Ready()
	Put(HOME . "\copy\metrics\by_device\a\data.sql", "older")
	Held := FileOpen(HOME . "\copy\metrics\by_device\a\data.sql", "r-wd")
	; Whether the two files are one is asked first
	try Same("0 copy-failed:metrics/by_device/a/data.sql metrics/vault.key", Copied(Folder))
	finally Held.Close()
	Lines := Logs()
	Same("error Keystats Statistics copy failed on metrics/by_device/a/data.sql: ", SubStr(Lines, 1, 71))
	Same(", warn Keystats Statistics copy refused: copy-failed:metrics/by_device/a/data.sql.", SubStr(Lines, -82))
	Same(0, InStr(Lines, ".., warn"))
	Same("older 0", Read(HOME . "\copy\metrics\by_device\a\data.sql") . " " . KLBackup.running)
	Same("metrics\vault.key metrics\by_device\a\data.sql", Below(HOME . "\copy"), "no unfinished file stays")
	DirDelete(HOME . "\local", true)
	Same("0 copy-failed:state metrics/vault.key metrics/by_device/a/data.sql hotstrings/mine.toml", Copied(Folder))
}

Case_Daily() {
	Daily(Folder) {
		Logs()
		KL_Backup_Daily(Folder, HOME . "\own")
		return Logs() . Below(HOME . "\copy")
	}
	Same("", Daily("any"))
	Same(0, KLBackup.tried_at)
	Folder := Ready()
	KLBackup.running := true
	Same("", Daily(Folder))
	KLBackup.running := false
	Same("hotstrings\mine.toml metrics\vault.key metrics\by_device\a\data.sql", Daily(Folder))
	Same(true, Abs(KLBackup.tried_at - _KL_Backup_Now()) < 5)
	DirDelete(HOME . "\copy", true)
	Same("", Daily(Folder), "today's copy is made")
	Now := _KL_Backup_Now()
	for Row in [[Now - 3000, 0], [Now - 3700, 1], [Now + 1000, 1], [0, 1], [-1, 0]] {
		_KL_Backup_Remember(HOME . "\copy", 0), KLBackup.tried_at := Row[1] < 0 ? _KL_Backup_Now() : Row[1]
		Same(Row[2] ? "warn" : "", SubStr(Daily(Folder), 1, 4), "an attempt that failed is made again after an hour " . A_Index)
	}
}





; ========================
; ========================
; ======= 3/ Files =======
; ========================
; ========================

Case_Append() {
	global KL_TRANSFER_SLICE_BYTES
	Slice := KL_TRANSFER_SLICE_BYTES
	KL_TRANSFER_SLICE_BYTES := 4
	; A file of bytes starts with none of the script's own, whatever its usual encoding
	FileEncoding("UTF-8")
	try {
		Put(HOME . "\source", "0123456789")
		for Row in [[0, -1, "0123456789"], [0, 0, ""], [0, 1, "0"], [3, -1, "3456789"], [3, 4, "3456"], [3, 5, "34567"], [10, -1, ""]] {
			Target := KL_TransferFiles_Create(HOME . "\target")
			KL_TransferFiles_Append(HOME . "\source", Target, Row[1], Row[2])
			Target.Close()
			Same(Row[3], Read(HOME . "\target"), "part " . A_Index)
		}
		KL_TransferFiles_Copy(HOME . "\source", HOME . "\target")
		Same("0123456789", Read(HOME . "\target"))
		KL_TransferFiles_Copy(HOME . "\source", HOME . "\target", 3)
		Same("012", Read(HOME . "\target"))
		Same("'" . HOME . "\source' ended early", Told(() => KL_TransferFiles_Copy(HOME . "\source", HOME . "\target", 11)))
		Full := {RawWrite: (This, Bytes, Count) => 0}
		Failure := 0
		try KL_TransferFiles_Append(HOME . "\source", Full)
		catch OSError as Err
			Failure := Err
		Same("short write", Failure.Extra)
	} finally KL_TRANSFER_SLICE_BYTES := Slice
}

Case_Files() {
	Put(HOME . "\a", "a"), Put(HOME . "\b", "a")
	Same("1 0", KL_TransferFiles_Same(HOME . "\a", HOME . "\a") . " " . KL_TransferFiles_Same(HOME . "\a", HOME . "\b"))
	KL_TransferFiles_Publish(HOME . "\a", HOME . "\b")
	Same("no file a", Read(HOME . "\a") . " " . Read(HOME . "\b"))
	Failure := 0
	try KL_TransferFiles_Publish(HOME . "\a", HOME . "\b")
	catch OSError as Err
		Failure := Err
	Same("'" . HOME . "\b' could not be replaced", Failure.Extra)
	KL_TransferFiles_Discard(HOME . "\b")
	Same("no file ", Read(HOME . "\b") . " " . Logs())
	KL_TransferFiles_Discard(HOME . "\b")
	Same("debug Keystats No unfinished file to remove: ", SubStr(Logs(), 1, 45))
	Put(HOME . "\names\one.toml", "1"), Put(HOME . "\names\two.txt", "2"), Put(HOME . "\names\inner\three.toml", "3")
	Names(Args*) {
		Text := ""
		for Name in KL_TransferFiles_Names(HOME . "\names", Args*)
			Text .= Name . " "
		return Text
	}
	Same("one.toml two.txt , inner , one.toml ", Names("F") . ", " . Names("D") . ", " . Names("F", "*.toml"))
	Same(0, KL_TransferFiles_Names(HOME . "\missing", "D").Length)
	Same("tar.exe exited with code 2", Told(() => (Child.answers["tar"] := 2, KL_TransferFiles_Tar(HOME, "x"))))
}

Case_RemoveFolder() {
	Put(HOME . "\work\file", "1")
	Same(true, KL_TransferFiles_RemoveFolder(HOME . "\work"))
	Same("no file", Read(HOME . "\work\file"))
	Same("", Calls() . Logs())
	Same(false, KL_TransferFiles_RemoveFolder(HOME . "\work"))
	Same(9, StrSplit(Calls(), "wait 100").Length - 1, "it is tried ten times")
	Same("warn Keystats The transfer work folder could not be removed: ", SubStr(Logs(), 1, 61))
	Put(HOME . "\work\file", "1")
	Held := FileOpen(HOME . "\work\file", "r-wd")
	Child.answers["wait"] := (*) => Held.Close()
	Same(true, KL_TransferFiles_RemoveFolder(HOME . "\work"), "another program let it go")
	Same("wait 100", Calls() . Logs())
}

Sleep(Ms) => Called("wait", Ms)

global Untouched := KLBackup.state . " " . KLBackup.running . " " . KLBackup.tried_at

Child_RunCases(Reset, Case_Untouched, Case_Remember, Case_Due, Case_Sealed, Case_Copy, Case_CopyRefused, Case_CopyStopped, Case_Daily, Case_Append,
	Case_Files, Case_RemoveFolder)
