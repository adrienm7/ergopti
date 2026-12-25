; tests/unit/ai/servers/test_ollama_runtime_admission.ahk

; ==============================================================================
; MODULE: Owned Ollama Runtime Admission
; DESCRIPTION:
; What the runtime owner accepts before it launches: the target at each of its
; boundaries, the consent asked for, what blocks a start, and the native
; architectures an asset exists for. The recording runtime of the capture tests
; answers every port.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================================
; ==========================================
; ======= 1/ Target And Consent Gate =======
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





; ====================================
; ====================================
; ======= 2/ Host Architecture =======
; ====================================
; ====================================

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
