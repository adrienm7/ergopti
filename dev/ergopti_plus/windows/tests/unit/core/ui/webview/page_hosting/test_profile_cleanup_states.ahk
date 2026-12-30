; tests/unit/core/ui/webview/page_hosting/test_profile_cleanup_states.ahk

; ==============================================================================
; MODULE: Browser Profile Cleanup State Tests
; DESCRIPTION:
; When a private browser profile may be watched, retired and deleted: the
; accepted names and browser identities, the four cleanup attempts, and which
; retirement receipts a later start may act on.
; ==============================================================================

#Requires AutoHotkey v2.0

; Runs Body with no profile owned, then deletes what its prefix left.
_PCS_Isolated(Body) {
	global _WebView_ProfileOwners
	static Serial := 0
	Serial += 1
	Prefix := "ergopti_pcs_" . DllCall("GetCurrentProcessId") . "_" . A_TickCount . "_" . Serial . "_"
	Saved := _WebView_ProfileOwners
	_WebView_ProfileOwners := Map()
	try Body(Prefix)
	finally {
		_WebView_ProfileOwners := Saved
		Loop Files A_Temp . "\" . Prefix . "*", "FD"
			InStr(A_LoopFileAttrib, "D") ? DirDelete(A_LoopFileFullPath, true) : FileDelete(A_LoopFileFullPath)
	}
}

_PCS_Refusal(Action) {
	try Action()
	catch as Err
		return Err.Message
	return ""
}

_PCS_NamesAndIdentity(Prefix) {
	global _WebView_ProfileOwners
	for Bad in ["ergopti_X_", "ergopti_", "other_a_", "ergopti_a", "ergopti_a_\", "xergopti_a_"]
		for Call in [WebView_NewProfilePath, WebView_SweepStaleProfiles]
			AssertEqual("Invalid private browser profile prefix.", _PCS_Refusal(Call.Bind(Bad)), "prefix " . Bad)
	Path := WebView_NewProfilePath(Prefix)
	AssertTrue(RegExMatch(Path, "^\Q" . A_Temp . "\" . Prefix . DllCall("GetCurrentProcessId")
		. "_\E[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}$") > 0, "the name carries the process and an identity: " . Path)
	AssertFalse(FileExist(Path), "the browser creates its own folder")
	Owner := _WebView_ProfileOwners[Path]
	AssertEqual(Path, Owner["path"])
	AssertFalse(Owner["exited"] || Owner["retired"] || Owner["queued"])
	AssertEqual(0, Owner["attempts"])
}
Test("browser profile: its name proves who owns it (profile-cleanup-states)", (*) => _PCS_Isolated(_PCS_NamesAndIdentity))

_PCS_WatchesOneBrowser(Prefix) {
	global _WebView_ProfileOwners
	Environment := { BrowserProcessExited: (This, Callback) => { Callback: Callback } }
	for Pid in [0, -1, 0x100000000, "x"] {
		Path := WebView_NewProfilePath(Prefix)
		AssertEqual("Private browser profile requires a valid browser identity.",
			_PCS_Refusal(WebView_WatchProfile.Bind(Path, { BrowserProcessId: Pid, Environment: Environment })))
	}
	for Pid in [1, 0xFFFFFFFF] {
		Path := WebView_NewProfilePath(Prefix)
		WebView_WatchProfile(Path, { BrowserProcessId: Pid, Environment: Environment })
		Owner := _WebView_ProfileOwners[Path]
		AssertEqual(Pid, Owner["pid"])
		AssertTrue(Owner["environment"] == Environment, "the watched environment is kept alive")
		AssertTrue(HasMethod(Owner["subscription"].Callback, "Call"))
	}
	for Field in ["pid", "exited", "retired"] {
		Path := WebView_NewProfilePath(Prefix)
		_WebView_ProfileOwners[Path][Field] := 1
		AssertEqual("Private browser profile observation is already initialized.",
			_PCS_Refusal(WebView_WatchProfile.Bind(Path, { BrowserProcessId: 9, Environment: Environment })), Field)
	}
}
Test("browser profile: one valid browser is watched once (profile-cleanup-states)", (*) => _PCS_Isolated(_PCS_WatchesOneBrowser))

_PCS_UnknownPaths(Prefix) {
	global _WebView_ProfileOwners
	for Call in [WebView_AbandonProfile, WebView_RetireProfile, WebView_ConfirmProfileExit]
		AssertTrue(Call("C:\unknown") == false, "a path nobody owns is not retired")
	Path := WebView_NewProfilePath(Prefix)
	_WebView_ProfileOwners[Path]["subscription"] := {}
	AssertTrue(WebView_AbandonProfile(Path))
	AssertTrue(_WebView_ProfileOwners.Has(Path), "a watched browser is still awaited")
	AssertTrue(_WebView_ProfileOwners[Path]["retired"])
	AssertFalse(_WebView_ProfileOwners[Path]["queued"], "until it exits")
}
Test("browser profile: abandoning a watched one waits for its exit (profile-cleanup-states)",
	(*) => _PCS_Isolated(_PCS_UnknownPaths))

_PCS_CleanupGuards(Prefix) {
	global _WebView_ProfileOwners
	Path := WebView_NewProfilePath(Prefix)
	Owner := _WebView_ProfileOwners[Path]
	DirCreate(Path)
	Try3 := () => (_WebView_CleanupProfile(Owner), DirExist(Path) != "")
	Owner["exited"] := true
	AssertTrue(Try3(), "a window still open keeps its profile")
	Owner["exited"] := false, Owner["retired"] := true
	AssertTrue(Try3(), "a browser still running keeps its profile")
	Owner["exited"] := true, Owner["cleaning"] := true
	AssertTrue(Try3(), "one cleanup at a time")
	_WebView_QueueProfileCleanup(Owner)
	AssertFalse(Owner["queued"], "nor is another queued meanwhile")
	Owner["cleaning"] := false
	_WebView_ProfileOwners[Path] := Owner.Clone()
	AssertTrue(Try3(), "a replaced owner deletes nothing")
	_WebView_ProfileOwners[Path] := Owner
	Owner["queued"] := true, Owner["environment"] := {}
	AssertFalse(Try3(), "an exited and retired profile is deleted")
	AssertFalse(Owner["queued"] || Owner["cleaning"] || Owner.Has("environment"))
	AssertEqual(0, Owner["subscription"])
	AssertFalse(_WebView_ProfileOwners.Has(Path))
	AssertFalse(FileExist(Path . ".retired"), "with its receipt")
}
Test("browser profile: only an exited and retired one is deleted (profile-cleanup-states)",
	(*) => _PCS_Isolated(_PCS_CleanupGuards))

_PCS_FourAttempts(Prefix) {
	global _WebView_ProfileOwners
	Path := WebView_NewProfilePath(Prefix)
	Owner := _WebView_ProfileOwners[Path]
	DirCreate(Path)
	; A receipt this driver did not write refuses every attempt.
	FileAppend("another receipt", Path . ".retired", "UTF-8-RAW")
	Owner["exited"] := true, Owner["retired"] := true
	PreviousCritical := Critical("On")
	try {
		Loop 3 {
			_WebView_CleanupProfile(Owner)
			AssertEqual(A_Index, Owner["attempts"])
			AssertTrue(Owner["queued"], "a refused attempt is tried again")
			AssertTrue(_WebView_ProfileOwners.Has(Path))
		}
		Lines := []
		LoggerSetTestSink((Line) => Lines.Push(Line))
		try _WebView_CleanupProfile(Owner)
		finally LoggerClearTestSink()
		AssertEqual(4, Owner["attempts"])
		AssertFalse(Owner["queued"], "the fourth is the last")
		AssertFalse(_WebView_ProfileOwners.Has(Path))
		AssertContains(Lines[1], "Private browser profile cleanup failed after retries.")
		AssertTrue(DirExist(Path) != "" && FileExist(Path . ".retired") != "", "nothing unproven is deleted")
	} finally Critical(PreviousCritical)
}
Test("browser profile: a refused cleanup is tried four times (profile-cleanup-states)",
	(*) => _PCS_Isolated(_PCS_FourAttempts))

_PCS_SweepReadsReceipts(Prefix) {
	global _WebView_ProfileOwners
	Identity := "_01234567-89AB-cdef-0123-456789ABCDEF"
	Receipt := (Name, Text := "ergopti-profile-retired-v1") => (DirCreate(A_Temp . "\" . Name),
		FileAppend(Text, A_Temp . "\" . Name . ".retired", "UTF-8-RAW"), A_Temp . "\" . Name)
	Swept := [Receipt(Prefix . "1" . Identity), Receipt(Prefix . "4294967295" . Identity)]
	Kept := [Receipt(Prefix . "4294967296" . Identity), Receipt(Prefix . "0" . Identity), Receipt(Prefix . "7_not-an-identity"),
		Receipt(Prefix . "8" . Identity, "another receipt"), Receipt(Prefix . "9" . Identity)]
	_WebView_ProfileOwners[Kept[5]] := Map()
	Bare := A_Temp . "\" . Prefix . "5" . Identity
	DirCreate(Bare)
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try WebView_SweepStaleProfiles(Prefix)
	finally LoggerClearTestSink()
	for Path in Swept {
		AssertFalse(DirExist(Path), "a receipted profile is deleted: " . Path)
		AssertFalse(FileExist(Path . ".retired"))
	}
	for Path in Kept {
		AssertTrue(DirExist(Path) != "", "kept: " . Path)
		AssertTrue(FileExist(Path . ".retired") != "")
	}
	AssertTrue(DirExist(Bare) != "", "a profile without a receipt may be in use")
	AssertEqual(1, Lines.Length, "one refused receipt, one line")
	AssertContains(Lines[1], "Retired browser profile cleanup remains pending.")
	FileAppend("ergopti-profile-retired-v1", Bare . ".retired", "UTF-8-RAW")
	DirDelete(Bare)
	WebView_SweepStaleProfiles(Prefix)
	AssertFalse(FileExist(Bare . ".retired"), "a receipt whose profile is gone goes too")
}
Test("browser profile: a later start deletes only what is receipted (profile-cleanup-states)",
	(*) => _PCS_Isolated(_PCS_SweepReadsReceipts))
