; tests/unit/ai/servers/test_ollama_runtime_admission.ahk

; ==============================================================================
; MODULE: Owned Ollama Runtime Admission
; DESCRIPTION:
; What the runtime owner accepts before it launches anything: its captured
; launcher, helper, environment and proxy, the target and its boundaries, and
; the consent asked for. Every native step is a recording port, so the order of
; effects is the evidence. No process is started and no file is touched.
; ==============================================================================

#Requires AutoHotkey v2.0





; ====================================
; ====================================
; ======= 1/ Recording Runtime =======
; ====================================
; ====================================

/** @returns {String} Digit repeated Count times. */
_LORO_Digits(Digit, Count) {
	return StrReplace(Format("{:0" . Count . "}", 0), "0", Digit)
}

_LORO_Proxy() {
	return Map("VendorDirectory", "C:\kit\vendor", "VendorSha256", _LORO_Digits("1", 64),
		"ProxyPolicyPath", "C:\kit\policy.json", "ProxyPolicySha256", _LORO_Digits("2", 64),
		"UpdaterDefaultsPath", "C:\kit\defaults.json", "UpdaterDefaultsSha256", _LORO_Digits("3", 64),
		"RouteOriginsPath", "C:\kit\origins.json", "RouteOriginsSha256", _LORO_Digits("4", 64),
		"ProxyRelayContractPath", "C:\kit\relay.json", "ProxyRelayContractSha256", _LORO_Digits("5", 64),
		"ProxyRelayDialMs", 11, "ProxyRelayHandshakeMs", 12, "ProxyRelayIdleMs", 13, "ProxyRelayProbeMs", 14,
		"ProxyListProbeMs", 15)
}

/** The least a runtime owner needs: every optional port is absent. */
_LORO_LeastOptions() {
	return Map("launcher", "C:\kit\launch.ps1", "helper", "D:\kit\files.ps1", "helper_sha256", _LORO_Digits("a", 64),
		"environment", "C:\kit\environment.json", "environment_sha256", _LORO_Digits("b", 64),
		"proxy", _LORO_Proxy(), "on_retired", (*) => true)
}

_LORO_Target() {
	return Map("managed_root", "C:\own", "version_path", "C:\own\versions\v1",
		"executable", "C:\own\versions\v1\ollama.exe", "models_dir", "C:\own\models",
		"root_identity", "0a1b2c3d:0123456789abcdef", "version_identity", "1a1b2c3d:1123456789abcdef",
		"ticket", _LORO_Digits("6", 32), "runtime_ticket", _LORO_Digits("7", 32),
		"manifest_sha256", _LORO_Digits("c", 64), "origin", "http://127.0.0.1:23456", "port", 23456,
		"started_tick", 1000, "deadline_ms", 500)
}

/**
 * A runtime owner whose every port records its call. Hooks run at one exact
 * call ("current#2" is the second currentness question), before it answers.
 */
class _LORO_World {
	__New(Options := 0) {
		this.Events := [], this.Counts := Map(), this.Hooks := Map(), this.Errors := []
		this.CriticalPorts := ""
		this.Current := true, this.Permission := true, this.StartAnswer := true
		this.StopAnswer := true, this.RetireAnswer := true, this.LiveAnswer := true
		this.Pid := 5001, this.Now := 1100, this.Done := 0, this.Returned := 0
		this.Target := _LORO_Target()
		this.Receipt := Map("launcher_pid", 5001, "child_pid", 5002, "child_created_filetime", 77, "leases_held", 1,
			"ready_file_identity", "2a1b2c3d:2123456789abcdef", "proxy_mode", "direct", "proxy_tunnel", "none",
			"proxy_relay", "not_applicable")
		for Name in ["runtime_ticket", "ticket", "root_identity", "version_identity", "manifest_sha256", "origin"]
			this.Receipt[Name] := this.Target[Name]
		this.Observation := Map("receipt", this.Receipt, "image_sha256", _LORO_Digits("d", 64))
		this.Task := {start: ObjBindMethod(this, "TaskStart"), requestTerminate: ObjBindMethod(this, "Terminate"),
			processId: ObjBindMethod(this, "ProcessId")}
		All := _LORO_LeastOptions()
		All["spawn"] := ObjBindMethod(this, "Spawn")
		All["read_ready"] := ObjBindMethod(this, "Read")
		All["live_identity"] := ObjBindMethod(this, "Live")
		All["clock"] := ObjBindMethod(this, "Clock")
		All["on_error"] := ObjBindMethod(this, "Failed")
		All["on_retired"] := ObjBindMethod(this, "Retired")
		if Options is Map
			for Name, Value in Options
				All[Name] := Value
		this.Owner := OllamaRuntimeOwner(All)
		this.Authority := Map("authorize", ObjBindMethod(this, "Authorize"), "is_current", ObjBindMethod(this, "IsCurrent"))
	}
	Note(Name) {
		this.Events.Push(Name)
		this.Counts[Name] := this.Counts.Get(Name, 0) + 1
		if A_IsCritical
			this.CriticalPorts .= Name . " "
		Key := Name . "#" . this.Counts[Name]
		if this.Hooks.Has(Key)
			this.Hooks[Key].Call()
	}
	Run() {
		return this.Owner.Start(this.Target, this.Authority, ObjBindMethod(this, "Ready"), ObjBindMethod(this, "Exited"))
	}
	Authorize(Target) {
		this.AuthorizedTarget := Target
		this.Note("authorize")
		return this.Permission
	}
	IsCurrent(Target) {
		this.CurrentTarget := Target
		this.Note("current")
		if this.Current is Error
			throw this.Current
		return this.Current
	}
	Spawn(Executable, Arguments, Done, Adopt) {
		this.Executable := Executable, this.Arguments := Arguments, this.Done := Done, this.Adopt := Adopt
		this.Note("spawn")
		Adopt.Call(this.Task)
		this.Note("adopted")
		return IsObject(this.Returned) || this.Returned != 0 ? this.Returned : this.Task
	}
	TaskStart(*) {
		this.Note("start")
		if this.StartAnswer is Error
			throw this.StartAnswer
		return this.StartAnswer
	}
	Terminate(*) {
		this.Note("terminate")
		if this.StopAnswer is Error
			throw this.StopAnswer
		return this.StopAnswer
	}
	ProcessId(*) {
		this.Note("pid")
		return this.Pid
	}
	Read(Target) {
		this.ReadTarget := Target
		this.Note("read")
		if this.Observation is Error
			throw this.Observation
		return this.Observation
	}
	Live(Receipt, Target) {
		this.LiveReceipt := Receipt, this.LiveTarget := Target
		this.Note("live")
		if this.LiveAnswer is Error
			throw this.LiveAnswer
		return this.LiveAnswer
	}
	Clock() {
		this.Note("clock")
		return this.Now
	}
	Failed(Kind, Err) {
		this.Errors.Push(Kind . ": " . Type(Err) . ": " . Err.Message)
	}
	Retired(Target) {
		this.RetiredTarget := Target
		this.Note("retire")
		if this.RetireAnswer is Error
			throw this.RetireAnswer
		return this.RetireAnswer
	}
	Ready(Target, Receipt) {
		this.ReadyTarget := Target, this.ReadyReceipt := Receipt
		this.Note("ready")
	}
	Exited(Code, Target) {
		this.ExitCode := Code, this.ExitTarget := Target
		this.Note("exit")
	}
	/** The calls since the last reading, in order. */
	Take() {
		Text := _LORO_Join(this.Events, " ")
		this.Events := []
		return Text
	}
	/** Runs Action at the next call of the port Name, or a later one. */
	At(Name, Action, Later := 1) {
		this.Hooks[Name . "#" . (this.Counts.Get(Name, 0) + Later)] := Action
	}
	/** Releases what a case left, and proves no port ran inside Critical. */
	Close() {
		Suspend(false)
		this.Hooks := Map()
		this.StopAnswer := true, this.RetireAnswer := true
		AssertTrue(this.Owner.Stop(), "the case leaves no runtime behind")
		AssertFalse(this.Owner.HasOwner())
		AssertEqual("", this.CriticalPorts, "no port runs inside Critical")
	}
}

_LORO_Join(Items, Separator) {
	Text := ""
	for Item in Items
		Text .= (A_Index == 1 ? "" : Separator) . Item
	return Text
}

/** Runs Body, which must throw a TypeError with this exact message and subject. */
_LORO_Refuses(Body, Message, Subject, Label) {
	Caught := 0
	try Body.Call()
	catch Any as Err
		Caught := Err
	AssertTrue(Caught is TypeError, Label . " is refused with a TypeError")
	AssertEqual(Message, Caught.Message, Label)
	AssertEqual(Subject, Caught.Extra, Label . " names its subject")
	if Subject != ""
		AssertEqual("OllamaRuntimeOwner.Prototype.__New", Caught.What, Label . " blames the constructor")
}





; ==============================
; ==============================
; ======= 2/ Constructor =======
; ==============================
; ==============================

_LORO_BadPaths() {
	return [0, 5, "", "kit\launch.ps1", "C:kit", "C:/kit/launch.ps1", "\\server\share\x", "1:\kit", "C:\kit`n\x", "C:\kit`r\x"]
}

_LORO_BadDigests() {
	return [0, "", _LORO_Digits("a", 63), _LORO_Digits("a", 65), _LORO_Digits("A", 64), _LORO_Digits("g", 64)]
}

_LORO_LeastIsEnough() {
	Options := _LORO_LeastOptions()
	Owner := OllamaRuntimeOwner(Options)
	AssertEqual(false, Owner.HasOwner(), "a new owner holds no runtime")
	AssertEqual(false, Owner.CallbacksRetired)
	AssertEqual(0, Owner.Generation)
	AssertEqual(true, Owner.Stop(), "and has nothing to stop")
	Options["launcher"] := "C:\elsewhere.ps1"
	AssertEqual("C:\kit\launch.ps1", Owner.Options["launcher"], "a later change of the caller's map reaches nothing")
	; The shortest deadline a relay may have.
	Options := _LORO_LeastOptions()
	for Name in ["ProxyRelayDialMs", "ProxyRelayHandshakeMs", "ProxyRelayIdleMs", "ProxyRelayProbeMs", "ProxyListProbeMs"]
		Options["proxy"][Name] := 1
	AssertEqual(1, OllamaRuntimeOwner(Options).Options["proxy"]["ProxyRelayDialMs"])
}
Test("owned runtime admission: the captured dependencies alone are enough (ollama-runtime-admission)", _LORO_LeastIsEnough)

_LORO_CapturesRefused() {
	_LORO_Refuses(() => OllamaRuntimeOwner({}), "Runtime ownership requires a trusted launcher path.", "", "options that are no map")
	for Row in [["launcher", "Runtime ownership requires a trusted launcher path."],
			["helper", "Runtime ownership requires a trusted launcher path."],
			["environment", "Runtime ownership requires the captured shared serve environment."]]
		_LORO_EachBad(Row[1], _LORO_BadPaths(), Row[2])
	for Row in [["helper_sha256", "Runtime ownership requires a trusted launcher path."],
			["environment_sha256", "Runtime ownership requires the captured shared serve environment."]]
		_LORO_EachBad(Row[1], _LORO_BadDigests(), Row[2])
	_LORO_EachBad("proxy", [0, "", {}, []], "Runtime ownership requires the captured proxy dependencies.")
	_LORO_EachBad("on_retired", [0, "", {}, "Retire"], "Runtime ownership requires an independent physical retirement observer.")
}
Test("owned runtime admission: a missing or malformed capture is refused by name (ollama-runtime-admission)", _LORO_CapturesRefused)

/** Refuses each Value of the option Name, and its absence. */
_LORO_EachBad(Name, Values, Message) {
	for Value in Values {
		Options := _LORO_LeastOptions()
		Options[Name] := Value
		_LORO_Refuses(() => OllamaRuntimeOwner(Options), Message, "", Name . " " . A_Index)
	}
	Options := _LORO_LeastOptions()
	Options.Delete(Name)
	_LORO_Refuses(() => OllamaRuntimeOwner(Options), Message, "", Name . " absent")
}

_LORO_ProxyRefused() {
	for Row in [["Path", "Runtime proxy capture requires a local path.", _LORO_BadPaths(),
				["VendorDirectory", "ProxyPolicyPath", "UpdaterDefaultsPath", "RouteOriginsPath", "ProxyRelayContractPath"]],
			["Digest", "Runtime proxy capture requires its digest.", _LORO_BadDigests(),
				["VendorSha256", "ProxyPolicySha256", "UpdaterDefaultsSha256", "RouteOriginsSha256", "ProxyRelayContractSha256"]],
			["Deadline", "Runtime proxy capture requires its relay deadlines.", [0, -1, "10", 1.5, ""],
				["ProxyRelayDialMs", "ProxyRelayHandshakeMs", "ProxyRelayIdleMs", "ProxyRelayProbeMs", "ProxyListProbeMs"]]]
		for Name in Row[4] {
			for Value in Row[3] {
				Options := _LORO_LeastOptions()
				Options["proxy"][Name] := Value
				_LORO_Refuses(() => OllamaRuntimeOwner(Options), Row[2], Name, Name . " " . A_Index)
			}
			Options := _LORO_LeastOptions()
			Options["proxy"].Delete(Name)
			_LORO_Refuses(() => OllamaRuntimeOwner(Options), Row[2], Name, Name . " absent")
		}
	Message := "An installed relay requires its local path and digest."
	for Path in _LORO_BadPaths() {
		Options := _LORO_LeastOptions()
		Options["proxy"]["ProxyRelayPath"] := Path
		Options["proxy"]["ProxyRelaySha256"] := _LORO_Digits("e", 64)
		_LORO_Refuses(() => OllamaRuntimeOwner(Options), Message, "", "relay path " . A_Index)
	}
	for Digest in _LORO_BadDigests() {
		Options := _LORO_LeastOptions()
		Options["proxy"]["ProxyRelayPath"] := "C:\kit\relay.exe"
		Options["proxy"]["ProxyRelaySha256"] := Digest
		_LORO_Refuses(() => OllamaRuntimeOwner(Options), Message, "", "relay digest " . A_Index)
	}
}
Test("owned runtime admission: every proxy capture and relay is checked by name (ollama-runtime-admission)", _LORO_ProxyRefused)

_LORO_PortsRefused() {
	for Name in ["spawn", "factory", "read_ready", "live_identity", "clock", "on_error"]
		for Value in [0, "", "Call", {}] {
			Options := _LORO_LeastOptions()
			Options[Name] := Value
			_LORO_Refuses(() => OllamaRuntimeOwner(Options), "Runtime native port must be callable.", Name, Name . " " . A_Index)
		}
}
Test("owned runtime admission: a port that cannot be called is refused by name (ollama-runtime-admission)", _LORO_PortsRefused)





; ==========================================
; ==========================================
; ======= 3/ Target And Consent Gate =======
; ==========================================
; ==========================================

/** Admits the target after Change, or refuses it before any consent is asked. */
_LORO_TargetCase(Change, Admitted, Label) {
	W := _LORO_World()
	try {
		Change.Call(W.Target)
		if Admitted {
			AssertEqual(true, W.Run(), Label . " is admitted")
			AssertEqual("current authorize current spawn adopted current start current", W.Take(), Label)
			return
		}
		Caught := 0
		try W.Run()
		catch Any as Err
			Caught := Err
		AssertTrue(Caught is TypeError, Label . " is refused")
		AssertEqual("Runtime start requires a captured target and source-owned consent.", Caught.Message, Label)
		AssertEqual("", W.Take(), Label . " asks nothing and starts nothing")
		AssertEqual(false, W.Owner.HasOwner(), Label)
	} finally W.Close()
}

_LORO_TargetBoundaries() {
	SetPort(Port, Target) {
		Target["port"] := Port
		Target["origin"] := "http://127.0.0.1:" . Port
	}
	for Row in [[0, false], [1, true], [65535, true], [65536, false], [-1, false], ["23456", false], [23456.0, false]]
		_LORO_TargetCase(SetPort.Bind(Row[1]), Row[2], "port " . A_Index)
	SetValue(Name, Value, Target) {
		Target[Name] := Value
	}
	for Row in [["started_tick", 0, false], ["started_tick", 1, true], ["started_tick", "1000", false], ["started_tick", -4, false],
			["deadline_ms", 0, false], ["deadline_ms", 1, true], ["deadline_ms", 2147483647, true],
			["deadline_ms", 2147483648, false], ["deadline_ms", "500", false], ["deadline_ms", -1, false],
			["origin", "http://localhost:23456", false], ["origin", "http://127.0.0.1:23457", false],
			["executable", "C:\own\versions\v1\other.exe", false], ["executable", "C:\own\versions\v1\OLLAMA.exe", false],
			["models_dir", "C:\own\Models", false], ["models_dir", "C:\elsewhere\models", false]]
		_LORO_TargetCase(SetValue.Bind(Row[1], Row[2]), Row[3], Row[1] . " " . A_Index)
	for Name in ["root_identity", "version_identity"]
		for Value in ["", 0, "0a1b2c3d", "0a1b2c3:0123456789abcdef", "00a1b2c3d:0123456789abcdef", "0a1b2c3d:0123456789abcde",
				"0a1b2c3d:0123456789abcdef0", "0A1b2c3d:0123456789abcdef", "0a1b2c3d-0123456789abcdef"]
			_LORO_TargetCase(SetValue.Bind(Name, Value), false, Name . " " . A_Index)
	for Name in ["ticket", "runtime_ticket"]
		for Value in ["", 0, _LORO_Digits("6", 31), _LORO_Digits("6", 33), _LORO_Digits("A", 32), _LORO_Digits("g", 32)]
			_LORO_TargetCase(SetValue.Bind(Name, Value), false, Name . " " . A_Index)
	for Value in _LORO_BadDigests()
		_LORO_TargetCase(SetValue.Bind("manifest_sha256", Value), false, "manifest " . A_Index)
}
Test("owned runtime admission: the target is refused just outside each boundary (ollama-runtime-admission)", _LORO_TargetBoundaries)

_LORO_TargetPaths() {
	; The derived paths follow the bad one, so only the local-path rule can refuse it.
	Move(Name, Value, Target) {
		Target[Name] := Value
		if Name == "managed_root"
			Target["models_dir"] := Value . "\models"
		else if Name == "version_path"
			Target["executable"] := Value . "\ollama.exe"
	}
	_LORO_TargetCase(Move.Bind("managed_root", "D:\moved"), true, "another local root")
	for Name in ["managed_root", "version_path", "executable", "models_dir"]
		for Value in _LORO_BadPaths()
			_LORO_TargetCase(Move.Bind(Name, Value), false, Name . " " . A_Index)
	Remove(Name, Target) {
		Target.Delete(Name)
	}
	for Name in _LORO_Target() {
		if Name == "port" || Name == "started_tick" || Name == "deadline_ms"
			continue
		_LORO_TargetCase(Remove.Bind(Name), false, Name . " absent")
	}
	; A number that is absent is refused too, before anything is asked.
	for Name in ["port", "started_tick", "deadline_ms"] {
		W := _LORO_World()
		try {
			W.Target.Delete(Name)
			Refused := false
			try W.Run()
			catch Error
				Refused := true
			AssertEqual(true, Refused, Name . " absent")
			AssertEqual("", W.Take(), Name . " absent starts nothing")
			AssertEqual(false, W.Owner.HasOwner(), Name)
		} finally W.Close()
	}
}
Test("owned runtime admission: a target path that is not local or lacks a field is refused (ollama-runtime-admission)", _LORO_TargetPaths)

_LORO_AuthorityRefused() {
	W := _LORO_World()
	Good := W.Authority, Call := (*) => true
	try {
		for Row in [[W.Target, 0, 0, 0], [W.Target, Map("authorize", Call), 0, 0], [W.Target, Map("is_current", Call), 0, 0],
				[W.Target, Map("authorize", 1, "is_current", Call), 0, 0], [W.Target, Map("authorize", Call, "is_current", 1), 0, 0],
				[W.Target, Good, {}, 0], [W.Target, Good, 0, {}], [{}, Good, 0, 0]] {
			Caught := 0
			try W.Owner.Start(Row*)
			catch Any as Err
				Caught := Err
			AssertTrue(Caught is TypeError, "start arguments " . A_Index)
			AssertEqual("Runtime start requires a captured target and source-owned consent.", Caught.Message)
			AssertEqual(false, W.Owner.HasOwner())
		}
		AssertEqual("", W.Take(), "no refused start asks for a consent")
		AssertEqual(true, W.Owner.Start(W.Target, W.Authority), "neither observer is required")
	} finally W.Close()
}
Test("owned runtime admission: a start without a callable consent is refused (ollama-runtime-admission)", _LORO_AuthorityRefused)

_LORO_BlockedStart() {
	global _OllamaIdentityPendingHandles
	Saved := _OllamaIdentityPendingHandles
	W := _LORO_World()
	try {
		; A handle Windows cannot close is an unsettled identity probe.
		_OllamaIdentityPendingHandles := Map(0x7FFFFFF1, true)
		AssertEqual(false, W.Run(), "an unsettled identity probe blocks a new runtime")
		AssertEqual(true, W.Owner.HasOwner(), "and counts as an owner")
		AssertEqual(false, W.Owner.Stop(), "that a stop cannot settle")
		AssertFalse(W.Owner.Record is Map, "no record was made")
		_OllamaIdentityPendingHandles := Saved
		Suspend(true)
		AssertEqual(false, W.Run(), "a paused driver starts nothing")
		AssertFalse(W.Owner.Record is Map)
		Suspend(false)
		AssertEqual("", W.Take())
		AssertEqual(true, W.Run())
		AssertEqual(1, W.Owner.Generation, "refused starts take no generation")
		W.Take()
		AssertEqual(false, W.Run(), "a second start is refused while one is held")
		AssertEqual("", W.Take(), "without asking anything")
		_OllamaIdentityPendingHandles := Map(0x7FFFFFF1, true)
		AssertEqual(false, W.Owner.Stop(), "the runtime stops but the probe's handle remains")
		AssertFalse(W.Owner.Record is Map)
		AssertEqual(true, W.Owner.HasOwner())
	} finally {
		_OllamaIdentityPendingHandles := Saved
		W.Close()
	}
}
Test("owned runtime admission: a probe debt, a pause and a held runtime block a start (ollama-runtime-admission)", _LORO_BlockedStart)

_LORO_ConsentIsStrict() {
	for Answer in [false, 0, "1", "true", 1.0, 2, ""] {
		W := _LORO_World()
		try {
			W.Permission := Answer
			AssertEqual(false, W.Run(), "consent " . A_Index)
			AssertEqual("current authorize retire", W.Take(), "nothing is launched without a Boolean consent " . A_Index)
			AssertEqual(false, W.Owner.HasOwner())
			AssertEqual(0, W.Errors.Length, "a refusal is no failure")
		} finally W.Close()
		W := _LORO_World()
		try {
			W.Current := Answer
			AssertEqual(false, W.Run(), "currentness " . A_Index)
			AssertEqual("current retire", W.Take(), "a withdrawn source is never asked for consent " . A_Index)
		} finally W.Close()
	}
	W := _LORO_World()
	try {
		W.At("authorize", () => (W.AuthorizedTarget["port"] := 1, W.AuthorizedTarget["managed_root"] := "Z:\"))
		W.At("current", () => (W.CurrentTarget["port"] := 2))
		AssertEqual(true, W.Run())
		AssertEqual(23456, W.CurrentTarget["port"], "each question receives its own copy of the target")
		W.Target["port"] := 9
		AssertEqual(23456, W.Owner.Record["target"]["port"], "the caller's map changes nothing afterwards")
	} finally W.Close()
}
Test("owned runtime admission: only a Boolean consent launches (ollama-runtime-admission)", _LORO_ConsentIsStrict)





; =========================
; =========================
; ======= 4/ Launch =======
; =========================
; =========================

_LORO_CommandLine() {
	W := _LORO_World()
	try {
		AssertEqual(true, W.Run())
		AssertEqual(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", W.Executable)
		AssertEqual(_LORO_Join(_LORO_ExpectedArguments(), "`n"), _LORO_Join(W.Arguments, "`n"))
	} finally W.Close()
	Proxy := _LORO_Proxy()
	Proxy["ProxyRelayPath"] := "C:\kit\relay.exe", Proxy["ProxyRelaySha256"] := _LORO_Digits("e", 64)
	W := _LORO_World(Map("proxy", Proxy, "powershell", "E:\ps\powershell.exe"))
	try {
		AssertEqual(true, W.Run())
		AssertEqual("E:\ps\powershell.exe", W.Executable)
		Expected := _LORO_ExpectedArguments()
		Expected.Push("-ProxyRelayPath", "C:\kit\relay.exe", "-ProxyRelaySha256", _LORO_Digits("e", 64))
		AssertEqual(_LORO_Join(Expected, "`n"), _LORO_Join(W.Arguments, "`n"), "an installed relay ends the command line")
	} finally W.Close()
	W := _LORO_World(Map("powershell", "powershell.exe"))
	try {
		AssertEqual(false, W.Run(), "a PowerShell found through PATH is refused")
		AssertEqual("start: ValueError: The native PowerShell executable must be local and absolute.", _LORO_Join(W.Errors, "|"))
		AssertEqual("current authorize current retire", W.Take())
	} finally W.Close()
}
Test("owned runtime admission: the launcher receives its exact command line (ollama-runtime-launch-order)", _LORO_CommandLine)

_LORO_ExpectedArguments() {
	return ["-NoLogo", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "RemoteSigned", "-File", "C:\kit\launch.ps1",
		"-ManagedHelperPath", "D:\kit\files.ps1", "-ManagedHelperSha256", _LORO_Digits("a", 64),
		"-ManagedRoot", "C:\own", "-RootIdentity", "0a1b2c3d:0123456789abcdef",
		"-PublishedPath", "C:\own\versions\v1", "-StageIdentity", "1a1b2c3d:1123456789abcdef",
		"-TicketId", _LORO_Digits("6", 32), "-ManifestSha256", _LORO_Digits("c", 64),
		"-RuntimeTicket", _LORO_Digits("7", 32), "-Port", "23456", "-StartedTick", "1000", "-DeadlineMs", "500",
		"-ServeEnvironmentPath", "C:\kit\environment.json", "-ServeEnvironmentSha256", _LORO_Digits("b", 64),
		"-VendorDirectory", "C:\kit\vendor", "-VendorSha256", _LORO_Digits("1", 64),
		"-ProxyPolicyPath", "C:\kit\policy.json", "-ProxyPolicySha256", _LORO_Digits("2", 64),
		"-UpdaterDefaultsPath", "C:\kit\defaults.json", "-UpdaterDefaultsSha256", _LORO_Digits("3", 64),
		"-RouteOriginsPath", "C:\kit\origins.json", "-RouteOriginsSha256", _LORO_Digits("4", 64),
		"-ProxyRelayContractPath", "C:\kit\relay.json", "-ProxyRelayContractSha256", _LORO_Digits("5", 64),
		"-ProxyRelayDialMs", "11", "-ProxyRelayHandshakeMs", "12", "-ProxyRelayIdleMs", "13", "-ProxyRelayProbeMs", "14",
		"-ProxyListProbeMs", "15"]
}

_LORO_NativeFactory() {
	Seen := Map()
	W := _LORO_World()
	Factory(Executable, Arguments, Done, Chunk?, Adopt?, MaxBytes?, Capture?, Private?) {
		Seen["executable"] := Executable, Seen["arguments"] := Arguments.Length, Seen["done"] := Done
		Seen["rest"] := (IsSet(Chunk) ? "chunk" : "none") . " " . (IsSet(Adopt) ? "adopt" : "none")
			. " " . MaxBytes . " " . Capture . " " . Private
		return W.Task
	}
	W.Owner.Options.Delete("spawn")
	W.Owner.Options["factory"] := Factory
	try {
		AssertEqual(true, W.Run(), "the shared worker factory launches the runtime")
		AssertEqual("none none 0 0 1", Seen["rest"], "no output cap, no capture, private diagnostics")
		AssertEqual(A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe", Seen["executable"])
		AssertEqual(_LORO_ExpectedArguments().Length, Seen["arguments"])
		AssertEqual(true, W.Owner.Record["task"] == W.Task, "the factory's task is the one held")
		W.Take()
		Seen["done"].Call(3, "", "")
		AssertEqual("current exit retire", W.Take(), "its end reaches this owner")
	} finally W.Close()
}
Test("owned runtime admission: the shared worker factory gets a private uncaptured launch (ollama-runtime-launch-order)", _LORO_NativeFactory)

_LORO_LaunchFailures() {
	Exact := "TypeError: Runtime launch requires its exact adopted tree-owned task."
	Lazy := "TypeError: Runtime construction requires one exact lazy task."
	for Row in [["a refused start", (W) => W.StartAnswer := false, "start current", ""],
			["a textual start receipt", (W) => W.StartAnswer := "1", "start", ""],
			["a start that throws", (W) => W.StartAnswer := OSError("no process"), "start", "start: OSError: no process"],
			["a returned value that is no task", (W) => W.Returned := "task", "", "start: " . Exact],
			["another returned task", (W) => W.Returned := W.Task.Clone(), "", "start: " . Exact],
			["a task whose start vanished", (W) => W.At("adopted", () => W.Task.DeleteProp("start")), "", "start: " . Exact],
			["a task whose identity vanished", (W) => W.At("adopted", () => W.Task.DeleteProp("processId")), "", "start: " . Exact
				. '|retirement receipt: MethodError: This value of type "Object" has no method named "processId".'],
			["an adopted task without start", (W) => W.Task.DeleteProp("start"), "", "start: " . Lazy],
			["an adopted task without termination", (W) => W.Task.DeleteProp("requestTerminate"), "", "start: " . Lazy],
			["an adopted task without identity", (W) => W.Task.DeleteProp("processId"), "", "start: " . Lazy],
			["a second adoption", (W) => W.At("adopted", () => W.Adopt.Call(W.Task)), "", "start: " . Lazy]] {
		W := _LORO_World()
		try {
			Row[2].Call(W)
			AssertEqual(false, W.Run(), Row[1])
			AssertEqual(Row[3] == "" ? 0 : 1, W.Counts.Get("start", 0), Row[1] . " starts at most once")
			AssertEqual(Row[4], _LORO_Join(W.Errors, "|"), Row[1])
			AssertEqual(1, W.Counts["retire"], Row[1] . " releases the version once")
			AssertEqual(InStr(Row[1], "an adopted") ? 0 : 1, W.Counts.Get("terminate", 0), Row[1] . " retires the adopted task")
			AssertEqual(false, W.Owner.HasOwner(), Row[1])
			AssertEqual(0, W.Counts.Get("exit", 0) + W.Counts.Get("ready", 0), Row[1] . " tells no observer")
		} finally W.Close()
	}
	; Without its termination the task cannot be retired: the owner keeps it.
	W := _LORO_World()
	try {
		W.At("adopted", () => W.Task.DeleteProp("requestTerminate"))
		AssertEqual(false, W.Run())
		AssertEqual("start: " . Exact, W.Errors[1])
		AssertEqual(true, W.Owner.HasOwner(), "a task that cannot be terminated stays owned")
		W.Task.requestTerminate := ObjBindMethod(W, "Terminate")
	} finally W.Close()
}
Test("owned runtime admission: a launch that fails retires the adopted task once (ollama-runtime-launch-order)", _LORO_LaunchFailures)

/** The four ways a source is withdrawn while a port runs. */
_LORO_Withdrawals(W) {
	return Map("stop", () => W.Owner.Stop(),
		"refused stop", () => (W.StopAnswer := false, W.Owner.Stop()),
		"end", () => W.Done.Call(9, "", ""),
		"held end", () => (W.RetireAnswer := false, W.Done.Call(9, "", "")),
		"pause", () => Suspend(true),
		"stale", () => W.Current := false)
}

_LORO_WithdrawnDuringLaunch() {
	for Row in [["current", 1, 0], ["authorize", 1, 0], ["current", 2, 0], ["spawn", 1, 1], ["adopted", 1, 1], ["current", 3, 1],
			["start", 1, 2], ["current", 4, 2]]
		for Kind in ["stop", "refused stop", "end", "held end", "pause", "stale"] {
			if Row[3] == 0 && InStr(Kind, "end")
				continue
			Label := Kind . " during " . Row[1] . " " . Row[2]
			W := _LORO_World()
			try {
				W.At(Row[1], _LORO_Withdrawals(W)[Kind], Row[2])
				; A currentness port that turns stale answers its new value at once.
				AssertEqual(false, W.Run(), Label . " refuses the launch")
				AssertEqual(Row[3] == 2 ? 1 : 0, W.Counts.Get("start", 0), Label . " starts nothing further")
				AssertEqual(0, W.Counts.Get("exit", 0), Label . " publishes no exit")
				; A task already gone when its adoption returns is refused as a foreign one.
				if Row[1] != "adopted"
					AssertEqual(0, W.Errors.Length, Label . " is no failure")
				Suspend(false)
				Held := Kind == "refused stop" && Row[3] > 0 || Kind == "held end"
				AssertEqual(Held, W.Owner.HasOwner(), Label)
				W.StopAnswer := true, W.RetireAnswer := true, W.Current := true
				AssertEqual(true, W.Owner.Stop(), Label . " settles")
				AssertEqual(Kind == "held end" ? 2 : 1, W.Counts["retire"], Label . " releases the version once")
			} finally W.Close()
		}
}
Test("owned runtime admission: a source withdrawn at any launch step launches nothing more (ollama-runtime-launch-order)",
	_LORO_WithdrawnDuringLaunch)

_LORO_CriticalCaller() {
	Previous := Critical("On")
	W := _LORO_World()
	try {
		AssertEqual(true, W.Run())
		AssertTrue(A_IsCritical, "a launch gives the caller its Critical back")
		W.Take()
		AssertEqual(true, W.Owner.Stop())
		AssertTrue(A_IsCritical, "and so does a stop")
		AssertEqual("read pid terminate retire", W.Take(), "a stop captures the receipt, ends the task, then releases the files")
		AssertEqual(true, W.Run(), "a settled owner launches again")
		AssertEqual(2, W.Owner.Generation)
		W.Done.Call(5, "", "")
		AssertTrue(A_IsCritical, "and so does a terminal delivery")
		AssertEqual(5, W.ExitCode)
		AssertEqual("", W.CriticalPorts, "every port ran outside it")
	} finally {
		Critical(Previous)
		W.Close()
	}
}
Test("owned runtime admission: a Critical caller keeps its state while ports run free (ollama-runtime-launch-order)", _LORO_CriticalCaller)

_LORO_Architectures() {
	for Row in [[0x8664, "x86_64"], [0xaa64, "arm64"]]
		AssertEqual(Row[2], OllamaRuntime_HostArchitecture(_LORO_Answer.Bind(Row[1])))
	for Machine in [0, 0x8663, 0x8665, 0xaa63, 0xaa65, 0x14c] {
		Caught := 0
		try OllamaRuntime_HostArchitecture(_LORO_Answer.Bind(Machine))
		catch Any as Err
			Caught := Err
		AssertTrue(Caught is ValueError, "machine " . Machine)
		AssertEqual("This native host architecture has no admitted managed Ollama asset.", Caught.Message)
	}
	for Machine in ["34404", 34404.0, ""] {
		Caught := 0
		try OllamaRuntime_HostArchitecture(_LORO_Answer.Bind(Machine))
		catch Any as Err
			Caught := Err
		AssertTrue(Caught is TypeError, "an observation that is no integer " . A_Index)
		AssertEqual("Native host architecture observation must be an integer.", Caught.Message)
	}
	; Windows tells a 32-bit process the native machine in the second variable.
	Native := EnvGet("PROCESSOR_ARCHITEW6432") != "" ? EnvGet("PROCESSOR_ARCHITEW6432") : EnvGet("PROCESSOR_ARCHITECTURE")
	AssertEqual(Map("AMD64", "x86_64", "ARM64", "arm64")[Native], OllamaRuntime_HostArchitecture(), "this computer's own machine")
}
_LORO_Answer(Value) {
	return Value
}
Test("owned runtime admission: only the two shipped architectures are named (ollama-runtime-admission)", _LORO_Architectures)
