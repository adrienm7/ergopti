; tests/fixtures/core/lifecycle/entry_probe_rejections.ahk

; ==============================================================================
; MODULE: A Boot Whose Parts Refuse
; DESCRIPTION:
; Makes one owner after another refuse or fail while the real entry file boots,
; so one child process shows what each refusal is told and where the boot goes.
; ==============================================================================

#Requires AutoHotkey v2.0

EntryProbe_Throw(Text, *) {
	throw Error(Text)
}

EntryProbe_ArmRejections() {
	Original := EntryOriginal(HotstringEngineInit)
	EntryReplace(HotstringEngineInit, (Values*) => (Original(Values*), EntryProbe_UnreadLayout()))
	EntryReplace(EnsurePersonalShortcutsFile, (*) => false)
	Parse := EntryOriginal(ParseConfigTomlFile)
	EntryReplace(ParseConfigTomlFile, (Values*) => EntryProbe_UnreadableOnce(Parse(Values*)))
	Ensured := EntryOriginal(EnsureUserConfigsExist)
	EntryReplace(EnsureUserConfigsExist, (Values*) => (Ensured(Values*), EntryProbe_MissingOnce()))
	EntryReplace(Ui_MsgBox, (Text, Title, Options := "", *) => EntryFact("message_box", Title . "|" . Options . "|" . Text))
	EntryReplace(DiagSnapshot_EarlyLine, EntryProbe_Throw.Bind("environment refused"))
	HookDispatcher.DefineProp("Start", {call: (*) => false})
	EntryReplace(KL_Init, EntryProbe_Throw.Bind("metrics refused"))
	EntryReplace(KL_IngestStart, (*) => false)
	EntryReplace(AppIdentity_SetProcess, EntryProbe_Throw.Bind("identity refused"))
	EntryReplace(KL_CaptureStart, (*) => ["sensor one"])
	EntryReplace(ShortcutSequencesStart, EntryProbe_Throw.Bind("sequences refused"))
	EntryReplace(ConfigMigrateBootReadsClose, (*) => false)
	EntryReplace(ConfigTomlBootReadsRelease, EntryProbe_NotQuarantined)
	EntryReplace(PauseLayoutSwitch_ApplyStartup, (Paused) => (EntryFact("startup_layout", Paused), Suspend(true), false))
	Report := EntryOriginal(PerfBudget_Report)
	EntryReplace(PerfBudget_Report, (Values*) => Values[1] == "BootProfile" && Values[2] == "boot" ? EntryProbe_Throw("budget refused") : Report(Values*))
	EntryReplace(DiagSnapshot_Emit, EntryProbe_Throw.Bind("snapshot refused"))
	EntryReplace(ReloadTimingComplete, EntryProbe_Throw.Bind("timing refused"))
	EntryReplace(DriverControl_Start, EntryProbe_Throw.Bind("control refused"))
	EntryReplace(DevSource_Root, EntryProbe_Throw.Bind("source refused"))
	EntryReplace(FieldReport_ShowInterruptedRun, EntryProbe_Throw.Bind("notice refused"))
	EntryReplace(BootProfile_OpenStageNames, (*) => "left open")
	EntryReplace(BootClockCpuMs, (*) => -1)
	LoggerPrepareShutdown.DefineProp("Call", {call: EntryProbe_LogsStuck})
}

; The next question is which layout a driver that is not paused starts with.
EntryProbe_NotQuarantined(*) {
	global _DriverSmokeInputQuarantined := false
	Suspend(false)
	return false
}

EntryProbe_LogsStuck(Self, &Refusal) {
	global _ConfigBootReadFailed
	EntryFact("saves_blocked", _ConfigBootReadFailed)
	Refusal := Map("phase", "test", "flush_active", 1, "force_flush_pending", 0, "append_owners", 0,
		"append_debts", 0, "append_repairs", 0, "main_lines", 0, "error_lines", 0, "last_append_failure", "")
	return false
}

EntryProbe_UnreadLayout() {
	global _ALTGR_LAYOUT_PROBE
	_ALTGR_LAYOUT_PROBE := _ALTGR_LAYOUT_PROBE.Clone()
	_ALTGR_LAYOUT_PROBE["source"] := "unresolved"
}

; The hotstrings register, but their receipt says one set is missing.
EntryProbe_ArmIncomplete() {
	Original := EntryOriginal(RegisterAllHotstrings)
	EntryReplace(RegisterAllHotstrings, (Values*) => EntryProbe_Incomplete(Original(Values*)))
}
EntryProbe_Incomplete(Receipt) {
	Receipt["complete"] := false
	return Receipt
}

; The next question, the entry file's own guard, is answered « missing ».
EntryProbe_MissingOnce() {
	EntryReplace(ManifestEnsureLoaded, (*) => (ManifestEnsureLoaded.DeleteProp("Call"), false))
}

; The entry asks right after its snapshot whether that file could be read.
EntryProbe_UnreadableOnce(Snapshot) {
	ParseConfigTomlFile.DeleteProp("Call")
	EntryReplace(TOML_UnreadableFile, (*) => (TOML_UnreadableFile.DeleteProp("Call"), true))
	return Snapshot
}
