; settings/engine/backup/backup_file.ahk

; ==============================================================================
; MODULE: Backup File (Windows)
; DESCRIPTION:
; The Windows mirror of common/settings/engine/backup/backup_file.lua, where the format and
; its reasons are written. The AHK suite opens the vectors of
; common/tests/corpus/backup/backup_vectors.json.
; ==============================================================================

#Requires AutoHotkey v2.0

; The BACKUP_* constants.
#Include ../../../_generated/backup_file.ahk

; The key of a password.
; @returns {Buffer} 32 bytes.
BackupFile_PasswordKey(Password, SaltHex, Iterations) {
	Secret := _KL_Vault_Utf8(KL_Vault_Hex(CryptoSha256Digest(_KL_Vault_Utf8(BACKUP_PASSWORD_CONTEXT . Password))))
	return KL_Vault_Pbkdf2(Secret, KL_Vault_Unhex(SaltHex), Iterations)
}

; Whether a password is long enough to be chosen. The second half of a character outside the
; basic plane is not counted, as on the two other computers.
BackupFile_IsLongEnough(Password) {
	Count := 0
	loop parse Password
		Count += Ord(A_LoopField) < 0xDC00 || Ord(A_LoopField) > 0xDFFF
	return Count >= BACKUP_PASSWORD_SHORTEST
}

; Whether a text is the hex of exactly Bytes bytes.
_BackupFile_IsHex(Text, Bytes) {
	return (Text is String) && StrLen(Text) == Bytes * 2 && KL_Vault_Unhex(Text) is Buffer
}

; Builds the header.
; @param Parts {Map} "password" (Map of salt, iterations, envelope), "vault" (Map of envelope,
;   text) or both, and "note".
BackupFile_Header(Parts) {
	if !Parts.Has("password") && !Parts.Has("vault")
		throw ValueError("a backup nobody can open is no backup")
	Text := BACKUP_FAMILY . BACKUP_VERSION . "`n"
	if Parts.Has("password")
		Text .= "password:" . Parts["password"]["salt"] . ":" . Parts["password"]["iterations"] . ":"
			. Parts["password"]["envelope"] . "`n"
	if Parts.Has("vault")
		Text .= "vault:" . Parts["vault"]["envelope"] . "`n" . RTrim(Parts["vault"]["text"], "`n") . "`n"
	return Text . "note:" . Parts["note"] . "`n`n"
}

; The password line's value, or "" when it is none.
_BackupFile_Password(Value) {
	Fields := StrSplit(Value, ":", , 3)
	if Fields.Length != 3 || !_BackupFile_IsHex(Fields[1], BACKUP_PASSWORD_SALT_BYTES) || !IsDigit(Fields[2])
		return ""
	Iterations := Integer(Fields[2])
	if Iterations < 1 || Iterations > BACKUP_PASSWORD_MAX_ITERATIONS
		return ""
	return Map("salt", Fields[1], "iterations", Iterations, "envelope", Fields[3])
}

; Splits a file's first bytes, read as Latin-1: a character is a byte.
; @returns {Map|String} What BackupFile_Header takes, with "start": bytes before the payload.
;   "" with a reason: "not-a-backup", "newer" or "damaged".
BackupFile_Parse(Head, &Reason := "") {
	Reason := "not-a-backup"
	if SubStr(Head, 1, StrLen(BACKUP_FAMILY)) != BACKUP_FAMILY
		return ""
	Reason := "damaged"
	Version := SubStr(StrSplit(SubStr(Head, 1, TimingsGet("limits", "transfer_header_bytes")), "`n", , 2)[1], StrLen(BACKUP_FAMILY) + 1)
	if Version == "" || !IsDigit(Version)
		return ""
	if Integer(Version) > BACKUP_VERSION {
		Reason := "newer"
		return ""
	}
	Close := InStr(Head, "`n`n")
	if !Close
		return ""
	Parts := Map("start", Close + 1), VaultText := ""
	loop parse SubStr(Head, 1, Close - 1), "`n" {
		if A_Index == 1
			continue
		Fields := StrSplit(A_LoopField, ":", , 2), Kind := Fields[1]
		if Fields.Length != 2 || Parts.Has(Kind) || !(Kind == "password" || Kind == "vault" || Kind == "note") {
			VaultText .= A_LoopField . "`n"
			continue
		}
		Value := Kind == "password" ? _BackupFile_Password(Fields[2])
			: Kind == "vault" ? Map("envelope", Fields[2]) : Fields[2]
		if Value == ""
			return ""
		Parts[Kind] := Value
	}
	if !Parts.Has("note") || !(Parts.Has("password") || Parts.Has("vault")) || (VaultText != "") != Parts.Has("vault")
		return ""
	if Parts.Has("vault")
		Parts["vault"]["text"] := VaultText
	Reason := ""
	return Parts
}

; Whether a decoded note is one this version can use.
BackupFile_IsNote(Note) {
	if !(Note is Map)
		return false
	for Name in ["password", "sha256", "system", "made_at"]
		if !(Note.Get(Name, 0) is String)
			return false
	return _BackupFile_IsHex(Note["password"], 32) && _BackupFile_IsHex(Note["sha256"], 32)
		&& IsNumber(Note.Get("bytes", "")) && Note["bytes"] > 0 && IsNumber(Note.Get("computers", ""))
		&& (!Note.Has("folder_key") || _BackupFile_IsHex(Note["folder_key"], KL_VAULT_KEY_BYTES))
}
