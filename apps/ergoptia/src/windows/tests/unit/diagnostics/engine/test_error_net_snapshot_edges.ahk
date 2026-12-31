; tests/unit/diagnostics/engine/test_error_net_snapshot_edges.ahk

; ==============================================================================
; MODULE: Error Net And Snapshot Edge Tests (Windows)
; DESCRIPTION:
; What the error net does when the input state is not there yet, when nothing
; is stuck and when a stale report releases its fault; what the cheap crash
; snapshot and the boot line say of the machine.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Cleanup =======
; ==========================
; ==========================

; Before the tap-hold ledger and the layer flags exist there is nothing to
; release, which is a proven release, and no flag may be read.
_ENSE_EarlyCleanup() {
	global _TH_SyntheticHeldKeys, CapsWordEnabled, LayerEnabled
	SavedKeys := IsSet(_TH_SyntheticHeldKeys) ? _TH_SyntheticHeldKeys : unset
	SavedCaps := IsSet(CapsWordEnabled) ? CapsWordEnabled : unset
	SavedLayer := IsSet(LayerEnabled) ? LayerEnabled : unset
	try {
		_TH_SyntheticHeldKeys := 0
		CapsWordEnabled := unset
		LayerEnabled := unset
		Result := _ErgoptiFatalInputCleanup(0, (*) => 0)
		AssertEqual(true, Result["synthetic_released"])
		AssertFalse(IsSet(CapsWordEnabled), "an absent flag is not created")
		AssertContains(_ENR_Logged(), "capsword_was_active=false, layer_was_active=false")
	} finally {
		_TH_SyntheticHeldKeys := IsSet(SavedKeys) ? SavedKeys : unset
		CapsWordEnabled := IsSet(SavedCaps) ? SavedCaps : unset
		LayerEnabled := IsSet(SavedLayer) ? SavedLayer : unset
	}
}
Test("error net: a fault before the input state exists cleans up nothing (error-net-early)",
	_LEX_Isolated.Bind(_ENSE_EarlyCleanup))





; ==========================================
; ==========================================
; ======= 2/ A Ready Driver's Errors =======
; ==========================================
; ==========================================

; The menu mask is a key sent to the system: with no Alt or Win stuck, none goes.
_ENSE_NoMaskBody() {
	Seen := []
	Previous := A_MenuMaskKey
	Hook := InputHook("V L0")
	Hook.KeyOpt("{All}", "N")
	Hook.OnKeyDown := (Self, Vk, Sc) => Seen.Push(Vk)
	A_MenuMaskKey := "vkE8"
	Hook.Start()
	try {
		_ENR_Raise(ValueError("ense-mask-marker", "Site"), 1)
		Sleep(100) ; host-bound: the hook reports on the message loop
		for Vk in Seen
			AssertTrue(Vk != 0xE8, "no menu mask without a stuck Alt or Win")
		; The hook does hear this process's own sends.
		SendEvent("{Blind}{vkE8}")
		Sleep(100) ; host-bound: the hook reports on the message loop
		Heard := false
		for Vk in Seen
			Heard := Heard || Vk = 0xE8
		AssertTrue(Heard, "the observation would have seen the mask")
	} finally {
		Hook.Stop()
		A_MenuMaskKey := Previous
	}
}
Test("error net: no menu mask is sent when no Alt or Win is stuck (error-net-mask)", _ENR_Ready.Bind(_ENSE_NoMaskBody))

_ENSE_StaleRelease() {
	Cache := Map()
	Release := _ErgoptiRememberErrorReport(Cache, "sig", 10)
	Newer := _ErgoptiRememberErrorReport(Cache, "sig", 10)
	AssertEqual(false, Release.Call(), "an older report releases nothing")
	AssertEqual(1, Cache.Count)
	AssertEqual(true, Newer.Call())
	AssertEqual(false, Newer.Call(), "a fault already released is not released twice")
}
Test("error net: only the retained report releases its fault (error-net-release)", _ENSE_StaleRelease)

_ENSE_PlainThrow() {
	AssertEqual("Uncaught String in  (:): {1}", _ErrorNet_UncaughtTemplate("thrown text"),
		"a thrown value without a site names none")
}
Test("error net: a thrown value without a site is named by its type (error-net-template)", _ENSE_PlainThrow)





; =================================
; =================================
; ======= 3/ Cheap Snapshot =======
; =================================
; =================================

_ENSE_Machine() {
	global _HealthCheckStartMs
	Had := IsSet(_HealthCheckStartMs), Saved := Had ? _HealthCheckStartMs : 0
	try {
		LoggerInfo("SnapshotTest", "ense-first-line")
		LoggerInfo("SnapshotTest", "ense-second-line")
		_HealthCheckStartMs := A_TickCount - 1000000
		Snapshot := _CrashReport_CheapSnapshot(ValueError("x"))
		AssertTrue(Snapshot["uptime_sec"] = "1000", "uptime in seconds: " . Snapshot["uptime_sec"])
		AssertContains(Snapshot["log_tail"], "ense-first-line")
		AssertTrue(InStr(Snapshot["log_tail"], "`n") > 0, "the log tail keeps one line per entry")
		AssertContains(Snapshot["log_tail"], "ense-second-line")
		AssertEqual(A_ScreenWidth . "x" . A_ScreenHeight, Snapshot["screen_res"])
	} finally _HealthCheckStartMs := Had ? Saved : unset
}
Test("error net: the cheap snapshot carries the uptime, screen and log tail (error-net-snapshot)",
	_LEX_Isolated.Bind(_ENSE_Machine))

; A thrown value can carry an object, or a part that refuses to be read. That part is
; left blank: the report was lost whole for it.
_ENSE_UnreadableParts() {
	Parts := Map("Message", "error_msg", "Extra", "error_extra", "What", "error_what", "Line", "error_line",
		"File", "error_file", "Stack", "stack_trace")
	for Name, Field in Parts {
		Whole := ValueError("m", "Site"), Whole.Extra := "x"
		Expected := _CrashReport_CheapSnapshot(Whole)
		for Kind, Value in Map("an object", { Value: Map() }, "a refusal", { Get: (*) => _ENSE_Refuse() }) {
			Err := ValueError("m", "Site"), Err.Extra := "x"
			Err.File := Whole.File, Err.Line := Whole.Line, Err.Stack := Whole.Stack
			Err.DefineProp(Name, Value)
			Snapshot := _CrashReport_CheapSnapshot(Err)
			for , Other in Parts
				AssertEqual(Other == Field ? "" : Expected[Other], Snapshot[Other], Name . " is " . Kind . ": " . Other)
			AssertTrue(_CrashReport_ToWorkerJson(Snapshot) != "", "and the report can be sent")
		}
	}
}
_ENSE_Refuse() {
	throw Error("not readable")
}
Test("error net: a part of the error that cannot be read costs only itself (error-net-unreadable-part)", _ENSE_UnreadableParts)

_ENSE_BootLocale() {
	AssertTrue(I18nGetLocale() != "")
	AssertEqual(I18nGetLocale(), DiagSnapshot_Collect(1)["locale"])
}
Test("diagnostic snapshot: the boot line names the active locale (snapshot-locale)", _ENSE_BootLocale)





; ================================
; ================================
; ======= 4/ Built Reports =======
; ================================
; ================================

; A part of an error that is no text leaves its field empty, never a stand-in.
_ENSE_UnprintableParts() {
	Err := ValueError("ense-parts", "Site")
	for Name in ["Extra", "What", "Line", "File"]
		Err.%Name% := Map()
	Report := CrashReport_Build(Err)
	for Field in ["error_extra", "error_what", "error_line", "error_file"]
		AssertEqual("", Report[Field], Field)
}
Test("crash report: a part that is no text stays empty (crash-report-parts)", _ENSE_UnprintableParts)
