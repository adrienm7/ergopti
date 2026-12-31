; tests/unit/diagnostics/engine/field_run/test_startup_smoke_boot.ahk

; ==============================================================================
; MODULE: Startup Smoke Steps Tests (Windows)
; DESCRIPTION:
; The probe that boots the driver beside a user must stay away from their keys, and
; must fail, with its reason, on a boot that a user would find broken: a pause lost
; or kept, a tray without its menu or its icon, logs that are not on the disk.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/support/metrics/refusal.ahk

; A driver the probe would call ready. Every port answers from the world and says
; what it was asked; time passes only while the probe sleeps.
class _SSB_World {
	__New(Env*) {
		this.Env := Map(Env*), this.Calls := [], this.Clock := 1000
		this.Paused := false, this.Deferred := false, this.Menu := true, this.Hidden := false, this.Resident := false
		; The moment, on the clock, at which a paused driver changes state.
		this.PausesAt := 0, this.ResumesAt := 0, this.ArmsAt := 0, this.Resumed := false
		this.Refusal := 0, this.PrintRaises := false, this.Step := 0
		Say := (Text) => this.Calls.Push(Text)
		this.Ports := Map(
			"env", (Name) => this.Env.Get(Name, ""), "now", () => this.Clock,
			"sleep", (Ms) => (this.Clock += this.Step ? this.Step : Ms), "resident", () => this.Resident,
			"pause", () => (Say.Call("pause"), this.Paused := true),
			"paused", () => this.Resumed ? this.Clock < this.ResumesAt : this.Paused || (this.PausesAt && this.Clock >= this.PausesAt),
			"resume", () => (Say.Call("resume"), this.Resumed := true),
			"hotkeys_deferred", () => this.Clock < this.ArmsAt, "menu_ready", () => this.Menu,
			"icon_hidden", () => this.Hidden, "flush_logs", (&Refusal) => (Say.Call("flush"), Refusal := this.Refusal, !this.Refusal),
			"print", (Text) => (Say.Call("print " . Text), this.PrintRaises ? this.NoSuchPort() : 0),
			"full_save", (Folder, Nonce) => Say.Call("save " . Folder . " " . Nonce),
			"ready", (Folder, Nonce, Flushed) => Say.Call("ready " . Folder . " " . Nonce . " " . Flushed),
			"await", (Folder, Nonce) => Say.Call("await " . Folder . " " . Nonce),
			"exit", (Code, Text := "") => Say.Call("exit " . Code . (Text == "" ? "" : " " . Text)))
	}
	Said() {
		Text := ""
		for Call in this.Calls
			Text .= (A_Index > 1 ? "|" : "") . Call
		return Text
	}
	Finish(Quarantined := false, Hooks*) => StartupSmokeBoot.Finish("D:", Quarantined, Hooks.Has(1) ? Hooks[1] : unset,
		Hooks.Has(2) ? Hooks[2] : unset, this.Ports)
}

_SSB_Admission() {
	Live := "ERGOPTI_STARTUP_SMOKE_LIVE_INPUT"
	; What was asked, whether a CI machine runs it, whether a driver is already there.
	for Row in [["", "", false, true, "pause"], ["", "true", false, false, ""], ["1", "", false, false, ""],
			["true", "", false, true, "pause"], ["", "1", false, true, "pause"],
			["", "true", true, true, "pause"], ["", "", true, true, "pause"],
			["1", "true", true, false, "exit 1 startup-smoke: live input refused, a resident driver owns this session."]] {
		World := _SSB_World(Live, Row[1], "CI", Row[2]), World.Resident := Row[3]
		AssertEqual(Row[4], StartupSmokeBoot.AdmitInput(World.Ports), "kept away from the keys, case " . A_Index)
		AssertEqual(Row[5], World.Said(), "case " . A_Index)
	}
}
Test("startup smoke: a probe stays away from the keys unless a free session or CI gives them (startup-smoke-boot)", _SSB_Admission)

_SSB_FirstReload() {
	for Row in [["", "", false], ["", "1", false], ["D:", "", true], ["D:", "0", true], ["D:", "1", false]]
		AssertEqual(Row[3], StartupSmokeBoot.SkipsFirstReload(Row[1],
			_SSB_World("ERGOPTI_STARTUP_SMOKE_BOOTSTRAP", Row[2]).Ports), "case " . A_Index)
}
Test("startup smoke: only a probe skips the reload of a first start, unless it probes that reload (startup-smoke-boot)", _SSB_FirstReload)

_SSB_Pump() {
	for Row in [[unset, 1660], [40, 1040], [0, 1000]] {
		World := _SSB_World()
		StartupSmokeBoot.PumpAsWizard(Row.Has(1) ? Row[1] : unset, World.Ports)
		AssertEqual(Row[2], World.Clock, "the wizard's time, looked at every 20 ms, case " . A_Index)
	}
	; A sleep that ends early shows the exact limit.
	World := _SSB_World(), World.Step := 10
	StartupSmokeBoot.PumpAsWizard(, World.Ports)
	AssertEqual(1650, World.Clock, "the wizard's time is 650 ms")
}
Test("startup smoke: the boot answers messages as long as the wizard's window would (startup-smoke-boot)", _SSB_Pump)

_SSB_HealthyEnd() {
	World := _SSB_World(), Hook := (Name) => (*) => World.Calls.Push(Name)
	World.Finish(false, Hook.Call("admission"), Hook.Call("inspected"))
	AssertEqual("admission|inspected|flush|exit 0", World.Said(), "without a nonce there is no receipt")
	Env := ["ERGOPTI_STARTUP_SMOKE_NONCE", "abc", "ERGOPTI_STARTUP_SMOKE_FULL_SAVE", "1", "ERGOPTI_STARTUP_SMOKE_ACK", "1"]
	World := _SSB_World(Env*)
	World.Finish()
	AssertEqual("save D: abc|flush|ready D: abc 1|await D: abc|exit 0", World.Said())
	Env[4] := "true", Env[6] := "yes", World := _SSB_World(Env*)
	World.Finish(true)
	AssertEqual("flush|ready D: abc 1|exit 0", World.Said(), "only « 1 » asks for a save or an observer")
}
Test("startup smoke: a ready driver is inspected, its logs kept, its receipts written, then it ends (startup-smoke-boot)", _SSB_HealthyEnd)

_SSB_Refused(World, Said, Calls, Hooks*) {
	AssertRefused("Error", Said, () => World.Finish(false, Hooks*))
	AssertEqual(Calls, World.Said(), Said)
}

_SSB_BrokenBoots() {
	World := _SSB_World(), World.Menu := false
	_SSB_Refused(World, "the complete configured menu was not published before input readiness", "")
	World := _SSB_World(), World.Hidden := true
	_SSB_Refused(World, "the driver reached ready without revealing its tray icon", "admission",
		(*) => World.Calls.Push("admission"), (*) => World.Calls.Push("inspected"))
	for Raises in [false, true] {
		World := _SSB_World(), World.PrintRaises := Raises, World.Refusal := Map()
		for Index, Field in ["phase", "flush_active", "force_flush_pending", "append_owners", "append_debts",
				"append_repairs", "main_lines", "error_lines", "last_append_failure"]
			World.Refusal[Field] := Index
		_SSB_Refused(World, "The startup smoke could not make its diagnostic logs durable.",
			"flush|print startup-smoke-logger-refusal: phase=1 flush_active=2 force_flush_pending=3 append_owners=4"
			. " append_debts=5 append_repairs=6 main_lines=7 error_lines=8 last_append_failure=9`n")
	}
}
Test("startup smoke: a boot without its menu, its icon or its logs is refused with its reason (startup-smoke-boot)", _SSB_BrokenBoots)

_SSB_PausedWorld() {
	World := _SSB_World("ERGOPTI_STARTUP_SMOKE_EXPECT_SUSPENDED", "1")
	World.PausesAt := 1000
	return World
}

_SSB_Pauses() {
	World := _SSB_PausedWorld(), World.PausesAt := 1740
	World.Finish()
	AssertEqual("resume|flush|exit 0", World.Said(), "a pause restored just in time is lifted")
	World := _SSB_PausedWorld(), World.PausesAt := 1761
	_SSB_Refused(World, "suspend marker was not restored before ready", "")
	AssertEqual(1760, World.Clock, "a lost pause is waited for 750 ms, every 20 ms")
	World := _SSB_PausedWorld(), World.PausesAt := 2000, World.Step := 10
	_SSB_Refused(World, "suspend marker was not restored before ready", "")
	AssertEqual(1750, World.Clock, "a lost pause has 750 ms")
	World := _SSB_PausedWorld()
	World.Finish(true)
	AssertEqual("flush|exit 0", World.Said(), "a probe kept away from the keys stays paused")
	for Row in [[3980, 0], [0, 3980], [2000, 3980]] {
		World := _SSB_PausedWorld(), World.ResumesAt := Row[1], World.ArmsAt := Row[2]
		World.Finish()
		AssertEqual("resume|flush|exit 0", World.Said(), "case " . A_Index)
		AssertEqual(3980, World.Clock, "the resume is waited for, case " . A_Index)
	}
	World := _SSB_PausedWorld(), World.ResumesAt := 4001
	_SSB_Refused(World, "the restored pause could not be lifted", "resume")
	AssertEqual(4000, World.Clock, "a resume has three seconds")
	World := _SSB_PausedWorld(), World.ArmsAt := 4001
	_SSB_Refused(World, "the AI hotkeys deferred by the pause were not activated on resume", "resume")
}
Test("startup smoke: a restored pause must be there, and must end when lifted (startup-smoke-boot)", _SSB_Pauses)

; The ports of the running driver, read one by one.
_SSB_OwnPorts() {
	global _DriverMenuReady, _LLM_Menu_FirstRestoreHotkeysDeferred
	Ports := StartupSmokeBoot.Ports()
	for Name, Owner in Map("resume", ToggleSuspend, "flush_logs", LoggerPrepareShutdown, "full_save", StartupSmokePublishFullSave,
			"ready", StartupSmokePublishReady, "await", StartupSmokeAwaitObserver, "exit", PLC_ExitProcessNow, "sleep", Sleep)
		Assert(Ports[Name] == Owner, "the driver's own " . Name)
	Saved := [IsSet(_DriverMenuReady) ? _DriverMenuReady : unset, _LLM_Menu_FirstRestoreHotkeysDeferred, EnvGet("ERGOPTI_STARTUP_SMOKE_NONCE"),
		A_IconHidden, A_IsSuspended]
	try {
		for State in [true, false] {
			_DriverMenuReady := State, _LLM_Menu_FirstRestoreHotkeysDeferred := State, A_IconHidden := State
			for Name in ["menu_ready", "hotkeys_deferred", "icon_hidden"]
				AssertEqual(State, Ports[Name].Call(), Name)
		}
		EnvSet("ERGOPTI_STARTUP_SMOKE_NONCE", "abc")
		AssertEqual("abc", Ports["env"].Call("ERGOPTI_STARTUP_SMOKE_NONCE"))
		Suspend(false)
		AssertEqual(0, Ports["paused"].Call())
		Ports["pause"].Call()
		AssertEqual(1, A_IsSuspended, "pausing releases the hotkeys")
		AssertEqual(1, Ports["paused"].Call())
	} finally {
		Suspend(Saved[5])
		_DriverMenuReady := Saved.Has(1) ? Saved[1] : unset, _LLM_Menu_FirstRestoreHotkeysDeferred := Saved[2]
		EnvSet("ERGOPTI_STARTUP_SMOKE_NONCE", Saved[3]), A_IconHidden := Saved[4]
	}
	Before := A_TickCount, Now := Ports["now"].Call()
	Assert(Before <= Now && Now <= A_TickCount, "the clock is the driver's")
}
Test("startup smoke: the driver's own ports read the running driver (startup-smoke-boot)", _SSB_OwnPorts)

; Which driver is there: the lock of either name, here two names nobody else uses.
_SSB_ResidentPort() {
	global DRIVER_MUTEX_NAME, LEGACY_DRIVER_MUTEX_NAME
	Saved := [IsSet(DRIVER_MUTEX_NAME) ? DRIVER_MUTEX_NAME : unset, IsSet(LEGACY_DRIVER_MUTEX_NAME) ? LEGACY_DRIVER_MUTEX_NAME : unset]
	DRIVER_MUTEX_NAME := "Local\startup_smoke_" . ProcessExist() . "_" . A_TickCount
	LEGACY_DRIVER_MUTEX_NAME := DRIVER_MUTEX_NAME . "_former"
	try {
		Held := StartupSmokeBoot.Ports()["resident"]
		AssertFalse(Held.Call(), "nobody is there")
		for Name in [DRIVER_MUTEX_NAME, LEGACY_DRIVER_MUTEX_NAME] {
			Handle := DllCall("CreateMutexW", "Ptr", 0, "Int", 1, "Str", Name, "Ptr")
			try AssertTrue(Held.Call(), "a driver under the name " . A_Index)
			finally DllCall("ReleaseMutex", "Ptr", Handle), DllCall("CloseHandle", "Ptr", Handle)
		}
	} finally {
		DRIVER_MUTEX_NAME := Saved.Has(1) ? Saved[1] : unset
		LEGACY_DRIVER_MUTEX_NAME := Saved.Has(2) ? Saved[2] : unset
	}
}
Test("startup smoke: a driver holding the lock of either name is a resident (startup-smoke-boot)", _SSB_ResidentPort)

_SSB_InspectsNothing() {
	StartupSmokeBoot.Inspect()
	Called := []
	StartupSmokeBoot.Inspect((*) => Called.Push(1))
	AssertEqual(1, Called.Length)
}
Test("startup smoke: a boot without a wrapper has nothing to inspect (startup-smoke-boot)", _SSB_InspectsNothing)

; The parent of a failed probe reads its reason on the standard output, in UTF-8.
_SSB_Prints() {
	global _DriverDir
	Said := A_Temp . "\startup_smoke_print_" . ProcessExist() . "_" . A_TickCount . ".txt"
	try {
		RunWait(A_ComSpec . ' /D /S /C ""' . A_AhkPath . '" /ErrorStdOut "' . _DriverDir
			. '\tests\fixtures\diagnostics\startup_smoke_print_body.ahk" > "' . Said . '""', , "Hide")
		AssertEqual("phase=é`n", FileRead(Said, "UTF-8-RAW"))
	} finally
		try FileDelete(Said)
}
Test("startup smoke: a refused log is told on the standard output (startup-smoke-boot)", _SSB_Prints)
