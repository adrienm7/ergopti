; tests/unit/ai/servers/test_local_server_scan_contract.ahk

; ==============================================================================
; MODULE: Local Server Port Scan Contract Tests
; DESCRIPTION:
; Drives LocalServerPortScan through fake processes and clocks and checks what a
; caller sees: the command handed to PowerShell, one settlement per scan
; whatever fails, the retired deadline, the settings files read from the user's
; folder, and the lines a support log is read for.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Fixture =======
; ==========================
; ==========================

class _LSSC_Child {
	__New(StartVerdict := true) {
		this.StartVerdict := StartVerdict
		this.Starts := 0
		this.Terminations := 0
	}

	start() {
		this.Starts += 1
		return this.StartVerdict
	}

	terminate() {
		this.Terminations += 1
		return true
	}
}

class _LSSC_World {
	__New(StartVerdict := true) {
		this.Child := _LSSC_Child(StartVerdict)
		this.Args := []
		this.Executable := ""
		this.Answer := 0
		this.Timers := []
		this.Settlements := []
	}

	Spawn(Executable, Args, OnDone) {
		this.Executable := Executable
		this.Args := Args
		this.Answer := OnDone
		return this.Child
	}

	Timer(Callback, Period) {
		this.Timers.Push(Map("callback", Callback, "period", Period))
	}

	Settle(Results) {
		this.Settlements.Push(Results)
	}

	Options() {
		return Map("spawn", ObjBindMethod(this, "Spawn"), "timer", ObjBindMethod(this, "Timer"),
			"read_file", (*) => 0, "home", "C:\Users\u")
	}

	Start(Scanner, Entries) {
		return Scanner.Scan(Entries, ObjBindMethod(this, "Settle"))
	}
}

; A server found by its process name, whose settings file sits in the user's folder.
_LSSC_Entry(Id, Port := 8000) {
	Verdict := LocalServerPortsDescriptor(Id, Map("process_names", [Id . "-server"], "port_flags", ["--port"],
		"config_files", [Map("os", ["windows"], "dir", "~/." . Id, "dir_file", "~/" . Id . "-moved",
			"file", "settings.json", "port_key", "port")]))
	return Map("id", Id, "descriptor", Verdict["descriptor"], "base_url", "http://127.0.0.1:" . Port . "/v1")
}

; Runs Action with DEBUG lines admitted and returns every line it logged.
_LSSC_Logged(Action) {
	global LOGGER_MIN_LEVEL, _LOGGER_DEDUP_KEY, _LOGGER_DEDUP_COUNT, _LOGGER_REPEAT_ENABLED
	SavedLevel := LOGGER_MIN_LEVEL, SavedRepeat := _LOGGER_REPEAT_ENABLED
	Lines := []
	LOGGER_MIN_LEVEL := "DEBUG", _LOGGER_REPEAT_ENABLED := false
	_LOGGER_DEDUP_KEY := "", _LOGGER_DEDUP_COUNT := 0
	_LoggerRefreshFastFlags()
	LoggerSetTestSink((Line) => Lines.Push(Line))
	try Action.Call()
	finally {
		LoggerClearTestSink()
		LOGGER_MIN_LEVEL := SavedLevel, _LOGGER_REPEAT_ENABLED := SavedRepeat
		_LoggerRefreshFastFlags()
	}
	return Lines
}

_LSSC_AssertLogged(Lines, Text) {
	All := ""
	for Line in Lines {
		if InStr(Line, Text, true)
			return
		All .= Line . "`n"
	}
	throw Error("No logged line holds <" . Text . "> in:`n" . All)
}

_LSSC_Refusal(Action) {
	try Action.Call()
	catch as Err
		return Err
	throw Error("the call was accepted")
}





; =================================
; =================================
; ======= 2/ Typed Refusals =======
; =================================
; =================================

_LSSC_ConstructorRefusals() {
	Err := _LSSC_Refusal(() => LocalServerPortScan([]))
	AssertEqual("TypeError", Type(Err), "options that are no Map are refused")
	AssertContains(Err.Message, "must be a Map")
	for Name in ["spawn", "timer", "read_file"] {
		Err := _LSSC_Refusal(ObjBindMethod(LocalServerPortScan, "Call", Map(Name, 1)))
		AssertEqual("TypeError", Type(Err), Name . " must be callable")
		AssertContains(Err.Message, "must be callable")
		AssertEqual(Name, Err.Extra, "the refusal names the port")
		AssertEqual("LocalServerPortScan.Prototype.__New", Err.What, "the refusal is attributed to the constructor")
	}
	AssertTrue(LocalServerPortScan() is LocalServerPortScan, "every port has a production default")
	AssertTrue(LocalServerPortScan(Map("home", "C:\Users\u")) is LocalServerPortScan, "a plain option needs no port")
}
Test("local server scan contract: an unusable port is refused by name at construction", _LSSC_ConstructorRefusals)

_LSSC_ScanRefusals() {
	World := _LSSC_World()
	Scanner := LocalServerPortScan(World.Options())
	for Arguments in [[Map(), (*) => 0], [[], 0], [0, 0]] {
		Err := _LSSC_Refusal(ObjBindMethod(Scanner, "Scan", Arguments*))
		AssertEqual("TypeError", Type(Err))
		AssertContains(Err.Message, "entries and a completion observer")
	}
	AssertEqual("", World.Executable, "a refused scan starts no process")
}
Test("local server scan contract: a scan needs entries and an observer", _LSSC_ScanRefusals)





; =======================================
; =======================================
; ======= 3/ Process And Deadline =======
; =======================================
; =======================================

_LSSC_Command() {
	World := _LSSC_World()
	AssertEqual(true, World.Start(LocalServerPortScan(World.Options()), [_LSSC_Entry("alpha")]))
	AssertEqual(1, World.Child.Starts, "the child is started once")
	AssertContains(World.Executable, "\System32\WindowsPowerShell\v1.0\powershell.exe")
	Length := World.Args.Length
	AssertEqual("-Command", World.Args[Length - 1], "the script is passed as a command")
	Script := World.Args[Length]
	; What the parser below depends on: UTF-8 rows "P pid command" and "L pid address port".
	AssertContains(Script, "OutputEncoding=[Text.Encoding]::UTF8;")
	AssertContains(Script, "Get-CimInstance Win32_Process | ForEach-Object")
	AssertContains(Script, "'P ' + $_.ProcessId + ' ' +")
	AssertContains(Script, "Get-NetTCPConnection -State Listen")
	AssertContains(Script, "'L ' + $_.OwningProcess + ' ' + $_.LocalAddress + ' ' + $_.LocalPort")
	AssertEqual(1, World.Timers.Length, "one deadline is armed")
	AssertEqual(-6000, World.Timers[1]["period"], "the deadline is the shared one-shot limit")
	AssertEqual(0, World.Settlements.Length, "a running scan has not settled")
}
Test("local server scan contract: PowerShell gets the listing command and one deadline", _LSSC_Command)

_LSSC_NeverStarts() {
	Refused := _LSSC_World(false)
	AssertEqual(true, Refused.Start(LocalServerPortScan(Refused.Options()), [_LSSC_Entry("alpha")]))
	AssertEqual(1, Refused.Settlements.Length, "a child that does not start settles the scan")
	AssertEqual("default", Refused.Settlements[1]["alpha"]["source"], "it is probed at the catalogue port")
	AssertEqual(0, Refused.Timers.Length, "no deadline outlives a scan that never ran")
	Throwing := _LSSC_World()
	Options := Throwing.Options()
	Options["spawn"] := _LSSC_ThrowingSpawn
	AssertEqual(true, Throwing.Start(LocalServerPortScan(Options), [_LSSC_Entry("alpha")]))
	AssertEqual(1, Throwing.Settlements.Length, "a failed spawn settles the scan")
	AssertEqual(8000, Throwing.Settlements[1]["alpha"]["port"])
	AssertEqual(0, Throwing.Timers.Length)
}
_LSSC_ThrowingSpawn(*) {
	throw OSError(2)
}
Test("local server scan contract: a process that cannot start still settles once", _LSSC_NeverStarts)

_LSSC_FailedExit() {
	World := _LSSC_World()
	World.Start(LocalServerPortScan(World.Options()), [_LSSC_Entry("alpha")])
	World.Answer.Call(1, "P 7 alpha-server --port 9001`r`n", "")
	AssertEqual(1, World.Settlements.Length)
	Result := World.Settlements[1]["alpha"]
	AssertEqual("default", Result["source"], "the output of a failed listing is not read")
	AssertEqual(8000, Result["port"])
	AssertEqual(0, Result["pids"].Length)
}
Test("local server scan contract: a failed listing is not read", _LSSC_FailedExit)

_LSSC_SettledDeadline() {
	World := _LSSC_World()
	World.Start(LocalServerPortScan(World.Options()), [_LSSC_Entry("alpha")])
	World.Answer.Call(0, "P 7 alpha-server --port 9001`r`n", "")
	World.Timers[1]["callback"].Call()
	AssertEqual(0, World.Child.Terminations, "a settled child is not terminated by a late deadline")
	World.Answer.Call(0, "", "")
	AssertEqual(1, World.Settlements.Length, "the observer hears one settlement")
	AssertEqual(9001, World.Settlements[1]["alpha"]["port"])
}
Test("local server scan contract: a deadline after the answer changes nothing", _LSSC_SettledDeadline)

; Real timers: the deadline fires once, and an answered scan leaves none armed.
_LSSC_NativeDeadline(Answered) {
	global _TimingsCache
	World := _LSSC_World()
	Options := World.Options()
	Options.Delete("timer")
	Scanner := LocalServerPortScan(Options)
	Fired := 0
	Scanner.DefineProp("_Expire", {Call: (*) => Fired += 1})
	Limits := _TimingsCache["llm"], Saved := Limits["local_server_port_scan_timeout_ms"]
	Limits["local_server_port_scan_timeout_ms"] := 40
	PreviousCritical := Critical("Off")
	try {
		World.Start(Scanner, [_LSSC_Entry("alpha")])
		if Answered
			World.Answer.Call(0, "", "")
		WaitingSince := A_TickCount
		while Fired == 0 && A_TickCount - WaitingSince < (Answered ? 150 : TEST_NATIVE_SETTLE_TIMEOUT_MS)
			Sleep(10)
		Sleep(120)  ; host-bound: a run that must not come has no event to wait for
		AssertEqual(Answered ? 0 : 1, Fired, "a deadline is a one-shot, and an answer retires it")
	} finally {
		Limits["local_server_port_scan_timeout_ms"] := Saved
		World.Answer.Call(0, "", "")
		Critical(PreviousCritical)
	}
}
Test("local server scan contract: the native deadline fires once", _LSSC_NativeDeadline.Bind(false))
Test("local server scan contract: an answer retires the native deadline", _LSSC_NativeDeadline.Bind(true))





; =====================================
; =====================================
; ======= 4/ Settings From Disk =======
; =====================================
; =====================================

; The app's folder was moved to an accented folder named in a UTF-8 pointer file.
_LSSC_SettingsFromProfile() {
	Home := A_Temp . "\local_scan_" . DllCall("Kernel32\GetCurrentProcessId", "UInt") . "_" . A_TickCount
	Moved := Home . "\réglages"
	SavedProfile := EnvGet("USERPROFILE")
	DirCreate(Moved)
	try {
		FileAppend(StrReplace(Moved, "\", "/"), Home . "\alpha-moved", "UTF-8-RAW")
		FileAppend('{"port":8123}', Moved . "\settings.json", "UTF-8-RAW")
		EnvSet("USERPROFILE", Home)
		World := _LSSC_World()
		Options := World.Options()
		Options.Delete("home"), Options.Delete("read_file")
		World.Start(LocalServerPortScan(Options), [_LSSC_Entry("alpha"), _LSSC_Entry("beta", 8001)])
		World.Answer.Call(0, "P 7 alpha-server`nP 8 beta-server`nL 7 127.0.0.1 7000`nL 8 127.0.0.1 7001`nL 8 127.0.0.1 7002`n", "")
		Alpha := World.Settlements[1]["alpha"], Beta := World.Settlements[1]["beta"]
		AssertEqual("config", Alpha["source"], "the settings file of the user's own folder is read")
		AssertEqual(8123, Alpha["port"])
		AssertEqual("listening", Beta["source"], "an app without a settings file is found by its sockets")
		AssertEqual(7001, Beta["port"])
	} finally {
		EnvSet("USERPROFILE", SavedProfile)
		DirDelete(Home, true)
	}
}
Test("local server scan contract: settings files are read from the user's folder as UTF-8", _LSSC_SettingsFromProfile)





; ====================================
; ====================================
; ======= 5/ Support Log Lines =======
; ====================================
; ====================================

_LSSC_AnsweredLog() {
	World := _LSSC_World()
	World.Start(LocalServerPortScan(World.Options()),
		[_LSSC_Entry("alpha"), _LSSC_Entry("beta", 8001), _LSSC_Entry("gamma", 8002)])
	Lines := _LSSC_Logged(() => World.Answer.Call(0, "P 7 alpha-server --port 9001`nP 9 alpha-server`nP 8 gamma-server`nL 8 127.0.0.1 7005`n", ""))
	_LSSC_AssertLogged(Lines, "'alpha': pid 7,9, port 9001 from cli (--port).")
	_LSSC_AssertLogged(Lines, "'beta': not running (no running process): not probed.")
	_LSSC_AssertLogged(Lines, "'gamma': pid 8, port 7005 from listening (listening on 7005).")
	_LSSC_AssertLogged(Lines, "Local server ports: alpha=9001/cli, beta=off, gamma=7005/listening.")
}
Test("local server scan contract: the log names each server's processes, port and origin", _LSSC_AnsweredLog)

_LSSC_UnreadableLog() {
	World := _LSSC_World()
	World.Start(LocalServerPortScan(World.Options()), [_LSSC_Entry("alpha")])
	Lines := _LSSC_Logged(() => World.Answer.Call(1, "", ""))
	_LSSC_AssertLogged(Lines, "The process list is unreadable (the process scan gave no answer): "
		. "local servers are probed at the port of their settings file, else of the catalogue.")
	_LSSC_AssertLogged(Lines, "'alpha': pid unknown, port 8000 from default (process list unreadable; "
		. "C:/Users/u/.alpha/settings.json: no port).")
	Empty := _LSSC_World()
	Empty.Start(LocalServerPortScan(Empty.Options()), [])
	Lines := _LSSC_Logged(() => Empty.Answer.Call(0, "", ""))
	_LSSC_AssertLogged(Lines, "Local server ports: no server.")
	AssertEqual(0, Empty.Settlements[1].Count, "a scan of nothing settles with nothing")
}
Test("local server scan contract: the log says when the process list is unreadable or empty", _LSSC_UnreadableLog)

; A result without a detail must not leave empty parentheses in the log.
_LSSC_BareDetailLog() {
	World := _LSSC_World()
	Scanner := LocalServerPortScan(World.Options())
	Result := Map("running", true, "pids", [3], "port", 8000, "source", "config", "detail", "")
	Lines := _LSSC_Logged(() => Scanner._Report([Map("id", "alpha")], Map("alpha", Result), (*) => 0))
	_LSSC_AssertLogged(Lines, "'alpha': pid 3, port 8000 from config.")
}
Test("local server scan contract: a port without a detail logs no empty parentheses", _LSSC_BareDetailLog)
