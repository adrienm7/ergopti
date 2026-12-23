; tests/unit/core/lifecycle/engine/reload/test_second_launch.ahk

; ==============================================================================
; MODULE: Second Launch Takeover Tests
; DESCRIPTION:
; A renamed or relocated copy found no previous instance through #SingleInstance,
; waited 3 s on the mutex and exited silently, though MLC-003 decides that a
; second launch restarts the running application on every OS. These tests hold
; the three parts of the fix: who counts as the owner, what is done to it, and
; the end being bounded and told. The entry's own order (hotkeys released, reload
; successor exempt, refusal shown) is held by test-ahk-startup-contract.cjs.
; ==============================================================================

#Requires AutoHotkey v2.0





; =========================
; =========================
; ======= 1/ Owner ========
; =========================
; =========================

_SL2_Token() => "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"

_SL2_ReadsTheSessionTheDriverWrites() {
	Spec := Map("schema", 1, "token_hex_length", 64)
	AssertEqual(4242, SecondLaunch_SessionPid(DriverControl_SessionText(Spec, 4242, _SL2_Token())),
		"the gate must read exactly the session text the running driver publishes")
	Valid := '{"schema":1,"driver":"windows","pid":42,"token":"' . _SL2_Token() . '"}'
	for Text in ["", false, StrReplace(Valid, "42,", "0,"), StrReplace(Valid, "windows", "linux"),
			StrReplace(Valid, '"schema":1', '"schema":2'), StrReplace(Valid, "42,", '"42",'),
			StrReplace(Valid, "42,", "42000000000,"), Valid . Valid, SubStr(Valid, 1, -3)]
		AssertEqual(0, SecondLaunch_SessionPid(Text), "a text that is no session names no process: " . String(Text))
}
Test("second launch: the owner is read from the driver's own session text (second-launch-takeover)",
	_SL2_ReadsTheSessionTheDriverWrites)

_SL2_SessionPathsMatchTheDeclaration() {
	Spec := DriverControl_LoadSpec(_SharedDir . "\diagnostics\data\control\driver_control.json")
	Expected := DriverControl_Folder(Spec, EnvGet("LOCALAPPDATA")) . "\" . Spec["files"]["session"]
	Paths := SecondLaunch_SessionPaths()
	AssertEqual(Expected, Paths[1], "the first session file is the one this release publishes")
	AssertEqual(1 + AppDirsMigrationFormerFolderNames().Length, Paths.Length,
		"a release of before a rename still publishes in its former folder")
}
Test("second launch: the session files follow the shared declaration (second-launch-session-path)",
	_SL2_SessionPathsMatchTheDeclaration)

_SL2_Facts(Changes := Map()) {
	Executable := "C:\Tools\" . Identifiers.App.EXE
	Facts := Map("own_session", 1, "session", 1, "created", 100, "published", 200,
		"image", Executable, "product", Identifiers.App.NAME, "title", Executable)
	for Key, Value in Changes
		Facts[Key] := Value
	return Facts
}

_SL2_AcceptsEveryWayTheDriverRuns() {
	Interpreter := "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"
	; The names of the releases of before the rename, from the products manifest.
	FormerProduct := SecondLaunchProductNames()[2], FormerScript := SecondLaunchEntryScripts()[2]
	FormerExecutable := "C:\" . StrReplace(FormerScript, ".ahk", ".exe")
	for Label, Changes in Map(
		"the installed executable", Map(),
		"a renamed copy", Map("image", "D:\clavier.exe", "title", "D:\clavier.exe"),
		"an executable renamed while it runs", Map("image", "C:\Tools\old.exe"),
		"a release of before the rename", Map("product", FormerProduct, "image", FormerExecutable,
			"title", FormerExecutable),
		"a source run", Map("image", Interpreter, "product", "AutoHotkey",
			"title", "D:\git\windows\" . Identifiers.App.AHK . " - AutoHotkey v2.0.26"),
		"a source run of before the rename", Map("image", Interpreter, "product", "AutoHotkey",
			"title", "D:\git\windows\" . FormerScript . " - AutoHotkey v2.1-alpha.18")
	)
		AssertEqual("", SecondLaunch_OwnerRefusal(_SL2_Facts(Changes)), Label . " is the running driver")
}
Test("second launch: the driver is recognised however it runs (second-launch-owner-accepted)",
	_SL2_AcceptsEveryWayTheDriverRuns)

; A process id alone may name anything: a browser clone, another script, the
; bundled App Cloner, or the same user's driver in another Windows session.
_SL2_RefusesEveryOtherProcess() {
	Interpreter := "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"
	for Vector in [
		["another Windows session's driver", "other_windows_session", Map("session", 2)],
		["a process that reused the id", "younger_than_its_session", Map("created", 201)],
		["a process with an unknown start", "younger_than_its_session", Map("created", 0)],
		["a program with no AutoHotkey window", "no_main_window", Map("title", "", "product", "Google Chrome")],
		["another compiled script", "not_this_application", Map("product", "AutoHotkey", "image", "C:\macro.exe",
			"title", "C:\macro.exe")],
		["another script", "not_this_application", Map("image", Interpreter, "product", "AutoHotkey",
			"title", "C:\macro.ahk - AutoHotkey v2.0.26")],
		["a script whose folder has the driver's name", "not_this_application", Map("image", Interpreter,
			"product", "AutoHotkey", "title", "C:\" . Identifiers.App.AHK . "\macro.ahk - AutoHotkey v2.0.26")],
		["the bundled App Cloner or a worker", "not_this_application",
			Map("title", Identifiers.App.NAME . " detached worker 77")],
		["a worker run from source", "not_this_application", Map("image", Interpreter, "product", "AutoHotkey",
			"title", Identifiers.App.NAME . " detached worker 77")]
	]
		AssertEqual(Vector[2], SecondLaunch_OwnerRefusal(_SL2_Facts(Vector[3])), Vector[1] . " must never be asked to quit")
}
Test("second launch: no other process is ever asked to quit (second-launch-owner-refused)",
	_SL2_RefusesEveryOtherProcess)

; The native facts, read on this very process: it is a live AutoHotkey script,
; and it is not the driver.
_SL2_NativeFactsNameThisTestRunner() {
	Pid := PLC_CurrentProcessIdStrict()
	Path := A_Temp . "\second-launch-" . Pid . "-" . A_TickCount . ".json"
	try {
		FileAppend(DriverControl_SessionText(Map("schema", 1, "token_hex_length", 64), Pid, _SL2_Token()),
			Path, "UTF-8-RAW")
		AssertEqual("not_this_application", SecondLaunch_Owner([Path]).Get("refusal", ""),
			"every native fact is readable and the test runner is refused by its script name")
		AssertEqual("not_this_application", SecondLaunch_Owner([Path . ".absent", Path]).Get("refusal", ""),
			"an absent file does not hide the next one")
		AssertEqual("no_session", SecondLaunch_Owner([Path . ".absent"])["refusal"], "no file, no owner")
		AssertEqual(A_ScriptHwnd, SecondLaunch_MainWindow(Pid, &Title), "the main window is found while hidden")
		SplitPath(SecondLaunch_TitlePath(Title), &Name)
		AssertEqual(A_ScriptName, Name, "the title names the script without the interpreter's version")
		FileDelete(Path)
		FileAppend("{}", Path, "UTF-8-RAW")
		AssertEqual("malformed_session", SecondLaunch_Owner([Path])["refusal"], "a foreign file names no owner")
	} finally try FileDelete(Path)
}
Test("second launch: the native facts of a live process are read (second-launch-native-facts)",
	_SL2_NativeFactsNameThisTestRunner)





; ============================
; ============================
; ======= 2/ Takeover ========
; ============================
; ============================

; A mutex whose owner leaves LeavesAfter ms after it was asked (-1: never).
class _SL2_Rig {
	__New(Owner, Answer := "asked", LeavesAfter := 400) {
		this.OwnerFn := Owner, this.Answer := Answer, this.LeavesAfter := LeavesAfter
		this.Clock := 0, this.AskedAt := -1, this.Asked := [], this.Closed := 0, this.Opened := 0, this.Log := ""
	}
	Ports() => Map(
		"wait", (Ms) => this.Wait(Ms), "owner", () => this.Owner(), "ask", (Owner) => this.Ask(Owner),
		"close", (Owner) => this.Closed += 1, "log", (Text) => this.Log .= Text . "`n", "now", () => this.Clock)
	Wait(Ms) {
		if this.AskedAt >= 0 && this.LeavesAfter >= 0 && this.Clock - this.AskedAt >= this.LeavesAfter
			return 0x80
		this.Clock += Ms
		return 0x102
	}
	Owner() {
		Owner := this.OwnerFn.Call(this.Clock)
		if Owner.Has("pid")
			this.Opened += 1
		return Owner
	}
	Ask(Owner) {
		this.Asked.Push(Owner["pid"])
		if this.Answer == "asked"
			this.AskedAt := this.Clock
		return this.Answer
	}
	Run(BudgetMs := 14000) => SecondLaunch_TakeOver(this.Ports(), BudgetMs)
}

_SL2_AsksTheOwnerOnceAndTakesOver() {
	Rig := _SL2_Rig((*) => Map("pid", 7, "handle", 1, "window", 1), "asked", 3000)
	Result := Rig.Run()
	AssertEqual(0x80, Result["wait"], "the mutex the owner abandoned by exiting is taken")
	AssertEqual("", Result["reason"], "nothing is refused")
	AssertEqual(1, Rig.Asked.Length, "the owner is asked once, however long its exit takes")
	AssertEqual(Rig.Opened, Rig.Closed, "every process handle is released")
	AssertContains(Rig.Log, "asked it to quit")
	AssertContains(Rig.Log, "takes over")
}
Test("second launch: a renamed copy asks the owner to quit and takes over (second-launch-takeover-run)",
	_SL2_AsksTheOwnerOnceAndTakesOver)

; The owner publishes its session a few seconds after it took the mutex.
_SL2_WaitsForAnOwnerStillBooting() {
	Rig := _SL2_Rig((Clock) => Clock < 5000 ? Map("refusal", "no_session")
		: Map("pid", 7, "handle", 1, "window", 1))
	AssertEqual("", Rig.Run()["reason"], "an owner that finishes booting is asked then")
	AssertEqual(1, Rig.Asked.Length)
}
Test("second launch: an owner still booting is asked once it is up (second-launch-booting-owner)",
	_SL2_WaitsForAnOwnerStillBooting)

_SL2_EveryRefusalIsBoundedAndNamed() {
	Known := (*) => Map("pid", 7, "handle", 1, "window", 1)
	for Vector in [
		["still_running", _SL2_Rig(Known, "asked", -1), "asked it to quit"],
		["denied", _SL2_Rig(Known, "denied"), "refused the close request"],
		["still_running", _SL2_Rig(Known, "failed"), "could not receive the close request"],
		["unidentified", _SL2_Rig((*) => Map("refusal", "not_this_application")), "(not_this_application)"]
	] {
		Rig := Vector[2], Result := Rig.Run()
		AssertEqual(0x102, Result["wait"], "a refused launch owns nothing")
		AssertEqual(Vector[1], Result["reason"])
		AssertTrue(Rig.Clock <= 14200, "the wait ends at its bound")
		AssertEqual(Rig.Opened, Rig.Closed, "every process handle is released")
		AssertContains(Rig.Log, Vector[3])
	}
	AssertEqual(0, _SL2_Rig((*) => Map("refusal", "not_this_application")).Asked.Length)
}
Test("second launch: every refusal is bounded, logged and named (second-launch-refusals)",
	_SL2_EveryRefusalIsBoundedAndNamed)

_SL2_EveryLineSurvivesTheEarlyPrivacyFilter() {
	Lines := []
	Known := (*) => Map("pid", 7, "handle", 1, "window", 1)
	for Rig in [_SL2_Rig(Known), _SL2_Rig(Known, "denied"), _SL2_Rig(Known, "failed"),
			_SL2_Rig((*) => Map("refusal", "not_this_application"))] {
		Rig.Run()
		for Line in StrSplit(RTrim(Rig.Log, "`n"), "`n")
			Lines.Push(Line)
	}
	AssertTrue(Lines.Length >= 5, "the runs above must produce every line")
	Lines.Push(SecondLaunch_YieldLine(false, 14000), SecondLaunch_YieldLine(true, 3000),
		SecondLaunch_LockFailureLine(0xFFFFFFFF, 5))
	global _SharedDir
	State := _LoggerPrivacyState()
	Saved := [State["config"], State["root"], _SharedDir]
	try {
		_SharedDir := "", State["config"] := 0, State["root"] := ""
		for Line in Lines
			AssertEqual(Line, _LoggerBootstrapMessage("INFO", "SecondLaunch", Line),
				"bootstrap.log is the only trace of a second launch")
	} finally State["config"] := Saved[1], State["root"] := Saved[2], _SharedDir := Saved[3]
}
Test("second launch: bootstrap.log keeps every line of a takeover (second-launch-log-lines)",
	_SL2_EveryLineSurvivesTheEarlyPrivacyFilter)

_SL2_EveryReasonHasASentence() {
	for Reason in [SecondLaunchText.REASON_UNIDENTIFIED, SecondLaunchText.REASON_DENIED, SecondLaunchText.REASON_STILL_RUNNING,
			SecondLaunchText.REASON_LOCK_FAILED] {
		English := SecondLaunchMessage("en", Reason)
		AssertContains(English, Identifiers.App.NAME)
		AssertEqual(English, SecondLaunchMessage("", Reason), "an unknown language reads English")
		Assert(SecondLaunchMessage("fr", Reason) != English, "a translated language reads its own sentence")
		AssertEqual(SecondLaunchMessage("no", Reason), SecondLaunchMessage("nb", Reason), "both Norwegian forms")
	}
}
Test("second launch: every refusal has a sentence before the bundle exists (second-launch-sentences)",
	_SL2_EveryReasonHasASentence)

; A real owner: another process that runs an entry script of that name from
; another folder, holds a mutex, publishes a session and exits when it is asked.
_SL2_ARunningOwnerIsClosedAndReplaced() {
	Folder := A_Temp . "\second-launch-owner-" . PLC_CurrentProcessIdStrict() . "-" . A_TickCount
	Mutex := "Local\ErgoptiSecondLaunch_" . PLC_CurrentProcessIdStrict() . "_" . A_TickCount
	Script := Folder . "\" . Identifiers.App.AHK, Session := Folder . "\session.json", Trace := Folder . "\exit.txt"
	DirCreate(Folder)
	Quote := Chr(34), OwnerPid := 0, Handle := 0
	SessionText := RTrim(DriverControl_SessionText(Map("schema", 1, "token_hex_length", 64), 1, _SL2_Token()), "`n")
	FileAppend("#Requires AutoHotkey v2.0`n#SingleInstance Off`n#NoTrayIcon`n"
		. "DllCall('CreateMutexW', 'Ptr', 0, 'Int', 1, 'Str', '" . Mutex . "', 'Ptr')`n"
		. "OnExit((Reason, *) => (FileAppend(Reason, '" . Trace . "'), 0))`n"
		. "FileAppend('" . StrReplace(SessionText, '"pid":1,', '"pid":' . "' . ProcessExist() . '" . ",")
		. "', '" . Session . "', 'UTF-8-RAW')`n"
		. "Persistent()`nSetTimer(() => ExitApp(9), -60000)`n", Script, "UTF-8")
	try {
		Run(Quote . A_AhkPath . Quote . " /ErrorStdOut " . Quote . Script . Quote, Folder, "Hide", &OwnerPid)
		Deadline := A_TickCount + TEST_NATIVE_SETTLE_TIMEOUT_MS
		while !FileExist(Session) && A_TickCount < Deadline
			Sleep(50)
		Assert(FileExist(Session) != "", "the owner fixture must start and publish its session")
		Handle := DllCall("Kernel32\CreateMutexW", "Ptr", 0, "Int", 0, "Str", Mutex, "Ptr")
		Ports := SecondLaunch_Ports(Handle)
		Log := ""
		Ports["owner"] := () => SecondLaunch_Owner([Session])
		Ports["log"] := (Text) => Log .= Text . "`n"
		Result := SecondLaunch_TakeOver(Ports, 15000)
		AssertEqual("", Result["reason"], "the running owner left: " . Log)
		AssertEqual(DRIVER_MUTEX_ACQUIRED, DriverMutex_Decide(Handle, Result["wait"]), "this process owns the mutex")
		AssertContains(Log, "(pid " . OwnerPid . "); asked it to quit")
		AssertEqual("Close", FileRead(Trace), "the owner ran its ordinary exit, it was not killed")
	} finally {
		if Handle {
			DllCall("Kernel32\ReleaseMutex", "Ptr", Handle)
			DllCall("Kernel32\CloseHandle", "Ptr", Handle)
		}
		if OwnerPid && ProcessExist(OwnerPid)
			ProcessClose(OwnerPid)
		try DirDelete(Folder, true)
	}
}

_SL2_AWaitServesTheKeys() {
	Never := DllCall("Kernel32\CreateEventW", "Ptr", 0, "Int", true, "Int", false, "Ptr", 0, "Ptr")
	Later := DllCall("Kernel32\CreateEventW", "Ptr", 0, "Int", true, "Int", false, "Ptr", 0, "Ptr")
	Heard := []
	Note(*) {
		Heard.Push(A_TickCount - Started)
	}
	try {
		; A timer stands for the keyboard hook's question: both need this thread's messages.
		SetTimer(Note, -30)
		Started := A_TickCount
		AssertEqual(0x102, _SecondLaunchWait(Never, 400), "nothing ended it")
		Assert(A_TickCount - Started >= 390, "the whole time was waited")
		AssertEqual(1, Heard.Length, "the thread answered during the wait, not after it")
		Assert(Heard[1] < 300, "and at once: " . Heard[1] . " ms")
		SetTimer(() => DllCall("Kernel32\SetEvent", "Ptr", Later), -30)
		Started := A_TickCount
		AssertEqual(1, PLC_WaitServing([Never, Later], 5000), "the second handle ended it")
		Assert(A_TickCount - Started < 2000, "as soon as it was set")
	} finally {
		SetTimer(Note, 0)
		DllCall("Kernel32\CloseHandle", "Ptr", Never)
		DllCall("Kernel32\CloseHandle", "Ptr", Later)
	}
}
Test("second launch: waiting for the previous driver leaves no key waiting (reload-handover-served-wait)",
	_SL2_AWaitServesTheKeys)

_SL2_AReloadWaitsForASlowExit() {
	; Three seconds were the whole wait: a previous driver Windows held longer, for the
	; report of its crash, left the user without any.
	Rig := _SL2_Rig((*) => Map("pid", 7, "handle", 1, "window", 1), "asked", 9000)
	Rig.AskedAt := 0
	Result := SecondLaunch_AwaitExit(Rig.Ports(), 14000)
	AssertEqual(0x80, Result["wait"], "an exit of nine seconds is waited for")
	AssertEqual("", Result["reason"])
	AssertEqual(0, Rig.Asked.Length, "the instance a reload came from is asked nothing")
	AssertEqual(0, Rig.Opened, "nor searched")
	Stuck := _SL2_Rig((*) => Map("pid", 7, "handle", 1, "window", 1), "asked", -1)
	Result := SecondLaunch_AwaitExit(Stuck.Ports(), 14000)
	AssertEqual(SecondLaunchText.REASON_STILL_RUNNING, Result["reason"], "one that never ends is told to the user")
	Assert(Stuck.Clock >= 14000 && Stuck.Clock < 15000, "after the whole budget, once")
	AssertEqual('"C:\a b\ahk.exe" "C:\d e\x.ahk"', SecondLaunch_Command(false, "C:\a b\ahk.exe", "C:\d e\x.ahk"),
		"the try is an ordinary launch, which asks the owner to quit")
	AssertEqual('"C:\d e\x.exe"', SecondLaunch_Command(true, "", "C:\d e\x.exe"))
}
Test("second launch: a reload successor waits for a slow exit and says when it fails (reload-leaves-no-driver)",
	_SL2_AReloadWaitsForASlowExit)
Test("second launch: a real owner started elsewhere is closed and replaced (second-launch-real-owner)",
	_SL2_ARunningOwnerIsClosedAndReplaced)
