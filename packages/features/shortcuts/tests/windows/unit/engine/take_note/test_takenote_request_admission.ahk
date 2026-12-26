; tests/unit/shortcuts/engine/take_note/test_takenote_request_admission.ahk

; ==============================================================================
; MODULE: TakeNote Request Admission Tests
; DESCRIPTION:
; What a request for the note admits, names and schedules, and when a suspended
; or revoked request answers nothing. The OS boundary is a journaled fake: no
; file is created, no program starts and no input is sent.
; ==============================================================================

#Requires AutoHotkey v2.0+

; A scripted OS boundary. Answers maps a port name to a value, or to a list read
; one value a call whose last one repeats; Hook runs inside every call.
class _TNW_Ops {
	__New(Answers := 0) {
		this.Answers := IsObject(Answers) ? Answers : Map()
		this.Journal := []
		this.Errors := []
		this.Warnings := []
		this.Timers := []
		this.Delays := []
		this.CriticalSeen := []
		this.Hook := 0
		this.Tick := 1000
	}
	_Port(Name, Default, Hooked := true) {
		this.Journal.Push(Name)
		this.CriticalSeen.Push(A_IsCritical)
		if Hooked && IsObject(this.Hook)
			this.Hook.Call(this, this.Journal.Length, Name)
		if !this.Answers.Has(Name)
			return Default
		Answer := this.Answers[Name]
		if !(Answer is Array)
			return Answer
		return Answer.Length > 1 ? Answer.RemoveAt(1) : Answer[1]
	}
	NowTick() {
		this._Port("NowTick", 0)
		return this.Tick
	}
	IsSuspended() => this._Port("IsSuspended", false)
	FileExists(Path) => this._Port("FileExists", false)
	CreateEmptyFile(Path) => this._Port("CreateEmptyFile", true)
	Launch(Path) => this._Port("Launch", true)
	; As the native lookup: a window the job does not admit is not found. The
	; hook runs as the lookup returns, after its admission questions.
	FindWindow(FileName, Admits := 0) {
		Hwnd := this._Port("FindWindow", 0, false)
		Index := this.Journal.Length
		if Hwnd && HasMethod(Admits, "Call") && !Admits.Call(Hwnd)
			Hwnd := 0
		if IsObject(this.Hook)
			this.Hook.Call(this, Index, "FindWindow")
		return Hwnd
	}
	SelectedTab(Hwnd) => this._Port("SelectedTab", "")
	SelectTab(Hwnd, TabId) => this._Port("SelectTab", true)
	Activate(Hwnd) => this._Port("Activate", true)
	IsActive(Hwnd) => this._Port("IsActive", true)
	IsExactWindow(Hwnd, FileName) => this._Port("IsExactWindow", true)
	Maximize(Hwnd) => this._Port("Maximize", true)
	SendFinal(Keys) {
		this.Keys := Keys
		return this._Port("SendFinal", true)
	}
	Schedule(Callback, DelayMs) {
		this.Delays.Push(DelayMs)
		this.Timers.Push(Callback)
		return this._Port("Schedule", true)
	}
	WarnTimeout(Pattern, Waited) {
		this.Warnings.Push(Pattern . "|" . Waited)
		this._Port("WarnTimeout", 0)
	}
	ReportError(Message) {
		this.Errors.Push(Message)
		this._Port("ReportError", 0)
	}
}

; Runs Body over an empty job table and binding table, then restores the driver's.
_TNW_Isolated(Body) {
	global _TakeNotePending, _TakeNoteNextId, _TakeNoteGeneration, _TakeNoteDocumentWindows
	Saved := [_TakeNotePending, _TakeNoteNextId, _TakeNoteGeneration, _TakeNoteDocumentWindows]
	PreviousCritical := Critical("Off")
	try {
		_TakeNotePending := Map(), _TakeNoteNextId := 0, _TakeNoteDocumentWindows := Map()
		Body.Call()
	} finally {
		Suspend(false)
		_TakeNotePending := Saved[1], _TakeNoteNextId := Saved[2]
		_TakeNoteGeneration := Saved[3], _TakeNoteDocumentWindows := Saved[4]
		Critical(PreviousCritical)
	}
}

_TNW_Test(Name, Body) {
	Test("take note: " . Name . " (takenote-admission)", _TNW_Isolated.Bind(Body))
}

_TNW_SuspendedRequestDoesNothing() {
	global _TakeNotePending
	Ops := _TNW_Ops()
	Suspend(true)
	AssertEqual(0, TakeNoteRequest(false, "C:\A", true, Ops))
	AssertEqual(0, TakeNoteRequest(false, "", true, Ops), "a suspended driver does not even judge the folder")
	AssertEqual(0, Ops.Journal.Length, "a suspended request touches no port")
	AssertEqual(0, _TakeNotePending.Count)
	Suspend(false)
	AssertTrue(TakeNoteRequest(false, "C:\A", true, Ops) > 0, "a resumed driver admits it")
}
_TNW_Test("a suspended driver admits no request and reports nothing", _TNW_SuspendedRequestDoesNothing)

_TNW_InvalidFolderIsReported() {
	global _TakeNotePending
	for Vector in [[0, "non-empty string"], ["", "non-empty string"], [" `t ", "non-empty string"],
		["C:\A" . Chr(0) . "b", "NUL code unit"]] {
		Folder := Vector[1]
		if Folder is String && InStr(Folder, "C:\A") {
			Folder := JsonParse('"C:\\A\u0000b"')
			AssertEqual(6, StrLen(Folder), "SETUP: the folder carries an inner NUL")
		}
		Ops := _TNW_Ops()
		AssertEqual(0, TakeNoteRequest(false, Folder, true, Ops))
		AssertEqual(1, Ops.Errors.Length, "one report for one refusal")
		AssertContains(Ops.Errors[1], Vector[2])
		AssertEqual(1, Ops.Journal.Length, "nothing but the report runs")
		AssertEqual(0, _TakeNotePending.Count)
	}
}
_TNW_Test("an unusable destination folder is refused and reported", _TNW_InvalidFolderIsReported)

_TNW_JobNamesTheNote() {
	global _TakeNotePending
	Ops := _TNW_Ops()
	Id := TakeNoteRequest(false, "C:\Some/Dir\", , Ops)
	AssertEqual(1, Id)
	Job := _TakeNotePending[Id]
	AssertEqual("C:\Some/Dir\Notes.txt", Job["file_path"], "one separator before the file name")
	AssertEqual("c:\some\dir\notes.txt", Job["path_key"], "one identity whatever the case and separators")
	AssertEqual("Notes.txt", Job["file_name"])
	AssertEqual("Notes.txt ahk_exe notepad.exe", Job["pattern"])
	AssertEqual(true, Job["append_on_launch"], "a new note starts on a fresh line by default")
	AssertEqual(false, Job["append_newline"])
	AssertEqual(false, Job["launched"])
	AssertEqual("queued", Job["phase"])
	AssertEqual("window", Job["waited"])
	AssertEqual("", Job["tab"])
	AssertEqual(0, Job["seen_tabs"].Count)
	AssertEqual(1000, Job["started_tick"])
	AssertEqual("NowTick,Schedule", _TNW_Joined(Ops.Journal), "the request only reads the clock and arms a timer")
	AssertEqual(50, Ops.Delays[1])
	Second := TakeNoteRequest(false, "C:\Other/", false, Ops)
	AssertEqual(2, Second, "another note gets its own job")
	AssertEqual("C:\Other\Notes.txt", _TakeNotePending[Second]["file_path"])
	AssertEqual(false, _TakeNotePending[Second]["append_on_launch"])
	AssertEqual(Id, TakeNoteRequest(true = false, "c:\some\DIR", true, Ops), "the same note shares its job")
	AssertEqual(2, _TakeNotePending.Count)
	AssertEqual(2, Ops.Delays.Length, "a shared job arms no second timer")
}
_TNW_Test("a request publishes one job naming the exact note", _TNW_JobNamesTheNote)

_TNW_Joined(Values) {
	Text := ""
	for Value in Values
		Text .= (A_Index > 1 ? "," : "") . Value
	return Text
}

_TNW_DatedName() {
	global _TakeNotePending
	Ops := _TNW_Ops()
	Before := A_DD . "_" . A_MM . "_" . A_YYYY
	Id := TakeNoteRequest(true, "C:\A", true, Ops)
	Name := _TakeNotePending[Id]["file_name"]
	Assert(Name == "Notes_" . Before . ".txt" || Name == "Notes_" . A_DD . "_" . A_MM . "_" . A_YYYY . ".txt",
		"a dated note carries today's date: " . Name)
	AssertEqual("C:\A\" . Name, _TakeNotePending[Id]["file_path"])
}
_TNW_Test("a dated note is named by the day", _TNW_DatedName)

_TNW_RevokeOnCall(Wanted, Ops, Index, Name) {
	if Name == Wanted
		TakeNoteRevokePending()
}
_TNW_SuspendOnCall(Wanted, Ops, Index, Name) {
	if Name == Wanted
		Suspend(true)
}
_TNW_Throwing(Before, Ops, Index, Name) {
	if Name != "NowTick"
		return
	if IsObject(Before)
		Before.Call()
	throw Error("clock refused")
}

_TNW_LateRequestAnswersNothing() {
	global _TakeNotePending
	for Arrange in [_TNW_RevokeOnCall.Bind("NowTick"), _TNW_SuspendOnCall.Bind("NowTick")] {
		Ops := _TNW_Ops()
		Ops.Hook := Arrange
		AssertEqual(0, TakeNoteRequest(false, "C:\A", true, Ops), "a request overtaken before admission is dropped")
		AssertEqual(0, _TakeNotePending.Count)
		AssertEqual(0, Ops.Delays.Length, "no timer is armed for it")
		Suspend(false)
	}
	Ops := _TNW_Ops()
	Ops.Hook := _TNW_Throwing.Bind(0)
	AssertEqual(0, TakeNoteRequest(false, "C:\A", true, Ops))
	AssertEqual(1, Ops.Errors.Length, "a failure of the current request is reported")
	AssertEqual("clock refused", Ops.Errors[1])
	for Before in [() => TakeNoteRevokePending(), () => Suspend(true)] {
		Ops := _TNW_Ops()
		Ops.Hook := _TNW_Throwing.Bind(Before)
		AssertEqual(0, TakeNoteRequest(false, "C:\A", true, Ops))
		AssertEqual(0, Ops.Errors.Length, "a withdrawn request fails in silence")
		Suspend(false)
	}
	AssertEqual(0, A_IsCritical, "a failed request leaves the thread interruptible")
}
_TNW_Test("a request revoked or suspended on the way is dropped in silence", _TNW_LateRequestAnswersNothing)

_TNW_RefusedTimer() {
	global _TakeNotePending
	Ops := _TNW_Ops(Map("Schedule", false))
	AssertEqual(0, TakeNoteRequest(false, "C:\A", true, Ops))
	AssertEqual(1, Ops.Errors.Length)
	AssertContains(Ops.Errors[1], "scheduling was refused")
	AssertEqual(0, _TakeNotePending.Count, "a job with no timer is retired")
	Ops := _TNW_Ops(Map("Schedule", false))
	Ops.Hook := _TNW_RevokeOnCall.Bind("Schedule")
	AssertEqual(0, TakeNoteRequest(false, "C:\A", true, Ops))
	AssertEqual(0, Ops.Errors.Length, "a refusal of a revoked job is nobody's error")
}
_TNW_Test("a refused first timer retires the job and says so", _TNW_RefusedTimer)

_TNW_FinishInline(Ops, Index, Name) {
	global _TakeNotePending
	if Name == "Schedule"
		for Id in _TakeNotePending.Clone()
			_TakeNoteFinish(Id)
}

_TNW_ScheduleReturn() {
	global _TakeNotePending
	Ops := _TNW_Ops()
	Ops.Hook := _TNW_FinishInline
	AssertEqual(1, TakeNoteRequest(false, "C:\A", true, Ops), "a job completed inside Schedule keeps its id")
	for Arrange in [_TNW_RevokeOnCall.Bind("Schedule"), _TNW_SuspendOnCall.Bind("Schedule")] {
		Ops := _TNW_Ops()
		Ops.Hook := Arrange
		AssertEqual(0, TakeNoteRequest(false, "C:\A", true, Ops), "a job withdrawn while arming answers nothing")
		AssertEqual(0, A_IsCritical)
		Suspend(false)
		TakeNoteRevokePending()
	}
}
_TNW_Test("the returned id follows what happened while the timer was armed", _TNW_ScheduleReturn)

_TNW_DirectFinalize() {
	global _TakeNotePending, _TakeNoteGeneration
	Ops := _TNW_Ops()
	Id := _TakeNoteQueueFinalize("C:\A\Notes.txt", "Notes.txt", "pattern", false, Ops)
	AssertEqual(1, Id, "a finalize without an epoch takes the current one")
	AssertEqual("pattern", _TakeNotePending[Id]["pattern"])
	AssertEqual(0, _TakeNoteQueueFinalize("C:\B\Notes.txt", "Notes.txt", "p", false, Ops,
		_TakeNoteGeneration - 1), "a stale epoch is refused")
	AssertEqual(1, _TakeNotePending.Count)
}
_TNW_Test("the queue refuses a request from an older epoch", _TNW_DirectFinalize)

; A job table that records whether each access ran uninterruptible.
class _TNW_WatchedMap extends Map {
	Watch := []
	Has(Key) {
		this.Watch.Push(A_IsCritical)
		return super.Has(Key)
	}
	Delete(Key) {
		this.Watch.Push(A_IsCritical)
		return super.Delete(Key)
	}
	__Item[Key] {
		get {
			this.Watch.Push(A_IsCritical)
			return super[Key]
		}
		set {
			this.Watch.Push(A_IsCritical)
			super[Key] := value
		}
	}
	__Enum(Count) {
		this.Watch.Push(A_IsCritical)
		return super.__Enum(Count)
	}
}

_TNW_TableAccessIsAtomic() {
	global _TakeNotePending
	Table := _TNW_WatchedMap()
	_TakeNotePending := Table
	Ops := _TNW_Ops()
	Id := TakeNoteRequest(false, "C:\A", true, Ops)
	Job := Table.Get(Id)
	TakeNoteRequest(false, "C:\A", true, Ops)
	AssertTrue(_TakeNoteCurrent(Id, Job))
	AssertTrue(_TakeNoteFinish(Id, Job))
	Assert(Table.Watch.Length >= 5, "SETUP: admission, lookup and retirement read the table")
	for Seen in Table.Watch
		Assert(Seen, "the job table is only read and written with timers held off")
	for Seen in Ops.CriticalSeen
		AssertEqual(0, Seen, "the OS boundary is never called with timers held off")
	AssertEqual(0, A_IsCritical, "the caller stays interruptible")
	PreviousCritical := Critical("On")
	TakeNoteRequest(false, "C:\B", true, _TNW_Ops())
	Seen := A_IsCritical
	Critical(PreviousCritical)
	Assert(Seen, "a caller that held timers off still does")
}
_TNW_Test("the job table is only touched with timers held off", _TNW_TableAccessIsAtomic)

_TNW_Retirement() {
	global _TakeNotePending, _TakeNoteGeneration
	Ops := _TNW_Ops()
	Id := TakeNoteRequest(false, "C:\A", true, Ops)
	Job := _TakeNotePending[Id]
	AssertEqual(false, _TakeNoteCurrent(Id + 1, Job))
	AssertEqual(false, _TakeNoteCurrent(Id, Map()), "a successor's job is not this one")
	AssertEqual(false, _TakeNoteFinish(Id, Map()))
	AssertEqual(false, _TakeNoteFinish(Id + 1))
	AssertEqual(1, _TakeNotePending.Count)
	AssertEqual(true, _TakeNoteFinish(Id))
	AssertEqual(0, _TakeNotePending.Count)
	Id := TakeNoteRequest(false, "C:\A", true, Ops)
	Before := _TakeNoteGeneration
	AssertEqual(true, TakeNoteRevokePending())
	AssertEqual(Before + 1, _TakeNoteGeneration)
	AssertEqual(0, _TakeNotePending.Count)
	Ops.Journal := []
	_TakeNotePoll(Id)
	AssertEqual(0, Ops.Journal.Length, "a revoked job's late timer does nothing")
}
_TNW_Test("retirement touches exactly the named job, revocation every job", _TNW_Retirement)

_TNW_ExpiryWarns() {
	global _TakeNotePending
	Ops := _TNW_Ops()
	Id := TakeNoteRequest(false, "C:\A", true, Ops)
	Job := _TakeNotePending[Id]
	AssertEqual(true, _TakeNoteExpire(Id, Job))
	AssertEqual("Notes.txt ahk_exe notepad.exe|window", Ops.Warnings[1])
	AssertEqual(false, _TakeNoteExpire(Id, Job), "an expired job warns once")
	AssertEqual(1, Ops.Warnings.Length)
	Id := TakeNoteRequest(false, "C:\A", true, Ops)
	Ops.Hook := (*) => _TNW_Raise()
	AssertEqual(true, _TakeNoteExpire(Id, _TakeNotePending[Id]), "a failing warning still retires the job")
}
_TNW_Raise() {
	throw Error("warning refused")
}
_TNW_Test("an expired job is retired with one warning", _TNW_ExpiryWarns)

_TNW_WithFeatures(Value, Body) {
	global Features
	Saved := IsSet(Features) ? Features : unset
	try {
		if IsObject(Value) || Value != "unset"
			Features := Value
		else
			Features := unset
		Body.Call()
	} finally Features := IsSet(Saved) ? Saved : unset
}

_TNW_Settings(Settings) => Map("shortcuts", Map("take_note", Settings))

_TNW_FromFeatures(Value, ExpectedName, ExpectedFolder) {
	global _TakeNotePending
	Ops := _TNW_Ops()
	_TNW_WithFeatures(Value, () => _TakeNoteQueueFromFeatures(false, Ops))
	AssertEqual(1, _TakeNotePending.Count, "the request is admitted: " . ExpectedFolder)
	for , Job in _TakeNotePending {
		AssertEqual(ExpectedFolder . "\" . Job["file_name"], Job["file_path"])
		AssertEqual(false, Job["append_on_launch"])
		AssertEqual(ExpectedName == "dated", InStr(Job["file_name"], "Notes_") == 1)
	}
	AssertEqual(0, Ops.Errors.Length)
	TakeNoteRevokePending()
}

_TNW_SettingsChooseTheNote() {
	Desktop := RTrim(A_Desktop, "\/")
	_TNW_FromFeatures("unset", "plain", Desktop)
	_TNW_FromFeatures(Map(), "plain", Desktop)
	_TNW_FromFeatures(Map("shortcuts", Map()), "plain", Desktop)
	_TNW_FromFeatures(_TNW_Settings(5), "plain", Desktop)
	_TNW_FromFeatures(_TNW_Settings(Map()), "plain", Desktop)
	_TNW_FromFeatures(_TNW_Settings(Map("dated_notes", 1)), "dated", Desktop)
	_TNW_FromFeatures(_TNW_Settings(Map("dated_notes", 0)), "plain", Desktop)
	_TNW_FromFeatures(_TNW_Settings(Map("dated_notes", "1")), "plain", Desktop)
	_TNW_FromFeatures(_TNW_Settings(Map("destination_folder", "C:\Kept")), "plain", "C:\Kept")
	_TNW_FromFeatures(_TNW_Settings(Map("destination_folder", "")), "plain", Desktop)
	_TNW_FromFeatures(_TNW_Settings(Map("destination_folder", 7)), "plain", Desktop)
}
_TNW_Test("the take_note settings choose the folder and the name", _TNW_SettingsChooseTheNote)

_TNW_DefaultStartsAFreshLine() {
	global _TakeNotePending
	Ops := _TNW_Ops()
	_TNW_WithFeatures(Map(), () => _TakeNoteQueueFromFeatures(, Ops))
	for , Job in _TakeNotePending
		AssertEqual(true, Job["append_on_launch"])
	AssertEqual(1, _TakeNotePending.Count)
	TakeNoteRevokePending()
}
_TNW_Test("a request that names no newline choice starts a fresh line", _TNW_DefaultStartsAFreshLine)

_TNW_BrokenSettings() {
	global _TakeNotePending
	Ops := _TNW_Ops()
	Result := -1
	_TNW_WithFeatures(Map("shortcuts", 5), () => Result := _TakeNoteQueueFromFeatures(true, Ops))
	_TNW_WithFeatures(5, () => Result := _TakeNoteQueueFromFeatures(true, Ops))
	AssertEqual(2, Ops.Errors.Length, "unreadable settings are reported")
	AssertEqual(0, _TakeNotePending.Count, "and no note goes to a guessed folder")
	Refusing := _TNW_Ops()
	Refusing.Hook := (*) => _TNW_Raise()
	Answer := -1
	_TNW_WithFeatures(5, () => Answer := _TakeNoteQueueFromFeatures(true, Refusing))
	AssertEqual(0, Answer, "a failing report changes nothing")
}
_TNW_Test("unreadable settings admit nothing and are reported", _TNW_BrokenSettings)

_TNW_ShortcutQueuesTheNativeJob() {
	global _TakeNotePending
	PreviousCritical := Critical("On")
	try {
		_TNW_WithFeatures(_TNW_Settings(Map("destination_folder", A_Temp . "\takenote_never_created")),
			() => _TNW_AssertShortcutJob())
	} finally {
		TakeNoteRevokePending()
		Critical(PreviousCritical)
	}
}
_TNW_AssertShortcutJob() {
	global _TakeNotePending
	; The job is revoked while timers are still held off, so its first poll finds nothing.
	Id := TakeNote("ignored")
	AssertEqual(1, Id)
	Job := _TakeNotePending[Id]
	AssertEqual(true, Job["append_on_launch"], "the Win+N shortcut starts a new note on a fresh line")
	AssertEqual(ObjPtr(_TakeNoteNative), ObjPtr(Job["ops"]), "the shortcut uses the real OS boundary")
	AssertEqual(A_Temp . "\takenote_never_created\Notes.txt", Job["file_path"])
}
_TNW_Test("the Win+N callback queues a job over the real boundary", _TNW_ShortcutQueuesTheNativeJob)

_TNW_TitleShapes() {
	AssertEqual(false, _TakeNoteTitleMatchesFile(5, "Notes.txt"))
	AssertEqual(false, _TakeNoteTitleMatchesFile("5", 5))
	AssertEqual(false, _TakeNoteTitleMatchesFile("", ""), "no file name matches nothing")
	AssertEqual(true, _TakeNoteTitleMatchesFile("  *  Notes.txt  ", "Notes.txt"))
	AssertEqual(true, _TakeNoteTitleMatchesFile("NOTES.TXT - Notepad", "notes.txt"))
	AssertEqual(false, _TakeNoteTitleMatchesFile("x*Notes.txt", "Notes.txt"))
	AssertEqual(false, _TakeNoteTitleMatchesFile("xNotes.txt - Notepad", "Notes.txt"))
	Dash := " " . Chr(0x2013) . " "
	AssertEqual(true, _TakeNoteTitleMatchesFile("a" . Dash . "b - Notepad", "a" . Dash . "b"),
		"only the last separator names the program")
	AssertEqual(true, _TakeNoteTitleMatchesFile("a - b" . Dash . "Notepad", "a - b"))
	for Code in [0x2013, 0x2014]
		AssertEqual(false, _TakeNoteTitleMatchesFile("Notes.txt " . Chr(Code) . "old", "Notes.txt"),
			"a dash glued to the next word is part of the name")
}
_TNW_Test("a window title names the file only before its last separator", _TNW_TitleShapes)
