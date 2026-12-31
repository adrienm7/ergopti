; tests/unit/core/lifecycle/entry_boot/test_entry_boot_refusals.ahk

; ==============================================================================
; MODULE: Entry File Refusal Tests
; DESCRIPTION:
; The boots of the real entry file that do not go the usual way: a detached
; worker, a first start and a part that refuses. Each runs in its own
; child process with the helpers of test_entry_boot.ahk.
; ==============================================================================

#Requires AutoHotkey v2.0

; The class Windows gives a child that asks for none: Normal, unless its parent runs
; at Idle or Below Normal, as a build server's suite does.
_EB_DefaultPriority() {
	static NORMAL := 0x20, IDLE := 0x40, BELOW_NORMAL := 0x4000
	Own := DllCall("GetPriorityClass", "Ptr", DllCall("GetCurrentProcess", "Ptr"), "UInt")
	return Own == IDLE || Own == BELOW_NORMAL ? Own : NORMAL
}

_EB_Workers() {
	for Flag in ["--keystats-prefetch-worker", "--uia-selection-worker", "--bundled-app", "--kbd-register"] {
		Boot := _EB_Boot("worker", Map(), Flag)
		AssertEqual(0, Boot["code"], Flag)
		_EB_Fact(Boot, "worker_suspended", "1")
		_EB_Fact(Boot, "worker_title", _EB_App() . " detached worker " . Boot["facts"]["worker_pid"])
		_EB_Fact(Boot, "worker_priority", String(_EB_DefaultPriority()))
		Assert(!Boot["facts"].Has("boot_commands"), Flag . " builds no driver tray")
	}
}
Test("entry boot: a detached worker releases the hotkeys and takes a title of its own (entry-boot)", _EB_Workers)

_EB_FirstStart() {
	Boot := _EB_Boot("first", Map())
	AssertEqual(0, Boot["code"], Boot["facts"].Has("uncaught") ? Boot["facts"]["uncaught"] : Boot["errors"])
	Names := StrSplit(Boot["facts"]["revealed_as"], ",")
	Assert(Names.Length == 2, "a first start shows its icon before the wizard, then once the keys answer: "
		. Boot["facts"]["revealed_as"])
	for Name in Names
		Assert(Name != "" && !InStr(Name, ".ahk"), "the icon is named: " . Name)
	Log := Boot["log"]
	_EB_Logged(Log, "(pre-logger) Tray reset + onboarding:",
		"[AltGrDetect] HKL=0x", "a Kana-style AltGr is set (source=probe) but the layout gives the AltGr key no virtual key")
}
Test("entry boot: a first start shows a named icon, and a Kana AltGr without a key is reported (entry-boot)", _EB_FirstStart)

_EB_Halted() {
	Config := "[script]`nalt_gr_is_kana_remap = true`n"
	Boot := _EB_Boot("halted", Map("config\autohotkey\config.toml", Config))
	AssertEqual(3, Boot["code"])
	_EB_Fact(Boot, "uncaught_first", "the configured startup menu could not be published")
	Assert(RegExMatch(Boot["log"], "m)^.*\[AltGrDetect\] .*$", &Line), "the layout decision is logged")
	AssertContains(Line[0], "[WARNING] [AltGrDetect] HKL=0x", Line[0])
	_EB_Logged(Boot["log"], "[WARNING] [AltGrDetect] HKL=0x",
		"[script] alt_gr_is_kana_remap forces _ALTGR_KANA_FIXUP=true against what the layout reads as")
}
Test("entry boot: a forced AltGr family is named, and a menu that cannot be published stops the boot (entry-boot)", _EB_Halted)

; ROOT CAUSE ENCODED: a pause during the menu build refuses the staged tray, which
; the lifecycle keeps for its watchdog, but the entry took the refusal for a failure
; and stopped the boot: no tray, no layout poll, no autocorrection until a restart.
_EB_PausedBuild() {
	Boot := _EB_Boot("paused", Map())
	Uncaught := Boot["facts"].Has("uncaught") ? Boot["facts"]["uncaught"] : ""
	_EB_Fact(Boot, "paused_while_building", "1")
	AssertEqual(0, Boot["code"], "a pause pressed while the tray is built must not stop the boot: " . Uncaught)
	_EB_Fact(Boot, "phase", "ready")
	_EB_Fact(Boot, "ready_flags", "1,0,0,1,1,1")
	_EB_Logged(Boot["log"], "Boot stage 'tray menu' ", "publication refused (status 0); the build will be retried",
		"Configured tray menu published", "Driver fully ")
}
Test("entry boot: a pause pressed while the tray menu is built delays the tray, not the driver (entry-boot)", _EB_PausedBuild)

; A menu that fails to build once, a file being held for a moment for instance, is
; built again by the watchdog of the same boot.
_EB_FailedBuild() {
	Boot := _EB_Boot("failed_once", Map())
	Uncaught := Boot["facts"].Get("uncaught", "")
	_EB_Fact(Boot, "failed_while_building", "0")
	AssertEqual(0, Boot["code"], "a menu that failed once must not stop the boot: " . Uncaught)
	_EB_Fact(Boot, "phase", "ready")
	_EB_Fact(Boot, "ready_flags", "1,0,0,1,1,1")
	_EB_Logged(Boot["log"], "Boot stage 'tray menu' did not complete", "Tray-root reconstruction failed and remains pending",
		"Configured tray menu published", "Driver fully ")
}
Test("entry boot: a tray menu that fails to build once is built again before the driver is ready (entry-boot)", _EB_FailedBuild)

_EB_Uncommitted() {
	Boot := _EB_Boot("uncommitted", Map())
	AssertEqual(3, Boot["code"])
	_EB_Fact(Boot, "uncaught_first", "Cold hotstring registration did not return a committed receipt.")
	Assert(!InStr(Boot["log"], "Driver fully "), "no ready driver without its hotstrings")
}
Test("entry boot: an uncommitted hotstring registration stops the boot (entry-boot)", _EB_Uncommitted)

_EB_Rejected() {
	Boot := _EB_Boot("rejected", Map("config\autohotkey\config.toml", "[metrics]`nenabled = true`n"))
	AssertEqual(3, Boot["code"])
	_EB_Fact(Boot, "exit_requested", "1,1,1,1")
	_EB_Fact(Boot, "message_box", "manifest missing|OK Iconx")
	_EB_Fact(Boot, "uncaught_first", "The startup smoke could not make its diagnostic logs durable.")
	_EB_RejectedLog(Boot["log"])
}
Test("entry boot: every refusal of a part is logged, and the fatal ones ask to leave (entry-boot)", _EB_Rejected)

_EB_RejectedLog(Log) {
	for Line in ["EnsurePersonalShortcutsFile failed: personal shortcuts bootstrap was not durable.",
			"Personal shortcuts bootstrap failed: personal shortcuts bootstrap was not durable",
			"every setting below stays at its compiled-in default, so persistence is blocked",
			"Startup aborted: the generated manifest is missing.",
			"Boot environment could not be described: environment refused.",
			"No keyboard layout could be read at boot; AltGr is handled as a standard AltGr layout until the next layout change, _ALTGR_KANA_FIXUP=false.",
			"Shortcut sequences not started: sequences refused",
			"Startup aborted: unified keyboard hook could not start.",
			"Startup aborted because keystats persistence is unavailable.",
			"Common autocorrection is unavailable after override admission refusal; unrelated hotstrings were registered.",
			"Hotstrings registered (common autocorrection unavailable)",
			"[Keystats]", "The sensor one capture refused to start.",
			"The configuration registry changed during boot; every later write of this session is refused.",
			"The configuration snapshot the boot read is no longer its admitted generation.",
			"Boot completed with unclosed stage(s): left open.",
			"Boot CPU unreadable: GetProcessTimes refused, so the boot's process CPU is not measured.",
			"The boot could not be judged against its budget: budget refused.",
			"The reload could not be judged against its budget: timing refused.",
			"Diagnostic snapshot could not be collected: snapshot refused.",
			"Local reload control unavailable: control refused.",
			"Developer source mode refused: source refused.",
			"The interrupted field report notice failed: notice refused."]
		AssertContains(Log, Line, "a refusal is told")
}
