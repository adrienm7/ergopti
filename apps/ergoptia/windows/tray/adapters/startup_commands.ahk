; tray/adapters/startup_commands.ahk

; ==============================================================================
; MODULE: Native Tray Startup Commands
; DESCRIPTION:
; The actual tray root exposes lifecycle commands before input initialization.
; Retain one accepted intent until its ordinary command owner becomes ready.
; No temporary window, placeholder or loading surface is constructed.
; ==============================================================================

#Requires AutoHotkey v2.0

class TrayStartupCommands {
	/** Owns at most one command accepted from the native bootstrap root. */
	__New(ReadyFn, CommandFn, ScheduleFn := 0) {
		if !HasMethod(ReadyFn, "Call") || !HasMethod(CommandFn, "Call")
			throw TypeError("Startup commands require readiness and dispatch owners")
		this.ReadyFn := ReadyFn
		this.CommandFn := CommandFn
		this.ScheduleFn := HasMethod(ScheduleFn, "Call") ? ScheduleFn : SetTimer
		this.Pending := ""
		this.RequestSerial := 0
		this.Active := true
		this.ReadyObserved := false
		this.DispatchFn := ObjBindMethod(this, "Dispatch")
	}

	/** Completed input initialization survives repaint; only Retire revokes this owner. */
	InputReady() {
		if !this.Active
			return false
		if !this.ReadyObserved {
			Ready := this.ReadyFn.Call()
			if !(Ready is Integer) || (Ready != false && Ready != true)
				throw TypeError("Startup readiness requires an exact Boolean")
			this.ReadyObserved := Ready
		}
		return this.ReadyObserved
	}

	Request(Id, *) {
		if !this.Active || this.Pending != ""
			return false
		if Id != "suspend" && Id != "reload" && Id != "quit"
			throw ValueError("Unknown startup command", -1, Id)
		this.Pending := Id
		this.RequestSerial += 1
		Serial := this.RequestSerial
		try {
			Ready := this.InputReady()
			try LoggerInfo("BootProfile", Format("Native startup command '{1}' admitted (input_ready={2}).",
				Id, Ready))
			; Reload uses its ordinary guarded owner to recover a stalled startup.
			if Id = "reload" || Ready
				this.ScheduleFn.Call(this.DispatchFn, -1)
		} catch as Err {
			; An unadmitted request cannot block recovery forever. A callback
			; delivered before refusal may already have admitted a new same-id request.
			if this.RequestSerial == Serial && this.Pending == Id
				this.Pending := ""
			throw Err
		}
		return true
	}

	NotifyReady() {
		if !this.Active || !this.InputReady()
			return false
		if this.Pending != ""
			this.ScheduleFn.Call(this.DispatchFn, -1)
		return true
	}

	Dispatch() {
		if !this.Active || (this.Pending != "reload" && !this.InputReady()) || this.Pending == ""
			return false
		Id := this.Pending
		this.Pending := ""
		this.CommandFn.Call(Id)
		return true
	}

	Retire() {
		this.Active := false
		this.Pending := ""
	}

	Complete() {
		if this.Pending != ""
			return false
		this.Retire()
		return true
	}
}

/** First-run setup owns tray requests because that process never becomes ready. */
TrayStartupOnboarding() {
	global _ob_gui, ConfigurationFile
	if !FileExist(ConfigurationFile)
		return true
	if !IsOnboardingActive()
		return false
	if IsSet(_ob_gui) && IsObject(_ob_gui)
		WMPresentWindow(_ob_gui)
	return true
}

/** Executes admitted intents through the ordinary menu command owner. */
TrayStartupCommand(Id) {
	Commands := Map("suspend", ToggleSuspend, "reload", ActivateReload, "quit", QuitConfirmation_FromTray)
	; A retained Reload meets a reload already in flight like a click on the row.
	Command := Id == "reload" ? MenuStartupReloadCommand(Commands[Id]) : MenuStartupSafeCommand(Commands[Id])
	return MenuCommandRun(Command, [])
}
