; tests/unit/diagnostics/ui/healthcheck/test_collectors.ahk

; ==============================================================================
; MODULE: Diagnostics Collectors
; DESCRIPTION:
; The synchronous sections of the window: unknown values are left out, device
; paths reduce to bus and ids, the feature, coverage and AI rows are exact and
; the recent issues are bounded.
; ==============================================================================

#Requires AutoHotkey v2.0

_HCC_Raise() {
	throw Error("synthetic read failure")
}

_HCC_Values() {
	AssertEqual(5, _HealthCheck_Read("x", () => 5))
	AssertEqual("", _HealthCheck_Read("x", _HCC_Raise))
	Section := Map()
	_HealthCheck_Put(Section, "empty", "")
	_HealthCheck_Put(Section, "zero", 0)
	_HealthCheck_Put(Section, "text", "a")
	_HealthCheck_Put(Section, "list", [])
	AssertFalse(Section.Has("empty"))
	AssertEqual(3, Section.Count)
	AssertEqual(0, Section["zero"])
	AssertEqual("", _HealthCheck_Dirname(""))
	AssertEqual("C:\a\b", _HealthCheck_Dirname("C:\a\b\c.log"))
}
Test("diagnostics collectors: an unreadable fact is left out (healthcheck-collector-values)", _HCC_Values)

_HCC_DeviceBus() {
	Bus := _HealthCheck_DeviceBus
	AssertEqual("bluetooth", Bus("\\?\HID#BTHENUM#x"))
	AssertEqual("bluetooth", Bus("\\?\HID#BTHLEDevice#VID_1234"), "bluetooth wins over a vendor id")
	AssertEqual("bluetooth", Bus("\\?\HID#{00001124-0000-1000-8000-00805f9b34fb}_VID&1"))
	AssertEqual("usb", Bus("\\?\HID#vid_046d&PID_c52b#7"))
	AssertEqual("other", Bus("\\?\HID#VID_04&PID_1"), "a vendor id has four hex digits")
	for Internal in ["\\?\ACPI#PNP0303", "\\?\HID#ELAN0501", "\\?\hid#SYNA30", "\\?\HID#MSFT0001",
		"\\?\HID#ConvertedDevice&Col01"]
		AssertEqual("internal", Bus(Internal), Internal)
	AssertEqual("other", Bus("\\?\HID#FOO"))
	AssertEqual("other", Bus("x\\?\ACPI#PNP0303"), "the internal prefix starts the path")
}
Test("diagnostics collectors: a device path reduces to its bus (healthcheck-device-bus)", _HCC_DeviceBus)

_HCC_Unavailable() {
	Gaps := [Map("path", "z.last", "platforms", ["ahk", "hs", "linux"], "reason_key", "why.z"),
		Map("path", "a.first", "platforms", ["hs"], "reason_key", ""),
		Map("path", "B.upper", "platforms", ["linux"]),
		Map("path", "m.mid", "platforms", [], "reason_key", 4)]
	Items := _HealthCheck_Unavailable(Gaps)["items"]
	Text := ""
	for Item in Items
		Text .= Item["feature"] . "[" . Item["platforms"] . "]" . Item.Get("reason", "-") . ";"
	AssertEqual("B.upper[Linux]-;a.first[macOS]-;m.mid[]-;z.last[Windows, macOS, Linux]why.z;", Text)
	AssertThrows(() => _HealthCheck_Unavailable([Map("path", "p", "platforms", ["beos"])]))
}
Test("diagnostics collectors: platform gaps are sorted by feature (healthcheck-unavailable-order)",
	_HCC_Unavailable)

_HCC_Owner(Available := true, Enabled := true) {
	return Map("available", Available, "enabled", Enabled, "backend", "ollama", "profile_id", "p1", "model", "")
}

_HCC_LlmAndAi() {
	Owner := _HCC_Owner()
	AssertTrue(_HealthCheck_LlmOwner(() => Owner) == Owner)
	AssertEqual(0, _HealthCheck_LlmOwner(() => _HCC_Owner(false)))
	AssertEqual(0, _HealthCheck_LlmOwner(() => "x"))
	AssertEqual(0, _HealthCheck_LlmOwner(() => Map("enabled", true)))
	for Key in ["enabled", "backend", "profile_id", "model"] {
		Broken := _HCC_Owner()
		Broken.Delete(Key)
		AssertThrows(_HealthCheck_LlmOwner.Bind(((Value) => Value).Bind(Broken)), Key)
	}
	Ai := _HealthCheck_Ai(() => Owner)
	AssertEqual(3, Ai.Count, "an empty model is left out")
	AssertEqual(1, Ai["ai_enabled"])
	AssertEqual("ollama", Ai["ai_backend"])
	AssertEqual("p1", Ai["ai_profile"])
	AssertEqual(0, _HealthCheck_Ai(() => _HCC_Owner(true, false))["ai_enabled"])
	AssertEqual(0, _HealthCheck_Ai(() => _HCC_Owner(false)).Count)
}
Test("diagnostics collectors: the AI section comes from the published owner (healthcheck-ai-owner)", _HCC_LlmAndAi)

_HCC_Switches(Llm, Keystats) {
	Items := _HealthCheck_Features(Llm, Keystats)["items"]
	Out := Map()
	for Item in Items
		Out[Item["id"]] := Item["enabled"]
	return Out
}

_HCC_Features() {
	global Features
	Had := IsSet(Features), Saved := Had ? Features : 0
	try {
		Features := Map("gestures", Map("enabled", 1))
		All := _HCC_Switches(() => _HCC_Owner(true, false), () => Map("enabled", 1))
		AssertEqual(7, All.Count)
		for Id in ["hotstrings", "shortcuts", "tapholds", "layout"]
			AssertTrue(All.Has(Id), Id)
		AssertEqual(1, All["gestures"])
		AssertEqual(0, All["llm"])
		AssertEqual(1, All["metrics"])
		Features := Map("gestures", Map())
		Off := _HCC_Switches(() => _HCC_Owner(false), () => Map())
		AssertEqual(0, Off["gestures"])
		AssertFalse(Off.Has("llm"))
		AssertFalse(Off.Has("metrics"))
		AssertEqual(0, _HCC_Switches(() => _HCC_Owner(false), () => Map("enabled", 0))["metrics"], "turned off")
		Features := Map("gestures", 1)
		None := _HCC_Switches(() => _HCC_Owner(true, true), () => "x")
		AssertFalse(None.Has("gestures"))
		AssertEqual(1, None["llm"])
		AssertFalse(None.Has("metrics"))
	} finally {
		if Had
			Features := Saved
	}
}
Test("diagnostics collectors: each feature switch has one row (healthcheck-feature-switches)", _HCC_Features)

_HCC_Hook() {
	Health := Map("keys_seen", 11, "injected_armed", 12, "reinstalls", 13, "reinstall_failures", 14,
		"last_failure_error", 15)
	Input := _HealthCheck_Input(() => Health)
	AssertEqual(1, Input["hook_installed"])
	AssertEqual(11, Input["hook_events_seen"])
	AssertEqual(12, Input["hook_foreign_injections"])
	AssertEqual(13, Input["hook_front_reinstalls"])
	AssertEqual(14, Input["hook_front_reinstall_failures"])
	AssertEqual(15, Input["hook_last_error"])
	AssertEqual(0, Input["paused"])
	for Key in ["shift", "ctrl", "alt", "altgr", "meta", "caps_lock"]
		AssertTrue(Input.Has(Key), Key)
	Failing := _HealthCheck_Input(_HCC_Raise)
	AssertEqual(0, Failing["hook_installed"])
	AssertFalse(Failing.Has("hook_events_seen"))
}
Test("diagnostics collectors: hook counters are reported or the hook is absent (healthcheck-input-hook)", _HCC_Hook)

_HCC_RingIssues() {
	global LOGGER_RING_BUFFER, LOGGER_RING_CURSOR
	SavedRing := LOGGER_RING_BUFFER, SavedCursor := LOGGER_RING_CURSOR
	try {
		LOGGER_RING_BUFFER := ["[INFO] a", "[WARNING] b", "[DEBUG] c", "[ERROR] d", "[WARNING] e"]
		LOGGER_RING_CURSOR := 0
		AssertEqual("[WARNING] b,[ERROR] d,[WARNING] e", _HC_Join(_HealthCheck_RingIssues(3), ","))
		AssertEqual("[WARNING] b,[ERROR] d,[WARNING] e", _HC_Join(_HealthCheck_RingIssues(4), ","))
		AssertEqual("[ERROR] d,[WARNING] e", _HC_Join(_HealthCheck_RingIssues(2), ","))
	} finally {
		LOGGER_RING_BUFFER := SavedRing, LOGGER_RING_CURSOR := SavedCursor
	}
}
Test("diagnostics collectors: the ring answers its newest problems (healthcheck-ring-issues)", _HCC_RingIssues)

_HCC_Tail() {
	Limits := _HealthCheck_RecentIssueLimits()
	AssertEqual(65536, Limits["tail_max_bytes"])
	AssertEqual(50, Limits["max_entries"])
	AssertTrue(_HealthCheck_RecentIssueLimits() == Limits, "read once")
	Path := A_Temp . "\hc-tail-" . A_TickCount . "-" . Random(1, 99999)
	AssertEqual(0, _HealthCheck_ReadTail(Path, 10))
	try {
		FileAppend("0123456789", Path, "UTF-8-RAW")
		Part := _HealthCheck_ReadTail(Path, 4)
		AssertEqual("6789", Part["chunk"])
		AssertEqual(0, Part["at_file_start"])
		Whole := _HealthCheck_ReadTail(Path, 10)
		AssertEqual("0123456789", Whole["chunk"])
		AssertEqual(1, Whole["at_file_start"])
		AssertEqual(1, _HealthCheck_ReadTail(Path, 11)["at_file_start"])
		AssertEqual(0, _HealthCheck_ReadTail(Path, 9)["at_file_start"])
		FileOpen(Path, "w").Close()
		AssertEqual("", _HealthCheck_ReadTail(Path, 4)["chunk"])
	} finally {
		try FileDelete(Path)
	}
	AssertEqual("", _HealthCheck_DecodeTail(Buffer(1, 65), 0))
	AssertEqual("A", _HealthCheck_DecodeTail(Buffer(1, 65), 1))
}
Test("diagnostics collectors: the errors tail is read by bytes (healthcheck-tail-read)", _HCC_Tail)

_HCC_ParseTail() {
	Head := "2026-01-02 03:04:05:006 "
	Parse(Chunk, Start := true, Max := 9) => _HC_Join(_HealthCheck_ParseErrorsTail(Chunk, Start, Max), "|")
	Warn := Head . "[WARNING] w", Info := Head . "[INFO] i", Err := Head . "[ERROR] e"
	AssertEqual(Warn . "`ncont|" . Err, Parse(Warn . "`r`ncont`n`n" . Info . "`nskipped`n" . Err))
	AssertEqual(Err, Parse(Warn . "`n" . Err, false), "a read inside a line drops it")
	AssertEqual(Err, Parse("orphan`r" . Err))
	AssertEqual(Err, Parse(Warn . "`n" . Err, true, 1))
	AssertEqual(Warn . "|" . Err, Parse(Warn . "`n" . Err, true, 2))
	AssertEqual(Warn, Parse(Chr(0xFEFF) . Warn))
}
Test("diagnostics collectors: errors-file entries keep their continuation lines (healthcheck-tail-parse)",
	_HCC_ParseTail)

_HCC_Machine() {
	Memory := _HealthCheck_Memory()
	AssertTrue(Memory["total"] >= Memory["free"] && Memory["free"] > 0)
	AssertTrue(_HealthCheck_ProcessMemory() > 1048576)
	AssertEqual(MonitorGetCount(), _HealthCheck_Displays().Length)
	MonitorGet(MonitorGetPrimary(), &Left, &Top, &Right, &Bottom)
	AssertEqual((Right - Left) . "×" . (Bottom - Top) . " @" . Round(A_ScreenDPI / 96 * 100) . "% (main)",
		_HealthCheck_Displays()[MonitorGetPrimary()])
	Hardware := _HealthCheck_Hardware()
	AssertEqual(Trim(RegRead("HKLM\HARDWARE\DESCRIPTION\System\CentralProcessor\0", "ProcessorNameString")), Hardware["cpu"])
	AssertEqual(Integer(EnvGet("NUMBER_OF_PROCESSORS")), Hardware["cpu_cores"])
	AssertEqual(Memory["total"], Hardware["ram_total"])
	AssertEqual(MonitorGetCount(), Hardware["displays"].Length)
	System := _HealthCheck_System(false, 77)
	AssertEqual(77, System["uptime"])
	AssertEqual(A_IsAdmin ? 1 : 0, System["elevated"])
	AssertFalse(System.Has("running_apps"))
	AssertTrue(System["ram_free"] > 0 && System["process_memory"] > 1048576)
	Detailed := _HealthCheck_System(true, 1)
	AssertTrue(Detailed["running_apps"] is Array)
}
Test("diagnostics collectors: memory, displays and load are measured (healthcheck-machine-facts)", _HCC_Machine)

_HCC_PathsAndVersions() {
	global _ConfigDir, _LogsDir, UPDATER_CHANNEL
	HadConfig := IsSet(_ConfigDir), Saved := HadConfig ? _ConfigDir : ""
	HadLogs := IsSet(_LogsDir), SavedLogs := HadLogs ? _LogsDir : ""
	try {
		_ConfigDir := "D:\cfg\", _LogsDir := "D:\logs"
		Paths := _HealthCheck_Paths("sub")
		AssertEqual("D:\cfg", Paths["config_dir"])
		AssertEqual("D:\logs\", Paths["logs_dir"])
		AssertEqual(LoggerTodayLogPath(), Paths["log_today"])
		AssertEqual(LoggerTodayErrorsPath(), Paths["errors_today"])
		AssertEqual("D:\logs\sub", Paths["diagnostics_dir"], "one separator between the logs folder and its subfolder")
		AssertEqual(A_ScriptDir, Paths["app_dir"])
		AssertEqual(CrashReport_Dir(), Paths["crash_dir"])
	} finally {
		_ConfigDir := HadConfig ? Saved : "", _LogsDir := HadLogs ? SavedLogs : ""
	}
	Versions := _HealthCheck_Versions()
	AssertEqual("AutoHotkey " . A_AhkVersion . " " . (A_PtrSize = 8 ? "64-bit" : "32-bit"), Versions["runtime"])
	Commit := DiagSnapshot_ResolveCommit(A_ScriptDir)
	AssertEqual(Commit["commit"] . " (" . Commit["source"] . ")", Versions["commit"])
}
Test("diagnostics collectors: paths and versions name this run (healthcheck-paths-versions)", _HCC_PathsAndVersions)
