; tests/unit/updater/engine/test_recovery_inputs.ahk

; ==============================================================================
; MODULE: Update Recovery Input Tests
; DESCRIPTION:
; What a started driver believes of the previous update: the name of a recovery
; executable, its claim, the event of the swap worker and the receipt of a swap
; that failed. All arrive from outside (a file name, the environment, a file
; beside the executable), so anything but the exact shape is refused: a forged
; one could overwrite or delete another program.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_ScriptDir%/support/updater/scripted_request.ahk

; Runs Fn(Folder) in an empty folder of the temporary directory.
_TRIN_InFolder(Fn) {
	static Serial := 0
	Folder := A_Temp . "\ergopti_recovery_" . DllCall("GetCurrentProcessId", "UInt") . "_" . A_TickCount . "_" . ++Serial
	DirCreate(Folder)
	try
		Fn(Folder)
	finally
		DirDelete(Folder, true)
}





; =============================
; =============================
; ======= 1/ File names =======
; =============================
; =============================

_TRIN_Names() {
	Id := "0123456789abcdefABCDEF0123456789"
	AssertEqual("C:\x\App.exe", _Updater_RecoveryTargetForExecutable("C:\x\App.exe." . Id . ".recovery.exe"))
	AssertEqual("C:\x\APP.EXE", _Updater_RecoveryTargetForExecutable("C:\x\APP.EXE." . Id . ".RECOVERY.EXE"),
		"Windows names ignore case")
	for Name in [[], 7, "", "App.exe", "App.exe.recovery.exe", "App.exe." . SubStr(Id, 2) . ".recovery.exe",
		"App.exe.0" . Id . ".recovery.exe", "App.exe.g" . SubStr(Id, 2) . ".recovery.exe",
		"App.dll." . Id . ".recovery.exe", "App.exe." . Id . ".recovery.exe.bak"]
		AssertEqual("", _Updater_RecoveryTargetForExecutable(Name), "name " . A_Index)
}
Test("updater recovery: only the exact recovery name leads to an executable", _TRIN_Names)

_TRIN_CleanupPath() {
	Recovery := "C:\x\App.exe.0123456789abcdef0123456789abcdef.recovery.exe"
	AssertEqual(Recovery, _Updater_RecoveryCleanupPathForCurrent("c:\X\app.exe", Recovery))
	AssertEqual("", _Updater_RecoveryCleanupPathForCurrent("C:\x\Other.exe", Recovery), "another program's copy stays")
	AssertEqual("", _Updater_RecoveryCleanupPathForCurrent("", Recovery))
	AssertEqual("", _Updater_RecoveryCleanupPathForCurrent("", "C:\x\notes.txt"), "an ordinary file is never deleted")
}
Test("updater recovery: a driver deletes only its own recovery copy", _TRIN_CleanupPath)

; The start of the swap worker's event name for one executable's name.
_TRIN_EventStem(Executable) => "Local\" . StrReplace(Executable, ".exe") . ".Updater.BootReady."

_TRIN_EventName() {
	Stem := _TRIN_EventStem(Identifiers.App.EXE)
	Id := "0123456789abcdefABCDEF0123456789"
	for Name in [Stem . Id, _TRIN_EventStem(UpdateFormerNameData()["former_exe"]) . Id]
		AssertEqual(Name, _Updater_ValidateBootReadyEventName(Name))
	for Name in [[], "", StrReplace(Stem, "Local", "Global") . Id, Stem . Id . "0",
		"x" . Stem . Id, Stem . SubStr(Id, 2)]
		AssertEqual("", _Updater_ValidateBootReadyEventName(Name), "event " . A_Index)
}
Test("updater recovery: only the swap worker's own event is signaled", _TRIN_EventName)





; ============================
; ============================
; ======= 2/ The claim =======
; ============================
; ============================

; What a claim holding Text gives, with both copies of the old driver in place.
_TRIN_Claimed(Text, Copy := "OLD-GOOD", Stage := "OLD-GOOD") {
	Found := 0
	Read(Folder) {
		Target := Folder . "\App.exe"
		Base := Target . ".0123456789abcdef0123456789abcdef"
		if Copy != ""
			FileAppend(Copy == "empty" ? "" : Copy, Base . ".recovery.exe", "UTF-8-RAW")
		if Stage != ""
			FileAppend(Stage == "empty" ? "" : Stage, Base . ".republish.exe", "UTF-8-RAW")
		Text := StrReplace(StrReplace(Text, "{target}", Target), "{stage}", Base . ".republish.exe")
		FileAppend(Text, Base . ".recovery.exe.claim", "UTF-8-RAW")
		Found := _Updater_LoadRecoveryDescriptor(Base . ".recovery.exe")
		if Found is Map {
			AssertEqual(Target, Found["Target"])
			AssertEqual(Base . ".republish.exe", Found["Stage"])
			AssertEqual(Base . ".recovery.exe.claim", Found["Claim"])
		} else
			AssertEqual("", Found)
	}
	_TRIN_InFolder(Read)
	return Found is Map
}

_TRIN_Claims() {
	Exact := "{target}`n{stage}"
	AssertTrue(_TRIN_Claimed(Exact))
	AssertTrue(_TRIN_Claimed("{target}`r`n{stage}`r`n`r`n"), "line ends do not matter")
	for Text in ["", "{target}", "{target}`n{stage}`n{stage}", "{stage}`n{target}", "{target}.x`n{stage}", "{target}`n{stage}.x"]
		AssertFalse(_TRIN_Claimed(Text), "claim " . A_Index)
	AssertFalse(_TRIN_Claimed(Exact, ""), "the running copy is gone")
	AssertFalse(_TRIN_Claimed(Exact, , ""), "the copy to restore is gone")
	AssertFalse(_TRIN_Claimed(Exact, "empty", "empty"), "two empty files are no driver")
	AssertFalse(_TRIN_Claimed(Exact, "OLD-GOOD", "OLD-GOOD-"), "the two copies differ")
	AssertTrue(_TRIN_Claimed(Exact, "1", "1"), "a copy is any number of bytes")
	AssertEqual("", _Updater_LoadRecoveryDescriptor(A_Temp . "\App.exe"), "an ordinary name has no claim")
	; A claim laid beside an ordinary file, for an executable without a name.
	Forged(Folder) {
		Path := Folder . "\App.exe"
		FileAppend("text", Path), FileAppend("`n" . Path, Path . ".claim", "UTF-8-RAW")
		AssertEqual("", _Updater_LoadRecoveryDescriptor(Path), "an ordinary file is no recovery copy, whatever lies beside it")
	}
	_TRIN_InFolder(Forged)
}
Test("updater recovery: a claim names exactly the executable and its copy", _TRIN_Claims)

; The claim is read before anything else starts: it stays a tiny file.
_TRIN_ClaimSize() {
	Padded(Size) {
		Accepted := false
		Read(Folder) {
			Base := Folder . "\App.exe.0123456789abcdef0123456789abcdef"
			for Kind in ["recovery", "republish"]
				FileAppend("OLD", Base . "." . Kind . ".exe", "UTF-8-RAW")
			Text := Folder . "\App.exe`n" . Base . ".republish.exe"
			loop Size - StrPut(Text, "UTF-8") + 1
				Text .= "`n"
			FileAppend(Text, Base . ".recovery.exe.claim", "UTF-8-RAW")
			AssertEqual(Size, FileGetSize(Base . ".recovery.exe.claim"))
			Accepted := _Updater_LoadRecoveryDescriptor(Base . ".recovery.exe") is Map
		}
		_TRIN_InFolder(Read)
		return Accepted
	}
	AssertTrue(Padded(32768))
	AssertFalse(Padded(32769), "a larger file is not read")
}
Test("updater recovery: a claim beyond its size limit is refused", _TRIN_ClaimSize)





; ======================================
; ======================================
; ======= 3/ The failure receipt =======
; ======================================
; ======================================

_TRIN_ReceiptPath() {
	Saved := {Local: EnvGet("LOCALAPPDATA"), Profile: EnvGet("USERPROFILE")}
	try {
		EnvSet("LOCALAPPDATA", "C:\Local")
		AssertEqual("C:\Local\" . AppDirsWindowsSupportRelative() . "\updates\swap_update.ps1.log.terminal",
			_Updater_SwapFailureTerminalPath())
		AssertEqual("C:\Local\" . AppDirsWindowsSupportRelative() . "\updates\swap_update.ps1.log.attempts", _Updater_SwapAttemptsPath())
		EnvSet("LOCALAPPDATA", ""), EnvSet("USERPROFILE", "")
		AssertEqual("", _Updater_SwapFailureTerminalPath(), "no user folder, no receipt")
		AssertEqual("", _Updater_SwapAttemptsPath(), "nor any refusal to tell")
	} finally {
		EnvSet("LOCALAPPDATA", Saved.Local), EnvSet("USERPROFILE", Saved.Profile)
	}
}
Test("updater recovery: the failure receipt stands in the updates folder", _TRIN_ReceiptPath)

_TRIN_Receipts() {
	_TRIN_InFolder(Read)
	Read(Folder) {
		Path := Folder . "\receipt.terminal"
		Load(Text, Asked := Path) {
			FileOpen(Path, "w", "UTF-8-RAW").Write(Text)
			return _Updater_LoadSwapFailureTerminal(Asked, Path)
		}
		AssertEqual("SWAP_ERROR:locked", Load("SWAP_ERROR:locked`r`n"))
		AssertEqual("SWAP_ERROR:locked", Load("SWAP_ERROR:locked", StrUpper(Path)), "Windows names ignore case")
		Longest := "SWAP_ERROR:" . Format("{:02000}", 0)
		AssertEqual(Longest, Load(Longest))
		for Text in ["", "SWAP_ERROR:", "swap_error:x", "xSWAP_ERROR:x", Longest . "0", "SWAP_ERROR:a`nb"]
			AssertEqual("", Load(Text), "receipt " . A_Index)
		AssertEqual("SWAP_ERROR:x", Load("SWAP_ERROR:x" . StrReplace(Format("{:02036}", 0), "0", "`n")), "2048 bytes are read")
		AssertEqual("", Load("SWAP_ERROR:x" . StrReplace(Format("{:02037}", 0), "0", "`n")), "a larger file is not")
		FileAppend("SWAP_ERROR:other", Folder . "\other.terminal", "UTF-8-RAW")
		AssertEqual("", Load("SWAP_ERROR:x", Folder . "\other.terminal"), "another file is never read")
		AssertEqual("", _Updater_LoadSwapFailureTerminal(Folder . "\absent", Folder . "\absent"))
		AssertEqual("", _Updater_LoadSwapFailureTerminal(Path), "the default receipt is the updates folder's")
	}
}
Test("updater recovery: only the updater's own short receipt is read", _TRIN_Receipts)
