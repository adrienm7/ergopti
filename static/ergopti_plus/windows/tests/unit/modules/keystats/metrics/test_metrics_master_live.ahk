; tests/unit/modules/keystats/metrics/test_metrics_master_live.ahk

; ==============================================================================
; MODULE: Metrics Master Switch Live Tests
; DESCRIPTION:
; The metrics master switch follows in place: the committed switch starts or
; drains keystats and its capture modules without the reload it used to need,
; and a follow that refuses falls back to that reload. The keystats side runs
; in a child process (test_keystats_live_restart_native.ahk).
; ==============================================================================

#Requires AutoHotkey v2.0

global _MML_Follows := []
global _MML_FollowResult := true
global _MML_ReloadCalls := 0
global _MML_RebuildCalls := 0

_MML_Reset(FollowResult) {
	global _MML_Follows, _MML_FollowResult, _MML_ReloadCalls, _MML_RebuildCalls
	_MML_Follows := []
	_MML_FollowResult := FollowResult
	_MML_ReloadCalls := 0
	_MML_RebuildCalls := 0
}

_MML_Writer(Path, Updates) {
	return 1
}

_MML_Notify(Message, Options) {
	return 1
}

_MML_Follow(Enabled) {
	global _MML_Follows, _MML_FollowResult
	_MML_Follows.Push(Enabled)
	return _MML_FollowResult
}

_MML_Reload() {
	global _MML_ReloadCalls
	_MML_ReloadCalls += 1
	return 1
}

_MML_Rebuild() {
	global _MML_RebuildCalls
	_MML_RebuildCalls += 1
	return 1
}

; Runs one switch of the master through a real configuration commit.
_MML_Switch(Target, FollowResult) {
	global ConfigurationFile, _SaveFullConfigReady
	SavedPath := ConfigurationFile
	HadReady := IsSet(_SaveFullConfigReady)
	SavedReady := HadReady ? _SaveFullConfigReady : false
	SavedEnabled := MetricsShortcuts.enabled
	Fixture := 0
	try {
		Fixture := _ScopeOwnerFixture('[metrics]`nenabled = ' . (Target ? "false" : "true") . '`n')
		ConfigurationFile := Fixture.path
		_SaveFullConfigReady := true
		MetricsShortcuts.enabled := !Target
		_MML_Reset(FollowResult)
		Applied := _MetricsSetEnabledLive(Target, _MML_Writer, _MML_Notify,
			_MML_Follow, _MML_Reload, _MML_Rebuild)
		return { applied: Applied, enabled: MetricsShortcuts.enabled }
	} finally {
		ConfigurationFile := SavedPath
		_SaveFullConfigReady := HadReady ? SavedReady : unset
		MetricsShortcuts.enabled := SavedEnabled
		if Fixture is Object
			_ScopeOwnerCleanup(Fixture)
	}
}

_MML_SwitchFollowsWithoutReload() {
	for Target in [true, false] {
		Result := _MML_Switch(Target, true)
		AssertTrue(Result.applied, "the committed switch must be applied")
		AssertEqual(Target, Result.enabled, "the switch publishes the committed state")
		AssertEqual(1, _MML_Follows.Length, "the driver follows the switch once")
		AssertEqual(Target, _MML_Follows[1], "the driver follows the committed state")
		AssertEqual(0, _MML_ReloadCalls, "a followed switch must not reload the driver")
		AssertEqual(1, _MML_RebuildCalls, "the tray shows the followed switch")
	}
}
Test("metrics-master-live-20261212: the master switch follows in place without a reload",
	_MML_SwitchFollowsWithoutReload)

_MML_RefusedFollowFallsBackToReload() {
	for Target in [true, false] {
		Result := _MML_Switch(Target, false)
		AssertTrue(Result.applied, "the reload applies the committed switch")
		AssertEqual(1, _MML_Follows.Length)
		AssertEqual(1, _MML_ReloadCalls, "a refused follow must fall back to the reload")
		AssertEqual(0, _MML_RebuildCalls, "the reload rebuilds the tray, not the follow")
	}
}
Test("metrics-master-live-20261212: a refused follow falls back to the reload",
	_MML_RefusedFollowFallsBackToReload)
