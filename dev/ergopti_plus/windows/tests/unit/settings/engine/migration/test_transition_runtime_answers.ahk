; tests/unit/settings/engine/migration/test_transition_runtime_answers.ahk

; ==============================================================================
; MODULE: Configuration Transition Runtime Answers
; DESCRIPTION:
; What the transition runtime answers: accepted configuration folders, the
; paths.toml text it writes, target intentions, lease custody after a refusal
; and the refusal reasons of acquisition and boot recovery.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_LineFile%\..\..\..\..\..\support\long_temp.ahk

; An eight-method port over nothing: no journal unless Exists says so.
_TRA_Port(Exists := 0, Wal := "") {
	Refuse(*) {
		throw Error("no effect expected")
	}
	return Map("exists", (*) => Exists, "read", (*) => Wal, "read_bounded", (*) => Wal,
		"write_create_durable", Refuse, "move_create", Refuse, "move_replace", Refuse, "delete", Refuse,
		"hash", (Content) => Format("{:064}", StrLen(Content)))
}

_TRA_Locator() {
	return TestLongTemp() . "\driver_test_transition_runtime_" . A_TickCount . "\paths.toml"
}





; ===================================
; ===================================
; ======= 1/ Folders and text =======
; ===================================
; ===================================

_TRA_AcceptsOnlyAbsoluteFolders() {
	for Given, Want in Map("C:/a/b", "C:\a\b\", "c:\a\", "c:\a\", "C:\", "C:\", "\\srv\share\x", "\\srv\share\x\")
		AssertEqual(Want, ConfigTransitionNormalizeConfigDir(Given), Given)
	for Given in ["", "a\b", "C:a", "\a", "C:\a<b", "C:\a|b", 5]
		AssertEqual(0, ConfigTransitionNormalizeConfigDir(Given), "refused: " . Given)
}
Test("transition runtime: only an absolute folder is accepted, with one trailing backslash", _TRA_AcceptsOnlyAbsoluteFolders)

_TRA_BootFolderPrefersTheExplicitOne() {
	AssertEqual("D:/mine", ConfigTransitionSelectBootConfigDir(Map("ConfigDirPath", "D:/mine"), "bad"),
		"kept as spelled, the unused default is not judged")
	AssertEqual("C:\def", ConfigTransitionSelectBootConfigDir(Map("ConfigDirPath", ""), "C:\def"))
	AssertEqual("C:\def", ConfigTransitionSelectBootConfigDir(Map(), "C:\def"))
	AssertThrows(ConfigTransitionSelectBootConfigDir.Bind(Map("ConfigDirPath", "rel"), "C:\def"))
	AssertThrows(ConfigTransitionSelectBootConfigDir.Bind(Map(), "rel"))
}
Test("transition runtime: boot takes the explicit folder, else the default, never a relative one",
	_TRA_BootFolderPrefersTheExplicitOne)

_TRA_LogsOverrideIsKeptOnlyWhenCustom() {
	global _LogsDir, _DefaultLogsDir
	SavedLogs := IsSet(_LogsDir) ? _LogsDir : unset, SavedDefault := IsSet(_DefaultLogsDir) ? _DefaultLogsDir : unset
	try {
		_LogsDir := "C:\custom\", _DefaultLogsDir := "C:\default\"
		AssertEqual("C:\custom\", ConfigTransitionCurrentLogsOverride())
		_LogsDir := "C:\default\"
		AssertEqual("", ConfigTransitionCurrentLogsOverride())
	} finally {
		_LogsDir := SavedLogs ?? unset, _DefaultLogsDir := SavedDefault ?? unset
	}
}
Test("transition runtime: a rewrite keeps a custom logs folder only", _TRA_LogsOverrideIsKeptOnlyWhenCustom)

; The text after the first line, which names the application.
_TRA_Body(Text) {
	return SubStr(Text, InStr(Text, "`n") + 1)
}

_TRA_PathsTomlTextIsExact() {
	Head := "# Edit this file to point to your personal configuration folder.`n"
	AssertEqual(Head . '`nConfigDirPath = "C:/new/"`n', _TRA_Body(ConfigTransitionPathsTomlContent("C:\new")))
	AssertEqual(Head . "# If absent or commented out, files are looked up in: C:/def/`n"
		. '`nConfigDirPath = "C:/new/"`n'
		. "`n# Logs folder. If absent or commented out, logs are written to: C:/dl/`n"
		. AppDirsLogsOverrideKey() . ' = "C:/logs/"`n',
		_TRA_Body(ConfigTransitionPathsTomlContent("C:\new", "C:\def", "C:\logs", "C:\dl")))
	AssertEqual(Head . '`nConfigDirPath = "C:/new/"`n' . AppDirsLogsOverrideKey() . ' = "C:/logs/"`n',
		_TRA_Body(ConfigTransitionPathsTomlContent("C:\new", "", "C:\logs")))
	for Arguments in [["rel"], [""], ["C:\n", 1], ["C:\n", "rel"], ["C:\n", "", 1], ["C:\n", "", "rel"],
		["C:\n", "", "", 1], ["C:\n", "", "", "rel"]]
		AssertThrows(ConfigTransitionPathsTomlContent.Bind(Arguments*), "refused argument")
}
Test("transition runtime: paths.toml carries exactly the folders given", _TRA_PathsTomlTextIsExact)

_TRA_TargetIntentions() {
	Spec := ConfigTransitionPresentTarget("p", "c")
	AssertEqual(3, Spec.Count)
	AssertEqual("p|1|c", Spec["path"] . "|" . Spec["new_present"] . "|" . Spec["new_content"])
	Old := Map("present", 0)
	AssertTrue(ConfigTransitionPresentTarget("p", "c", Old)["expected_old"] == Old)
	for Bad in ["0", 1, ""]
		AssertThrows(ConfigTransitionPresentTarget.Bind("p", "c", Bad))
	global CONFIG_TRANSITION_HASH_ABSENT
	Absent := ConfigTransitionExpectedOld(0, "")
	AssertEqual(0, Absent["present"])
	AssertEqual(CONFIG_TRANSITION_HASH_ABSENT, Absent["hash"])
	Present := ConfigTransitionExpectedOld(1, "abc", _TRA_Port())
	AssertEqual(1, Present["present"])
	AssertEqual(Format("{:064}", 3), Present["hash"])
	for Arguments in [[2, ""], [-1, ""], ["1", ""], [1, 5], [0, "x"], [1, "x", "no port"]]
		AssertEqual(0, ConfigTransitionExpectedOld(Arguments*))
	Bad := _TRA_Port()
	Bad["hash"] := (*) => "short"
	AssertEqual(0, ConfigTransitionExpectedOld(1, "x", Bad))
}
Test("transition runtime: a target states its new content and the old one it expects", _TRA_TargetIntentions)

_TRA_ResultNeedsOkStatusAndKind() {
	AssertTrue(ConfigTransitionResultIs(Map("status", "ok", "kind", "k"), "k"))
	for Result in [Map("status", "ok", "kind", "other"), Map("status", "fatal", "kind", "k"), Map("kind", "k"),
		Map("status", "ok"), Map("status", "ok", "kind", 1), "ok"]
		AssertFalse(ConfigTransitionResultIs(Result, "k"))
	AssertFalse(ConfigTransitionResultIs(Map("status", "ok", "kind", "1"), 1), "a kind is asked for by name")
}
Test("transition runtime: a result matches only an ok status with that exact kind", _TRA_ResultNeedsOkStatusAndKind)





; ===================================
; ===================================
; ======= 2/ Lease custody ==========
; ===================================
; ===================================

_TRA_ReloadRefusalKeepsTheLeaseOnlyWhenRetained() {
	for Answer in [1, 0, "1", 2] {
		Bundle := _ConfigWriteTerminalTryAcquire([_TRA_Locator()])
		AssertTrue(Bundle is Object)
		try {
			Seen := []
			Rollback(Returned, Given) {
				Seen.Push(Given)
				return Returned
			}
			ConfigTransitionSettleRefusedReload(Rollback.Bind(Answer), Bundle)
			AssertTrue(Seen[1] == Bundle)
			AssertEqual(Answer == 1 && Answer is Integer ? 1 : 0, _ConfigWriteTerminalIsActive() ? 1 : 0, "answer " . Answer)
		} finally _ConfigWriteTerminalRelease(Bundle)
	}
	Bundle := _ConfigWriteTerminalTryAcquire([_TRA_Locator()])
	try {
		Fail(*) {
			throw Error("rollback broke")
		}
		AssertThrows(ConfigTransitionSettleRefusedReload.Bind(Fail, Bundle))
		AssertFalse(_ConfigWriteTerminalIsActive(), "a broken rollback releases the barrier")
	} finally _ConfigWriteTerminalRelease(Bundle)
}
Test("transition runtime: a refused reload releases the barrier unless the rollback retained it",
	_TRA_ReloadRefusalKeepsTheLeaseOnlyWhenRetained)

_TRA_FailedResolutionKeepsAdmissionClosed() {
	for Kind in ["absent", "recovered_old"] {
		Primary := Map("status", "fatal", "kind", "x")
		Resolution := Map("status", "ok", "kind", Kind)
		Result := _ConfigTransitionProtectFailedResolution(Primary, Resolution, "bundle")
		AssertTrue(Result == Primary && Result["rollback"] == Resolution)
		AssertFalse(Result.Has("barrier_retained"), "the old state is back: " . Kind)
	}
	Result := _ConfigTransitionProtectFailedResolution("junk", Map("status", "ok", "kind", "recovered_new"), "bundle")
	AssertEqual("fatal/malformed_primary_result", Result["status"] . "/" . Result["kind"])
	AssertEqual(1, Result["barrier_retained"])
	AssertEqual("bundle", Result["bundle"])
	AssertEqual(1, Result["barrier_registration_failed"], "a bundle nobody issued is not retained")
	AssertFalse(ConfigTransitionRetainBarrier("bundle"))
}
Test("transition runtime: only a restored old state lets the caller release the barrier",
	_TRA_FailedResolutionKeepsAdmissionClosed)

_TRA_FailureIsLoggedAndAnsweredFalse() {
	; A sink, not the ring: once the ring is full its length no longer grows.
	Lines := []
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try {
		AssertEqual(0, ConfigTransitionLogFailure("TRA", Map("status", "retry", "kind", "busy", "detail", "why-text")))
		ConfigTransitionLogFailure("TRA", "junk")
	} finally LoggerClearTestSink()
	Text := ""
	for Line in Lines
		Text .= Line . "`n"
	AssertContains(Text, "Configuration transition failed (retry/busy): why-text")
	AssertContains(Text, "Configuration transition failed (malformed/malformed_result): ")
}
Test("transition runtime: a failure is logged with its status, kind and detail", _TRA_FailureIsLoggedAndAnsweredFalse)





; =================================================
; =================================================
; ======= 3/ Acquisition and boot recovery ========
; =================================================
; =================================================

_TRA_Acquire(Intended, Port, AcquireFn := 0, SettleFn := 0, Locator := "") {
	return ConfigTransitionAcquireLifecycleBundle(Locator == "" ? _TRA_Locator() : Locator, Intended, Port,
		AcquireFn, SettleFn)
}

_TRA_AcquisitionRefusalsAreNamed() {
	Why(Result) => Result["status"] . "/" . Result["kind"]
	Port := _TRA_Port()
	AssertEqual("fatal/invalid_arguments", Why(_TRA_Acquire("no", Port)))
	AssertEqual("fatal/invalid_arguments", Why(_TRA_Acquire([], Port, , , "relative")))
	AssertEqual("fatal/invalid_target_path", Why(_TRA_Acquire(["relative"], Port)))
	AssertEqual("retry/terminal_barrier_busy", Why(_TRA_Acquire([], Port, (*) => 0)))
	Broken(*) {
		throw Error("acquire broke")
	}
	Result := _TRA_Acquire([], Port, Broken)
	AssertEqual("retry/terminal_barrier_failed", Why(Result))
	AssertContains(Result["detail"], "acquire broke")
	for Answer in [0, "1", Broken] {
		Settle := Answer is Func ? Answer : ((Answer, *) => Answer).Bind(Answer)
		Result := _TRA_Acquire([], Port, _ConfigWriteTerminalTryAcquire, Settle)
		AssertEqual("retry/pending_save_unsettled", Why(Result))
		AssertContains(Result["detail"], Answer is Func ? "acquire broke" : "remains non-durable")
		AssertFalse(_ConfigWriteTerminalIsActive(), "the unsettled barrier is released")
	}
}
Test("transition runtime: each refused acquisition says why and holds nothing", _TRA_AcquisitionRefusalsAreNamed)

_TRA_AcquisitionOwnsEveryIntendedPath() {
	Target := _TRA_Locator() . ".config"
	Asked := []
	Acquire(Paths) {
		Asked.Push(Paths*)
		return _ConfigWriteTerminalTryAcquire(Paths)
	}
	Result := _TRA_Acquire([Target], _TRA_Port(), Acquire, (*) => 1)
	try {
		AssertEqual("ok/bundle_acquired", Result["status"] . "/" . Result["kind"])
		AssertEqual("absent", Result["recovery_kind"])
		AssertEqual(2, Asked.Length)
		AssertEqual(Target, Asked[2])
		AssertTrue(_ConfigWriteTerminalIsActive())
	} finally _ConfigWriteTerminalRelease(Result["bundle"])
}
Test("transition runtime: an acquired bundle owns the locator and every target", _TRA_AcquisitionOwnsEveryIntendedPath)

_TRA_BootRecoveryAnswers() {
	Why(Result) => Result["status"] . "/" . Result["kind"]
	Locator := _TRA_Locator()
	AssertEqual("fatal/invalid_arguments", Why(ConfigTransitionRecoverAtBoot("relative", _TRA_Port())))
	AssertEqual("ok/absent", Why(ConfigTransitionRecoverAtBoot(Locator, _TRA_Port())))
	AssertEqual("quarantine/wal_malformed", Why(ConfigTransitionRecoverAtBoot(Locator, _TRA_Port(1, "junk"))))
	AssertEqual(1, ConfigTransitionRecoverAtBootOrThrow(Locator, _TRA_Port()))
	Message := ""
	try ConfigTransitionRecoverAtBootOrThrow(Locator, _TRA_Port(1, "junk"))
	catch as Err
		Message := Err.Message
	AssertContains(Message, "refused before paths.toml read (quarantine/wal_malformed): ")
}
Test("transition runtime: boot goes on without a journal and stops on a bad one", _TRA_BootRecoveryAnswers)
