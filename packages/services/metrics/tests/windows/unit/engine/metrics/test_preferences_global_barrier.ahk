; tests/unit/metrics/engine/metrics/test_preferences_global_barrier.ahk

; ==============================================================================
; MODULE: Metrics Preference Global Barrier Tests
; DESCRIPTION:
; Proves that every legacy metrics preference path loses cleanly to an
; unrelated terminal configuration transition. No writer, live publisher or
; reload may run after refusal, including filters, app exclusions,
; the master toggle and the retained color preference.
; ==============================================================================

#Requires AutoHotkey v2.0

global _MPGB_WriteCalls := 0
global _MPGB_NotifyCalls := 0
global _MPGB_ReloadCalls := 0
global _MPGB_Notifications := []
global _MPGB_NotifyCritical := []
global _MPGB_ReloadCritical := []

_MPGB_ResetFakes() {
	global _MPGB_WriteCalls, _MPGB_NotifyCalls, _MPGB_ReloadCalls
	global _MPGB_Notifications
	global _MPGB_NotifyCritical, _MPGB_ReloadCritical
	_MPGB_WriteCalls := 0
	_MPGB_NotifyCalls := 0
	_MPGB_ReloadCalls := 0
	_MPGB_Notifications := []
	_MPGB_NotifyCritical := []
	_MPGB_ReloadCritical := []
}

_MPGB_Writer(Path, Updates) {
	global _MPGB_WriteCalls
	_MPGB_WriteCalls += 1
	return 1
}

_MPGB_Notify(Message, Options) {
	global _MPGB_NotifyCalls, _MPGB_Notifications, _MPGB_NotifyCritical
	_MPGB_NotifyCalls += 1
	_MPGB_NotifyCritical.Push(A_IsCritical)
	_MPGB_Notifications.Push({ message: Message, options: Options })
	return 1
}

_MPGB_ThrowingNotify(Message, Options) {
	global _MPGB_NotifyCalls
	_MPGB_NotifyCalls += 1
	throw Error("injected notification failure")
}

_MPGB_Reload() {
	global _MPGB_ReloadCalls, _MPGB_ReloadCritical
	_MPGB_ReloadCalls += 1
	_MPGB_ReloadCritical.Push(A_IsCritical)
	return 1
}

_MPGB_ThrowingReload() {
	global _MPGB_ReloadCalls
	_MPGB_ReloadCalls += 1
	throw Error("injected reload failure")
}

_MPGB_UnrelatedTerminalRefusesEveryPreferenceBeforeEffects() {
	global ConfigurationFile, _SaveFullConfigReady
	global _MPGB_WriteCalls, _MPGB_NotifyCalls, _MPGB_ReloadCalls
	SavedPath := ConfigurationFile
	HadReady := IsSet(_SaveFullConfigReady)
	SavedReady := HadReady ? _SaveFullConfigReady : false
	SavedPrivate := MetricsFilters.private_browsing
	SavedSecure := MetricsFilters.secure_field
	SavedSystemAuth := MetricsFilters.system_auth
	SavedApps := MetricsFilters.disabled_apps
	SavedEnabled := MetricsShortcuts.enabled
	Bundle := false
	try {
		ConfigurationFile := A_Temp . "\ergopti_metrics_preferences.toml"
		_SaveFullConfigReady := true
		MetricsFilters.private_browsing := true
		MetricsFilters.secure_field := false
		MetricsFilters.system_auth := true
		MetricsFilters.disabled_apps := Map("retained.exe", true)
		MetricsShortcuts.enabled := false
		_MPGB_ResetFakes()
		Bundle := _ConfigWriteTerminalTryAcquire(
			[A_Temp . "\ergopti_unrelated_terminal_paths.toml"])
		AssertTrue(Bundle is Object)

		for Prop in ["private_browsing", "secure_field", "system_auth"] {
			AssertFalse(_MetricsToggleFilterLive(Prop, _MPGB_Writer,
				_MPGB_Notify, _MPGB_Reload))
		}
		AssertFalse(_MetricsSaveAppPickerLive(["candidate.exe"],
			_MPGB_Writer, _MPGB_Notify, _MPGB_Reload))
		AssertFalse(_MetricsSetEnabledLive(true, _MPGB_Writer,
			_MPGB_Notify, _MPGB_Reload, _MPGB_Reload))

		AssertEqual(0, _MPGB_WriteCalls,
			"the unrelated terminal barrier must refuse before every metrics writer")
		AssertEqual(0, _MPGB_ReloadCalls,
			"a refused metrics commit must never request a nested reload")
		AssertEqual(5, _MPGB_NotifyCalls,
			"every refused user preference must surface one visible failure")
		AssertTrue(MetricsFilters.private_browsing)
		AssertFalse(MetricsFilters.secure_field)
		AssertTrue(MetricsFilters.system_auth)
		AssertEqual(1, MetricsFilters.disabled_apps.Count)
		AssertTrue(MetricsFilters.disabled_apps.Has("retained.exe"))
		AssertFalse(MetricsFilters.disabled_apps.Has("candidate.exe"))
		AssertFalse(MetricsShortcuts.enabled)
	} finally {
		if (Bundle is Object)
			_ConfigWriteTerminalRelease(Bundle)
		ConfigurationFile := SavedPath
		_SaveFullConfigReady := HadReady ? SavedReady : unset
		MetricsFilters.private_browsing := SavedPrivate
		MetricsFilters.secure_field := SavedSecure
		MetricsFilters.system_auth := SavedSystemAuth
		MetricsFilters.disabled_apps := SavedApps
		MetricsShortcuts.enabled := SavedEnabled
		_MPGB_ResetFakes()
	}
}

Test("metrics-preferences-global-barrier-20260813: unrelated terminal refusal "
	. "has zero writer, unchanged live state and no reload",
	_MPGB_UnrelatedTerminalRefusesEveryPreferenceBeforeEffects)

_MPGB_ThrownReloadIsConfined() {
	global _MPGB_ReloadCalls
	_MPGB_ResetFakes()
	AssertFalse(_MetricsReloadAfterCommit(1, _MPGB_ThrowingReload),
		"a thrown reload adapter must be reported as a false callback result")
	AssertEqual(1, _MPGB_ReloadCalls)
}

Test("metrics-preferences-global-barrier-20260813: thrown reload callback "
	. "cannot escape the menu action",
	_MPGB_ThrownReloadIsConfined)

_MPGB_InheritedCriticalStopsAtMetricsEffects() {
	global _MPGB_ReloadCritical
	SavedCritical := A_IsCritical
	try {
		_MPGB_ResetFakes()
		Critical("On")
		AssertTrue(_MetricsReloadAfterCommit(1, _MPGB_Reload))
		AssertTrue(A_IsCritical,
			"the metrics reload action must restore inherited Critical")
		Critical("Off")
		AssertEqual(1, _MPGB_ReloadCritical.Length)
		AssertEqual(0, _MPGB_ReloadCritical[1],
			"the post-commit metrics reload must run interruptibly")
	} finally {
		Critical("Off")
		_MPGB_ResetFakes()
		Critical(SavedCritical)
	}
}
Test("metrics-preferences-global-barrier-20260813: reload "
	. "defuses inherited Critical (metrics-postcommit-inherited-critical)",
	_MPGB_InheritedCriticalStopsAtMetricsEffects)
