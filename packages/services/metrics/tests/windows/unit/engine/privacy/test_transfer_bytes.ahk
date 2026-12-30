; tests/unit/metrics/engine/privacy/test_transfer_bytes.ahk

; ==============================================================================
; MODULE: Transfer File Boundary Tests (Windows)
; DESCRIPTION:
; The byte copies, the replacement and the payload cipher of a statistics
; transfer: a file that ends early or a write that stops is never taken for a
; whole one, and a failure leaves no file held.
; ==============================================================================

#Include %A_ScriptDir%/support/metrics/vault_home.ahk





; =========================
; =========================
; ======= 1/ Copies =======
; =========================
; =========================

; That nothing holds the file any more: it opens for this process alone.
_KLTB_AssertFree(Path, Message := "the file is closed") {
	Failure := VaultHome_Thrown(() => FileOpen(Path, "r-rwd").Close())
	AssertEqual("", Failure == "" ? "" : Failure.Message, Message)
}

_KLTB_Append(Home) {
	Source := Home.Root . "\source", Target := Home.Root . "\target"
	VaultHome_Put(Source, "0123456789")
	for Row in [[0, -1, "0123456789"], [3, -1, "3456789"], [3, 2, "34"], [0, 10, "0123456789"], [9, 1, "9"], [4, 0, ""]] {
		Handle := KL_TransferFiles_Create(Target)
		Handle.RawWrite(_KL_Vault_Utf8("<"))
		KL_TransferFiles_Append(Source, Handle, Row[1], Row[2])
		Handle.Close()
		AssertEqual("<" . Row[3], VaultHome_Text(Target), "from " . Row[1] . ", " . Row[2] . " bytes")
	}
	_KLTB_AssertFree(Source)
}
Test("Transfer files: a part of a file is copied to the end of another (transfer-files-copy)",
	VaultHome_Run.Bind(_KLTB_Append))

_KLTB_AppendRefused(Home) {
	Source := Home.Root . "\source"
	VaultHome_Put(Source, "0123456789")
	Written := {RawWrite: (This, Bytes, Count) => Count}
	Failure := VaultHome_Thrown(() => KL_TransferFiles_Append(Source, Written, 5, 6))
	AssertContains(Failure.Message, "ended early")
	_KLTB_AssertFree(Source)
	Short := {RawWrite: (This, Bytes, Count) => Count - 1}
	AssertTrue(VaultHome_Thrown(() => KL_TransferFiles_Append(Source, Short)) is OSError, "a full disk is no finished copy")
	_KLTB_AssertFree(Source)
	AssertTrue(VaultHome_Thrown(() => KL_TransferFiles_Open(Home.Root . "\missing")) is OSError)
	AssertTrue(VaultHome_Thrown(() => KL_TransferFiles_Create(Home.Root . "\missing\file")) is OSError)
}
Test("Transfer files: a short read or write is no finished copy (transfer-files-copy)",
	VaultHome_Run.Bind(_KLTB_AppendRefused))

_KLTB_Slices(Home) {
	global KL_TRANSFER_SLICE_BYTES
	Saved := KL_TRANSFER_SLICE_BYTES, Sizes := []
	VaultHome_Put(Home.Root . "\source", "0123456789")
	try {
		KL_TRANSFER_SLICE_BYTES := 4
		KL_TransferFiles_Append(Home.Root . "\source", {RawWrite: (This, Bytes, Count) => (Sizes.Push(Count), Count)})
		AssertEqual("4 4 2", Sizes[1] . " " . Sizes[2] . " " . Sizes[3], "never more in memory than one slice")
		KL_TransferFiles_Copy(Home.Root . "\source", Home.Root . "\copy")
		AssertEqual("0123456789", VaultHome_Text(Home.Root . "\copy"))
	} finally KL_TRANSFER_SLICE_BYTES := Saved
}
Test("Transfer files: a large file goes through memory in slices (transfer-files-copy)", VaultHome_Run.Bind(_KLTB_Slices))

_KLTB_Copy(Home) {
	Source := Home.Root . "\source", Target := Home.Root . "\target"
	VaultHome_Put(Source, "0123456789"), VaultHome_Put(Target, "a longer text that was there before")
	KL_TransferFiles_Copy(Source, Target)
	AssertEqual("0123456789", VaultHome_Text(Target), "nothing of the former file is left")
	KL_TransferFiles_Copy(Source, Target, 4)
	AssertEqual("0123", VaultHome_Text(Target), "what was added after the count stays behind")
	_KLTB_AssertFree(Target)
	AssertThrows(() => KL_TransferFiles_Copy(Source, Target, 11))
	_KLTB_AssertFree(Target, "a failed copy can be removed")
}
Test("Transfer files: a copy holds the bytes that were counted, and no other (transfer-files-copy)",
	VaultHome_Run.Bind(_KLTB_Copy))

_KLTB_Write(Home) {
	Path := Home.Root . "\written"
	KL_TransferFiles_Write(Path, (Target) => Target.RawWrite(_KL_Vault_Utf8("<")) + Target.RawWrite(_KL_Vault_Utf8("012")))
	AssertEqual("<012", VaultHome_Text(Path))
	; What a full disk does: more bytes counted than the file holds
	Lost := (Target) => Target.RawWrite(_KL_Vault_Utf8("012")) + 2
	AssertTrue(VaultHome_Thrown(() => KL_TransferFiles_Write(Path, Lost)) is OSError)
	_KLTB_AssertFree(Path, "a failed write can be removed")
}
Test("Transfer files: a file shorter than what was written is refused (full-disk-write)", VaultHome_Run.Bind(_KLTB_Write))





; ==========================
; ==========================
; ======= 2/ Folders =======
; ==========================
; ==========================

_KLTB_Publish(Home) {
	Stage := Home.Root . "\stage", Target := Home.Root . "\target"
	VaultHome_Put(Stage, "new"), VaultHome_Put(Target, "old")
	KL_TransferFiles_Publish(Stage, Target)
	AssertEqual("new", VaultHome_Text(Target))
	AssertFalse(FileExist(Stage))
	AssertTrue(VaultHome_Thrown(() => KL_TransferFiles_Publish(Stage, Target)) is OSError, "a replacement that did not happen is told")
	AssertEqual("new", VaultHome_Text(Target))
	VaultHome_Put(Stage, "unfinished")
	Before := Home.Lines.Length
	KL_TransferFiles_Discard(Stage)
	AssertFalse(FileExist(Stage))
	AssertEqual(Before, Home.Lines.Length)
	KL_TransferFiles_Discard(Stage)
	AssertEqual(1, JournalHome_Logged(Home, "[DEBUG] [Keystats] No unfinished file to remove: "))
	AssertFalse(InStr(Home.Lines[Home.Lines.Length], ".."), "one period ends the line")
}
Test("Transfer files: a finished file replaces the former, an unfinished one goes away (transfer-files-publish)",
	VaultHome_Run.Bind(_KLTB_Publish))

_KLTB_Names(Home) {
	Folder := Home.Root . "\names"
	AssertEqual(0, KL_TransferFiles_Names(Folder, "F").Length, "a folder that is not there holds nothing")
	DirCreate(Folder . "\sub.toml"), VaultHome_Put(Folder . "\a.toml", ""), VaultHome_Put(Folder . "\b.txt", "")
	Files := KL_TransferFiles_Names(Folder, "F")
	AssertEqual("2 a.toml b.txt", Files.Length . " " . Files[1] . " " . Files[2])
	Files := KL_TransferFiles_Names(Folder, "F", "*.toml")
	AssertEqual("1 a.toml", Files.Length . " " . Files[1])
	Folders := KL_TransferFiles_Names(Folder, "D")
	AssertEqual("1 sub.toml", Folders.Length . " " . Folders[1])
}
Test("Transfer files: a folder is listed by kind and pattern (transfer-files-names)", VaultHome_Run.Bind(_KLTB_Names))

; Deleting a folder that another handle holds is tried again: the timer below lets
; it go while the function waits.
_KLTB_RemoveFolder(Home) {
	Folder := Home.Root . "\work"
	DirCreate(Folder . "\sub"), VaultHome_Put(Folder . "\sub\held", "text")
	Handle := FileOpen(Folder . "\sub\held", "r-d")
	Release := () => Handle.Close()
	SetTimer(Release, -10)
	try AssertTrue(KL_TransferFiles_RemoveFolder(Folder), "it is gone once the other program let it go")
	finally {
		SetTimer(Release, 0)
		Handle.Close()
	}
	AssertFalse(DirExist(Folder))
	AssertEqual(0, JournalHome_Logged(Home, "could not be removed"))
	AssertFalse(KL_TransferFiles_RemoveFolder(Folder), "a folder that never goes is told")
	AssertEqual(1, JournalHome_Logged(Home, "[WARNING] [Keystats] The transfer work folder could not be removed: "))
}
Test("Transfer files: a held work folder is removed a moment later (transfer-files-remove)",
	VaultHome_Run.Bind(_KLTB_RemoveFolder))





; ==========================
; ==========================
; ======= 3/ Payload =======
; ==========================
; ==========================

global _KLTB_PASSWORD := "abababababababababababababababababababababababababababababababab"

_KLTB_Openssl(Home) {
	Derived := _KL_Transfer_Derive(_KLTB_PASSWORD, KL_Vault_Unhex("0102030405060708"))
	AssertEqual("54b40d60c94a8c7a614f157972d7fef71833f8b7bf6e96805bff7ce6f0fed203", KL_Vault_Hex(Derived[1]))
	AssertEqual("1f001a4c3557679ea6673718b878fe72", KL_Vault_Hex(Derived[2]))
	; printf abc | openssl enc -aes-256-cbc -md sha256 -S 0102030405060708, after four other bytes
	FSWriteBytesStrict(Home.Root . "\payload", KL_Vault_Unhex("ffffffff53616c7465645f5f0102030405060708" . "c8626b940b46293a8e3aa091fa3bd125"))
	_KL_Transfer_Decrypt(Home.Root . "\payload", 4, Home.Root . "\plain", _KLTB_PASSWORD)
	AssertEqual("abc", VaultHome_Text(Home.Root . "\plain"))
	_KLTB_AssertFree(Home.Root . "\payload"), _KLTB_AssertFree(Home.Root . "\plain")
}
Test("Transfer payload: what openssl wrote opens here (transfer-payload)", VaultHome_Run.Bind(_KLTB_Openssl))

_KLTB_Encrypt(Home) {
	VaultHome_Put(Home.Root . "\plain", "abc")
	Payloads := []
	loop 2 {
		_KL_Transfer_Encrypt(Home.Root . "\plain", Home.Root . "\payload", _KLTB_PASSWORD)
		Bytes := FileRead(Home.Root . "\payload", "RAW")
		AssertEqual(32, Bytes.Size)
		AssertEqual("Salted__", StrGet(Bytes, 8, "UTF-8"))
		Payloads.Push(KL_Vault_Hex(Bytes))
	}
	AssertTrue(SubStr(Payloads[1], 17, 16) != SubStr(Payloads[2], 17, 16), "each export has its own salt")
	_KLTB_AssertFree(Home.Root . "\plain"), _KLTB_AssertFree(Home.Root . "\payload")
}
Test("Transfer payload: an export is salted as openssl salts it (transfer-payload)", VaultHome_Run.Bind(_KLTB_Encrypt))

_KLTB_DecryptRefused(Home) {
	Payload := Home.Root . "\payload", Plain := Home.Root . "\plain"
	Refused(Hex, Password, Expected) {
		FSWriteBytesStrict(Payload, KL_Vault_Unhex(Hex))
		Failure := VaultHome_Thrown(() => _KL_Transfer_Decrypt(Payload, 0, Plain, Password))
		AssertContains(Failure.Message, Expected)
		_KLTB_AssertFree(Payload)
	}
	Salted := "53616c7465645f5f0102030405060708"
	Refused("53616c7465645f5e0102030405060708" . "c8626b940b46293a8e3aa091fa3bd125", _KLTB_PASSWORD, "has no salt")
	Refused("53616c7465645f5f01020304", _KLTB_PASSWORD, "has no salt")
	AssertFalse(FileExist(Plain), "nothing is written for a payload that is not one")
	Refused(Salted . "00", _KLTB_PASSWORD, "AES refused")
	_KLTB_AssertFree(Plain, "a failed file can be removed")
}
Test("Transfer payload: a cut or unsalted one is refused (transfer-payload)", VaultHome_Run.Bind(_KLTB_DecryptRefused))

_KLTB_CipherRefused(Home) {
	VaultHome_Put(Home.Root . "\plain", "0123456789")
	Derived := _KL_Transfer_Derive(_KLTB_PASSWORD, KL_Vault_Unhex("0102030405060708"))
	Short := {RawWrite: (This, Bytes, Count) => Count - 1}
	AssertTrue(VaultHome_Thrown(() => _KL_Transfer_Cipher(Home.Root . "\plain", 0, Short, Derived, true)) is OSError)
	_KLTB_AssertFree(Home.Root . "\plain")
}
Test("Transfer payload: a full disk is no finished export (transfer-payload)", VaultHome_Run.Bind(_KLTB_CipherRefused))
