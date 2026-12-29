; tests/unit/diagnostics/ui/healthcheck/core/test_collector_sections.ahk

; ==============================================================================
; MODULE: Collector Section Tests
; DESCRIPTION:
; Each section of the diagnostics on a machine that answers everything and on one
; that refuses everything, and the collectors' own small rules.
; ==============================================================================

#Requires AutoHotkey v2.0

#Include %A_LineFile%\..\..\..\..\..\..\support\platform_child.ahk

global _HCSE_FIXTURE := "healthcheck_sections.ahk"

_HCSE_Whole() {
	global _HCSE_FIXTURE
	PlatformChildExpect(_HCSE_FIXTURE, "whole",
		"paths: config_dir=C:\cfg crash_dir=C:\logs\crash diagnostics_dir=C:\logs\reports "
			. "errors_today=C:\logs\errors.log log_today=C:\logs\today.log logs_dir=C:\logs\",
		"versions: channel=beta commit=abc (test) ergopti_version=9.9.9 runtime=AutoHotkey " . A_AhkVersion
			. " 64-bit webview=WebView2  pv ",
		"hardware: arch=x64 cpu=ProcessorNameString cpu_cores=16 displays=[1000×800 @" . Round(A_ScreenDPI / 96 * 100)
			. "% (main)] model=SystemManufacturer   SystemProductName ram_total=8000",
		"locale Ptr Int 85", "disk C:\logs", "counters Ptr -1 Ptr 72 72 UInt 72",
		"system: disk_free=2097152 keyboard_layout=0x0000040C locale=xx-XX os=Test OS 1 process_memory=4096 "
			. "ram_free=3000 running_apps=[Beta.exe][alpha.exe] uptime=60")
}
Test("diagnostics sections: a machine that answers is described whole (healthcheck-sections-whole)", _HCSE_Whole)

_HCSE_Refusing() {
	global _HCSE_FIXTURE
	Unread(What, Why) => "warn Healthcheck Diagnostics could not read " . What . ": no " . Why . "."
	Hardware := [Unread("the processor", "ProcessorNameString"), Unread("the native architecture", "arch"),
		Unread("the memory", "GlobalMemoryStatusEx"), Unread("the displays", "screen")]
	Locale := [Unread("the locale", "GetUserDefaultLocaleName"), Unread("the memory", "GlobalMemoryStatusEx")]
	Rest := [Unread("the driver's memory", "K32GetProcessMemoryInfo"), Unread("the open applications", "apps"),
		"system: os=Test OS 1 uptime=60"]
	Lines := [Unread("the machine model", "SystemManufacturer")]
	Lines.Push(Hardware*)
	Lines.Push("0", Unread("the crash reports folder", "crash"), "paths:", Unread("the driver's version", "version"),
		"versions: commit=abc (test) runtime=AutoHotkey " . A_AhkVersion . " 64-bit")
	Lines.Push(Hardware*)
	Lines.Push("hardware:")
	Lines.Push(Locale*)
	Lines.Push(Rest*)
	Lines.Push(Locale*)
	Lines.Push("disk C:\logs", Unread("the free disk space", "disk"))
	Lines.Push(Rest*)
	PlatformChildExpect(_HCSE_FIXTURE, "refusing", Lines*)
}
Test("diagnostics sections: a refused reading is named in the log and left out (healthcheck-sections-refusing)",
	_HCSE_Refusing)

_HCSE_Keys() {
	global _HCSE_FIXTURE
	PlatformChildExpect(_HCSE_FIXTURE, "keys", "Shift: shift", "Ctrl: ctrl", "LAlt: alt", "SC138: altgr", "LWin: meta",
		"RWin: meta", "CapsLock: caps_lock",
		"warn Healthcheck Diagnostics could not read the navigation hook counters: no hook.", "0")
}
Test("diagnostics sections: each held key is told by its name (healthcheck-sections-keys)", _HCSE_Keys)

_HCSE_Switches() {
	global _HCSE_FIXTURE
	PlatformChildExpect(_HCSE_FIXTURE, "switches", "Hotstrings: hotstrings", "Shortcuts: shortcuts", "TapHolds: tapholds",
		"Layout: layout", "Integer0")
}
Test("diagnostics sections: each feature asks for its own switch (healthcheck-sections-switches)", _HCSE_Switches)

_HCSE_Devices() {
	global _HCSE_FIXTURE
	PlatformChildExpect(_HCSE_FIXTURE, "devices", "keyboard named 0", "0", "<>", "0", "0")
}
Test("diagnostics sections: a device that left or has no name is no failure (healthcheck-sections-devices)", _HCSE_Devices)

_HCSE_Small() {
	global _HCSE_FIXTURE
	PlatformChildExpect(_HCSE_FIXTURE, "apps", "1", "0")
	PlatformChildExpect(_HCSE_FIXTURE, "limits", "read none\diagnostics\data\recent_issues.json",
		"Recent issue limit 'tail_max_bytes' must be a positive integer in none\diagnostics\data\recent_issues.json.",
		"read both\diagnostics\data\recent_issues.json", "6", "6")
}
Test("diagnostics sections: the bounds are read once, and refused without a value (healthcheck-sections-limits)", _HCSE_Small)

_HCSE_Owners() {
	Enabled(Id) {
		for Item in _HealthCheck_Features()["items"]
			if (Item["id"] = Id)
				return Item["enabled"]
		return "absent"
	}
	Metrics(Answer) => _LXO_With(KL_HealthSnapshot, (*) => Answer, Enabled.Bind("metrics"))
	AssertEqual(1, Metrics(Map("enabled", true)), "the running metrics are asked without being handed in")
	AssertEqual("absent", Metrics(0))
	Owner := Map("available", true, "enabled", true, "backend", "b", "profile_id", "p", "model", "m")
	Ask(Fn) => _LXO_With(LLM_Menu_HealthSnapshot, (*) => Owner, Fn)
	AssertEqual("m", Ask(_HealthCheck_Ai)["ai_model"], "so is the AI menu")
	AssertEqual(1, Ask(Enabled.Bind("llm")))
	Owner.Delete("model")
	AssertEqual("LLM health snapshot is missing 'model'.", Ask(_LXO_Message.Bind(_HealthCheck_Ai)))
}
Test("diagnostics sections: the metrics and the AI answer for themselves (healthcheck-sections-owners)", _HCSE_Owners)

_HCSE_Gaps() {
	AssertEqual("The manifest names an unknown platform: amiga",
		_LXO_Message(_HealthCheck_Unavailable.Bind([Map("path", "a", "platforms", ["amiga"])])))
	Gaps := [Map("path", "a", "platforms", ["ahk"], "reason_key", "first"),
		Map("path", "a", "platforms", ["hs"], "reason_key", "second")]
	Items := _HealthCheck_Unavailable(Gaps)["items"]
	AssertEqual("first", Items[1]["reason"], "two gaps of one feature keep the manifest's order")
	AssertEqual("{F3017226-FE2A-4295-8BDF-00C3A9A7E4C5}", HC_WEBVIEW2_CLIENT, "Microsoft's number of the runtime")
}
Test("diagnostics sections: a gap names its platform and keeps its place (healthcheck-sections-gaps)", _HCSE_Gaps)
