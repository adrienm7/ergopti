; tests/unit/tray/test_tray_startup_records.ahk

; ==============================================================================
; MODULE: Tray Startup Record Tests
; DESCRIPTION:
; What tray/bootstrap.ahk refuses of the compiled startup authority, fed here by
; a stand-in projection with one field wrong at a time; what the click gate tells
; the boot profiler; and the line a missing tray logo leaves.
; ==============================================================================

#Requires AutoHotkey v2.0





; ================================
; ================================
; ======= 1/ The authority =======
; ================================
; ================================

_MWB_Authority() {
	Commands := []
	for Id in ["suspend", "reload", "quit"]
		Commands.Push(Map("type", "command", "id", Id, "command", Id, "label", "label " . Id,
			"section", "section", "source_id", Id))
	return Map("authority", "compiled-startup", "source_sha256", Format("{:064}", 0), "locale", "en",
		"commands", Commands, "inert", [Map("type", "label", "id", "status", "command", "",
			"label", "status label", "section", "section", "source_id", "status")])
}

_MWB_Commands() {
	return Map("suspend", MenuStartupSafeCommand((*) => 0), "reload", MenuStartupSafeCommand((*) => 0),
		"quit", MenuStartupSafeCommand((*) => 0))
}

; Projects a surface while the compiled projection answers Authority.
_MWB_Project(Authority, Surface) {
	Commands := Surface == "commands" ? _MWB_Commands() : Map()
	Result := { Rows: 0, Message: "" }
	Call() {
		try Result.Rows := _TrayBootstrapProjectedRows(Surface, Commands, "en")
		catch Error as Err
			Result.Message := Err.Message
	}
	_MWT_Override(SharedStartupTrayProjection, (Self, Locale) => Authority, Call)
	return Result
}

_MWB_AuthorityIsChecked() {
	Rows := _MWB_Project(_MWB_Authority(), "commands").Rows
	AssertEqual(3, Rows.Length, "control: a sound authority projects its commands")
	AssertEqual(1, _MWB_Project(_MWB_Authority(), "inert").Rows.Length)
	for Change in [["authority", "live"], ["source_sha256", "xyz"], ["locale", 3], ["extra", 1]] {
		Authority := _MWB_Authority()
		Authority[Change[1]] := Change[2]
		AssertEqual("Immutable shared startup authority is unavailable",
			_MWB_Project(Authority, "commands").Message, "wrong " . Change[1])
	}
	AssertEqual("Immutable shared startup authority is unavailable",
		_MWB_Project(_MWB_Authority(), "absent").Message, "a surface the authority does not hold")
}
Test("tray startup records: only a sound compiled authority is projected (startup-records)", _MWB_AuthorityIsChecked)

_MWB_RecordsAreChecked() {
	for Surface in ["commands", "inert"] {
		WrongType := Surface == "commands" ? "label" : "command"
		for Change in [["type", WrongType], ["id", 4], ["id", ""], ["label", 4], ["label", ""],
				["label", "a`nb"], ["section", 4], ["section", ""], ["source_id", 4], ["source_id", ""]] {
			Authority := _MWB_Authority()
			Authority[Surface][1][Change[1]] := Change[2]
			AssertEqual("Invalid immutable startup record", _MWB_Project(Authority, Surface).Message,
				Format("{1} row with {2} = '{3}'", Surface, Change[1], Change[2]))
		}
		Authority := _MWB_Authority()
		Authority[Surface][1]["extra"] := 1
		AssertEqual("Invalid immutable startup record", _MWB_Project(Authority, Surface).Message, "a seventh field")
	}
	Authority := _MWB_Authority()
	Authority["commands"][1]["source_id"] := "mutated"
	AssertEqual(3, _MWB_Project(Authority, "commands").Rows.Length, "any non-empty source id is a source")
	for Change in [["id", "suspend"], ["label", "label suspend"]] {
		Authority := _MWB_Authority()
		Authority["commands"][2][Change[1]] := Change[2]
		AssertEqual("Invalid immutable startup record", _MWB_Project(Authority, "commands").Message,
			"a repeated " . Change[1])
	}
}
Test("tray startup records: a record with a wrong field is refused (startup-records)", _MWB_RecordsAreChecked)

_MWB_CommandsAreOwned() {
	for Command in ["absent", 4, "quit"] {
		Authority := _MWB_Authority()
		Authority["commands"][1]["command"] := Command
		Expected := "Shared startup command has no unique native capability owner"
		Result := _MWB_Project(Authority, "commands")
		; "quit" is taken by the first row, so the third one is the repeat.
		AssertEqual(Expected, Result.Message, "command " . Command)
	}
	Authority := _MWB_Authority()
	Authority["inert"][1]["command"] := "quit"
	AssertEqual("An inert startup record cannot acquire command authority",
		_MWB_Project(Authority, "inert").Message)
}
Test("tray startup records: each command row has one owner and a label row none (startup-records)",
	_MWB_CommandsAreOwned)

_MWB_RefusedRegistrationNamesTheRow() {
	Target := Menu()
	Err := _MWT_Thrown(() => _InstallNativeStartupTray((*) => 0, Target, (*) => 0))
	AssertTrue(Err is Error)
	AssertEqual("Native startup command registration failed: suspend", Err.Message)
}
Test("tray startup records: a refused registration names its command (startup-records)",
	_MWB_RefusedRegistrationNamesTheRow)





; ==================================
; ==================================
; ======= 2/ Gate and logo ========
; ==================================
; ==================================

_MWB_GateRefusalSaysWhy() {
	Err := _MWT_Thrown(() => TrayStartupClick(0))
	AssertTrue(Err is TypeError)
	AssertEqual("Tray startup admission requires a readiness owner", Err.Message)
}
Test("tray startup records: a gate without a readiness owner says why (startup-records)", _MWB_GateRefusalSaysWhy)

; The boot profiler subtracts the time AHK spends blocked in a native menu.
_MWB_NavigationIsCounted() {
	Gate := TrayStartupClick(() => true, (*) => 0, (*) => 0, (*) => 0)
	Clock := _BootProfileMenuClock()
	Later := BootClockWallMs() + 60000
	Before := Clock.Elapsed(Later)
	Gate.OnNativeMenuLoop(0, 0, 0x211, 0)
	try AssertTrue(Clock.Elapsed(Later) - Before >= 30000, "an open menu is counted as menu time")
	finally Gate.OnNativeMenuLoop(0, 0, 0x212, 0)
	Closed := Clock.Elapsed(Later)
	AssertEqual(Closed, Clock.Elapsed(Later + 60000), "a closed menu stops counting")
}
Test("tray startup records: native menu navigation is told to the boot profiler (startup-records)",
	_MWB_NavigationIsCounted)

_MWB_MissingLogoIsSaid() {
	Path := A_Temp . "\mwb_missing_logo_" . A_ScriptHwnd . ".ico"
	Had := _TrayMissingStateIcons().Has(1)
	try {
		Lines := _MWT_Logged(() => TrayApplyStateIcon(true, Path, , (*) => 0))
		AssertEqual(1, _MWT_Count(Lines, "[ERROR] [TrayMenu]", "Tray icon file '" . Path . "' is missing",
			"Reinstall"), "the missing logo is named, with what to do")
	} finally {
		if !Had
			_TrayMissingStateIcons().Delete(1)
	}
}
Test("tray startup records: a missing tray logo is logged with its path (startup-records)", _MWB_MissingLogoIsSaid)
