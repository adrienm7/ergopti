; diagnostics/engine/field_run/startup_smoke_boot.ahk

; ==============================================================================
; MODULE: Startup Smoke Steps
; DESCRIPTION:
; What the entry file does more when an isolated startup probe boots it, never a
; user (ERGOPTI_STARTUP_SMOKE_DIR): whether it may read the session's keys, the
; wait that stands for the wizard, and the checks and receipts of its end.
;
; FEATURES & RATIONALE:
; 1. The entry only says when: every rule of the probe is here, so a test calls it
;    without booting a driver.
; 2. Ports: what a step reads of the driver or does to the process goes through a
;    named port, the driver's own unless a test gives another.
; 3. Callers: the Windows CI job that starts the released executable, the startup
;    checks of the sources on Windows and under Wine, the AutoHotkey benchmarks and
;    the maintainer's live checks.
; ==============================================================================

#Requires AutoHotkey v2.0

class StartupSmokeBoot {
	; What the logger tells of a flush it refused, in the order it is printed.
	static LOG_REFUSAL := StrSplit("phase flush_active force_flush_pending append_owners append_debts"
		. " append_repairs main_lines error_lines last_append_failure", " ")

	; The driver's own ports.
	; @return {Map} Port name to function.
	static Ports() => Map(
		"env", EnvGet,
		"now", () => A_TickCount,
		"sleep", Sleep,
		"resident", () => DriverMutex_ResidentLives(DRIVER_MUTEX_NAME) || DriverMutex_ResidentLives(LEGACY_DRIVER_MUTEX_NAME),
		"pause", () => Suspend(true),
		"paused", () => A_IsSuspended,
		"resume", ToggleSuspend,
		"hotkeys_deferred", () => _LLM_Menu_FirstRestoreHotkeysDeferred,
		"menu_ready", () => _DriverMenuReady,
		"icon_hidden", () => A_IconHidden,
		"flush_logs", LoggerPrepareShutdown,
		"print", (Text) => FileAppend(Text, "*", "UTF-8-RAW"),
		"full_save", StartupSmokePublishFullSave,
		"ready", StartupSmokePublishReady,
		"await", StartupSmokeAwaitObserver,
		"exit", PLC_ExitProcessNow)

	; Decides whether this boot reads the session's keys, before anything can register
	; a hook: the probe skips the single-owner lock, so a resident driver may be typing.
	; @param Ports {Map} Ports of this module; the driver's own by default.
	; @return {Boolean} True when the boot is kept away from the keys, and paused.
	static AdmitInput(Ports := this.Ports()) {
		Decision := DriverSmokeInput_Decide(Ports["env"].Call("ERGOPTI_STARTUP_SMOKE_LIVE_INPUT") == "1",
			Ports["env"].Call("CI") == "true", Ports["resident"].Call())
		if Decision == DRIVER_SMOKE_INPUT_REFUSE
			Ports["exit"].Call(1, "startup-smoke: live input refused, a resident driver owns this session.")
		if Decision != DRIVER_SMOKE_INPUT_QUARANTINE
			return false
		; Paused, the boot's hotkeys never reach the hook, and every other input path
		; honors the pause.
		Ports["pause"].Call()
		return true
	}

	; Whether a boot goes on past the personal shortcuts it has just written, instead
	; of reloading to include them. Only a probe of that very reload asks for it.
	; @param Directory {String} The probe's folder, "" for a user's boot.
	; @param Ports {Map} Ports of this module; the driver's own by default.
	; @return {Boolean}
	static SkipsFirstReload(Directory, Ports := this.Ports()) =>
		Directory != "" && Ports["env"].Call("ERGOPTI_STARTUP_SMOKE_BOOTSTRAP") != "1"

	; Calls what a wrapper of the entry left for one moment of the boot, if anything.
	; @param Hook {Func} The wrapper's function; unset in every other boot.
	static Inspect(Hook?) {
		if IsSet(Hook)
			Hook.Call()
	}

	; Answers messages for a while, as the first-run wizard's window does while the
	; boot is incomplete: a timer armed too early then meets a driver half built.
	; @param DurationMs {Integer} How long; by default, longer than the first ticks of
	;        the timers a boot arms too early.
	; @param Ports {Map} Ports of this module; the driver's own by default.
	static PumpAsWizard(DurationMs := 650, Ports := this.Ports()) {
		this._Waited(() => false, DurationMs, Ports)
	}

	; The probe's checks once the driver is ready, its receipts, then the end of the
	; process: it never returns to the entry.
	; @param Directory {String} The probe's folder.
	; @param Quarantined {Boolean} What AdmitInput() answered.
	; @param InspectAdmission {Func} The wrapper's look before the pause is lifted.
	; @param InspectReady {Func} The wrapper's look at the ready driver.
	; @param Ports {Map} Ports of this module; the driver's own by default.
	static Finish(Directory, Quarantined, InspectAdmission?, InspectReady?, Ports := this.Ports()) {
		if Quarantined
			LoggerInfo("Lifecycle", "Startup smoke quarantined from session input.")
		ExpectsPause := Ports["env"].Call("ERGOPTI_STARTUP_SMOKE_EXPECT_SUSPENDED") == "1"
		if ExpectsPause && !this._Waited(Ports["paused"], 750, Ports)
			throw Error("suspend marker was not restored before ready")
		; The complete configured root follows input registration and precedes readiness,
		; including a paused reload (maintainer decision, 3 November 2026); the wrapper's
		; shell receipt proves both sides of that order.
		if !Ports["menu_ready"].Call()
			throw Error("the complete configured menu was not published before input readiness")
		this.Inspect(InspectAdmission?)
		; A quarantined probe stays paused.
		if ExpectsPause && !Quarantined
			this._Resume(Ports)
		; #NoTrayIcon hides every process's icon at load; the driver path alone reveals
		; it. A driver that reaches ready without it has no tray at all.
		if Ports["icon_hidden"].Call()
			throw Error("the driver reached ready without revealing its tray icon")
		this.Inspect(InspectReady?)
		this._Publish(Directory, Ports)
		; The probe has just built a deep native menu, whose destruction by the production
		; OnExit can raise STATUS_HEAP_CORRUPTION in a process that ends anyway:
		; ExitProcess keeps the startup verdict out of it.
		Ports["exit"].Call(0)
	}

	; The same driver must come back from the pause it restored, with the AI hotkeys its
	; paused build deferred. Any error the resume logs fails the probe like any other.
	static _Resume(Ports) {
		Ports["resume"].Call()
		if this._Waited(() => !Ports["paused"].Call() && !Ports["hotkeys_deferred"].Call(), 3000, Ports)
			return
		if Ports["paused"].Call()
			throw Error("the restored pause could not be lifted")
		throw Error("the AI hotkeys deferred by the pause were not activated on resume")
	}

	; The receipts the probe's parent reads, once the logs are on the disk.
	static _Publish(Directory, Ports) {
		Nonce := Ports["env"].Call("ERGOPTI_STARTUP_SMOKE_NONCE")
		; A compiled probe has no wrapper: its full save is the boot's own.
		if Ports["env"].Call("ERGOPTI_STARTUP_SMOKE_FULL_SAVE") == "1"
			Ports["full_save"].Call(Directory, Nonce)
		if !Ports["flush_logs"].Call(&Refusal) {
			Line := "startup-smoke-logger-refusal:"
			for Field in this.LOG_REFUSAL
				Line .= " " . Field . "=" . Refusal[Field]
			; The parent keeps this output on failure; never queue another log line.
			try Ports["print"].Call(Line . "`n")
			throw Error("The startup smoke could not make its diagnostic logs durable.")
		}
		if Nonce != ""
			Ports["ready"].Call(Directory, Nonce, true)
		if Ports["env"].Call("ERGOPTI_STARTUP_SMOKE_ACK") == "1"
			Ports["await"].Call(Directory, Nonce)
	}

	; Waits until something is true, looking again every 20 ms.
	; @return {Boolean} False once the time is over.
	static _Waited(Reached, LimitMs, Ports) {
		Started := Ports["now"].Call()
		while !Reached.Call() {
			if TickExpired(Started, LimitMs, Ports["now"].Call())
				return false
			Ports["sleep"].Call(20)
		}
		return true
	}
}
