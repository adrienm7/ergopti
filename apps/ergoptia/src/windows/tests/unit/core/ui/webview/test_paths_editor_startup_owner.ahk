; tests/unit/core/ui/webview/test_paths_editor_startup_owner.ahk

; ==============================================================================
; MODULE: Paths Editor Startup Cancellation Tests
; DESCRIPTION:
; The public editor runs unchanged in an owned child with real GUI/WM_CLOSE.
; Only browser construction and unrelated display/discovery data are passive;
; the shipped Promise pumps the real deferred Close before returning a browser.
; ==============================================================================

#Requires AutoHotkey v2.0

_PWST_Complete(State, Code, Output, ErrorText) {
	State.Code := Code, State.Output := Output, State.ErrorText := ErrorText
	State.Calls += 1
}

_PWST_ChildSource() {
	global _DriverDir
	Owners := Map(), Includes := ""
	for Symbol in ["JsonStringLiteral", "_PathsEdWeb_TryOpen", "FilePathsEditor", "WMHandleExists",
		"ReadingPrefs_SeedScript"] {
		Root := _DriverDir
		Owner := _DriverProductionFileForSymbol(Symbol, Root)
		AssertTrue(Owner != "", "The child requires the unique genuine owner: " . Symbol)
		if !Owners.Has(Owner) {
			Owners[Owner] := true
			Includes .= "#Include " . Owner . "`n"
		}
	}
	; The page seed's owner too (LTP-09).
	AssertEqual(5, Owners.Count, "Each selected public/lifecycle/codec/window/page seed owner is independently included")
	PromiseOwner := _DriverDir . "\vendor\Promise.ahk"
	Fixture := _DriverDir . "\tests\fixtures\settings\paths_editor_startup_owner_body.ahk"
	AssertTrue(FileExist(PromiseOwner) && FileExist(Fixture))
	return "#Requires AutoHotkey v2.0`n#NoTrayIcon`n#SingleInstance Off`n#Warn All, StdOut`n#Warn VarUnset, Off`n"
		. "#Include " . PromiseOwner . "`n" . Includes . "#Include " . Fixture . "`n"
}

_PWST_Case(Mode) {
	static RetirementDebt := 0
	AssertFalse(IsObject(RetirementDebt), "An unsettled earlier editor child must retire first")
	Directory := A_Temp . "\ergopti_paths_editor_startup_" . A_ScriptHwnd . "_" . A_TickCount . "_" . Random(1000, 999999)
	Created := FSCreateDirectoryExclusiveStrict(Directory)
	AssertTrue((Created is Integer) && Created == 1, "The private root requires its exact creation receipt")
	Script := Directory . "\subject.ahk"
	State := { Code: -1, Output: "", ErrorText: "", Calls: 0 }, Handle := 0, Primary := 0, Retired := false
	AtDeadline := 0, ExportFailure := 0
	PreviousCritical := Critical("Off")
	try {
		CreatedLoader := FSCreateDirectoryExclusiveStrict(Directory . "\64bit")
		AssertTrue((CreatedLoader is Integer) && CreatedLoader == 1, "The private loader directory must be newly owned")
		; Availability must take its genuine filesystem branch. This inert marker
		; is never loaded: the browser factory is explicitly passive in the child.
		AssertTrue(FSWriteCreateDurable(Directory . "\64bit\WebView2Loader.dll", "private availability marker") != 0)
		AssertTrue(FSWriteCreateDurable(Script, Chr(0xFEFF) . _PWST_ChildSource()) != 0)
		Handle := ShellRunner_SpawnTreeOwned(A_AhkPath,
			["/ErrorStdOut=UTF-8", Script, Mode, Directory], _PWST_Complete.Bind(State))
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
			_TestPrint("# paths-editor-startup terminal calls=" . State.Calls . " code=" . State.Code
				. " deadline_calls=" . (IsObject(AtDeadline) ? AtDeadline.Calls : -1)
				. " capture_delivered=" . (State.Calls == 1))
			if State.Calls == 1 {
				for Line in StrSplit(State.Output, "`n", "`r")
					if Line != ""
						_TestPrint("# paths-editor-startup combined_native_capture " . Line)
				for Line in StrSplit(State.ErrorText, "`n", "`r")
					if Line != ""
						_TestPrint("# paths-editor-startup completion_error " . Line)
			} else
				_TestPrint("# paths-editor-startup combined_native_capture UNKNOWN")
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
	AssertContains(AtDeadline.Output, "PASS paths-editor-startup " . Mode)
	; A capture-export refusal cannot hide an earlier timeout/business failure,
	; nor can a successful child silently turn that refusal into a passing test.
	if IsObject(ExportFailure)
		throw ExportFailure
}

for _PWST_Mode in ["current", "close-create", "close-create-reject", "reopen-create", "reopen-create-reject",
	"unavailable", "close-environment", "close-mapping"]
	Test("Paths editor startup: " . _PWST_Mode . " retains only its current owner (paths-editor-startup-owner)",
		_PWST_Case.Bind(_PWST_Mode))

for _PWST_SubscriptionMode in ["subscription-current", "subscription-close"]
	Test("Paths editor add-event retirement: " . _PWST_SubscriptionMode . " owns the actual HWND (paths-editor-native-subscription-retirement-owner)",
		_PWST_Case.Bind(_PWST_SubscriptionMode))

for _PWST_ExtraMode in ["subscription-reset-retain", "subscription-error-current", "subscription-error-reopen", "factory-error-current", "factory-error-reopen", "factory-error-destroy-refuse"]
	Test("Paths editor subscription compatibility: " . _PWST_ExtraMode . " retains its exact owner (paths-editor-subscription-compat)",
		_PWST_Case.Bind(_PWST_ExtraMode))

for _PWST_BareMode in ["factory-error-destroy-after", "factory-error-retry-current", "factory-error-retry-reentry"]
	Test("Paths bare host retirement: " . _PWST_BareMode . " retains exact native ownership (paths-bare-retirement-owner)",
		_PWST_Case.Bind(_PWST_BareMode))
