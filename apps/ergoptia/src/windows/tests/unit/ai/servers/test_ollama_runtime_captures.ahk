; tests/unit/ai/servers/test_ollama_runtime_captures.ahk

; ==============================================================================
; MODULE: Owned Ollama Runtime Captures
; DESCRIPTION:
; The dependencies a runtime owner captures before anything runs: launcher,
; helper, environment, proxy and ports, each refused by name when malformed.
; Holds the recording runtime its sibling tests share: every native step is a
; port that notes its call. No process is started and no file is touched.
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
