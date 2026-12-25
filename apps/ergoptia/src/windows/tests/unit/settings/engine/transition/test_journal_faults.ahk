; tests/unit/settings/engine/transition/test_journal_faults.ahk

; ==============================================================================
; MODULE: Config Transition Single Fault Sweep
; DESCRIPTION:
; Breaks one filesystem call at a time, at every position of a whole
; prepare-apply-recover run, and proves that the next clean start always leaves
; the settings files entirely old or entirely new.
; ==============================================================================

#Requires AutoHotkey v2.0





; ==========================
; ==========================
; ======= 1/ Harness =======
; ==========================
; ==========================

; Wraps one port method so that its Nth matching call misbehaves once.
; @param Port {Map} Port to damage in place.
; @param Method {String} Adapter name.
; @param Match {String} Path the call must end on ("" for any call).
; @param Fault {Func} Receives the real adapter then its arguments.
; @param Nth {Integer} Which matching call fails.
; @return {Map} State whose "hits" counts the matching calls.
_TJF_Arm(Port, Method, Match, Fault, Nth := 1) {
	State := Map("hits", 0)
	Port[Method] := _TJF_Call.Bind(State, Port[Method], Match, Fault, Nth)
	return State
}

_TJF_Call(State, Base, Match, Fault, Nth, Args*) {
	Path := Args.Length == 2 && InStr(Args[2], ":\") ? Args[2] : Args[1]
	if Match == "" || Path == Match {
		State["hits"] += 1
		if State["hits"] == Nth
			return Fault.Call(Base, Args*)
	}
	return Base.Call(Args*)
}

_TJF_Zero(Base, Args*) {
	return 0
}

_TJF_No(Base, Args*) {
	return "refused"
}

_TJF_Throw(Base, Args*) {
	throw OSError("injected fault")
}

; The action happens but the adapter reports failure.
_TJF_LieFailed(Base, Args*) {
	Base.Call(Args*)
	return 0
}

; The adapter reports success without doing anything.
_TJF_LieDone(Base, Args*) {
	return 1
}

; Writes the given bytes at a path, then refuses.
_TJF_Plant(Store, Path, Content, Base, Args*) {
	_CTT_SetFile(Store, Path, Content)
	return 0
}

; Runs the real call, then overwrites a path behind the caller's back.
_TJF_ThenCorrupt(Store, Path, Base, Args*) {
	Result := Base.Call(Args*)
	_CTT_SetFile(Store, Path, "corrupted")
	return Result
}

_TJF_Locator() {
	return "C:\stable\paths.toml"
}

_TJF_Path(Name) {
	return "D:\config\" . Name . ".toml"
}

; Four targets covering every shape: rewrite, creation, deletion, locator.
_TJF_Seed(Store) {
	_CTT_SetFile(Store, _TJF_Path("rewrite"), "rewrite-old")
	_CTT_SetFile(Store, _TJF_Path("gone"), "gone-old")
	_CTT_SetFile(Store, _TJF_Locator(), "locator-old")
}

_TJF_Specs() {
	return [
		Map("path", _TJF_Path("rewrite"), "new_present", 1, "new_content", "rewrite-new"),
		Map("path", _TJF_Path("born"), "new_present", 1, "new_content", "born-new"),
		Map("path", _TJF_Path("gone"), "new_present", 0, "new_content", ""),
		Map("path", _TJF_Locator(), "new_present", 1, "new_content", "locator-new")]
}

; Names the side the four files are on, or "mixed".
_TJF_Side(Store) {
	Seen := ""
	for Name in ["rewrite", "born", "gone"] {
		Content := _CTT_GetFile(Store, _TJF_Path(Name))
		Seen .= (Content is String ? Content : "-") . "|"
	}
	Seen .= _CTT_GetFile(Store, _TJF_Locator())
	if Seen == "rewrite-old|-|gone-old|locator-old"
		return "old"
	return Seen == "rewrite-new|born-new|-|locator-new" ? "new" : "mixed: " . Seen
}

_TJF_Prepare(Port) {
	return ConfigTransitionPrepare(_TJF_Locator(), _TJF_Specs(), Port, "tjf")
}

; A store whose apply was interrupted after the given boundary.
_TJF_Interrupted(Point) {
	Store := _CTT_NewStore()
	_TJF_Seed(Store)
	_TJF_Prepare(_CTT_Port(Store))
	try ConfigTransitionApply(_TJF_Locator(), _CTT_Port(Store),
		_CTT_PauseAt.Bind([], Point))
	catch as Err
		AssertTrue(InStr(Err.Message, Point) > 0, Err.Message)
	return Store
}

_TJF_AssertSettled(Store, Allowed, Label) {
	Result := ConfigTransitionRecover(_TJF_Locator(), _CTT_Port(Store))
	Side := _TJF_Side(Store)
	AssertEqual("ok", Result["status"], Label . " then " . Result["kind"])
	AssertTrue(Side == "old" || Side == "new", Label . " left " . Side)
	if Allowed != ""
		AssertEqual(Allowed, Side, Label)
	AssertFalse(_CTT_GetFile(Store, ConfigTransitionWalPath(_TJF_Locator())) is String,
		Label . " keeps no journal")
}

_TJF_Methods() {
	return ["exists", "read", "read_bounded", "write_create_durable",
		"move_create", "move_replace", "delete", "hash"]
}

_TJF_Faults(Method) {
	; A string is a legal read, so a refused read answers 0 instead
	if Method == "exists"
		return [_TJF_No, _TJF_Throw]
	if Method == "read" || Method == "read_bounded" || Method == "hash"
		return [_TJF_Zero, _TJF_Throw]
	return [_TJF_Zero, _TJF_Throw, _TJF_LieFailed, _TJF_LieDone]
}





; =========================
; =========================
; ======= 2/ Sweeps =======
; =========================
; =========================

_TJF_SweepForward(Method) {
	for FaultIndex, Fault in _TJF_Faults(Method) {
		Nth := 0
		Loop {
			Nth += 1
			Store := _CTT_NewStore()
			_TJF_Seed(Store)
			Port := _CTT_Port(Store)
			State := _TJF_Arm(Port, Method, "", Fault, Nth)
			Committed := false
			if _TJF_Prepare(Port)["status"] == "ok"
				Committed := ConfigTransitionApply(_TJF_Locator(), Port)["kind"] == "committed_new"
			if State["hits"] < Nth
				break
			Label := Method . " fault " . FaultIndex . " call " . Nth
			if Committed
				AssertEqual("new", _TJF_Side(Store), Label)
			_TJF_AssertSettled(Store, Committed ? "new" : "", Label)
		}
		AssertTrue(Nth > 1, Method . " was exercised")
	}
}
for TJF_Method in _TJF_Methods()
	Test("config journal faults: " . TJF_Method . " breaking during prepare or apply (journal-sweep)",
		_TJF_SweepForward.Bind(TJF_Method))

_TJF_SweepRecovery(Method) {
	for Point, Wanted in Map("target:new:2", "old", "phase:committed_new", "new") {
		for FaultIndex, Fault in _TJF_Faults(Method) {
			Nth := 0
			Loop {
				Nth += 1
				Store := _TJF_Interrupted(Point)
				Port := _CTT_Port(Store)
				State := _TJF_Arm(Port, Method, "", Fault, Nth)
				Result := ConfigTransitionRecover(_TJF_Locator(), Port)
				if State["hits"] < Nth
					break
				Label := Point . " " . Method . " fault " . FaultIndex . " call " . Nth
				if Result["status"] == "ok" {
					AssertEqual("recovered_" . Wanted, Result["kind"], Label)
					AssertEqual(Wanted, _TJF_Side(Store), Label)
				}
				; A later clean start reaches the side the journal recorded
				if _CTT_GetFile(Store, ConfigTransitionWalPath(_TJF_Locator())) is String
					_TJF_AssertSettled(Store, Wanted, Label)
				else
					AssertEqual(Wanted, _TJF_Side(Store), Label)
			}
		}
	}
}
for TJF_Method in _TJF_Methods()
	Test("config journal faults: " . TJF_Method . " breaking during recovery (journal-sweep-recovery)",
		_TJF_SweepRecovery.Bind(TJF_Method))
