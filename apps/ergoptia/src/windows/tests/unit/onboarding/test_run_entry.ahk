; tests/unit/onboarding/test_run_entry.ahk

; ==============================================================================
; MODULE: Onboarding Entry Points
; DESCRIPTION:
; The first-run and tray entry points of the setup wizard, run for real in a
; child process because the first-run one ends the driver: when the wizard
; opens, what the user is told when it cannot, the AltGr passthrough while it
; is up, and the exit once its window is closed. The harness stands in for
; onboarding/ui/core.ahk, so only a child can load the genuine file.
; ==============================================================================

#Requires AutoHotkey v2.0

; Upper bound on a child that should end within a second.
global TEST_ONBOARDING_ENTRY_TIMEOUT_S := 20

_TOE_Source() {
	global _DriverDir
	return "
	(
	#Requires AutoHotkey v2.0
	#NoTrayIcon
	)" . "`n#Include " . _DriverDir . "\onboarding\ui\core.ahk`n" . "
	(
	global Mode := A_Args[1], ConfigurationFile := A_Args[2], Report := A_Args[3]
	Note(Text) => FileAppend(Text . "``n", Report, "UTF-8-RAW")
	OnError((Err, *) => (Note("thrown " . Err.Message), ExitApp(9)))
	OnExit((Reason, Code) => (Note("exit " . Code . " window=" . (_ob_gui != 0 ? "open" : "closed")), 0))
	Note("before=" . IsOnboardingActive())
	if InStr(Mode, "menu")
		Onboarding_ShowFromMenu()
	else
		Onboarding_Run()
	Note("returned active=" . IsOnboardingActive())
	ExitApp(7)

	_Onboarding_TryWeb() {
		global _ob_gui, _ob_locale, Mode
		Note("open active=" . IsOnboardingActive() . " locale=" . _ob_locale)
		if InStr(Mode, "refused")
			return false
		if Mode == "closed-by-user" {
			_ob_gui := {}
			SetTimer(CloseWindow, -200)
		}
		return true
	}
	CloseWindow() {
		global _ob_gui := 0
		Note("closed")
	}
	_Onboarding_ShowError(Key) => Note("error " . Key)
	TimingsGet(Section, Key) {
		static Noted := false
		if !Noted
			Note("poll " . Section . "." . Key)
		Noted := true
		return 20
	}
	I18nGetLocale() => "de"
	)"
}

; Runs one entry point and returns what the child saw, one event per line.
_TOE_Run(Mode, Configured := false) {
	global TEST_ONBOARDING_ENTRY_TIMEOUT_S
	Dir := A_Temp . "\onboarding_entry_" . A_TickCount . "_" . Random(10000, 99999)
	DirCreate(Dir)
	Pid := 0
	try {
		Script := Dir . "\entry.ahk", Config := Dir . "\config.toml", Report := Dir . "\report.txt"
		FileAppend(_TOE_Source(), Script, "UTF-8")
		if Configured
			FileAppend("", Config, "UTF-8-RAW")
		Run('"' . A_AhkPath . '" /ErrorStdOut "' . Script . '" ' . Mode . ' "' . Config . '" "' . Report . '"',
			Dir, "Hide", &Pid)
		Stuck := ProcessWaitClose(Pid, TEST_ONBOARDING_ENTRY_TIMEOUT_S)
		Seen := FileExist(Report) ? RTrim(FileRead(Report, "UTF-8"), "`n") : ""
		AssertEqual(0, Stuck, "the entry point must end on its own: " . Seen)
		return Seen
	} finally {
		if Pid && ProcessExist(Pid) {
			ProcessClose(Pid)
			ProcessWaitClose(Pid, TEST_ONBOARDING_ENTRY_TIMEOUT_S)
		}
		DirDelete(Dir, true)
	}
}

_TOE_Expect(Events, Mode, Configured := false, Why := "") {
	Expected := ""
	for Index, Event in Events
		Expected .= (Index > 1 ? "`n" : "") . Event
	AssertEqual(Expected, _TOE_Run(Mode, Configured), Why)
}

_TOE_ConfiguredStartsStraightAway() {
	_TOE_Expect(["before=0", "returned active=0", "exit 7 window=closed"], "first-run", true,
		"a configured driver starts without the wizard")
}
Test("onboarding entry: a configuration file skips the wizard (onboarding-entry)",
	_TOE_ConfiguredStartsStraightAway)

_TOE_UnavailableWizardExits() {
	_TOE_Expect(["before=0", "open active=1 locale=en", "error onboarding.error.open_failed",
		"exit 1 window=closed"], "first-run-refused", false,
		"a first run without a wizard says why and ends with a failure")
}
Test("onboarding entry: a first run that cannot show the wizard says so and exits (onboarding-entry)",
	_TOE_UnavailableWizardExits)

_TOE_ClosedWizardExits() {
	_TOE_Expect(["before=0", "open active=1 locale=en", "poll ui.onboarding_poll_ms", "closed",
		"exit 0 window=closed"], "closed-by-user", false,
		"the driver waits for the window, then ends cleanly")
}
Test("onboarding entry: a first run waits for the wizard window, then exits (onboarding-entry)",
	_TOE_ClosedWizardExits)

_TOE_MenuKeepsTheDriver() {
	_TOE_Expect(["before=0", "open active=0 locale=de", "returned active=0", "exit 7 window=closed"],
		"menu", true, "a re-run keeps AltGr and speaks the active language")
	_TOE_Expect(["before=0", "open active=0 locale=de", "error onboarding.error.open_failed",
		"returned active=0", "exit 7 window=closed"], "menu-refused", true,
		"a re-run that cannot open says so and keeps the driver running")
}
Test("onboarding entry: a re-run from the tray never ends the driver (onboarding-entry)",
	_TOE_MenuKeepsTheDriver)
