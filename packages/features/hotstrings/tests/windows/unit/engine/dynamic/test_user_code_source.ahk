; tests/unit/hotstrings/engine/dynamic/test_user_code_source.ahk

; ==============================================================================
; MODULE: The User's Programmable Source
; DESCRIPTION:
; Turning the programmable hotstrings on reads and loads the user's file; a
; missing or broken file turns them off and the menu says which. Their program
; answers in a strict format, and the switch never runs an old file.
; ==============================================================================

#Requires AutoHotkey v2.0
#Include %A_ScriptDir%/../hotstrings/engine/dynamic/user_code.ahk





; ==========================
; ==========================
; ======= 1/ Helpers =======
; ==========================
; ==========================

; An owner that records what it is asked. Its answers are its fields.
_UCS_Owner(Fields := {}) {
	Owner := { enabled: 0, ready: false, stopped: false, generation: 4, source: 0, active: Map(), debt: [], log: [],
		reloads: true, switches: true }
	for Name, Value in Fields.OwnProps()
		Owner.%Name% := Value
	Owner.DefineProp("SetEnabled", { Call: (This, Value) => (This.log.Push("enabled=" . Value), This.enabled := Value, This.switches) })
	Owner.DefineProp("Reload", { Call: (This, Rules, Source) => (This.log.Push("reload " . Rules.Length . " " . Source["content"]), This.reloads) })
	Owner.DefineProp("RefuseSource", { Call: (This, Reason) => (This.log.Push("refused " . Reason), true) })
	Owner.DefineProp("Invalidate", { Call: (This, Reason) => (This.log.Push("invalidate " . Reason), This.switches) })
	Owner.DefineProp("Count", { Call: (This) => 3 })
	Owner.DefineProp("Stop", { Call: (This) => (This.log.Push("stop"), This.switches) })
	return Owner
}

; What was asked since the last call.
_UCS_Told(Holder) {
	Text := "", Log := Holder.log
	for Line in Log
		Text .= (A_Index > 1 ? ", " : "") . Line
	Holder.log := []
	return Text
}

; Runs Body with an owner, a folder of its own, the option set and every other
; owner a port. Body receives the bench: folder, log, option, gate, timers.
_UCS_With(Owner, Body) {
	global _UserHotstringsOwner, _UserHotstringsLoader, _UserHotstringsLoadEpoch, _UserHotstringsLastRepair
	global _UserHotstringsProblem, _UserHotstringsJobs, _ConfigDir, Features, _DriverMenuReady
	Saved := [_UserHotstringsOwner, _UserHotstringsLoader, _UserHotstringsLoadEpoch, _UserHotstringsLastRepair,
		_UserHotstringsProblem, _UserHotstringsJobs, _ConfigDir, Features]
	HadMenu := IsSet(_DriverMenuReady), SavedMenu := HadMenu ? _DriverMenuReady : 0
	Folder := _LCT_TempDir()
	Bench := { folder: Folder, path: Folder . "personal_dynamic_hotstrings.ahk", log: [], timers: [], gate: 1, workers: [],
		option: Map("enabled", 1, "time_activation_seconds", 0.5) }
	Ports := Map(IsCategoryGated, (_This, Name) => Name == "Hotstrings" ? Bench.gate : 0,
		LoggerWarn, (_This, Tag, Text, Values*) => Bench.log.Push("WARN " . Format(Text, Values*)),
		LoggerError, (_This, Tag, Text, Values*) => Bench.log.Push("ERROR " . Format(Text, Values*)),
		LoggerInfo, (_This, Tag, Text, Values*) => Bench.log.Push("INFO " . Format(Text, Values*)),
		SetTimer, (_This, Callback := "", Period := "", *) => Bench.timers.Push(Callback, Period))
	try {
		_UserHotstringsOwner := Owner, _UserHotstringsLoader := 0, _UserHotstringsLoadEpoch := 10, _UserHotstringsLastRepair := ""
		_UserHotstringsProblem := "", _UserHotstringsJobs := Map(), _ConfigDir := Folder, _DriverMenuReady := true
		Features := Map("hotstrings", Map("dynamic", Map("user_code", Bench.option)))
		return _EXP_WithPorts(Ports, () => Body.Call(Bench))
	} finally {
		_UserHotstringsOwner := Saved[1], _UserHotstringsLoader := Saved[2], _UserHotstringsLoadEpoch := Saved[3]
		_UserHotstringsLastRepair := Saved[4], _UserHotstringsProblem := Saved[5], _UserHotstringsJobs := Saved[6]
		_ConfigDir := Saved[7], Features := Saved[8], _DriverMenuReady := HadMenu ? SavedMenu : unset
		DirDelete(Folder, true)
	}
}

_UCS_Write(Bench, Text) {
	if FileExist(Bench.path)
		FileDelete(Bench.path)
	FileAppend(Text, Bench.path, "UTF-8-RAW")
}

; Writes bytes that are no UTF-8 text.
_UCS_WriteDamaged(Bench) {
	Raw := FileOpen(Bench.path, "w")
	Raw.RawWrite(Buffer(3, 0xFF))
	Raw.Close()
}





; =================================
; =================================
; ======= 2/ Menu's answers =======
; =================================
; =================================

_UCS_CountAndMenu() {
	Owner := _UCS_Owner()
	_UCS_With(Owner, Body)
	Body(Bench) {
		global _UserHotstringsOwner, _DriverMenuReady
		AssertEqual(Bench.path, UserHotstringsSourcePath())
		AssertEqual(0, UserHotstringsCount(), "a file not loaded counts nothing")
		Owner.ready := true
		AssertEqual(3, UserHotstringsCount())
		_UserHotstringsOwner := 0
		AssertEqual(0, UserHotstringsCount())
		AssertEqual(1, _UserHotstringsRefreshMenu())
		AssertTrue(Bench.timers.Length == 2 && Bench.timers[1] == RebuildTrayMenu && Bench.timers[2] == -1, "the menu is drawn again once")
		_DriverMenuReady := false
		_UserHotstringsRefreshMenu()
		_DriverMenuReady := unset
		_UserHotstringsRefreshMenu()
		AssertEqual(2, Bench.timers.Length, "not before the first menu")
	}
}
Test("user code source: the menu counts the loaded rules (user-code-source)", _UCS_CountAndMenu)

_UCS_Reports() {
	_UCS_With(_UCS_Owner(), Body)
	Body(Bench) {
		global _UserHotstringsLoadEpoch, _UserHotstringsProblem
		AssertEqual("", UserHotstringsProblem())
		Told(Kind, Id) {
			AssertEqual(1, _UserHotstringsReport(Kind, Id))
			return _UCS_Told(Bench) . " / " . UserHotstringsProblem() . " / " . Bench.timers.Length
		}
		First := Told("source-missing", "load")
		AssertEqual(1, InStr(First, "WARN "))
		AssertContains(First, "does not exist")
		AssertContains(First, " / missing / 2")
		AssertEqual(" / missing / 2", Told("source-missing", "load"), "one problem is told once")
		_UserHotstringsLoadEpoch += 1
		AssertContains(Told("source-missing", "load"), " / missing / 4", "and again after another try")
		for Kind in ["source-unreadable", "source-load-failed"] {
			_UserHotstringsProblem := "", Bench.timers := []
			Broken := Told(Kind, "load")
			AssertEqual(1, InStr(Broken, "WARN "))
			AssertContains(Broken, Kind)
			AssertContains(Broken, " / failed / 2")
		}
		AssertEqual("ERROR Programmable source refused: source-missing (clock). / failed / 2", Told("source-missing", "clock"),
			"a driver's own failure is an error, not a problem of the file")
		AssertEqual("ERROR Programmable source refused: cancellation-refused (load). / failed / 2", Told("cancellation-refused", "load"))
	}
}
Test("user code source: a missing or broken file is told once in the menu (user-code-source)", _UCS_Reports)

_UCS_ExampleAndEditor() {
	_UCS_With(_UCS_Owner(), Body)
	Body(Bench) {
		global Features
		Opened := [], Switched := []
		Open(Works := true) {
			Port(_This, Path) {
				Opened.Push(Path)
				if !Works
					throw Error("no Notepad")
			}
			return _EXP_WithPorts(Map(UHN_OpenSource, Port), () => UserHotstringsOpenSource("menu", "arguments"))
		}
		Repair() => _EXP_WithPorts(Map(UserHotstringsSetEnabled, (_This, On) => (Switched.Push(On), "loaded")),
			() => UserHotstringsRepairWithExample("menu"))
		AssertEqual(0, Open())
		AssertEqual(0, Opened.Length, "a missing file is not created by opening it")
		AssertEqual("loaded", Repair(), "the new example loads at once")
		AssertEqual("INFO Example programmable source created.", _UCS_Told(Bench))
		Text := FSReadUtf8Exact(Bench.path)
		AssertExact(Chr(0xFEFF) . "; Personal programmable hotstrings. Existing files are never overwritten.", StrSplit(Text, "`n")[1])
		AssertContains(Text, '`treturn [Map("id", "clock", "suffix", "@clock", "preview", "Current time",`n')
		AssertEqual(1, Open())
		AssertEqual(Bench.path, _JoinParts(Opened))
		AssertEqual(0, Open(false))
		AssertEqual("ERROR The personal code editor could not be opened.", _UCS_Told(Bench))
		_UCS_Write(Bench, "mine")
		AssertEqual("loaded", Repair())
		AssertEqual("mine", FileRead(Bench.path), "the user's own file is never replaced")
		AssertEqual("INFO The programmable source already exists — kept unchanged.", _UCS_Told(Bench))
		Bench.option["enabled"] := 0
		AssertEqual(1, Repair())
		Bench.option["enabled"] := 1, Bench.gate := 0
		AssertEqual(1, Repair())
		Features["hotstrings"]["dynamic"] := Map()
		AssertEqual(1, Repair())
		AssertEqual("1 1", _JoinParts(Switched), "only a wanted option loads it")
		_UCS_Told(Bench)
		FileDelete(Bench.path)
		AssertEqual(0, _EXP_WithPorts(Map(FSWriteCreateDurable, (*) => 0), Repair))
		AssertEqual("ERROR The example programmable source could not be created.", _UCS_Told(Bench))
	}
}
Test("user code source: the menu creates the example and opens the file (user-code-source)", _UCS_ExampleAndEditor)





; =============================
; =============================
; ======= 3/ The switch =======
; =============================
; =============================

_UCS_Desired() {
	_UCS_With(0, Body)
	Body(Bench) {
		global Features, _UserHotstringsOwner
		AssertEqual(1, _UserHotstringsDesiredEnabled())
		Bench.option["enabled"] := 0
		AssertTrue(_UserHotstringsDesiredEnabled() is Integer && _UserHotstringsDesiredEnabled() == 0)
		Bench.option["enabled"] := 1, Bench.gate := 0
		AssertEqual(0, _UserHotstringsDesiredEnabled())
		Asked := []
		Init() => _EXP_WithPorts(Map(UserHotstringsSetEnabled, (_This, On) => (Asked.Push(On), "answer")), UserHotstringsInit)
		AssertEqual("answer", Init())
		First := _UserHotstringsOwner
		AssertTrue(First is UserHotstringOwner, "the start makes the owner")
		AssertTrue(First.ports["capture"] == _UserHotstringsCaptureRule && First.ports["current"] == _UserHotstringsCurrent
			&& First.ports["invoke"] == _UserHotstringsInvoke && First.ports["commit"] == _UserHotstringsCommit
			&& First.ports["report"] == _UserHotstringsReport)
		Bench.gate := 1
		Init()
		AssertTrue(_UserHotstringsOwner == First, "one owner for the whole session")
		AssertEqual("0 1", _JoinParts(Asked))
		Features["hotstrings"]["dynamic"] := Map()
		AssertEqual(0, _UserHotstringsDesiredEnabled())
	}
}
Test("user code source: the option and the Hotstrings switch decide (user-code-source)", _UCS_Desired)

_UCS_Switches() {
	Owner := _UCS_Owner()
	_UCS_With(Owner, Body)
	Body(Bench) {
		global _UserHotstringsOwner, _UserHotstringsProblem
		Reloads := 0, Reasons := [], Ended := true
		Turn(On) => _EXP_WithPorts(Map(UserHotstringsReload, (*) => (Reloads += 1, "reloaded"),
			UserHotstringsInvalidate, (_This, Reason) => (Reasons.Push(Reason), Ended)), () => UserHotstringsSetEnabled(On))
		for Wrong in ["1", 2, -1]
			AssertEqual("0 ", Turn(Wrong) . " " . _UCS_Told(Owner))
		_UserHotstringsProblem := "missing"
		AssertEqual("reloaded", Turn(1))
		AssertEqual("enabled=0, enabled=1", _UCS_Told(Owner), "nothing old runs while it changes")
		AssertEqual("missing", _UserHotstringsProblem, "an enable reports by itself")
		AssertEqual("enabled", _JoinParts(Reasons))
		; Already on: the file is read again only when it changed.
		_UCS_Write(Bench, "code")
		Owner.ready := true, Owner.source := Map("path", Bench.path, "present", 1, "content", "code"), Reloads := 0
		AssertEqual("1 0 1", Turn(1) . " " . Reloads . " " . Owner.ready)
		_UCS_Write(Bench, "Code")
		AssertEqual("reloaded 1 0", Turn(1) . " " . Reloads . " " . Owner.ready)
		Owner.ready := true, Owner.source := 0
		AssertEqual("reloaded", Turn(1))
		Owner.source := Map("path", Bench.path, "present", 1, "content", "Code"), Owner.enabled := 1, Owner.ready := false
		AssertEqual("reloaded", Turn(1), "a file whose load failed is read again")
		Owner.ready := true, Owner.enabled := 0
		AssertEqual("reloaded", Turn(1), "and one that was off")
		Reloads := 0
		AssertEqual("1 0 ", Turn(0) . " " . Reloads . " " . _UserHotstringsProblem, "off has no problem to show")
		_UCS_Told(Owner), Ended := false
		AssertEqual("0 enabled=0", Turn(1) . " " . _UCS_Told(Owner), "a run that will not end keeps it off")
		Ended := true, Owner.switches := false
		AssertEqual("0 enabled=0", Turn(1) . " " . _UCS_Told(Owner))
		Owner.DefineProp("SetEnabled", { Call: (This, Value) => !Value })
		AssertEqual(0, Turn(1), "it would not start")
		AssertEqual(0, Reloads)
		_UserHotstringsOwner := 0
		AssertEqual(0, Turn(1))
	}
}
Test("user code source: turning it on reads a new or changed file (user-code-source)", _UCS_Switches)





; ==========================
; ==========================
; ======= 4/ Loading =======
; ==========================
; ==========================

_UCS_SourceReads() {
	_UCS_With(0, Body)
	Body(Bench) {
		Missing := _UserHotstringsReadSource()
		AssertEqual(Bench.path . " 0 ", Missing["path"] . " " . Missing["present"] . " " . Missing["content"])
		AssertEqual(1, _UserHotstringsSourceCurrent(Missing))
		_UCS_Write(Bench, "code")
		Now := _UserHotstringsReadSource()
		AssertEqual("1 code 3", Now["present"] . " " . Now["content"] . " " . Now.Count)
		AssertEqual("1 0", _UserHotstringsSourceCurrent(Now) . " " . _UserHotstringsSourceCurrent(Missing))
		for Field, Other in Map("path", "other.ahk", "present", 0, "content", "CODE") {
			Changed := Now.Clone(), Changed[Field] := Other
			AssertEqual(0, _UserHotstringsSourceCurrent(Changed), "another " . Field)
		}
		_UCS_WriteDamaged(Bench)
		AssertEqual("Error: The programmable source is not readable as exact UTF-8.", _EXP_Answer(_UserHotstringsReadSource))
		AssertEqual(0, _UserHotstringsSourceCurrent(Now))
	}
}
Test("user code source: the file is compared letter for letter (user-code-source)", _UCS_SourceReads)

; Loads with a program whose answer the test gives. Workers records each launch.
_UCS_Load(Bench) {
	Launch(_This, Source, Mode, Id, Done) {
		Bench.workers.Push({ source: Source["content"], mode: Mode, id: Id, done: Done })
		return { start: (*) => "started", cancel: (*) => true }
	}
	UserHotstringWorker.DefineProp("Call", { Call: Launch })
	try return UserHotstringsReload("menu")
	finally UserHotstringWorker.DeleteProp("Call")
}

_UCS_Loads() {
	Owner := _UCS_Owner({ ready: true, enabled: 1 })
	_UCS_With(Owner, Body)
	Body(Bench) {
		global _UserHotstringsLoader, _UserHotstringsLoadEpoch, _UserHotstringsProblem
		AssertEqual("0 invalidate reload, refused source-missing missing 0", _UCS_Load(Bench) . " " . _UCS_Told(Owner) . " "
			. UserHotstringsProblem() . " " . Owner.ready)
		Shown() => Bench.timers.Length // 2 . (Bench.timers := [], "")
		AssertExact("3", Shown(), "the menu follows the load, its refusal and its problem")
		_UCS_WriteDamaged(Bench)
		AssertEqual("0 invalidate reload, refused source-unreadable failed", _UCS_Load(Bench) . " " . _UCS_Told(Owner) . " "
			. UserHotstringsProblem())
		AssertExact("3", Shown())
		AssertEqual(0, Bench.workers.Length, "no program runs for a file that cannot be read")
		_UCS_Write(Bench, "code")
		Answer := "ERGOPTI_USER_HOTSTRINGS_V1`n" . UserCodeEncode("clock") . "`t" . UserCodeEncode("@c") . "`t" . UserCodeEncode("P") . "`nEND"
		Load() {
			_UCS_Told(Owner)
			AssertEqual("started", _UCS_Load(Bench))
			AssertTrue(IsObject(_UserHotstringsLoader))
			AssertEqual("invalidate reload", _UCS_Told(Owner))
			_UserHotstringsLoader := 0
			return Bench.workers[Bench.workers.Length]
		}
		Worker := Load()
		AssertEqual("code load ", Worker.source . " " . Worker.mode . " " . Worker.id)
		Bench.timers := [], _UserHotstringsLoader := "loading"
		AssertEqual(1, Worker.done.Call(0, Answer, ""))
		AssertEqual("reload 1 code, enabled=1", _UCS_Told(Owner))
		AssertEqual(" 0 2", UserHotstringsProblem() . " " . _UserHotstringsLoader . " " . Bench.timers.Length, "the problem is gone from the menu")
		Owner.reloads := false, Worker := Load(), _UserHotstringsProblem := "failed"
		AssertEqual(0, Worker.done.Call(0, Answer, ""))
		AssertEqual("reload 1 code failed", _UCS_Told(Owner) . " " . UserHotstringsProblem(), "refused rules turn nothing on")
		Failed(Code, Text, Change := "code") {
			Late := Load()
			_UCS_Write(Bench, Change), _UserHotstringsProblem := "", Shown()
			AssertEqual(0, Late.done.Call(Code, Text, ""))
			AssertExact("2", Shown())
			AssertEqual("refused source-load-failed failed", _UCS_Told(Owner) . " " . UserHotstringsProblem())
			_UCS_Write(Bench, "code")
		}
		Failed(1, Answer), Failed(0, "garbage"), Failed(0, Answer, "changed while it loaded")
		Worker := Load(), _UserHotstringsLoadEpoch += 1
		AssertEqual(0, Worker.done.Call(0, Answer, ""))
		AssertEqual("", _UCS_Told(Owner), "an older load says nothing")
		Owner.switches := false, Count := Bench.workers.Length
		AssertEqual("0 0", _UCS_Load(Bench) . " " . (Bench.workers.Length - Count), "nor starts over a run that will not end")
	}
	_UCS_With(0, (Bench) => AssertEqual(0, UserHotstringsReload()))
}
Test("user code source: the file loads whole or turns the option off (user-code-source)", _UCS_Loads)

_UCS_Frames() {
	Head := "ERGOPTI_USER_HOTSTRINGS_V1`n"
	Frame(Text) => _EXP_Answer(_UserHotstringsParseFrame.Bind(Text))
	AssertEqual("a b", _JoinParts(Frame(Head . "a`nb`nEND")))
	AssertEqual("a", _JoinParts(Frame(Head . "a`nEND`n")), "one last line end is allowed")
	AssertEqual(0, Frame(Head . "END").Length)
	for Text in [5, Head . "a`r`nEND"]
		AssertEqual("Error: Invalid worker framing.", Frame(Text))
	for Text in ["", "END", Head, "OTHER`nEND", Head . "a", Head . "a`nEND`n`n", Head . "a`nEND`nb"]
		AssertEqual("Error: Invalid worker header.", Frame(Text), "header " . A_Index)
	Meta(Lines) => _EXP_Answer(_UserHotstringsParseMetadata.Bind(Head . Lines . "END"))
	Rule := Meta("61`t62`t63`n")[1]
	AssertEqual("a b c 0 4", Rule["id"] . " " . Rule["suffix"] . " " . Rule["preview"] . " " . Rule["callback"].Call() . " " . Rule.Count)
	AssertEqual(2, Meta("61`t62`t63`n64`t65`t66`n").Length)
	for Lines in ["61`t62`n", "61`t62`t63`t64`n", "`n"]
		AssertEqual("Error: Invalid metadata framing.", Meta(Lines))
	Result(Lines) => _EXP_Answer(_UserHotstringsParseResult.Bind(Head . Lines . "END"))
	AssertTrue(Result("ACTION`n") is Integer && Result("ACTION`n") == 1)
	AssertTrue(Result("CANCEL`n") is Integer && Result("CANCEL`n") == 0)
	AssertTrue(Result("TEXT`t61`n") == "a")
	for Lines in ["", "ACTION`nACTION`n", "OTHER`t61`n", "TEXT`n", "TEXT`t61`t62`n", "OTHER`n"]
		AssertEqual("Error: Invalid result framing.", Result(Lines), "result " . A_Index)
}
Test("user code source: the user's program answers in a strict format (user-code-source)", _UCS_Frames)
