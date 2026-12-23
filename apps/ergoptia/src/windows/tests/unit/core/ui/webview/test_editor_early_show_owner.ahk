; tests/unit/core/ui/webview/test_editor_early_show_owner.ahk

; ==============================================================================
; MODULE: Native Editor Show Cancellation Tests
; DESCRIPTION:
; Real Gui.Show and its original Close callbacks run in an owned child.
; Browser surfaces are passive only beyond the observed native show boundary.
; ==============================================================================

#Requires AutoHotkey v2.0

_ESOT_Complete(State, Code, Output, ErrorText) {
	State.Code := Code, State.Output := Output, State.ErrorText := ErrorText
	State.Calls += 1
}

_ESOT_ChildSource(Owners) {
	global _DriverDir, _SharedDir
	Seen := Map(), Includes := ""
	for Symbol in ["JsonStringLiteral", "CryptoSha256Bytes", "TickElapsed", "KL_JsonEncode",
		"ProgramProviderCatalogue", "_ActPickWeb_TryOpen", "_PathsEdWeb_TryOpen", "ShowActionPicker", "WMPresentWindow",
		"ReadingPrefs_SeedScript"] {
		Root := Symbol == "ProgramProviderCatalogue" ? _SharedDir : _DriverDir
		Owner := _DriverProductionFileForSymbol(Symbol, Root)
		AssertTrue(Owner != "", "The unique actual child path must resolve: " . Symbol)
		Text := FSReadStrict(Owner)
		AssertTrue(_DriverExtractFunctionBody(&Text, Symbol) != "",
			"The unique actual child owner must be nonempty: " . Symbol)
		Owners[Symbol] := Map("path", Owner, "sha256", CryptoSha256Bytes(FSReadBytesStrict(Owner)))
		if !Seen.Has(Owner) {
			Seen[Owner] := true
			Includes .= "#Include " . Owner . "`n"
		}
	}
	; The page seed's owner too (LTP-09).
	AssertEqual(10, Seen.Count, "The public/lifecycle/clock/codec/policy/page seed owners must be genuine whole files")
	Fixture := _DriverDir . "\tests\fixtures\editor_early_show_owner_body.ahk"
	AssertTrue(FileExist(Fixture))
	Owners["fixture"] := Map("path", Fixture, "sha256", CryptoSha256Bytes(FSReadBytesStrict(Fixture)))
	return "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#SingleInstance Off`n#Warn All, StdOut`n#Warn VarUnset, Off`n"
		. Includes . "#Include " . Fixture . "`n"
}

_ESOT_Case(Owner, Mode) {
	static RetirementDebt := 0
	AssertFalse(IsObject(RetirementDebt), "An unsettled earlier editor child must retire first")
	Directory := A_Temp . "\ergopti_editor_early_show_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	Creation := FSCreateDirectoryExclusiveStrict(Directory)
	AssertTrue((Creation is Integer) && Creation == 1, "Only an exclusively acquired private root may be recursively removed")
	Script := Directory . "\subject.ahk"
	Owners := Map()
	State := { Code: -1, Output: "", ErrorText: "", Calls: 0 }, Handle := 0, Primary := 0, Retired := false
	AtDeadline := 0, ExportFailure := 0
	PreviousCritical := Critical("Off")
	try {
		FSCreateDirectoryExclusiveStrict(Directory . "\64bit")
		; Availability must take its genuine filesystem branch. This inert marker
		; is never loaded: the browser factory is explicitly passive in the child.
		AssertTrue(FSWriteCreateDurable(Directory . "\64bit\WebView2Loader.dll", "private availability marker") != 0)
		AssertTrue(FSWriteCreateDurable(Script, Chr(0xFEFF) . (Owner == "personal-info" ? _PINS_ChildSource(Owners) : _ESOT_ChildSource(Owners))) != 0)
		SourceHash := CryptoSha256Bytes(FSReadBytesStrict(Script))
		RuntimeHash := CryptoSha256Bytes(FSReadBytesStrict(A_AhkPath))
		_TestPrint("# editor-early-show source-built " . KL_JsonEncode(Map("owner", Owner, "mode", Mode,
			"source_sha256", SourceHash, "runtime_sha256", RuntimeHash, "owners", Owners)))
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath,
			["/ErrorStdOut=UTF-8", Script, Owner, Mode, Directory, SourceHash, RuntimeHash], _ESOT_Complete.Bind(State))
		AssertTrue(Handle.start(), "The genuine public editor child must start")
		Started := A_TickCount
		while State.Calls == 0 && TickElapsed(Started) < TEST_NATIVE_SETTLE_TIMEOUT_MS {
			_SR_TreePoll()
			Sleep(10)
		}
		; A forced terminal callback may populate captures during cleanup. Keep
		; the original deadline observation so termination can never turn it green.
		AtDeadline := { Calls: State.Calls, Code: State.Code, Output: State.Output, ErrorText: State.ErrorText }
		if State.Calls == 0
			Primary := Error("The exact editor child did not settle within 15000 ms; calls at deadline: 0.")
	} catch as Failure {
		Primary := Failure
	} finally {
		try {
			if IsObject(Handle) && State.Calls == 0
				Handle.requestTerminate()
			Receipt := IsObject(Handle) ? Handle.terminate() : 1
			Retired := (Receipt is Integer) && Receipt == 1
			if Retired
				DirDelete(Directory, true)
		} catch as Failure {
			if !IsObject(Primary)
				Primary := Failure
		} finally {
			if IsObject(Handle) && !Retired
				RetirementDebt := { Handle: Handle, Directory: Directory }
			Critical(PreviousCritical)
		}
	}
	; The native adapter merges its child's stdout/stderr into Output. ErrorText
	; is a completion diagnostic, not an independently measured stderr stream.
	try {
		if Retired {
			_TestPrint("# editor-early-show terminal calls=" . State.Calls . " code=" . State.Code
				. " deadline_calls=" . (IsObject(AtDeadline) ? AtDeadline.Calls : -1)
				. " capture_delivered=" . (State.Calls == 1))
			if State.Calls == 1 {
				for Line in StrSplit(State.Output, "`n", "`r")
					if Line != ""
						_TestPrint("# editor-early-show combined_native_capture " . Line)
				for Line in StrSplit(State.ErrorText, "`n", "`r")
					if Line != ""
						_TestPrint("# editor-early-show completion_error " . Line)
			} else
				_TestPrint("# editor-early-show combined_native_capture UNKNOWN")
		}
	} catch as Failure {
		ExportFailure := Failure
	}
	if IsObject(Primary)
		throw Primary
	AssertTrue(Retired, "The exact child must retire before its private source is removed")
	AssertEqual(1, AtDeadline.Calls, "The exact editor child must settle once: " . State.ErrorText . State.Output)
	AssertEqual("", AtDeadline.ErrorText, "Parser/runtime diagnostics cannot qualify as cancellation: " . State.Output)
	AssertEqual(0, AtDeadline.Code, "The real editor violated startup ownership: " . State.Output)
	AssertContains(AtDeadline.Output, "PASS editor-early-show " . Owner . " " . Mode)
	; A capture-export refusal cannot hide an earlier timeout/business failure,
	; nor can a successful child silently turn that refusal into a passing test.
	if IsObject(ExportFailure)
		throw ExportFailure
}

for _ESOT_Owner in ["action-picker", "paths"]
	for _ESOT_Mode in ["current", "close", "reopen", "close-after-return"]
		Test("Native editor Show: " . _ESOT_Owner . " " . _ESOT_Mode . " preserves its owner (editor-early-show-owner)",
			_ESOT_Case.Bind(_ESOT_Owner, _ESOT_Mode))

_PINS_ChildSource(Owners) {
	global _DriverDir
	Seen := Map(), Includes := ""
	for Symbol in ["JsonStringLiteral", "TickElapsed64", "PersonalInformationEditor",
		"_PiEdWeb_TryOpen", "PersonalInfoTomlPath", "FSReadBytesStrict", "_ConfigWriteLeaseKey", "WMPresentWindow",
		"ReadingPrefs_SeedScript"] {
		Owner := _DriverProductionFileForSymbol(Symbol)
		AssertTrue(Owner != "", "The native personal-info child needs its genuine whole owner: " . Symbol)
		Source := FSReadStrict(Owner)
		AssertTrue(_DriverExtractFunctionBody(&Source, Symbol) != "")
		Owners[Symbol] := Map("path", Owner, "sha256", CryptoSha256Bytes(FSReadBytesStrict(Owner)))
		if !Seen.Has(Owner) {
			Seen[Owner] := true
			Includes .= "#Include " . Owner . "`n"
		}
	}
	Fixture := _DriverDir . "\tests\fixtures\hotstrings\personal_info_native_close_owner_body.ahk"
	AssertTrue(FileExist(Fixture))
	Owners["fixture"] := Map("path", Fixture, "sha256", CryptoSha256Bytes(FSReadBytesStrict(Fixture)))
	return "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#SingleInstance Off`n#Warn All, StdOut`n#Warn VarUnset, Off`n"
		. Includes . "#Include " . Fixture . "`n"
}
for _PINS_Mode in ["current", "destroy-reopen", "reset-close"]
	Test("Personal information native close: " . _PINS_Mode . " retains its admitted owner (personal-info-native-close)",
		_ESOT_Case.Bind("personal-info", _PINS_Mode))

for _PINS_Mode in ["subscription-current", "subscription-close", "subscription-reset-close", "subscription-error-current", "subscription-error-reopen", "subscription-reset-retain"]
	Test("Personal information subscription: " . _PINS_Mode . " retires before its native host (personal-info-subscription-owner)",
		_ESOT_Case.Bind("personal-info", _PINS_Mode))

for _PINS_RetryMode in ["retry-current", "retry-reentry"]
	Test("Personal information initial retirement: " . _PINS_RetryMode . " preserves native cancellation (personal-info-native-initial-retirement-reentry)",
		_ESOT_Case.Bind("personal-info", _PINS_RetryMode))
